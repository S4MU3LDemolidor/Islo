import AppKit
import Darwin
import Observation

/// Notices new files in a folder, and says so once nothing is writing to them anymore.
final class FolderWatcher {
    let folder: URL
    /// A finished file. `isMade` is false for one that was simply dragged there in Finder.
    var onFile: ((URL, _ isMade: Bool) -> Void)?

    private var source: (any DispatchSourceFileSystemObject)?
    private var known: Set<String> = []
    private var waiting: Set<String> = []
    private var isStopped = false
    private let pace: Duration

    init(folder: URL, pace: Duration = .seconds(1)) { (self.folder, self.pace) = (folder, pace) }

    deinit { source?.cancel() }

    /// Returns false when the folder is gone or macOS won't let Islo look inside.
    /// The first look can make macOS ask you, and it waits for the answer, so it happens away from the island.
    func start() async -> Bool {
        guard let names = await Self.firstLook(folder.path), !isStopped else { return false }
        known = names
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return false }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write], queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.changed() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
        return true
    }

    func stop() {
        isStopped = true
        source?.cancel()
        source = nil
        waiting = []
    }

    @concurrent
    private static func firstLook(_ path: String) async -> Set<String>? { names(in: path) }

    private nonisolated static func names(in path: String) -> Set<String>? {
        (try? FileManager.default.contentsOfDirectory(atPath: path)).map(Set.init)
    }

    private func changed() {
        guard let now = Self.names(in: folder.path) else { return }
        let hadPartial = known.subtracting(now).contains(where: Self.isPartial)
        let new = now.subtracting(known)
        known = now
        for name in new where !Self.isPartial(name) && !waiting.contains(name) {
            waiting.insert(name)
            // A file that lands while you're in Finder was probably put there by you.
            let isByHand = !hadPartial && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
            follow(name, isByHand: isByHand)
        }
    }

    private func follow(_ name: String, isByHand: Bool) {
        let url = folder.appending(path: name, directoryHint: .notDirectory)
        Task { [weak self, pace] in
            var last = -1, isMade = !isByHand
            // A long render can take hours, and it's cheap to keep looking.
            while true {
                guard let self, waiting.contains(name), let size = Self.size(of: url) else { break }
                let isBusy = Self.isBeingWritten(url)
                if last >= 0 && (isBusy || size != last) { isMade = true }
                if size > 0 && size == last && !isBusy {
                    onFile?(url, isMade)
                    break
                }
                last = size
                try? await Task.sleep(for: pace)
            }
            self?.waiting.remove(name)
        }
    }

    /// Nil for folders and for files that are gone.
    private static func size(of url: URL) -> Int? {
        var url = url
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { return nil }
        return values.fileSize
    }

    /// Asks macOS whether any app still has the file open.
    static func isBeingWritten(_ url: URL) -> Bool {
        var apps = [pid_t](repeating: 0, count: 32)
        let excludesObservers = UInt32(2) // PROC_LISTPIDSPATH_EXCLUDE_EVTONLY
        let bytes = proc_listpidspath(UInt32(PROC_ALL_PIDS), 0, url.path, excludesObservers, &apps, Int32(apps.count * MemoryLayout<pid_t>.size))
        return bytes > 0 && apps.prefix(Int(bytes) / MemoryLayout<pid_t>.size).contains { $0 != 0 && $0 != getpid() }
    }

    /// Unfinished downloads, and files apps hide or use only while they work.
    nonisolated static func isPartial(_ name: String) -> Bool {
        let endings = ["crdownload", "download", "part", "partial", "opdownload", "tmp", "temp", "aep~", "lock"]
        return name.hasPrefix(".") || name.hasPrefix("~") || endings.contains((name as NSString).pathExtension.lowercased())
    }

    /// macOS marks every screenshot and screen recording it makes.
    nonisolated static func isScreenshot(_ url: URL) -> Bool {
        getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }
}

/// A download or a render that just finished, or several at once.
nonisolated struct ReadyFile: Hashable, Sendable {
    var url: URL
    var count = 1
}

