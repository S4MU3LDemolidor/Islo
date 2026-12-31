import AVFoundation
import SwiftUI

/// The live camera picture, flipped like a mirror.
struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    /// Changes when the camera does, which gives the picture a new connection to flip.
    let cameraID: String?
    let isOn: Bool

    func makeNSView(context: Context) -> PreviewView { PreviewView(session: session) }
    func updateNSView(_ view: PreviewView, context: Context) { view.flip() }

    final class PreviewView: NSView {
        private let preview: AVCaptureVideoPreviewLayer

        init(session: AVCaptureSession) {
            preview = AVCaptureVideoPreviewLayer(session: session)
            super.init(frame: .zero)
            wantsLayer = true
            preview.videoGravity = .resizeAspectFill
            layer?.addSublayer(preview)
        }

        required init?(coder: NSCoder) { fatalError("Not used from Interface Builder") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            preview.frame = bounds
            CATransaction.commit()
        }

        func flip() {
            guard let connection = preview.connection, connection.isVideoMirroringSupported else { return }
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }
}

struct MirrorCard: View {
    let camera: CameraMonitor
    let audio: AudioMonitor
    let calendar: CalendarMonitor
    let onJoin: (CalendarEvent) -> Void

    static let picture = CGSize(width: 272, height: 153)

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            picture
                .frame(width: Self.picture.width, height: Self.picture.height)
                .background(.white.opacity(0.07))
                .clipShape(.rect(cornerRadius: 18, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1)) }
            controls
        }
        .padding(.horizontal, 22)
        .padding(.top, 6)
    }

    // MARK: Picture

    @ViewBuilder
    private var picture: some View {
        ZStack {
            switch camera.state {
            case .off:
                VStack(spacing: 10) {
                    Image(systemName: "person.crop.square").font(.system(size: 30, weight: .light)).foregroundStyle(Palette.secondary)
                    PillButton(L("Turn on camera")) { camera.turnOn() }
                }
                .transition(.blurReplace)
            case .starting:
                ProgressView().controlSize(.small).transition(.opacity)
            case .on:
                CameraPreview(session: camera.worker.session, cameraID: camera.selectedID, isOn: true)
                    .overlay(alignment: .bottomTrailing) { cameraSwitch }
                    .transition(.opacity)
                    .accessibilityLabel(L("Your camera"))
            case .denied:
                message(L("Islo can't use the camera yet."), button: L("Allow in System Settings")) {
                    SystemSettings.open(.camera)
                }
            case .missing:
                message(L("No camera found."), button: L("Try again")) {
                    camera.turnOff()
                    camera.turnOn()
                }
            }
        }
        .animation(Motion.morph, value: camera.state)
    }

    private func message(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
            PillButton(button, action: action)
        }
        .transition(.blurReplace)
    }

    @ViewBuilder
    private var cameraSwitch: some View {
        if camera.cameras.count > 1 {
            Button { camera.selectNext() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 26)
                    .background(.black.opacity(0.55), in: .capsule)
            }
            .buttonStyle(IslandButtonStyle())
            .padding(8)
            .accessibilityLabel(L("Switch camera"))
            .help(L("Switch camera. Now using \(camera.selectedName)."))
        }
    }

    // MARK: Microphone

    private var controls: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 5) {
                Text(audio.microphoneName.isEmpty ? L("No microphone") : audio.microphoneName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                LevelMeter(level: camera.state == .on && !audio.isMicMuted ? camera.level : 0)
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
                    .contentTransition(.interpolate)
            }
            MuteButton(audio: audio)
            Spacer(minLength: 0)
            if let event = calendar.soon, event.link != nil {
                Button { onJoin(event) } label: {
                    Label(calendar.minutesUntilSoon > 0 ? L("Join, in \(calendar.minutesUntilSoon) min") : L("Join now"), systemImage: "video.fill")
                        .labelStyle(.tight)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(Palette.green, in: .capsule)
                }
                .buttonStyle(IslandButtonStyle())
                .help(event.title)
                .transition(.blurReplace)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.picture.height)
        .animation(Motion.morph, value: calendar.soon)
    }

    private var hint: String {
        if audio.isMicMuted { return L("Muted in every app") }
        guard camera.state == .on else { return L("Starts with the camera") }
        return camera.hearsMicrophone ? L("Say something") : L("Not allowed yet")
    }
}

struct MuteButton: View {
    let audio: AudioMonitor

    var body: some View {
        let isMuted = audio.isMicMuted
        Button { withAnimation(Motion.press) { audio.toggleMicMute() } } label: {
            HStack(spacing: 6) {
                Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill").contentTransition(.symbolEffect(.replace))
                Text(isMuted ? L("Unmute") : L("Mute")).contentTransition(.interpolate)
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(isMuted ? Palette.red : .white.opacity(0.16), in: .capsule)
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityLabel(isMuted ? L("Unmute microphone") : L("Mute microphone"))
        .help(isMuted ? L("Unmute the microphone") : L("Mute the microphone in every app"))
    }
}

/// Bars that light up with your voice.
private struct LevelMeter: View {
    let level: Double
    private static let count = 14

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<Self.count, id: \.self) { index in
                let isLit = level * Double(Self.count) > Double(index) + 0.4
                Capsule()
                    .fill(isLit ? (index > 11 ? Palette.yellow : Palette.green) : .white.opacity(0.16))
                    .frame(height: 14)
            }
        }
        .animation(.linear(duration: 0.07), value: level)
        .accessibilityElement()
        .accessibilityLabel(L("Microphone level"))
        .accessibilityValue(level.formatted(.percent.precision(.fractionLength(0))))
    }
}

/// The microphone in the closed island. Clicking it mutes without opening anything.
struct CallMicrophone: View {
    let audio: AudioMonitor
    let size: CGFloat

    var body: some View {
        Button { withAnimation(Motion.press) { audio.toggleMicMute() } } label: {
            Image(systemName: audio.isMicMuted ? "mic.slash.fill" : "mic.fill")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(audio.isMicMuted ? Palette.red : Palette.orange)
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: 26, minHeight: 24)
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityLabel(audio.isMicMuted ? L("Unmute microphone") : L("Mute microphone"))
    }
}

struct CallLength: View {
    let audio: AudioMonitor

    var body: some View {
        if let start = audio.micInUseSince {
            TimelineView(.periodic(from: start, by: 1)) { context in
                Text(Format.clock(context.date.timeIntervalSince(start).rounded(.down)))
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(audio.isMicMuted ? Palette.red : Palette.orange)
            }
        } else {
            Text(L("Muted")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.red)
        }
    }
}

enum SystemSettings: String {
    case camera = "Privacy_Camera", microphone = "Privacy_Microphone", calendars = "Privacy_Calendars"
    case accessibility = "Privacy_Accessibility", automation = "Privacy_Automation"
    case files = "Privacy_FilesAndFolders", pasteboard = "Privacy_Pasteboard"

    static func open(_ pane: SystemSettings) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)")!)
    }
}
