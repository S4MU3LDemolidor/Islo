import AppKit

/// The two players the island can follow. Both announce song changes to the whole Mac,
/// so reading what's playing needs no API key and no permission. Pressing play or skip does need permission.
nonisolated enum PlayerApp: String, CaseIterable, Sendable {
    case spotify = "Spotify"
    case appleMusic = "Music"

    enum Permission: Sendable { case granted, denied, undecided, notRunning }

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

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    /// Checks whether macOS lets Islo control this player. With `asking`, shows the system prompt if needed.
    @concurrent
    func permission(asking: Bool) async -> Permission {
        guard isRunning else { return .notRunning }
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let address = target.aeDesc else { return .undecided }
        switch AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, asking) {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(procNotFound): return .notRunning
        default: return .undecided
        }
    }

    @concurrent
    func run(_ command: String) async -> String? {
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
