import AppKit

struct WebSite: Equatable {
    static let keyPrefix = "web:"

    let key: String
    let name: String
    let usual: RecordingChoice?

    static func meeting(_ label: String) -> WebSite {
        WebSite(key: keyPrefix + label, name: label, usual: .record)
    }

    static func other(_ host: String) -> WebSite {
        WebSite(key: keyPrefix + host, name: host, usual: neverCalls.contains(host) ? .never : nil)
    }

    private static let neverCalls: Set<String> = [
        "youtube.com", "m.youtube.com", "music.youtube.com", "studio.youtube.com",
        "google.com", "translate.google.com", "docs.google.com",
    ]
}

@MainActor
final class BrowserMeetings {
    enum Access { case allowed, denied, notAsked, unavailable }
    enum Lookup: Equatable { case pending, found(WebSite), unreadable }

    struct Tabs {
        var shown: [String]
        var all: [String]
    }

    private struct Session {
        var lookup = Lookup.pending
        var checked: Date?
        var seen: Date
    }

    static let shared = BrowserMeetings()
    static let wantedKey = "meetingNamesWanted"
    private static let offeredKey = "websiteNamesOffered"
    static var isWanted: Bool { UserDefaults.standard.bool(forKey: wantedKey) }

    nonisolated static let scriptable = ["com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser",
                                         "company.thebrowser.Browser", "com.apple.Safari"]

    private nonisolated static let meetings: [(host: String, label: String)] = [
        ("meet.google.com", "Meet"), ("zoom.us", "Zoom"), ("zoom.com", "Zoom"),
        ("teams.microsoft.com", "Teams"), ("teams.live.com", "Teams"), ("teams.cloud.microsoft", "Teams"),
        ("whereby.com", "Whereby"), ("meet.jit.si", "Jitsi"), ("8x8.vc", "Jitsi"), ("webex.com", "Webex"),
        ("app.slack.com", "Slack"), ("discord.com", "Discord"),
    ]
    private nonisolated static let chats: Set<String> = ["Slack", "Discord"]
    private static let retryInterval: TimeInterval = 10
    private static let sessionGap: TimeInterval = 5

    private var sessions: [String: Session] = [:]
    private var checking: Set<String> = []

    func lookUp(in bundleID: String) -> Lookup {
        guard Self.isWanted, Self.scriptable.contains(bundleID) else { return .unreadable }
        let now = Date()
        var session = sessions[bundleID].flatMap { now.timeIntervalSince($0.seen) > Self.sessionGap ? nil : $0 }
            ?? Session(seen: now)
        session.seen = now
        sessions[bundleID] = session
        if case .found = session.lookup { return session.lookup }
        let due = session.checked.map { now.timeIntervalSince($0) > Self.retryInterval } ?? true
        if due, !checking.contains(bundleID) {
            checking.insert(bundleID)
            Task {
                let lookup = await Task.detached { Self.readSite(in: bundleID) }.value
                sessions[bundleID]?.lookup = lookup
                sessions[bundleID]?.checked = Date()
                checking.remove(bundleID)
            }
        }
        return session.lookup
    }

    private nonisolated static func readSite(in bundleID: String) -> Lookup {
        guard access(to: bundleID, ask: false) == .allowed, let tabs = tabs(in: bundleID) else { return .unreadable }
        return site(in: tabs).map(Lookup.found) ?? .pending
    }

    static func offerIsDue(for browser: String, isWanted: Bool, access: Access, offered: [String]) -> Bool {
        scriptable.contains(browser) && !offered.contains(browser)
            && (access == .notAsked || access == .allowed && !isWanted)
    }

    static func shouldOffer(for browser: String) async -> Bool {
        guard scriptable.contains(browser) else { return false }
        let access = await Task.detached { access(to: browser, ask: false) }.value
        return offerIsDue(for: browser, isWanted: isWanted, access: access,
                          offered: UserDefaults.standard.stringArray(forKey: offeredKey) ?? [])
    }

    static func markOffered(for browser: String) {
        let offered = UserDefaults.standard.stringArray(forKey: offeredKey) ?? []
        UserDefaults.standard.set(offered + [browser], forKey: offeredKey)
    }

    nonisolated static func askRunningBrowsers() -> Bool {
        runningBrowsers().map { access(to: $0, ask: true) }.contains(.denied)
    }

    nonisolated static func runningBrowsers() -> [String] {
        scriptable.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    }

    nonisolated static func access(to bundleID: String, ask: Bool) -> Access {
        guard let target = NSAppleEventDescriptor(bundleIdentifier: bundleID).aeDesc else { return .unavailable }
        switch AEDeterminePermissionToAutomateTarget(target, typeWildCard, typeWildCard, ask) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        default: return .unavailable
        }
    }

    nonisolated static func site(in tabs: Tabs) -> WebSite? {
        if let label = tabs.shown.lazy.compactMap(meetingLabel(for:)).first { return .meeting(label) }
        if let label = tabs.all.lazy.compactMap(meetingLabel(for:)).first(where: { !chats.contains($0) }) { return .meeting(label) }
        return tabs.shown.lazy.compactMap(host(of:)).first.map(WebSite.other)
    }

    private nonisolated static func meetingLabel(for address: String) -> String? {
        guard let host = host(of: address) else { return nil }
        return meetings.first { host == $0.host || host.hasSuffix("." + $0.host) }?.label
    }

    private nonisolated static func host(of address: String) -> String? {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private nonisolated static func tabs(in bundleID: String) -> Tabs? {
        let shownTab = bundleID == "com.apple.Safari" ? "current tab" : "active tab"
        let source = """
            if application id "\(bundleID)" is running then
                with timeout of 2 seconds
                    tell application id "\(bundleID)" to return {URL of \(shownTab) of every window, URL of every tab of every window}
                end timeout
            end if
            """
        var error: NSDictionary?
        guard let result = NSAppleScript(source: source)?.executeAndReturnError(&error),
              let shown = result.atIndex(1), let all = result.atIndex(2) else {
            if let error { Log.write("browser tabs of \(bundleID): \(error[NSAppleScript.errorNumber] ?? "?")") }
            return nil
        }
        return Tabs(shown: strings(in: shown), all: strings(in: all))
    }

    private nonisolated static func strings(in descriptor: NSAppleEventDescriptor) -> [String] {
        guard descriptor.descriptorType == typeAEList else { return descriptor.stringValue.map { [$0] } ?? [] }
        guard descriptor.numberOfItems > 0 else { return [] }
        return (1...descriptor.numberOfItems).flatMap { descriptor.atIndex($0).map(strings) ?? [] }
    }
}
