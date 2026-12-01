import Foundation
import Testing
@testable import DigisensusRecorder

final class TrialURLProtocol: URLProtocol {
    nonisolated(unsafe) static var answers: [(status: Int, body: String)] = []
    nonisolated(unsafe) static var requests: [(method: String, path: String, body: [String: Any], headers: [String: String])] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let sent = (try? JSONSerialization.jsonObject(with: Self.body(of: request))) as? [String: Any] ?? [:]
        Self.requests.append((request.httpMethod ?? "GET", request.url!.path, sent, request.allHTTPHeaderFields ?? [:]))
        let answer = Self.answers.isEmpty ? (status: 500, body: "") : Self.answers.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        return data
    }

    static var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TrialURLProtocol.self]
        return URLSession(configuration: config)
    }

    static func answer(_ answers: (Int, String)...) {
        requests = []
        self.answers = answers.map { (status: $0.0, body: $0.1) }
    }
}

private final class TokenBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String?

    init(_ token: String? = nil) { stored = token }

    var token: String? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    var store: DigisensusAccount.TokenStore {
        .init(read: { self.token }, write: { token in
            self.lock.lock()
            self.stored = token
            self.lock.unlock()
        })
    }
}

@MainActor @Suite(.serialized) struct TrialTests {
    private static let config = #"{"tos_version":"2026-11-23","trial":{"available":true,"calls":3,"audio_seconds":10800}}"#
    private static let fresh = #"{"calls":3,"calls_used":0,"audio_seconds":10800,"audio_seconds_used":0,"ended":false}"#
    private static let started = #"{"api_token":"drk_trial","trial":\#(fresh)}"#
    private static let models = #"{"data":[{"id":"whisper-100","kind":"transcription"},{"id":"chat-100","kind":"chat"}]}"#

