import Foundation
import Testing
@testable import DigisensusRecorder

@MainActor @Suite(.serialized)
struct CallRulesTests {
    private static let zoom = DetectedCall(key: "us.zoom.xos", label: "Zoom", source: .application(bundleID: "us.zoom.xos"),
                                           usual: .record)
    private static let unknown = DetectedCall(key: "com.example.talk", label: "Talk",
                                              source: .application(bundleID: "com.example.talk"), usual: nil)
    private static let meet = web(.meeting("Meet"))
    private static let youTube = web(.other("youtube.com"))

    private static func web(_ site: WebSite) -> DetectedCall {
        DetectedCall(key: site.key, label: site.name, source: .application(bundleID: "com.google.Chrome"), usual: site.usual)
    }

    private func withEmptyDefaults(_ check: (UserDefaults) throws -> Void) throws {
        let name = "call-rules-tests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        try check(defaults)
    }

    private func withRules(_ check: (CallRules) throws -> Void) throws {
        try withEmptyDefaults { try check(CallRules(defaults: $0)) }
    }

    @Test func knownAppsAreRecordedAndUnknownOnesAreAskedAbout() throws {
        try withRules { rules in
            #expect(rules.choice(for: Self.zoom) == .record)
            #expect(rules.choice(for: Self.meet) == .record)
            #expect(rules.choice(for: Self.youTube) == .never)
            #expect(rules.choice(for: Self.unknown) == nil)
        }
    }

    @Test func anIgnoredQuestionIsNotAskedAgain() throws {
        try withRules { rules in
            rules.noteUse(of: Self.unknown)
            #expect(rules.choice(for: Self.unknown) == .never)
            rules.set(.record, for: Self.unknown.rule(.record))
            rules.noteUse(of: Self.unknown)
            #expect(rules.choice(for: Self.unknown) == .record)
        }
    }

    @Test func theNewAppsSettingAnswersForUnknownAppsOnly() throws {
        try withRules { rules in
            rules.newApps = .record
            #expect(rules.choice(for: Self.unknown) == .record)
            #expect(rules.choice(for: Self.youTube) == .never)
            rules.newApps = .ignore
            #expect(rules.choice(for: Self.unknown) == .never)
            #expect(rules.choice(for: Self.zoom) == .record)
        }
    }

    @Test func aRuleForOneWebsiteLeavesTheOthersInTheBrowserAlone() throws {
        try withRules { rules in
            rules.set(.never, for: Self.meet.rule(.never))
            #expect(rules.choice(for: Self.meet) == .never)
            #expect(rules.choice(for: Self.web(.meeting("Zoom"))) == .record)
        }
    }

    @Test func rulesSurviveARestart() throws {
        try withEmptyDefaults { defaults in
            let rules = CallRules(defaults: defaults)
            rules.newApps = .ignore
            rules.set(.never, for: Self.zoom.rule(.never))
            let reopened = CallRules(defaults: defaults)
            #expect(reopened.choice(for: Self.zoom) == .never)
            #expect(reopened.newApps == .ignore)
        }
    }

    @Test func theListPutsRecentlyUsedAppsFirstAndRepeatsNone() throws {
        try withRules { rules in
            rules.noteUse(of: Self.unknown, at: Date(timeIntervalSince1970: 100))
            rules.noteUse(of: Self.meet, at: Date(timeIntervalSince1970: 200))
            let listed = rules.listed(with: [Self.zoom.rule(.record), Self.unknown.rule(.record)])
            #expect(listed.map(\.name) == ["Meet", "Talk", "Zoom"])
        }
    }

    @Test func aRecordingTakesTheMeetingsNameOnceTheWebsiteIsKnown() throws {
        try withRules { rules in
            let chrome = DetectedCall(key: "com.google.Chrome", label: "Chrome",
                                      source: .application(bundleID: "com.google.Chrome"), usual: .record)
            #expect(rules.continuation(of: chrome, among: [Self.zoom, Self.meet]) == Self.meet)
            #expect(rules.continuation(of: chrome, among: [Self.youTube]) == chrome)
            #expect(rules.continuation(of: chrome, among: [Self.zoom]) == nil)
            rules.set(.never, for: Self.meet.rule(.never))
            #expect(rules.continuation(of: chrome, among: [Self.meet]) == nil)
            #expect(rules.continuation(of: Self.meet, among: [Self.meet]) == Self.meet)
        }
    }

    @Test func fileNamesTakeNoSeparatorsFromAppNames() {
        let call = DetectedCall(key: "x", label: "A/B: Talk", source: .systemAudio, usual: nil)
        #expect(call.fileLabel == "A-B- Talk")
    }
}
