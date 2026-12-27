import Combine
import AVFoundation
import SwiftUI

/// Both sample delegates and start/finish run on CameraService.videoQueue.
nonisolated final class ClipWriter: @unchecked Sendable {
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput
    private var firstFrame: CMTime?
    private var started: (@Sendable () -> Void)?
    private var failed: (@Sendable () -> Void)?

    init?(wide: Bool, front: Bool, started: @escaping @Sendable () -> Void,
          failed: @escaping @Sendable () -> Void) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        guard let file = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return nil }
        writer = file
        let width = wide ? 1920 : 1440
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width, AVVideoHeightKey: 1080,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill
        ])
        // Native sensor buffers are landscape. Match the portrait preview,
        // including the mirrored front camera, without rotating each frame.
        video.transform = front
            ? CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
            : CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000
        ])
        self.started = started
        self.failed = failed
        video.expectsMediaDataInRealTime = true
        audio.expectsMediaDataInRealTime = true
        guard file.canAdd(video) else { return nil }
        file.add(video)
        guard file.canAdd(audio) else { return nil }
        file.add(audio)
        guard file.startWriting() else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    func append(_ sample: CMSampleBuffer, isVideo: Bool) {
        guard failed != nil, CMSampleBufferDataIsReady(sample) else { return }
        guard writer.status == .writing else { fail(); return }
        let time = CMSampleBufferGetPresentationTimeStamp(sample)
        if firstFrame == nil {
            guard isVideo else { return }
            writer.startSession(atSourceTime: time)
            firstFrame = time
        }
        guard let firstFrame, time >= firstFrame else { return }
        let input = isVideo ? video : audio
        guard input.isReadyForMoreMediaData else { return }
        guard input.append(sample) else { fail(); return }
        if isVideo {
            started?()
            started = nil
        }
    }

    func abortStartup() {
        fail()
        finish { _ in }
    }

    private func fail() {
        failed?()
        failed = nil
    }

    func finish(_ completion: @escaping @Sendable (URL?) -> Void) {
        let url = writer.outputURL
        guard started == nil, failed != nil, writer.status == .writing else {
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: url)
            completion(nil)
            return
        }
        video.markAsFinished()
        audio.markAsFinished()
        writer.finishWriting { [self] in
            if writer.status == .completed {
                completion(url)
            } else {
                try? FileManager.default.removeItem(at: url)
                completion(nil)
            }
        }
    }
}

@MainActor
final class VideoRecorder: ObservableObject {
    enum Phase: Equatable {
        case idle, preparing, recording(Date), saving
    }
    @Published private(set) var phase: Phase = .idle
    @Published var failedURL: URL?
    private var startup: Task<Void, Never>?
    private var camera: CameraService?
    private var state: AppState?
    private var attempt = UUID()

    func start(camera: CameraService, state: AppState, wide: Bool, front: Bool) {
        guard phase == .idle, failedURL == nil else { return }
        self.camera = camera
        self.state = state
        phase = .preparing
        let id = UUID()
        attempt = id
        startup = Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard !Task.isCancelled else { return }
            guard allowed else {
                state.showTransientNotice("Allow microphone access in Settings to record video")
                phase = .idle
                return
            }
            // Encoder setup can block. Keep the camera controls responsive.
            let started: @Sendable () -> Void = { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.attempt == id, self.phase == .preparing else { return }
                    self.phase = .recording(Date())
                }
            }
            let failed: @Sendable () -> Void = { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.attempt == id else { return }
                    self.stop()
                }
            }
            let prepared = await Task.detached(priority: .userInitiated) {
                ClipWriter(wide: wide, front: front, started: started, failed: failed)
            }.value
            guard !Task.isCancelled, attempt == id else {
                prepared?.finish { _ in }
                return
            }
            guard let writer = prepared else {
                state.showTransientNotice("Couldn’t start video recording")
                phase = .idle
                return
            }
            camera.beginClip(writer)
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled && phase == .preparing { stop() }
        }
    }

    func stop() {
        guard let camera, phase != .idle, phase != .saving else { return }
        startup?.cancel()
        startup = nil
        phase = .saving
        let background = CaptureBackgroundTime()
        Task {
            defer { background.finish() }
            guard let url = await camera.endClip() else {
                state?.showTransientNotice("No video was recorded")
                phase = .idle
                return
            }
            await save(url)
        }
    }

    func retry() {
        guard let url = failedURL else { return }
        failedURL = nil
        phase = .saving
        let background = CaptureBackgroundTime()
        Task {
            defer { background.finish() }
            await save(url)
        }
    }

    func discard() {
        if let failedURL { try? FileManager.default.removeItem(at: failedURL) }
        failedURL = nil
    }

    private func save(_ url: URL) async {
        switch await PhotoLibrarySaver.saveVideo(url) {
        case .saved:
            try? FileManager.default.removeItem(at: url)
            state?.showTransientNotice("Video saved to Photos")
        case .failed, .deniedOrRestricted:
            failedURL = url
        }
        phase = .idle
    }
}
