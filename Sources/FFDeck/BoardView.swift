import FFCore
import PMTCore
import SwiftUI

/// The tab below a project card that has a Kanban board: the board's columns with their task counts.
/// A click, or shift-down, shows the project's application card. The board is one of its apps.
struct BoardTab: View {
    @Environment(DeckModel.self) private var model
    let columns: [BoardColumn]

    static let height: CGFloat = 46

    var body: some View {
        Button {
            model.enter(.card)
        } label: {
            HStack(spacing: 18) {
                Label("Kanban board", systemImage: "rectangle.split.3x1").fontWeight(.semibold)
                ForEach(columns) { column in
                    Text("\(column.name) \(column.total)").opacity(0.75).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text("⇧↓ applications").opacity(0.6).fixedSize()
            }
            .font(.system(size: 15))
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .background(.white.opacity(0.14), in: .rect(bottomLeadingRadius: 14, bottomTrailingRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show the applications of this project. Kanban board: " + columns.map { "\($0.name): \($0.total)" }.joined(separator: ", "))
    }
}

/// The tab below a card of the top level: the project cards are one level down.
struct LevelTab: View {
    @Environment(DeckModel.self) private var model
    let projects: Int

    var body: some View {
        Button {
            model.switchLevel()
        } label: {
            HStack(spacing: 18) {
                Label("Projects", systemImage: "square.stack.3d.up")
                Text("\(projects)").monospacedDigit().opacity(0.7)
                Spacer(minLength: 0)
                Text("⇧↓ show").fixedSize()
            }
            .font(.system(size: 15))
            .opacity(0.8)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .frame(height: BoardTab.height)
            .background(.white.opacity(0.1), in: .rect(bottomLeadingRadius: 14, bottomTrailingRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show the \(projects) project cards")
    }
}

/// The tab below a project card with no board: a click, or shift-down, shows the project's application card.
/// A new board is made from there. A deleted board comes back with key U, here on the project card.
struct NewBoardTab: View {
    @Environment(DeckModel.self) private var model

    var body: some View {
        Button {
            model.enter(.card)
        } label: {
            HStack(spacing: 18) {
                // A board that was deleted can come back; the tab says so for as long as the trash keeps it.
                if let deleted = model.deletedBoard(of: model.card) {
                    Label("Deleted Kanban board", systemImage: "rectangle.split.3x1")
                    Text("deleted \(deleted.deleted.formatted(.dateTime.day().month(.abbreviated)))")
                    Spacer(minLength: 0)
                    Text("U bring it back     ⇧↓ applications").fixedSize()
                } else {
                    Label("No Kanban board", systemImage: "rectangle.split.3x1")
                    Spacer(minLength: 0)
                    Text("⇧↓ applications").fixedSize()
                }
            }
            .font(.system(size: 15))
            .opacity(0.55)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .frame(height: BoardTab.height)
            .background(.white.opacity(0.07), in: .rect(bottomLeadingRadius: 14, bottomTrailingRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show the applications of this project. It has no Kanban board.")
    }
}

/// The "new board" panel: the names of the columns, with commas between them. It came from OpenPMTools' board setup.
struct BoardSetup: View {
    @Environment(DeckModel.self) private var model
    let name: String
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New Kanban board for \(name)").font(.system(size: 20, weight: .semibold)).lineLimit(2)
            Text("Columns, with a comma between the names").opacity(0.7)
            TextField("To Do, Doing, Done", text: Binding(get: { model.boardSetup ?? "" }, set: {
                // Only while the panel is open; a field that closes writes its text one more time.
                if model.boardSetup != nil { model.boardSetup = $0 }
            }))
            .textFieldStyle(.plain)
            .font(.system(size: 18, weight: .medium))
            .padding(10)
            .background(.white.opacity(0.14), in: .rect(cornerRadius: 8))
            .focused($typing)
            .onSubmit { model.createBoard() }
            .onExitCommand { model.boardSetup = nil }
            .onAppear { typing = true }
            Text("The last column is Done. A task that goes there is finished.").font(.system(size: 13)).opacity(0.7)
            // Names the core does not accept stay in the field, with the reason.
            if let error = model.error { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            Text("⏎ make the board     esc stop").font(.system(size: 13)).opacity(0.6)
        }
        .font(.system(size: 15))
        .padding(22)
        .frame(width: 520)
        .background(Color(white: 0.12), in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)) }
        .shadow(color: .black.opacity(0.6), radius: 30, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("New Kanban board")
    }
}

/// A project's Kanban board as one wide card: its columns side by side, each with its tasks.
/// The arrows choose a task; see the hint line for what changes it.
struct BoardCard: View {
    @Environment(DeckModel.self) private var model
    let name: String
    let columns: [BoardColumn]
    let art: CardArt
    /// This card is the Big Board: the tasks of all projects, each with its project's name.
    var isBig = false
    @FocusState private var typing: Bool
    /// The column a dragged task is over.
    @State private var dropColumn: String?

    var body: some View {
        ZStack {
            art
            Color.black.opacity(0.75)
            VStack(alignment: .leading, spacing: 14) {
                Text(isBig ? "BIG BOARD" : "KANBAN BOARD").font(.system(size: 15, weight: .semibold)).tracking(2).opacity(0.7)
                Text(name).font(.system(size: 40, weight: .semibold)).lineLimit(1)
                HStack(alignment: .top, spacing: 16) {
                    ForEach(columns) { column in
                        self.column(column)
                    }
                    if columns.isEmpty { Text("No project has a board yet.").font(.title2).opacity(0.8).frame(maxWidth: .infinity, maxHeight: .infinity) }
                }
                Text(isBig ? "↑ ↓ ← → choose     ⇧← ⇧→ move     ⏎ edit     D done     N new     ⌫ delete     U undelete     / search     B or esc back"
                     : "↑ ↓ ← → choose     ⇧← ⇧→ move     ⏎ edit     D done     N new     ⌫ delete     U undelete     C column     / search     B big board     ⇧⌫ delete board     ⇧↑ applications")
                    .font(.system(size: 14))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(0.6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(36)
            // Two board cards exist while the Big Board shows; only the one in view has the panels.
            if isBig == model.bigBoard { panels }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isBig ? "Big Board: the tasks of all projects" : "Kanban board of \(name)")
    }

    /// The panels that open on top of the board: the task editor, the column panel, and the two "delete?" questions.
    @ViewBuilder private var panels: some View {
            if let choice = model.undeleteChoice {
                let deleted = model.deletedTasks, name = model.projectName
                Color.black.opacity(0.55).contentShape(.rect).onTapGesture { model.undeleteChoice = nil }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Deleted tasks").font(.system(size: 20, weight: .semibold))
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(deleted.enumerated()), id: \.element.card.id) { i, task in
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(task.card.title).font(.system(size: 16, weight: .medium)).lineLimit(2)
                                        Text([isBig ? name(task.project) : nil, task.column ?? "Done",
                                              "deleted \(task.deleted.formatted(.dateTime.day().month(.abbreviated)))"].compactMap { $0 }.joined(separator: "  ·  "))
                                            .font(.system(size: 12, weight: .semibold)).opacity(0.8)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(.white.opacity(i == choice ? 0.24 : 0.08), in: .rect(cornerRadius: 8))
                                    .overlay { if i == choice { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.7), lineWidth: 1.5) } }
                                    .contentShape(.rect)
                                    .onTapGesture { model.undeleteChoice = i }
                                    .id(task.card.id)
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(i == choice ? .isSelected : [])
                                }
                            }
                        }
                        .onChange(of: choice) { _, i in
                            if deleted.indices.contains(i) { withAnimation(glide) { proxy.scrollTo(deleted[i].card.id) } }
                        }
                    }
                    // As tall as its tasks need, up to a limit; then it scrolls.
                    .frame(height: min(CGFloat(deleted.count) * 64, 420))
                    if let error = model.error { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                    Text("↑ ↓ choose     ⏎ bring it back     any other key closes     They stay \(Trash.days) days.").font(.system(size: 13)).opacity(0.6)
                }
                .font(.system(size: 15))
                .padding(22)
                .frame(width: 560)
                .background(Color(white: 0.12), in: .rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)) }
                .shadow(color: .black.opacity(0.6), radius: 30, y: 12)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Deleted tasks")
            }
            if isBig, model.newTaskTitle != nil, let project = model.newTaskProject {
                let projects = model.boardProjects
                Color.black.opacity(0.55).contentShape(.rect).onTapGesture { model.newTaskTitle = nil }
                VStack(alignment: .leading, spacing: 12) {
                    Text("New task").font(.system(size: 20, weight: .semibold))
                    // The project is a word, with its place in the list: the arrows change it.
                    HStack(spacing: 10) {
                        Text("Project").opacity(0.7)
                        Text(projects.first { $0.id == project }?.name ?? "").font(.system(size: 17, weight: .semibold))
                        Text("\((projects.firstIndex { $0.id == project } ?? 0) + 1) of \(projects.count)     ↑ ↓ change").font(.system(size: 13)).opacity(0.6)
                    }
                    .accessibilityElement(children: .combine)
                    TextField("Title of the task", text: Binding(get: { model.newTaskTitle ?? "" }, set: {
                        // Only while the panel is open; a field that closes writes its text one more time.
                        if model.newTaskTitle != nil { model.newTaskTitle = $0 }
                    }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .medium))
                    .padding(10)
                    .background(.white.opacity(0.14), in: .rect(cornerRadius: 8))
                    .focused($typing)
                    .onSubmit { model.addTask() }
                    .onExitCommand { model.newTaskTitle = nil }
                    .onAppear { typing = true }
                    Text("⏎ add the task     esc stop").font(.system(size: 13)).opacity(0.6)
                }
                .font(.system(size: 15))
                .padding(22)
                .frame(width: 520)
                .background(Color(white: 0.12), in: .rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)) }
                .shadow(color: .black.opacity(0.6), radius: 30, y: 12)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("New task")
            }
            if let draft = model.taskDraft {
                // The board is dim and takes no clicks while the editor is open.
                Color.black.opacity(0.55).contentShape(.rect)
                TaskEditor(draft: draft).id(draft.id)
            }
            if let panel = model.columnPanel, let column = model.chosenColumn(in: columns) {
                Color.black.opacity(0.55).contentShape(.rect).onTapGesture { model.columnPanel = nil }
                ColumnPanelView(panel: panel, column: column)
            }
            if model.deletingBoard {
                let open = columns.filter { !$0.isDone }.map(\.total).reduce(0, +), done = columns.last { $0.isDone }?.total ?? 0
                Color.black.opacity(0.55).contentShape(.rect).onTapGesture { model.deletingBoard = false }
                VStack(spacing: 12) {
                    Text("Delete the whole board?").font(.system(size: 20, weight: .semibold))
                    Text(name).font(.system(size: 16, weight: .medium)).multilineTextAlignment(.center).lineLimit(2)
                    Text("It has \(open) open \(open == 1 ? "task" : "tasks") and \(done) finished \(done == 1 ? "task" : "tasks"). All of them go.")
                    Text("For \(Trash.days) days, U on the project's card brings the board back.").opacity(0.7)
                    HStack(spacing: 12) {
                        Button("Keep", role: .cancel) { model.deletingBoard = false }
                        Button("Delete the board", role: .destructive) { model.deleteBoard() }
                    }
                    .padding(.top, 4)
                    Text("⇧⌫ again deletes     any other key keeps").font(.system(size: 13)).opacity(0.6)
                }
                .font(.system(size: 15))
                .padding(22)
                .frame(width: 460)
                .background(Color(white: 0.12), in: .rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)) }
                .shadow(color: .black.opacity(0.6), radius: 30, y: 12)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Delete the whole board?")
            }
            if let id = model.deletingTask, let task = columns.flatMap(\.tasks).first(where: { $0.id == id }) {
                Color.black.opacity(0.55).contentShape(.rect).onTapGesture { model.deletingTask = nil }
                VStack(spacing: 12) {
                    Text("Delete this task?").font(.system(size: 20, weight: .semibold))
                    Text(task.title).font(.system(size: 16, weight: .medium)).multilineTextAlignment(.center).lineLimit(3)
                    Text("For \(Trash.days) days, U on the board brings it back.").opacity(0.7)
                    HStack(spacing: 12) {
                        Button("Keep", role: .cancel) { model.deletingTask = nil }
                        Button("Delete", role: .destructive) { model.deleteTask() }
                    }
                    .padding(.top, 4)
                    Text("⌫ again deletes     any other key keeps").font(.system(size: 13)).opacity(0.6)
                }
                .font(.system(size: 15))
                .padding(22)
                .frame(width: 420)
                .background(Color(white: 0.12), in: .rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)) }
                .shadow(color: .black.opacity(0.6), radius: 30, y: 12)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Delete this task?")
            }
    }

    private func column(_ column: BoardColumn) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // The count stays in view when a long name is cut short.
            HStack(spacing: 8) {
                Text(column.name.uppercased()).lineLimit(1)
                Text("\(column.total)").fixedSize()
            }
            .font(.system(size: 13, weight: .semibold))
            .tracking(1.5)
            .opacity(0.65)
            // A new task goes to the chosen column.
            if !isBig, !model.bigBoard, column.id == model.newTaskColumn(in: columns)?.id, model.newTaskTitle != nil {
                TextField("New task. Return adds it, esc stops.", text: Binding(get: { model.newTaskTitle ?? "" }, set: {
                    // Only while the field is open. A field that closes writes its text one more time,
                    // and that write must not open the field again.
                    if model.newTaskTitle != nil { model.newTaskTitle = $0 }
                }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .medium))
                    .padding(10)
                    .background(.white.opacity(0.22), in: .rect(cornerRadius: 8))
                    .focused($typing)
                    .onSubmit { model.addTask() }
                    .onExitCommand { model.newTaskTitle = nil }
                    .onAppear { typing = true }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    // Lazy: a column can have more than a hundred tasks.
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if column.tasks.isEmpty { Text("No tasks").font(.system(size: 15)).opacity(0.5) }
                        ForEach(column.tasks) { task in
                            // A drop on a task puts the dragged task next to it. A finished task takes no place in an order.
                            TaskTile(task: task, isSelected: task.id == model.taskSelection, canDrag: !column.isDone) { id, below in
                                model.dropTask(id, to: column.name, onto: column.isDone ? nil : task.id, below: below)
                            }
                            .id(task.id)
                            .onTapGesture {
                                model.taskSelection = task.id
                                model.columnChoice = column.id
                            }
                        }
                        if column.total > column.tasks.count {
                            Text("The newest \(column.tasks.count) of \(column.total).").font(.system(size: 13)).opacity(0.5)
                        }
                    }
                }
                // Keeps the chosen task in view, so the arrow keys also scroll a long column.
                .onChange(of: model.taskSelection) { _, id in
                    if let id, column.tasks.contains(where: { $0.id == id }) { withAnimation(glide) { proxy.scrollTo(id) } }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(dropColumn == column.id ? 0.2 : 0.08), in: .rect(cornerRadius: 14))
        // The chosen column has a border: the column panel and a new task go to it.
        .overlay { if column.id == model.chosenColumn(in: columns)?.id { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.3)) } }
        // A drop on the empty part of a column puts the task last in it. The last column finishes it.
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            return model.dropTask(id, to: column.name, onto: nil, below: false)
        } isTargeted: { dropColumn = $0 ? column.id : (dropColumn == column.id ? nil : dropColumn) }
    }
}

