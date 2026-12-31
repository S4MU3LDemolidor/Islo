import AppKit
import Observation

/// What one screen's island is showing. Activities are shared; hovering and opening belong to each screen.
@Observable
final class IslandModel: TourStage {
    enum Face: Hashable {
        case idle
        case compact(ActivityKind)
        case alert(IslandAlert)
        case open(ActivityKind)
        case tour(Tour.Step)
    }

    struct LayoutKey: Equatable {
        var face: Face
        var bubble: ActivityKind?
        var isHinted: Bool
        var layout: IslandLayout
        var tourHint: Tour.Step?
    }

    let metrics: IslandMetrics
    @ObservationIgnored let core: AppCore

    private(set) var isOpen = false
    /// The pointer is over the closed island, so it swells a little before opening.
    private(set) var isHinted = false
    private(set) var tab: ActivityKind = .timer
    private(set) var movesForward = true
    /// The Your Mac page was clicked to see everything. It starts simple again each time.
    private(set) var showsMacDetails = false

    /// The to-do field has the keyboard, so the card stays open wherever the pointer goes.
    private(set) var isTyping = false
    /// Asks the window to take the keyboard, or to give it back to the app you were in.
    @ObservationIgnored var onTyping: ((Bool) -> Void)?

    @ObservationIgnored private(set) var isPointerInside = false
    /// The pointer is on the tour's bubble, which needs its clicks but doesn't open the island.
    @ObservationIgnored private(set) var isPointerOnTourHint = false
    @ObservationIgnored private var pendingOpen: Task<Void, Never>?
    @ObservationIgnored private var pendingClose: Task<Void, Never>?
    @ObservationIgnored private var scrollTravel: CGFloat = 0
    @ObservationIgnored private var scrollIsSpent = false

    init(metrics: IslandMetrics, core: AppCore) {
        self.metrics = metrics
        self.core = core
    }

    // MARK: What to show

    var face: Face {
        if let step = core.tour.card(on: self) { return .tour(step) }
        if isOpen { return .open(tab) }
        if let level = core.hub.level { return .alert(level) }
        if let alert = core.hub.alert { return .alert(alert) }
        if let primary = core.hub.primary { return .compact(primary) }
        return .idle
    }

    var bubble: ActivityKind? {
        guard case .compact = face else { return nil }
        return core.hub.secondary
    }

    var bubbleDiameter: CGFloat { metrics.style == .notch ? metrics.closedSize.height - 8 : metrics.closedSize.height }
    static let bubbleGap: CGFloat = 8

    /// A hidden page still opens when it has something to show. Its icon is there while it does.
    var tabs: [ActivityKind] {
        let settings = core.settings
        return settings.tabOrder.filter { !settings.hiddenTabs.contains($0) || (isOpen && $0 == tab) }
    }

    func moveTab(_ kind: ActivityKind, to index: Int) { core.settings.moveTab(kind, to: index) }

    var layoutKey: LayoutKey {
        LayoutKey(face: face, bubble: bubble, isHinted: isHinted, layout: layout, tourHint: tourHint)
    }

    var tourHint: Tour.Step? { core.tour.hint(on: self) }

    var openWidth: CGFloat { metrics.openWidth(icons: tabs.count) }

    var layout: IslandLayout {
        let closed = metrics.closedSize
        let isNotch = metrics.style == .notch
        var result: IslandLayout

        switch face {
        case .idle:
            result = IslandLayout(size: closed, flare: 0, radius: isNotch ? 10 : closed.height / 2)
        case .compact(let kind):
            result = IslandLayout(
                size: CGSize(width: metrics.compactGap + earWidth(kind) * 2, height: closed.height),
                flare: 6, radius: isNotch ? 13 : closed.height / 2)
        case .alert(let alert):
            let size = alertSize(alert)
            let isSlim = isNotch && size.height <= closed.height
            result = IslandLayout(size: size, flare: isSlim ? 6 : 10, radius: isNotch ? (isSlim ? 13 : 26) : min(30, size.height / 2))
        case .open(let kind):
            result = IslandLayout(
                size: CGSize(width: openWidth, height: metrics.stripHeight + bodyHeight(kind)),
                flare: 12, radius: isNotch ? 34 : 38)
        case .tour(let step):
            result = IslandLayout(
                size: CGSize(width: TourCard.width, height: (isNotch ? closed.height : 8) + TourCard.height(step)),
                flare: 12, radius: isNotch ? 34 : 38)
        }

        if isHinted && !isOpen {
            result.size.width += 14
            result.size.height += isNotch ? 5 : 3
            if isNotch { result.flare = max(result.flare, 6) } else { result.radius += 1.5 }
        }
        return result
    }

