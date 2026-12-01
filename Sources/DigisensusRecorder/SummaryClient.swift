import Foundation

struct SummarySettings: Equatable, AIServiceSettings {
    static let defaultServer = "http://localhost:9000/v1"

    var provider = AIProvider.digisensus
    var preset = AIPreset.local.id
    var server = SummarySettings.defaultServer
    var apiKey = ""
    var model = "qwen"
}

struct CallSummary: Equatable {
    var headline: String
    var summary: String
    var topic: String? = nil
    var decisions: [Decision] = []
    var actions: [ActionItem] = []
    var tags: [String] = []
    var agreements: [Agreement] = []
    var speakerNames: [String: String] = [:]
}

enum SummaryError: LocalizedError {
    case badServerURL
    case server(Int, String)
    case emptyAnswer
    case cutOff
    case declined
    case trialEnded(String)

    var errorDescription: String? {
        switch self {
        case .trialEnded(let detail): return detail
        case .badServerURL: return String(localized: "The summary server address isn't a valid URL.")
        case .server(let code, let detail) where AIProvider.explainsRefusal(status: code): return detail
        case .server(let code, let detail): return String(localized: "The summary server answered \(code): \(detail)")
        case .emptyAnswer: return String(localized: "The summary server returned no usable text.")
        case .cutOff: return String(localized: "The summary model stopped before finishing its answer.")
        case .declined: return String(localized: "The model declined to summarise this call.")
        }
    }
}

struct SummaryClient {
    let settings: SummarySettings
    var session: URLSession = .app

    private static let instructions = """
        You summarise recorded phone calls and meetings from their transcripts. The transcript labels \
        the person who made the recording as "Me" and the other side as "Them". When the other side \
        had several people and speech recognition told their voices apart, they are "Speaker 1", \
        "Speaker 2" and so on, and a name in place of a label is that person's known name. The \
        transcript comes from speech recognition, so expect misheard or duplicated words and read \
        through them.

        Answer with one JSON object and nothing else:
        {"topic": "...", "headline": "...", "summary": "...", "decisions": [], "actions": [], "tags": ["..."], \
        "agreements": [], "speakers": {}}
        - "topic": 2 to 5 words naming the subject, like a title, with no final period.
        - "headline": exactly one sentence, at most 20 words, saying what the call was about.
        - "summary": at most 3 sentences covering the topic and how the call ended.
        - "decisions": every decision reached in the call, most important first, as objects \
        {"text": "...", "comment": "...", "proposed_by": "them", "agreed_by": "both", "topic": "...", \
        "at": "m:ss"}. "text" states the decision in one sentence; "comment" adds the reason, condition \
        or open question around it in one short sentence, or is null; "proposed_by" is who suggested it \
        and "agreed_by" who accepted it: "you" for the person who recorded, "them" for the other side, \
        "both" for both, or null when the transcript does not show it; "topic" names the part of the \
        call it belongs to in 1 to 3 words; "at" is the timestamp where it was settled.
        - "actions": every task someone took on or was asked to do, in the order they came up, as \
        objects {"text": "...", "owner": "you", "due": "...", "due_date": "YYYY-MM-DD", "due_weekday": \
        "Friday", "topic": "...", "at": "m:ss"}. "text" starts with a verb; "owner" is "you" when the \
        person who recorded has to do it, "them" for the other side, "both" for both; "due" says by \
        when, as the call puts it, like "by Friday", or is null; "due_date" and "due_weekday" are that \
        day, worked out as for "agreements", or null when "due" names no day; "topic" and "at" as for \
        decisions, with the same topic names.
        A long call can have up to 15 decisions and 25 actions. Merge repeated ones and leave out \
        small talk. Use empty lists when there are none.
        - "tags": 1 to 3 short tags (one or two words, capitalised) that sort the call, such as \
        Work, Clients, Hiring or Personal.
        - "agreements": the meetings, calls, deadlines and reminders agreed in the call that fall on \
        a definite day, as objects {"title": "...", "kind": "meeting", "owner": "you", "date": \
        "YYYY-MM-DD", "weekday": "Wednesday", "time": "HH:MM", "duration_minutes": 30, "quote": "...", \
        "at": "m:ss"}. \
        "title" is a short calendar entry title naming who or what; "kind" is "meeting" for a call \
        or meeting with someone, "deadline" for something due by that day, "reminder" for anything \
        else to do then; "owner" is "you", "them" or "both", whoever has to act; "time" and \
        "duration_minutes" are null unless the call names them; "weekday" is the English name of that \
        day of the week, as the call names it; "quote" repeats the words that set it; "at" is the \
        timestamp of those words. Work the date out from the call date and the list \
        of days given below. Leave out anything without a definite day, like "sometime soon". Use \
        an empty list when there are none.
        - "speakers": the names of the people labelled "Them" or "Speaker N", as {"Speaker 1": "Anna"}, \
        only when the call makes a name clear, for example when they introduce themselves or someone \
        greets them by name. Leave out anyone whose name is not clear and never guess. Use {} when \
        there are none.
        Use only what the transcript says; if there is too little to summarise, say so in one short \
        sentence and leave the lists empty.
        """

