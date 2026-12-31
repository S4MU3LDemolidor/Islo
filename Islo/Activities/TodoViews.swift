import SwiftUI

struct TodoCard: View {
    let model: IslandModel
    @FocusState private var isFocused: Bool

    static let rowHeight: CGFloat = 30
    /// The half row at the bottom shows there's more to scroll to.
    static func listHeight(_ count: Int) -> CGFloat { count == 0 ? 46 : count > 4 ? rowHeight * 4.5 : rowHeight * CGFloat(count) }
    static func height(_ count: Int) -> CGFloat { 8 + 36 + 6 + listHeight(count) + 14 }

    private var todos: TodoStore { model.core.todos }

    var body: some View {
        VStack(spacing: 6) {
            field
            if todos.items.isEmpty { empty } else { list }
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .animation(Motion.morph, value: todos.items)
        .onAppear { if model.isTyping { isFocused = true } }
        .onChange(of: model.isTyping) { _, isTyping in isFocused = isTyping }
    }

    private var field: some View {
        @Bindable var todos = todos
        return HStack(spacing: 9) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(todos.draft.isEmpty ? .white.opacity(0.35) : Palette.action)
                .animation(Motion.press, value: todos.draft.isEmpty)
            TextField(L("Add a to-do"), text: $todos.draft, prompt: Text(L("What do you want to remember?")).foregroundStyle(.white.opacity(0.4)))
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .focused($isFocused)
                .onSubmit { model.submitTodo() }
                .onExitCommand { model.close() }
                .onChange(of: todos.draft) { _, new in if !new.isEmpty { model.keepOpen() } }
            Text(todos.draft.isEmpty ? model.core.settings.quickAdd.title : "↩")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
                .opacity(model.core.settings.quickAddIsOn || !todos.draft.isEmpty ? 1 : 0)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(.white.opacity(isFocused ? 0.13 : 0.08), in: .rect(cornerRadius: 12, style: .continuous))
        .animation(Motion.press, value: isFocused)
    }

    private var empty: some View {
        Text(L("Nothing to do"))
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: Self.listHeight(0))
            .transition(.opacity)
    }

    private var list: some View {
        let overflows = todos.items.count > 4
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(todos.items) { item in
                    TodoRow(item: item, todos: todos)
                        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                }
            }
            .padding(.bottom, overflows ? 12 : 0)
        }
        .scrollIndicators(.never)
        .scrollDisabled(!overflows)
        .frame(height: Self.listHeight(todos.items.count))
        .mask {
            LinearGradient(stops: [.init(color: .black, location: overflows ? 0.82 : 1), .init(color: .black.opacity(overflows ? 0 : 1), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
    }
}

private struct TodoRow: View {
    let item: Todo
    let todos: TodoStore
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(item.isDone ? Palette.green : .white.opacity(isHovered ? 0.8 : 0.45))
                .contentTransition(.symbolEffect(.replace))
            Text(item.title)
                .font(.system(size: 13, weight: .medium))
                .strikethrough(item.isDone, color: .white.opacity(0.4))
                .foregroundStyle(.white.opacity(item.isDone ? 0.4 : 0.95))
                .lineLimit(1)
                .help(item.title)
            Spacer(minLength: 6)
            if isHovered {
                Button { todos.remove(item) } label: {
                    Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white.opacity(0.6)).frame(width: 22, height: 22)
                }
                .buttonStyle(IslandButtonStyle())
                .accessibilityLabel(L("Delete \(item.title)"))
                .help(L("Delete"))
                .transition(.opacity)
            }
        }
        .padding(.leading, 11)
        .padding(.trailing, 6)
        .frame(height: TodoCard.rowHeight)
        .background(.white.opacity(isHovered ? 0.07 : 0), in: .rect(cornerRadius: 9, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { withAnimation(Motion.press) { todos.toggle(item) } }
        .onHover { isHovered = $0 }
        .animation(Motion.press, value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(item.isDone ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { todos.toggle(item) }
        .accessibilityAction(named: L("Delete")) { todos.remove(item) }
    }
}
