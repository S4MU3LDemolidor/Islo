import Darwin
import Foundation

/// Reads the Mac's own counters. Everything here is safe to call away from the main thread.
nonisolated enum SystemProbe {
    // MARK: Memory

    enum Pressure: Int, Sendable { case normal = 1, high = 2, critical = 4 }

    struct Memory: Equatable, Sendable {
        var used: UInt64
        var total: UInt64
        var pressure: Pressure
        var share: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }
    }

    /// The same sum as "Memory Used" in Activity Monitor: apps, plus what macOS can't move, plus what it has compressed.
    static func memory() -> Memory? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let apps = UInt64(stats.internal_page_count) - min(UInt64(stats.purgeable_count), UInt64(stats.internal_page_count))
        let pages = apps + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return Memory(used: pages * UInt64(getpagesize()), total: ProcessInfo.processInfo.physicalMemory,
                      pressure: Pressure(rawValue: Int(number("kern.memorystatus_vm_pressure_level") ?? 1)) ?? .normal)
    }

    private static func number(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 ? value : nil
    }

    // MARK: Processor

    struct Ticks: Equatable, Sendable {
        var busy: UInt32
        var idle: UInt32

        /// How busy the processor was since an earlier reading. The counters wrap around, so the subtraction does too.
        func load(since old: Ticks) -> Double? {
            let busy = Double(busy &- old.busy), idle = Double(idle &- old.idle)
            return busy + idle > 0 ? busy / (busy + idle) : nil
        }
    }

    static func ticks() -> Ticks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        return Ticks(busy: user &+ system &+ nice, idle: idle)
    }

    // MARK: Storage

    struct Storage: Equatable, Sendable {
        var used: Int64
        var total: Int64
        var free: Int64 { total - used }
        var share: Double { total > 0 ? Double(used) / Double(total) : 0 }
    }

    /// Counts space macOS can clear by itself as free, the way System Settings and Finder do.
    static func storage() -> Storage? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(filePath: "/").resourceValues(forKeys: keys), let total = values.volumeTotalCapacity,
              let free = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return Storage(used: Int64(total) - free, total: Int64(total))
    }

    // MARK: Network

    struct Traffic: Equatable, Sendable {
        var received: UInt64
        var sent: UInt64
    }

    /// Bytes since the Mac started, over Wi-Fi and cable. VPN traffic travels over those too, so it isn't counted twice.
    static func traffic() -> Traffic? {
        var query: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&query, 6, nil, &size, nil, 0) == 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, 6, &buffer, &size, nil, 0) == 0 else { return nil }
        var total = Traffic(received: 0, sent: 0)
        buffer.withUnsafeBytes { bytes in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= size {
                let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= size {
                    let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(message.ifm_index), &name) != nil, name[0] == 101, name[1] == 110 { // "en"
                        total.received += message.ifm_data.ifi_ibytes
                        total.sent += message.ifm_data.ifi_obytes
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return total
    }

    // MARK: Apps

    struct AppUsage: Identifiable, Equatable, Sendable {
        var name: String
        /// Where to find the icon. Nil for things that aren't apps.
        var path: String?
        var memory: UInt64
        var id: String { path ?? name }
    }

    /// The apps using the most memory, each counted together with its helpers.
    static func heaviestApps(limit: Int) -> [AppUsage] {
        var ids = [pid_t](repeating: 0, count: 4096)
        let count = Int(proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size)))
        var totals: [String: AppUsage] = [:]
        for id in ids.prefix(max(0, count)) where id > 0 {
            var usage = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &usage) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(id, RUSAGE_INFO_V4, $0) }
            }
            // macOS keeps other users' processes, including its own, private.
            guard result == 0 else { continue }
            var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard proc_pidpath(id, &path, UInt32(path.count)) > 0 else { continue }
            var app = owner(of: String(decoding: path.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self))
            app.memory = totals[app.id]?.memory ?? 0
            app.memory += usage.ri_phys_footprint
            totals[app.id] = app
        }
        return Array(totals.values.sorted { $0.memory > $1.memory }.prefix(limit))
    }

    /// Helpers live inside their app's folder, so the outermost .app is the one people know.
    static func owner(of path: String) -> AppUsage {
        if path.contains("com.apple.WebKit") { return AppUsage(name: "Safari and web views", path: "/Applications/Safari.app", memory: 0) }
        let parts = path.split(separator: "/")
        if let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) {
            return AppUsage(name: String(parts[index].dropLast(4)), path: "/" + parts[...index].joined(separator: "/"), memory: 0)
        }
        return AppUsage(name: String(parts.last ?? "Unknown"), path: nil, memory: 0)
    }

    // MARK: Battery

    struct BatteryHealth: Equatable, Sendable {
        var capacity: String?
        var cycles: Int?
        var needsService: Bool
    }

    /// Asks System Information, so the number is the one macOS shows in Battery settings.
    static func batteryHealth() -> BatteryHealth? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/usr/sbin/system_profiler")
        process.arguments = ["SPPowerDataType", "-json"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil, let data = try? output.fileHandleForReading.readToEnd() else { return nil }
        return parseHealth(data)
    }

    static func parseHealth(_ data: Data) -> BatteryHealth? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPPowerDataType"] as? [[String: Any]],
              let health = sections.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first else { return nil }
        let condition = health["sppower_battery_health"] as? String
        return BatteryHealth(capacity: health["sppower_battery_health_maximum_capacity"] as? String,
                             cycles: health["sppower_battery_cycle_count"] as? Int,
                             needsService: condition != nil && condition != "Good" && condition != "Normal")
    }

    /// When the Mac last started. Time asleep counts, as it does in System Information.
    static func startedAt() -> Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
    }
}