    private static let transcriptCharacterLimit = 300_000

    func summarize(_ segments: [TranscriptSegment], knownTags: [String] = [], recordedAt: Date? = nil,
                   languageRule: String = SummaryLanguage.rule(for: SummaryLanguage.matchesCall),
                   label: (TranscriptSegment) -> String = { $0.channel == .me ? "Me" : "Them" }) async throws -> CallSummary {
        var transcript = segments.map { segment in
            let seconds = Int(segment.startTime)
            let speaker = label(segment)
            return String(format: "[%d:%02d] %@: %@", seconds / 60, seconds % 60, speaker, segment.text)
        }.joined(separator: "\n")
        if transcript.count > Self.transcriptCharacterLimit {
            transcript = String(transcript.prefix(Self.transcriptCharacterLimit)) + "\n[transcript cut off here]"
        }

        var instructions = Self.instructions + "\n" + languageRule
        if !knownTags.isEmpty {
            instructions += "\nTags already in use (reuse one when it fits): \(knownTags.prefix(40).joined(separator: ", "))."
        }
        if let recordedAt { instructions += "\n" + Self.callDateContext(recordedAt) }
        let attempts = api == .anthropic
            ? Self.messagesAttempts(model: settings.model, instructions: instructions, transcript: transcript)
            : chatCompletionAttempts(instructions: instructions, transcript: transcript)
        for (index, body) in attempts.enumerated() {
            let isLast = index == attempts.count - 1
            do {
                return try Self.parse(try await complete(body), recordedAt: recordedAt)
            } catch SummaryError.server(let code, _) where (code == 400 || code == 422) && !isLast {
                continue
            } catch SummaryError.cutOff where !isLast {
                continue
            }
        }
        throw SummaryError.emptyAnswer
    }

    private var api: AIPreset.API { settings.api(for: .summary) }

    private func chatCompletionAttempts(instructions: String, transcript: String) -> [[String: Any]] {
        let plain: [String: Any] = [
            "model": settings.model,
            "messages": [
                ["role": "system", "content": instructions],
                ["role": "user", "content": "Transcript:\n\(transcript)"],
            ],
        ]
        guard settings.provider != .digisensus else { return [plain] }
        let tuned = plain.merging(["temperature": 0.2, "max_tokens": 3000]) { $1 }
        var attempts = [tuned, plain]
        if sendsChatTemplateHints {
            attempts.insert(tuned.merging(["chat_template_kwargs": ["enable_thinking": false]]) { $1 }, at: 0)
        }
        return attempts
    }

