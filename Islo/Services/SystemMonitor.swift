import Foundation
import Observation

/// Keeps the Mac's vital signs fresh, but only while someone is looking at them.
@Observable
final class SystemMonitor {
    private(set) var memory: SystemProbe.Memory?
    private(set) var storage: SystemProbe.Storage?
    /// Processor load from 0 to 1. Nil until there are two readings to compare.
    private(set) var load: Double?
    /// Bytes per second.
    private(set) var download: Double?
    private(set) var upload: Double?
    private(set) var apps: [SystemProbe.AppUsage] = []
    private(set) var health: SystemProbe.BatteryHealth?
    private(set) var heat = ProcessInfo.processInfo.thermalState
    let startedAt = SystemProbe.startedAt()

    private struct Reading: Sendable {
        var time = ContinuousClock.now
        var ticks = SystemProbe.ticks()
        var traffic = SystemProbe.traffic()
        var memory = SystemProbe.memory()
    }

    @ObservationIgnored private(set) var watchers = 0
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var last: Reading?

    /// Each screen can show the card, so this counts them.
    func cardAppeared() {
        watchers += 1
        guard updates == nil else { return }
        last = nil
        updates = Task { [weak self] in
            var round = 0
            while !Task.isCancelled {
                await self?.update(round: round)
                // The first two readings come close together, so the processor shows a number right away.
                try? await Task.sleep(for: .seconds(round == 0 ? 0.5 : 2))
                round += 1
            }
        }
    }

    func cardDisappeared() {
        watchers = max(0, watchers - 1)
        guard watchers == 0 else { return }
        updates?.cancel()
        updates = nil
    }

    #if DEBUG
    @ObservationIgnored private var isSimulated = false

    func simulate(load: Double, pressure: SystemProbe.Pressure, storageShare: Double) {
        isSimulated = true
        self.load = load
        memory = SystemProbe.Memory(used: 15_900_000_000, total: 17_179_869_184, pressure: pressure)
        storage = SystemProbe.Storage(used: Int64(245_107_195_904 * storageShare), total: 245_107_195_904)
    }
    #endif

    private func update(round: Int) async {
        #if DEBUG
        if isSimulated { return }
        #endif
        let reading = await Task.detached(priority: .userInitiated) { Reading() }.value
        guard !Task.isCancelled else { return }
        memory = reading.memory
        heat = ProcessInfo.processInfo.thermalState
        if let last {
            if let old = last.ticks, let new = reading.ticks { load = new.load(since: old) ?? load }
            if let old = last.traffic, let new = reading.traffic {
                let seconds = max((reading.time - last.time) / .seconds(1), 0.1)
                // Unplugging an adapter can make the total go down.
                download = Double(new.received - min(old.received, new.received)) / seconds
                upload = Double(new.sent - min(old.sent, new.sent)) / seconds
            }
        }
        last = reading

        // These change slowly or take longer to read.
        if round % 3 == 0 {
            async let apps = Task.detached(priority: .utility) { SystemProbe.heaviestApps(limit: 3) }.value
            async let storage = Task.detached(priority: .utility) { SystemProbe.storage() }.value
            (self.apps, self.storage) = await (apps, storage)
        }
        if health == nil {
            health = await Task.detached(priority: .utility) { SystemProbe.batteryHealth() }.value
        }
    }
}
