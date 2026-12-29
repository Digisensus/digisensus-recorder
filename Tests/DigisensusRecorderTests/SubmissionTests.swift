import Foundation
import GRDB
import Testing
@testable import DigisensusRecorder

struct SubmissionTests {
    static func recording(app: String? = "Zoom") -> Recording {
        Recording(fileName: "rec-2026-01-01_10-00-00-Zoom.ogg", startedAt: Date(timeIntervalSince1970: 1_767_258_000), duration: 60,
                  sourceLabel: app, sourceBundleID: nil, autoStarted: true, format: "ogg", sizeBytes: 1000,
                  transcriptStatus: .none, fileMissing: false)
    }

    private func fields(_ payload: String, app: String? = "Zoom") throws -> [String] {
        let object = try #require(SubmissionPayload.object(from: payload))
        let values = SubmissionPayload.values(for: Self.recording(app: app), timeZone: try #require(TimeZone(identifier: "Europe/Vilnius")))
        return SubmissionPayload.fields(from: SubmissionPayload.filled(object, with: values)).map { "\($0.name)=\($0.value)" }
    }

    @Test func placeholdersGetTheCallTimeAndTheApp() throws {
        #expect(try fields(SubmissionSettings.example) == [
            "account_id=", "channel=call", "company_id=", "conversation_timestamp=2026-01-01T11:00:00+02:00", "metadata[app]=Zoom",
        ])
        #expect(try fields(#"{"note":"{{app_name}} at {{call_timestamp}}"}"#) == ["note=Zoom at 2026-01-01T11:00:00+02:00"])
    }

    @Test func aPlaceholderWithoutAValueLeavesItsKeyOut() throws {
        #expect(try fields(#"{"a":1,"metadata":{"app":"{{app_name}}"},"list":["{{app_name}}","x"]}"#, app: nil) == ["a=1", "list[0]=x"])
    }

    @Test func everyKindOfValueBecomesAField() throws {
        #expect(try fields(#"{"n":12345678901234567,"d":1.5,"yes":true,"no":false,"nothing":null,"one":1,"o":{"p":[{"q":"r"},2]}}"#) == [
            "d=1.5", "n=12345678901234567", "no=false", "o[p][0][q]=r", "o[p][1]=2", "one=1", "yes=true",
        ])
    }

    @Test func anAppNameCannotBreakTheJSON() throws {
        let object = try #require(SubmissionPayload.object(from: #"{"app":"{{app_name}}"}"#))
        let name = #"A "quoted" \ name"#
        let json = try SubmissionPayload.json(SubmissionPayload.filled(object, with: SubmissionPayload.values(for: Self.recording(app: name))))
        #expect(SubmissionPayload.object(from: json)?["app"] as? String == name)
    }

    @Test func readyNeedsAnAddressAndAJSONObject() {
        var settings = SubmissionSettings()
        #expect(!settings.isReady && !settings.submitsNewCalls)
        settings.endpoint = "https://example.com/ingest"
        #expect(settings.isReady && !settings.isOn)
        settings.isEnabled = true
        #expect(settings.isOn)
        for endpoint in ["", "example.com", "ftp://example.com", "https://"] {
            settings.endpoint = endpoint
            #expect(!settings.isReady, "\(endpoint)")
        }
        settings.endpoint = " http://localhost:8080/ingest "
        #expect(settings.isReady)
        for payload in ["", "[]", "{", "{“a”: 1}"] {
            settings.payload = payload
            #expect(!settings.isReady, "\(payload)")
        }
    }

    @Test(arguments: [
        ("https://scoring.example/other", true), ("https://SCORING.example:443/x", true), ("http://scoring.example/api", false),
        ("https://scoring.example:8443/", false), ("https://scoring.example.evil.test/", false), ("", false),
    ])
    func anotherServerGetsNeitherTheTokenNorNewCalls(_ endpoint: String, _ sameServer: Bool) {
        var settings = SubmissionSettings()
        settings.token = "typed first"
        #expect(settings.moved(to: endpoint).token == "typed first")
        settings.endpoint = "https://scoring.example/api"
        settings.submitsNewCalls = true
        let moved = settings.moved(to: endpoint)
        #expect(moved.endpoint == endpoint)
        #expect(moved.token == (sameServer ? "typed first" : ""))
        #expect(moved.submitsNewCalls == sameServer)
    }

    @Test func settingsComeBackAsSaved() throws {
        let suite = "submission-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = SubmissionSettings.load(from: defaults)
        let first = settings
        settings.isEnabled = true
        settings.submitsNewCalls = true
        settings.endpoint = "https://example.com"
        settings.payload = "{}"
        settings.sendsWholeJSON = true
        settings.jsonField = "json"
        settings.fileField = "file"
        settings.largestMegabytes = 25
        settings.save(replacing: first, to: defaults)
        #expect(SubmissionSettings.load(from: defaults) == settings)
    }

    @Test func aFailedSubmissionKeepsItsKeyAndAFinishedOneGetsANewOne() throws {
        let database = try AppDatabase(DatabaseQueue())
        let id = try #require(try database.saveRecording(Self.recording()).id)
        let first = try #require(try database.startSubmission(recordingID: id))
        #expect(try database.recording(id: id)?.submissionStatus == .pending)
        try database.failPendingSubmissions(error: "interrupted")
        #expect(try database.recording(id: id)?.submissionError == "interrupted")
        #expect(try database.startSubmission(recordingID: id) == first)
        try database.finishSubmission(recordingID: id, error: nil)
        let done = try #require(try database.recording(id: id))
        #expect(done.submissionStatus == .done && done.submittedAt != nil && done.submissionError == nil)
        try database.failPendingSubmissions(error: "interrupted")
        #expect(try database.recording(id: id)?.submissionStatus == .done)
        #expect(try database.startSubmission(recordingID: id) != first)
    }

    @Test func onlyTroubleBeforeAnythingWasAcceptedIsTriedAgain() {
        #expect(SubmissionError.mayPass(URLError(.notConnectedToInternet)))
        #expect(SubmissionError.mayPass(SubmissionError.refused(503, "")))
        #expect(!SubmissionError.mayPass(URLError(.timedOut)))
        #expect(!SubmissionError.mayPass(SubmissionError.refused(500, "")))
        #expect(!SubmissionError.mayPass(SubmissionError.refused(422, "")))
    }

    @Test func refusalsAreExplainedInTheServersWords() {
        func explained(_ body: String) -> String { SubmissionClient.explanation(in: Data(body.utf8)) }
        #expect(explained(#"{"error":"Validation failed","messages":{"account_id":["The account id field is required."]}}"#)
            == "Validation failed · The account id field is required.")
        #expect(explained(#"{"error":{"message":"No."}}"#) == "No.")
        #expect(explained(#"{"message":"Unauthenticated."}"#) == "Unauthenticated.")
        #expect(explained("plain words") == "plain words")
        #expect(explained("<html><body>502</body></html>") == "")
    }
}

