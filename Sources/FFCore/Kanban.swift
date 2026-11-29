import Foundation

extension ProjectCard {
    /// The project's id in the old project list: the note's `id` property, else the id of the project
    /// there that has this card's name. A renamed note needs the `id` property.
    /// A card's Kanban board belongs to its project by this id. The boards themselves are in `PMTCore`.
    public func projectID(in config: Config) -> UUID? {
        property("id").flatMap { UUID(uuidString: $0) }
            ?? config.projects.first { VaultSetup.fileName(for: $0.name).caseInsensitiveCompare(name) == .orderedSame }?.id
    }
}
