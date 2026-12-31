import Foundation
import Observation

nonisolated struct Todo: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var title: String
    var isDone = false
}

/// Things to remember, newest first.
@Observable
final class TodoStore {
    private(set) var items: [Todo] { didSet { save() } }
    /// What's being typed. Kept here so closing the island by accident doesn't lose it.
    var draft = ""

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = defaults.data(forKey: "todos").flatMap { try? JSONDecoder().decode([Todo].self, from: $0) } ?? []
    }

    var openCount: Int { items.count { !$0.isDone } }

    /// Adds the draft to the list. Returns false when there's nothing in it.
    @discardableResult
    func addDraft() -> Bool {
        let title = draft.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        draft = ""
        guard !title.isEmpty else { return false }
        items.insert(Todo(title: title), at: 0)
        return true
    }

    func toggle(_ item: Todo) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isDone.toggle()
    }

    func remove(_ item: Todo) { items.removeAll { $0.id == item.id } }

    /// Finished ones stay, crossed out, until the island opens again. That leaves time to undo a wrong click.
    func clearDone() {
        if items.contains(where: \.isDone) { items.removeAll(where: \.isDone) }
    }

    private func save() { defaults.set(try? JSONEncoder().encode(items), forKey: "todos") }
}