    /// Room on each side of the camera in the compact island.
    func earWidth(_ kind: ActivityKind) -> CGFloat {
        switch kind {
        case .music: 42
        case .battery: 46
        case .timer: core.timer.total >= 3600 ? 80 : 62
        case .calendar: 62
        case .mirror: 64
        case .shelf, .todo: 44
        case .clipboard: core.awake.end == nil ? 44 : 60
        case .weather: 48
        case .markets: 88
        }
    }

    func bodyHeight(_ kind: ActivityKind) -> CGFloat {
        switch kind {
        case .music: 132 + (showsLyrics ? LyricsView.height : 0)
        case .timer: core.timer.isActive ? 122 : 150
        case .calendar: core.calendar.access == .granted ? 190 : 158
        case .mirror: 178
        case .todo: TodoCard.height(core.todos.items.count)
        case .shelf: 126
        case .clipboard: ClipboardCard.height
        case .weather: WeatherCard.height(hasForecast: core.weather.place != nil && core.weather.forecast != nil)
        case .markets: 166
        case .battery: macStyle.height(hasBattery: core.battery.hasBattery)
        }
    }

    var showsLyrics: Bool { core.settings.showsLyrics && core.music.track != nil }

    var macStyle: MacStyle { showsMacDetails ? .detailed : core.settings.macStyle }

    func toggleMacDetails() {
        guard core.settings.macStyle != .detailed else { return }
        showsMacDetails.toggle()
    }

    private func alertSize(_ alert: IslandAlert) -> CGSize {
        let top = metrics.style == .notch ? metrics.closedSize.height : 0
        switch alert {
        case .charging, .lowBattery: return CGSize(width: 400, height: top + 66)
        case .timerFinished: return CGSize(width: 400, height: top + 84)
        case .meeting: return CGSize(width: 430, height: top + 78)
        case .price, .focus, .headphones, .rain, .screenshot, .color: return CGSize(width: 380, height: top + 66)
        case .fileReady, .update: return CGSize(width: 430, height: top + 70)
        case .notice(let notice): return CGSize(width: 430, height: top + (notice.text.isEmpty ? 66 : 76))
        case .volume, .brightness:
            // One line, either side of the camera, so it doesn't cover what you're doing.
            let stretch: CGFloat = core.hub.levelHitsEnd ? 16 : 0
            return metrics.style == .notch
                ? CGSize(width: metrics.compactGap + 98 * 2 + stretch, height: metrics.closedSize.height)
                : CGSize(width: 260 + stretch, height: 34)
        case .nowPlaying:
            // Around a notch the title goes underneath the camera; a pill has room for it in the middle.
            return metrics.style == .notch
                ? CGSize(width: max(metrics.compactGap + 96, 330), height: metrics.closedSize.height + 30)
                : CGSize(width: 330, height: 38)
        }
    }

    // MARK: Pointer

    /// `point` is measured from the top centre of the screen, with y going down.
    func pointerMoved(to point: CGPoint, buttonDown: Bool) {
        // Dragging the dial or the song position may leave the card; don't close mid-drag.
        if buttonDown && isPointerInside { return }
        if !buttonDown { isPointerOnTourHint = tourHintRect.contains(point) }

        let overBubble = bubbleRect.contains(point)
        let inside = overBubble || islandRect.contains(point)
        guard inside != isPointerInside else { return }
        isPointerInside = inside
        core.hub.isHeld = inside

        if inside {
            pendingClose?.cancel()
            guard !isOpen, core.tour.card(on: self) == nil, core.hub.alert?.waitsForAnswer != true else { return }
            isHinted = true
            Haptics.play(.hover, strength: core.settings.haptics)
            guard core.settings.openGesture == .hover else { return }
            let target = overBubble ? bubble : nil
            pendingOpen = after(0.2) { $0.open(target) }
        } else {
            pendingOpen?.cancel()
            isHinted = false
            guard isOpen, !isTyping else { return }
            closeSoon(after: 0.3)
        }
    }

