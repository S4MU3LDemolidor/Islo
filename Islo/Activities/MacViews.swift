import SwiftUI

/// How the Mac is doing, in the style chosen in Settings.
struct MacCard: View {
    let style: MacStyle
    let battery: BatteryMonitor
    let system: SystemMonitor
    /// Switches between a simple style and the detailed one. Nil when there's nothing to switch to.
    var onToggle: (() -> Void)?

    @Namespace private var hero
    /// Rings and lines fill up once, when the card opens, and not again when it changes style.
    @State private var isFilled = false

    var body: some View {
        ZStack(alignment: .top) {
            switch style {
            case .rings: MacRings(stats: stats, isCharging: battery.isCharging, isFilled: isFilled, hero: hero).transition(.swap)
            case .numbers: MacNumbers(stats: stats).transition(.swap)
            case .lines: MacLines(stats: stats, isFilled: isFilled).transition(.swap)
            case .detailed: MacDetails(battery: battery, system: system, hero: hero).transition(.swap)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(.rect)
        .onTapGesture { onToggle?() }
        .accessibilityAction(named: style == .detailed ? L("Show less") : L("Show details")) { onToggle?() }
        .onAppear {
            system.cardAppeared()
            isFilled = true
        }
        .onDisappear { system.cardDisappeared() }
    }

    private var stats: [MacStat] {
        let battery = battery.hasBattery
            ? [MacStat.battery(level: battery.level, isPluggedIn: battery.isPluggedIn, isCharging: battery.isCharging)] : []
        return battery + [.processor(load: system.load, heat: system.heat), .memory(system.memory), .storage(system.storage)]
    }
}

/// Everything: battery, processor, memory, storage, and what's using it.
private struct MacDetails: View {
    let battery: BatteryMonitor
    let system: SystemMonitor
    let hero: Namespace.ID

    var body: some View {
        VStack(spacing: 10) {
            if battery.hasBattery {
                VStack(spacing: 5) {
                    BatteryBar(battery: battery).padding(.horizontal, 10)
                    HStack {
                        Text(battery.statusText).contentTransition(.interpolate)
                        Spacer()
                        if let health { Text(health).foregroundStyle(system.health?.needsService == true ? Palette.yellow : Palette.secondary) }
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                    .padding(.horizontal, 10)
                    .animation(Motion.morph, value: system.health)
                }
            }
            HStack(spacing: 8) {
                Gauge(stat: .processor(load: system.load, heat: system.heat), detail: heat.text, detailTint: heat.tint, hero: hero)
                Gauge(stat: .memory(system.memory), detail: system.memory.map { L("of \(Format.memory($0.total))") },
                      detailTint: memoryTint, hero: hero)
                    .help(memoryHelp)
                Gauge(stat: .storage(system.storage), detail: system.storage.map { L("of \(Format.storage($0.total))") }, hero: hero)
                    .help(system.storage.map { L("\(Format.storage($0.free)) free") } ?? L("Storage"))
            }
            .frame(height: 62)
            HStack(spacing: 8) {
                apps
                network
            }
            .frame(height: 74)
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
    }

    private var health: String? {
        guard let health = system.health else { return nil }
        let parts = [health.capacity.map { L("Health \($0)") }, health.cycles.map { L("\($0) cycles") }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    // MARK: Colours

    private var memoryTint: Color {
        switch system.memory?.pressure {
        case .high: Palette.yellow
        case .critical: Palette.red
        default: Palette.secondary
        }
    }

    private var memoryHelp: String {
        switch system.memory?.pressure {
        case .high: L("Memory is getting tight. Closing an app you aren't using will help.")
        case .critical: L("Memory is nearly full, so your Mac may slow down. Close an app you aren't using.")
        default: L("Your Mac has enough memory for what's open.")
        }
    }

    private var heat: (text: String, tint: Color) {
        switch system.heat {
        case .fair: (L("Warm"), Palette.secondary)
        case .serious: (L("Hot"), Palette.yellow)
        case .critical: (L("Too hot"), Palette.red)
        default: (L("Cool"), Palette.secondary)
        }
    }

    // MARK: Apps and network

    private var apps: some View {
        Button { NSWorkspace.shared.open(URL(filePath: "/System/Applications/Utilities/Activity Monitor.app")) } label: {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(system.apps) { app in
                    HStack(spacing: 6) {
                        Group {
                            if let path = app.path {
                                Image(nsImage: AppIcons.icon(path)).resizable()
                            } else {
                                Image(systemName: "gearshape.fill").resizable().padding(2).foregroundStyle(Palette.secondary)
                            }
                        }
                        .frame(width: 16, height: 16)
                        Text(app.name).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(Format.memory(app.memory)).monospacedDigit().foregroundStyle(Palette.secondary).fixedSize()
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(height: 17)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 12)
            .background(.white.opacity(0.07), in: .rect(cornerRadius: 14, style: .continuous))
            .animation(Motion.morph, value: system.apps.map(\.id))
        }
        .buttonStyle(TileButtonStyle())
        .help(L("The apps using the most memory. Click to open Activity Monitor."))
        .accessibilityLabel(L("Apps using the most memory:") + " " + system.apps.map { "\($0.name), \(Format.memory($0.memory))" }.joined(separator: ". "))
    }

    private var network: some View {
        VStack(alignment: .leading, spacing: 3) {
            row("arrow.down", system.download.map { Format.speed($0) } ?? "–", Palette.green, L("Download"))
            row("arrow.up", system.upload.map { Format.speed($0) } ?? "–", Palette.blue, L("Upload"))
            if let start = system.startedAt {
                row("power", L("On for \(Format.uptime(-start.timeIntervalSinceNow))"), Palette.secondary, L("Uptime"))
            }
        }
        .padding(.horizontal, 12)
        .frame(width: 136)
        .frame(maxHeight: .infinity)
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 14, style: .continuous))
    }

    private func row(_ symbol: String, _ text: String, _ tint: Color, _ label: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(tint).frame(width: 14)
            Text(text).font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.9)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(height: 17)
        .help(label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(text)
    }
}

/// A ring with the amount beside it.
private struct Gauge: View {
    let stat: MacStat
    let detail: String?
    var detailTint = Palette.secondary
    let hero: Namespace.ID

    var body: some View {
        HStack(spacing: 9) {
            StatRing(share: stat.share, tint: stat.tint, lineWidth: 5)
                .matchedGeometryEffect(id: stat.id, in: hero)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(stat.title).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Palette.secondary)
                Text(stat.text).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                Text(detail ?? " ").font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(detailTint)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stat.title)
        .accessibilityValue([stat.text, detail].compactMap { $0 }.joined(separator: " "))
    }
}

/// A gentler press than the round buttons have, for something this wide.
private struct TileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// Small app icons, drawn once and kept, so the page doesn't have to load them again each time it opens.
private enum AppIcons {
    private static var icons: [String: NSImage] = [:]

    static func icon(_ path: String) -> NSImage {
        if let icon = icons[path] { return icon }
        let side = 32.0
        let source = NSWorkspace.shared.icon(forFile: path)
        let icon = NSImage(size: NSSize(width: side, height: side))
        icon.lockFocus()
        source.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        icon.unlockFocus()
        icons[path] = icon
        return icon
    }
}
