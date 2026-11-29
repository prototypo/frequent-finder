import Foundation

/// The link from a card to its Kanban board. A board belongs to a project by the id the project has
/// in the old project list (`Config`). The boards themselves are in `PMTCore`.
public enum Kanban {
    /// The link that opens a project's board in OpenPMTools.
    public static func link(_ project: UUID) -> String { "openpmtools://project/\(project.uuidString.lowercased())" }
}

extension ProjectCard {
    /// The project's id in the old project list: the note's `id` property, else the id of the project
    /// there that has this card's name. A renamed note needs the `id` property.
    public func projectID(in config: Config) -> UUID? {
        property("id").flatMap { UUID(uuidString: $0) }
            ?? config.projects.first { VaultSetup.fileName(for: $0.name).caseInsensitiveCompare(name) == .orderedSame }?.id
    }
}