    private func closeSoon(after delay: Double) {
        pendingClose?.cancel()
        guard !core.tour.holdsOpen(self) else { return }
        pendingClose = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            // Answering a permission question means moving the pointer away, so wait for that.
            if Prompts.active > 0 {
                while Prompts.active > 0, !Task.isCancelled { try? await Task.sleep(for: .seconds(0.4)) }
                try? await Task.sleep(for: .seconds(3))
            }
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    // MARK: Dragged files

    /// Opens the shelf when a file is dragged up to the island.
    func fileDragged(to point: CGPoint) {
        guard core.tour.card(on: self) == nil else { return }
        let isShown = isOpen && tab == .shelf
        let zone = isShown ? islandRect.insetBy(dx: -14, dy: -14)
            : CGRect(x: -170, y: -4, width: 340, height: metrics.closedSize.height + metrics.topInset + 34)
        let inside = zone.contains(point)
        guard inside != isPointerInside || (inside && !isShown) else { return }
        isPointerInside = inside
        if inside { open(.shelf) } else { closeSoon(after: 0.4) }
    }

    /// The part of the shelf card under a dragged file.
    func dropTarget(at point: CGPoint) -> ShelfStore.Target? {
        guard isOpen, tab == .shelf, islandRect.contains(point) else { return nil }
        return point.x > layout.size.width / 2 - ShelfCard.airDropWidth - 25 ? .airDrop : .shelf
    }

    var islandRect: CGRect {
        let size = layout.size
        let slack: CGFloat = isOpen ? 8 : 0
        // Reaches above the screen edge so the topmost row of pixels counts too.
        return CGRect(x: -size.width / 2 - slack, y: -4, width: size.width + slack * 2,
                      height: size.height + metrics.topInset + slack + 4)
    }

    /// Where the tour says what to try, under the island.
    var tourHintRect: CGRect {
        guard tourHint != nil else { return .null }
        let size = TourHint.size
        return CGRect(x: -size.width / 2, y: metrics.topInset + layout.size.height + TourHint.gap, width: size.width, height: size.height)
    }

    var bubbleRect: CGRect {
        guard bubble != nil else { return .null }
        return CGRect(x: layout.size.width / 2, y: -4, width: bubbleDiameter + Self.bubbleGap,
                      height: metrics.closedSize.height + metrics.topInset + 4)
    }

    private func after(_ seconds: Double, _ action: @escaping (IslandModel) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }

    // MARK: Opening and closing

    func open(_ kind: ActivityKind? = nil) {
        pendingOpen?.cancel()
        let settings = core.settings
        let idle = settings.hiddenTabs.contains(tab) ? settings.visibleTabs.first ?? tab : tab
        pendingClose?.cancel()
        if !isOpen { core.todos.clearDone() }
        show(kind ?? (core.tour.holdsOpen(self) ? core.tour.page : nil) ?? core.hub.alert?.kind ?? core.hub.primary ?? idle)
        core.hub.dismissAlert()
        isHinted = false
        if !isOpen { Haptics.play(.open, strength: core.settings.haptics) }
        isOpen = true
    }

    func close() {
        pendingClose?.cancel()
        if isOpen { core.camera.turnOff() }
        stopTyping()
        isOpen = false
        isHinted = false
    }

    private func show(_ kind: ActivityKind) {
        // Leaving the mirror is what switches the camera off.
        if tab == .mirror && kind != .mirror { core.camera.turnOff() }
        if !isOpen || tab != kind { showsMacDetails = false }
        if kind != .todo { stopTyping() }
        tab = kind
    }

    /// Picks a card without opening anything, to draw it out of sight.
    func rehearse(_ kind: ActivityKind) { tab = kind }

    /// Clicking the camera button is a request to see yourself. Swiping past it isn't.
    func pressed(_ kind: ActivityKind) {
        select(kind)
        if kind == .mirror { core.camera.turnOn() }
    }

    func join(_ event: CalendarEvent) {
        core.hub.dismissAlert()
        close()
        core.calendar.join(event)
    }

    func openMirror() {
        open(.mirror)
        core.camera.turnOn()
    }

    func select(_ kind: ActivityKind) {
        guard kind != tab, let from = tabs.firstIndex(of: tab), let to = tabs.firstIndex(of: kind) else { return }
        movesForward = to > from
        show(kind)
    }

    // MARK: Messages

    /// Clicking a message from an app opens that app.
    func openNotice(_ notice: AppNotice) {
        core.hub.dismissAlert()
        guard let url = notice.bundleID.flatMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Gets out of the way, because the color may be underneath.
    func pickColor() {
        close()
        core.pickColor()
    }

    // MARK: To-do

    /// Opens the list with the cursor in the field, or closes it when it's already there.
    func toggleQuickAdd() {
        guard core.tour.card(on: self) == nil else { return }
        if isTyping { return close() }
        open(.todo)
        onTyping?(true)
    }

    /// The window got the keyboard, from the shortcut or a click in the field.
    func startedTyping() {
        if isOpen && tab == .todo { isTyping = true }
    }

    /// The keyboard went elsewhere, because you clicked another window.
    func lostKeyboard() {
        guard isTyping else { return }
        isTyping = false
        if !isPointerInside && !core.tour.holdsOpen(self) { close() }
    }

    private func stopTyping() {
        guard isTyping else { return }
        isTyping = false
        onTyping?(false)
    }

    func submitTodo() {
        guard core.todos.addDraft() else { return isPointerInside ? () : close() }
        Haptics.play(.dialTick, strength: core.settings.haptics)
        // Long enough to see it land in the list. Typing another one keeps the card open.
        if !isPointerInside { closeSoon(after: 1.1) }
    }

    func keepOpen() { pendingClose?.cancel() }

    // MARK: Trackpad

    /// Two fingers sideways turn the page, or the dial when a timer is being set. Two fingers up close the card.
    /// Returns true when a list inside the card should scroll as well.
    func scrolled(dx: CGFloat, dy: CGFloat, began: Bool, isMomentum: Bool) -> Bool {
        guard isOpen else { return false }
        // A full shelf or clipboard scrolls sideways, so its pages turn with the buttons.
        if ((tab == .shelf && core.shelf.items.count > 3) || (tab == .clipboard && core.clipboard.clips.count > 4)) && abs(dx) >= abs(dy) { return true }
        let hasList = (tab == .calendar && core.calendar.access == .granted) || (tab == .todo && core.todos.items.count > 4)
        turn(dx: dx, dy: hasList ? 0 : dy, began: began, isMomentum: isMomentum)
        return hasList && abs(dy) >= abs(dx)
    }

    private func turn(dx: CGFloat, dy: CGFloat, began: Bool, isMomentum: Bool) {
        if began { (scrollTravel, scrollIsSpent) = (0, false) }

        if tab == .timer && !core.timer.isActive && !core.timer.prefersPomodoro && abs(dx) > abs(dy) {
            scrollTravel += dx
            let steps = (scrollTravel / TimerDial.spacing).rounded(.towardZero)
            guard steps != 0 else { return }
            scrollTravel -= steps * TimerDial.spacing
            core.timer.nudgeDraft(by: -Int(steps))
            return
        }

        guard !scrollIsSpent, !isMomentum else { return }
        if abs(dx) > abs(dy) {
            scrollTravel += dx
            guard abs(scrollTravel) > 40, let index = tabs.firstIndex(of: tab) else { return }
            scrollIsSpent = true
            let next = index + (scrollTravel < 0 ? 1 : -1)
            if tabs.indices.contains(next) { select(tabs[next]) }
        } else if dy < -14 {
            scrollIsSpent = true
            close()
        }
    }
}
