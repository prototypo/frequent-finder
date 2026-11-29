import FFCore
import Foundation

do {
    let output = try CLI.run(
        Array(CommandLine.arguments.dropFirst()),
        store: ConfigStore(),
        cwd: FileManager.default.currentDirectoryPath,
        vaults: .standard,
        // A person at a terminal, not an AI session: input is a terminal, and Claude Code did not start this.
        mayWriteOwner: isatty(STDIN_FILENO) == 1 && ProcessInfo.processInfo.environment["CLAUDECODE"] == nil
    )
    if !output.isEmpty { print(output) }
} catch FFError.usage(let text) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(2)
} catch {
    FileHandle.standardError.write(Data("ff: \(error)\n".utf8))
    exit(1)
}
