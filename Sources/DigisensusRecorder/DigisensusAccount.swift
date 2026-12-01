import Foundation

enum AIProvider: String {
    case digisensus
    case custom

    static func explainsRefusal(status: Int) -> Bool {
        [401, 402, 403, 426, 429].contains(status)
    }

    func endsTrial(status: Int, error: [String: Any]?) -> Bool {
        self == .digisensus && status == 402 && error?["code"] as? String == "trial_ended"
    }
}

extension URLRequest {
    mutating func authorize(apiKey: String, provider: AIProvider) {
        if !apiKey.isEmpty { setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        if provider == .digisensus { AppVersion.tag(&self) }
    }
}

@MainActor
final class DigisensusAccount: ObservableObject {
    private static let publicServer = URL(string: "https://recorder.digisensus.com")!
    static let server: URL = {
        if let value = ProcessInfo.processInfo.environment["DIGISENSUS_SERVER"], let url = URL(string: value) {
            return url
        }
        return publicServer
    }()
    static var termsURL: URL { server.appendingPathComponent("tos") }
    static var privacyURL: URL { server.appendingPathComponent("privacy") }

    enum State: Equatable {
        case signedOut
        case sending
        case waiting(email: String, expires: Date)
        case signedIn(email: String)
    }

    struct Trial: Equatable {
        var calls: Int
        var callsUsed = 0
        var audioSeconds: Double
        var audioSecondsUsed = 0.0
        var ended = false

        var hasEnded: Bool { ended || callsUsed >= calls || audioSecondsUsed >= audioSeconds }
        var callsLeft: Int { hasEnded ? 0 : calls - callsUsed }

        var json: [String: Any] {
            ["calls": calls, "calls_used": callsUsed, "audio_seconds": audioSeconds,
             "audio_seconds_used": audioSecondsUsed, "ended": ended]
        }
    }

    enum TrialStart: Equatable {
        case started
        case refused(String)
        case failed(String)
    }

    struct TokenStore: Sendable {
        var read: @Sendable () -> String?
        var write: @Sendable (String?) -> Void
    }

    struct Balance: Equatable {
        var free: Double
        var dailyFree: Double
        var resetsAt: Date?
        var referral: Double = 0
        var referralLots: [ReferralLot] = []
        var canSpend: Bool
    }

    struct ReferralLot: Equatable {
        var remaining: Double
        var expiresAt: Date
    }

    struct Referral: Equatable {
        struct Friend: Equatable, Identifiable {
            var id: String { "\(masked)-\(createdAt.timeIntervalSince1970)" }
            var masked: String
            var status: String
            var createdAt: Date
        }
        var agreed: Bool
        var termsVersion: String
        var termsURL: URL?
        var reward: Double
        var maxPerYear: Int
        var code: String?
        var link: URL?
        var friends: [Friend]
    }

    @Published private(set) var state: State = .signedOut
    @Published private(set) var balance: Balance?
    @Published private(set) var referral: Referral?
    @Published private(set) var referralTermsURL: URL?
    @Published private(set) var referralReward: Double = 5
    private var referralTermsVersion: String?
    private var pendingInviteCode = ""
    @Published private(set) var message: String?
    @Published private(set) var models: [String: [String]] = [:]
    @Published private(set) var trial: Trial?
    @Published private(set) var trialIsOffered = false

    private static let tokenAccount = server == publicServer
        ? "digisensus-device-token" : "digisensus-device-token.\(server.host ?? "")-\(server.port ?? 0)"
    private static let emailKey = "digisensusEmail"
    private static let trialKey = "digisensusTrial"
    private static let trialCallChosenKey = "digisensusTrialCallChosen"
    private static let trialClosedKey = "digisensusTrialClosed"
    private static var deviceName: String { Host.current().localizedName ?? "Mac" }
    private let session: URLSession
    private let defaults: UserDefaults
    private let tokens: TokenStore
    private var token: String?
    private var pollTask: Task<Void, Never>?
    private var offeredTrial = Trial(calls: 3, audioSeconds: 10800)
    private var trialOfferIsKnown = false

    private static var keychain: TokenStore {
        let account = tokenAccount
        return TokenStore(read: { Keychain.string(account) }, write: { Keychain.set($0, for: account) })
    }

    init(session: URLSession = .app, defaults: UserDefaults = .standard, tokens: TokenStore? = nil) {
        let tokens = tokens ?? Self.keychain
        self.session = session
        self.defaults = defaults
        self.tokens = tokens
        token = tokens.read()
        if token != nil, let email = defaults.string(forKey: Self.emailKey) {
            state = .signedIn(email: email)
            defaults.set(true, forKey: Self.trialClosedKey)
            Task { await refresh() }
        } else if let stored = Trial(json: defaults.dictionary(forKey: Self.trialKey)), token != nil || stored.hasEnded {
            trial = stored
        }
    }

