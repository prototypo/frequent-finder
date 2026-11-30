import FFCore
import Foundation

do {
    let output = try CLI.run(
        Array(CommandLine.arguments.dropFirst()),
        // The projects are the owner's notes. Only a person at a terminal changes them, not an AI session:
        // input is a terminal, and Claude Code did not start this.
        store: ConfigStore(vaults: .standard,
                           mayWriteOwner: isatty(STDIN_FILENO) == 1 && ProcessInfo.processInfo.environment["CLAUDECODE"] == nil),
        cwd: FileManager.default.currentDirectoryPath
    )
    if !output.isEmpty { print(output) }
} catch FFError.usage(let text) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(2)
} catch {
    FileHandle.standardError.write(Data("ff: \(error)\n".utf8))
    exit(1)
}
