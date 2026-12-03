import Foundation

/// The owner's projects are the notes in `Projects/` of the owner's vault. This file reads the project list from
/// those notes, and makes the notes follow a change of the list. There is no other project list.
extension Vaults {
    /// The owner's projects, in the order of their `order` property, then by name. One project for each note in
    /// `Projects/` of the owner's vault. The AI's notes are not part of a project: they only add to its card.
    /// Reads files, so call off the main thread.
    public func projects() -> [Project] {
        let folder = human.appendingPathComponent("Projects")
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "md" }
        let read: [(order: Int, project: Project)] = files.compactMap { file in
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            let order = ProjectNote(markdown: text).properties["order"].flatMap { Int($0) } ?? .max
            return (order, Vaults.project(named: file.deletingPathExtension().lastPathComponent, markdown: text))
        }
        return read.sorted {
            $0.order != $1.order ? $0.order < $1.order : $0.project.name.localizedStandardCompare($1.project.name) == .orderedAscending
        }.map(\.project)
    }

    /// One project, read from its note. The note's file name is the project's name.
    /// - The folder is the `path` property. A project is active unless its `status` is `paused` or `completed`.
    /// - Each list item with one link is a file, a repository or a link, by what it opens, in any group.
    ///   A file or a repository inside the project folder is kept as a path from that folder.
    /// - The notes are the text of the `## Notes` group.
    /// A note with no `id` property gets an id from its name, the same each time, until an app of the owner's writes one.
    public static func project(named name: String, markdown: String) -> Project {
        let note = ProjectNote(markdown: markdown)
        let path = note.properties["path"].map { ($0 as NSString).expandingTildeInPath }
        func stored(_ full: String) -> String {
            guard let path, full.hasPrefix(path + "/") else { return full }
            return String(full.dropFirst(path.count + 1))
        }
        var files: [String] = [], repos: [String] = [], urls: [ProjectURL] = []
        for resource in note.sections.flatMap(\.resources) {
            switch resource.kind {
            case .repo: repos.append(stored(resource.location))
            case .file, .folder: files.append(stored(resource.location))
            case .url: urls.append(ProjectURL(url: resource.location, label: resource.label == resource.location ? nil : resource.label))
            case .note, .other: break
            }
        }
        // `noteMarkdown` puts the headings of the notes two levels down; this takes them up again.
        let notes = NoteEditor.groupBody("Notes", in: markdown)?.components(separatedBy: "\n")
            .map { $0.wholeMatch(of: #/###{1,6}\s.*/#) == nil ? $0 : String($0.dropFirst(2)) }.joined(separator: "\n")
        return Project(id: note.properties["id"].flatMap(UUID.init(uuidString:)) ?? stableID(for: name), name: name, path: path,
                       keyFiles: files, urls: urls, repos: repos,
                       active: !["paused", "completed"].contains(note.properties["status"] ?? ""),
                       notes: notes.flatMap { $0.isEmpty ? nil : $0 })
    }

    /// An id made from a name: the same name gives the same id on every run and every Mac.
    static func stableID(for name: String) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        // FNV-1a, two times with two starts, over the small letters of the name.
        for (half, start) in [(0, UInt64(0xcbf2_9ce4_8422_2325)), (8, UInt64(0x8422_2325_cbf2_9ce4))] {
            var hash = start
            for byte in name.lowercased().utf8 { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
            for i in 0..<8 { bytes[half + i] = UInt8(truncatingIfNeeded: hash >> (8 * UInt64(i))) }
        }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    /// A removed project's note goes to the macOS Trash, so it can come back. Tests give another place.
    nonisolated(unsafe) static var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    /// Makes the notes in the owner's vault follow a change of the project list: a new project gets a note, a
    /// removed one's note goes to the macOS Trash, a changed one's note gets the same small change, and a new order
    /// gets new `order` numbers. All other text in a note stays as it was.
    /// Throws `ownerOnly`, before any write, when a note must change and `mayWriteOwner` is false: only the owner,
    /// or an app of the owner's, changes the owner's notes.
    public func apply(from before: [Project], to after: [Project], mayWriteOwner: Bool) throws {
        let fm = FileManager.default
        let folder = human.appendingPathComponent("Projects")
        let files = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "md" }
        /// A project's note: the one with its id, else the one with its name.
        func note(of project: Project) -> URL? {
            files.first { (try? String(contentsOf: $0, encoding: .utf8)).map { ProjectNote(markdown: $0).properties["id"] } == project.id.uuidString }
                ?? files.first { $0.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(VaultSetup.fileName(for: project.name)) == .orderedSame }
        }
        var work: [() throws -> Void] = []
        for old in before where !after.contains(where: { $0.id == old.id }) {
            if let file = note(of: old) { work.append { try Vaults.moveToTrash(file) } }
        }
        // The projects that were there before and are there now, in a new order: every note gets its new place.
        let stayed = Set(before.map(\.id)).intersection(after.map(\.id))
        let moved = before.map(\.id).filter(stayed.contains) != after.map(\.id).filter(stayed.contains)
        for (index, new) in after.enumerated() {
            guard let old = before.first(where: { $0.id == new.id }) else {
                let file = folder.appendingPathComponent(VaultSetup.fileName(for: new.name) + ".md")
                work.append {
                    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                    try Data(new.noteMarkdown(order: index + 1).utf8).write(to: file, options: .withoutOverwriting)
                }
                continue
            }
            guard old != new || moved, let file = note(of: old) else { continue }
            let order = moved ? index + 1 : nil
            if old == new, let order, (try? String(contentsOf: file, encoding: .utf8)).map({ ProjectNote(markdown: $0).properties["order"] }) == "\(order)" { continue }
            work.append { try self.change(file, from: old, to: new, order: order) }
        }
        guard !work.isEmpty else { return }
        guard mayWriteOwner else { throw FFError.ownerOnly }
        try work.forEach { try $0() }
    }

    /// Changes one owner's note for one changed project. A new name also goes to the AI's note and to the themes.
    // ponytail: a new project folder does not move the note's file links that were inside the old folder.
    private func change(_ file: URL, from old: Project, to new: Project, order: Int?) throws {
        var text = try String(contentsOf: file, encoding: .utf8)
        if let order { text = NoteEditor.setProperty("order", "\(order)", in: text) }
        if old.path != new.path { text = NoteEditor.setProperty("path", new.path.map(VaultSetup.tilde), in: text) }
        if old.active != new.active { text = NoteEditor.setProperty("status", new.active ? "active" : "paused", in: text) }
        func label(_ item: String) -> String {
            (item.hasPrefix("/") ? (item as NSString).lastPathComponent : item).replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        }
        // An item goes out of the group where it is: the owner can keep a file under any heading. A new item goes
        // in under the heading for its kind.
        for (heading, was, now) in [("Files", old.keyFiles, new.keyFiles), ("Repos", old.repos, new.repos)] {
            for item in was where !now.contains(item) { text = NoteEditor.removeItem(target: old.fullPath(of: item), in: text) ?? text }
            for item in now where !was.contains(item) {
                text = NoteEditor.addItem("[\(label(item))](\(VaultSetup.fileLink(new.fullPath(of: item))))", under: heading, in: text)
            }
        }
        for url in old.urls where !new.urls.contains(url) { text = NoteEditor.removeItem(target: url.url, in: text) ?? text }
        for url in new.urls where !old.urls.contains(url) {
            text = NoteEditor.addItem("[\(label(url.title))](\(VaultSetup.linkSafe(url.url)))", under: "Links", in: text)
        }
        if old.notes != new.notes {
            // Headings go two levels down, so a "## " line in the notes does not start a new group.
            let body = new.notes.flatMap { $0.isEmpty ? nil : $0 }?.components(separatedBy: "\n")
                .map { $0.wholeMatch(of: #/#{1,6}\s.*/#) == nil ? $0 : "##" + $0 }.joined(separator: "\n")
            text = NoteEditor.setGroup("Notes", body: body, in: text)
        }
        try Data(text.utf8).write(to: file, options: .atomic)
        guard old.name != new.name else { return }
        let fm = FileManager.default
        let was = file.deletingPathExtension().lastPathComponent, name = VaultSetup.fileName(for: new.name)
        try fm.moveItem(at: file, to: file.deletingLastPathComponent().appendingPathComponent(name + ".md"))
        // The AI's note and the theme pictures belong to the card by its name.
        let theirs = claude.appendingPathComponent("Projects/\(was).md")
        if fm.fileExists(atPath: theirs.path) { try? fm.moveItem(at: theirs, to: theirs.deletingLastPathComponent().appendingPathComponent(name + ".md")) }
        // The project's application file, in the owner's vault, belongs to it by its name too. Letter case does not
        // count in its name. A file that has the new name already stays as it is: a move never replaces a file.
        let applications = human.appendingPathComponent("Applications")
        let own = ((try? fm.contentsOfDirectory(at: applications, includingPropertiesForKeys: nil)) ?? [])
            .first { $0.pathExtension == "md" && $0.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(was) == .orderedSame }
        if let own { try? fm.moveItem(at: own, to: applications.appendingPathComponent(name + ".md")) }
        for theme in (try? fm.contentsOfDirectory(at: claude.appendingPathComponent("Themes"), includingPropertiesForKeys: nil)) ?? [] where theme.pathExtension == "md" {
            guard let themeText = try? String(contentsOf: theme, encoding: .utf8) else { continue }
            let renamed = NoteEditor.renameGroup(was, to: name, in: themeText)
            if renamed != themeText { try? Data(renamed.utf8).write(to: theme, options: .atomic) }
        }
    }
}
