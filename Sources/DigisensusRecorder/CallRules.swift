import Foundation

enum RecordingChoice: String, Codable {
    case record, never
}

enum NewAppPolicy: String, CaseIterable, Identifiable {
    case ask, record, ignore
    var id: String { rawValue }
}

struct AppRule: Codable, Equatable, Identifiable {
    let key: String
    var name: String
    var bundleID: String?
    var lastUsed: Date?
    var choice: RecordingChoice

    var id: String { key }
}

@MainActor
final class CallRules: ObservableObject {
    private static let rulesKey = "appRules"
    private static let newAppsKey = "newAppPolicy"

    private let defaults: UserDefaults
    @Published private(set) var saved: [AppRule] {
        didSet { defaults.set(try? JSONEncoder().encode(saved), forKey: Self.rulesKey) }
    }
    @Published var newApps: NewAppPolicy {
        didSet { defaults.set(newApps.rawValue, forKey: Self.newAppsKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        saved = defaults.data(forKey: Self.rulesKey).flatMap { try? JSONDecoder().decode([AppRule].self, from: $0) } ?? []
        newApps = defaults.string(forKey: Self.newAppsKey).flatMap(NewAppPolicy.init) ?? .ask
    }

    func choice(for call: DetectedCall) -> RecordingChoice? {
        if let rule = saved.first(where: { $0.key == call.key }) { return rule.choice }
        if let usual = call.usual { return usual }
        switch newApps {
        case .ask: return nil
        case .record: return .record
        case .ignore: return .never
        }
    }

    func continuation(of current: DetectedCall, among calls: [DetectedCall]) -> DetectedCall? {
        guard let found = calls.first(where: { $0.source == current.source }) else { return nil }
        guard found.key != current.key, found.usual == .record else { return current }
        return choice(for: found) == .record ? found : nil
    }

    func noteUse(of call: DetectedCall, at date: Date = Date()) {
        var rule = call.rule(choice(for: call) ?? .never)
        rule.lastUsed = date
        save(rule)
    }

    func set(_ choice: RecordingChoice, for rule: AppRule) {
        var rule = saved.first { $0.key == rule.key } ?? rule
        rule.choice = choice
        save(rule)
    }

    func listed(with installed: [AppRule]) -> [AppRule] {
        let unused = installed.filter { app in !saved.contains { $0.key == app.key } }
        return (saved + unused).sorted {
            let (first, second) = ($0.lastUsed ?? .distantPast, $1.lastUsed ?? .distantPast)
            return first == second ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : first > second
        }
    }

    private func save(_ rule: AppRule) {
        if let index = saved.firstIndex(where: { $0.key == rule.key }) {
            saved[index] = rule
        } else {
            saved.append(rule)
        }
    }
}
