import SwiftUI

struct TrialPrompt: Equatable {
    var recordingID: Int64?
    var isAutomatic = false
}

enum TrialOffer {
    static let dismissedKey = "trialOfferDismissed"
    static let endDismissedKey = "trialEndDismissed"

    static let lead: LocalizedStringResource = "Try it on your first 3 calls. No sign-up, no email."
    static let privacy: LocalizedStringResource = "Private: your recording is deleted as soon as the transcript is ready. It is never used to train AI models, never sold and never used for advertising. Servers in the EU."
    static let upload: LocalizedStringResource = "Recordings are sent to Digisensus servers. New calls are sent automatically; you can turn that off in Settings."

    static var disclosure: Text { Text(upload) + Text(verbatim: " ") + Text(privacy) }

    static func isDue(offered: Bool, callsWaiting: Int, isRecording: Bool, isOnboarding: Bool,
                      in defaults: UserDefaults = .standard) -> Bool {
        offered && callsWaiting > 0 && !isRecording && !isOnboarding && !defaults.bool(forKey: dismissedKey)
    }

    static func endIsDue(ended: Bool, isRecording: Bool, isOnboarding: Bool, in defaults: UserDefaults = .standard) -> Bool {
        ended && !isRecording && !isOnboarding && !defaults.bool(forKey: endDismissedKey)
    }

    static func markDismissed(afterTheEnd: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: afterTheEnd ? endDismissedKey : dismissedKey)
    }
}

enum TrialStatus: Equatable {
    case offer(callsWaiting: Int)
    case running(callsLeft: Int, of: Int)
    case ended

    init?(service: AIService, signedIn: Bool, trial: DigisensusAccount.Trial?, offered: Bool, callsWaiting: Int) {
        guard !signedIn, service != .own else { return nil }
        if let trial, trial.hasEnded {
            self = .ended
        } else if let trial, service == .digisensus {
            self = .running(callsLeft: trial.callsLeft, of: trial.calls)
        } else if trial == nil, offered {
            self = .offer(callsWaiting: callsWaiting)
        } else {
            return nil
        }
    }

    var title: String {
        switch self {
        case .offer(let callsWaiting) where callsWaiting > 0: return String(localized: "\(callsWaiting) calls waiting for a transcript")
        case .offer: return String(localized: "Transcripts and summaries, free")
        case .running: return String(localized: "Free calls")
        case .ended: return String(localized: "Free calls used")
        }
    }

    var detail: String {
        switch self {
        case .offer: return String(localized: "Try 3 calls free")
        case .running(let callsLeft, let calls): return String(localized: "\(callsLeft) of \(calls) calls left · Sign in to keep it free")
        case .ended: return String(localized: "Sign in: 3 hours a day, free")
        }
    }

    var isOffer: Bool {
        if case .offer = self { return true }
        return false
    }

    var opensPrompt: Bool {
        if case .running = self { return false }
        return true
    }
}

