import Foundation
import Testing
@testable import DigisensusRecorder

@Suite struct HomebrewInstallTests {
    private let root: URL
    private let caskroom: URL
    private let app: URL
    private let files = FileManager.default

    init() throws {
        root = files.temporaryDirectory.appendingPathComponent("homebrew-\(UUID().uuidString)")
        caskroom = root.appendingPathComponent("Caskroom")
        app = root.appendingPathComponent("Applications/Digisensus Recorder.app")
        try files.createDirectory(at: app, withIntermediateDirectories: true)
    }

    private func link(version: String, to target: URL, named name: String = "Digisensus Recorder.app") throws {
        let folder = caskroom.appendingPathComponent("\(HomebrewInstall.cask)/\(version)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: folder.appendingPathComponent(name), withDestinationURL: target)
    }

    @Test func anAppThatHomebrewLinkedIsItsOwn() throws {
        defer { try? files.removeItem(at: root) }
        try link(version: "1.6.0,116", to: app)
        #expect(HomebrewInstall.owns(app, caskrooms: [caskroom]))
    }

    @Test func itStaysHomebrewsAfterTheAppUpdatedItself() throws {
        defer { try? files.removeItem(at: root) }
        try link(version: "1.5.0,115", to: app)
        #expect(HomebrewInstall.owns(app, caskrooms: [root.appendingPathComponent("Other"), caskroom]))
    }

    @Test func anAppWithoutACaskroomIsNot() throws {
        defer { try? files.removeItem(at: root) }
        #expect(!HomebrewInstall.owns(app, caskrooms: [caskroom]))
    }

    @Test func anotherCopyOfTheAppIsNot() throws {
        defer { try? files.removeItem(at: root) }
        try link(version: "1.6.0,116", to: app)
        let copy = root.appendingPathComponent("build/Digisensus Recorder.app")
        try files.createDirectory(at: copy, withIntermediateDirectories: true)
        #expect(!HomebrewInstall.owns(copy, caskrooms: [caskroom]))
    }

    @Test func aCaskFolderWithoutTheLinkIsNot() throws {
        defer { try? files.removeItem(at: root) }
        try link(version: "1.6.0,116", to: app, named: "Something Else.app")
        try files.createDirectory(at: caskroom.appendingPathComponent("\(HomebrewInstall.cask)/1.4.0,114/Digisensus Recorder.app"),
                                  withIntermediateDirectories: true)
        #expect(!HomebrewInstall.owns(app, caskrooms: [caskroom]))
    }
}
