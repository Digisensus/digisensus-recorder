import Testing
@testable import DigisensusRecorder

struct BrowserMeetingTests {
    private func site(shown: [String], all: [String] = []) -> WebSite? {
        BrowserMeetings.site(in: .init(shown: shown, all: shown + all))
    }

    @Test func meetingTabsAreNamedByTheirService() {
        #expect(site(shown: ["https://mail.google.com/"], all: ["https://meet.google.com/abc-defg-hij"]) == .meeting("Meet"))
        #expect(site(shown: ["https://us02web.zoom.us/wc/123456/join"]) == .meeting("Zoom"))
        #expect(site(shown: ["https://teams.microsoft.com/v2/"]) == .meeting("Teams"))
        #expect(site(shown: ["https://meet.jit.si/standup"]) == .meeting("Jitsi"))
        #expect(site(shown: ["https://app.slack.com/client/T1"])?.usual == .record)
    }

    @Test func youTubeIsNeverACall() {
        #expect(site(shown: ["https://www.youtube.com/watch?v=1"])?.usual == .never)
        #expect(site(shown: ["https://www.youtube.com/watch?v=1"], all: ["https://app.slack.com/client/T1"])?.name == "youtube.com")
        #expect(CallDetector.meetingLabel(inWindowTitles: ["Meet the new Mac - YouTube"]) == nil)
        #expect(CallDetector.meetingLabel(inWindowTitles: ["Meet the new Mac - YouTube", "Meet - abc-defg-hij"]) == "Meet")
    }

    @Test func otherSitesAreUnknownUntilTheUserDecides() {
        let site = site(shown: ["https://www.example.com/room"])
        #expect(site?.name == "example.com")
        #expect(site != nil && site?.usual == nil)
        #expect(self.site(shown: ["https://notzoom.us.example.com/"])?.name == "notzoom.us.example.com")
    }

    @Test @MainActor func websiteNamesAreOfferedOncePerBrowserAndNotAfterARefusal() {
        func isDue(_ browser: String = "com.google.Chrome", wanted: Bool = false,
                   access: BrowserMeetings.Access = .notAsked, offered: [String] = []) -> Bool {
            BrowserMeetings.offerIsDue(for: browser, isWanted: wanted, access: access, offered: offered)
        }
        #expect(isDue())
        #expect(isDue(wanted: true))
        #expect(isDue(wanted: false, access: .allowed))
        #expect(!isDue(wanted: true, access: .allowed))
        #expect(!isDue(access: .denied))
        #expect(!isDue(offered: ["com.google.Chrome"]))
        #expect(isDue(offered: ["com.apple.Safari"]))
        #expect(!isDue("org.mozilla.firefox"))
    }

    @Test func pagesWithoutAnAddressAreNoSite() {
        #expect(site(shown: ["chrome://newtab/", "about:blank", ""]) == nil)
    }
}
