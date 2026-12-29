import SwiftUI

@MainActor
final class RecordingDraft: ObservableObject {
    var shownTitle: String
    @Published var title: String
    @Published var notes: String
    @Published var segments: [TranscriptSegment] = []
    @Published var agreements: [Agreement] = []
    @Published var addingTag = false
    @Published var newTag = ""
    private var pendingSave: Task<Void, Never>?
    private var pendingAction: (() -> Void)?
    nonisolated(unsafe) private var quitObserver: NSObjectProtocol?

    init(_ recording: Recording) {
        shownTitle = recording.heading
        title = recording.heading
        notes = recording.notes ?? ""
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
    }

    deinit {
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
    }

    func saveSoon(_ save: @escaping () -> Void) {
        pendingSave?.cancel()
        pendingAction = save
        pendingSave = Task {
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { saveNow() }
        }
    }

    func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        let action = pendingAction
        pendingAction = nil
        action?()
    }
}

struct CallDetail: View {
    @ObservedObject var library: LibraryStore
    let recording: Recording
    @ObservedObject var navigation: AppNavigation
    @StateObject private var draft: RecordingDraft
    @StateObject private var player = PlayerModel()

    init(library: LibraryStore, recording: Recording, navigation: AppNavigation) {
        self.library = library
        self.recording = recording
        self.navigation = navigation
        _draft = StateObject(wrappedValue: RecordingDraft(recording))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if isProcessing {
                processingNotice
            } else {
                PlayerView(player: player)
            }
            Picker("Show", selection: $navigation.detailTab) {
                ForEach(AppNavigation.DetailTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 32)
        .padding(.top, 8)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            draft.segments = library.segments(of: recording)
            loadAgreements()
            if !isProcessing { player.load(library.url(for: recording)) }
        }
        .onChange(of: isProcessing) { _, processing in
            if !processing { player.load(library.url(for: recording)) }
        }
        .onDisappear {
            save()
            player.unload()
        }
        .onChange(of: library.transcriptRevision) {
            draft.segments = library.segments(of: recording)
            loadAgreements()
        }
        .onChange(of: library.agreementRevision) { loadAgreements() }
        .onChange(of: recording.heading) { _, heading in
            if draft.title == draft.shownTitle {
                draft.title = heading
                draft.shownTitle = heading
            }
        }
        .onChange(of: draft.notes) { draft.saveSoon(save) }
        .onChange(of: draft.title) { draft.saveSoon(save) }
    }

    private func play(from time: Double) {
        player.seek(to: time)
        if !player.isPlaying { player.togglePlayback() }
    }

