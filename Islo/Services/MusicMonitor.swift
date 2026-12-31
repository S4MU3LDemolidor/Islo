import AppKit
import Observation

nonisolated struct Track: Equatable, Sendable {
    var player: PlayerApp
    var id: String
    var title: String
    var artist: String
    var duration: TimeInterval
    var isPlaying: Bool
    /// Position when `measuredAt` was taken; the live position is worked out from it.
    var position: TimeInterval
    var measuredAt: Date

    func position(at now: Date) -> TimeInterval {
        let moved = isPlaying ? now.timeIntervalSince(measuredAt) : 0
        return min(max(0, position + moved), max(duration, 0))
    }
}

nonisolated enum TrackParser {
    static func notification(_ info: [String: Any], from player: PlayerApp, previous: Track?, now: Date = .now) -> Track? {
        guard let state = info["Player State"] as? String, state != "Stopped",
              let title = info["Name"] as? String, !title.isEmpty else { return nil }
        let artist = info["Artist"] as? String ?? ""
        let lengthKey = player == .spotify ? "Duration" : "Total Time"
        let milliseconds = (info[lengthKey] as? NSNumber)?.doubleValue ?? 0
        let id: String = switch player {
        case .spotify: info["Track ID"] as? String ?? title + artist
        case .appleMusic: (info["PersistentID"] as? NSNumber)?.stringValue ?? title + artist
        }
        let isPlaying = state == "Playing"

        // Apple Music doesn't say how far in it is, so carry on from what we knew.
        let isSameSong = previous?.player == player && previous?.title == title && previous?.artist == artist
        let position = (info["Playback Position"] as? NSNumber)?.doubleValue
            ?? (isSameSong ? previous?.position(at: now) ?? 0 : 0)
        return Track(player: player, id: isSameSong ? previous!.id : id, title: title, artist: artist,
                     duration: milliseconds / 1000, isPlaying: isPlaying, position: position, measuredAt: now)
    }

    static func script(_ output: String, from player: PlayerApp, now: Date = .now) -> Track? {
        let lines = output.components(separatedBy: "\n")
        guard lines.count == 6, let length = Double(lines[4]), let position = Double(lines[5]) else { return nil }
        return Track(player: player, id: lines[1], title: lines[2], artist: lines[3], duration: length / 1000,
                     isPlaying: lines[0] == "playing", position: position / 1000, measuredAt: now)
    }
}

@Observable
final class MusicMonitor {
    private(set) var track: Track?
    private(set) var artwork: NSImage?
    private(set) var tint: NSColor = .white
    /// Stays true for a few seconds after pausing, so the island doesn't vanish mid-thought.
    private(set) var isLive = false
    private(set) var permissions: [PlayerApp: PlayerApp.Permission] = [:]
    /// Players Islo is connecting to or restarting right now.
    private(set) var busy: Set<PlayerApp> = []

    @ObservationIgnored var onTrackChange: ((Track) -> Void)?
    @ObservationIgnored private var retireTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    func start() {
        for player in PlayerApp.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: player.changeNotification, object: nil, queue: .main
            ) { [weak self] note in
                let track = TrackParser.notification(note.userInfo as? [String: Any] ?? [:], from: player, previous: nil)
                let hasPosition = note.userInfo?["Playback Position"] != nil
                MainActor.assumeIsolated { self?.received(track, from: player, hasPosition: hasPosition) }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, let track = self.track, track.player.bundleID == id else { return }
                self.apply(nil)
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, let player = PlayerApp.allCases.first(where: { $0.bundleID == id }) else { return }
                Task { await self.meet(player) }
            }
        }
        Task { await refresh() }
    }

    /// Asks running players directly. Skipped until permission exists, so no prompt appears out of nowhere.
    /// Opening the page again while it's still asking waits for the same answer.
    func refresh() async {
        if let refreshTask { return await refreshTask.value }
        let task = Task { await askPlayers() }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    /// Waits until a player that was just opened answers.
    private func meet(_ player: PlayerApp) async {
        repeat {
            try? await Task.sleep(for: .seconds(1))
            await refresh()
        } while player.isStarting && (permissions[player] == nil || permissions[player] == .notRunning)
    }

    private func askPlayers() async {
        var found: [Track] = []
        for player in PlayerApp.allCases {
            let permission = await player.permission(asking: false)
            permissions[player] = permission == .silent && player.isStarting ? nil : permission
            guard permission == .granted, let output = await player.run(player.statusScript),
                  let track = TrackParser.script(output, from: player) else { continue }
            found.append(track)
        }
        if let best = found.first(where: \.isPlaying) ?? found.first(where: { $0.player == track?.player }) ?? found.first {
            apply(best, announces: false)
        }
    }

    // MARK: Controls

    func playPause() {
        guard let player = track?.player ?? PlayerApp.allCases.first(where: \.isRunning) else { return }
        control(player, "playpause")
    }

    func next() { if let player = track?.player { control(player, "next track") } }
    func previous() { if let player = track?.player { control(player, "previous track") } }

    func seek(to seconds: TimeInterval) {
        guard var track else { return }
        (track.position, track.measuredAt) = (seconds, .now)
        self.track = track
        control(track.player, "set player position to \(Int(seconds))")
    }

    /// Shows the macOS permission prompt, then loads the current song.
    func connect(_ player: PlayerApp) {
        guard busy.insert(player).inserted else { return }
        Task {
            _ = await allowed(player)
            await refresh()
            busy.remove(player)
        }
    }

    /// Closes a player that has stopped answering and opens it again.
    func restart(_ player: PlayerApp) {
        guard let url = player.url, busy.insert(player).inserted else { return }
        Task {
            await AppRestart.run(player.processes, from: url)
            permissions[player] = nil
            await meet(player)
            busy.remove(player)
        }
    }

    /// Checks quietly first: that takes three seconds at most, and the prompt is only needed the first time.
    private func allowed(_ player: PlayerApp) async -> Bool {
        var permission = await player.permission(asking: false)
        if permission == .undecided { permission = await player.permission(asking: true) }
        permissions[player] = permission
        return permission == .granted
    }

    private func control(_ player: PlayerApp, _ command: String) {
        Task {
            guard await allowed(player) else { return }
            _ = await player.run(command)
        }
    }

    // MARK: Updates

    private func received(_ parsed: Track?, from player: PlayerApp, hasPosition: Bool) {
        // A paused player shouldn't replace the one you're listening to.
        if let current = track, current.player != player, current.isPlaying, parsed?.isPlaying != true { return }
        guard var new = parsed else {
            if track?.player == player { apply(nil) }
            return
        }
        if let current = track, current.player == player, current.title == new.title, current.artist == new.artist {
            new.id = current.id
            if !hasPosition { new.position = current.position(at: new.measuredAt) }
        }
        apply(new)
    }

    private func apply(_ new: Track?, announces: Bool = true) {
        let old = track
        track = new
        retireTask?.cancel()

        guard let new else {
            isLive = false
            artwork = nil
            return
        }
        if new.isPlaying {
            isLive = true
        } else if isLive {
            retireTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(12))
                if !Task.isCancelled { self?.isLive = false }
            }
        }

        let isNewSong = old?.title != new.title || old?.artist != new.artist
        guard isNewSong else { return }
        if announces && new.isPlaying { onTrackChange?(new) }
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            let data = await ArtworkFinder.data(for: new)
            guard let self, !Task.isCancelled else { return }
            let image = data.flatMap(NSImage.init(data:))
            artwork = image
            tint = image?.vividColor ?? .white
        }
    }

    #if DEBUG
    func simulate(_ track: Track?) { apply(track) }
    func simulate(_ permission: PlayerApp.Permission?, busy isBusy: Bool, for player: PlayerApp) {
        permissions[player] = permission
        if isBusy { busy.insert(player) } else { busy.remove(player) }
    }
    #endif
}

