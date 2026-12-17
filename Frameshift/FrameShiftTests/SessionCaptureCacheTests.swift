import UIKit
import Testing
@testable import FrameShift

/// Session restore after iOS closes the app (D-2, D-25). Serialized: the
/// cache lives in one shared Caches folder.
@Suite(.serialized)
struct SessionCaptureCacheTests {

    private func jpeg() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 60)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 60))
        }.jpegData(compressionQuality: 0.8)!
    }

    private func writeSession(lastCaptureAt: Date, ids: [UUID], withImages: [UUID]) -> SessionCaptureCache {
        let cache = SessionCaptureCache()
        cache.removeAll()
        for id in withImages { cache.saveImageData(jpeg(), id: id) }
        cache.saveManifest(.init(
            lastCaptureAt: lastCaptureAt,
            shots: ids.map { .init(id: $0, capturedAt: lastCaptureAt, referenceID: nil, burstID: nil, isBurstBest: false) }
        ))
        return cache
    }

    @Test func openSessionComesBackAfterRelaunch() {
        let ids = [UUID(), UUID()]
        let cache = writeSession(lastCaptureAt: Date().addingTimeInterval(-60), ids: ids, withImages: ids)
        let restored = cache.restoreOpenSession(limit: 30 * 60)
        #expect(restored?.shots.map(\.shot.id) == ids)
        #expect(cache.loadFullImage(id: ids[0]) != nil)
        cache.removeAll()
    }

    @Test func staleSessionIsClearedOnLaunch() {
        let id = UUID()
        let cache = writeSession(lastCaptureAt: Date().addingTimeInterval(-31 * 60), ids: [id], withImages: [id])
        #expect(cache.restoreOpenSession(limit: 30 * 60) == nil)
        #expect(cache.loadFullImage(id: id) == nil)
    }

    @Test func shotsWhoseFilesWerePurgedAreDropped() {
        let kept = UUID(), purged = UUID()
        let cache = writeSession(lastCaptureAt: Date(), ids: [kept, purged], withImages: [kept])
        let restored = cache.restoreOpenSession(limit: 30 * 60)
        #expect(restored?.shots.map(\.shot.id) == [kept])
        cache.removeAll()
    }

    @Test func photosAssetIDSurvivesRestore() {
        let id = UUID()
        let cache = SessionCaptureCache()
        cache.removeAll()
        cache.saveImageData(jpeg(), id: id)
        cache.saveManifest(.init(
            lastCaptureAt: Date(),
            shots: [.init(id: id, capturedAt: Date(), referenceID: nil, burstID: nil,
                          isBurstBest: false, photosAssetID: "ABC/L0/001")]
        ))
        #expect(cache.restoreOpenSession(limit: 30 * 60)?.shots.first?.shot.photosAssetID == "ABC/L0/001")
        cache.removeAll()
    }

    /// Manifests written before Delete (1.2) have no asset id and must still load.
    @Test func legacyManifestWithoutAssetIDDecodes() throws {
        let json = #"{"lastCaptureAt":0,"shots":[{"id":"\#(UUID().uuidString)","capturedAt":0,"isBurstBest":false}]}"#
        let manifest = try JSONDecoder().decode(SessionCaptureCache.Manifest.self, from: Data(json.utf8))
        #expect(manifest.shots.first?.photosAssetID == nil)
    }

    @Test func noManifestMeansNoSession() {
        let cache = SessionCaptureCache()
        cache.removeAll()
        cache.saveImageData(jpeg(), id: UUID())   // orphan file
        #expect(cache.restoreOpenSession(limit: 30 * 60) == nil)
    }

    @MainActor @Test func quickLaunchShowsPendingShotsAndMergesRestoredSession() async throws {
        let previous = UUID()
        let cache = writeSession(lastCaptureAt: Date().addingTimeInterval(-60),
                                 ids: [previous], withImages: [previous])
        defer { cache.removeAll() }
        let state = AppState()
        let image = try #require(UIImage(data: jpeg()))
        let now = Date()
        // Simulate callbacks arriving in reverse shutter order.
        let second = state.insertCapturedShot(display: image, full: image, referenceID: nil,
                                              burstID: nil, capturedAt: now) { _ in .saved(assetID: "2") }
        let first = state.insertCapturedShot(display: image, full: image, referenceID: nil,
                                             burstID: nil, capturedAt: now.addingTimeInterval(-1)) { _ in
            .saved(assetID: "1")
        }
        #expect(state.sessionShots.map(\.id) == [second, first])
        #expect(state.sessionSavedCount == 0)
        #expect(state.savingIDs.count == 2)
        await state.waitForSave(id: first)
        await state.waitForSave(id: second)
        #expect(state.savingIDs.isEmpty)
        #expect(state.sessionSavedCount == 3)
        let restored = cache.restoreOpenSession(limit: 1800)
        #expect(restored?.shots.map(\.shot.id) == [second, first, previous])
    }

    @MainActor @Test func failedPhotoIsNeverCountedAsSaved() async throws {
        let cache = SessionCaptureCache()
        cache.removeAll()
        defer { cache.removeAll() }
        let state = AppState()
        let image = try #require(UIImage(data: jpeg()))
        let id = state.insertCapturedShot(display: image, full: image, referenceID: nil,
                                          burstID: nil) { _ in .failed }
        await state.waitForSave(id: id)
        #expect(state.failedSaveShotID == id)
        #expect(state.sessionSavedCount == 0)
        #expect(state.savingIDs.isEmpty)
        #expect(cache.loadFullImage(id: id) != nil)
    }

    @MainActor @Test func deniedAndFailedSavesCanBothBeRecovered() async throws {
        let cache = SessionCaptureCache()
        cache.removeAll()
        defer { cache.removeAll() }
        let state = AppState()
        let image = try #require(UIImage(data: jpeg()))
        let first = state.insertCapturedShot(display: image, full: image, referenceID: nil,
                                             burstID: nil) { _ in .deniedOrRestricted }
        let second = state.insertCapturedShot(display: image, full: image, referenceID: nil,
                                              burstID: nil) { _ in .failed }
        await state.waitForSave(id: first)
        await state.waitForSave(id: second)
        #expect(state.photoLibraryDeniedNoticeVisible)
        #expect(state.sessionSavedCount == 0)
        for _ in 0..<2 {
            let id = try #require(state.failedSaveShotID)
            state.retryFailedSave { _ in .saved(assetID: id.uuidString) }
            #expect(state.savingIDs.contains(id))
            await state.waitForSave(id: id)
        }
        #expect(state.failedSaveShotID == nil)
        #expect(!state.photoLibraryDeniedNoticeVisible)
        #expect(Set(state.sessionShotIDs) == [first, second])
        #expect(cache.restoreOpenSession(limit: 1800)?.shots.count == 2)
    }
}
