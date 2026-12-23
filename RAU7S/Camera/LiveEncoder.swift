import AVFoundation

/// A finished take: the photo of the shutter, and the recording around it as an MP4 without sound. The recording is
/// still being written while the photo is already on screen, so nobody waits for it.
struct CapturedShot: Sendable {
    let photo: CGImage
    let recording: Task<Data, Error>
    /// The film, when it is one. The photo is then its first picture, and the recording is what was before and after it.
    var film: FilmFile?
}

/// The raw frames of a take on their way from the camera to the encoder; nobody writes to them any more.
struct LiveTake: @unchecked Sendable {
    let samples: [LiveBuffer<CVPixelBuffer>.Sample]
}

enum LiveEncoder {
    static func encode(_ take: LiveTake, as format: VideoFormat = .moment) async throws -> Data {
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