    private static func account(trial: String) -> String { #"{"email":"","tier":"","trial":\#(trial)}"# }
    private static func refusal(_ code: String, _ message: String) -> String {
        #"{"error":{"code":"\#(code)","message":"\#(message)"}}"#
    }

    private let suite = "TrialTests-\(UUID().uuidString)"
    private let tokens = TokenBox()

    private func makeDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: suite))
    }

    private func makeAccount(_ defaults: UserDefaults, tokens: TokenBox? = nil) -> DigisensusAccount {
        DigisensusAccount(session: TrialURLProtocol.session, defaults: defaults, tokens: (tokens ?? self.tokens).store)
    }

    private func failure(of work: () async throws -> Void) async -> String {
        do {
            try await work()
            return "none"
        } catch TranscriptionError.trialEnded, SummaryError.trialEnded {
            return "trial ended"
        } catch TranscriptionError.server(let status, _), SummaryError.server(let status, _) {
            return "refused \(status)"
        } catch {
            return "other"
        }
    }

    private func startedAccount(_ defaults: UserDefaults) async -> DigisensusAccount {
        let account = makeAccount(defaults)
        TrialURLProtocol.answer((200, Self.config), (201, Self.started), (200, Self.account(trial: Self.fresh)), (200, Self.models))
        #expect(await account.startTrial() == .started)
        return account
    }

    @Test func trialIsReadFromTheAccountAndTheStartReply() throws {
        let used = try #require(DigisensusAccount.Trial(json: [
            "calls": 3, "calls_used": 2, "audio_seconds": 10800, "audio_seconds_used": 1234.5, "ended": false,
        ]))
        #expect(used == .init(calls: 3, callsUsed: 2, audioSeconds: 10800, audioSecondsUsed: 1234.5, ended: false))
        #expect(used.callsLeft == 1 && !used.hasEnded)

        let reply = try #require(try JSONSerialization.jsonObject(with: Data(Self.started.utf8)) as? [String: Any])
        let fresh = try #require(DigisensusAccount.Trial(json: reply["trial"]))
        #expect(fresh.callsLeft == 3 && fresh.audioSeconds == 10800 && !fresh.hasEnded)
        #expect(DigisensusAccount.Trial(json: fresh.json) == fresh)

        #expect(DigisensusAccount.Trial(json: nil) == nil)
        #expect(DigisensusAccount.Trial(json: ["email": "someone@example.com"]) == nil)
    }

    @Test func trialEndsByTheFlagTheCallsOrTheAudio() {
        let flagged = DigisensusAccount.Trial(calls: 3, callsUsed: 1, audioSeconds: 10800, audioSecondsUsed: 60, ended: true)
        #expect(flagged.hasEnded && flagged.callsLeft == 0)
        #expect(DigisensusAccount.Trial(calls: 3, callsUsed: 3, audioSeconds: 10800).hasEnded)
        #expect(DigisensusAccount.Trial(calls: 3, callsUsed: 1, audioSeconds: 10800, audioSecondsUsed: 10800).hasEnded)
        #expect(!DigisensusAccount.Trial(calls: 3, callsUsed: 2, audioSeconds: 10800, audioSecondsUsed: 10799).hasEnded)
    }

    @Test func offerComesFromTheServiceAndOnlyWithoutAnAccountOrATrial() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = makeAccount(defaults)
        #expect(!account.offersTrial)
        TrialURLProtocol.answer((200, Self.config))
        await account.loadTrialOffer()
        #expect(account.offersTrial && account.trial == nil && account.deviceToken == nil)
        #expect(TrialURLProtocol.requests.map(\.path) == ["/v1/auth/config"])
        #expect(TrialURLProtocol.requests.first?.headers["X-Device-ID"] == nil)
        #expect(TrialURLProtocol.requests.first?.headers["X-App-Build"] == AppVersion.build)

        let elsewhere = makeAccount(defaults, tokens: TokenBox())
        TrialURLProtocol.answer((200, #"{"tos_version":"2026-11-23","trial":{"available":false,"calls":3,"audio_seconds":10800}}"#))
        await elsewhere.loadTrialOffer()
        #expect(!elsewhere.offersTrial)
    }

    @Test func startingTheTrialKeepsItsTokenAndWorksLikeAnAccountForRequests() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = await startedAccount(defaults)

        let sent = TrialURLProtocol.requests
        #expect(sent.map(\.path) == ["/v1/auth/config", "/v1/trial", "/v1/account", "/v1/models"])
        #expect(sent[1].method == "POST")
        #expect(sent[1].body["tos_version"] as? String == "2026-11-23")
        #expect((sent[1].body["device_name"] as? String)?.isEmpty == false)
        #expect(sent[1].headers["X-Device-ID"] == AppVersion.deviceID && AppVersion.deviceID != nil)
        #expect(sent[2].headers["Authorization"] == "Bearer drk_trial")

        #expect(account.trialIsRunning && !account.trialHasEnded && !account.isSignedIn)
        #expect(account.state == .signedOut)
        #expect(account.trialCallsLeft == 3)
        #expect(account.deviceToken == "drk_trial" && tokens.token == "drk_trial")
        #expect(account.model(for: "transcription", fallback: "none") == "whisper-100")
        #expect(!account.offersTrial)

        let relaunched = makeAccount(defaults)
        #expect(relaunched.trialIsRunning && relaunched.deviceToken == "drk_trial" && relaunched.trialCallsLeft == 3)
    }

    @Test func firstTrialCallWaitsForAClickAndTheRestFollowTheAutomaticSetting() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = await startedAccount(defaults)
        #expect(!account.transcribesNewCallsByItself)
        account.noteTrialCallChosen()
        #expect(account.transcribesNewCallsByItself)
        account.endTrial()
        #expect(!account.transcribesNewCallsByItself)
    }

    @Test func callsLeftFollowTheAccountAndTheTrialEndsWithTheLastOne() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = await startedAccount(defaults)

        TrialURLProtocol.answer(
            (200, Self.account(trial: #"{"calls":3,"calls_used":2,"audio_seconds":10800,"audio_seconds_used":900,"ended":false}"#)),
            (200, Self.models))
        await account.refresh()
        #expect(account.trialCallsLeft == 1 && account.trialIsRunning)

        TrialURLProtocol.answer(
            (200, Self.account(trial: #"{"calls":3,"calls_used":3,"audio_seconds":10800,"audio_seconds_used":1500,"ended":true}"#)),
            (200, Self.models))
        await account.refresh()
        #expect(account.trialHasEnded && !account.trialIsRunning && account.trialCallsLeft == 0)
        #expect(makeAccount(defaults).trialHasEnded)
    }

    @Test func refusedPaymentForATrialEndsItAndStaysEnded() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = await startedAccount(defaults)
        account.endTrial()
        #expect(account.trialHasEnded && account.trialCallsLeft == 0)

        TrialURLProtocol.answer((200, Self.account(trial: Self.fresh)), (200, Self.models))
        await account.refresh()
        #expect(account.trialHasEnded)
        #expect(makeAccount(defaults).trialHasEnded)
    }

    @Test func trialEndedAnswersAreToldApartFromOtherRefusals() async throws {
        let ended = Self.refusal("trial_ended", "The free calls on this computer are used up.")
        var transcription = TranscriptionSettings()
        transcription.server = "https://recorder.example"
        transcription.apiKey = "drk_trial"
        var summary = SummarySettings()
        summary.server = "https://recorder.example"
        summary.apiKey = "drk_trial"
        let turn = TranscriptSegment(id: nil, recordingId: 1, channel: .me, startTime: 0, endTime: 2, text: "Labas")

        let session = TrialURLProtocol.session

        TrialURLProtocol.answer((402, ended))
        #expect(await failure { _ = try await TranscriptionClient(settings: transcription, session: session).poll("j1") } == "trial ended")
        TrialURLProtocol.answer((402, ended))
        #expect(await failure { _ = try await SummaryClient(settings: summary, session: session).summarize([turn]) } == "trial ended")

        TrialURLProtocol.answer((402, Self.refusal("insufficient_credits", "Today's free Digisensus credit is used up.")))
        #expect(await failure { _ = try await TranscriptionClient(settings: transcription, session: session).poll("j1") } == "refused 402")
        transcription.provider = .custom
        TrialURLProtocol.answer((402, ended))
        #expect(await failure { _ = try await TranscriptionClient(settings: transcription, session: session).poll("j1") } == "refused 402")
    }

    @Test func signingInReplacesTheTrialWithTheAccount() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = await startedAccount(defaults)

        TrialURLProtocol.answer(
            (200, Self.config),
            (201, #"{"registration_id":"r1","poll_secret":"s1","poll_interval":1}"#),
            (200, #"{"api_token":"drk_account","email":"someone@example.com"}"#),
            (200, #"{"email":"someone@example.com","tier":"free","free_d":3,"daily_free_d":3}"#),
            (200, #"{"data":[{"id":"whisper-account","kind":"transcription"}]}"#))
        account.register(email: "someone@example.com")
        for _ in 0..<100 where account.model(for: "transcription", fallback: "") != "whisper-account" {
            try await Task.sleep(for: .milliseconds(50))
        }

        #expect(account.state == .signedIn(email: "someone@example.com"))
        #expect(account.trial == nil && !account.trialIsRunning && !account.trialHasEnded && account.trialCallsLeft == 0)
        #expect(account.deviceToken == "drk_account" && tokens.token == "drk_account")
        #expect(account.transcribesNewCallsByItself)
        #expect(account.balance?.dailyFree == 3)
        #expect(defaults.dictionary(forKey: "digisensusTrial") == nil)
        #expect(defaults.string(forKey: "digisensusEmail") == "someone@example.com")

        TrialURLProtocol.answer((204, ""))
        account.signOut()
        for _ in 0..<100 where TrialURLProtocol.requests.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(TrialURLProtocol.requests.map(\.method) == ["DELETE"])
        await account.loadTrialOffer()
        #expect(!account.offersTrial && !account.isSignedIn && account.deviceToken == nil)
        #expect(TrialURLProtocol.requests.count == 1)
    }

    @Test func signingOutLeavesATrialAlone() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = await startedAccount(defaults)
        TrialURLProtocol.answer()
        account.signOut()
        account.deleteAccount()
        #expect(account.trialIsRunning && account.deviceToken == "drk_trial" && tokens.token == "drk_trial")
        #expect(TrialURLProtocol.requests.isEmpty)
    }

    @Test func outdatedTermsAreFetchedAgainOnce() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = makeAccount(defaults)
        TrialURLProtocol.answer(
            (200, Self.config), (409, Self.refusal("tos_outdated", "The Terms of Service have changed.")),
            (200, #"{"tos_version":"2026-12-01","trial":{"available":true,"calls":3,"audio_seconds":10800}}"#),
            (201, Self.started), (200, Self.account(trial: Self.fresh)), (200, Self.models))
        #expect(await account.startTrial() == .started)
        let posts = TrialURLProtocol.requests.filter { $0.path == "/v1/trial" }
        #expect(posts.map { $0.body["tos_version"] as? String } == ["2026-11-23", "2026-12-01"])

        let stuck = makeAccount(defaults, tokens: TokenBox())
        TrialURLProtocol.answer(
            (200, Self.config), (409, Self.refusal("tos_outdated", "Changed.")),
            (200, Self.config), (409, Self.refusal("tos_outdated", "Changed again.")))
        #expect(await stuck.startTrial() == .failed("Changed again."))
        #expect(TrialURLProtocol.requests.count == 4)
    }

    @Test func refusalsShowTheServersWordsAndLeadToSigningIn() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let used = makeAccount(defaults)
        TrialURLProtocol.answer((200, Self.config), (403, Self.refusal("trial_used", "The free calls on this computer are used up.")))
        #expect(await used.startTrial() == .refused("The free calls on this computer are used up."))
        #expect(used.trialHasEnded && used.deviceToken == nil && !used.offersTrial)
        #expect(makeAccount(defaults).trialHasEnded)
        defaults.removePersistentDomain(forName: suite)

        let unavailable = makeAccount(defaults)
        TrialURLProtocol.answer((200, Self.config), (403, Self.refusal("trial_unavailable", "Not available right now.")))
        #expect(await unavailable.startTrial() == .refused("Not available right now."))
        #expect(!unavailable.offersTrial && unavailable.trial == nil)

        let throttled = makeAccount(defaults)
        TrialURLProtocol.answer((200, Self.config), (429, Self.refusal("too_many_requests", "Too many free trials were started from here.")))
        #expect(await throttled.startTrial() == .refused("Too many free trials were started from here."))
        #expect(throttled.offersTrial)

        let broken = makeAccount(defaults)
        TrialURLProtocol.answer((200, Self.config), (500, Self.refusal("internal_error", "Something went wrong. Please try again.")))
        #expect(await broken.startTrial() == .failed("Something went wrong. Please try again."))
        #expect(broken.offersTrial)

        let known = makeAccount(defaults)
        TrialURLProtocol.answer((200, Self.config), (403, Self.refusal("has_account", "This computer already has a Digisensus account.")))
        #expect(await known.startTrial() == .refused("This computer already has a Digisensus account."))
        #expect(!known.offersTrial && known.trial == nil)
        let later = makeAccount(defaults)
        TrialURLProtocol.answer((200, Self.config))
        await later.loadTrialOffer()
        #expect(!later.offersTrial && TrialURLProtocol.requests.isEmpty)
    }

    @Test func trialWhoseTokenStopsWorkingHasEnded() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = await startedAccount(defaults)
        TrialURLProtocol.answer((401, Self.refusal("unauthorized", "Sign in again.")))
        await account.refresh()
        #expect(account.trialHasEnded && account.deviceToken == nil && tokens.token == nil)
        #expect(account.state == .signedOut && account.message == nil)
    }

    @Test func runningTrialWithoutItsTokenIsOfferedAgain() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        _ = await startedAccount(defaults)
        let elsewhere = makeAccount(defaults, tokens: TokenBox())
        #expect(elsewhere.trial == nil && elsewhere.deviceToken == nil)
        TrialURLProtocol.answer((200, Self.config))
        await elsewhere.loadTrialOffer()
        #expect(elsewhere.offersTrial)
    }
}

struct TrialOfferTests {
    private func makeDefaults(_ name: String = "TrialOfferTests-\(UUID().uuidString)") throws -> (UserDefaults, String) {
        (try #require(UserDefaults(suiteName: name)), name)
    }

    @Test func offerIsDueOnceThereIsACallWithoutATranscript() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        func due(offered: Bool = true, callsWaiting: Int = 1, isRecording: Bool = false, isOnboarding: Bool = false) -> Bool {
            TrialOffer.isDue(offered: offered, callsWaiting: callsWaiting, isRecording: isRecording, isOnboarding: isOnboarding,
                             in: defaults)
        }
        #expect(due())
        #expect(due(callsWaiting: 40))
        #expect(!due(offered: false))
        #expect(!due(callsWaiting: 0))
        #expect(!due(isRecording: true))
        #expect(!due(isOnboarding: true))
    }

    @Test func notNowStopsTheAutomaticOfferForGood() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        TrialOffer.markDismissed(afterTheEnd: false, in: defaults)
        #expect(!TrialOffer.isDue(offered: true, callsWaiting: 5, isRecording: false, isOnboarding: false, in: defaults))
        #expect(TrialOffer.endIsDue(ended: true, isRecording: false, isOnboarding: false, in: defaults))
    }

    @Test func endOfTheTrialIsAnnouncedOnce() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(!TrialOffer.endIsDue(ended: false, isRecording: false, isOnboarding: false, in: defaults))
        #expect(!TrialOffer.endIsDue(ended: true, isRecording: true, isOnboarding: false, in: defaults))
        #expect(!TrialOffer.endIsDue(ended: true, isRecording: false, isOnboarding: true, in: defaults))
        #expect(TrialOffer.endIsDue(ended: true, isRecording: false, isOnboarding: false, in: defaults))
        TrialOffer.markDismissed(afterTheEnd: true, in: defaults)
        #expect(!TrialOffer.endIsDue(ended: true, isRecording: false, isOnboarding: false, in: defaults))
        #expect(TrialOffer.isDue(offered: true, callsWaiting: 1, isRecording: false, isOnboarding: false, in: defaults))
    }

    @Test func inviteIsSuggestedOnceToASignedInAccountWhileInvitesAreOpen() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(InvitePrompt.isDue(signedIn: true, in: defaults))
        #expect(!InvitePrompt.isDue(signedIn: false, in: defaults))
        #expect(!InvitePrompt.isDue(signedIn: true, invitesAreOpen: false, in: defaults))
        InvitePrompt.markShown(in: defaults)
        #expect(!InvitePrompt.isDue(signedIn: true, in: defaults))
    }
}

