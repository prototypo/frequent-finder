import Foundation
import FFCore

public enum PMTCLI {
    public static let usage = """
    Usage:
      pmt projects [--json]
      pmt project add <name>
      pmt project remove <name> [--force]
      pmt project rename <name> <new>
      pmt board <project> [--json]
      pmt board create <project> <column> <column>...   (the last column is Done)
      pmt board delete <project> [--force]
      pmt board undelete <project>
      pmt board list [--json]
      pmt board attach <project-id> <project-name>
      pmt column add <project> <name> [--at N]
      pmt column rename <project> <name> <new>
      pmt column move <project> <name> <N>
      pmt column remove <project> <name>
      pmt task add <project> <title> [--notes "..."] [--column <name>] [--due YYYY-MM-DD] [--priority low|medium|high]
      pmt task edit <id> [--title "..."] [--notes "..."] [--due YYYY-MM-DD|none] [--priority low|medium|high|none]
      pmt task move <id> <column>
      pmt task done <id>
      pmt task delete <id>
      pmt task undelete <id>
      pmt task restore <id>
      pmt task show <id>
      pmt search <text> [--done] [--json]
      pmt open                              (every open task: id, project, column, title, due, priority)
      pmt finished [days]                   (the tasks finished in the last days (7): project, day, title)
      pmt trash                             (deleted tasks and boards; they stay 30 days)
      pmt help
    Positions (--at, column move) count from 1.
    Data file: Kanban/boards.json in the FF Claude vault (override with PMT_CONFIG)
    """

