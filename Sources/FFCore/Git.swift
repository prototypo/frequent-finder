import Foundation

public struct GitStatus: Equatable, Sendable {
    public let branch: String
    /// Number of changed, staged or untracked entries.
    public let changes: Int
    /// Commits not yet pushed to / pulled from the upstream branch. 0 when there is no upstream.
    /// `behind` is only as fresh as the last `git fetch`.
    public var ahead: Int = 0
    public var behind: Int = 0
    public var isDirty: Bool { changes > 0 }

    /// One status for several repos: dirty if any is, with changes and ↑/↓ added up.
    /// `branch` is empty. Nil when none of them is a repo.
    public static func combine(_ statuses: [GitStatus?]) -> GitStatus? {
        let known = statuses.compactMap { $0 }
        guard !known.isEmpty else { return nil }
        return GitStatus(branch: "", changes: known.map(\.changes).reduce(0, +),
                         ahead: known.map(\.ahead).reduce(0, +), behind: known.map(\.behind).reduce(0, +))
    }

    /// "↑2 ↓1", "↑2", or "" when in sync.
    public var syncSummary: String {
        [ahead > 0 ? "↑\(ahead)" : nil, behind > 0 ? "↓\(behind)" : nil].compactMap { $0 }.joined(separator: " ")
    }
}

public enum Git {
    /// Parses `git status --porcelain=v2 --branch` output.
    public static func parse(_ porcelain: String) -> GitStatus {
        var branch = "unknown"
        var changes = 0
        var ahead = 0
        var behind = 0
        for line in porcelain.split(separator: "\n") {
            if line.hasPrefix("# branch.head ") {
                branch = String(line.dropFirst("# branch.head ".count))
                if branch == "(detached)" { branch = "detached" }
            } else if line.hasPrefix("# branch.ab ") {
                // "# branch.ab +<ahead> -<behind>"
                let parts = line.split(separator: " ")
                if parts.count == 4 {
                    ahead = Int(parts[2].dropFirst()) ?? 0
                    behind = Int(parts[3].dropFirst()) ?? 0
                }
            } else if !line.hasPrefix("#") {
                changes += 1
            }
        }
        return GitStatus(branch: branch, changes: changes, ahead: ahead, behind: behind)
    }

    /// True if `path` has a `.git` folder (or, for submodules and worktrees, a `.git` file).
    public static func isRepository(at path: String) -> Bool {
        FileManager.default.fileExists(atPath: (path as NSString).appendingPathComponent(".git"))
    }

    /// Repositories in folders below `root`, at most `maxDepth` levels down, sorted.
    /// Skips hidden folders and does not look inside a repository once found.
    public static func findRepositories(under root: String, maxDepth: Int = 3) -> [String] {
        var found: [String] = []
        var level = [root]
        for _ in 0..<maxDepth {
            var next: [String] = []
            for dir in level {
                let children = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
                for child in children.sorted() where !child.hasPrefix(".") {
                    let path = (dir as NSString).appendingPathComponent(child)
                    var isDir: ObjCBool = false
                    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
                    if isRepository(at: path) { found.append(path) } else { next.append(path) }
                }
            }
            level = next
        }
        return found.sorted()
    }

    /// Blocks while git runs; call off the main thread. `nil` = not a git repository (or git failed).
    /// The commits of the last `days` days on the branch that is checked out, the newest first: "2026-11-30<tab>what
    /// the commit says". No merge commits, and at most `most` lines. Empty when `path` is no repository.
    public static func log(at path: String, days: Int, most: Int = 150) -> [String] {
        let result = runProcess("/usr/bin/git", ["-C", path, "log", "--since=\(days).days", "--no-merges", "--date=short",
                                                 "--pretty=format:%ad%x09%s", "-n", "\(most)"])
        return result.status == 0 ? result.out.split(separator: "\n").map(String.init) : []
    }

    /// How many commits the checked-out branch got in the last `days` days. Merge commits do not count.
    public static func commitCount(at path: String, days: Int) -> Int {
        let result = runProcess("/usr/bin/git", ["-C", path, "rev-list", "--count", "--no-merges", "--since=\(days).days", "HEAD"])
        return result.status == 0 ? Int(result.out.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 : 0
    }

    /// How many pushes this Mac made in the last `days` days. Git keeps one line, "update by push", for each push,
    /// in the log of the remote branch. A push from another computer is not in it.
    public static func pushCount(at path: String, days: Int) -> Int {
        let result = runProcess("/usr/bin/git", ["-C", path, "log", "-g", "--remotes", "--since=\(days).days", "--format=%gs"])
        return result.status == 0 ? result.out.split(separator: "\n").filter { $0.hasPrefix("update by push") }.count : 0
    }

    /// "owner/name" when the repository's `origin` is on GitHub. Nil for every other repository.
    public static func gitHubName(at path: String) -> String? {
        let result = runProcess("/usr/bin/git", ["-C", path, "remote", "get-url", "origin"])
        guard result.status == 0 else { return nil }
        return gitHubName(ofRemote: result.out.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The same for the address of a remote: `https://github.com/owner/name.git` or `git@github.com:owner/name.git`.
    static func gitHubName(ofRemote address: String) -> String? {
        address.wholeMatch(of: #/(?:https://(?:[^@\/]+@)?github\.com/|(?:ssh://)?git@github\.com[:/])([A-Za-z0-9_.\-]+/[A-Za-z0-9_.\-]+?)(?:\.git)?/?/#).map { String($0.1) }
    }

    /// How many pull requests the repository got on GitHub in the last `days` days, open or closed. The `gh` command
    /// asks GitHub with the owner's own login. Nil when the repository is not on GitHub, or `gh` is not there or fails.
    public static func pullRequestCount(at path: String, days: Int, now: Date = .now) -> Int? {
        guard let name = gitHubName(at: path),
              let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: FileManager.default.isExecutableFile(atPath:)) else { return nil }
        let since = now.addingTimeInterval(-Double(days) * 86400).formatted(.iso8601.year().month().day())
        let result = runProcess(gh, ["pr", "list", "-R", name, "--state", "all", "--search", "created:>=\(since)", "--json", "number", "--limit", "500", "--jq", "length"])
        return result.status == 0 ? Int(result.out.trimmingCharacters(in: .whitespacesAndNewlines)) : nil
    }

    public static func status(at path: String) -> GitStatus? {
        let result = runProcess("/usr/bin/git", ["-C", path, "status", "--porcelain=v2", "--branch"])
        return result.status == 0 ? parse(result.out) : nil
    }
}