/// The column panel: what can be done with the chosen column, one key for each, or the field for a name.
/// The same actions as the column menu of OpenPMTools.
struct ColumnPanelView: View {
    @Environment(DeckModel.self) private var model
    let panel: ColumnPanel
    let column: BoardColumn
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch panel {
            case .menu:
                Text("Column “\(column.name)”").font(.system(size: 20, weight: .semibold)).lineLimit(2)
                ForEach(["R     give it a new name", "A     add a column after it", "←  →     move it left or right",
                         "⌫     delete it (only a column with no tasks)"], id: \.self) { Text($0) }
                Text(column.isDone ? "This is the last column, Done. It cannot move and cannot be deleted." : "The last column, Done, stays last.")
                    .font(.system(size: 13)).opacity(0.7)
            case .rename(let text):
                Text("New name for “\(column.name)”").font(.system(size: 20, weight: .semibold)).lineLimit(2)
                field(text, prompt: column.name) { model.columnPanel = .rename($0) } submit: { model.renameColumn(to: $0) }
            case .add(let text):
                Text("New column after “\(column.name)”").font(.system(size: 20, weight: .semibold)).lineLimit(2)
                field(text, prompt: "Name of the column") { model.columnPanel = .add($0) } submit: { model.addColumn($0) }
            }
            // An action the core does not allow leaves the panel open, with the reason.
            if let error = model.error { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            Text(panel == .menu ? "any other key closes" : "⏎ save     esc back").font(.system(size: 13)).opacity(0.6)
        }
        .font(.system(size: 15))
        .padding(22)
        .frame(width: 460, alignment: .leading)
        .background(Color(white: 0.12), in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25)) }
        .shadow(color: .black.opacity(0.6), radius: 30, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Column \(column.name)")
    }

    private func field(_ text: String, prompt: String, set: @escaping (String) -> Void, submit: @escaping (String) -> Void) -> some View {
        TextField(prompt, text: Binding(get: { text }, set: {
            // Only while this field is open; a field that closes writes its text one more time.
            if model.columnPanel == panel { set($0) }
        }))
        .textFieldStyle(.plain)
        .font(.system(size: 18, weight: .medium))
        .padding(10)
        .background(.white.opacity(0.14), in: .rect(cornerRadius: 8))
        .focused($typing)
        .onSubmit { submit(text) }
        .onExitCommand { model.columnPanel = .menu }
        .onAppear { typing = true }
    }
}

