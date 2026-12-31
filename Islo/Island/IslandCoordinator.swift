import AppKit
import SwiftUI

/// A click-through window that floats above the menu bar. It only takes the keyboard while you add a to-do.
final class IslandPanel: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        animationBehavior = .none
        // Clicking a button leaves the keyboard with the app you're in. Clicking a text field doesn't.
        becomesKeyOnlyIfNeeded = true
        appearance = NSAppearance(named: .darkAqua)
        setAccessibilityLabel("Islo")
    }

    var acceptsKeyboard: (() -> Bool)?

    override var canBecomeKey: Bool { acceptsKeyboard?() ?? false }
    override var canBecomeMain: Bool { false }

    // AppKit normally pushes windows below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Lets the first click press a button, even though the window is never focused.
private final class IslandHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class IslandController {
    /// Large enough for the biggest card with the tour's bubble under it, and their shadows. It never resizes; only the shape inside does.
    private static let canvas = CGSize(width: 640, height: 400)

    let model: IslandModel
    let panel: IslandPanel
    let screen: NSScreen

    init(screen: NSScreen, core: AppCore) {
        self.screen = screen
        model = IslandModel(metrics: IslandMetrics(screen: screen), core: core)
        panel = IslandPanel(frame: NSRect(
            x: screen.frame.midX - Self.canvas.width / 2, y: screen.frame.maxY - Self.canvas.height,
            width: Self.canvas.width, height: Self.canvas.height))
        let host = IslandHostingView(rootView: IslandView(model: model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        let drop = DropView(frame: NSRect(origin: .zero, size: Self.canvas))
        drop.shelf = core.shelf
        drop.targetAt = { [weak model] in model?.dropTarget(at: $0) }
        host.frame = drop.bounds
        host.autoresizingMask = [.width, .height]
        drop.addSubview(host)
        panel.contentView = drop
        panel.acceptsKeyboard = { [weak model] in model?.isOpen == true && model?.tab == .todo }
        model.onTyping = { [weak self] in $0 ? self?.takeKeyboard() : self?.releaseKeyboard() }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: panel, queue: .main) { [weak model] _ in
                MainActor.assumeIsolated { name == NSWindow.didBecomeKeyNotification ? model?.startedTyping() : model?.lostKeyboard() }
            })
        }
        panel.orderFrontRegardless()
    }

    // MARK: Keyboard

    private var observers: [any NSObjectProtocol] = []
    var onKeyboardReleased: (() -> Void)?

    private func takeKeyboard() {
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    /// A window can't simply give the keyboard back. Leaving the screen for an instant makes macOS return it to the app you were in.
    private func releaseKeyboard() {
        guard panel.isKeyWindow else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        onKeyboardReleased?()
    }

    func pointerMoved(to location: NSPoint, buttonDown: Bool, carriesFiles: Bool = false) {
        let point = CGPoint(x: location.x - screen.frame.midX, y: screen.frame.maxY - location.y)
        // Screens can be stacked; a pointer above this one is on its neighbour.
        guard point.y >= 0 || !NSScreen.screens.contains(where: { $0 != screen && $0.frame.contains(location) }) else {
            model.pointerMoved(to: CGPoint(x: 0, y: 10_000), buttonDown: false)
            panel.ignoresMouseEvents = true
            return
        }
        if carriesFiles { model.fileDragged(to: point) } else { model.pointerMoved(to: point, buttonDown: buttonDown) }
        let ignores = !model.isPointerInside && !model.isPointerOnTourHint
        if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    func close() {
        model.close()
        observers.forEach(NotificationCenter.default.removeObserver)
        panel.orderOut(nil)
    }
}

/// Keeps one island on each screen and feeds them the pointer.
final class IslandCoordinator {
    private unowned let core: AppCore
    private(set) var controllers: [IslandController] = []
    private var monitors: [Any] = []
    private let dragBoard = NSPasteboard(name: .drag)
    private lazy var dragCount = dragBoard.changeCount
    private var carriesFiles = false
    #if DEBUG
    private(set) var pointerEvents = 0
    var ignoresRealPointer = false
    #endif

    init(core: AppCore) { self.core = core }

    func start() {
        rebuild()
        watchDisplaySetting()
        watchTour()
        rehearse()

        let center = NotificationCenter.default
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.hideOverFullScreen() }
            }
        }

        // Never leave the camera on behind a locked or sleeping screen.
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.controllers.forEach { $0.model.close() } }
            }
        }

        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] event in self?.trackPointer(event.type) }) {
            monitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            self?.trackPointer(event.type)
            return event
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            guard let island = self?.controllers.first(where: { $0.panel === event.window }) else { return event }
            let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
            let isShared = island.model.scrolled(dx: event.scrollingDeltaX * sign, dy: event.scrollingDeltaY * sign,
                                                 began: event.phase == .began, isMomentum: event.momentumPhase != [])
            return isShared ? event : nil
        }) { monitors.append(monitor) }
    }

    /// Draws each card once, out of sight, so opening it for the first time doesn't stop to load fonts and symbols.
    private func rehearse() {
        guard let metrics = controllers.first?.model.metrics else { return }
        Task {
            let model = IslandModel(metrics: metrics, core: core)
            for kind in model.tabs {
                try? await Task.sleep(for: .seconds(0.3), tolerance: .seconds(0.1))
                autoreleasepool {
                    model.rehearse(kind)
                    let view = NSHostingView(rootView: OpenView(model: model).environment(\.colorScheme, .dark))
                    view.frame = NSRect(x: 0, y: 0, width: metrics.openWidth, height: 260)
                    view.layoutSubtreeIfNeeded()
                    if let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) { view.cacheDisplay(in: view.bounds, to: picture) }
                }
            }
        }
    }

    var current: IslandController? {
        controllers.first { $0.screen.frame.contains(NSEvent.mouseLocation) } ?? controllers.first
    }

    var isAnyVisible: Bool { controllers.contains { $0.panel.isVisible } }

    /// macOS doesn't announce drags in other apps, but each one fills the drag pasteboard.
    private func noticeDrag(_ type: NSEvent.EventType) {
        switch type {
        case .leftMouseDown:
            dragCount = dragBoard.changeCount
            carriesFiles = false
        case .leftMouseDragged where !core.shelf.isDraggingOut && dragBoard.changeCount != dragCount:
            dragCount = dragBoard.changeCount
            carriesFiles = dragBoard.availableType(from: ShelfStore.dropTypes) != nil
        case .leftMouseDragged:
            break
        default:
            carriesFiles = false
        }
    }

    private func trackPointer(_ type: NSEvent.EventType) {
        noticeDrag(type)
        #if DEBUG
        pointerEvents += 1
        if ignoresRealPointer { return }
        #endif
        let location = NSEvent.mouseLocation
        let buttonDown = NSEvent.pressedMouseButtons != 0
        for controller in controllers { controller.pointerMoved(to: location, buttonDown: buttonDown, carriesFiles: carriesFiles) }
    }

    private func rebuild() {
        controllers.forEach { $0.close() }
        let notched = NSScreen.screens.filter { $0.safeAreaInsets.top > 0 }
        let screens = core.settings.displays == .notchOnly && !notched.isEmpty ? notched : NSScreen.screens
        controllers = screens.map { IslandController(screen: $0, core: core) }
        for controller in controllers {
            // Lets the closing animation finish before hiding again over a full-screen app.
            controller.onKeyboardReleased = { [weak self] in
                Task {
                    try? await Task.sleep(for: .seconds(0.5))
                    self?.hideOverFullScreen()
                }
            }
        }
        core.tour.move(to: current?.model)
        hideOverFullScreen()
    }

    private func watchDisplaySetting() {
        withObservationTracking { _ = core.settings.displays } onChange: { [weak self] in
            Task { @MainActor in
                self?.rebuild()
                self?.watchDisplaySetting()
            }
        }
    }

    /// The tour shows its island even over a full-screen app, and lets it hide again afterwards.
    private func watchTour() {
        withObservationTracking { _ = core.tour.step } onChange: { [weak self] in
            Task { @MainActor in
                self?.watchTour()
                if self?.core.tour.step == nil { try? await Task.sleep(for: .seconds(0.5)) }
                self?.hideOverFullScreen()
            }
        }
    }

    /// Without a notch to hide in, the pill would sit on top of full-screen videos.
    private func hideOverFullScreen() {
        let pills = controllers.filter { $0.model.metrics.style == .pill && !$0.model.isTyping }
        guard !pills.isEmpty else { return }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let bounds = windows.compactMap { info -> CGRect? in
            guard info[kCGWindowLayer as String] as? Int == 0, let box = info[kCGWindowBounds as String] else { return nil }
            return CGRect(dictionaryRepresentation: box as! CFDictionary)
        }
        for pill in pills {
            guard let id = pill.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let isCovered = bounds.contains(CGDisplayBounds(id)) && !core.tour.isHere(pill.model)
            if isCovered { pill.panel.orderOut(nil) } else if !pill.panel.isVisible { pill.panel.orderFrontRegardless() }
        }
    }
}