/// Closes an app, even one that has stopped listening, and opens it again behind the others.
enum AppRestart {
    static func run(_ apps: [NSRunningApplication], from url: URL) async {
        apps.forEach { $0.terminate() }
        // It may not hear that either, so it doesn't get long.
        if await !closed(apps) {
            apps.forEach { $0.forceTerminate() }
            _ = await closed(apps)
        }
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: quietly)
    }

    private static func closed(_ apps: [NSRunningApplication]) async -> Bool {
        for _ in 0..<30 where !apps.allSatisfy(\.isTerminated) { try? await Task.sleep(for: .milliseconds(100)) }
        return apps.allSatisfy(\.isTerminated)
    }
}

/// Finds cover art from free, keyless sources.
nonisolated enum ArtworkFinder {
    private struct SpotifyEmbed: Decodable { var thumbnail_url: URL }
    private struct StoreSearch: Decodable {
        struct Result: Decodable { var artworkUrl100: String? }
        var results: [Result]
    }

    @concurrent
    static func data(for track: Track) async -> Data? {
        guard let url = await imageURL(for: track) else { return nil }
        return try? await URLSession.shared.data(from: url).0
    }

    private static func imageURL(for track: Track) async -> URL? {
        switch track.player {
        case .spotify where track.id.hasPrefix("spotify:track:") || track.id.hasPrefix("spotify:episode:"):
            var parts = URLComponents(string: "https://open.spotify.com/oembed")!
            parts.queryItems = [URLQueryItem(name: "url", value: track.id)]
            guard let data = try? await URLSession.shared.data(from: parts.url!).0 else { return nil }
            return try? JSONDecoder().decode(SpotifyEmbed.self, from: data).thumbnail_url
        case .spotify, .appleMusic:
            var parts = URLComponents(string: "https://itunes.apple.com/search")!
            parts.queryItems = [URLQueryItem(name: "term", value: "\(track.title) \(track.artist)"),
                                URLQueryItem(name: "media", value: "music"), URLQueryItem(name: "limit", value: "1")]
            guard let data = try? await URLSession.shared.data(from: parts.url!).0,
                  let small = try? JSONDecoder().decode(StoreSearch.self, from: data).results.first?.artworkUrl100 else { return nil }
            return URL(string: small.replacingOccurrences(of: "100x100", with: "300x300"))
        }
    }
}

extension NSImage {
    /// The liveliest color in the picture, bright enough to read on black.
    var vividColor: NSColor? {
        let side = 20
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()

        var (red, green, blue, weight) = (0.0, 0.0, 0.0, 0.0)
        for x in 0..<side {
            for y in 0..<side {
                guard let color = bitmap.colorAt(x: x, y: y) else { continue }
                let w = pow(color.saturationComponent * color.brightnessComponent, 2) + 0.0001
                red += color.redComponent * w; green += color.greenComponent * w; blue += color.blueComponent * w
                weight += w
            }
        }
        let mean = NSColor(deviceRed: red / weight, green: green / weight, blue: blue / weight, alpha: 1)
        return NSColor(hue: mean.hueComponent, saturation: min(mean.saturationComponent, 0.75),
                       brightness: max(mean.brightnessComponent, 0.85), alpha: 1)
    }
}
