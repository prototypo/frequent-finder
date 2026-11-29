import Foundation
import Testing
@testable import FFCore

private let note = """
    ---
    type: project
    status: active
    ---
    Intro.

    ## Files
    - [Plan](file:///tmp/a%20b/plan.md)
    - plain text

    ## Links
    - [Site](https://example.com) the public one
    ```
    ## Notes
    ```
    ## Notes
    Old text.

    """

@Test func propertiesChangeOneLine() {
    #expect(NoteEditor.setProperty("status", "paused", in: note) == note.replacingOccurrences(of: "status: active", with: "status: paused"))
    #expect(NoteEditor.setProperty("path", "~/x", in: note) == note.replacingOccurrences(of: "status: active\n---", with: "status: active\npath: ~/x\n---"))
    #expect(NoteEditor.setProperty("status", nil, in: note) == note.replacingOccurrences(of: "status: active\n", with: ""))
    #expect(NoteEditor.setProperty("path", nil, in: note) == note)
    #expect(NoteEditor.setProperty("path", "~/x", in: "## Files\n") == "---\npath: ~/x\n---\n## Files\n")
    #expect(NoteEditor.setProperty("path", "~/x", in: "---\r\ntype: project\r\n---\r\nA") == "---\r\ntype: project\r\npath: ~/x\r\n---\r\nA")
}

@Test func itemsGoInAndOutOfTheirGroup() throws {
    // At the end of its group; the blank line before the next group stays.
    let added = NoteEditor.addItem("[New](https://new.example)", under: "files", in: note)
    #expect(added == note.replacingOccurrences(of: "- plain text\n", with: "- plain text\n- [New](https://new.example)\n"))
    // A group that is not there is made at the end.
    #expect(NoteEditor.addItem("[R](file:///tmp/r)", under: "Repos", in: note) == note + "## Repos\n- [R](file:///tmp/r)\n")
    #expect(NoteEditor.addItem("[R](file:///tmp/r)", under: "Repos", in: "") == "## Repos\n- [R](file:///tmp/r)\n")

    // Out again by what it opens: a path with a space, or a web address with words after the link.
    #expect(NoteEditor.removeItem(target: "/tmp/a b/plan.md", under: "Files", in: note) == note.replacingOccurrences(of: "- [Plan](file:///tmp/a%20b/plan.md)\n", with: ""))
    #expect(NoteEditor.removeItem(target: "https://example.com", under: "Links", in: note) == note.replacingOccurrences(of: "- [Site](https://example.com) the public one\n", with: ""))
    #expect(NoteEditor.removeItem(target: "https://example.com", under: "Files", in: note) == nil)
    // A web address with a space is in the note with "%20".
    #expect(NoteEditor.removeItem(target: "https://example.com/a b", under: "L", in: "## L\n- [x](https://example.com/a%20b)\n") == "## L\n")
    #expect(NoteEditor.removeItem(target: "/tmp/none", under: "Files", in: note) == nil)
    #expect(try #require(NoteEditor.removeItem(target: "https://new.example", under: "Files", in: added)) == note)
}

@Test func aGroupGetsNewTextOrGoes() {
    // The "## Notes" inside the code block is not the group.
    #expect(NoteEditor.setGroup("Notes", body: "New.\nTwo lines.", in: note) == note.replacingOccurrences(of: "```\n## Notes\nOld text.\n", with: "```\n## Notes\nNew.\nTwo lines.\n"))
    #expect(NoteEditor.setGroup("Notes", body: nil, in: note) == note.replacingOccurrences(of: "```\n## Notes\nOld text.\n", with: "```\n"))
    #expect(NoteEditor.setGroup("Files", body: "- one", in: note) == note.replacingOccurrences(of: "- [Plan](file:///tmp/a%20b/plan.md)\n- plain text\n", with: "- one\n"))
    #expect(NoteEditor.setGroup("Repos", body: "- r", in: note) == note + "## Repos\n- r\n")
    #expect(NoteEditor.setGroup("Repos", body: nil, in: note) == note)
    #expect(NoteEditor.renameGroup("links", to: "Web", in: note) == note.replacingOccurrences(of: "## Links", with: "## Web"))
    #expect(NoteEditor.renameGroup("None", to: "Web", in: note) == note)
}
