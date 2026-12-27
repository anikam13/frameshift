import XCTest

/// Flow tests for the redesigned shell. Every test runs on in-memory data
/// (`-uitest-seed-references`: curated set + one import, no disk writes).
/// Tours are switched off through the launch-argument defaults domain,
/// which never persists, unless a test is about the tour.
final class FrameShiftUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(tours: Bool = false, session: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        let done = tours ? "NO" : "YES"
        app.launchArguments = [
            "-uitest-seed-references",
            "-frameshift.tour.explore.done", done,
            "-frameshift.tour.camera.done", done,
            "-frameshift.welcome.done", "YES",
        ]
        if session {
            app.launchArguments += ["-preview-seed-session", "-frameshift.simCamera", "SampleRefBeachWalk"]
        }
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any)[label].firstMatch
    }

    @MainActor
    func testVideoControlFitsBetweenShutterAndFlip() {
        let app = launch(session: true)
        let resume = app.buttons["Resume Camera"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        let video = app.buttons["Record video"]
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        let shutter = element(app, "Shutter")
        let flip = app.buttons["Switch camera"]
        XCTAssertGreaterThanOrEqual(video.frame.width, 44)
        XCTAssertGreaterThanOrEqual(video.frame.minX, shutter.frame.maxX)
        XCTAssertLessThanOrEqual(video.frame.maxX, flip.frame.minX)
        XCTAssertEqual(shutter.frame.midX, app.frame.midX, accuracy: 1)
    }

    @MainActor
    func testSwipeDownFromSessionReturnsToCamera() {
        let app = launch(session: true)
        let resume = app.buttons["Resume Camera"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        let thumbnail = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Photos from this session")
        ).firstMatch
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 5))
        thumbnail.tap()
        let select = app.buttons["Select"]
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        select.tap()
        let grid = app.scrollViews["sessionGalleryGrid"]
        grid.swipeDown()
        XCTAssertTrue(app.buttons["Cancel"].exists)
        app.buttons["Cancel"].tap()
        let back = app.buttons["Back to Camera"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        grid.swipeDown()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5))
        XCTAssertTrue(grid.waitForNonExistence(timeout: 5))
        XCTAssertTrue(thumbnail.isHittable)
    }

    @MainActor
    func testScrollingInSelectModeSelectsNothing() {
        let app = launch(session: true)
        let resume = app.buttons["Resume Camera"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        let thumbnail = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Photos from this session")
        ).firstMatch
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 5))
        thumbnail.tap()
        let select = app.buttons["Select"]
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        select.tap()
        let grid = app.scrollViews["sessionGalleryGrid"]
        let selected = grid.descendants(matching: .any)
            .matching(NSPredicate(format: "isSelected == true"))

        // Straight and slightly diagonal scrolls that start on tiles.
        grid.swipeUp()
        grid.swipeDown()
        let start = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
        start.press(forDuration: 0.05,
                    thenDragTo: grid.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.25)))
        start.press(forDuration: 0.05,
                    thenDragTo: grid.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)))
        XCTAssertEqual(selected.count, 0)

        // A clearly sideways drag across a row still selects.
        let rowStart = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.1))
        rowStart.press(forDuration: 0.05,
                       thenDragTo: grid.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.1)))
        XCTAssertGreaterThan(selected.count, 0)
    }

    @MainActor
    func testLaunchesToGalleryHome() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["FrameShift"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Explore"].exists)
        XCTAssertTrue(app.buttons["Yours"].exists)
        // No session yet → no Resume Camera (D-4).
        XCTAssertFalse(app.buttons["Resume Camera"].exists)
    }

    @MainActor
    func testYoursShowsImports() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Yours"].waitForExistence(timeout: 5))
        app.buttons["Yours"].tap()
        XCTAssertTrue(element(app, "Your reference").waitForExistence(timeout: 3))
        XCTAssertFalse(element(app, "Curated reference").exists)
    }

    @MainActor
    func testSwipingFromScrolledExploreShowsFirstImport() {
        let app = launch()
        let yours = app.buttons["Yours"]
        XCTAssertTrue(yours.waitForExistence(timeout: 5))
        app.swipeUp()
        app.swipeLeft()
        let firstImport = element(app, "Your reference")
        XCTAssertTrue(firstImport.waitForExistence(timeout: 5))
        XCTAssertTrue(firstImport.wait(for: \.isHittable, toEqual: true, timeout: 3))
        XCTAssertGreaterThanOrEqual(firstImport.frame.minY, yours.frame.maxY)
    }

    @MainActor
    func testExploreTourStepsThrough() throws {
        let app = launch(tours: true)
        XCTAssertTrue(app.staticTexts["Pick a photo"].waitForExistence(timeout: 5))
        app.buttons["Next"].tap()
        XCTAssertTrue(app.staticTexts["Or use your own"].waitForExistence(timeout: 3))
        app.buttons["Got It"].tap()
        XCTAssertTrue(app.staticTexts["Or use your own"].waitForNonExistence(timeout: 3))
    }

    @MainActor
    func testPreviewOpensWithRecreateAndGoesBack() throws {
        let app = launch()
        let tile = element(app, "Curated reference")
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        XCTAssertTrue(app.buttons["Recreate"].waitForExistence(timeout: 3))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Recreate"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["FrameShift"].exists)
    }

    @MainActor
    func testSettingsAndStorage() throws {
        let app = launch()
        // iOS 18 also exposes a nested More button under the camera menu.
        let menus = app.buttons.matching(identifier: "More")
        XCTAssertTrue(menus.firstMatch.waitForExistence(timeout: 5))
        let galleryMenu = try XCTUnwrap(menus.allElementsBoundByIndex.first { $0.isHittable })
        galleryMenu.tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Permissions"].waitForExistence(timeout: 3))
        app.buttons["Storage"].tap()
        XCTAssertTrue(app.staticTexts["Stored by FrameShift"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Clear Imported References"].exists)
        XCTAssertFalse(app.buttons["Clear Captured Copies"].exists)
    }

    @MainActor
    func testCameraExplanationNotNowReturnsToGallery() throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .camera)
        app.launchArguments = [
            "-uitest-seed-references", "-preview-seed-session",
            "-frameshift.tour.explore.done", "YES",
            "-frameshift.tour.camera.done", "YES",
            "-frameshift.welcome.done", "YES",
        ]
        app.launch()
        // An active session shows Resume Camera (D-4).
        let resume = app.buttons["Resume Camera"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        resume.tap()
        XCTAssertTrue(app.staticTexts["Enable your camera"].waitForExistence(timeout: 3))
        app.buttons["Not Now"].tap()
        XCTAssertTrue(app.staticTexts["FrameShift"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