    var isSignedIn: Bool {
        if case .signedIn = state { return true }
        return false
    }

    var deviceToken: String? { isSignedIn || trial != nil ? token : nil }

    private var accountToken: String? { isSignedIn ? token : nil }

    var trialIsRunning: Bool { !isSignedIn && trial?.hasEnded == false }

    var trialHasEnded: Bool { !isSignedIn && trial?.hasEnded == true }

    var trialCallsLeft: Int { isSignedIn ? 0 : trial?.callsLeft ?? 0 }

    var offersTrial: Bool {
        trialIsOffered && trial == nil && !isSignedIn && !defaults.bool(forKey: Self.trialClosedKey)
    }

    var transcribesNewCallsByItself: Bool {
        isSignedIn || trialIsRunning && defaults.bool(forKey: Self.trialCallChosenKey)
    }

    func noteTrialCallChosen() {
        if trialIsRunning { defaults.set(true, forKey: Self.trialCallChosenKey) }
    }

    func checkTrial() async {
        if trial != nil, !isSignedIn {
            await refresh()
        } else {
            await loadTrialOffer()
        }
    }

    func loadTrialOffer() async {
        guard !trialOfferIsKnown, trial == nil, !isSignedIn, !defaults.bool(forKey: Self.trialClosedKey) else { return }
        guard let config = try? await call("GET", "v1/auth/config", namesDevice: false), config.status == 200 else { return }
        readConfig(config.json)
    }

