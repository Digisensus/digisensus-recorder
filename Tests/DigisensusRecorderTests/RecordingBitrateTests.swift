import Foundation
import Testing
@testable import DigisensusRecorder

struct RecordingBitrateTests {
    @Test func isSixtyFourUntilAnOfferedBitrateIsChosen() throws {
        let suite = "bitrate-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(RecordingBitrate.chosen(in: defaults) == 64)
        for choice in [32, 64, 128, 256] {
            defaults.set(choice, forKey: RecordingBitrate.key)
            #expect(RecordingBitrate.chosen(in: defaults) == choice)
        }
        defaults.set(7, forKey: RecordingBitrate.key)
        #expect(RecordingBitrate.chosen(in: defaults) == 64)
    }

    @Test func sizesPerHour() {
        #expect(RecordingBitrate.choices.map(RecordingBitrate.megabytesPerHour) == [14, 29, 58, 115])
    }
}
