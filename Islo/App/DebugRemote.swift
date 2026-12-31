#if DEBUG
import AppKit
import Carbon.HIToolbox
import QuartzCore

/// Lets a script put the island in any state, to check it without waiting for a real battery or song.
/// Only exists in Debug builds.
final class DebugRemote: NSObject {
    static let shared = DebugRemote()
    private var core: AppCore!
    private var islands: IslandCoordinator!
    private var link: CADisplayLink?
    private var frames: [CFTimeInterval] = []
    private var marks: [(CFTimeInterval, String)] = []

    func start(core: AppCore, islands: IslandCoordinator) {
        (self.core, self.islands) = (core, islands)
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("app.islo.debug"), object: nil, queue: .main
        ) { note in
            guard let command = note.object as? String else { return }
            MainActor.assumeIsolated { DebugRemote.shared.run(command) }
        }
    }

    private func run(_ command: String) {
        marks.append((CACurrentMediaTime(), command))
        let words = command.split(separator: " ").map(String.init)
        let models = islands.controllers.map(\.model)
        switch words[0] {
        case "open": models.forEach { $0.open(ActivityKind(rawValue: words[1])) }
        case "open-pill": models.first { $0.metrics.style == .pill }?.open(ActivityKind(rawValue: words[1]))
        case "add":
            Task {
                let problem = await core.markets.add(words[1], kind: Holding.Kind(rawValue: words[2])!)
                let quote = core.markets.quotes["\(words[2]):\(words[1])"]
                let line = "\(words[1]): \(problem ?? "added, \(quote?.name ?? "?") \(quote.map { Format.price($0.price, currency: $0.currency) } ?? "?")")\n"
                let handle = FileHandle(forWritingAtPath: words[3])
                handle?.seekToEndOfFile()
                handle?.write(Data(line.utf8))
            }
        case "remove": core.markets.holdings.filter { $0.id == words[1] }.forEach(core.markets.remove)
        case "close": models.forEach { $0.close() }
        case "tour": // tour <pill|notch>, tour-next, tour-stop
            if let model = models.first(where: { "\($0.metrics.style)" == words[1] }) { core.tour.start(on: model) }
        case "tour-next": core.tour.next()
        case "hit": // hit <file> <pill|notch> <x> <y>: writes down which view a press there would reach
            for island in islands.controllers where "\(island.model.metrics.style)" == words[2] {
                let spot = NSPoint(x: island.panel.frame.width / 2 + Double(words[3])!, y: island.panel.frame.height - Double(words[4])!)
                let view = island.panel.contentView.flatMap { $0.hitTest($0.superview?.convert(spot, from: nil) ?? spot) }
                try? "\(view.map { "\(type(of: $0))" } ?? "nothing")\n".write(toFile: words[1], atomically: true, encoding: .utf8)
            }
        case "tour-stop": core.tour.stop()
        case "timer": core.timer.start(Double(words[1])!)
        case "timer-at": core.timer.start(Double(words[2])!, now: .now.addingTimeInterval(Double(words[1])! - Double(words[2])!))
        case "timer-toggle": core.timer.toggle()
        case "timer-off": core.timer.cancel()
        case "battery": core.battery.simulate(level: Int(words[1])!, pluggedIn: words[2] == "in", minutes: Int(words[3]))
        case "battery-real": core.battery.endSimulation()
        case "alert": core.hub.present(words[1] == "low" ? .lowBattery : .charging, for: 4)
        case "play", "pause":
            core.music.simulate(Track(player: .spotify, id: "spotify:track:0VjIjW4GlUZAMYd2vXMi3b", title: "Blinding Lights",
                                      artist: "The Weeknd", duration: 200, isPlaying: words[0] == "play", position: 51, measuredAt: .now))
        case "music-off": core.music.simulate(nil)
        case "pin": if let holding = core.markets.selected { core.markets.togglePin(holding) }
        case "select": core.markets.selectedID = words[1]
        case "dismiss": core.hub.dismissAlert()
        case "press": models.first { "\($0.metrics.style)" == words[1] }?.pressed(ActivityKind(rawValue: words[2])!)
        case "mirror": core.camera.simulate(level: Double(words[1])!)
        case "mirror-off": core.camera.turnOff()
        case "call": core.audio.simulateCall(words[1] == "on")
        case "mute": core.audio.setMicMuted(words[1] == "on")
        case "headphones": core.audio.simulateHeadphones(words.dropFirst(3).joined(separator: " "),
                                                         HeadphoneBattery(left: Int(words[1]), right: Int(words[1]), case: Int(words[2])))
        case "events":
            // events <minutes until the first one>
            let first = Date.now.addingTimeInterval(Double(words[1])! * 60)
            let day = Calendar.current.startOfDay(for: .now)
            func at(_ hour: Double) -> Date { day.addingTimeInterval(hour * 3600) }
            core.calendar.simulate([
                CalendarEvent(id: "0", title: "Year-end holiday", start: day, end: at(24), isAllDay: true, red: 0.95, green: 0.35, blue: 0.35),
                CalendarEvent(id: "1", title: "Design review", start: first, end: first.addingTimeInterval(1800), red: 0.25, green: 0.6, blue: 1,
                              link: URL(string: "https://meet.google.com/abc-defg-hij")),
                CalendarEvent(id: "2", title: "Lunch with Ana", start: at(12), end: at(13), red: 0.35, green: 0.8, blue: 0.45),
                CalendarEvent(id: "3", title: "Weekly planning", start: at(47), end: at(48), red: 0.75, green: 0.45, blue: 0.95),
            ])
        case "focus": core.timer.startPomodoro(core.settings.pomodoro)
        case "focus-next": core.timer.advance()
        case "focus-mode": core.timer.prefersPomodoro = words[1] == "on"
        case "shelf": core.shelf.add(words.dropFirst().map { URL(filePath: $0) })
        case "shelf-clear": core.shelf.items.forEach(core.shelf.take)
        case "shelf-target": core.shelf.target = words[1] == "shelf" ? .shelf : words[1] == "airdrop" ? .airDrop : nil
        case "drop":
            // drop <pill|notch> <x> <y>: hands over whatever is on a private pasteboard, as a real drop would.
            for island in islands.controllers where "\(island.model.metrics.style)" == words[1] {
                let point = CGPoint(x: Double(words[2])!, y: Double(words[3])!)
                // Files arrive from the top edge, then move over the card that opened.
                island.model.fileDragged(to: CGPoint(x: point.x, y: 20))
                island.model.fileDragged(to: point)
                let board = NSPasteboard(name: .init("app.islo.debug.drop"))
                if let target = island.model.dropTarget(at: point) { _ = core.shelf.drop(board, on: target) }
            }
        case "todo":
            core.todos.draft = words.dropFirst().joined(separator: " ")
            core.todos.addDraft()
        case "todo-toggle": if core.todos.items.indices.contains(Int(words[1])!) { core.todos.toggle(core.todos.items[Int(words[1])!]) }
        case "todo-clear": core.todos.items.forEach(core.todos.remove)
        case "quick-add": core.quickAdd()
        case "hotkey": // The event macOS sends when the shortcut is pressed.
            var event: EventRef?
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
            SendEventToEventTarget(event, GetApplicationEventTarget())
        case "follow": // follow <file>: after each shortcut, writes down where the cursor is, closes, and sets up the next starting point
            (followFile, followStep) = (words[1], 0)
            prepareFollow()
            for controller in islands.controllers {
                let style = controller.model.metrics.style
                NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: controller.panel, queue: .main) { _ in
                    Task { @MainActor in await DebugRemote.shared.followed(style) }
                }
            }
        case "type": // type <text>, "\r" for Return and "\e" for Escape, sent to the window that has the keyboard
            for character in words.dropFirst().joined(separator: " ").replacingOccurrences(of: "\\r", with: "\r").replacingOccurrences(of: "\\e", with: "\u{1b}") {
                let code: UInt16 = character == "\r" ? 36 : character == "\u{1b}" ? 53 : 0
                guard let window = NSApp.keyWindow, let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, characters: String(character), charactersIgnoringModifiers: String(character), isARepeat: false, keyCode: code) else { continue }
                NSApp.postEvent(event, atStart: false)
            }
        case "drag": // drag <pill|notch|settings> <x1> <y1> <x2> <y2> [hold], from the top left corner of the window
            let island = islands.controllers.first { "\($0.model.metrics.style)" == words[1] }?.panel
            guard let window = island ?? NSApp.windows.first(where: { $0.styleMask.contains(.titled) && $0.isVisible }) else { break }
            let n = words[2...5].map { Double($0)! }
            Task {
                for step in 0...24 {
                    let t = Double(step) / 24
                    mouse(step == 0 ? .leftMouseDown : .leftMouseDragged, in: window, x: n[0] + (n[2] - n[0]) * t, y: n[1] + (n[3] - n[1]) * t)
                    try? await Task.sleep(for: .milliseconds(16))
                }
                if words.count > 6 { try? await Task.sleep(for: .seconds(Double(words[6])!)) }
                mouse(.leftMouseUp, in: window, x: n[2], y: n[3])
            }
        case "combo": // combo <key code> <modifier flags> <character>
            if let window = NSApp.windows.first(where: { $0.styleMask.contains(.titled) && $0.isVisible }), let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .init(rawValue: UInt(words[2])!), timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: words[3], charactersIgnoringModifiers: words[3], isARepeat: false,
                keyCode: UInt16(words[1])!) { NSApp.postEvent(event, atStart: false) }
        case "settings-front":
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first { $0.styleMask.contains(.titled) && $0.isVisible }?.makeKeyAndOrderFront(nil)
        case "menu-click": // menu-click <x> <y>, from the top left corner of the open menu
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.className.contains("Menu") }) else { marks.append((0, "no menu")); break }
            // The item knows what to do; the menu only has to be told which one was chosen.
            let menus = NSApp.windows.compactMap { $0.contentView }.flatMap { pickers($0) }.compactMap(\.menu)
            _ = window
            if let menu = menus.first, let item = menu.items.first(where: { $0.title.hasPrefix(words[1]) }) {
                menu.cancelTracking()
                menu.performActionForItem(at: menu.index(of: item))
            } else { marks.append((0, "no item")) }
        case "language": Localizer.shared.choose(Language(rawValue: words[1]))
        case "hide", "show": core.settings.setTab(ActivityKind(rawValue: words[1])!, isVisible: words[0] == "show")
        case "tabs-reset": core.settings.resetTabs()
        case "key": core.levels.press(LevelMonitor.Key(rawValue: Int(words[1])!)!)
        case "level": core.hub.showLevel(words[1] == "volume" ? .volume : .brightness)
        case "price-alert": if let holding = core.markets.selected { core.markets.setAlert(holding, at: Double(words[1])!) }
        case "price":
            if let holding = core.markets.selected, var quote = core.markets.quotes[holding.id] {
                quote.price = Double(words[1])!
                quote.points.append(quote.price)
                core.markets.simulate(quote, for: holding)
            }
        case "settings":
            if words.count > 2 { UserDefaults.standard.set(words[2], forKey: "settings.pane") }
            core.showSettings()
            let id = NSApp.windows.first { $0.styleMask.contains(.titled) && $0.isVisible }?.windowNumber ?? 0
            try? "\(id) settings".write(toFile: words[1], atomically: true, encoding: .utf8)
        case "settings-click":
            // settings-click <x> <y>, from the top left corner of the window
            guard let window = NSApp.windows.first(where: { $0.styleMask.contains(.titled) && $0.isVisible }) else { break }
            let spot = NSPoint(x: Double(words[1])!, y: window.frame.height - Double(words[2])!)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                NSApp.postEvent(event, atStart: false)
            }
        case "settings-end": // Scrolls the page in Settings to its end.
            func scrolls(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrolls) }
            let page = NSApp.windows.first { $0.styleMask.contains(.titled) && $0.isVisible }?.contentView.flatMap { scrolls($0).max { $0.frame.width < $1.frame.width } }
            if let page, let content = page.documentView { page.contentView.scroll(to: NSPoint(x: 0, y: content.isFlipped ? content.frame.height - page.contentView.bounds.height : 0)) }
        case "settings-close": NSApp.windows.first { $0.styleMask.contains(.titled) && $0.isVisible }?.close()
        case "windows":
            let ids = islands.controllers.map { "\($0.panel.windowNumber) \($0.model.metrics.style)" }
            try? ids.joined(separator: "\n").write(toFile: words[1], atomically: true, encoding: .utf8)
        case "pointer", "click":
            // pointer|click <pill|notch> <x from centre> <y from top>
            for island in islands.controllers where "\(island.model.metrics.style)" == words[1] {
                let (x, y) = (Double(words[2])!, Double(words[3])!)
                if command.hasPrefix("pointer") {
                    island.pointerMoved(to: NSPoint(x: island.screen.frame.midX + x, y: island.screen.frame.maxY - y), buttonDown: false)
                } else {
                    let spot = NSPoint(x: island.panel.frame.width / 2 + x, y: island.panel.frame.height - y)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        let event = NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: island.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                        NSApp.postEvent(event, atStart: false)
                    }
                }
            }
        case "pointer-lock": islands.ignoresRealPointer = words[1] == "on"
        case "mac-style": core.settings.macStyle = MacStyle(rawValue: words[1])!
        case "mac-toggle": models.forEach { $0.toggleMacDetails() }
        case "system": core.system.simulate(load: Double(words[1])!, pressure: .init(rawValue: Int(words[2])!)!, storageShare: Double(words[3])!)
        case "gesture": core.settings.openGesture = AppSettings.OpenGesture(rawValue: words[1])!
        case "haptics": core.settings.haptics = Haptics.Strength(rawValue: words[1])!
        case "report":
            let faces = islands.controllers.map { "\($0.model.metrics.style) face=\($0.model.face) inside=\($0.model.isPointerInside) clickThrough=\($0.panel.ignoresMouseEvents)" }
            let text = faces + ["tour=\(core.tour.step.map { "\($0)" } ?? "-") done=\(core.tour.isDone) visited=\(core.tour.visited?.rawValue ?? "-") seen=\(core.settings.hasSeenTour)", "timer=\(core.timer.state)", "selected=\(core.markets.selectedID) pinned=\(core.markets.pinnedID ?? "-") quotes=\(core.markets.quotes.count) failed=\(core.markets.failed)",
                                "macStyle=\(core.settings.macStyle) details=\(models.map(\.showsMacDetails)) watchers=\(core.system.watchers) marketsWatched=\(core.markets.isCardVisible)",
                                "tabs=\(core.settings.tabOrder.map(\.rawValue)) hidden=\(core.settings.hiddenTabs.map(\.rawValue)) todos=\(core.todos.items.map { ($0.isDone ? "x " : "") + $0.title }) draft=\(core.todos.draft) typing=\(models.map(\.isTyping)) key=\(islands.controllers.map(\.panel.isKeyWindow)) responder=\(islands.controllers.map { "\(type(of: $0.panel.firstResponder ?? $0.panel))" }) active=\(NSApp.isActive) front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-") shortcut=\(core.settings.quickAdd.title) refused=\(core.shortcut.isRefused) language=\(Localizer.shared.language) locale=\(Localizer.shared.locale.identifier)",
                                "windows=\(NSApp.windows.filter(\.isVisible).map { "\($0.className) \($0.frame)" }) pickers=\(NSApp.windows.compactMap(\.contentView).flatMap(pickers).map { $0.menu?.items.map(\.title) ?? [] }) choice=\(Localizer.shared.choice?.rawValue ?? "-") settingsKey=\(NSApp.keyWindow?.title ?? "-") recording=\(core.shortcut.isRecording)",
                                "haptics=\(core.settings.haptics) taps=\(Haptics.played)",
                                "camera=\(core.camera.state) running=\(core.camera.worker.session.isRunning) mic=\(core.audio.microphoneName) muted=\(core.audio.isMicMuted) inUse=\(core.audio.micInUseSince != nil)",
                                "memory=\(core.system.memory.map { "\(Format.memory($0.used)) of \(Format.memory($0.total)) \($0.pressure)" } ?? "-") load=\(core.system.load ?? -1) storage=\(core.system.storage.map { "\($0.used) of \($0.total)" } ?? "-") down=\(core.system.download ?? -1) up=\(core.system.upload ?? -1) health=\(core.system.health?.capacity ?? "-") cycles=\(core.system.health?.cycles ?? -1) apps=\(core.system.apps.map { "\($0.name) \(Format.memory($0.memory))" })",
                                "volume=\(core.audio.volume) outputMuted=\(core.audio.isOutputMuted) backlight=\(Backlight.level ?? -1) accessibility=\(core.levels.isAllowed)",
                                "calendar=\(core.calendar.access) soon=\(core.calendar.soon?.title ?? "-") focus=\(core.timer.pomodoro?.title ?? "-") shelf=\(core.shelf.items.map(\.name)) alerts=\(core.markets.alerts) live=\(core.hub.live)", ""]
            let handle = FileHandle(forWritingAtPath: words[1])
            handle?.seekToEndOfFile()
            handle?.write(Data((words.dropFirst(2).joined(separator: " ") + "\n" + text.joined(separator: "\n") + "\n").utf8))
        case "frames-start":
            frames = []
            link = islands.controllers.first { "\($0.model.metrics.style)" == (words.count > 1 ? words[1] : "pill") }?.panel.contentView?.displayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        case "frames-stop":
            link?.invalidate()
            let gaps = zip(frames.dropFirst(), frames).map { ($0 - $1) * 1000 }.sorted()
            let report = "frames \(gaps.count) median \(gaps[gaps.count / 2]) p99 \(gaps[Int(Double(gaps.count) * 0.99)]) worst \(gaps.last ?? 0)"
            let slow = zip(frames.dropFirst(), frames).filter { $0 - $1 > 0.0125 }.map { end, start in
                let mark = marks.last { $0.0 <= end }
                return String(format: "  %.0f ms, %.0f ms after \(mark?.1 ?? "-")", (end - start) * 1000, (end - (mark?.0 ?? 0)) * 1000)
            }
            try? ([report] + slow).joined(separator: "\n").write(toFile: words[1], atomically: true, encoding: .utf8)
        default: break
        }
    }

    private static let followStarts: [(IslandMetrics.Style, ActivityKind?)] =
        [(.pill, nil), (.pill, nil), (.pill, .music), (.pill, .todo), (.notch, nil), (.notch, .timer), (.notch, .todo), (.notch, nil)]
    private var followFile = "", followStep = 0

    private func prepareFollow() {
        guard followStep < Self.followStarts.count, let island = islands.controllers.first(where: { $0.model.metrics.style == Self.followStarts[followStep].0 }) else { return }
        let bounds = CGDisplayBounds(island.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID)
        CGWarpMouseCursorPosition(CGPoint(x: bounds.midX, y: bounds.midY))
        if let kind = Self.followStarts[followStep].1 { island.model.open(kind) }
    }

    private func followed(_ style: IslandMetrics.Style) async {
        try? await Task.sleep(for: .seconds(0.6))
        guard let island = islands.controllers.first(where: { $0.model.metrics.style == style }), followStep < Self.followStarts.count else { return }
        let start = Self.followStarts[followStep]
        let handle = FileHandle(forWritingAtPath: followFile)
        handle?.seekToEndOfFile()
        handle?.write(Data("\(start.0), \(start.1.map { "open on \($0)" } ?? "closed"): \(island.panel.isKeyWindow && island.panel.firstResponder is NSTextView ? "ready to type" : "NOT READY") on the \(style)\n".utf8))
        islands.controllers.forEach { $0.model.close() }
        try? await Task.sleep(for: .seconds(0.5))
        followStep += 1
        prepareFollow()
    }

    private func pickers(_ view: NSView) -> [NSPopUpButton] { (view as? NSPopUpButton).map { [$0] } ?? view.subviews.flatMap(pickers) }

    private func mouse(_ type: NSEvent.EventType, in window: NSWindow, x: Double, y: Double) {
        let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: window.frame.height - y), modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                       eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
        NSApp.postEvent(event, atStart: false)
    }

    @objc private func tick(_ link: CADisplayLink) { frames.append(CACurrentMediaTime()) }
}
#endif