struct TrialStatusTests {
    private let running = DigisensusAccount.Trial(calls: 3, callsUsed: 1, audioSeconds: 10800)
    private let used = DigisensusAccount.Trial(calls: 3, callsUsed: 3, audioSeconds: 10800, ended: true)

    private func status(_ service: AIService = .digisensus, signedIn: Bool = false, trial: DigisensusAccount.Trial? = nil,
                        offered: Bool = false, callsWaiting: Int = 0) -> TrialStatus? {
        TrialStatus(service: service, signedIn: signedIn, trial: trial, offered: offered, callsWaiting: callsWaiting)
    }

    @Test func footerOffersTheTrialAndCountsTheCallsWaiting() {
        let none = status(offered: true)
        #expect(none == .offer(callsWaiting: 0))
        #expect(none?.title == "Transcripts and summaries, free")
        #expect(none?.detail == "Try 3 calls free")
        #expect(none?.opensPrompt == true && none?.isOffer == true)

        let several = status(offered: true, callsWaiting: 5)
        #expect(several?.title == "5 calls waiting for a transcript")
        #expect(status(.off, offered: true, callsWaiting: 1) == .offer(callsWaiting: 1))
    }

    @Test func footerCountsTheTrialDownAndThenAsksToSignIn() {
        let left = status(trial: running)
        #expect(left == .running(callsLeft: 2, of: 3))
        #expect(left?.title == "Free trial")
        #expect(left?.detail == "2 of 3 calls left · Sign in to keep it free")
        #expect(left?.opensPrompt == false)

        let ended = status(trial: used)
        #expect(ended == .ended)
        #expect(ended?.title == "Free calls used")
        #expect(ended?.detail == "Sign in: 3 hours a day, free")
        #expect(ended?.opensPrompt == true && ended?.isOffer == false)
        #expect(status(.off, trial: used) == .ended)
    }