    private func loadAgreements() {
        draft.agreements = library.agreements(of: recording)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text(recording.heading == recording.channelName ? "" : recording.channelName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { library.reveal(recording) } label: {
                    Image(systemName: "folder").frame(width: 36, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show in Finder")
                .help("Show in Finder")
                Menu {
                    RecordingMenu(library: library, recording: recording)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 36, height: 32).contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More actions")
                .help("More actions")
            }
            .font(.system(size: 16))
            .foregroundStyle(Palette.secondary)
            TextField("Name", text: $draft.title, prompt: Text(recording.summaryTopic ?? recording.channelName))
                .textFieldStyle(.plain)
                .font(.system(size: 26, weight: .bold))
                .onSubmit(save)
                .accessibilityLabel("Call name")
            FlowLayout(spacing: 8) {
                Text(DayText.title(recording.startedAt) + ", " + recording.startedAt.formatted(date: .omitted, time: .shortened))
                Text(verbatim: "·")
                Text(recording.durationShort)
                ForEach(recording.tags, id: \.self) { tag in
                    TagChip(tag: tag, size: 12)
                        .contextMenu {
                            Button("Remove “\(tag)”") { library.removeTag(tag, from: recording) }
                            Button("Show Calls Tagged “\(tag)”") {
                                library.tagFilter = [tag]
                                library.showAll()
                            }
                        }
                }
                Button {
                    draft.newTag = ""
                    draft.addingTag = true
                } label: {
                    Text("+ Tag")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .overlay(Capsule().strokeBorder(Palette.tertiary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add tag")
                .popover(isPresented: $draft.addingTag, arrowEdge: .bottom) {
                    AddTagPopover(library: library, recording: recording, draft: draft)
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(Palette.secondary)
            SubmissionLine(library: library, recording: recording)
        }
    }

    @ViewBuilder private var tabContent: some View {
        let state = CallState(recording, in: library)
        switch navigation.detailTab {
        case .summary:
            ScrollView {
                if case .summarized = state, let summary = recording.summaryLong {
                    VStack(spacing: 16) {
                        SummaryCard(summary: summary, points: recording.summaryPoints ?? [],
                                    error: error(for: \.summaryErrors),
                                    redo: library.aiService == .off ? nil : { library.summarize(recording) })
                        if let decisions = recording.summaryDecisions {
                            DecisionsCard(decisions: decisions, play: play(from:))
                        }
                        if let actions = recording.summaryActions {
                            ActionsCard(actions: actions, notice: recording.id.flatMap { library.taskExportNotices[$0] },
                                        setDone: { library.setAction(at: $0, done: $1, of: recording) },
                                        send: { library.send($0, from: recording, to: $1) }, play: play(from:))
                        }
                        if !draft.agreements.isEmpty {
                            AgreementsCard(library: library, recording: recording, agreements: draft.agreements, play: play(from:))
                        }
                    }
                } else {
                    progressOrOffer(state)
                }
            }
        case .transcript:
            if draft.segments.isEmpty {
                ScrollView { progressOrOffer(state) }
            } else {
                TranscriptView(segments: draft.segments, recording: recording, player: player, play: play(from:)) { number, name in
                    library.setSpeakerName(name, number: number, of: recording)
                }
            }
        case .notes:
            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.notes)
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("Notes")
                if draft.notes.isEmpty {
                    Text("Add your own notes about this call…")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.tertiary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .card(radius: 14)
        }
    }

    private var isProcessing: Bool { library.processing[recording.rowID] != nil }

    private var processingNotice: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text("Processing the recording… playback and transcription are available in a moment.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .frame(height: 52)
        .card()
    }

    @ViewBuilder private func progressOrOffer(_ state: CallState) -> some View {
        switch state {
        case .processing:
            EmptyView()
        case .transcribing, .summarizing:
            VStack(alignment: .leading, spacing: 10) {
                Text(state.isTranscribing ? "Transcribing…" : "Summarizing…")
                    .font(.system(size: 14, weight: .semibold))
                ProgressView().progressViewStyle(.linear).tint(Palette.accent)
                Text(state.isTranscribing
                     ? "The transcript, summary and tags appear here in a few minutes; a long call takes longer. You can keep working or quit: the app picks the result up when it is back."
                     : "The summary and tags appear here in a moment.")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: 14)
        default:
            let hasTranscript = recording.transcriptStatus == .done
            let offersFree = !hasTranscript && library.offersFreeTranscript
            let isOff = library.aiService == .off && !offersFree
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 16) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 18))
                        .foregroundStyle(Palette.accent)
                        .frame(width: 40, height: 40)
                        .background(Palette.accentTint, in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isOff ? "Transcripts are off" : hasTranscript ? "No summary yet" : "Not transcribed yet")
                            .font(.system(size: 14, weight: .semibold))
                        Text(isOff ? "Choose a service to get transcripts, summaries and tags."
                             : "Get a transcript showing who said what, a short summary and tags.")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(offersFree ? "Transcribe Free" : isOff ? "Set Up…" : hasTranscript ? "Summarize" : "Transcribe & Summarize") {
                        if offersFree {
                            library.trialPrompt = TrialPrompt(recordingID: recording.id)
                        } else if isOff {
                            navigation.openSettings(.ai)
                        } else if hasTranscript {
                            library.summarize(recording)
                        } else {
                            library.transcribe(recording, summarizeAfter: true)
                        }
                    }
                    .buttonStyle(StrongButtonStyle(fill: Palette.accent, ink: .white, height: 36))
                }
                if let error = error(for: \.transcriptionErrors) ?? error(for: \.summaryErrors) {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.recordInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(24)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
    }

    private func error(for errors: KeyPath<LibraryStore, [Int64: String]>) -> String? {
        recording.id.flatMap { library[keyPath: errors][$0] }
    }

    private func save() {
        guard let current = library.recordings.first(where: { $0.id == recording.id }) else { return }
        var updated = current
        let typed = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed != draft.shownTitle {
            updated.title = typed.isEmpty || typed == (current.summaryTopic ?? current.channelName) ? nil : typed
            draft.shownTitle = typed.isEmpty ? current.heading : typed
        }
        updated.notes = draft.notes.isEmpty ? nil : draft.notes
        if updated != current { library.save(updated) }
    }
}

extension CallState {
    var isTranscribing: Bool {
        if case .transcribing = self { return true }
        return false
    }
}

private struct SummaryCard: View {
    let summary: String
    let points: [String]
    let error: String?
    let redo: (() -> Void)?

    var body: some View {
        SummarySection(symbol: "sparkles", title: "Summary") {
            if let redo {
                Button("Redo", action: redo)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.you)
                    .help("Summarize this call again")
            }
        } content: {
            Text(summary)
                .font(.system(size: 14))
                .lineSpacing(4)
                .foregroundStyle(Palette.ink.opacity(0.85))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if !points.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(points, id: \.self) { point in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(verbatim: "•")
                            Text(point).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .font(.system(size: 14))
                .foregroundStyle(Palette.ink.opacity(0.85))
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.recordInk)
            }
        }
    }
}

private struct TranscriptView: View {
    let segments: [TranscriptSegment]
    let recording: Recording
    let player: PlayerModel
    let play: (TimeInterval) -> Void
    let name: (Int, String) -> Void
    @State private var naming: Int64?
    @State private var query = ""
    @State private var matches: [TranscriptMatch] = []
    @State private var current = 0
    @State private var spoken: Int?
    @State private var isPlaying = false
    @State private var following = true
    @FocusState private var searchFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 10) {
                searchBar(proxy)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(segments.indices, id: \.self) { index in
                            row(index).id(index)
                        }
                    }
                }
                .onScrollPhaseChange { _, phase in
                    if isPlaying, phase.isScrolling, phase != .animating { following = false }
                }
                .overlay(alignment: .bottom) {
                    if isPlaying, !following, spoken != nil { followButton(proxy) }
                }
            }
            .onReceive(player.$currentTime) { time in
                let line = time > 0 || player.isPlaying ? TranscriptSearch.spokenSegment(at: time, in: segments) : nil
                guard line != spoken else { return }
                spoken = line
                if following, isPlaying { scroll(proxy, to: line, anchor: .top) }
            }
            .onReceive(player.$isPlaying) { playing in
                guard playing != isPlaying else { return }
                isPlaying = playing
                if playing {
                    following = true
                    scroll(proxy, to: spoken, anchor: .top)
                }
            }
            .onChange(of: query) {
                findMatches()
                if !matches.isEmpty { reveal(proxy) }
            }
            .onChange(of: segments) { findMatches() }
        }
    }

    private func row(_ index: Int) -> some View {
        let segment = segments[index]
        let isSpoken = index == spoken
        return HStack(alignment: .top, spacing: 14) {
            Button { start(at: segment.startTime) } label: {
                Text(RecorderModel.clock(segment.startTime))
                    .font(.system(size: 12, weight: isSpoken ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSpoken ? Palette.accent : Palette.tertiary)
                    .frame(width: 42, alignment: .leading)
                    .padding(.top, 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .help("Play from here")
            .accessibilityHint("Play from here")
            VStack(alignment: .leading, spacing: 3) {
                speakerLabel(segment)
                Text(highlighted(index))
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSpoken ? Palette.accentTint : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { start(at: segment.startTime) }
        .help("Double-click to play from here")
    }

    private func highlighted(_ index: Int) -> AttributedString {
        let text = segments[index].text
        var attributed = AttributedString(text)
        for (number, match) in matches.enumerated() where match.segment == index {
            guard let range = Range(match.range, in: attributed) else { continue }
            attributed[range].backgroundColor = number == current ? Palette.currentMatch : Palette.match
        }
        return attributed
    }

    private func searchBar(_ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            Button { searchFocused = true } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.tertiary)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f")
            .accessibilityHidden(true)
            TextField("Search transcript", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($searchFocused)
                .onSubmit { step(1, proxy) }
                .onExitCommand { query = "" }
                .accessibilityLabel("Search transcript")
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(matches.isEmpty ? String(localized: "No matches") : String(localized: "\(current + 1) of \(matches.count)"))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(Palette.tertiary)
                Button { step(-1, proxy) } label: {
                    Image(systemName: "chevron.up").frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .help("Previous match")
                .accessibilityLabel("Previous match")
                Button { step(1, proxy) } label: {
                    Image(systemName: "chevron.down").frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .keyboardShortcut("g")
                .help("Next match")
                .accessibilityLabel("Next match")
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .accessibilityLabel("Clear search")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Palette.tertiary)
        .padding(.horizontal, 10)
        .frame(height: 34)
        .card(radius: 8)
    }

    private func followButton(_ proxy: ScrollViewProxy) -> some View {
        Button {
            following = true
            scroll(proxy, to: spoken, anchor: .top)
        } label: {
            Label("Follow playback", systemImage: "text.line.first.and.arrowtriangle.forward")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.onStrong)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(Palette.strong, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.bottom, 12)
    }

    private func start(at time: TimeInterval) {
        following = true
        play(time)
    }

    private func findMatches() {
        matches = TranscriptSearch.matches(of: query, in: segments)
        current = matches.firstIndex { $0.segment >= (spoken ?? 0) } ?? 0
    }

    private func step(_ offset: Int, _ proxy: ScrollViewProxy) {
        guard !matches.isEmpty else { return }
        current = (current + offset + matches.count) % matches.count
        reveal(proxy)
    }

    private func reveal(_ proxy: ScrollViewProxy) {
        following = false
        scroll(proxy, to: matches[current].segment, anchor: .center)
    }

    private func scroll(_ proxy: ScrollViewProxy, to line: Int?, anchor: UnitPoint) {
        guard let line else { return }
        withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(line, anchor: anchor) }
    }

    @ViewBuilder private func speakerLabel(_ segment: TranscriptSegment) -> some View {
        let label = Text(segment.channel == .me ? String(localized: "You")
                         : recording.speakerLabel(segment, localized: true) ?? String(localized: "Them"))
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(segment.channel == .me ? Palette.you : Palette.them)
        if let speaker = recording.speaker(of: segment) {
            Button { naming = segment.id } label: {
                HStack(spacing: 4) {
                    label
                    Image(systemName: "pencil")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Name this speaker")
            .accessibilityHint("Name this speaker")
            .popover(isPresented: Binding(get: { naming == segment.id && segment.id != nil },
                                          set: { if !$0 { naming = nil } }), arrowEdge: .bottom) {
                SpeakerNamePopover(speaker: speaker) { typed in
                    name(speaker.number, typed)
                    naming = nil
                } cancel: {
                    naming = nil
                }
            }
        } else {
            label
        }
    }
}

private struct SpeakerNamePopover: View {
    let speaker: Speaker
    let save: (String) -> Void
    let cancel: () -> Void
    @State private var typed: String

    init(speaker: Speaker, save: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        self.speaker = speaker
        self.save = save
        self.cancel = cancel
        _typed = State(initialValue: speaker.name ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Who is speaking?")
                .font(.system(size: 13, weight: .semibold))
            TextField("Speaker’s name", text: $typed, prompt: Text("Speaker \(speaker.number + 1)"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { save(typed) }
            Text("The name replaces the label wherever this person speaks in this call.")
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save(typed) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 280)
    }
}

private struct AddTagPopover: View {
    @ObservedObject var library: LibraryStore
    let recording: Recording
    @ObservedObject var draft: RecordingDraft

    private var suggestions: [String] {
        let typed = draft.newTag.trimmingCharacters(in: .whitespaces)
        return library.allTags
            .filter { !recording.tags.contains($0) && (typed.isEmpty || $0.localizedCaseInsensitiveContains(typed)) }
            .prefix(8)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Tag", text: $draft.newTag, prompt: Text("New or existing tag"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { add(draft.newTag) }
            if !suggestions.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(suggestions, id: \.self) { tag in
                        Button { add(tag) } label: { TagChip(tag: tag, size: 12) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 260)
    }

    private func add(_ tag: String) {
        library.addTag(tag, to: recording)
        draft.addingTag = false
    }
}

struct LiveRecordingView: View {
    @ObservedObject var model: RecorderModel
    @ObservedObject var library: LibraryStore

    private var footnote: LocalizedStringResource {
        switch library.aiService {
        case .off: return "Audio only. Turn on transcripts in Settings › Transcription & AI."
        case _ where library.autoProcess && library.transcribesNewCallsByItself:
            return "Transcript, summary and tags are added automatically after you stop."
        default: return "Transcribe it from the call once you stop."
        }
    }

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    PulsingDot(color: Palette.record)
                    Text(model.autoStarted ? "Recording · started automatically" : "Recording · started by hand")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.recordInk)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Palette.recordTint, in: Capsule())
                Text(RecorderModel.clock(model.elapsed))
                    .font(.system(size: 64, weight: .light))
                    .monospacedDigit()
                Text(model.autoStarted
                     ? "\(Recording.channelName(for: model.currentCall?.label)) · stops by itself when the call ends"
                     : "Press Stop or ⌘R when you're done")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
                NeverRecordButton(model: model)
                if let message = model.message {
                    Text(message).font(.system(size: 12)).foregroundStyle(Palette.recordInk)
                }
            }

            VStack(spacing: 14) {
                side("You", detail: model.micName, ink: Palette.you, wave: Palette.youWave, levels: model.micHistory)
                Divider()
                side("Them", detail: model.sourceName, ink: Palette.them, wave: Palette.themWave, levels: model.appHistory)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .card(radius: 14)

            VStack(alignment: .leading, spacing: 8) {
                Text("Notes").font(.system(size: 15, weight: .bold))
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $model.liveNotes)
                        .font(.system(size: 14))
                        .scrollContentBackground(.hidden)
                        .accessibilityLabel("Notes")
                    if model.liveNotes.isEmpty {
                        Text("Jot down anything while you talk. Notes are saved with the recording.")
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.tertiary)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .frame(maxHeight: .infinity)
            .card(radius: 14)

            Label(footnote, systemImage: "sparkle")
                .font(.system(size: 13))
                .foregroundStyle(Palette.tertiary)
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 40)
        .padding(.top, 40)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func side(_ name: String, detail: String, ink: Color, wave: Color, levels: [Float]) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 12, weight: .bold)).foregroundStyle(ink)
                Text(detail).font(.system(size: 12)).foregroundStyle(Palette.tertiary).lineLimit(1)
            }
            .frame(width: 150, alignment: .leading)
            LevelBars(levels: levels, color: wave, maxHeight: 34)
                .frame(height: 36)
        }
    }
}