struct TrialPromptView: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var account: DigisensusAccount
    @StateObject private var form = SignInForm()
    @State private var recordingID: Int64?
    @State private var page = Page.pitch
    @State private var isStarting = false
    @State private var canStart = true
    @State private var notice: String?
    @Environment(\.dismiss) private var dismiss

    private enum Page { case pitch, languages, signIn }

    init(library: LibraryStore, prompt: TrialPrompt) {
        self.library = library
        account = library.account
        _recordingID = State(initialValue: prompt.recordingID)
    }

    private var hasEnded: Bool { account.trialHasEnded }
    private var offersTheCalls: Bool { !hasEnded && canStart }

    var body: some View {
        Group {
            switch page {
            case .pitch: pitch
            case .languages: languages
            case .signIn: signIn
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 28)
        .padding(.bottom, 22)
        .frame(width: 580)
        .presentationBackground(Palette.canvas)
        .onAppear { if account.isSignedIn { dismiss() } }
        .onChange(of: account.isSignedIn) { _, signedIn in if signedIn { carryOn() } }
    }

    private var pitch: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                Image(systemName: hasEnded ? "checkmark.seal" : "sparkles")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(Palette.accent)
                Text(hasEnded ? "Your 3 free calls are used" : "Get your calls transcribed, free")
                    .font(.system(size: 22, weight: .bold)).tracking(-0.4)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if hasEnded {
                        Text("Keep going, still free: sign in with your email for up to 3 hours of transcripts a day.")
                    } else {
                        Text(TrialOffer.lead)
                    }
                }
                .font(.system(size: 14))
                .foregroundStyle(Palette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 14) {
                if !hasEnded {
                    Benefit(symbol: "text.bubble", text: "Transcript with speakers, a summary, decisions and action items")
                }
                Benefit(symbol: "globe", text: "100 languages, detected automatically") {
                    Button("See all languages") { page = .languages }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.you)
                        .pointerStyle(.link)
                }
                if !hasEnded {
                    Benefit(symbol: "gift", text: "Free afterwards too: sign in with your email for up to 3 hours of transcripts a day")
                }
                Benefit(symbol: "arrow.up.circle", text: TrialOffer.upload)
                Benefit(symbol: "lock.shield", text: TrialOffer.privacy)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: 14)
            if offersTheCalls, library.aiService == .own {
                Text("This switches transcripts and summaries to Digisensus. Your own service stays set up in Settings › Transcription & AI.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let notice {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.recordInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(spacing: 10) {
                if offersTheCalls {
                    Button(action: start) {
                        HStack(spacing: 8) {
                            if isStarting { ProgressView().controlSize(.small).environment(\.colorScheme, .dark) }
                            Text(recordingID == nil ? "Try 3 Calls Free" : "Transcribe This Call")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StrongButtonStyle(fill: Palette.accent, ink: .white))
                    .keyboardShortcut(.defaultAction)
                    HStack(spacing: 16) {
                        Button { page = .signIn } label: {
                            Text("Sign In with Email").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(StrongButtonStyle(fill: Palette.card, ink: Palette.ink, height: 40))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.border))
                        notNowButton
                    }
                } else {
                    Button { page = .signIn } label: {
                        Text("Sign In with Email").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StrongButtonStyle(fill: Palette.accent, ink: .white))
                    .keyboardShortcut(.defaultAction)
                    notNowButton.frame(height: 28)
                }
            }
            .disabled(isStarting)
            if offersTheCalls {
                Text(LocalizedStringKey(termsNotice))
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.tertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var notNowButton: some View {
        Button("Not Now", action: leave)
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .fixedSize()
            .contentShape(Rectangle())
            .keyboardShortcut(.cancelAction)
    }

    private var termsNotice: String {
        String(format: String(localized: "By continuing you accept the [Terms of Service](%1$@) and the [Privacy Policy](%2$@)."),
               DigisensusAccount.termsURL.absoluteString, DigisensusAccount.privacyURL.absoluteString)
    }

    private var languages: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("100 languages, detected automatically")
                .font(.system(size: 18, weight: .bold))
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .leading), count: 3),
                          alignment: .leading, spacing: 8) {
                    ForEach(Languages.all(), id: \.code) { language in
                        Text(language.name)
                            .font(.system(size: 13))
                            .lineLimit(1)
                            .help(language.name)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
            .frame(height: 340)
            .card(radius: 14)
            backButton
        }
    }

    private var signIn: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Sign In with Email")
                .font(.system(size: 18, weight: .bold))
            EmailSignIn(account: account, form: form, isStacked: true)
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 14)
            backButton
        }
    }

    private var backButton: some View {
        Button("Back") { page = .pitch }
            .keyboardShortcut(.cancelAction)
    }

    private func start() {
        isStarting = true
        notice = nil
        Task {
            let answer = await account.startTrial()
            isStarting = false
            switch answer {
            case .started:
                carryOn()
            case .refused(let message):
                notice = message
                canStart = false
            case .failed(let message):
                notice = message
            }
        }
    }

    private func carryOn() {
        Task {
            if account.models.isEmpty { await account.refresh() }
            library.useDigisensus()
            if let id = recordingID, let recording = library.recording(id: id) {
                library.focus(on: id)
                if recording.transcriptStatus != .done {
                    library.transcribe(recording, summarizeAfter: true)
                } else if recording.summaryLong == nil {
                    library.summarize(recording)
                }
            }
            leave()
        }
    }

    private func leave() {
        TrialOffer.markDismissed(afterTheEnd: hasEnded)
        dismiss()
    }
}

private struct Benefit<Extra: View>: View {
    let symbol: String
    let text: LocalizedStringResource
    @ViewBuilder let extra: Extra

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(Palette.accent)
                .frame(width: 30, height: 30)
                .background(Palette.accentTint, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                    .font(.system(size: 13))
                    .fixedSize(horizontal: false, vertical: true)
                extra
            }
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        }
    }
}

extension Benefit where Extra == EmptyView {
    init(symbol: String, text: LocalizedStringResource) {
        self.init(symbol: symbol, text: text) { EmptyView() }
    }
}

struct TrialPromptSheet: ViewModifier {
    @ObservedObject var library: LibraryStore
    @ObservedObject var navigation: AppNavigation

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { library.trialPrompt != nil && !navigation.offeringLanguage },
                                           set: { if !$0 { library.trialPrompt = nil } })) {
            TrialPromptView(library: library, prompt: library.trialPrompt ?? TrialPrompt())
        }
    }
}
