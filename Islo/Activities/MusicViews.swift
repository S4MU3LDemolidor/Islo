import SwiftUI

struct ArtworkView: View {
    let music: MusicMonitor
    let side: CGFloat
    var isRound = false

    var body: some View {
        ZStack {
            if let artwork = music.artwork {
                Image(nsImage: artwork).resizable().aspectRatio(contentMode: .fill)
                    .id(ObjectIdentifier(artwork))
                    .transition(.blurReplace)
            } else {
                Rectangle().fill(Color.white.opacity(0.16))
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: side * 0.42, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: isRound ? side / 2 : side * 0.22, style: .continuous))
        .animation(Motion.morph, value: music.artwork)
        .accessibilityHidden(true)
    }
}

/// Album art and bars live above the changing content, so they glide from the closed island into the card
/// instead of fading out in one place and in at another.
struct MusicHero: View {
    let model: IslandModel

    private struct Placement {
        var side: CGFloat
        var art: CGPoint
        /// Distance of the bars from the island's top-right corner.
        var bars: CGPoint
    }

    private var placement: Placement? {
        let ear = model.earWidth(.music)
        let height = model.metrics.closedSize.height
        let bars = EqualizerBars.size
        switch model.face {
        case .alert(.nowPlaying) where model.metrics.style == .pill:
            return Placement(side: 26, art: CGPoint(x: 9, y: 6), bars: CGPoint(x: -14, y: 11))
        case .compact(.music), .alert(.nowPlaying):
            let side = min(24, height - 6)
            let y = (height - side) / 2
            return Placement(side: side, art: CGPoint(x: (ear - side) / 2 + 2, y: y),
                             bars: CGPoint(x: -(ear - bars.width) / 2 - 2, y: (height - bars.height) / 2))
        case .open(.music) where model.core.music.track != nil:
            return Placement(side: 96, art: CGPoint(x: 24, y: model.metrics.stripHeight + 12),
                             bars: CGPoint(x: -28, y: model.metrics.stripHeight + 20))
        default:
            return nil
        }
    }

    var body: some View {
        let music = model.core.music
        ZStack {
            if let place = placement {
                ArtworkView(music: music, side: place.side)
                    .shadow(color: Color(nsColor: music.tint).opacity(place.side > 50 ? 0.35 : 0), radius: 14)
                    .scaleEffect(place.side > 50 && music.track?.isPlaying == false ? 0.88 : 1)
                    .animation(Motion.morph, value: music.track?.isPlaying)
                    .offset(x: place.art.x, y: place.art.y)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .transition(.opacity.combined(with: .scale(scale: 0.6, anchor: .topLeading)))
                EqualizerBars(isPlaying: music.track?.isPlaying == true, color: music.tint)
                    .frame(width: EqualizerBars.size.width, height: EqualizerBars.size.height)
                    .offset(x: place.bars.x, y: place.bars.y)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .allowsHitTesting(false)
    }
}

struct MusicCard: View {
    let model: IslandModel

    private var music: MusicMonitor { model.core.music }

    var body: some View {
        Group {
            if let track = music.track {
                VStack(spacing: 0) {
                    player(track).frame(height: 128, alignment: .top)
                    if model.showsLyrics { LyricsView(lyrics: model.core.lyrics, track: track).transition(.opacity) }
                }
            } else {
                empty
            }
        }
        .task { await music.refresh() }
    }

    private func player(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                Text(track.artist).font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            .lineLimit(1)
            .contentTransition(.interpolate)
            .padding(.trailing, 34)
            .animation(Motion.morph, value: track.title)

            Scrubber(music: music, track: track).padding(.top, 9)

            HStack(spacing: 26) {
                control("backward.fill", L("Previous"), size: 17) { music.previous() }
                control(track.isPlaying ? "pause.fill" : "play.fill", track.isPlaying ? L("Pause") : L("Play"), size: 25) { music.playPause() }
                control("forward.fill", L("Next"), size: 17) { music.next() }
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) { lyricsButton }
            .padding(.top, 4)
            .overlay(alignment: .bottom) {
                switch music.permissions[track.player] {
                case .denied: PermissionHint(player: track.player).offset(y: 14)
                case .silent: RestartHint(player: track.player, music: music).offset(y: 14)
                default: EmptyView()
                }
            }
        }
        .padding(.leading, 24 + 96 + 18)
        .padding(.trailing, 28)
        .padding(.top, 11)
    }

    private var lyricsButton: some View {
        let settings = model.core.settings
        return Button { withAnimation(Motion.morph) { settings.showsLyrics.toggle() } } label: {
            Image(systemName: settings.showsLyrics ? "quote.bubble.fill" : "quote.bubble")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(settings.showsLyrics ? Palette.accent : .white.opacity(0.5))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityLabel(L("Lyrics"))
        .accessibilityAddTraits(settings.showsLyrics ? .isSelected : [])
        .help(settings.showsLyrics ? L("Hide the lyrics") : L("Show the lyrics"))
        .offset(x: 6)
    }

    private func control(_ symbol: String, _ label: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace.downUp))
                .frame(width: 40, height: 32)
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityLabel(label)
    }

