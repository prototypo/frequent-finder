import Foundation
import FFCore
import PMTCore

do {
    // The boards moved from OpenPMTools' folder to the vault. The first run after that moves the file.
    try BoardsStore.migrate()
    // The projects are the owner's notes. `pmt` only reads them. The cards are for the word "card" in `pmt projects`.
    let vaults = Vaults.standard
    let output = try PMTCLI.run(Array(CommandLine.arguments.dropFirst()), store: BoardsStore(),
                                ffStore: ConfigStore(vaults: vaults, mayWriteOwner: false), cards: vaults.loadCards())
    if !output.isEmpty { print(output) }
} catch PMTError.usage(let text) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(2)
} catch {
    FileHandle.standardError.write(Data("pmt: \(error)\n".utf8))
    exit(1)
}
