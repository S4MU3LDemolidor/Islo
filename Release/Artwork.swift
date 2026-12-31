// Draws the app icon and the .dmg background.
// Usage: swiftc Artwork.swift -o artwork && ./artwork <appiconset folder> <background folder>
import AppKit
import SwiftUI

func rgb(_ hex: UInt32) -> Color {
    Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
}

struct Island: View {
    /// Small icons get a bigger island with fewer, thicker parts, so it stays readable.
    var isSmall: Bool

    var body: some View {
        let ring: CGFloat = isSmall ? 158 : 118
        let stroke: CGFloat = isSmall ? 44 : 26
        let bars: [CGFloat] = isSmall ? [92, 176, 118] : [54, 116, 78, 128, 62]
        ZStack {
            Capsule().fill(.black)
            HStack {
                ZStack {
                    Circle().stroke(rgb(0xFF9F1C).opacity(0.28), lineWidth: stroke)
                    Circle().trim(from: 0, to: 0.76)
                        .stroke(rgb(0xFF9F1C), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: ring, height: ring)
                Spacer()
                HStack(spacing: isSmall ? 24 : 15) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { bar in
                        Capsule().fill(rgb(0x34D96B)).frame(width: isSmall ? 40 : 20, height: bar.element)
                    }
                }
            }
            .padding(.horizontal, isSmall ? 84 : 62)
        }
        .frame(width: isSmall ? 744 : 664, height: isSmall ? 344 : 236)
        .shadow(color: .black.opacity(isSmall ? 0.25 : 0.4), radius: 34, y: 26)
    }
}

struct AppIcon: View {
    var isSmall = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 186, style: .continuous)
        ZStack {
            LinearGradient(colors: [rgb(0xF4F6F9), rgb(0xB4BECB)], startPoint: .top, endPoint: .bottom)
            Island(isSmall: isSmall)
        }
        .frame(width: 824, height: 824)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 5)
        }
        .background { shape.fill(.black.opacity(0.35)).blur(radius: 14).offset(y: 12) }
        .frame(width: 1024, height: 1024)
    }
}

struct InstallBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [rgb(0xF4F6F9), rgb(0xCBD3DD)], startPoint: .top, endPoint: .bottom)
            Text("Drag Islo into Applications")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.black.opacity(0.75))
                .position(x: 300, y: 62)
            Image(systemName: "arrow.right")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.black.opacity(0.3))
                .position(x: 300, y: 196)
        }
        .frame(width: 600, height: 400)
    }
}

@MainActor
func write(_ view: some View, scale: CGFloat, to path: String) {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    let data = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
    try! data.write(to: URL(filePath: path))
}

@main
struct Artwork {
    @MainActor
    static func main() throws {
        let (icons, background) = (CommandLine.arguments[1], CommandLine.arguments[2])
        var images: [[String: String]] = []
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
                write(AppIcon(isSmall: size * scale <= 64), scale: CGFloat(size * scale) / 1024, to: "\(icons)/\(name)")
                images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
            }
        }
        let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
        try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]).write(to: URL(filePath: icons + "/Contents.json"))
        write(InstallBackground(), scale: 1, to: background + "/background.png")
        write(InstallBackground(), scale: 2, to: background + "/background@2x.png")
    }
}
