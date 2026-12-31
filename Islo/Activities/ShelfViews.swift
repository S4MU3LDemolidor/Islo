import SwiftUI

struct ShelfCard: View {
    let shelf: ShelfStore

    static let airDropWidth: CGFloat = 92

    var body: some View {
        HStack(spacing: 10) {
            files
            airDrop
        }
        .frame(height: 104)
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .animation(Motion.morph, value: shelf.target)
        .animation(Motion.morph, value: shelf.items)
        .onAppear { shelf.cardAppeared() }
    }

    private var files: some View {
        ZStack {
            if shelf.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 22, weight: .medium))
                        .symbolEffect(.bounce, value: shelf.target == .shelf)
                    Text(shelf.target == .shelf ? L("Let go to keep it here") : L("Drag files here to keep them handy"))
                        .font(.system(size: 12, weight: .medium))
                        .contentTransition(.interpolate)
                }
                .foregroundStyle(.white.opacity(shelf.target == .shelf ? 1 : 0.5))
                .transition(.blurReplace)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        if shelf.items.count > 1 { ShelfStack(shelf: shelf) }
                        ForEach(shelf.items) { item in
                            ShelfTile(item: item, shelf: shelf)
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(maxHeight: .infinity)
                }
                .scrollIndicators(.never)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { zone(isTargeted: shelf.target == .shelf, isDashed: shelf.items.isEmpty) }
        .clipShape(.rect(cornerRadius: 18, style: .continuous))
    }

    private var airDrop: some View {
        let isTargeted = shelf.target == .airDrop
        return VStack(spacing: 6) {
            Button { shelf.airDrop(shelf.items.map(\.url)) } label: {
                VStack(spacing: 6) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 22, weight: .medium))
                        .symbolEffect(.bounce, value: isTargeted)
                    Text(L("AirDrop")).font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(isTargeted ? .white : .white.opacity(shelf.items.isEmpty ? 0.4 : 0.9))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(IslandButtonStyle())
            .disabled(shelf.items.isEmpty)
            .help(shelf.items.isEmpty ? L("Drop a file here to AirDrop it") : L("AirDrop everything on the shelf"))
            if !shelf.items.isEmpty {
                Button { shelf.clear() } label: {
                    Text(L("Clear")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity).frame(height: 24)
                        .background(.white.opacity(0.08), in: .capsule)
                }
                .buttonStyle(IslandButtonStyle())
                .padding(.horizontal, 10)
                .padding(.bottom, 9)
                .accessibilityLabel(L("Clear the shelf"))
                .help(L("Empty the shelf. Your files stay where they are."))
                .transition(.opacity)
            }
        }
        .frame(width: Self.airDropWidth)
        .frame(maxHeight: .infinity)
        .background { zone(isTargeted: isTargeted, isDashed: shelf.items.isEmpty) }
    }

    private func zone(isTargeted: Bool, isDashed: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return shape.fill(isTargeted ? Palette.action.opacity(0.35) : .white.opacity(0.07))
            .overlay {
                shape.strokeBorder(isTargeted ? Palette.action : .white.opacity(isDashed ? 0.22 : 0),
                                   style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.2, dash: isDashed && !isTargeted ? [5, 4] : []))
            }
    }
}

private struct ShelfTile: View {
    let item: ShelfItem
    let shelf: ShelfStore
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 4) {
            Thumbnail(image: shelf.thumbnails[item.id]).frame(width: 54, height: 52)
            Text(item.name)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 66)
        }
        .frame(width: 72, height: 84)
        .background(.white.opacity(isHovered ? 0.1 : 0), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay { FileDragSource(items: [item], shelf: shelf) }
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Button { shelf.remove(item) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white)
                }
                .buttonStyle(IslandButtonStyle())
                .padding(3)
                .accessibilityLabel(L("Take \(item.name) off the shelf"))
                .help(L("Take off the shelf. The file stays where it is."))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.press, value: isHovered)
        .onHover { isHovered = $0 }
        .help(item.name)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.name)
    }
}

