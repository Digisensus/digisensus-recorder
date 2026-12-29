import Foundation

struct SubmissionSettings: Equatable {
    static let example = """
    {
      "company_id": "",
      "account_id": "",
      "channel": "call",
      "conversation_timestamp": "{{call_timestamp}}",
      "metadata": {
        "app": "{{app_name}}"
      }
    }
    """

    var isEnabled = false
    var submitsNewCalls = false
    var endpoint = ""
    var token = ""
    var payload = SubmissionSettings.example
    var sendsWholeJSON = false
    var jsonField = "payload"
    var fileField = "audio_file"
    var largestMegabytes = 95

    var url: URL? { Self.url(from: endpoint) }

    static func url(from endpoint: String) -> URL? {
        guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false else { return nil }
        return url
    }

    var isReady: Bool {
        url != nil && SubmissionPayload.object(from: payload) != nil && !fileField.trimmingCharacters(in: .whitespaces).isEmpty
            && (!sendsWholeJSON || !jsonField.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var isOn: Bool { isEnabled && isReady }

    func moved(to endpoint: String) -> SubmissionSettings {
        var moved = self
        moved.endpoint = endpoint
        if let origin = Self.origin(of: url), origin != Self.origin(of: moved.url) {
            moved.token = ""
            moved.submitsNewCalls = false
        }
        return moved
    }

    private static func origin(of url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return nil }
        return "\(scheme)://\(host):\(url.port ?? (scheme == "https" ? 443 : 80))"
    }

    private static let tokenAccount = "submission-token"

    static func load(from defaults: UserDefaults = .standard) -> SubmissionSettings {
        var settings = SubmissionSettings()
        settings.isEnabled = defaults.bool(forKey: "submissionEnabled")
        settings.submitsNewCalls = defaults.bool(forKey: "submissionAuto")
        settings.endpoint = defaults.string(forKey: "submissionEndpoint") ?? settings.endpoint
        settings.token = Keychain.string(tokenAccount) ?? ""
        settings.payload = defaults.string(forKey: "submissionPayload") ?? settings.payload
        settings.sendsWholeJSON = defaults.bool(forKey: "submissionWholeJSON")
        settings.jsonField = defaults.string(forKey: "submissionJSONField") ?? settings.jsonField
        settings.fileField = defaults.string(forKey: "submissionFileField") ?? settings.fileField
        let megabytes = defaults.integer(forKey: "submissionLargestMB")
        if megabytes > 0 { settings.largestMegabytes = megabytes }
        return settings
    }

    func save(replacing old: SubmissionSettings, to defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: "submissionEnabled")
        defaults.set(submitsNewCalls, forKey: "submissionAuto")
        defaults.set(endpoint, forKey: "submissionEndpoint")
        defaults.set(payload, forKey: "submissionPayload")
        defaults.set(sendsWholeJSON, forKey: "submissionWholeJSON")
        defaults.set(jsonField, forKey: "submissionJSONField")
        defaults.set(fileField, forKey: "submissionFileField")
        defaults.set(largestMegabytes, forKey: "submissionLargestMB")
        if token != old.token { Keychain.set(token, for: Self.tokenAccount) }
    }
}

enum SubmissionPayload {
    static let callTimestamp = "{{call_timestamp}}"
    static let appName = "{{app_name}}"

    static func object(from text: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }

    static func values(for recording: Recording, timeZone: TimeZone = .current) -> [String: String] {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        return [callTimestamp: formatter.string(from: recording.startedAt),
                appName: recording.sourceLabel ?? recording.sourceBundleID ?? ""]
    }

    static func filled(_ object: [String: Any], with values: [String: String]) -> [String: Any] {
        object.compactMapValues { filled($0, with: values) }
    }

    private static func filled(_ value: Any, with values: [String: String]) -> Any? {
        switch value {
        case let object as [String: Any]: return filled(object, with: values) as [String: Any]
        case let list as [Any]: return list.compactMap { filled($0, with: values) }
        case let text as String:
            if values[text] == "" { return nil }
            return values.reduce(text) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
        default: return value
        }
    }

    static func fields(from object: [String: Any]) -> [(name: String, value: String)] {
        object.sorted { $0.key < $1.key }.flatMap { fields(named: $0.key, from: $0.value) }
    }

