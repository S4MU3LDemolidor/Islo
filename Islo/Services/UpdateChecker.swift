import AppKit
import Observation

nonisolated struct Release: Hashable, Sendable {
    var version: String
    /// What's new, on GitHub.
    var page: URL
    var download: URL
}

/// Looks for a newer Islo on GitHub once a day.
@Observable
final class UpdateChecker {
    private(set) var newer: Release?
    private(set) var isChecking = false
    /// The last check you asked for: true when it worked.
    private(set) var lastCheck: Bool?

    @ObservationIgnored var onNew: ((Release) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let current: String
    @ObservationIgnored private var updates: Task<Void, Never>?

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    init(defaults: UserDefaults = .standard, current: String = UpdateChecker.version) {
        (self.defaults, self.current) = (defaults, current)
    }

    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            // Not while the Mac is still busy starting up.
            try? await Task.sleep(for: .seconds(20), tolerance: .seconds(10))
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: .seconds(24 * 3600), tolerance: .seconds(3600))
            }
        }
    }

    func stop() {
        updates?.cancel()
        updates = nil
        newer = nil
    }

    func check() async {
        isChecking = true
        defer { isChecking = false }
        let url = URL(string: "https://api.github.com/repos/S4MU3LDemolidor/Islo/releases/latest")!
        guard let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)),
              let latest = Self.parse(data) else { return lastCheck = false }
        lastCheck = true
        found(latest)
    }

    /// Each version is announced once. After that it waits in Settings.
    func found(_ latest: Release) {
        guard Self.isNewer(latest.version, than: current) else { return newer = nil }
        newer = latest
        guard defaults.string(forKey: "update.announced") != latest.version else { return }
        defaults.set(latest.version, forKey: "update.announced")
        onNew?(latest)
    }

    private nonisolated struct Answer: Decodable {
        struct Asset: Decodable { var name: String, browser_download_url: URL }
        var tag_name: String, html_url: URL, assets: [Asset]
    }

    nonisolated static func parse(_ data: Data) -> Release? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        let isOurs = { (url: URL) in url.scheme == "https" && url.host() == "github.com" }
        guard isOurs(answer.html_url) else { return nil }
        let file = answer.assets.first { $0.name.hasSuffix(".dmg") && isOurs($0.browser_download_url) }
        return Release(version: String(answer.tag_name.trimmingPrefix("v")), page: answer.html_url, download: file?.browser_download_url ?? answer.html_url)
    }

    /// 1.10 is newer than 1.9, and 1.7 is the same as 1.7.0.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let (a, b) = (a.split(separator: ".").map { Int($0) ?? 0 }, b.split(separator: ".").map { Int($0) ?? 0 })
        for i in 0..<max(a.count, b.count) {
            let (x, y) = (i < a.count ? a[i] : 0, i < b.count ? b[i] : 0)
            if x != y { return x > y }
        }
        return false
    }
}
