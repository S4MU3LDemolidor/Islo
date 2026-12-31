import AppKit
import Observation
import QuickLookThumbnailing

struct ShelfItem: Identifiable, Equatable {
    let id = UUID()
    var url: URL
    var name: String { url.lastPathComponent }
}

/// Remembers where dropped files are. The files themselves stay where they were.
@Observable
final class ShelfStore {
    enum Target { case shelf, airDrop }

    private(set) var items: [ShelfItem] = []
    private(set) var thumbnails: [UUID: NSImage] = [:]
    /// The part of the card a dragged file is over.
    var target: Target?
    /// A file is being dragged out of the shelf, so the island shouldn't offer to take it back.
    @ObservationIgnored var isDraggingOut = false

    @ObservationIgnored private let defaults: UserDefaults
    /// Pictures dragged from Photos or a browser aren't files yet, so they're saved here.
    @ObservationIgnored private let inbox: URL
    @ObservationIgnored private let downloads = OperationQueue()

    init(defaults: UserDefaults = .standard, inbox: URL? = nil) {
        self.defaults = defaults
        self.inbox = inbox ?? URL.applicationSupportDirectory.appending(path: "\(Bundle.main.bundleIdentifier ?? "Islo")/Shelf")
    }

    func restore() {
        items = (defaults.object(forKey: "shelf.items") as? [Data] ?? []).compactMap(Self.resolve).map { ShelfItem(url: $0) }
    }

    private func save() {
        defaults.set(items.compactMap { try? $0.url.bookmarkData() }, forKey: "shelf.items")
    }

    /// Bookmarks still find a file after it has been moved or renamed.
    private static func resolve(_ bookmark: Data) -> URL? {
        var isStale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale)
    }

    // MARK: Adding and removing

    func add(_ urls: [URL]) {
        var known = Set(items.map(\.url.standardizedFileURL))
        let new = urls.map(\.standardizedFileURL).filter { $0.isFileURL && known.insert($0).inserted }
        guard !new.isEmpty else { return }
        items.append(contentsOf: new.map { ShelfItem(url: $0) })
        save()
        loadThumbnails()
    }

    func take(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        thumbnails[item.id] = nil
        save()
    }

    /// Takes a file off the shelf. The original stays put; a picture that only exists in Islo's folder goes to the Trash.
    func remove(_ item: ShelfItem) {
        take(item)
        if item.url.path.hasPrefix(inbox.path + "/") { NSWorkspace.shared.recycle([item.url]) }
    }

    func clear() { items.forEach(remove) }

    /// Lets go of files that were deleted since the card was last open.
    func cardAppeared() {
        let gone = items.filter { !FileManager.default.fileExists(atPath: $0.url.path) }
        if !gone.isEmpty {
            // Moved files are found again through their bookmarks.
            restore()
            items.removeAll { !FileManager.default.fileExists(atPath: $0.url.path) }
            thumbnails = [:]
            save()
        }
        loadThumbnails()
    }

    private func loadThumbnails() {
        for item in items where thumbnails[item.id] == nil {
            thumbnails[item.id] = NSWorkspace.shared.icon(forFile: item.url.path)
            let request = QLThumbnailGenerator.Request(
                fileAt: item.url, size: CGSize(width: 64, height: 64), scale: 2, representationTypes: .thumbnail)
            Task {
                guard let picture = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage,
                      items.contains(item) else { return }
                thumbnails[item.id] = NSImage(cgImage: picture, size: NSSize(width: picture.width / 2, height: picture.height / 2))
            }
        }
    }

    // MARK: Dropping

    static let dropTypes: [NSPasteboard.PasteboardType] =
        [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    func drop(_ pasteboard: NSPasteboard, on target: Target) -> Bool {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty {
            accept(files, on: target)
            return true
        }
        let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        guard !promises.isEmpty else { return false }
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        for promise in promises {
            promise.receivePromisedFiles(atDestination: inbox, options: [:], operationQueue: downloads) { [weak self] url, error in
                guard error == nil else { return }
                Task { @MainActor in self?.accept([url], on: target) }
            }
        }
        return true
    }

    private func accept(_ files: [URL], on target: Target) {
        switch target {
        case .shelf: add(files)
        case .airDrop: airDrop(files)
        }
    }

    func airDrop(_ files: [URL]) {
        guard !files.isEmpty, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: files) else { return }
        NSApp.activate()
        service.perform(withItems: files)
    }
}