    private static func fields(named name: String, from value: Any) -> [(name: String, value: String)] {
        switch value {
        case let object as [String: Any]:
            return object.sorted { $0.key < $1.key }.flatMap { fields(named: "\(name)[\($0.key)]", from: $0.value) }
        case let list as [Any]:
            return list.enumerated().flatMap { fields(named: "\(name)[\($0.offset)]", from: $0.element) }
        case let text as String: return [(name, text)]
        case let number as NSNumber:
            let isFlag = CFGetTypeID(number) == CFBooleanGetTypeID()
            return [(name, isFlag ? (number.boolValue ? "true" : "false") : number.stringValue)]
        default: return []
        }
    }

    static func json(_ object: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }
}

enum SubmissionError: LocalizedError, Equatable {
    case notSetUp
    case refused(Int, String)
    case tooLarge(limit: Int)
    case interrupted

    var errorDescription: String? {
        switch self {
        case .notSetUp: return String(localized: "Set up the endpoint in Settings › Submit Calls first.")
        case .refused(let status, ""): return String(localized: "The endpoint answered \(status).")
        case .refused(let status, let detail): return String(localized: "The endpoint answered \(status): \(detail)")
        case .tooLarge(let limit):
            return String(localized: "This recording is too large to submit. The limit is \(limit / 1_000_000) MB.")
        case .interrupted: return String(localized: "Submitting was interrupted. Try again.")
        }
    }

    static func mayPass(_ error: Error) -> Bool {
        if case SubmissionError.refused(let status, _) = error { return status == 429 || status == 503 }
        guard let error = error as? URLError else { return false }
        return [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains(error.code)
    }
}

struct SubmissionClient {
    let settings: SubmissionSettings
    var session: URLSession = .app

    func submit(_ recording: Recording, file: URL, key: String) async throws {
        guard settings.isReady, let url = settings.url, let object = SubmissionPayload.object(from: settings.payload) else {
            throw SubmissionError.notSetUp
        }
        let payload = SubmissionPayload.filled(object, with: SubmissionPayload.values(for: recording))
        let fields = settings.sendsWholeJSON ? [(settings.jsonField.trimmingCharacters(in: .whitespaces), try SubmissionPayload.json(payload))]
            : SubmissionPayload.fields(from: payload)

        let copy: URL?
        do {
            copy = try UploadCopy.thatFits(settings.largestMegabytes * 1_000_000, of: file)
        } catch let error as UploadCopy.TooLarge {
            throw SubmissionError.tooLarge(limit: error.limit)
        }
        defer { if let copy { try? FileManager.default.removeItem(at: copy) } }

        let boundary = "digisensus-recorder-\(UUID().uuidString)"
        let body = FileManager.default.temporaryDirectory.appendingPathComponent("\(boundary).multipart")
        defer { try? FileManager.default.removeItem(at: body) }
        try Multipart.write(to: body, boundary: boundary, fields: fields,
                            fileField: settings.fileField.trimmingCharacters(in: .whitespaces),
                            fileName: recording.fileName, contentType: "audio/ogg", file: copy ?? file)

        var request = URLRequest(url: url, timeoutInterval: 3600)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(key, forHTTPHeaderField: "Idempotency-Key")
        let token = settings.token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let (data, response) = try await session.upload(for: request, fromFile: body)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else { throw SubmissionError.refused(status, Self.explanation(in: data)) }
    }

    static func explanation(in data: Data) -> String {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            let text = String(decoding: data.prefix(300), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.hasPrefix("<") ? "" : text
        }
        let error = (json["error"] as? [String: Any])?["message"] ?? json["error"]
        let details = (json["messages"] ?? json["errors"]).map(texts) ?? []
        let parts = [error as? String, json["message"] as? String].compactMap { $0 } + details
        return String(parts.filter { !$0.isEmpty }.joined(separator: " · ").prefix(300))
    }

    private static func texts(in value: Any) -> [String] {
        switch value {
        case let text as String: return [text]
        case let list as [Any]: return list.flatMap(texts)
        case let object as [String: Any]: return object.sorted { $0.key < $1.key }.flatMap { texts(in: $0.value) }
        default: return []
        }
    }
}
