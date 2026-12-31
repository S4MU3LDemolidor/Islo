import Foundation
import Observation

/// The island a lesson takes place in.
protocol TourStage: AnyObject {
    var isOpen: Bool { get }
    var tab: ActivityKind { get }
    func open(_ kind: ActivityKind?)
    func close()
}

/// A short lesson given by the island itself. Each step waits until you've done the real thing.
@Observable
final class Tour {
    nonisolated enum Step: Int, CaseIterable, Sendable {
        case welcome, open, look, timer, todo, tick, files, setup, farewell

        /// These fill the island. The others hang underneath it, so you can use it while you read.
        var isCard: Bool { self == .welcome || self == .setup }
    }

    private(set) var step: Step?
    /// You did it. What happened stays on show for a moment before the next step.
    private(set) var isDone = false
    /// The page you turned to while looking around.
    private(set) var visited: ActivityKind?
    /// A file made for practice, ready to be dragged.
    private(set) var practiceFile: URL?

    @ObservationIgnored private(set) weak var stage: (any TourStage)? { didSet { stageID = stage.map(ObjectIdentifier.init) } }
    /// Which island that is. Every island watches this, so the right one speaks up.
    private var stageID: ObjectIdentifier?
    @ObservationIgnored var onDone: (() -> Void)?
    /// Whether the to-do shortcut works right now.
    @ObservationIgnored var hasShortcut: () -> Bool = { true }

    @ObservationIgnored private let timer: TimerEngine
    @ObservationIgnored private let todos: TodoStore
    @ObservationIgnored private let shelf: ShelfStore
    @ObservationIgnored private let settings: AppSettings
    /// How long results stay on show. Tests turn it down.
    @ObservationIgnored private let pace: Double

    @ObservationIgnored private var watch = 0
    @ObservationIgnored private var upNext: Task<Void, Never>?
    @ObservationIgnored private var firstPage: ActivityKind?
    @ObservationIgnored private var knownTodos: Set<UUID> = []
    @ObservationIgnored private var knownFiles: Set<UUID> = []
    @ObservationIgnored private var practiceTodo: UUID?
    @ObservationIgnored private var isPracticeTimer = false

    init(timer: TimerEngine, todos: TodoStore, shelf: ShelfStore, settings: AppSettings, pace: Double = 1) {
        (self.timer, self.todos, self.shelf, self.settings, self.pace) = (timer, todos, shelf, settings, pace)
    }

    // MARK: What the island needs to know

    func card(on island: any TourStage) -> Step? { isHere(island) && step?.isCard == true ? step : nil }

    func hint(on island: any TourStage) -> Step? { isHere(island) && step?.isCard == false ? step : nil }

    /// Whether the lesson is happening on this island.
    func isHere(_ island: any TourStage) -> Bool { step != nil && stageID == ObjectIdentifier(island) }

    /// Reading the hint means moving the pointer off the island, so an open card waits.
    func holdsOpen(_ island: any TourStage) -> Bool { hint(on: island) != nil && step != .farewell }

    /// What the island opens on when nothing else was asked for.
    var page: ActivityKind? {
        switch step {
        case .timer: .timer
        case .todo, .tick: .todo
        case .files: .shelf
        default: nil
        }
    }

    /// How much of the lesson is behind you, from 0 to 1.
    var progress: Double {
        let lessons: [[Step]] = [[.open], [.look], [.timer], [.todo, .tick], [.files]]
        guard let step, let index = lessons.firstIndex(where: { $0.contains(step) }) else { return step == .welcome ? 0 : 1 }
        return Double(index + (isDone ? 1 : 0)) / Double(lessons.count)
    }

    // MARK: Moving through it

    func start(on island: any TourStage) {
        tidy()
        stage = island
        enter(.welcome)
    }

    /// The displays changed, so the island is a new one.
    func move(to island: (any TourStage)?) {
        guard let step, let island else { return }
        stage = island
        isDone ? next() : enter(step)
    }

    func next() {
        guard let step else { return }
        // Without a to-do there's nothing to tick off.
        let isSkipping = step == .todo && !isDone
        guard let new = isSkipping ? .files : Step(rawValue: step.rawValue + 1) else { return stop() }
        enter(new)
    }

    /// Leaves for good. It only comes back when you ask for it.
    func stop() {
        upNext?.cancel()
        watch += 1
        tidy()
        settings.hasSeenTour = true
        step = nil
    }

    private func enter(_ new: Step) {
        upNext?.cancel()
        (step, isDone, visited) = (new, false, nil)
        switch new {
        case .welcome, .open:
            stage?.close()
        case .look:
            stage?.open(nil)
            firstPage = stage?.tab
        case .timer:
            // Yours is already going, so there's nothing to show you.
            if timer.isActive && !isPracticeTimer { return enter(.todo) }
            stage?.open(.timer)
        case .todo:
            knownTodos = Set(todos.items.map(\.id))
            if hasShortcut() { stage?.close() } else { stage?.open(.todo) }
        case .tick:
            stage?.open(.todo)
        case .files:
            knownFiles = Set(shelf.items.map(\.id))
            makePracticeFile()
            stage?.open(.shelf)
        case .setup:
            tidy()
            stage?.close()
        case .farewell:
            settings.hasSeenTour = true
            stage?.close()
            wait(4.5) { $0.stop() }
        }
        observe()
    }

    private var isTaskDone: Bool {
        switch step {
        case .open: stage?.isOpen == true
        case .timer: timer.isActive
        case .todo: todos.items.contains { !knownTodos.contains($0.id) }
        // Deleting it is another way to be done with it.
        case .tick: todos.items.first { $0.id == practiceTodo }?.isDone ?? true
        case .files: shelf.items.contains { !knownFiles.contains($0.id) }
        default: false
        }
    }

    private func observe() {
        watch += 1
        let current = watch
        withObservationTracking { _ = (isTaskDone, stage?.tab) } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.watch == current else { return }
                self.check()
            }
        }
    }

    private func check() {
        if step == .look, let tab = stage?.tab, visited != nil || tab != firstPage { visited = tab }
        guard isTaskDone, !isDone else { return observe() }
        isDone = true
        onDone?()
        switch step {
        case .timer:
            isPracticeTimer = true
            // Closes a little later, so you see the timer go up into the island.
            wait(1.1) { tour in
                tour.stage?.close()
                tour.wait(2.6) { $0.next() }
            }
        case .todo:
            practiceTodo = todos.items.first { !knownTodos.contains($0.id) }?.id
            wait(0.7) { $0.next() }
        case .files: wait(3) { $0.next() }
        default: wait(1.9) { $0.next() }
        }
    }

    private func wait(_ seconds: Double, then action: @escaping (Tour) -> Void) {
        upNext?.cancel()
        upNext = Task { [weak self, pace] in
            try? await Task.sleep(for: .seconds(seconds * pace))
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }

    // MARK: Practice

    private func makePracticeFile() {
        let file = URL.temporaryDirectory.appending(path: L("Welcome to Islo") + ".txt")
        let text = L("This file is just for practice. You can drag any file to the island, and drag it out again when you need it.")
        practiceFile = (try? Data(text.utf8).write(to: file)).map { file }
    }

    /// Takes back what was only for practice. To-dos you wrote stay.
    private func tidy() {
        if isPracticeTimer { timer.cancel() }
        isPracticeTimer = false
        practiceTodo = nil
        if let file = practiceFile?.standardizedFileURL {
            shelf.items.filter { $0.url.standardizedFileURL == file }.forEach(shelf.take)
            try? FileManager.default.removeItem(at: file)
        }
        practiceFile = nil
    }
}
