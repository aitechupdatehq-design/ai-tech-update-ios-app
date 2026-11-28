import XCTest

/// App Store screenshot capture for AI Tech Update.
///
/// Driven by the "Screenshots" GitHub Actions workflow (.github/workflows/
/// screenshots.yml) on an iPhone 16 Pro Max simulator — 1320 x 2868 px,
/// the 6.9" size App Store Connect asks for. Each screen is saved as a
/// named XCTAttachment in the .xcresult bundle; the workflow exports the
/// attachments and renames them to 01-home.png, 02-videos.png, etc.
///
/// The app is feed-first with a bundled fallback, so every screen renders
/// real story content with or without network access.
final class ScreenshotTests: XCTestCase {

    override func setUpWithError() throws {
        // Stop at the first failure so a broken run never produces a
        // half-set of screenshots that look complete.
        continueAfterFailure = false
    }

    private func capture(_ app: XCUIApplication, name: String) {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        // Deterministic route: also write the PNG straight to the folder
        // the workflow passes in (TEST_RUNNER_SCREENSHOT_DIR), so the
        // screenshots exist as plain files even if xcresult attachment
        // export finds nothing. Never fail the test over a write error.
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"],
           !dir.isEmpty {
            let folder = URL(fileURLWithPath: dir)
            let url = folder.appendingPathComponent(name + ".png")
            do {
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true)
                try shot.pngRepresentation.write(to: url)
                print("Wrote screenshot file: \(url.path)")
            } catch {
                print("Screenshot file write failed for \(name): \(error)")
            }
        }
    }

    /// If the first-launch walkthrough is on screen, dismiss it with its
    /// Skip button. (The launch argument alone proved unreliable in CI —
    /// the walkthrough was still up on the Nov 28 runs — so the tests now
    /// handle it directly.)
    private func dismissWalkthroughIfShown(_ app: XCUIApplication) {
        // The splash overlay sits on top for the first ~1.5 seconds.
        Thread.sleep(forTimeInterval: 2.5)
        let skip = app.buttons["Skip"]
        guard skip.waitForExistence(timeout: 5) else { return }
        // The walkthrough's Skip button can report as not hittable in the
        // simulator even while it is on screen (run 6's log: the tab taps
        // synthesized straight through the overlay and the walkthrough
        // never moved), so do not gate on isHittable: try the element tap,
        // then fall back to tapping where Skip sits (bottom-left).
        skip.tap()
        Thread.sleep(forTimeInterval: 1)
        if skip.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.93)).tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
    }

    func testCaptureAppStoreScreenshots() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-hasCompletedSetup", "YES"]
        app.launchEnvironment["UITEST_SCREENSHOTS"] = "1"
        app.launch()
        dismissWalkthroughIfShown(app)

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20),
                      "Tab bar never appeared after launch")
        // Let the live feed (or the bundled fallback) settle on screen.
        Thread.sleep(forTimeInterval: 3)
        capture(app, name: "01-home")

        tabBar.buttons["Watch"].tap()
        Thread.sleep(forTimeInterval: 3)
        capture(app, name: "02-videos")

        tabBar.buttons["Read"].tap()
        Thread.sleep(forTimeInterval: 2)
        capture(app, name: "03-articles")

        // Article cards combine their contents into one accessibility
        // element labelled "<title>. Label: <label>. <byline>" — that
        // "Label:" marker is unique to the cards (the category chips and
        // tab bar never contain it), so this reliably finds the first
        // article without depending on any story's exact title.
        let card = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "Label:"))
            .firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10),
                      "No article card found on the Read tab")
        if !card.isHittable {
            app.swipeUp()
        }
        card.tap()
        Thread.sleep(forTimeInterval: 2)
        capture(app, name: "04-detail")
    }

    /// Opens the first video on the Watch tab and captures the player, so a
    /// run proves the YouTube embed actually loads in the app (thumbnail
    /// and play button rendered by YouTube), then taps the player and
    /// captures again to show it responding. Kept as its own test so a
    /// player problem can never take the App Store set down with it.
    func testCapturePlayerScreenshot() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-hasCompletedSetup", "YES"]
        app.launchEnvironment["UITEST_SCREENSHOTS"] = "1"
        app.launch()
        dismissWalkthroughIfShown(app)

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 20),
                      "Tab bar never appeared after launch")
        Thread.sleep(forTimeInterval: 2)

        tabBar.buttons["Watch"].tap()
        Thread.sleep(forTimeInterval: 3)

        // Video cards combine into one accessibility element labelled
        // "<title>. Published <date>. Duration ..." — "Published" is the
        // marker (article cards use "Label:" instead).
        let card = app.buttons
            .matching(NSPredicate(format: "label CONTAINS %@", "Published"))
            .firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10),
                      "No video card found on the Watch tab")
        if !card.isHittable {
            app.swipeUp()
        }
        card.tap()
        // Give the embed time to load YouTube's player page.
        Thread.sleep(forTimeInterval: 6)
        capture(app, name: "05-player")

        // Tap the middle of the player (top area of the detail screen) to
        // start playback, then capture whatever state it reaches.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22)).tap()
        Thread.sleep(forTimeInterval: 4)
        capture(app, name: "06-playing")
    }
}
