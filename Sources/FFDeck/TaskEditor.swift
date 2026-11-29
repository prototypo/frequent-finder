import PMTCore
import SwiftUI

/// What the task editor fills in.
struct TaskDraft: Equatable {
    var id: String
    var title = ""
    var notes = ""
    var due: Day?
    var priority: Priority?
}

/// Title, notes, due day and priority of the chosen task, in a panel on the board.
/// It came from OpenPMTools' CardEditor. Return saves; esc stops.
struct TaskEditor: View {
    @Environment(DeckModel.self) private var model
    @State var draft: TaskDraft
    @FocusState private var titleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit task").font(.system(size: 20, weight: .semibold))
            TextField("Title", text: $draft.title)
                .textFieldStyle(.roundedBorder)
                .focused($titleFocused)
            Text("Notes").opacity(0.7)
            TextEditor(text: $draft.notes)
                .font(.system(size: 14))
                .frame(height: 140)
                .scrollContentBackground(.hidden)
                .background(.white.opacity(0.12), in: .rect(cornerRadius: 6))
                .accessibilityLabel("Notes")
            HStack {
                Toggle("Due day", isOn: Binding(get: { draft.due != nil }, set: { draft.due = $0 ? (draft.due ?? model.today) : nil }))
                if let due = draft.due {
                    DatePicker("Due day", selection: Binding(get: { due.localDate }, set: { draft.due = Day.today(now: $0) }), displayedComponents: .date)
                        .labelsHidden()
                }
            }
            Picker("Priority", selection: $draft.priority) {
                Text("None").tag(Priority?.none)
                ForEach(Priority.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
            .fixedSize()
            // A change that cannot be saved stays open, with the reason.
            if let error = model.error { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text("⏎ save     esc stop").font(.system(size: 13)).opacity(0.6)
                Spacer()
                Button("Cancel", role: .cancel) { model.taskDraft = nil }.keyboardShortcut(.cancelAction)
                Button("Save") { model.saveTask(draft) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .font(.system(size: 15))
        .padding(22)
        .frame(width: 460)
        .background(Color(white: 0.12), in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)) }
        .shadow(color: .black.opacity(0.6), radius: 30, y: 12)
        .onAppear { titleFocused = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Edit task")
    }
}
