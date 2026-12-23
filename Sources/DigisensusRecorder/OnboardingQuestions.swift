import SwiftUI

enum Question: Hashable {
    case autoRecord, openAtLogin, statistics

    var symbol: String {
        switch self {
        case .autoRecord: "phone.badge.waveform"
        case .openAtLogin: "power"
        case .statistics: "chart.bar"
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .autoRecord: "Record your calls automatically?"
        case .openAtLogin: "Start automatically with your Mac?"
        case .statistics: "Share anonymous statistics?"
        }
    }

    var reasons: [(symbol: String, text: LocalizedStringResource)] {
        switch self {
        case .autoRecord:
            [("checkmark.bubble", "Never miss an important conversation because you forgot to press Record. Recording starts with the call and stops when you hang up."),
             ("bell.badge", "You always know: a banner with a Stop button tells you when recording starts, and a red dot stays in the menu bar."),
             ("checklist", "You decide which apps: known call apps are recorded, any other app is asked about once, and “Never record” is one click."),
             ("person.2", "Telling others they're being recorded is up to you.")]
        case .openAtLogin:
            [("sunrise", "Ready before your first call of the day, with nothing to open or remember."),
             ("menubar.rectangle", "Starts quietly in the menu bar."),
             ("record.circle", "Starting is not recording: nothing is recorded until a call you chose to record, or until you press Record.")]
        case .statistics:
            [("laptopcomputer", "Helps us test on the Macs and in the languages people really use, so the app works better on yours."),
             ("arrow.up.circle", UsageStatistics.sent),
             ("lock.shield", UsageStatistics.neverSent)]
        }
    }

    var yes: LocalizedStringResource {
        switch self {
        case .autoRecord: "Yes, record my calls"
        case .openAtLogin: "Yes, start with my Mac"
        case .statistics: "Yes, share"
        }
    }

    var no: LocalizedStringResource {
        switch self {
        case .autoRecord: "No, I'll press Record myself"
        case .openAtLogin: "No, I'll open it myself"
        case .statistics: "No, don't share"
        }
    }
}

struct QuestionStep: View {
    let question: Question
    let answer: Bool?
    let choose: (Bool) -> Void

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 14) {
                Image(systemName: question.symbol)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Palette.accent)
                    .frame(height: 40)
                Text(question.title)
                    .font(.system(size: 28, weight: .bold)).tracking(-0.5)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(question.reasons, id: \.symbol) { reason in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: reason.symbol)
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.accent)
                            .frame(width: 22)
                        Text(reason.text)
                            .font(.system(size: 14))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    button(question.yes, answers: true)
                    button(question.no, answers: false)
                }
                Text("You can change this any time in Settings.")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.tertiary)
            }
        }
        .frame(width: 620)
    }

    private func button(_ title: LocalizedStringResource, answers yes: Bool) -> some View {
        Button { choose(yes) } label: {
            Text(title).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
        .buttonStyle(StrongButtonStyle(fill: Palette.card, ink: Palette.ink, height: 48))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(answer == yes ? Palette.accent : Palette.strong, lineWidth: answer == yes ? 2 : 1))
        .accessibilityAddTraits(answer == yes ? .isSelected : [])
    }
}
