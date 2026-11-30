import Foundation

/// Small, exact changes to the Markdown of a project note. Every function gives back the whole text, and all
/// text it does not name stays as it was. A `## ` line inside a code block is not a heading.
public enum NoteEditor {
    /// Sets a property, or takes it out when `value` is nil. A note with no properties gets them.
    public static func setProperty(_ key: String, _ value: String?, in markdown: String) -> String {
        var (lines, newline) = split(markdown)
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            let at = lines[1..<end].firstIndex { $0.hasPrefix(key + ":") }
            switch (at, value) {
            case (let i?, let value?): lines[i] = "\(key): \(value)"
            case (let i?, nil): lines.remove(at: i)
            case (nil, let value?): lines.insert("\(key): \(value)", at: end)
            case (nil, nil): break
            }
        } else if let value {
            lines.insert(contentsOf: ["---", "\(key): \(value)", "---"], at: 0)
        }
        return lines.joined(separator: newline)
    }

    /// Adds a list item at the end of a `## heading` group. A note with no such group gets it at the end.
    public static func addItem(_ item: String, under heading: String, in markdown: String) -> String {
        var (lines, newline) = split(markdown)
        if let group = group(heading, in: lines) {
            // After the last line of the group that has text, so blank lines before the next group stay.
            let last = lines[group].lastIndex { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? group.lowerBound
            lines.insert("- \(item)", at: last + 1)
        } else {
            while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
            lines += ["## \(heading)", "- \(item)", ""]
        }
        return lines.joined(separator: newline)
    }

    /// Takes out the list item of a `## heading` group that opens `target`: a web address, or a file or folder.
    /// Nil when the group has no such item.
    public static func removeItem(target: String, under heading: String, in markdown: String) -> String? {
        var (lines, newline) = split(markdown)
        guard let group = group(heading, in: lines) else { return nil }
        // A web address is in the note as written for a link: a space is "%20" there.
        let wanted = [target, VaultSetup.linkSafe(target)].map { Resource(label: "", target: $0).location }
        guard let at = lines[group].dropFirst().firstIndex(where: { line in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix("- ") || text.hasPrefix("* ") || text.hasPrefix("+ ") else { return false }
            return Resource(item: String(text.dropFirst(2))).map { wanted.contains($0.location) } ?? false
        }) else { return nil }
        lines.remove(at: at)
        return lines.joined(separator: newline)
    }

    /// Takes out the first list item of the note, in any group, that opens `target`. Nil when no item does.
    public static func removeItem(target: String, in markdown: String) -> String? {
        var (lines, newline) = split(markdown)
        let wanted = [target, VaultSetup.linkSafe(target)].map { Resource(label: "", target: $0).location }
        var fence: String?
        for (i, line) in lines.enumerated() {
            guard !isFence(line, &fence), fence == nil else { continue }
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix("- ") || text.hasPrefix("* ") || text.hasPrefix("+ ") else { continue }
            guard let resource = Resource(item: String(text.dropFirst(2))), wanted.contains(resource.location) else { continue }
            lines.remove(at: i)
            return lines.joined(separator: newline)
        }
        return nil
    }

    /// The text of a `## heading` group as it is written, without its heading line and without blank lines at its
    /// end. Nil when the note has no such group.
    public static func groupBody(_ heading: String, in markdown: String) -> String? {
        let (lines, _) = split(markdown)
        guard let group = group(heading, in: lines) else { return nil }
        var body = Array(lines[group].dropFirst())
        while body.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { body.removeLast() }
        return body.joined(separator: "\n")
    }

    /// Makes `body` the text of a `## heading` group, or takes the group out when `body` is nil.
    public static func setGroup(_ heading: String, body: String?, in markdown: String) -> String {
        var (lines, newline) = split(markdown)
        let text = body.map { ["## \(heading)"] + $0.components(separatedBy: "\n") }
        if let group = group(heading, in: lines) {
            // A blank line stays between this group and the next one. A last group keeps the note's last line end.
            let next = group.upperBound < lines.count
            let tail = next ? (text == nil ? [] : [""]) : (lines.last == "" ? [""] : [])
            lines.replaceSubrange(group, with: (text ?? []) + tail)
        } else if let text {
            while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
            lines += text + [""]
        }
        return lines.joined(separator: newline)
    }

    /// Gives a `## old` group the heading `## new`. For the theme notes, where a group is named after a card.
    public static func renameGroup(_ old: String, to new: String, in markdown: String) -> String {
        var (lines, newline) = split(markdown)
        if let group = group(old, in: lines) { lines[group.lowerBound] = "## \(new)" }
        return lines.joined(separator: newline)
    }

    private static func split(_ markdown: String) -> (lines: [String], newline: String) {
        let newline = markdown.contains("\r\n") ? "\r\n" : "\n"
        return (markdown.components(separatedBy: newline), newline)
    }

    /// The lines of a `## heading` group: its heading line up to the next `## ` line or the end.
    private static func group(_ heading: String, in lines: [String]) -> Range<Int>? {
        var fence: String?
        var start: Int?
        for (i, line) in lines.enumerated() {
            guard !isFence(line, &fence), fence == nil, line.hasPrefix("## ") else { continue }
            if let start { return start..<i }
            if line.dropFirst(3).trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(heading) == .orderedSame { start = i }
        }
        return start.map { $0..<lines.count }
    }
}