/// Puts new screenshots on the shelf, and tells you when a file in one of your folders is ready.
@Observable
final class FileNews {
    private(set) var folders: [URL]
    /// Folders macOS won't let Islo look inside, and ones that are gone.
    private(set) var closed: Set<URL> = []
    private(set) var isScreenshotFolderClosed = false

    @ObservationIgnored var onScreenshot: ((URL) -> Void)?
    @ObservationIgnored var onReady: ((ReadyFile) -> Void)?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watchers: [URL: FolderWatcher] = [:]
    @ObservationIgnored private var screenshots: FolderWatcher?
    @ObservationIgnored private var place: NSKeyValueObservation?
    @ObservationIgnored private var batch: [URL] = []
    @ObservationIgnored private var reporting: Task<Void, Never>?
    @ObservationIgnored private let pace: Duration

    init(defaults: UserDefaults = .standard, pace: Duration = .seconds(1)) {
        (self.defaults, self.pace) = (defaults, pace)
        folders = (defaults.object(forKey: "ready.folders") as? [String] ?? []).map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    // MARK: Folders

    func start() { folders.forEach(watch) }

    func add(_ folder: URL) {
        let folder = URL(filePath: folder.standardizedFileURL.path, directoryHint: .isDirectory)
        guard !folders.contains(folder) else { return }
        folders.append(folder)
        save()
        watch(folder)
    }

    func remove(_ folder: URL) {
        folders.removeAll { $0 == folder }
        watchers.removeValue(forKey: folder)?.stop()
        closed.remove(folder)
        save()
    }

    /// Tries the folders that were closed again, for when you've just allowed them.
    func retry() {
        for folder in closed { watch(folder) }
        if isScreenshotFolderClosed { followScreenshots(true) }
    }

    private func save() { defaults.set(folders.map(\.path), forKey: "ready.folders") }

    private func watch(_ folder: URL) {
        watchers.removeValue(forKey: folder)?.stop()
        let watcher = FolderWatcher(folder: folder, pace: pace)
        watcher.onFile = { [weak self] url, isMade in
            if isMade && !FolderWatcher.isScreenshot(url) { self?.finished(url) }
        }
        watchers[folder] = watcher
        Task {
            let isOpen = await watcher.start()
            guard watchers[folder] === watcher else { return }
            if isOpen { closed.remove(folder) } else { closed.insert(folder) }
        }
    }

    /// Files that finish together are told about together.
    private func finished(_ url: URL) {
        batch.append(url)
        reporting?.cancel()
        reporting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled, let self, let last = batch.last else { return }
            onReady?(ReadyFile(url: last, count: batch.count))
            batch = []
        }
    }

    // MARK: Screenshots

    static var screenshotFolder: URL {
        let chosen = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location").map { ($0 as NSString).expandingTildeInPath }
        return chosen.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? .desktopDirectory
    }

    func followScreenshots(_ on: Bool) {
        screenshots?.stop()
        (screenshots, isScreenshotFolderClosed) = (nil, false)
        guard on else { return place = nil }
        let watcher = FolderWatcher(folder: Self.screenshotFolder, pace: .milliseconds(250))
        watcher.onFile = { [weak self] url, _ in if FolderWatcher.isScreenshot(url) { self?.onScreenshot?(url) } }
        screenshots = watcher
        Task {
            let isOpen = await watcher.start()
            if screenshots === watcher { isScreenshotFolderClosed = !isOpen }
        }
        // Another folder can be chosen in the screenshot tool at any time.
        if place == nil {
            place = UserDefaults(suiteName: "com.apple.screencapture")?.observe(\.location) { [weak self] _, _ in
                Task { @MainActor in self?.placeChanged() }
            }
        }
    }

    private func placeChanged() {
        if place != nil && screenshots?.folder != Self.screenshotFolder { followScreenshots(true) }
    }
}

private extension UserDefaults {
    @objc dynamic var location: String? { string(forKey: "location") }
}