@Suite(.serialized) @MainActor struct SubmissionLibraryTests {
    enum Withdrawal: CaseIterable { case off, moved }

    @Test(arguments: Withdrawal.allCases) func waitingRetriesStopAtOnce(_ withdrawal: Withdrawal) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("withdrawn-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = LibraryStore(folder: folder, database: try AppDatabase(DatabaseQueue()))
        let (submission, service) = (library.submission, library.aiService)
        defer {
            library.submission = submission
            library.aiService = service
        }
        library.aiService = .off
        var settings = SubmissionSettings()
        settings.isEnabled = true
        settings.submitsNewCalls = true
        settings.endpoint = "http://127.0.0.1:9/ingest"
        library.submission = settings

        let file = folder.appendingPathComponent("rec-2026-01-01_10-00-00-Zoom.ogg")
        try Data("OggS".utf8).write(to: file)
        let id = try #require(library.registerProcessing(file: file, startedAt: Date(), duration: 1, call: nil))
        library.finishProcessing(id, file: file, duration: 1)
        try await Task.sleep(for: .milliseconds(500))
        #expect(library.recordings.first?.submissionStatus == .pending, "refused connections are tried again later")

        switch withdrawal {
        case .off: library.submission.isEnabled = false
        case .moved: library.submission = library.submission.moved(to: "http://127.0.0.1:19/ingest")
        }
        try await Task.sleep(for: .milliseconds(200))
        let stopped = try #require(library.recordings.first)
        #expect(stopped.submissionStatus == .failed)
        #expect(stopped.submissionError == SubmissionError.interrupted.localizedDescription)
    }
}

