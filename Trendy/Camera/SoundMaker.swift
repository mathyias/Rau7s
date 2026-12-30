import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Records with the microphone, fifteen seconds at most.
@MainActor
final class SoundRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published private(set) var recording = false
    @Published private(set) var seconds = 0.0
    private var recorder: AVAudioRecorder?
    private var clock: Task<Void, Never>?
    private var done: ((URL) -> Void)?

    /// False when the microphone is not allowed.
    func start(done: @escaping (URL) -> Void) async throws -> Bool {
        guard await withCheckedContinuation({ answer in
            AVCaptureDevice.requestAccess(for: .audio) { answer.resume(returning: $0) }
        }) else { return false }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
        let url = SoundFile.newURL()
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 96_000
        ])
        recorder.delegate = self
        guard recorder.record(forDuration: Sound.longest) else { throw LibraryError.incomplete }
        self.recorder = recorder
        self.done = done
        seconds = 0
        recording = true
        clock = Task {
            while !Task.isCancelled, self.recording {
                self.seconds = min(Sound.longest, recorder.currentTime)
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        return true
    }

    func stop() { recorder?.stop() }

    /// Without keeping anything.
    func cancel() {
        done = nil
        recorder?.stop()
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        Task { @MainActor in
            self.clock?.cancel()
            self.recording = false
            self.recorder = nil
            let done = self.done
            self.done = nil
            if flag, let done { done(url) } else { SoundFile.discard(url) }
        }
    }
}

/// A file of nothing but sound, made of a recording, of a file or of a film.
enum SoundFile {
    static func newURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("sound-\(UUID().uuidString).m4a")
    }

    static func discard(_ url: URL?) {
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    /// The sound of a file, or fifteen seconds of it from `start`.
    static func take(_ source: URL, from start: Double? = nil) async throws -> (url: URL, length: Double) {
        let unreadable = CloudFailure(String(localized: "Nie udało się odczytać dźwięku z tego pliku."))
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw unreadable }
        var range = try await track.load(.timeRange)
        guard range.duration.seconds <= 900 else {
            throw CloudFailure(String(localized: "Ten plik jest za długi. Wybierz taki do 15 minut."))
        }
        if let start {
            // A breath under the limit, since the encoder rounds up.
            range = range.intersection(CMTimeRange(
                start: range.start + CMTime(seconds: start, preferredTimescale: 600),
                duration: CMTime(seconds: Sound.longest - 0.1, preferredTimescale: 600)))
        }
        guard range.duration.seconds >= 1 else {
            throw CloudFailure(String(localized: "Ten dźwięk jest za krótki. Potrzebna jest co najmniej sekunda."))
        }
        let mix = AVMutableComposition()
        guard let sound = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw unreadable
        }
        try sound.insertTimeRange(range, of: track, at: .zero)
        guard let export = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetAppleM4A) else { throw unreadable }
        let url = newURL()
        export.outputURL = url
        export.outputFileType = .m4a
        await withTaskCancellationHandler { await export.export() } onCancel: { export.cancelExport() }
        withExtendedLifetime(asset) {}
        guard export.status == .completed, !Task.isCancelled else { discard(url); throw export.error ?? unreadable }
        return (url, range.duration.seconds)
    }
}

/// Adding a sound of one's own: record it, take it from a file or from a film, choose fifteen seconds and name it.
@MainActor
struct SoundMaker: View {
    let added: (Sound) -> Void