/// Drags everything at once.
private struct ShelfStack: View {
    let shelf: ShelfStore
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                ForEach(Array(shelf.items.suffix(3).enumerated()), id: \.element.id) { index, item in
                    Thumbnail(image: shelf.thumbnails[item.id])
                        .frame(width: 40, height: 40)
                        .rotationEffect(.degrees(Double(index - 1) * 9))
                        .offset(x: CGFloat(index - 1) * 5)
                }
            }
            .frame(width: 54, height: 52)
            Text(L("All \(shelf.items.count)")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
        }
        .frame(width: 72, height: 84)
        .background(.white.opacity(isHovered ? 0.16 : 0.09), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay { FileDragSource(items: shelf.items, shelf: shelf) }
        .onHover { isHovered = $0 }
        .animation(Motion.press, value: isHovered)
        .help(L("Drag all \(shelf.items.count) files"))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("All \(shelf.items.count) files"))
    }
}

private struct Thumbnail: View {
    let image: NSImage?

    var body: some View {
        if let image {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .clipShape(.rect(cornerRadius: 5, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
        } else {
            Color.clear
        }
    }
}

/// Starts a real file drag, the same kind Finder makes, so any app accepts it.
private struct FileDragSource: NSViewRepresentable {
    let items: [ShelfItem]
    let shelf: ShelfStore

    func makeNSView(context: Context) -> SourceView { SourceView() }
    func updateNSView(_ view: SourceView, context: Context) { (view.items, view.shelf) = (items, shelf) }
}

final class SourceView: NSView, NSDraggingSource {
    var items: [ShelfItem] = []
    weak var shelf: ShelfStore?
    private var press: NSPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) { press = event.locationInWindow }

    override func mouseUp(with event: NSEvent) {
        press = nil
        if event.clickCount == 2, let item = items.first, items.count == 1 { NSWorkspace.shared.open(item.url) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press, let shelf, hypot(event.locationInWindow.x - press.x, event.locationInWindow.y - press.y) > 3 else { return }
        self.press = nil
        shelf.isDraggingOut = true
        let files = items.enumerated().map { index, item in
            let drag = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            let shift = CGFloat(min(index, 4)) * 4
            let box = NSRect(x: bounds.midX - 27 + shift, y: bounds.midY - 20 - shift, width: 54, height: 52)
            let image = shelf.thumbnails[item.id] ?? NSWorkspace.shared.icon(forFile: item.url.path)
            drag.setDraggingFrame(image.size.fitted(in: box), contents: image)
            return drag
        }
        beginDraggingSession(with: files, event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .move, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        shelf?.isDraggingOut = false
        // Once it lands somewhere, the shelf has done its job.
        if operation != [] { items.forEach { shelf?.take($0) } }
    }
}

private extension NSSize {
    func fitted(in box: NSRect) -> NSRect {
        guard width > 0, height > 0 else { return box }
        let scale = min(box.width / width, box.height / height)
        let size = NSSize(width: width * scale, height: height * scale)
        return NSRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height)
    }
}

/// Fills the island's window behind its content and receives dropped files.
final class DropView: NSView {
    /// Which part of the card is under the pointer. `x` is measured from the centre, `y` from the top.
    var targetAt: ((CGPoint) -> ShelfStore.Target?)?
    weak var shelf: ShelfStore?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(ShelfStore.dropTypes)
    }

    required init?(coder: NSCoder) { fatalError("Not used from Interface Builder") }

    private func target(for drag: any NSDraggingInfo) -> ShelfStore.Target? {
        guard !(drag.draggingSource is SourceView) else { return nil }
        let point = convert(drag.draggingLocation, from: nil)
        return targetAt?(CGPoint(x: point.x - bounds.midX, y: bounds.height - point.y))
    }

    private func update(_ drag: any NSDraggingInfo) -> NSDragOperation {
        let target = target(for: drag)
        if shelf?.target != target { shelf?.target = target }
        guard target != nil else { return [] }
        // The file stays where it is, so avoid promising a move.
        return [.copy, .link, .generic].first { drag.draggingSourceOperationMask.contains($0) } ?? []
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { update(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { update(sender) }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { shelf?.target = nil }
    override func draggingEnded(_ sender: any NSDraggingInfo) { shelf?.target = nil }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let target = target(for: sender), let shelf else { return false }
        return shelf.drop(sender.draggingPasteboard, on: target)
    }
}
