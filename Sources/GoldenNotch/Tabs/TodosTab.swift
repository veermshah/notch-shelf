import AppKit
import SwiftUI

/// A to-do list: type and press Return to add, click the circle to check off, hover for move and delete.
struct TodosTab: View {
    @ObservedObject var store: TodoStore
    @ObservedObject var model: NotchViewModel
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var openCount: Int { store.items.filter { !$0.done }.count }

    var body: some View {
        NotchCard(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    CardTitle(text: openCount == 0 ? "To-do" : "To-do · \(openCount)", symbol: "checklist")
                    if store.usesReminders {
                        Label("Reminders", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.tertiary)
                            .help("This list is your Apple Reminders list, so it syncs wherever Reminders does")
                    }
                    Spacer()
                    if store.items.contains(where: \.done) {
                        Button("Clear Done") { withAnimation(Theme.spring) { store.clearDone() } }
                            .buttonStyle(QuietTextButtonStyle())
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white.opacity(0.5))
                    TextField("Add a to-do and press Return", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($focused)
                        .onReceive(NotificationCenter.default.publisher(for: .notchFieldEscape)) { _ in
                            if focused { draft = "" }
                        }
                        .onSubmit {
                            withAnimation(Theme.spring) { store.add(draft) }
                            draft = ""
                            focused = true
                        }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))

                if store.items.isEmpty {
                    HintText(text: store.remindersDenied
                        ? "GoldenNotch can't open Reminders. Allow it in System Settings, Privacy & Security, Reminders."
                        : "Nothing to do. Add something above; it stays on your Mac, or in Apple Reminders if you turn that on in Settings.")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 1) {
                            ForEach(store.items) { item in
                                TodoRow(item: item, store: store)
                            }
                        }
                    }
                }
            }
        }
        .onChange(of: focused) { value in model.isTyping = value }
        .onDisappear { model.isTyping = false }
    }
}

struct TodoRow: View {
    let item: TodoStore.Item
    @ObservedObject var store: TodoStore
    @State private var hover = false
    @State private var editing = false
    @State private var text = ""
    @FocusState private var editFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(Theme.spring) { store.toggle(item) }
            } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(item.done ? Color.green.opacity(0.85) : Color.white.opacity(0.55))
            }
            .buttonStyle(.plain)
            .help(item.done ? "Mark as not done" : "Mark as done")

            if editing {
                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($editFocused)
                    .onSubmit { finishEditing() }
                    .onExitCommand { editing = false }
                    .onReceive(NotificationCenter.default.publisher(for: .notchFieldEscape)) { _ in
                        if editFocused { editing = false }
                    }
            } else {
                Text(item.title)
                    .font(.system(size: 13))
                    .strikethrough(item.done, color: Color.white.opacity(0.4))
                    .foregroundStyle(item.done ? Color.white.opacity(0.4) : Color.white.opacity(0.9))
                    .lineLimit(2)
                    .onTapGesture(count: 2) { startEditing() }
            }
            Spacer(minLength: 4)
            if hover && !editing {
                if !item.done && !store.usesReminders {
                    Button { withAnimation(Theme.spring) { store.move(item, by: -1) } } label: { Image(systemName: "chevron.up") }
                        .buttonStyle(CircleIconButtonStyle(size: 20))
                        .help("Move up")
                    Button { withAnimation(Theme.spring) { store.move(item, by: 1) } } label: { Image(systemName: "chevron.down") }
                        .buttonStyle(CircleIconButtonStyle(size: 20))
                        .help("Move down")
                }
                Button { withAnimation(Theme.spring) { store.delete(item) } } label: { Image(systemName: "xmark") }
                    .buttonStyle(CircleIconButtonStyle(size: 20))
                    .help("Delete")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(hover ? 0.06 : 0)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            Button(item.done ? "Mark as Not Done" : "Mark as Done") { store.toggle(item) }
            Button("Rename") { startEditing() }
            if !item.done && !store.usesReminders {
                Button("Move Up") { store.move(item, by: -1) }
                Button("Move Down") { store.move(item, by: 1) }
            }
            Divider()
            Button("Delete") { store.delete(item) }
        }
    }

    private func startEditing() {
        text = item.title
        editing = true
        DispatchQueue.main.async { editFocused = true }
    }

    private func finishEditing() {
        store.rename(item, to: text)
        editing = false
    }
}