/// One task on the board: its title, then its priority and day when it has them, then the start of its notes.
struct TaskTile: View {
    let task: BoardTask
    let isSelected: Bool
    /// A finished task cannot be dragged.
    var canDrag = false
    /// A dragged task's id dropped on this task; true when it landed on the lower half.
    var drop: (String, Bool) -> Bool = { _, _ in false }
    @State private var height: CGFloat = 0
    @State private var isTarget = false

    var body: some View {
        if canDrag {
            tile.onDrag { NSItemProvider(object: task.id as NSString) }
        } else {
            tile
        }
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title).font(.system(size: 16, weight: .medium)).lineLimit(3)
            // Words and marks, not colour, say what matters.
            if !facts.isEmpty { Text(facts).font(.system(size: 12, weight: .semibold)).opacity(0.8) }
            if let notes = task.notes, !notes.isEmpty {
                Text(notes).font(.system(size: 13)).opacity(0.6).lineLimit(2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(isSelected ? 0.26 : 0.1), in: .rect(cornerRadius: 8))
        .overlay { if isSelected || isTarget { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(isTarget ? 1 : 0.7), lineWidth: isTarget ? 2.5 : 1.5) } }
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .dropDestination(for: String.self) { ids, location in
            guard let id = ids.first else { return false }
            return drop(id, location.y > height / 2)
        } isTargeted: { isTarget = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var facts: String { [task.tag, task.priority, task.date].compactMap { $0 }.joined(separator: "  ·  ") }
}