    private var empty: some View {
        let busy = PlayerApp.allCases.first(where: music.busy.contains)
        let running = busy ?? PlayerApp.allCases.first { $0.isRunning && music.permissions[$0] != .granted }
        let isSilent = busy == nil && running.map { music.permissions[$0] == .silent } == true
        return VStack(spacing: 12) {
            Text(running.map { isSilent ? L("\($0.displayName) isn't answering") : L("\($0.displayName) is open") } ?? L("Nothing playing"))
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            HStack(spacing: 8) {
                if let running {
                    switch music.permissions[running] {
                    case _ where busy != nil: Connecting()
                    case .denied: PermissionHint(player: running)
                    case .silent: PillButton(L("Restart \(running.displayName)"), tint: Palette.green) { music.restart(running) }
                    case .undecided: PillButton(L("Connect \(running.displayName)"), tint: Palette.green) { music.connect(running) }
                    default: Connecting() // Still asking.
                    }
                } else {
                    ForEach(PlayerApp.allCases.filter { $0.url != nil }, id: \.self) { player in
                        PillButton(L("Open \(player.displayName)")) {
                            if let url = player.url { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 26)
    }
}

struct PermissionHint: View {
    let player: PlayerApp

    var body: some View {
        Button(L("Allow Islo to control \(player.displayName) in System Settings")) {
            SystemSettings.open(.automation)
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(Palette.yellow)
    }
}

/// Under the song, when its player has stopped answering and the buttons do nothing.
private struct RestartHint: View {
    let player: PlayerApp
    let music: MusicMonitor

    var body: some View {
        if music.busy.contains(player) {
            Text(L("Connecting…")).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.secondary)
        } else {
            Button(L("\(player.displayName) isn't answering. Click to restart it.")) { music.restart(player) }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.yellow)
        }
    }
}

private struct Connecting: View {
    var body: some View {
        HStack(spacing: 7) {
            ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
            Text(L("Connecting…")).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.secondary)
        }
        .frame(height: 30)
    }
}

struct PillButton: View {
    let title: String
    var tint: Color?
    let action: () -> Void

    init(_ title: String, tint: Color? = nil, action: @escaping () -> Void) {
        (self.title, self.tint, self.action) = (title, tint, action)
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(tint == nil ? .white : .black)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(tint ?? .white.opacity(0.16), in: .capsule)
        }
        .buttonStyle(IslandButtonStyle())
    }
}

/// Song position. Drag anywhere on it to jump.
private struct Scrubber: View {
    let music: MusicMonitor
    let track: Track
    @State private var dragged: Double?

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: !track.isPlaying && dragged == nil)) { context in
            let position = dragged.map { $0 * track.duration } ?? track.position(at: context.date)
            let fraction = track.duration > 0 ? position / track.duration : 0
            HStack(spacing: 8) {
                time(Format.clock(position.rounded(.down)))
                GeometryReader { box in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(.white.opacity(dragged == nil ? 0.8 : 1)).frame(width: max(5, box.size.width * fraction))
                    }
                    .frame(height: dragged == nil ? 5 : 9)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { dragged = min(max(0, $0.location.x / box.size.width), 1) }
                            .onEnded { _ in
                                if let dragged { music.seek(to: dragged * track.duration) }
                                dragged = nil
                            })
                }
                time("-" + Format.clock(track.duration - position))
            }
        }
        .frame(height: 14)
        .animation(Motion.press, value: dragged == nil)
        .accessibilityElement()
        .accessibilityLabel(L("Song position"))
        .accessibilityValue(Format.clock(track.position(at: .now)))
    }

    private func time(_ text: String) -> some View {
        Text(text).font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(Palette.secondary).fixedSize()
    }
}