extension OwnServiceTests {
    private func submit(seconds: Int = 1, _ change: (inout SubmissionSettings) -> Void = { _ in }, answer: (Int, String) = (202, "{}")) async throws -> Data {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("submit-\(UUID().uuidString).ogg")
        defer { try? FileManager.default.removeItem(at: file) }
        let encoder = try OggOpusEncoder(url: file, channels: 2, bitrate: 256_000)
        let samples = (0..<48_000 * 2 * seconds).map { _ in Float.random(in: -0.2...0.2) }
        try samples.withUnsafeBufferPointer { try encoder.append($0) }
        try encoder.finish()
        let audio = try Data(contentsOf: file)
        var settings = SubmissionSettings()
        settings.endpoint = "https://scoring.example/api/v1/conversations"
        settings.token = "secret"
        change(&settings)
        OwnServiceURLProtocol.requests = []
        OwnServiceURLProtocol.answers = [answer]
        try await SubmissionClient(settings: settings, session: OwnServiceURLProtocol.session)
            .submit(SubmissionTests.recording(), file: file, key: "key-1")
        return audio
    }

    @Test func aSubmissionPostsTheFieldsAndTheAudioItself() async throws {
        let audio = try await submit()
        let request = try #require(OwnServiceURLProtocol.requests.first)
        #expect(request.url.absoluteString == "https://scoring.example/api/v1/conversations")
        #expect(request.headers["Authorization"] == "Bearer secret")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["Idempotency-Key"] == "key-1")
        #expect(request.body.range(of: audio) != nil, "the file as it is, not a link and not base64")
        let head = String(decoding: request.body.prefix(1500), as: UTF8.self)
        #expect(head.contains("name=\"channel\"\r\n\r\ncall\r\n"))
        #expect(head.contains("name=\"metadata[app]\"\r\n\r\nZoom\r\n"))
        #expect(head.contains("name=\"audio_file\"; filename=\"rec-2026-01-01_10-00-00-Zoom.ogg\"\r\nContent-Type: audio/ogg\r\n\r\nOggS"))
    }

    @Test func aSubmissionCanCarryTheWholeJSONAndNoToken() async throws {
        _ = try await submit {
            $0.sendsWholeJSON = true
            $0.payload = #"{"app":"{{app_name}}","url":"https://a/b"}"#
            $0.token = ""
        }
        let request = try #require(OwnServiceURLProtocol.requests.first)
        #expect(request.headers["Authorization"] == nil)
        #expect(String(decoding: request.body.prefix(500), as: UTF8.self).contains("name=\"payload\"\r\n\r\n{\"app\":\"Zoom\",\"url\":\"https://a/b\"}\r\n"))
    }

    @Test func aLongCallIsSubmittedAsASmallerCopy() async throws {
        let audio = try await submit(seconds: 36) { $0.largestMegabytes = 1 }
        #expect(audio.count > 1_000_000)
        #expect(try #require(OwnServiceURLProtocol.requests.first).body.count < 1_002_000)
    }

    @Test func aRefusedSubmissionSaysWhy() async throws {
        await #expect(throws: SubmissionError.refused(422, "Validation failed · Required.")) {
            _ = try await submit(answer: (422, #"{"error":"Validation failed","messages":{"company_id":["Required."]}}"#))
        }
        await #expect(throws: SubmissionError.notSetUp) { _ = try await submit { $0.payload = "{" } }
        #expect(OwnServiceURLProtocol.requests.isEmpty)
    }
}
