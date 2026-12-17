//
//  FrameShiftTests.swift
//  FrameShiftTests
//
//  Created by Anirudh Kamath on 6/27/26.
//

import Foundation
import CoreImage
import CoreVideo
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

    @MainActor @Test func qrLinksRequireWebSchemeAndNoCredentials() {
        let web = "https://example.org/photo?id=42"
        #expect(QRLink.webURL(web)?.absoluteString == web)
        #expect(QRLink.webURL("http://example.org") != nil)
        for text in ["hello", "javascript:alert(1)", "custom://open", "https:///path",
                     "https://example.org@other.example", "file:///tmp/test"] {
            #expect(QRLink.webURL(text) == nil)
        }
    }

    @MainActor @Test func decodeGeneratedQRCode() throws {
        let text = "FrameShift QR test"
        let generator = try #require(CIFilter(name: "CIQRCodeGenerator"))
        generator.setValue(Data(text.utf8), forKey: "inputMessage")
        let code = try #require(generator.outputImage)
        let scale = floor(400 / code.extent.width)
        let scaled = code.samplingNearest().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let image = scaled.transformed(by: CGAffineTransform(translationX: 50, y: 50))
            .composited(over: CIImage(color: .white))
            .cropped(to: CGRect(x: 0, y: 0, width: 512, height: 512))
        var output: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, 512, 512, kCVPixelFormatType_32BGRA,
                                         [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &output)
        try #require(status == kCVReturnSuccess)
        let buffer = try #require(output)
        // Render in software so the headless simulator doesn't depend on Metal.
        let context = CIContext(options: [.useSoftwareRenderer: true])
        context.render(image, to: buffer, bounds: image.extent, colorSpace: CGColorSpaceCreateDeviceRGB())
        let result = try QRDecoder.decode(buffer)
        #expect(result == text)
    }
}
