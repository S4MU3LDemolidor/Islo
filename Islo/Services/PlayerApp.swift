import AppKit

/// The two players the island can follow. Both announce song changes to the whole Mac,
/// so reading what's playing needs no API key and no permission. Pressing play or skip does need permission.
nonisolated enum PlayerApp: String, CaseIterable, Sendable {
    case spotify = "Spotify"
    case appleMusic = "Music"

    /// `silent` means the player is open but has stopped answering other apps. Only restarting it helps.
    enum Permission: Sendable { case granted, denied, undecided, notRunning, silent }

    var bundleID: String {
        switch self {
        case .spotify: "com.spotify.client"
        case .appleMusic: "com.apple.Music"
        }
    }

    var displayName: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        }
    }

    var changeNotification: Notification.Name {
        switch self {
        case .spotify: Notification.Name("com.spotify.client.PlaybackStateChanged")
        case .appleMusic: Notification.Name("com.apple.Music.playerInfo")
        }
    }

    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    var processes: [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) }

    var isRunning: Bool { !processes.isEmpty }

    /// A player that was just opened needs a moment before it answers.
    var isStarting: Bool { processes.contains { ($0.launchDate ?? .distantPast).timeIntervalSinceNow > -20 } }

    /// Checks whether macOS lets Islo control this player. With `asking`, shows the system prompt if needed.
    ///
    /// Asks the player if it's playing, because that question can have a time limit. The call made for this,
    /// AEDeterminePermissionToAutomateTarget, waits forever when the player has stopped answering.
    func permission(asking: Bool) async -> Permission {
        guard isRunning else { return .notRunning }
        return await aside {
            let question = NSAppleEventDescriptor.question(property: "pPlS", of: bundleID)
            var options: NSAppleEventDescriptor.SendOptions = [.waitForReply]
            if !asking { options.insert(.init(rawValue: UInt(kAEDoNotPromptForUserConsent))) }
            do {
                // The longer limit leaves time to read the prompt.
                _ = try question.sendEvent(options: options, timeout: asking ? 60 : 3)
                return .granted
            } catch {
                return Permission(status: (error as NSError).code)
            }
        }
    }

    func run(_ command: String) async -> String? {
        // Without a limit of its own, a script waits two minutes for a player that doesn't answer.
        await aside { script("with timeout of 5 seconds\n\(command)\nend timeout") }
    }

    /// Runs work that waits for another app on a thread of its own. Swift's shared threads are few,
    /// and once they're all waiting, nothing else in Islo can load.
    private func aside<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { done in
            Thread.detachNewThread { done.resume(returning: work()) }
        }
    }

    private func script(_ command: String) -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-e", "tell application \"\(rawValue)\"\n\(command)\nend tell"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .newlines)
    }

    /// Asks the player for its current song. Times come back as whole milliseconds,
    /// because AppleScript writes decimals with a comma in some languages.
    var statusScript: String {
        let id = self == .spotify ? "id of t" : "persistent ID of t"
        let length = self == .spotify ? "duration of t" : "((duration of t) * 1000) as integer"
        return """
        if player state is stopped then return ""
        set t to current track
        set s to "paused"
        if player state is playing then set s to "playing"
        return s & linefeed & (\(id)) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (\(length)) & linefeed & ((player position * 1000) as integer)
        """
    }
}

extension PlayerApp.Permission {
    /// What the answer to a question says about permission.
    nonisolated init(status: Int) {
        self = switch status {
        case Int(errAEEventNotPermitted): .denied
        case Int(errAEEventWouldRequireUserConsent): .undecided
        case Int(errAETimeout): .silent
        case Int(procNotFound), Int(connectionInvalid): .notRunning
        default: .granted // The player answered, even if it didn't like the question.
        }
    }
}

private extension NSAppleEventDescriptor {
    /// "get <property>", for an app.
    nonisolated static func question(property: String, of bundleID: String) -> NSAppleEventDescriptor {
        func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
        let what = NSAppleEventDescriptor.record()
        what.setDescriptor(.init(typeCode: code("prop")), forKeyword: code("want"))
        what.setDescriptor(.init(enumCode: code("prop")), forKeyword: code("form"))
        what.setDescriptor(.init(typeCode: code(property)), forKeyword: code("seld"))
        what.setDescriptor(.null(), forKeyword: code("from"))
        let event = NSAppleEventDescriptor(eventClass: code("core"), eventID: code("getd"),
                                           targetDescriptor: .init(bundleIdentifier: bundleID),
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let object = what.coerce(toDescriptorType: code("obj ")) { event.setParam(object, forKeyword: code("----")) }
        return event
    }
}
