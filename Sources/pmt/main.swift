import Foundation
import FFCore
import PMTCore

do {
    // The boards moved from OpenPMTools' folder to the vault. The first run after that moves the file.
    try BoardsStore.migrate()
    // The Deck's cards name the projects. `$PMT_CONFIG` is for tests and other files: then the vault is not read.
    let cards = ProcessInfo.processInfo.environment["PMT_CONFIG"] == nil ? Vaults.standard.loadCards() : []
    let output = try PMTCLI.run(Array(CommandLine.arguments.dropFirst()), store: BoardsStore(), ffStore: ConfigStore(), cards: cards)
    if !output.isEmpty { print(output) }
} catch PMTError.usage(let text) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(2)
} catch {
    FileHandle.standardError.write(Data("pmt: \(error)\n".utf8))
    exit(1)
}
