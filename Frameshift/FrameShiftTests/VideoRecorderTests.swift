import AVFoundation
import Testing
@testable import FrameShift

private final class RecorderFixtureBundle {}

struct VideoRecorderTests {
    @Test func stoppingBeforeFirstFrameDoesNotSaveAnEmptyMovie() async throws {
        let prepared = ClipWriter(wide: false, front: false, started: {}, failed: {})
        let writer = try #require(prepared)
        let output: URL? = await withCheckedContinuation { continuation in
            writer.finish { continuation.resume(returning: $0) }
        }
        #expect(output == nil)
    }

    @Test(arguments: [false, true])
    func writesPortraitMovieWithSound(wide: Bool) async throws {
        let bundle = Bundle(for: RecorderFixtureBundle.self)
        let source = try #require(bundle.url(forResource: "RecorderFixture", withExtension: "mp4"))
        let asset = AVURLAsset(url: source)
        let reader = try AVAssetReader(asset: asset)
        let pictures = try await asset.loadTracks(withMediaType: .video)
        let sound = try await asset.loadTracks(withMediaType: .audio)
        let video = AVAssetReaderTrackOutput(track: try #require(pictures.first), outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        let audio = AVAssetReaderTrackOutput(track: try #require(sound.first), outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM
        ])
        reader.add(video)
        reader.add(audio)
        try #require(reader.startReading())
        let prepared = ClipWriter(wide: wide, front: wide, started: {}, failed: {})
        let writer = try #require(prepared)
        while let frame = video.copyNextSampleBuffer() {
            writer.append(frame, isVideo: true)
            for _ in 0..<3 {
                if let samples = audio.copyNextSampleBuffer() {
                    writer.append(samples, isVideo: false)
                }
            }
            try await Task.sleep(for: .milliseconds(66))
        }
        let output: URL? = await withCheckedContinuation { continuation in
            writer.finish { continuation.resume(returning: $0) }
        }
        let url = try #require(output)
        defer { try? FileManager.default.removeItem(at: url) }
        let movie = AVURLAsset(url: url)
        let tracks = try await movie.loadTracks(withMediaType: .video)
        let track = try #require(tracks.first)
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let portrait = CGRect(origin: .zero, size: size).applying(transform)
        #expect(portrait.width == 1080)
        #expect(portrait.height == (wide ? 1920 : 1440))
        let audioTracks = try await movie.loadTracks(withMediaType: .audio)
        #expect(audioTracks.count == 1)
    }
}
