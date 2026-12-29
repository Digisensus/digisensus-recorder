import Foundation

enum UploadCopy {
    struct TooLarge: Error {
        let limit: Int
    }

    private static let lowestBitrate = 24_000

    static func thatFits(_ limit: Int, of file: URL) throws -> URL? {
        guard size(of: file) > limit else { return nil }
        guard let duration = OggOpusDecoder.duration(of: file), duration > 0 else { throw TooLarge(limit: limit) }
        var bitrate = max(lowestBitrate, Int(Double(limit) * 8 / duration * 0.9))
        while true {
            let copy = try make(of: file, bitrate: bitrate)
            let size = size(of: copy)
            if size <= limit {
                Log.write("uploading a \(bitrate / 1000) kbps copy of \(file.lastPathComponent), \(size) bytes")
                return copy
            }
            try? FileManager.default.removeItem(at: copy)
            guard bitrate > lowestBitrate else { throw TooLarge(limit: limit) }
            bitrate = max(lowestBitrate, Int(Double(bitrate) * Double(limit) / Double(size) * 0.9))
        }
    }

    private static func size(of file: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
    }

    private static func make(of file: URL, bitrate: Int) throws -> URL {
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("digisensus-recorder-upload-\(UUID().uuidString).\(RecordingFile.fileExtension)")
        do {
            var encoder: OggOpusEncoder?
            try OggOpusDecoder.decode(file) { samples, frames in
                try Task.checkCancellation()
                let current = try encoder ?? OggOpusEncoder(url: output, channels: samples.count / frames, bitrate: bitrate)
                encoder = current
                try current.append(samples)
            }
            guard let encoder else { throw OggOpusError.notOggOpus }
            try encoder.finish()
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        return output
    }
}