    private static func messagesAttempts(model: String, instructions: String, transcript: String) -> [[String: Any]] {
        let plain: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": instructions,
            "messages": [["role": "user", "content": "Transcript:\n\(transcript)"]],
        ]
        return [plain.merging(["output_config": ["effort": "low"]]) { $1 }, plain]
    }

    private var sendsChatTemplateHints: Bool {
        settings.servicePreset(for: .summary).place != .cloud
    }

    func checkConnection() async -> String {
        await ConnectionCheck.run(settings, for: .summary, session: session)
    }

    private func complete(_ body: [String: Any]) async throws -> String {
        let path = api == .anthropic ? "v1/messages" : "v1/chat/completions"
        guard let url = URL.endpoint(path, on: settings.server) else { throw SummaryError.badServerURL }
        var request = URLRequest(url: url, timeoutInterval: 600)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.authorize(apiKey: settings.apiKey, provider: settings.provider, api: api)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200 else {
            let error = json?["error"] as? [String: Any]
            let detail = error?["message"] as? String ?? String(decoding: data.prefix(300), as: UTF8.self)
            if settings.provider.endsTrial(status: status, error: error) { throw SummaryError.trialEnded(detail) }
            AppVersion.noteRefusal(status: status)
            throw SummaryError.server(status, detail)
        }
        if Self.wasCutOff(json) { throw SummaryError.cutOff }
        let content = api == .anthropic ? try Self.messagesText(json) : Self.chatCompletionText(json)
        guard let content, !content.isEmpty else { throw SummaryError.emptyAnswer }
        return content
    }

    private static func wasCutOff(_ json: [String: Any]?) -> Bool {
        let choice = (json?["choices"] as? [[String: Any]])?.first
        return choice?["finish_reason"] as? String == "length" || json?["stop_reason"] as? String == "max_tokens"
    }

    private static func chatCompletionText(_ json: [String: Any]?) -> String? {
        let choices = json?["choices"] as? [[String: Any]]
        return (choices?.first?["message"] as? [String: Any])?["content"] as? String
    }

    private static func messagesText(_ json: [String: Any]?) throws -> String? {
        if json?["stop_reason"] as? String == "refusal" { throw SummaryError.declined }
        let blocks = json?["content"] as? [[String: Any]] ?? []
        return blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
    }

    static func callDateContext(_ recordedAt: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE yyyy-MM-dd 'at' HH:mm"
        let recorded = formatter.string(from: recordedAt)
        formatter.dateFormat = "EEE yyyy-MM-dd"
        let start = calendar.startOfDay(for: recordedAt)
        let days = (1...21).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.map(formatter.string)
        return "The call was recorded on \(recorded). The days after it: \(days.joined(separator: ", "))."
    }

    static func parse(_ answer: String, recordedAt: Date? = nil) throws -> CallSummary {
        var text = answer
        while let open = text.range(of: "<think>"), let close = text.range(of: "</think>", range: open.upperBound..<text.endIndex) {
            text.removeSubrange(open.lowerBound..<close.upperBound)
        }
        if let open = text.range(of: "<think>") { text.removeSubrange(open.lowerBound..<text.endIndex) }

        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
           let object = (try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8))) as? [String: Any] {
            let headline = clean(object["headline"] as? String ?? "")
            let summary = clean(object["summary"] as? String ?? "")
            if !headline.isEmpty || !summary.isEmpty {
                let topic = clean(object["topic"] as? String ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return CallSummary(headline: headline.isEmpty ? firstSentence(of: summary) : headline,
                                   summary: summary.isEmpty ? headline : summary,
                                   topic: topic.isEmpty ? nil : topic,
                                   decisions: decisions(object["decisions"]),
                                   actions: actions(object["actions"], recordedAt: recordedAt),
                                   tags: uniqueTags(strings(object["tags"])),
                                   agreements: agreements(object["agreements"], recordedAt: recordedAt),
                                   speakerNames: speakerNames(object["speakers"]))
            }
        }

        let prose = clean(text.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: ""))
        guard !prose.isEmpty else { throw SummaryError.emptyAnswer }
        guard !prose.hasPrefix("{") else { throw SummaryError.cutOff }
        return CallSummary(headline: firstSentence(of: prose), summary: prose)
    }

    private static func strings(_ value: Any?) -> [String] {
        ((value as? [Any]) ?? []).compactMap { $0 as? String }.map(clean).filter { !$0.isEmpty }
    }

    private static func objects(_ value: Any?) -> [[String: Any]] {
        ((value as? [Any]) ?? []).compactMap { $0 as? [String: Any] }
    }

    private static func trimmed(_ value: Any?, limit: Int) -> String? {
        let text = String(clean(value as? String ?? "").prefix(limit))
        return text.isEmpty ? nil : text
    }

    private static func speakerNames(_ value: Any?) -> [String: String] {
        let placeholders: Set<String> = ["me", "them", "you", "unknown", "null", "none", "n/a"]
        var names: [String: String] = [:]
        for (label, value) in (value as? [String: Any]) ?? [:] {
            guard let name = (value as? String).flatMap(Speaker.cleanName),
                  !placeholders.contains(name.lowercased()), !name.lowercased().hasPrefix("speaker") else { continue }
            names[clean(label)] = name
        }
        return names.count > 8 ? [:] : names
    }

    private static func decisions(_ value: Any?) -> [Decision] {
        var seen = Set<String>()
        let decisions = objects(value).compactMap { item -> Decision? in
            guard let text = trimmed(item["text"], limit: 300), seen.insert(text.lowercased()).inserted else { return nil }
            return Decision(text: text, comment: trimmed(item["comment"], limit: 300),
                            proposedBy: owner(item["proposed_by"]), agreedBy: owner(item["agreed_by"]),
                            topic: trimmed(item["topic"], limit: 40), atSeconds: timestampSeconds(item["at"]))
        }
        return Array(decisions.prefix(15))
    }

    private static func actions(_ value: Any?, recordedAt: Date?) -> [ActionItem] {
        var seen = Set<String>()
        let actions = objects(value).compactMap { item -> ActionItem? in
            guard let text = trimmed(item["text"], limit: 300), seen.insert(text.lowercased()).inserted else { return nil }
            let dueDate = date(item["due_date"], weekday: item["due_weekday"], notBefore: recordedAt)
            return ActionItem(text: text, owner: owner(item["owner"]), due: trimmed(item["due"], limit: 60),
                              dueDate: dueDate.map(Agreement.day(of:)),
                              topic: trimmed(item["topic"], limit: 40), atSeconds: timestampSeconds(item["at"]))
        }
        return Array(actions.prefix(25))
    }

    private static func date(_ value: Any?, weekday: Any?, notBefore recordedAt: Date?) -> Date? {
        guard let given = Agreement.date(day: clean(value as? String ?? "")) else { return nil }
        let date = Agreement.moving(given, toWeekday: weekday as? String ?? "")
        if let recordedAt, date < Calendar.current.startOfDay(for: recordedAt) { return nil }
        return date
    }

    private static func owner(_ value: Any?) -> Owner? {
        (value as? String).flatMap { Owner(rawValue: clean($0).lowercased()) }
    }

    private static func agreements(_ value: Any?, recordedAt: Date?) -> [Agreement] {
        var seen = Set<String>()
        let agreements = objects(value).compactMap { item -> Agreement? in
            guard let title = trimmed(item["title"], limit: 120),
                  let date = date(item["date"], weekday: item["weekday"], notBefore: recordedAt) else { return nil }
            let time = (item["time"] as? String).flatMap(Agreement.minutesIntoDay).map(Agreement.time(minutesIntoDay:))
            let agreement = Agreement(
                recordingId: 0, title: title,
                kind: (item["kind"] as? String).flatMap { Agreement.Kind(rawValue: $0.lowercased()) } ?? (time == nil ? .deadline : .meeting),
                owner: owner(item["owner"]),
                day: Agreement.day(of: date), time: time,
                durationMinutes: time == nil ? nil : durationMinutes(item["duration_minutes"]),
                quote: trimmed(item["quote"], limit: 300),
                atSeconds: timestampSeconds(item["at"]))
            return seen.insert(agreement.duplicateKey).inserted ? agreement : nil
        }
        return Array(agreements.prefix(8))
    }

    private static func durationMinutes(_ value: Any?) -> Int? {
        let minutes = (value as? NSNumber)?.intValue ?? (value as? String).flatMap { Int(clean($0)) }
        return minutes.map { min(max($0, 5), 480) }
    }

    private static func timestampSeconds(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return max(number.doubleValue, 0) }
        guard let text = value as? String else { return nil }
        let parts = clean(text).split(separator: ":").map { Int($0) }
        guard (1...3).contains(parts.count), !parts.contains(nil) else { return nil }
        return Double(parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 })
    }

    private static func uniqueTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags
            .map { String($0.prefix(24)).trimmingCharacters(in: CharacterSet(charactersIn: "#").union(.whitespaces)) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            .prefix(3)
            .map { $0 }
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstSentence(of text: String) -> String {
        var sentence = ""
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { substring, _, _, stop in
            sentence = clean(substring ?? "")
            stop = true
        }
        return sentence.isEmpty ? text : sentence
    }
}
