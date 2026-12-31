import SwiftUI

/// The line being sung, with the next one under it.
struct LyricsView: View {
    let lyrics: LyricsStore
    let track: Track

    static let height: CGFloat = 64

    var body: some View {
        Group {
            switch lyrics.state {
            case .off, .searching: note(L("Looking for the lyrics…"))
            case .failed: note(L("Couldn't get the lyrics. Check your connection."))
            case .found(.missing): note(L("No lyrics for this one"))
            case .found(.instrumental): note(L("Instrumental"))
            case .found(.synced(let lines)): synced(lines)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height - 10, alignment: .top)
        .padding(.horizontal, 28)
        .animation(Motion.morph, value: lyrics.state)
        .onAppear { lyrics.follow(track, isOn: true) }
        .onChange(of: track.title + track.artist) { lyrics.follow(track, isOn: true) }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.secondary).padding(.top, 14).transition(.blurReplace)
    }

    private func synced(_ lines: [LyricLine]) -> some View {
        TimelineView(.animation(minimumInterval: 0.2, paused: !track.isPlaying)) { context in
            let index = Lyrics.index(at: track.position(at: context.date), in: lines) ?? -1
            VStack(spacing: 4) {
                ForEach(max(index, 0)..<min(max(index, 0) + 2, lines.count), id: \.self) { i in
                    let isNow = i == index
                    Text(lines[i].text.isEmpty ? "♪" : lines[i].text)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(isNow ? Palette.accent : .white.opacity(0.4))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .scaleEffect(isNow ? 1 : 0.88)
                        .transition(.asymmetric(insertion: .offset(y: 14).combined(with: .opacity), removal: .offset(y: -14).combined(with: .opacity)))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 5)
            .animation(Motion.morph, value: index)
        }
        .transition(.blurReplace)
    }
}
