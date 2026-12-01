import Foundation
import Testing
@testable import FFCore

@Test func realAppsAreFoundInTheAppFolders() throws {
    let root = URL(fileURLWithPath: try makeTempDir())
    let first = root.appendingPathComponent("A"), second = root.appendingPathComponent("B")
    for app in [first.appendingPathComponent("Safari.app"), second.appendingPathComponent("Safari.app"), second.appendingPathComponent("iTerm.app")] {
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
    }
    let folders = [first, second, root.appendingPathComponent("not there")]
    // The temp folder is behind a link (/var is /private/var), so the two paths are compared with the links taken out.
    #expect(RealApps.url(named: "safari", in: folders)?.resolvingSymlinksInPath().path == first.appendingPathComponent("Safari.app").resolvingSymlinksInPath().path)
    #expect(RealApps.url(named: "iTerm.app", in: folders)?.lastPathComponent == "iTerm.app")
    // A name that is a path is no app.
    for bad in ["Nothing", "", "../A/Safari", "/bin/sh", "A/Safari"] { #expect(RealApps.url(named: bad, in: folders) == nil) }
    #expect(RealApps.bundleID(named: "Safari", in: folders) == nil) // A folder with no Info.plist has no bundle ID.
}
