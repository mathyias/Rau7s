import AVFoundation

/// What the camera gives the studio: the photo of the shutter, or a film with its first picture.
struct CapturedShot: Sendable {
    let photo: CGImage
    var film: FilmFile?
    /// From the gallery, not from the camera.
    var imported = false
}

/// How long a film may be, in seconds.
enum FilmLimits {
    static let shortest = 1.0
    static let longest = 15.0
    /// Taken to a song, a film may be as long as the longest fragment.
    static let toSong = 30.0
}

/// Raw frames on their way to the encoder; nobody writes to them any more.
struct LiveTake: @unchecked Sendable {
    struct Sample {
        let frame: CVPixelBuffer
        let time: Double
    }

    let samples: [Sample]
}

/// Makes a film out of single pictures, for the simulator, which has no camera.
enum LiveEncoder {
    static func encode(_ take: LiveTake, as format: VideoFormat) async throws -> Data {
        guard let start = take.samples.first?.time else { throw LibraryError.incomplete }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("take-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: format.settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        guard writer.canAdd(input) else { throw LibraryError.incomplete }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? LibraryError.incomplete }
        writer.startSession(atSourceTime: .zero)
        do {
            for sample in take.samples {
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? LibraryError.incomplete }
                    try await Task.sleep(for: .milliseconds(4))
                }
                let time = CMTime(seconds: sample.time - start, preferredTimescale: 600)
                guard adaptor.append(sample.frame, withPresentationTime: time) else {
                    throw writer.error ?? LibraryError.incomplete
                }
            }
        } catch {
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? LibraryError.incomplete }
        return try Data(contentsOf: url)
    }
}
