import CoreGraphics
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

@Test func theFrameOfARealWindow() {
    // The laptop screen is the first screen. The card of the test of 2026-12-01 was x 105 y 98 w 1302 h 786.
    #expect(WindowPlace.window(onScreen: CGRect(x: 0, y: 0, width: 1512, height: 982), primaryHeight: 982) == CGRect(x: 106, y: 170, width: 1300, height: 714))
    // A larger screen to the left of it, with its bottom at the same height. Its card was x -2381 y -314 w 2202 h 1152.
    #expect(WindowPlace.window(onScreen: CGRect(x: -2560, y: 0, width: 2560, height: 1440), primaryHeight: 982) == CGRect(x: -2381, y: -242, width: 2202, height: 1080))
}
