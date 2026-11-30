import AppKit
import FFCore
import Foundation
import Observation

@MainActor @Observable
final class AppModel {
    /// The projects are the notes in `Projects/` of the owner's vault, the same ones Frequent Finder Deck shows.
    /// This app is a tool of the owner's, so it may change those notes.
    let store = ConfigStore(vaults: .standard, mayWriteOwner: true)
    private(set) var config = Config()
    /// Set when the project notes cannot be set up or read.
    private(set) var loadError: String?
    /// The project selected in Settings, by name. Here so a project window can choose it.
    var settingsSelection: String?
    /// Set by File > New Project…; Settings sees it and runs its + (Add Project) action.
    var pendingAddProject = false
    /// The last failed action, shown in the UI.
    var error: String?
    /// Git status by project path. Missing = not a git repo, or not checked yet.
    private(set) var git: [String: GitStatus] = [:]
    @ObservationIgnored private var watcher: FSEventStreamRef?
    @ObservationIgnored private var timer: Timer?
    /// The All Projects window while it is open, so the menu can bring it to the front.
    @ObservationIgnored weak var allProjectsWindow: NSWindow?

    /// A menu cannot run code when it opens, so git status refreshes on load, every
    /// minute, and whenever one of our windows comes to the front.
    init() {
        setUp()
        reload()
        watch()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAllGit() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAllGit() }
        }
    }

    /// The first start on a Mac: makes the two vaults when they are not there, with a note for each project of the
    /// old list. Then the old list file goes out of use: the notes are the list.
    private func setUp() {
        guard let vaults = store.vaults else { return }
        do {
            try VaultSetup.run(vaults, config: ConfigStore().load())
            ConfigStore.retireOldList(vaults: vaults)
        } catch {
            setUpError = "The project notes are not set up: \(error). Start Frequent Finder Deck one time: it asks where the notes go."
        }
    }

    @ObservationIgnored private var setUpError: String?

    func reload() {
        do {
            config = try store.load()
            loadError = setUpError
        } catch {
            loadError = "\(error)"
        }
        refreshAllGit()
    }

    /// The project folder and all its repos summed up, for the menu.
    func combinedGit(_ p: Project) -> GitStatus? {
        GitStatus.combine([p.path.flatMap { git[$0] }] + p.repos.map { git[p.fullPath(of: $0)] })
    }

    /// The projects shown in the menu and the All Projects window.
    var activeProjects: [Project] { config.projects.filter(\.active) }

    func project(id: UUID) -> Project? { config.projects.first { $0.id == id } }

    func project(named name: String) -> Project? {
        (try? config.index(of: name)).map { config.projects[$0] }
    }

    /// Applies a change to the latest file contents, saves it, and only then shows it.
    func update(_ change: (inout Config) throws -> Void) {
        do {
            config = try store.update(change)
            loadError = nil
            error = nil
        } catch FFError.badConfig(let detail) {
            loadError = "\(FFError.badConfig(detail))"
        } catch {
            self.error = "\(error)"
        }
    }

    /// Runs an action that may fail (open a folder, a terminal...) and shows the error.
    func attempt(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch {
            self.error = "\(error)"
        }
    }

    /// Shows a linked-app error for 3 seconds, unless another error replaces it first.
    func flash(_ message: String) {
        error = message
        Task {
            try? await Task.sleep(for: .seconds(3))
            if error == message { error = nil }
        }
    }

    func refreshAllGit() {
        refreshGit(config.projects.flatMap { p in [p.path].compactMap { $0 } + p.repos.map(p.fullPath(of:)) })
    }

    func refreshGit(_ paths: [String]) {
        Task.detached {
            let results = paths.map { ($0, Git.status(at: $0)) }
            await MainActor.run {
                for (path, status) in results { self.git[path] = status }
            }
        }
    }

    /// Reads the projects again when a note changes: in this app, in the Deck, in Obsidian or with `ff`.
    /// It watches the files of the owner's vault and the Deck's settings, so it also sees a note that is saved in place.
    private func watch() {
        guard let vaults = store.vaults else { return }
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let model = Unmanaged<AppModel>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { model.reload() }
        }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let paths = [vaults.human.path, Vaults.settingsURL.deletingLastPathComponent().path] as CFArray
        guard let stream = FSEventStreamCreate(nil, callback, &context, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
                                               FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagFileEvents)) else {
            error = "Cannot watch \(vaults.human.path) for changes."
            return
        }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        watcher = stream
    }
}
