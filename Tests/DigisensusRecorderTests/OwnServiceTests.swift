import Foundation
import Testing
@testable import DigisensusRecorder

final class OwnServiceURLProtocol: URLProtocol {
    nonisolated(unsafe) static var answers: [(status: Int, body: String)] = []
    nonisolated(unsafe) static var requests: [(url: URL, body: Data, headers: [String: String])] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append((request.url!, Self.body(of: request), request.allHTTPHeaderFields ?? [:]))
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
        config.protocolClasses = [OwnServiceURLProtocol.self]
        return URLSession(configuration: config)
    }
}

@Suite(.serialized) struct OwnServiceTests {
    private let transcript = [TranscriptSegment(id: nil, recordingId: 1, channel: .me, startTime: 0, endTime: 2, text: "Labas")]
    private let summaryAnswer = #"{"choices":[{"message":{"content":"{\"headline\":\"Short call.\",\"summary\":\"Short call.\"}"}}]}"#

    private func summaryClient(preset: AIPreset, server: String, apiKey: String = "") -> SummaryClient {
        var settings = SummarySettings()
        settings.apiKey = apiKey
        settings.provider = .custom
        settings.preset = preset.id
        settings.server = server
        settings.model = "gpt-6-luna"
        return SummaryClient(settings: settings, session: OwnServiceURLProtocol.session)
    }

    private func sentBodies() -> [[String: Any]] {
        OwnServiceURLProtocol.requests.compactMap { (try? JSONSerialization.jsonObject(with: $0.body)) as? [String: Any] }
    }

