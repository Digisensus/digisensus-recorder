import AppKit
import SwiftUI

struct SubmissionSettingsPane: View {
    @ObservedObject var library: LibraryStore
    @StateObject private var editor = PlainTextEditor.Inserter()
    @State private var typedEndpoint: String?
    @FocusState private var editingEndpoint: Bool

    private static var controlWidth: CGFloat { 400 }

    var body: some View {
        let settings = library.submission
        let isValid = SubmissionPayload.object(from: settings.payload) != nil
        Form {
            Section {
                Toggle(isOn: afterEndpoint(\.isEnabled)) {
                    Text("Submit calls to your endpoint")
                    Text("Adds a Submit button to every call.")
                }
                if settings.isEnabled {
                    Toggle(isOn: afterEndpoint(\.submitsNewCalls)) {
                        Text("Submit new calls automatically")
                        Text("Sends the audio of every new recording to your endpoint when the call ends. Telling others is up to you.")
                    }
                    .disabled(!settings.moved(to: endpoint).isReady && !settings.submitsNewCalls)
                }
            }

            if settings.isEnabled { details(settings, isValid: isValid) }
        }
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
        .onChange(of: editingEndpoint) { _, editing in if !editing { commitEndpoint() } }
        .onDisappear(perform: commitEndpoint)
    }

    private var endpoint: String { typedEndpoint ?? library.submission.endpoint }

    private func commitEndpoint() {
        guard let typed = typedEndpoint else { return }
        typedEndpoint = nil
        if typed != library.submission.endpoint { library.submission = library.submission.moved(to: typed) }
    }

    private func afterEndpoint(_ setting: WritableKeyPath<SubmissionSettings, Bool>) -> Binding<Bool> {
        Binding(get: { library.submission[keyPath: setting] }, set: { isOn in
            commitEndpoint()
            library.submission[keyPath: setting] = isOn
        })
    }

    @ViewBuilder private func details(_ settings: SubmissionSettings, isValid: Bool) -> some View {
        Section("Endpoint") {
            field("Address", detail: nil) {
                TextField("Address", text: Binding(get: { endpoint }, set: { typedEndpoint = $0 }),
                          prompt: Text(verbatim: "https://example.com/api/v1/conversations"))
                    .focused($editingEndpoint)
                    .onSubmit(commitEndpoint)
            }
            field("Bearer token", detail: "Optional. Cleared when the address changes to another server.") {
                SecureField("Bearer token", text: $library.submission.token)
            }
            if URL.sendsInTheClear(settings.token, to: endpoint) {
                Label("Warning: this address is http, so the API key travels unencrypted.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Palette.recordInk)
            }
        }

        Section {
            PlainTextEditor(text: $library.submission.payload, inserter: editor)
                .frame(height: 200)
                .accessibilityLabel("JSON data")
            HStack(spacing: 10) {
                Button("Insert Call Time") { editor.insert(SubmissionPayload.callTimestamp) }
                Button("Insert App Name") { editor.insert(SubmissionPayload.appName) }
                Spacer()
                if !isValid {
                    Label("This isn't a valid JSON object.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.recordInk)
                }
            }
        } header: {
            Text("JSON data")
        } footer: {
            Text("Sent with every call. Put the call time and the app's name where your endpoint expects them.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }

        Section("Format") {
            Picker("Send the data as", selection: $library.submission.sendsWholeJSON) {
                Text("A form field for each key").tag(false)
                Text("One field with the whole JSON").tag(true)
            }
            if settings.sendsWholeJSON {
                field("Name of the JSON field", detail: nil) {
                    TextField("Name of the JSON field", text: $library.submission.jsonField)
                }
            }
            field("Name of the audio field", detail: nil) {
                TextField("Name of the audio field", text: $library.submission.fileField)
            }
            field("Largest file, MB", detail: "Longer calls are sent as a smaller copy. The recording itself doesn't change.") {
                TextField("Largest file, MB", value: Binding(
                    get: { settings.largestMegabytes },
                    set: { library.submission.largestMegabytes = min(max($0, 1), 2000) }), format: .number.grouping(.never))
            }
        }
    }

    private func field(_ title: LocalizedStringKey, detail: LocalizedStringKey?, @ViewBuilder control: () -> some View) -> some View {
        LabeledContent {
            control()
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .frame(width: Self.controlWidth)
        } label: {
            Text(title)
            if let detail { Text(detail) }
        }
    }
}

struct SubmissionLine: View {
    @ObservedObject var library: LibraryStore
    let recording: Recording

    var body: some View {
        if library.submission.isOn {
            HStack(spacing: 8) {
                switch recording.submissionStatus {
                case .none:
                    EmptyView()
                case .pending:
                    ProgressView().controlSize(.small)
                    Text("Submitting…").foregroundStyle(Palette.secondary)
                case .done:
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.good)
                    Text("Submitted \((recording.submittedAt ?? recording.startedAt).formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(Palette.secondary)
                case .failed:
                    Label(recording.submissionError ?? "", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.recordInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if recording.submissionStatus == .none || recording.submissionStatus == .failed {
                    Button(recording.submissionStatus == .failed ? "Submit Again" : "Submit") { library.submit(recording) }
                        .controlSize(.small)
                        .disabled(!library.canSubmit(recording))
                }
            }
            .font(.system(size: 12))
        }
    }
}

struct PlainTextEditor: NSViewRepresentable {
    @MainActor
    final class Inserter: ObservableObject {
        fileprivate weak var view: NSTextView?

        func insert(_ text: String) {
            guard let view else { return }
            view.insertText(text, replacementRange: view.selectedRange())
            view.window?.makeFirstResponder(view)
        }
    }

    @Binding var text: String
    let inserter: Inserter

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.delegate = context.coordinator
        view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.baseWritingDirection = .leftToRight
        view.setAccessibilityLabel(String(localized: "JSON data"))
        view.string = text
        inserter.view = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        if let view = scroll.documentView as? NSTextView, view.string != text { view.string = text }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { text.wrappedValue = view.string }
        }
    }
}
