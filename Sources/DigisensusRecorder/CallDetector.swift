import AppKit
import CoreAudio
import Darwin

struct AudioProcess {
    let object: AudioObjectID
    let pid: pid_t
    let bundleID: String
    let name: String
    let isCapturing: Bool

    static func all() -> [AudioProcess] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }

        return objects.compactMap { object in
            var pid: pid_t = 0
            guard read(object, kAudioProcessPropertyPID, into: &pid) else { return nil }
            var bundleID: CFString = "" as CFString
            _ = read(object, kAudioProcessPropertyBundleID, into: &bundleID)
            var capturing: UInt32 = 0
            _ = read(object, kAudioProcessPropertyIsRunningInput, into: &capturing)
            var name = [CChar](repeating: 0, count: 256)
            proc_name(pid, &name, UInt32(name.count))
            return AudioProcess(object: object, pid: pid, bundleID: bundleID as String,
                                name: String(cString: name), isCapturing: capturing == 1)
        }
    }

    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                into value: inout T) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        } == noErr
    }
}

extension AudioProcess {
    private static let webKitPrefix = "com.apple.WebKit."

    var appBundleID: String {
        webKitOwner?.bundleIdentifier ?? bundleID
    }

    var webKitOwner: NSRunningApplication? {
        guard bundleID.hasPrefix(Self.webKitPrefix),
              let name = NSRunningApplication(processIdentifier: pid)?.localizedName else { return nil }
        return NSWorkspace.shared.runningApplications
            .filter { app in
                guard let owner = app.localizedName, app.bundleIdentifier?.hasPrefix(Self.webKitPrefix) == false
                else { return false }
                return name.hasPrefix(owner + " ")
            }
            .max { ($0.localizedName?.count ?? 0) < ($1.localizedName?.count ?? 0) }
    }

    var owningApp: NSRunningApplication? {
        let itself = NSRunningApplication(processIdentifier: pid)
        if itself?.activationPolicy == .regular { return itself }
        let parent = NSWorkspace.shared.runningApplications
            .filter { app in
                guard app.activationPolicy != .prohibited, let id = app.bundleIdentifier else { return false }
                return bundleID.hasPrefix(id + ".")
            }
            .max { ($0.bundleIdentifier?.count ?? 0) < ($1.bundleIdentifier?.count ?? 0) }
        return parent ?? (itself?.activationPolicy == .accessory ? itself : nil)
    }
}

struct DetectedCall: Equatable {
    static let phoneKey = "calls"

    let key: String
    let label: String
    let source: AudioSource
    let usual: RecordingChoice?

    var ruleName: String {
        key == Self.phoneKey ? String(localized: "Phone & FaceTime calls") : label
    }

    var fileLabel: String {
        label.replacing(#/[\/:]/#, with: "-")
    }

    func rule(_ choice: RecordingChoice) -> AppRule {
        var bundleID: String?
        if case .application(let id) = source { bundleID = id }
        return AppRule(key: key, name: ruleName, bundleID: bundleID, choice: choice)
    }
}

enum CallDetector {
    private struct KnownApp {
        let prefix: String
        let label: String
        let appBundleID: String
        var isBrowser = false
    }

    private static let knownApps: [KnownApp] = [
        KnownApp(prefix: "us.zoom.xos", label: "Zoom", appBundleID: "us.zoom.xos"),
        KnownApp(prefix: "com.microsoft.teams", label: "Teams", appBundleID: "com.microsoft.teams2"),
        KnownApp(prefix: "com.tinyspeck.slackmacgap", label: "Slack", appBundleID: "com.tinyspeck.slackmacgap"),
        KnownApp(prefix: "net.whatsapp.WhatsApp", label: "WhatsApp", appBundleID: "net.whatsapp.WhatsApp"),
        KnownApp(prefix: "com.hnc.Discord", label: "Discord", appBundleID: "com.hnc.Discord"),
        KnownApp(prefix: "com.cisco.webexmeetingsapp", label: "Webex", appBundleID: "com.cisco.webexmeetingsapp"),
        KnownApp(prefix: "Cisco-Systems.Spark", label: "Webex", appBundleID: "Cisco-Systems.Spark"),
        KnownApp(prefix: "com.skype.skype", label: "Skype", appBundleID: "com.skype.skype"),
        KnownApp(prefix: "ru.keepcoder.Telegram", label: "Telegram", appBundleID: "ru.keepcoder.Telegram"),
        KnownApp(prefix: "org.whispersystems.signal-desktop", label: "Signal",
                 appBundleID: "org.whispersystems.signal-desktop"),
        KnownApp(prefix: "com.viber.osx", label: "Viber", appBundleID: "com.viber.osx"),
        KnownApp(prefix: "com.google.Chrome", label: "Chrome", appBundleID: "com.google.Chrome", isBrowser: true),
        KnownApp(prefix: "com.microsoft.edgemac", label: "Edge", appBundleID: "com.microsoft.edgemac", isBrowser: true),
        KnownApp(prefix: "com.brave.Browser", label: "Brave", appBundleID: "com.brave.Browser", isBrowser: true),
        KnownApp(prefix: "company.thebrowser.Browser", label: "Arc", appBundleID: "company.thebrowser.Browser",
                 isBrowser: true),
        KnownApp(prefix: "org.mozilla.firefox", label: "Firefox", appBundleID: "org.mozilla.firefox", isBrowser: true),
        KnownApp(prefix: "com.apple.Safari", label: "Safari", appBundleID: "com.apple.Safari", isBrowser: true),
    ]

