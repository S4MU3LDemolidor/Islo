import Foundation
import Observation

nonisolated struct LyricLine: Equatable, Sendable {
    var time: TimeInterval
    /// Empty between verses, when nobody is singing.
    var text: String
}

nonisolated enum Lyrics: Equatable, Sendable {
    case synced([LyricLine])
    case instrumental
    case missing

    /// Which line is being sung. Nil before the first one.
    static func index(at position: TimeInterval, in lines: [LyricLine]) -> Int? {
        // A touch early reads better than a touch late.
        lines.lastIndex { $0.time <= position + 0.25 }
    }

    /// Reads lines like "[01:02.50] Words". One line can have several times.
    static func parse(_ text: String) -> [LyricLine] {
        let stamp = /\[(\d{1,3}):(\d{2}(?:\.\d{1,3})?)\]/
        return text.split(whereSeparator: \.isNewline).flatMap { line -> [LyricLine] in
            let words = line.replacing(stamp, with: "").trimmingCharacters(in: .whitespaces)
            return line.matches(of: stamp).compactMap { match in
                guard let minutes = Double(match.1), let seconds = Double(match.2) else { return nil }
                return LyricLine(time: minutes * 60 + seconds, text: words)
            }
        }
        .sorted { $0.time < $1.time }
    }
}

/// LRCLIB: a free, open collection of lyrics that needs no key. It gets the song's title, artist and length.
nonisolated enum LyricsAPI {
    struct Song: Decodable {
        var duration: Double?
        var instrumental: Bool?
        var syncedLyrics: String?
    }

    @concurrent
    static func lyrics(title: String, artist: String, duration: TimeInterval) async throws -> Lyrics {
        let exact = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist),
                     URLQueryItem(name: "duration", value: String(Int(duration.rounded())))]
        if let data = try await get("api/get", exact), let found = best([try JSONDecoder().decode(Song.self, from: data)], duration: duration) { return found }
        let loose = [URLQueryItem(name: "track_name", value: plain(title)), URLQueryItem(name: "artist_name", value: artist)]
        guard let data = try await get("api/search", loose) else { return .missing }
        return best(try JSONDecoder().decode([Song].self, from: data), duration: duration) ?? .missing
    }

    /// The version closest in length, because the lines of a live version come at other times.
    static func best(_ songs: [Song], duration: TimeInterval) -> Lyrics? {
        let near = songs.filter { song in song.duration.map { abs($0 - duration) < 4 } ?? false }
            .sorted { abs($0.duration! - duration) < abs($1.duration! - duration) }
        for song in near {
            let lines = Lyrics.parse(song.syncedLyrics ?? "")
            if lines.count > 1 { return .synced(lines) }
        }
        return near.contains { $0.instrumental == true } ? .instrumental : nil
    }

    /// "Song - Remastered 2011" and "Song (feat. Someone)" are both "Song".
    static func plain(_ title: String) -> String {
        let short = title.replacing(/\s+-\s+.*$/, with: "").replacing(/\s*[\(\[].*[\)\]]\s*$/, with: "")
        return short.isEmpty ? title : short
    }

    private static func get(_ path: String, _ query: [URLQueryItem]) async throws -> Data? {
        let url = URL(string: "https://lrclib.net")!.appending(path: path).appending(queryItems: query)
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15))
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 404: return nil
        default: throw URLError(.badServerResponse)
        }
    }
}

/// Lyrics for the song that's playing, looked up only while they're switched on.
@Observable
final class LyricsStore {
    enum State: Equatable { case off, searching, found(Lyrics), failed }

    private(set) var state = State.off

    @ObservationIgnored private var song = ""
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var known: [String: Lyrics] = [:]
    @ObservationIgnored var find: (Track) async throws -> Lyrics = {
        try await LyricsAPI.lyrics(title: $0.title, artist: $0.artist, duration: $0.duration)
    }

    func follow(_ track: Track?, isOn: Bool) {
        guard isOn, let track, track.duration > 0 else {
            search?.cancel()
            (song, state) = ("", .off)
            return
        }
        let new = "\(track.title)\n\(track.artist)"
        guard new != song || state == .failed else { return }
        song = new
        search?.cancel()
        if let lyrics = known[new] { return state = .found(lyrics) }
        state = .searching
        search = Task { [weak self] in
            // Skipping through songs shouldn't look every one of them up.
            try? await Task.sleep(for: .seconds(0.4))
            guard !Task.isCancelled, let self else { return }
            let lyrics = try? await find(track)
            guard !Task.isCancelled, song == new else { return }
            if let lyrics {
                if known.count > 40 { known = [:] }
                known[new] = lyrics
            }
            state = lyrics.map { .found($0) } ?? .failed
        }
    }
}
