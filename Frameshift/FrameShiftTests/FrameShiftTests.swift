//
//  FrameShiftTests.swift
//  FrameShiftTests
//
//  Created by Anirudh Kamath on 6/27/26.
//

import Foundation
import Testing
@testable import FrameShift

struct FrameShiftTests {

    @MainActor @Test func firstLaunchPrioritizesSelectedReference() {
        let pending = SampleReferencePack.assetNames.map { _ in UUID() }
        let selected = pending.last
        let index = AppState.nextAnalysisIndex(pending: pending, selected: selected, camera: true)
        #expect(index == pending.indices.last)
    }

    @MainActor @Test func cameraPausesUnrelatedAnalysisUntilGalleryReturns() {
        let pending = [UUID(), UUID()]
        let ready = UUID()
        #expect(AppState.nextAnalysisIndex(pending: pending, selected: ready, camera: true) == nil)
        #expect(AppState.nextAnalysisIndex(pending: pending, selected: nil, camera: true) == nil)
        #expect(AppState.nextAnalysisIndex(pending: pending, selected: ready, camera: false) == 0)
        #expect(AppState.nextAnalysisIndex(pending: [], selected: ready, camera: false) == nil)
    }

    @MainActor @Test func switchingReferencesReordersPendingAnalysis() {
        let pending = [UUID(), UUID(), UUID()]
        #expect(AppState.nextAnalysisIndex(pending: pending, selected: pending[2], camera: true) == 2)
        #expect(AppState.nextAnalysisIndex(pending: pending, selected: pending[1], camera: true) == 1)
    }
}
