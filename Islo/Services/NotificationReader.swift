import AppKit
import ApplicationServices
import Observation

/// One notification, as macOS showed it.
nonisolated struct AppNotice: Hashable, Sendable {
    /// macOS gives each banner its own number.
    var id: String
    /// The app's name in the Mac's language. Banners don't always say which app they belong to in any other way.
    var app: String
    var bundleID: String?
    var title: String
    var text: String
}

/// An app that was chosen to show its notifications.
nonisolated struct NoticeApp: Codable, Hashable, Identifiable, Sendable {
    var bundleID: String
    var name: String
    var id: String { bundleID }

    init(bundleID: String, name: String) { (self.bundleID, self.name) = (bundleID, name) }

    /// The names an app goes by: in the Mac's language, and the one it was made with.
    init?(app url: URL) {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return nil }
        self.init(bundleID: id, name: Self.tidy(FileManager.default.displayName(atPath: url.path)))
    }

    /// WhatsApp starts its name with an invisible character.
    static func tidy(_ name: String) -> String {
        let name = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        return String(String.UnicodeScalarView(name.unicodeScalars.filter { $0.properties.generalCategory != .format && $0.properties.generalCategory != .control }))
            .trimmingCharacters(in: .whitespaces)
    }

    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
}

/// What was agreed to, and when. Without one of these, Islo never looks at a notification.
nonisolated struct NoticeConsent: Codable, Equatable, Sendable {
    /// Goes up when the feature starts to read or do more than people agreed to, so everyone is asked again.
    static let currentVersion = 1

    var version = NoticeConsent.currentVersion
    var date: Date
    var apps: [NoticeApp]
    /// Shows what the message says, and not just who it's from.
    var showsText: Bool

    var isValid: Bool { version == Self.currentVersion && !apps.isEmpty }

    /// The notice as it may be shown, or nil for an app that wasn't chosen.
    func allowed(_ notice: AppNotice) -> AppNotice? {
        let name = NoticeApp.tidy(notice.app)
        guard let app = apps.first(where: { app in
            if let id = notice.bundleID { return app.bundleID.caseInsensitiveCompare(id) == .orderedSame }
            return app.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) else { return nil }
        var shown = notice
        (shown.app, shown.bundleID) = (app.name, app.bundleID)
        if !showsText { shown.text = "" }
        return shown
    }
}

/// One piece of a banner, copied out of the accessibility tree.
nonisolated struct BannerNode: Sendable {
    var role = ""
    var subrole = ""
    var identifier = ""
    var label = ""
    var value = ""
    var stack = ""
    var children: [BannerNode] = []

    /// Every banner in the tree.
    var notices: [AppNotice] {
        // macOS uses one name for a banner, one for an alert that stays, and others for a stack of them.
        guard subrole.hasPrefix("AXNotificationCenter") else { return children.flatMap(\.notices) }
        let inner = children.flatMap(\.notices)
        if !inner.isEmpty { return inner }
        return notice.map { [$0] } ?? []
    }

    private func text(_ id: String) -> String? {
        if identifier == id { return value.isEmpty ? label : value }
        return children.lazy.compactMap { $0.text(id) }.first
    }

    private var notice: AppNotice? {
        guard let title = text("title"), !title.isEmpty else { return nil }
        let text = [text("subtitle"), text("body")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        // The stack is named like "bundleIdentifier=net.whatsapp.WhatsApp,threadIdentifier=…".
        let bundleID = stack.firstMatch(of: /bundleIdentifier=([^,\s]+)/).map { String($0.1) }
        // The label reads "App, Title, Subtitle, Body".
        let app = label.range(of: ", " + title).map { String(label[..<$0.lowerBound]) } ?? self.text("header") ?? ""
        guard bundleID != nil || !app.isEmpty else { return nil }
        // Without a number, a fingerprint: enough to know it again, and the words can be forgotten.
        let id = identifier.isEmpty ? "\([app, title, text].hashValue)" : identifier
        return AppNotice(id: id, app: NoticeApp.tidy(app), bundleID: bundleID, title: title, text: text)
    }
}

/// Reads the banners macOS shows, for the apps you chose and only after you agreed. Nothing is saved or sent.
///
/// macOS has no official way to do this, so it uses Accessibility, which lets an app read what's on the screen.
/// Banners that macOS holds back, in a Focus or while the screen is shared, never reach it.
@Observable
final class NotificationReader {
    private(set) var isAllowed = AXIsProcessTrusted()
    private(set) var isListening = false
    /// When a banner from a chosen app was last seen. Only the time, to show that it works.
    private(set) var lastSeen: Date?

    @ObservationIgnored var onNotice: ((AppNotice) -> Void)?
    @ObservationIgnored private var consent: NoticeConsent?
    @ObservationIgnored private var observer: AXObserver?
    @ObservationIgnored private var center: AXUIElement?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var launches: NSObjectProtocol?
    @ObservationIgnored private var seen: [String] = []

    #if DEBUG
    /// Tests go through the check without macOS asking anything.
    static var isQuiet = false
    #else
    private static let isQuiet = false
    #endif

    private nonisolated static let processID = "com.apple.notificationcenterui"

    // MARK: On and off

    /// Does nothing without consent, whatever else is switched on.
    func turnOn(with consent: NoticeConsent?, asking: Bool) {
        guard let consent, consent.isValid else { return turnOff() }
        self.consent = consent
        isAllowed = AXIsProcessTrusted()
        guard !isAllowed else { return listen() }
        if asking && !Self.isQuiet { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        waiting?.cancel()
        waiting = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5), tolerance: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if AXIsProcessTrusted() {
                    isAllowed = true
                    return listen()
                }
            }
        }
    }

    func turnOff() {
        waiting?.cancel()
        reading?.cancel()
        disconnect()
        if let launches { NSWorkspace.shared.notificationCenter.removeObserver(launches) }
        (consent, launches, seen, lastSeen) = (nil, nil, [], nil)
    }

    private func disconnect() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
        (observer, center, isListening) = (nil, nil, false)
    }

    private func listen() {
        disconnect()
        // Notification Center restarts now and then, and this has to connect to the new one.
        if launches == nil {
            launches = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                if id == Self.processID { MainActor.assumeIsolated { self?.listen() } }
            }
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.processID).first else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        var new: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            let reader = Unmanaged<NotificationReader>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { reader.somethingChanged() }
        }
        guard AXObserverCreate(app.processIdentifier, callback, &new) == .success, let new else { return }
        // A second banner joins the first one's window, so both kinds of news matter.
        let me = Unmanaged.passUnretained(self).toOpaque()
        let results = [kAXWindowCreatedNotification, "AXLayoutChanged"].map { AXObserverAddNotification(new, element, $0 as CFString, me) }
        guard results.contains(.success) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(new), .defaultMode)
        (observer, center, isListening) = (new, element, true)
        // What's on the screen already isn't new.
        read(isFirst: true)
    }

    // MARK: Reading

    private func somethingChanged() { read(isFirst: false) }

    private func read(isFirst: Bool) {
        guard consent != nil, let center else { return }
        reading?.cancel()
        reading = Task { [weak self] in
            // A banner is announced before its text is in place, so look twice.
            for wait in isFirst ? [0] : [120, 500] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled else { return }
                let notices = await Self.banners(of: Handle(element: center))
                guard !Task.isCancelled else { return }
                self?.received(notices, isFirst: isFirst)
            }
        }
    }

    func received(_ notices: [AppNotice], isFirst: Bool = false) {
        guard let consent else { return }
        let new = notices.filter { !seen.contains($0.id) }
        seen = (seen + new.map(\.id)).suffix(300)
        // Opening Notification Center shows a whole list at once. Those are old.
        guard !isFirst, new.count <= 3 else { return }
        for notice in new {
            guard let shown = consent.allowed(notice) else { continue }
            lastSeen = .now
            onNotice?(shown)
        }
    }

    #if DEBUG
    func simulate(with consent: NoticeConsent?) { self.consent = consent }
    func simulateAccess() { isAllowed = true }
    #endif

    /// Accessibility elements are safe to use from any thread, but Swift can't tell.
    private nonisolated struct Handle: @unchecked Sendable { let element: AXUIElement }

    @concurrent
    private static func banners(of center: Handle) async -> [AppNotice] {
        var budget = 500
        return copy(center.element, depth: 0, budget: &budget).notices
    }

    private nonisolated static func copy(_ element: AXUIElement, depth: Int, budget: inout Int) -> BannerNode {
        budget -= 1
        let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXIdentifierAttribute, kAXDescriptionAttribute, "AXAttributedDescription", kAXValueAttribute,
                     "AXStackingIdentifier", kAXChildrenAttribute]
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &values) == .success, let values = values as? [AnyObject], values.count == names.count
        else { return BannerNode() }
        func text(_ index: Int) -> String { (values[index] as? String) ?? (values[index] as? NSAttributedString)?.string ?? "" }
        var node = BannerNode(role: text(0), subrole: text(1), identifier: text(2), label: text(3).isEmpty ? text(4) : text(3), value: text(5), stack: text(6))
        if depth < 12, let children = values[7] as? [AXUIElement] {
            for child in children where budget > 0 { node.children.append(copy(child, depth: depth + 1, budget: &budget)) }
        }
        return node
    }
}