    @ObservedObject private var clock = ClockColumn.shared
    @EnvironmentObject private var store: SocialStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = SoundRecorder()
    /// The whole sound that was brought here, and how long it is.
    @State private var taken: (url: URL, length: Double)?
    @State private var start = 0.0
    @State private var name = ""
    @State private var mine = false
    @State private var busy = false
    @State private var choosing = false
    @State private var film: PhotosPickerItem?
    @State private var player: AVAudioPlayer?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            SheetHead(title: Text("Twój dźwięk"), symbol: "xmark", label: "Anuluj") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let taken { chosen(taken) } else { sources }
                    if let problem {
                        Label { Text(verbatim: problem) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                            .font(.subheadline).foregroundStyle(Color.brand)
                    }
                    Text("Do 15 sekund i 5 dźwięków dziennie. Dźwięk zgłoszony przez kilka osób znika, dopóki go nie sprawdzimy.")
                        .font(.footnote).foregroundStyle(Color.textSecondary)
                }
                .padding(20)
            }
        }
        .presentationDetents([OptionSheet.tall])
        .optionSheet(.dark)
        .foregroundStyle(Color.textPrimary)
        .tint(Color.textPrimary)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(busy || recorder.recording)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url): file(url)
            case .failure(let error): problem = error.localizedDescription
            }
        }
        .onChange(of: film) { _, item in
            guard let item else { return }
            film = nil
            bring {
                guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw GalleryError.unreadable }
                return movie.url
            }
        }
        .onAppear { MusicPlayer.shared.stop() }
        .onDisappear {
            recorder.cancel()
            player?.stop()
            SoundFile.discard(taken?.url)
        }
    }

    // MARK: Where it comes from

    private var sources: some View {
        VStack(spacing: 10) {
            Button(action: record) {
                source(recorder.recording ? "stop.fill" : "mic.fill",
                       recorder.recording ? Text("Zatrzymaj · \(Int(recorder.seconds)) z 15 s") : Text("Nagraj"),
                       lit: true)
                    .overlay(alignment: .bottomLeading) {
                        GeometryReader { proxy in
                            Rectangle().fill(.white.opacity(0.9))
                                .frame(width: proxy.size.width * recorder.seconds / Sound.longest, height: 3)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                        .opacity(recorder.recording ? 1 : 0)
                    }
                    .clipShape(Tile())
            }
            if !recorder.recording {
                Button { choosing = true } label: { source("folder.fill", Text("Z pliku")) }
                PhotosPicker(selection: $film, matching: .videos) { source("film.fill", Text("Z filmu w galerii")) }
            }
        }
        .buttonStyle(RailPress())
        .disabled(busy)
        .overlay { if busy { TrendyLoader(size: 34) } }
    }

    private func source(_ symbol: String, _ title: Text, lit: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).frame(width: 22)
            title.font(.heading(13)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .foregroundStyle(lit ? .white : Color.textPrimary)
        .padding(.horizontal, 16).frame(height: 56)
        .background(lit ? Color.brand : Color.ink.opacity(0.1), in: Tile())
        .contentShape(Tile())
        .opacity(busy ? 0.3 : 1)
    }

    private func record() {
        if recorder.recording { recorder.stop(); return }
        problem = nil
        Task {
            do {
                let allowed = try await recorder.start { url in bring { url } }
                if !allowed { problem = String(localized: "Włącz mikrofon dla Trendy w Ustawieniach iPhone’a.") }
            } catch { problem = CloudFailure.describe(error) }
        }
    }

    private func file(_ url: URL) {
        bring {
            // The file belongs to another app: a copy is made while we may read it.
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            let copy = SoundFile.newURL().deletingPathExtension().appendingPathExtension(url.pathExtension)
            try FileManager.default.copyItem(at: url, to: copy)
            return copy
        }
        if name.isEmpty { name = String(url.deletingPathExtension().lastPathComponent.prefix(Sound.nameLimit)) }
    }

    private func bring(_ fetch: @escaping () async throws -> URL) {
        problem = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                let source = try await fetch()
                defer { SoundFile.discard(source) }
                taken = try await SoundFile.take(source)
                start = 0
                play()
            } catch {
                problem = (error as? GalleryError)?.errorDescription ?? CloudFailure.describe(error)
            }
        }
    }

    // MARK: What was brought

    private func chosen(_ sound: (url: URL, length: Double)) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Button(action: play) { source("play.fill", Text("Posłuchaj")) }
                Button {
                    player?.stop()
                    SoundFile.discard(sound.url)
                    taken = nil
                } label: { source("arrow.counterclockwise", Text("Zmień")) }
            }
            if sound.length > Sound.longest {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Wybierz 15 sekund. Początek: \(Int(start)) s").font(.subheadline).monospacedDigit()
                    Slider(value: $start, in: 0...(sound.length - Sound.longest)) { moving in
                        if moving { player?.stop() } else { play() }
                    }
                    .tint(Color.brand)
                    .accessibilityLabel("Początek fragmentu")
                }
            }
            TextField("Nazwa dźwięku", text: $name, prompt: Text("Nazwa dźwięku").foregroundStyle(Color.textHint))
                .font(.body.weight(.semibold))
                .submitLabel(.done)
                .padding(.horizontal, 16).frame(height: 52)
                .background(Color.ink.opacity(0.1), in: Tile())
                .onChange(of: name) { _, now in if now.count > Sound.nameLimit { name = String(now.prefix(Sound.nameLimit)) } }
            Toggle(isOn: $mine) {
                Text("To mój dźwięk albo mam zgodę, żeby go użyć. Inni będą mogli dodać go do swoich postów.").font(.subheadline)
            }
            .tint(Color.brand)
            StageButton(title: "Dodaj dźwięk", busy: busy, action: add)
                .disabled(!mine || cleanName.isEmpty)
                .opacity(mine && !cleanName.isEmpty ? 1 : 0.45)
        }
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func play() {
        guard let taken else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        player?.stop()
        player = try? AVAudioPlayer(contentsOf: taken.url)
        player?.currentTime = start
        player?.play()
        let playing = player
        Task {
            try? await Task.sleep(for: .seconds(Sound.longest))
            playing?.stop()
        }
    }

    private func add() {
        guard let taken, !busy else { return }
        problem = nil
        busy = true
        player?.stop()
        Task {
            defer { busy = false }
            do {
                let cut = try await SoundFile.take(taken.url, from: start)
                defer { SoundFile.discard(cut.url) }
                let data = try Data(contentsOf: cut.url)
                guard data.count <= 1024 * 1024 else { throw LibraryError.incomplete }
                added(try await store.addSound(name: cleanName, length: cut.length, data: data))
                dismiss()
            } catch { problem = CloudFailure.describe(error) }
        }
    }
}