    func startTrial() async -> TrialStart {
        do {
            var reply = try await requestTrial()
            if reply.status == 409, reply.code == "tos_outdated" { reply = try await requestTrial() }
            if reply.status == 201, let token = reply.json["api_token"] as? String, let started = Trial(json: reply.json["trial"]) {
                self.token = token
                tokens.write(token)
                defaults.removeObject(forKey: Self.trialCallChosenKey)
                keep(started)
                Log.write("started the free calls")
                await refresh()
                return .started
            }
            let message = reply.message ?? AccountError.unexpected.localizedDescription
            switch reply.code {
            case "trial_used":
                var used = offeredTrial
                used.ended = true
                keep(used)
            case "has_account":
                defaults.set(true, forKey: Self.trialClosedKey)
                trialIsOffered = false
            case "trial_unavailable":
                trialIsOffered = false
            case "too_many_requests", "device_required":
                break
            default:
                return .failed(message)
            }
            return .refused(message)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func endTrial() {
        guard var current = trial, !isSignedIn, !current.ended else { return }
        current.ended = true
        keep(current)
        Log.write("the free calls are used up")
    }

    private func requestTrial() async throws -> Reply {
        let config = try await call("GET", "v1/auth/config")
        guard let terms = config.json["tos_version"] as? String else { throw AccountError.unexpected }
        readConfig(config.json)
        return try await call("POST", "v1/trial", body: ["tos_version": terms, "device_name": Self.deviceName])
    }

    private func keep(_ trial: Trial) {
        self.trial = trial
        defaults.set(trial.json, forKey: Self.trialKey)
    }

    private func forgetTrial() {
        trial = nil
        defaults.removeObject(forKey: Self.trialKey)
        defaults.removeObject(forKey: Self.trialCallChosenKey)
    }

    private func readConfig(_ json: [String: Any]) {
        readReferralConfig(json)
        let offer = json["trial"] as? [String: Any]
        trialIsOffered = offer?["available"] as? Bool ?? false
        offeredTrial = Trial(json: offer) ?? offeredTrial
        trialOfferIsKnown = true
    }

    var spendingBlock: String? {
        guard let balance, !balance.canSpend else { return nil }
        guard let resets = balance.resetsAt, resets > Date() else { return nil }
        return String(localized: "Today's free Digisensus credit is used up. It renews at \(resets.formatted(date: .omitted, time: .shortened)).")
    }

    func model(for kind: String, fallback: String) -> String {
        models[kind]?.first ?? fallback
    }

    static var defaultReferralTermsURL: URL { server.appendingPathComponent("referral-terms") }

    func register(email: String, referralCode: String = "") {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = referralCode.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingInviteCode = code
        pollTask?.cancel()
        state = .sending
        message = nil
        pollTask = Task {
            do {
                let config = try await call("GET", "v1/auth/config")
                guard let terms = config.json["tos_version"] as? String else { throw AccountError.unexpected }
                readConfig(config.json)
                var body: [String: Any] = ["email": email, "tos_version": terms, "device_name": Self.deviceName]
                if !code.isEmpty {
                    body["referral_code"] = code
                    body["referral_terms_version"] = referralTermsVersion ?? ""
                }
                let reply = try await call("POST", "v1/auth/register", body: body)
                guard reply.status == 201,
                      let id = reply.json["registration_id"] as? String,
                      let secret = reply.json["poll_secret"] as? String else {
                    throw AccountError.server(reply.message ?? String(localized: "Couldn't start signing in (\(reply.status))."))
                }
                let expires = (reply.json["expires_at"] as? String).flatMap(Self.parseDate) ?? Date().addingTimeInterval(1800)
                let interval = max(reply.json["poll_interval"] as? Double ?? 2, 1)
                state = .waiting(email: email, expires: expires)
                try await poll(id: id, secret: secret, email: email, expires: expires, interval: interval)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                state = .signedOut
                message = error.localizedDescription
            }
        }
    }

    func resend(to email: String) {
        register(email: email, referralCode: pendingInviteCode)
    }

    func cancel() {
        pollTask?.cancel()
        pollTask = nil
        state = .signedOut
        message = nil
    }

    private func poll(id: String, secret: String, email: String, expires: Date, interval: Double) async throws {
        while Date() < expires.addingTimeInterval(30) {
            try await Task.sleep(for: .seconds(interval))
            let reply: Reply
            do {
                reply = try await call("POST", "v1/auth/registrations/\(id)/poll", bearer: secret)
            } catch let error as URLError where error.code != .cancelled {
                continue
            }
            switch reply.status {
            case 202, 429:
                continue
            case 200:
                guard let token = reply.json["api_token"] as? String else { throw AccountError.unexpected }
                let email = reply.json["email"] as? String ?? email
                self.token = token
                tokens.write(token)
                defaults.set(email, forKey: Self.emailKey)
                defaults.set(true, forKey: Self.trialClosedKey)
                forgetTrial()
                state = .signedIn(email: email)
                Log.write("signed in to Digisensus")
                switch reply.json["referral"] as? String {
                case "pending":
                    message = String(localized: "Invite accepted. You and your friend each get \(Self.credit(referralReward)) after your first transcription of a minute or more.")
                case "not_eligible":
                    message = String(localized: "Signed in. The invite code only applies to new Digisensus users, so no referral credit this time.")
                default:
                    break
                }
                await refresh()
                return
            default:
                throw AccountError.server(reply.message ?? String(localized: "Signing in failed (\(reply.status))."))
            }
        }
        throw AccountError.server(String(localized: "The confirmation link expired. Send a new one."))
    }

    func refresh() async {
        guard let token = deviceToken else { return }
        do {
            let account = try await call("GET", "v1/account", bearer: token)
            guard self.token == token else { return }
            if account.status == 401 || account.status == 403 {
                guard isSignedIn else { return trialTokenWasRefused() }
                forgetToken()
                message = account.message ?? String(localized: "You were signed out. Sign in again.")
                return
            }
            guard account.status == 200 else { return }
            let j = account.json
            if isSignedIn {
                func amount(_ name: String) -> Double { j["\(name)_d"] as? Double ?? 0 }
                balance = Balance(
                    free: amount("free"),
                    dailyFree: amount("daily_free"),
                    resetsAt: (j["resets_at"] as? String).flatMap(Self.parseDate),
                    referral: amount("referral"),
                    referralLots: Self.lots(j["referral_lots"]),
                    canSpend: !((j["tier"] as? String) ?? "").isEmpty)
                if let email = j["email"] as? String, case .signedIn(let current) = state, current != email {
                    state = .signedIn(email: email)
                }
            } else if var current = Trial(json: j["trial"]) {
                current.ended = current.ended || trial?.ended == true
                if current != trial { keep(current) }
            }

            let list = try await call("GET", "v1/models", bearer: token)
            guard self.token == token else { return }
            var byKind: [String: [String]] = [:]
            for model in list.json["data"] as? [[String: Any]] ?? [] {
                if let id = model["id"] as? String, let kind = model["kind"] as? String {
                    byKind[kind, default: []].append(id)
                }
            }
            models = byKind
        } catch {
            Log.write("account refresh failed: \(Log.describe(error))")
        }
    }

    private func trialTokenWasRefused() {
        token = nil
        tokens.write(nil)
        models = [:]
        endTrial()
    }

    func refreshReferral() async {
        guard let token = accountToken else { return }
        guard let reply = try? await call("GET", "v1/referral", bearer: token), reply.status == 200,
              accountToken == token else { return }
        referral = Self.referral(from: reply.json)
    }

    var invitesAreOpen: Bool {
        guard isSignedIn, let referral else { return false }
        return referral.reward > 0 && referral.maxPerYear > 0
    }

    func agreeToReferralTerms() {
        guard let token = accountToken else { return }
        Task {
            do {
                let version: String
                if let known = referral?.termsVersion ?? referralTermsVersion {
                    version = known
                } else {
                    let config = try await call("GET", "v1/auth/config")
                    readReferralConfig(config.json)
                    version = referralTermsVersion ?? ""
                }
                var reply = try await call("POST", "v1/referral/agree", bearer: token, body: ["terms_version": version])
                if reply.status == 400, (reply.json["error"] as? [String: Any])?["code"] as? String == "referral_terms_outdated",
                   let current = reply.json["terms_version"] as? String
                    ?? (reply.json["error"] as? [String: Any])?["terms_version"] as? String {
                    referralTermsVersion = current
                    reply = try await call("POST", "v1/referral/agree", bearer: token, body: ["terms_version": current])
                }
                guard reply.status == 200 else {
                    throw AccountError.server(reply.message ?? String(localized: "Couldn't get an invite link (\(reply.status))."))
                }
                guard accountToken == token else { return }
                referral = Self.referral(from: reply.json)
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func readReferralConfig(_ json: [String: Any]) {
        guard let info = json["referral"] as? [String: Any] else { return }
        referralTermsVersion = info["terms_version"] as? String
        referralTermsURL = (info["terms_url"] as? String).flatMap(URL.web)
        referralReward = info["reward_d"] as? Double ?? referralReward
    }

    private static func referral(from j: [String: Any]) -> Referral {
        let friends = (j["referrals"] as? [[String: Any]] ?? []).compactMap { item -> Referral.Friend? in
            guard let masked = item["friend"] as? String, let status = item["status"] as? String else { return nil }
            return Referral.Friend(masked: masked, status: status,
                                   createdAt: (item["created_at"] as? String).flatMap(parseDate) ?? Date())
        }
        return Referral(agreed: j["agreed"] as? Bool ?? false,
                        termsVersion: j["terms_version"] as? String ?? "",
                        termsURL: (j["terms_url"] as? String).flatMap(URL.web),
                        reward: j["reward_d"] as? Double ?? 5,
                        maxPerYear: j["max_per_year"] as? Int ?? 20,
                        code: j["code"] as? String,
                        link: (j["link"] as? String).flatMap(URL.web),
                        friends: friends)
    }

    private static func lots(_ value: Any?) -> [ReferralLot] {
        (value as? [[String: Any]] ?? []).compactMap { lot in
            guard let remaining = lot["remaining_d"] as? Double,
                  let expires = (lot["expires_at"] as? String).flatMap(parseDate) else { return nil }
            return ReferralLot(remaining: remaining, expiresAt: expires)
        }.sorted { $0.expiresAt < $1.expiresAt }
    }

    static func credit(_ amount: Double) -> String {
        amount.formatted(.number.precision(.fractionLength(2))) + " D"
    }

    func signOut() {
        guard let token = accountToken else { return }
        Task { _ = try? await call("DELETE", "v1/auth/token", bearer: token) }
        forgetToken()
    }

    func deleteAccount() {
        guard let token = accountToken else { return }
        Task {
            do {
                let reply = try await call("DELETE", "v1/account", bearer: token)
                guard reply.status == 204 else {
                    message = reply.message ?? String(localized: "Couldn't delete the account (\(reply.status)).")
                    return
                }
                forgetToken()
                message = String(localized: "Your Digisensus account was deleted.")
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func forgetToken() {
        token = nil
        tokens.write(nil)
        defaults.removeObject(forKey: Self.emailKey)
        balance = nil
        models = [:]
        referral = nil
        pendingInviteCode = ""
        state = .signedOut
    }

    private struct Reply {
        var status: Int
        var json: [String: Any]
        var message: String? { (json["error"] as? [String: Any])?["message"] as? String }
        var code: String? { (json["error"] as? [String: Any])?["code"] as? String }
    }

    private enum AccountError: LocalizedError {
        case server(String)
        case unexpected
        var errorDescription: String? {
            switch self {
            case .server(let message): return message
            case .unexpected: return String(localized: "The Digisensus service sent an unexpected answer.")
            }
        }
    }

    private func call(_ method: String, _ path: String, bearer: String? = nil, body: [String: Any]? = nil,
                      namesDevice: Bool = true) async throws -> Reply {
        var request = URLRequest(url: Self.server.appendingPathComponent(path), timeoutInterval: 20)
        request.httpMethod = method
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        AppVersion.tag(&request, withDevice: namesDevice)
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return Reply(status: status, json: json)
    }

    private static func parseDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }
}

extension DigisensusAccount.Trial {
    init?(json: Any?) {
        guard let json = json as? [String: Any], let calls = json["calls"] as? NSNumber,
              let audioSeconds = json["audio_seconds"] as? NSNumber else { return nil }
        self.init(calls: calls.intValue,
                  callsUsed: (json["calls_used"] as? NSNumber)?.intValue ?? 0,
                  audioSeconds: audioSeconds.doubleValue,
                  audioSecondsUsed: (json["audio_seconds_used"] as? NSNumber)?.doubleValue ?? 0,
                  ended: json["ended"] as? Bool ?? false)
    }
}