    @Test func footerStaysAsItWasWithAnAccountAnotherServiceOrNoOffer() {
        #expect(status(signedIn: true, trial: running, offered: true) == nil)
        #expect(status(.own, offered: true, callsWaiting: 4) == nil)
        #expect(status(.own, trial: used) == nil)
        #expect(status(.off, trial: running) == nil)
        #expect(status(callsWaiting: 4) == nil)
    }

    private static let catalog = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Localizable.xcstrings")

    private static func forms(of key: String) throws -> [String: [String: String]] {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any]
        let entry = (object?["strings"] as? [String: Any])?[key] as? [String: Any]
        let localizations = entry?["localizations"] as? [String: Any] ?? [:]
        return localizations.compactMapValues { localization in
            let localization = localization as? [String: Any]
            if let plain = (localization?["stringUnit"] as? [String: Any])?["value"] as? String { return ["": plain] }
            let plural = (localization?["variations"] as? [String: Any])?["plural"] as? [String: Any]
            return plural?.compactMapValues { (($0 as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String }
        }
    }

    @Test func callsWaitingArePluralisedLikeCallsInEveryLanguage() throws {
        let waiting = try Self.forms(of: "%lld calls waiting for a transcript")
        let calls = try Self.forms(of: "%lld calls")
        #expect(waiting["en"] == ["one": "%lld call waiting for a transcript", "other": "%lld calls waiting for a transcript"])
        #expect(waiting["lt"]?.keys.sorted() == ["few", "many", "one", "other"])
        for code in AppLanguage.codes {
            let forms = try #require(waiting[code], "\(code) is missing")
            #expect(forms.keys.sorted() == calls[code]?.keys.sorted(), "\(code)")
            #expect(forms.values.allSatisfy { $0.contains("%lld") }, "\(code)")
        }
    }
}
