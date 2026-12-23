import AVFoundation

/// A finished take: the photo of the shutter, and the recording around it as an MP4 without sound. The recording is
/// still being written while the photo is already on screen, so nobody waits for it.
struct CapturedShot: Sendable {
    let photo: CGImage
    let recording: Task<Data, Error>
}

/// The raw frames of a take on their way from the camera to the encoder; nobody writes to them any more.
struct LiveTake: @unchecked Sendable {
    let samples: [LiveBuffer<CVPixelBuffer>.Sample]
}

enum LiveEncoder {
    /// 4:5 like the photo, small enough to start at once on a phone network: about one megabyte for three seconds.
    static let width = 720
    static let height = 900

    static func encode(_ take: LiveTake) async throws -> Data {
        guard let start = take.samples.first?.time else { throw LibraryError.incomplete }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("take-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        // H.264 plays everywhere the photo does, on Android and on the web as well.
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 3_200_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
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