    private static let webMeetings: [(keyword: String, label: String)] = [
        ("Meet", "Meet"), ("Zoom", "Zoom"), ("Microsoft Teams", "Teams"), ("Whereby", "Whereby"),
        ("Jitsi", "Jitsi"), ("Webex", "Webex"), ("Slack", "Slack"), ("Discord", "Discord"),
    ]

    private static let callDaemons: Set<String> = ["avconferenced", "callservicesd"]
    private static let callApps: Set<String> = ["com.apple.FaceTime", "com.apple.mobilephone"]

    @MainActor static func currentCalls() -> [DetectedCall] {
        let own = ProcessInfo.processInfo.processIdentifier
        let capturing = AudioProcess.all().filter { $0.isCapturing && $0.pid != own }
        var calls: [DetectedCall] = []

        if let test = ProcessInfo.processInfo.environment["DSREC_DETECT_PROCESS"],
           capturing.contains(where: { $0.name == test }) {
            calls.append(DetectedCall(key: "test", label: "Test", source: .calls, usual: .record))
        }
        if capturing.contains(where: { callDaemons.contains($0.name) || callApps.contains($0.bundleID) }) {
            let faceTimeIsOpen = NSWorkspace.shared.runningApplications
                .contains { $0.bundleIdentifier == "com.apple.FaceTime" }
            calls.append(DetectedCall(key: DetectedCall.phoneKey, label: faceTimeIsOpen ? "FaceTime" : "Phone",
                                      source: .calls, usual: .record))
        }
        for process in capturing {
            guard let call = call(in: process), !calls.contains(where: { $0.key == call.key }) else { continue }
            calls.append(call)
        }
        return calls
    }

    @MainActor private static func call(in process: AudioProcess) -> DetectedCall? {
        let bundleID = process.appBundleID
        if let app = knownApps.first(where: { bundleID.hasPrefix($0.prefix) }) {
            return app.isBrowser ? webCall(in: app) : knownCall(in: app)
        }
        guard !bundleID.hasPrefix("com.apple."), let owner = process.owningApp, let id = owner.bundleIdentifier,
              !id.hasPrefix("com.apple."), id != Bundle.main.bundleIdentifier else { return nil }
        return DetectedCall(key: id, label: owner.localizedName ?? id, source: .application(bundleID: id), usual: nil)
    }

    private static func knownCall(in app: KnownApp) -> DetectedCall {
        DetectedCall(key: app.appBundleID, label: app.label, source: .application(bundleID: app.appBundleID), usual: .record)
    }

    @MainActor private static func webCall(in browser: KnownApp) -> DetectedCall? {
        let site: WebSite
        switch BrowserMeetings.shared.lookUp(in: browser.appBundleID) {
        case .pending: return nil
        case .found(let found): site = found
        case .unreadable:
            guard let label = windowTitleLabel(of: browser.appBundleID) else { return knownCall(in: browser) }
            site = .meeting(label)
        }
        return DetectedCall(key: site.key, label: site.name, source: .application(bundleID: browser.appBundleID),
                            usual: site.usual)
    }

    static func isBrowser(_ key: String) -> Bool {
        knownApps.contains { $0.isBrowser && $0.appBundleID == key }
    }

    static func installedApps() -> [AppRule] {
        let installed = knownApps.filter {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.appBundleID) != nil
        }
        let phone = DetectedCall(key: DetectedCall.phoneKey, label: "Phone", source: .calls, usual: .record)
        return ([phone] + installed.map(knownCall)).map { $0.rule(.record) }
    }

    static func meetingLabel(inWindowTitles titles: [String]) -> String? {
        let candidates = titles.filter { !$0.contains("YouTube") }
        return webMeetings.first { meeting in candidates.contains { $0.contains(meeting.keyword) } }?.label
    }

    private static let canReadWindowTitles = CGPreflightScreenCaptureAccess()

    private static func windowTitleLabel(of bundleID: String) -> String? {
        guard canReadWindowTitles else { return nil }
        let pids = Set(NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier == bundleID }.map(\.processIdentifier))
        guard !pids.isEmpty,
              let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[CFString: Any]]
        else { return nil }
        let titles = windows
            .filter { pids.contains(($0[kCGWindowOwnerPID] as? pid_t) ?? -1) }
            .compactMap { $0[kCGWindowName] as? String }
        return meetingLabel(inWindowTitles: titles)
    }
}
