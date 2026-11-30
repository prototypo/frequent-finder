import Foundation

extension ProjectCard {
    /// The project's id in the old project list: the note's `id` property, else the id of the project
    /// there that has this card's name. A renamed note needs the `id` property.
    /// A card's Kanban board belongs to its project by this id. The boards themselves are in `PMTCore`.
    public func projectID(in config: Config) -> UUID? {
        // A web card has no project and no board.
        if isWeb { return nil }
        return property("id").flatMap { UUID(uuidString: $0) }
            ?? config.projects.first { VaultSetup.fileName(for: $0.name).caseInsensitiveCompare(name) == .orderedSame }?.id
    }
}

extension Config {
    /// The project list as the Deck sees it. A project that has a card (a note with its `id`) gets the card's name.
    /// A card with an `id` that the list does not know is a project too. A card with no `id` is not a project yet,
    /// and a project with no card stays as it is.
    public func withCards(_ cards: [ProjectCard]) -> Config {
        var config = self
        // A web card is never a project, also when its note has an `id` line from the time it was in `Projects/`.
        for card in cards where !card.isWeb {
            guard let id = card.property("id").flatMap({ UUID(uuidString: $0) }) else { continue }
            if let i = config.projects.firstIndex(where: { $0.id == id }) {
                config.projects[i].name = card.name
            } else {
                config.projects.append(Project(id: id, name: card.name, path: card.property("path")))
            }
        }
        return config
    }
}
