import AppKit
import SwiftUI

struct NeverRecordButton: View {
    @ObservedObject var model: RecorderModel

    var body: some View {
        if model.isRecording, model.autoStarted, let call = model.currentCall {
            Button("Never record \(call.ruleName)") { model.neverRecordCurrentCall(discarding: false) }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .disabled(model.isBusy)
        }
    }
}

struct AppRulesSection: View {
    @ObservedObject var rules: CallRules
    @ObservedObject var permissions: Permissions
    @State private var installed: [AppRule] = []

    var body: some View {
        Section("Apps and websites") {
            Picker(selection: $rules.newApps) {
                Text("Ask").tag(NewAppPolicy.ask)
                Text("Record").tag(NewAppPolicy.record)
                Text("Don't record").tag(NewAppPolicy.ignore)
            } label: {
                Text("New apps and websites")
                Text("The first time one that isn't a known call app uses the microphone.")
            }
            if !permissions.meetingNames {
                LabeledContent {
                    Button("Set Up \(Permissions.Kind.meetingNames.name)…") { permissions.request(.meetingNames) }
                } label: {
                    Text("Tell websites apart")
                    Text("Without this, a browser has one rule for every website.")
                }
            }
            ForEach(rules.listed(with: installed)) { rule in
                Picker(selection: Binding(get: { rule.choice }, set: { rules.set($0, for: rule) })) {
                    Text("Record").tag(RecordingChoice.record)
                    Text("Don't record").tag(RecordingChoice.never)
                } label: {
                    Label {
                        Text(verbatim: rule.name)
                        detail(of: rule)
                    } icon: {
                        icon(of: rule).frame(width: 20, height: 20)
                    }
                }
            }
        }
        .onAppear { installed = CallDetector.installedApps() }
    }

    @ViewBuilder private func detail(of rule: AppRule) -> some View {
        if CallDetector.isBrowser(rule.key) {
            Text("When the website isn't known")
        } else if let lastUsed = rule.lastUsed {
            Text("Last used \(lastUsed.formatted(date: .abbreviated, time: .omitted))")
        } else {
            Text("Not used yet")
        }
    }

    @ViewBuilder private func icon(of rule: AppRule) -> some View {
        if rule.key.hasPrefix(WebSite.keyPrefix) {
            Image(systemName: "globe")
        } else if let id = rule.bundleID, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable()
        } else {
            Image(systemName: rule.key == DetectedCall.phoneKey ? "phone.fill" : "app")
        }
    }
}
