//
//  youtube_no_adsUITests.swift
//  youtube-no-adsUITests
//
//  Created by Artur on 02.12.2026.
//

import XCTest

final class youtube_no_adsUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testProbeKeepsPlayingAfterBackground() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-PlaybackProbe"]
        app.launch()

        let status = app.staticTexts["ynoads-probe-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 25))

        let playing = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "playing", "fs=1"),
            object: status
        )
        XCTAssertEqual(XCTWaiter().wait(for: [playing], timeout: 20), .completed)

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertNotEqual(app.state, .notRunning)

        app.activate()
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        let back = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "fs=1"),
            object: status
        )
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 10), .completed)
    }

    @MainActor
    func testNativeFullscreenSurvivesBackground() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-NativeFullscreen"]
        app.launch()

        let status = app.staticTexts["ynoads-probe-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 25))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()

        let fullscreen = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "fs=1"),
            object: status
        )
        XCTAssertEqual(XCTWaiter().wait(for: [fullscreen], timeout: 15), .completed)

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        XCTAssertNotEqual(app.state, .notRunning)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
