import Foundation

enum RecordingBitrate {
    static let key = "recordingBitrate"
    static let choices = [32, 64, 128, 256]
    static let standard = 64

    static var chosen: Int { chosen(in: .standard) }

    static func chosen(in defaults: UserDefaults) -> Int {
        let stored = defaults.integer(forKey: key)
        return choices.contains(stored) ? stored : standard
    }

    static func megabytesPerHour(_ kilobits: Int) -> Int {
        Int((Double(kilobits) * 3600 / 8 / 1000).rounded())
    }
}