    /// `cards` are the Deck's cards: a project is found by its card's name, and a card with an id is a project
    /// also when the old project list does not have it.
    public static func run(_ argv: [String], store: BoardsStore, ffStore: ConfigStore, cards: [ProjectCard] = [],
                           now: Date = Date()) throws -> String {
        var args = argv
        let json = takeFlag("--json", from: &args)
        let force = takeFlag("--force", from: &args)
        let done = takeFlag("--done", from: &args)
        let notes = try takeOption("--notes", from: &args)
        let title = try takeOption("--title", from: &args)
        let column = try takeOption("--column", from: &args)
        let atText = try takeOption("--at", from: &args)
        // nil: not given; .some(nil): "none" (clear).
        let due = try takeOption("--due", from: &args).map { (s: String) throws -> Day? in
            if s.lowercased() == "none" { return nil }
            guard let d = Day(s) else { throw PMTError.badDue(s) }
            return d
        }
        let priority = try takeOption("--priority", from: &args).map { (s: String) throws -> Priority? in
            if s.lowercased() == "none" { return nil }
            guard let p = Priority(argument: s) else { throw PMTError.badPriority(s) }
            return p
        }
        let today = Day.today(now: now)
        let at = try atText.map { (s: String) throws -> Int in
            guard let n = Int(s), n >= 1 else { throw PMTError.usage(usage) }
            return n - 1
        }
        guard let command = args.first else { throw PMTError.usage(usage) }
        if ["help", "--help", "-h"].contains(command) { return usage }
        if args.contains(where: { $0.hasPrefix("--") }) { throw PMTError.usage(usage) }
        let a = Array(args.dropFirst())
        let ff = Catalog.loadFrequentFinder(ffStore).config.withCards(cards)
        let withCard = Set(cards.compactMap { $0.property("id").flatMap { UUID(uuidString: $0) } })
        /// Where a project is from: a card of the Deck, only the old project list, or only the boards file.
        func source(_ p: ProjectEntry) -> String { p.ff == nil ? "own" : withCard.contains(p.id) ? "card" : "FrequentFinder" }

        func catalog(_ f: BoardsFile) -> Catalog { Catalog(ff: ff, file: f) }
        func need(_ n: Int) throws { if a.count != n { throw PMTError.usage(usage) } }
        /// Read, resolve names, edit, save. `body` returns the output.
        func edit(_ body: (inout BoardsFile, Catalog) throws -> String) throws -> String {
            var out = ""
            try store.update(ff: ff) { f in out = try body(&f, catalog(f)) }
            return out
        }
        func projectName(_ c: Catalog, _ id: UUID) -> String { c.entry(for: id)?.name ?? "(orphaned)" }
        func show(_ id: String, _ f: BoardsFile) throws -> CardLocation {
            guard let l = f.locate(id) else { throw PMTError.noSuchTask(id) }
            return l
        }

        switch command {
        case "projects":
            try need(0)
            let f = try store.load(), c = catalog(f)
            // inactive FF projects are listed too
            let inactive = ff.projects.filter { !$0.active }.map { ProjectEntry(id: $0.id, name: $0.name, ff: $0) }
            let all = (c.ffProjects.map { ($0, f.board(for: $0.id) != nil) } + inactive.map { ($0, f.board(for: $0.id) != nil) }
                + c.ownProjects.map { ($0, f.board(for: $0.id) != nil) })
            if json {
                return try render(all.map { ["name": $0.name, "source": source($0),
                                              "hasBoard": $1, "active": $0.isActive] as [String: Any] })
            }
            if all.isEmpty { return "No projects. Add one with: pmt project add <name>" }
            return all.map { p, b in
                [p.name, source(p), b ? "board" : "no board"]
                    .joined(separator: "\t") + (p.isActive ? "" : "\t(inactive)")
            }.joined(separator: "\n")

        case "project":
            guard let sub = a.first else { throw PMTError.usage(usage) }
            let r = Array(a.dropFirst())
            switch sub {
            case "add":
                guard r.count == 1 else { throw PMTError.usage(usage) }
                return try edit { f, _ in try f.addOwnProject(r[0], ff: ff); return "" }
            case "remove", "rename":
                guard r.count == (sub == "remove" ? 1 : 2) else { throw PMTError.usage(usage) }
                return try edit { f, c in
                    let p: ProjectEntry
                    do { p = try c.resolve(r[0], ownOnly: true) }
                    catch PMTError.noSuchProject {
                        // not an own project: say so if FrequentFinder has it
                        let q = try c.resolve(r[0])
                        throw PMTError.usage("'\(q.name)' belongs to FrequentFinder; use 'ff \(sub)' instead.")
                    }
                    if sub == "remove" { try f.removeOwnProject(p.id, force: force) }
                    else { try f.renameOwnProject(p.id, to: r[1], ff: ff) }
                    return ""
                }
            default: throw PMTError.usage(usage)
            }

        case "board":
            guard let sub = a.first else { throw PMTError.usage(usage) }
            let r = Array(a.dropFirst())
            switch sub {
            case "create":
                guard r.count >= 3 else { throw PMTError.usage(usage) }
                return try edit { f, c in try f.createBoard(project: try c.resolve(r[0]).id, columns: Array(r.dropFirst())); return "" }
            case "delete":
                guard r.count == 1 else { throw PMTError.usage(usage) }
                // To the trash: `pmt board undelete` brings it back.
                try store.trashBoard(project: try catalog(try store.load()).resolve(r[0]).id, force: force, ff: ff, now: now)
                return ""
            case "undelete":
                guard r.count == 1 else { throw PMTError.usage(usage) }
                try store.undeleteBoard(project: try catalog(try store.load()).resolve(r[0]).id, ff: ff)
                return ""
            case "list":
                guard r.isEmpty else { throw PMTError.usage(usage) }
                let f = try store.load(), c = catalog(f)
                let rows = f.boards.map { b -> (name: String, id: UUID, open: Int, done: Int) in
                    (projectName(c, b.project), b.project, b.columns.dropLast().reduce(0) { $0 + $1.tasks.count }, b.archive.count)
                }
                if json {
                    return try render(rows.map { ["project": $0.name, "id": $0.id.uuidString, "open": $0.open, "done": $0.done] as [String: Any] })
                }
                return rows.map { "\($0.name)\t\($0.id.uuidString)\t\($0.open) open, \($0.done) done" }.joined(separator: "\n")
            case "attach":
                guard r.count == 2, let id = UUID(uuidString: r[0]) else { throw PMTError.usage(usage) }
                return try edit { f, c in try f.attachBoard(id, to: try c.resolve(r[1]).id); return "" }
            default:
                guard a.count == 1 else { throw PMTError.usage(usage) }
                let f = try store.load()
                let p = try catalog(f).resolve(a[0])
                guard let b = f.board(for: p.id) else { throw PMTError.noBoard }
                if json {
                    return try render(["project": p.name, "columns": b.columns.enumerated().map { i, col in
                        ["name": col.name, "done": i == b.columns.count - 1,
                         "tasks": displayOrder(col.tasks, today: today) { $0 }.map { t in
                             var o: [String: Any] = ["id": t.id, "title": t.title, "notes": t.notes ?? ""]
                             o["due"] = t.due?.text
                             o["priority"] = t.priority?.rawValue
                             o["effectivePriority"] = t.effectivePriority(today: today)?.rawValue
                             return o
                         }] as [String: Any]
                    }] as [String: Any])
                }
                return b.columns.enumerated().map { i, col in
                    ([col.name + (i == b.columns.count - 1 ? " (done)" : "")] + displayOrder(col.tasks, today: today) { $0 }.map { t in
                        var line = "  \(t.id)  \(t.title)"
                        if let p = t.effectivePriority(today: today) {
                            line += "  [\(p.symbol) \(p.label)\(t.isRaised(today: today) ? ", raised" : "")]"
                        }
                        if let d = t.due { line += "  [due \(d.text)]" }
                        return line
                    })
                        .joined(separator: "\n")
                }.joined(separator: "\n")
            }

        case "column":
            guard a.count >= 3 else { throw PMTError.usage(usage) }
            let sub = a[0], r = Array(a.dropFirst())
            return try edit { f, c in
                let p = try c.resolve(r[0]).id
                switch (sub, r.count) {
                case ("add", 2): try f.addColumn(r[1], project: p, at: at)
                case ("rename", 3): try f.renameColumn(r[1], to: r[2], project: p)
                case ("move", 3):
                    guard let n = Int(r[2]), n >= 1 else { throw PMTError.usage(usage) }
                    try f.moveColumn(r[1], to: n - 1, project: p)
                case ("remove", 2): try f.removeColumn(r[1], project: p)
                default: throw PMTError.usage(usage)
                }
                return ""
            }

        case "task":
            guard let sub = a.first else { throw PMTError.usage(usage) }
            let r = Array(a.dropFirst())
            switch (sub, r.count) {
            case ("add", 2):
                return try edit { f, c in
                    let p = try c.resolve(r[0]).id
                    return try f.addCard(project: p, title: r[1], notes: notes, column: column,
                                         due: due ?? nil, priority: priority ?? nil, now: now)
                }
            case ("edit", 1):
                return try edit { f, _ in
                    try f.editCard(r[0], title: title, notes: notes)
                    if let due { try f.setDue(r[0], due) }
                    if let priority { try f.setPriority(r[0], priority) }
                    return ""
                }
            case ("move", 2):
                return try edit { f, _ in try f.moveCard(r[0], to: r[1], at: at, now: now) ? "Archived \(r[0])" : "" }
            case ("done", 1):
                return try edit { f, _ in
                    guard let l = f.locate(r[0]), let b = f.board(for: l.project), let last = b.columns.last?.name
                    else { throw PMTError.noSuchTask(r[0]) }
                    try f.moveCard(r[0], to: last, now: now)
                    return "Archived \(r[0])"
                }
            // To the trash: `pmt task undelete` brings it back.
            case ("delete", 1): try store.trashCard(r[0], ff: ff, now: now); return ""
            case ("undelete", 1): try store.undeleteCard(r[0], ff: ff); return ""
            case ("restore", 1): return try edit { f, _ in try f.restoreCard(r[0]); return "" }
            case ("show", 1):
                let f = try store.load()
                let l = try show(r[0], f)
                let col = l.column ?? "Done " + ISO8601DateFormatter().string(from: l.done ?? now)
                var s = "id: \(l.card.id)\ntitle: \(l.card.title)\nproject: \(projectName(catalog(f), l.project))\ncolumn: \(col)"
                if let d = l.card.due { s += "\ndue: \(d.text)" }
                if let p = l.card.effectivePriority(today: today) {
                    s += "\npriority: \(p.label)" + (l.card.isRaised(today: today) ? " (raised: due soon)" : "")
                }
                if let n = l.card.notes { s += "\n\n" + n }
                return s
            default: throw PMTError.usage(usage)
            }

        case "trash":
            try need(0)
            let bin = try store.trash.load(), c = catalog(try store.load())
            func day(_ d: Date) -> String { String(ISO8601DateFormatter().string(from: d).prefix(10)) }
            let lines = bin.boards.map { "board\t\(projectName(c, $0.board.project))\tdeleted \(day($0.deleted))" }
                + bin.tasks.map { "\($0.card.id)\t\(projectName(c, $0.project))\t\($0.column ?? "Done")\t\($0.card.title)\tdeleted \(day($0.deleted))" }
            return lines.isEmpty ? "The trash is empty." : lines.joined(separator: "\n")

        case "search":
            guard a.count == 1 else { throw PMTError.usage(usage) }
            let f = try store.load(), c = catalog(f)
            let hits = f.search(a[0], includeDone: done)
            func col(_ l: CardLocation) -> String { l.column ?? "Done" }
            if json {
                return try render(hits.map { ["id": $0.card.id, "project": projectName(c, $0.project), "column": col($0),
                                              "title": $0.card.title] as [String: Any] })
            }
            if hits.isEmpty { return "No tasks found." }
            return hits.map { "\($0.card.id)\t\(projectName(c, $0.project))\t\(col($0))\t\($0.card.title)" }.joined(separator: "\n")

        case "open":
            guard a.isEmpty else { throw PMTError.usage(usage) }
            let f = try store.load(), c = catalog(f)
            // One line per task that is not done, in the order its board shows it. Empty fields stay, so the columns line up.
            let lines = f.boards.flatMap { b in
                b.columns.dropLast().flatMap { col in
                    displayOrder(col.tasks, today: today) { $0 }.map { t in
                        [t.id, projectName(c, b.project), col.name, t.title, t.due.map { dueText($0, today: today) } ?? "",
                         t.effectivePriority(today: today)?.label ?? ""].joined(separator: "\t")
                    }
                }
            }
            return lines.isEmpty ? "No open tasks." : lines.joined(separator: "\n")

        case "finished":
            guard a.count <= 1, let days = a.isEmpty ? 7 : Int(a[0]), (1...366).contains(days) else { throw PMTError.usage(usage) }
            let f = try store.load(), c = catalog(f)
            let since = now.addingTimeInterval(-Double(days) * 86400)
            // One line per finished task, the newest first.
            let lines = f.boards.flatMap { b in b.archive.filter { $0.done >= since }.map { (b.project, $0) } }
                .sorted { $0.1.done > $1.1.done }
                .map { "\(projectName(c, $0.0))\t\(Day.today(now: $0.1.done).text)\t\($0.1.title)" }
            return lines.isEmpty ? "No tasks finished in the last \(days) days." : lines.joined(separator: "\n")

        default:
            throw PMTError.usage(usage)
        }
    }

    private static func render(_ object: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    private static func takeFlag(_ flag: String, from args: inout [String]) -> Bool {
        guard let i = args.firstIndex(of: flag) else { return false }
        args.remove(at: i)
        return true
    }

    private static func takeOption(_ flag: String, from args: inout [String]) throws -> String? {
        guard let i = args.firstIndex(of: flag) else { return nil }
        guard i + 1 < args.count, !args[i + 1].hasPrefix("--") else { throw PMTError.usage(usage) }
        let value = args[i + 1]
        args.removeSubrange(i...i + 1)
        return value
    }
}
