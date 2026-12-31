import Foundation

/// Battery levels that macOS lists in System Information. Apple reports them for AirPods and Beats; many others don't share theirs.
nonisolated struct HeadphoneBattery: Equatable, Sendable {
    var left: Int?
    var right: Int?
    var `case`: Int?
    var single: Int?

    /// The number worth showing: the emptier earbud, because that one runs out first.
    var lowest: Int? { [left, right].compactMap { $0 }.min() ?? single }

    static func read(for name: String) async -> HeadphoneBattery? {
        let data = await Task.detached { () -> Data? in
            let process = Process(), output = Pipe()
            process.executableURL = URL(filePath: "/usr/sbin/system_profiler")
            process.arguments = ["SPBluetoothDataType", "-json"]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            return try? output.fileHandleForReading.readToEnd()
        }.value
        return data.flatMap { parse($0, name: name) }
    }

    static func parse(_ data: Data, name: String) -> HeadphoneBattery? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
        let connected = sections.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }
        guard let device = connected.compactMap({ $0[name] as? [String: Any] }).first else { return nil }
        func level(_ part: String) -> Int? {
            (device["device_batteryLevel\(part)"] as? String).flatMap { Int($0.filter(\.isNumber)) }
        }
        let result = HeadphoneBattery(left: level("Left"), right: level("Right"), case: level("Case"), single: level("Main"))
        return result == HeadphoneBattery() ? nil : result
    }
}