    @Test func cloudSummaryRetriesWithoutTuningWhenTheModelRefusesIt() async throws {
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [
            (400, #"{"error":{"message":"Unsupported parameter: 'max_tokens' is not supported with this model."}}"#),
            (200, summaryAnswer),
        ]
        let summary = try await summaryClient(preset: AIPreset.named("openai")!, server: "https://api.openai.com/v1")
            .summarize(transcript)
        #expect(summary.headline == "Short call.")
        let bodies = sentBodies()
        #expect(bodies.count == 2)
        #expect(bodies[0]["max_tokens"] as? Int == 3000 && bodies[0]["chat_template_kwargs"] == nil)
        #expect(bodies[1]["max_tokens"] == nil && bodies[1]["temperature"] == nil)
        #expect(OwnServiceURLProtocol.requests.map(\.url.absoluteString).allSatisfy {
            $0 == "https://api.openai.com/v1/chat/completions"
        })
    }

    @Test func digisensusSummaryCarriesOnlyTheModelAndTheConversation() async throws {
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [(200, summaryAnswer)]
        var settings = SummarySettings()
        settings.server = "https://recorder.example/v1"
        _ = try await SummaryClient(settings: settings, session: OwnServiceURLProtocol.session).summarize(transcript)
        let body = try #require(sentBodies().first)
        #expect(Set(body.keys) == ["model", "messages"])
    }

    @Test func localSummaryFirstAsksToSkipThinking() async throws {
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [(400, "{}"), (400, "{}"), (400, #"{"error":{"message":"bad request"}}"#)]
        await #expect(throws: SummaryError.self) {
            try await summaryClient(preset: .local, server: "http://localhost:9000").summarize(transcript)
        }
        let bodies = sentBodies()
        #expect(bodies.count == 3)
        #expect(bodies[0]["chat_template_kwargs"] != nil)
        #expect(bodies[1]["chat_template_kwargs"] == nil && bodies[1]["max_tokens"] as? Int == 3000)
        #expect(bodies[2]["max_tokens"] == nil)
    }

    @Test func anthropicSummaryUsesTheMessagesAPI() async throws {
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [(200, #"""
            {"type":"message","stop_reason":"end_turn","content":[{"type":"thinking","thinking":""},
            {"type":"text","text":"{\"headline\":\"Short call.\",\"summary\":\"Short call.\"}"}]}
            """#)]
        let summary = try await summaryClient(preset: AIPreset.named("anthropic")!, server: "https://api.anthropic.com/v1",
                                              apiKey: "sk-test").summarize(transcript)

        #expect(summary.headline == "Short call.")
        let request = try #require(OwnServiceURLProtocol.requests.first)
        #expect(request.url.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.headers["x-api-key"] == "sk-test")
        #expect(request.headers["anthropic-version"] == "2023-06-01")
        #expect(request.headers["Authorization"] == nil)
        let body = try #require(sentBodies().first)
        #expect(body["system"] is String)
        #expect((body["messages"] as? [[String: Any]])?.map { $0["role"] as? String } == ["user"])
        #expect(body["max_tokens"] as? Int == 16000 && body["temperature"] == nil)
        #expect((body["output_config"] as? [String: Any])?["effort"] as? String == "low")
    }

    @Test func anthropicSummaryRetriesWithoutEffortForOlderModels() async throws {
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [
            (400, #"{"type":"error","error":{"type":"invalid_request_error","message":"effort is not supported"}}"#),
            (200, #"{"stop_reason":"end_turn","content":[{"type":"text","text":"{\"headline\":\"Short call.\"}"}]}"#),
        ]
        let summary = try await summaryClient(preset: AIPreset.named("anthropic")!, server: "https://api.anthropic.com/v1")
            .summarize(transcript)
        #expect(summary.headline == "Short call.")
        #expect(sentBodies().map { $0["output_config"] == nil } == [false, true])
    }

    @Test func anthropicRefusalIsReportedAsDeclined() async throws {
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [(200, #"{"stop_reason":"refusal","content":[]}"#)]
        await #expect(throws: SummaryError.self) {
            try await summaryClient(preset: AIPreset.named("anthropic")!, server: "https://api.anthropic.com/v1")
                .summarize(transcript)
        }
        #expect(OwnServiceURLProtocol.requests.count == 1)
    }

    @Test func anthropicModelListAsksForAllModelsWithItsOwnHeaders() async throws {
        var settings = SummarySettings()
        settings.provider = .custom
        settings.preset = "anthropic"
        settings.server = "https://api.anthropic.com/v1"
        settings.apiKey = "sk-test"
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [(200, #"{"data":[{"id":"claude-haiku-5-5","type":"model"}],"has_more":false}"#)]
        let listed = await ModelList.fetch(settings, for: .summary, session: OwnServiceURLProtocol.session)

        #expect(listed.names == ["claude-haiku-5-5"])
        let request = try #require(OwnServiceURLProtocol.requests.first)
        #expect(request.url.absoluteString == "https://api.anthropic.com/v1/models?limit=1000")
        #expect(request.headers["x-api-key"] == "sk-test" && request.headers["Authorization"] == nil)
    }

    @Test func anthropicPresetIsIgnoredWhileSignedInToDigisensus() {
        var settings = SummarySettings()
        settings.preset = "anthropic"
        #expect(settings.api(for: .summary) == .openAICompatible)
        settings.provider = .custom
        #expect(settings.api(for: .summary) == .anthropic)
    }

    @Test func ownServerTranscribesEachChannelWithoutTheAgentChannelField() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("own-\(UUID().uuidString).ogg")
        defer { try? FileManager.default.removeItem(at: file) }
        let encoder = try OggOpusEncoder(url: file, channels: 2, bitrate: 64_000)
        try [Float](repeating: 0, count: 48_000 * 2).withUnsafeBufferPointer { try encoder.append($0) }
        try encoder.finish()

        var settings = TranscriptionSettings()
        settings.provider = .custom
        settings.preset = "openai"
        settings.server = "https://api.openai.com/v1"
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [
            (200, #"{"text":"Hello","language":"english","duration":1,"segments":[{"start":0,"end":1,"text":"Hello"}]}"#),
            (200, #"{"text":"Labas","language":"lithuanian","duration":1,"segments":[{"start":0.5,"end":1,"text":"Labas"}]}"#),
        ]
        let result = try await TranscriptionClient(settings: settings, session: OwnServiceURLProtocol.session).transcribe(file)

        #expect(OwnServiceURLProtocol.requests.count == 2, "one request per channel, no stereo request first")
        for request in OwnServiceURLProtocol.requests {
            #expect(request.url.absoluteString == "https://api.openai.com/v1/audio/transcriptions")
            #expect(!String(decoding: request.body.prefix(4096), as: UTF8.self).contains("agent_channel"))
        }
        #expect(result.turns.map(\.channel) == [.them, .me])
        #expect(result.language == "english")
    }
    @Test func digisensusGetsNoServiceSwitchesFromTheApp() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("speakers-\(UUID().uuidString).ogg")
        defer { try? FileManager.default.removeItem(at: file) }
        let encoder = try OggOpusEncoder(url: file, channels: 2, bitrate: 64_000)
        try [Float](repeating: 0, count: 48_000 * 2).withUnsafeBufferPointer { try encoder.append($0) }
        try encoder.finish()

        var settings = TranscriptionSettings()
        settings.server = "https://recorder.example/v1"
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [
            (200, #"{"text":"","language":"lt","duration":1,"dialogue":[{"speaker":"speaker_0","start":0,"end":1,"text":"Labas"}]}"#),
        ]
        let result = try await TranscriptionClient(settings: settings, session: OwnServiceURLProtocol.session).transcribe(file)

        let body = String(decoding: try #require(OwnServiceURLProtocol.requests.first).body.prefix(4096), as: UTF8.self)
        #expect(!body.contains("diarize") && !body.contains("agent_channel"))
        #expect(result.turns.map(\.speaker) == [0])
    }

    @Test(arguments: [100_000, 10_000_000])
    func digisensusGetsASmallerCopyOnlyWhenTheRecordingIsTooLarge(_ largestUpload: Int) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("large-\(UUID().uuidString).ogg")
        defer { try? FileManager.default.removeItem(at: file) }
        let encoder = try OggOpusEncoder(url: file, channels: 2, bitrate: 256_000)
        let noise = (0..<48_000 * 2 * 10).map { _ in Float.random(in: -0.2...0.2) }
        try noise.withUnsafeBufferPointer { try encoder.append($0) }
        try encoder.finish()
        let recording = try Data(contentsOf: file)
        #expect(recording.count > 200_000)

        var settings = TranscriptionSettings()
        settings.server = "https://recorder.example/v1"
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [(202, #"{"id":"j1","status":"running"}"#)]
        let client = TranscriptionClient(settings: settings, session: OwnServiceURLProtocol.session, largestUpload: largestUpload)
        _ = try await client.submit(file)

        let body = try #require(OwnServiceURLProtocol.requests.first).body
        let fits = recording.count <= largestUpload
        #expect((body.range(of: recording) != nil) == fits)
        #expect(body.count < largestUpload + 2_000)
        #expect(body.count > min(recording.count, largestUpload) / 2, "the copy uses most of the room there is")
        #expect(try Data(contentsOf: file) == recording, "the recording itself is untouched")
    }

    private static func noise(seconds: Int) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("noise-\(UUID().uuidString).ogg")
        let encoder = try OggOpusEncoder(url: file, channels: 2, bitrate: 256_000)
        let samples = (0..<48_000 * 2 * seconds).map { _ in Float.random(in: -0.2...0.2) }
        try samples.withUnsafeBufferPointer { try encoder.append($0) }
        try encoder.finish()
        return file
    }

    private static func digisensusClient(largestUpload: Int) -> TranscriptionClient {
        var settings = TranscriptionSettings()
        settings.server = "https://recorder.example/v1"
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [(202, #"{"id":"j1","status":"running"}"#)]
        return TranscriptionClient(settings: settings, session: OwnServiceURLProtocol.session, largestUpload: largestUpload)
    }

    @Test func aRecordingThatCannotFitIsNotSent() async throws {
        let file = try Self.noise(seconds: 5)
        defer { try? FileManager.default.removeItem(at: file) }
        let client = Self.digisensusClient(largestUpload: 5_000)
        await #expect { _ = try await client.submit(file) } throws: { error in
            if case TranscriptionError.tooLarge(limit: 5_000) = error { true } else { false }
        }
        #expect(OwnServiceURLProtocol.requests.isEmpty)
    }

    @Test func aLargeFileThatCannotBeReadIsNotSent() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("broken-\(UUID().uuidString).ogg")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(count: 20_000).write(to: file)
        let client = Self.digisensusClient(largestUpload: 5_000)
        await #expect(throws: TranscriptionError.self) { _ = try await client.submit(file) }
        #expect(OwnServiceURLProtocol.requests.isEmpty)
    }

    @Test func aCancelledUploadStopsConvertingAndSendsNothing() async throws {
        let file = try Self.noise(seconds: 5)
        defer { try? FileManager.default.removeItem(at: file) }
        let client = Self.digisensusClient(largestUpload: 50_000)
        let upload = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await client.submit(file)
        }
        upload.cancel()
        await #expect(throws: CancellationError.self) { _ = try await upload.value }
        #expect(OwnServiceURLProtocol.requests.isEmpty)
    }
}
