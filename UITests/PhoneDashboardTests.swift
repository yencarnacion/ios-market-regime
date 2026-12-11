import XCTest

final class PhoneDashboardTests: XCTestCase {
    override func setUp() { super.setUp(); continueAfterFailure = false }

    func testDemoNavigationAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-marketServerURL", "", "-speakRegime", "NO", "-rotateOverview", "NO"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Demo data"].waitForExistence(timeout: 10))
        app.buttons["openRegime"].tap()
        XCTAssertTrue(app.navigationBars["Regime"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Evidence"].exists)
        app.tabBars.buttons["Markets"].tap()
        app.buttons["Sectors"].tap()
        XCTAssertTrue(app.staticTexts["Sector performance"].waitForExistence(timeout: 3))
        app.buttons["Breadth"].tap()
        XCTAssertTrue(app.staticTexts["Advancing"].waitForExistence(timeout: 3))
        app.buttons["Indices"].tap()
        XCTAssertTrue(app.staticTexts["Spot volatility"].waitForExistence(timeout: 3))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Connect to server"].waitForExistence(timeout: 3))
        app.tabBars.buttons["Chart"].tap()
        XCTAssertTrue(app.staticTexts["Chart needs a live connection"].waitForExistence(timeout: 3))
    }

    private let sectorNames = ["Communication services", "Consumer discretionary", "Consumer staples", "Energy",
                               "Financials", "Health care", "Industrials", "Materials", "Real estate", "Technology", "Utilities"]

    private func assertFullSectorList(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let found = sectorNames.filter { name in
            app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", name)).firstMatch.exists
        }
        XCTAssertEqual(found, sectorNames, file: file, line: line)
    }

    func testAllSectorsOnOverviewAndMarkets() {
        let app = XCUIApplication()
        app.launchArguments = ["-marketServerURL", "", "-rotateOverview", "NO"]
        app.launch()
        app.buttons["Next card"].tap()
        assertFullSectorList(in: app)
        app.tabBars.buttons["Markets"].tap()
        app.buttons["Sectors"].tap()
        assertFullSectorList(in: app)
    }

    func testLiveOverviewOpensSectorChart() throws {
        guard let address = ProcessInfo.processInfo.environment["MARKET_IPHONE_LIVE_URL"] else { throw XCTSkip("Requires Ethan.") }
        let app = XCUIApplication()
        app.launchArguments = ["-marketServerURL", address, "-rotateOverview", "NO", "-speakRegime", "NO"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 25))
        app.buttons["Next card"].tap()
        assertFullSectorList(in: app)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Live overview sectors"; shot.lifetime = .keepAlways; add(shot)
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Financials")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["XLF"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["tickerCandlePlot"].firstMatch.waitForExistence(timeout: 25))
    }

    func testVideoCanBeDisabledIndependentlyAndStaysOff() throws {
        guard let address = ProcessInfo.processInfo.environment["MARKET_IPHONE_LIVE_URL"] else { throw XCTSkip("Live Overview needs a server.") }
        let app = XCUIApplication()
        app.launchArguments = ["-marketServerURL", address, "-rotateOverview", "NO"]
        func scrollTo(_ element: XCUIElement) {
            for _ in 0..<6 where !element.isHittable { app.swipeUp() }
        }
        func openVideoSettings() -> XCUIElement {
            app.tabBars.buttons["Settings"].tap()
            let control = app.switches["videoEnabled"]
            scrollTo(control)
            return control
        }
        func toggle(_ control: XCUIElement) {
            control.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        app.launch()
        var control = openVideoSettings()
        if control.value as? String == "0" { toggle(control) }
        XCTAssertEqual(control.value as? String, "1")
        toggle(control)
        XCTAssertEqual(control.value as? String, "0")
        XCTAssertFalse(app.switches["Live video audio"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Unmute video"].exists)
        XCTAssertFalse(app.buttons["Mute video"].exists)
        control = openVideoSettings()
        XCTAssertEqual(control.value as? String, "0")
        XCTAssertTrue(app.switches["English market alerts"].isEnabled)
        toggle(control)
        XCTAssertEqual(control.value as? String, "1")
        XCTAssertTrue(app.switches["Live video audio"].exists)
        app.tabBars.buttons["Overview"].tap()
        let unmute = app.buttons["Unmute video"]
        let mute = app.buttons["Mute video"]
        for _ in 0..<6 where !unmute.isHittable && !mute.isHittable { app.swipeUp() }
        XCTAssertTrue(unmute.isHittable || mute.isHittable)
    }

    func testLiveVideoRendersFromNetBirdRelay() throws {
        guard let peer = ProcessInfo.processInfo.environment["MARKET_IPHONE_NETBIRD_URL"] else {
            throw XCTSkip("Set TEST_RUNNER_MARKET_IPHONE_NETBIRD_URL to verify real relayed video.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-marketServerURL", peer, "-netBirdServerURL", peer, "-liveVideoEnabled", "YES",
                               "-mobileVideoMode", "720p", "-liveVideoMuted", "YES", "-speakRegime", "NO"]
        app.launch()
        let surface = app.descendants(matching: .any)["liveVideoSurface"].firstMatch
        for _ in 0..<5 where !surface.isHittable { app.swipeUp() }
        let rendered = NSPredicate(format: "label == %@ AND value == %@", "Live video playing", "Ethan relay")
        let first = XCTNSPredicateExpectation(predicate: rendered, object: surface)
        XCTAssertEqual(XCTWaiter.wait(for: [first], timeout: 35), .completed)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Decoded video via Ethan"; shot.lifetime = .keepAlways; add(shot)
        let end = Date().addingTimeInterval(16)
        while Date() < end {
            RunLoop.current.run(until: Date().addingTimeInterval(2))
            XCTAssertEqual(surface.label, "Live video playing")
            XCTAssertEqual(surface.value as? String, "Ethan relay")
        }
    }

    func testAdjustLipSyncFromLiveVideo() {
        let app = XCUIApplication()
        app.launchArguments = ["-marketServerURL", "10.17.17.98:8080", "-liveVideoEnabled", "YES", "-liveVideoMuted", "YES"]
        app.launch()
        let disclosure = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Lip sync")).firstMatch
        for _ in 0..<8 where !disclosure.isHittable { app.swipeUp() }
        XCTAssertTrue(disclosure.isHittable)
        disclosure.tap()
        let early = app.buttons["Sound is early"], late = app.buttons["Sound is late"]
        let reset = app.buttons["Reset to zero"]
        for _ in 0..<3 where !early.isHittable { app.swipeUp() }
        if reset.isEnabled { reset.tap() }
        early.tap()
        XCTAssertTrue(disclosure.label.contains("50 ms later"))
        late.tap()
        XCTAssertTrue(disclosure.label.contains("No adjustment"))
        late.tap()
        XCTAssertTrue(disclosure.label.contains("50 ms earlier"))
        reset.tap()
        XCTAssertTrue(disclosure.label.contains("No adjustment"))
        XCTAssertTrue(app.buttons["Unmute video"].exists)
    }

    func testManualOverviewCardsKeepTheirHeightAtLargeTextSize() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-marketServerURL", "", "-rotateOverview", "NO",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        app.launch()
        let next = app.buttons["Next card"], following = app.staticTexts["Spot volatility"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        let original = following.frame.minY - next.frame.minY
        for title in ["Sectors", "Breadth", "Benchmarks"] {
            next.tap()
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 3))
            XCTAssertEqual(following.frame.minY - next.frame.minY, original, accuracy: 1)
        }
    }

    func testLiveVideoStaysInPlaceDuringOverviewRotation() throws {
        guard let peer = ProcessInfo.processInfo.environment["MARKET_IPHONE_NETBIRD_URL"] else {
            throw XCTSkip("Requires Ethan's live overview and video relay.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-marketServerURL", peer, "-netBirdServerURL", peer,
                               "-rotateOverview", "YES", "-rotationSeconds", "3",
                               "-liveVideoEnabled", "YES", "-liveVideoMuted", "YES",
                               "-mobileVideoMode", "720p", "-speakRegime", "NO"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 25))
        let player = app.descendants(matching: .any)["liveVideoSurface"].firstMatch
        let picture = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Live video playing"), object: player)
        XCTAssertEqual(XCTWaiter.wait(for: [picture], timeout: 35), .completed)
        app.swipeUp()
        let deadline = Date().addingTimeInterval(12)
        var positions: [CGFloat] = []
        var titles = Set<String>()
        while Date() < deadline {
            let frame = player.frame
            positions.append(frame.minY)
            for title in ["Benchmarks", "Sectors", "Breadth"] where app.staticTexts[title].exists {
                titles.insert(title)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        let travel = try XCTUnwrap(positions.max()) - (try XCTUnwrap(positions.min()))
        print("Video top samples: " + positions.description + "; observed cards: " + titles.sorted().description)
        XCTAssertLessThanOrEqual(travel, 1, "Overview moved the video by " + String(describing: travel) + " points without a gesture")
        XCTAssertEqual(titles, Set(["Benchmarks", "Sectors", "Breadth"]))
        XCTAssertTrue(player.isHittable)
        // The relay can briefly rebuffer. Recovering playback must also leave the viewport in place.
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Live video playing"), object: player)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 25), .completed)
        XCTAssertEqual(player.frame.minY, try XCTUnwrap(positions.first), accuracy: 1)
    }

    func testLiveChartAndIndependentMute() throws {
        guard let address = ProcessInfo.processInfo.environment["MARKET_IPHONE_LIVE_URL"] else { throw XCTSkip("Set TEST_RUNNER_MARKET_IPHONE_LIVE_URL to test against a running server.") }
        let app = XCUIApplication()
        app.launchArguments = ["-marketServerURL", address, "-chartTicker", "SPY", "-speakRegime", "NO", "-rotateOverview", "NO"]
        app.launch()
        let permission = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if permission.waitForExistence(timeout: 2) {
            let allow = permission.buttons["Allow"]
            if allow.exists { allow.tap() }
        }
        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 25))
        let overview = XCTAttachment(screenshot: app.screenshot()); overview.name = "Live iPhone overview"; overview.lifetime = .keepAlways; add(overview)
        app.tabBars.buttons["Chart"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["tickerCandlePlot"].firstMatch.waitForExistence(timeout: 25))
        app.buttons["30 min"].tap()
        let chart = XCTAttachment(screenshot: app.screenshot()); chart.name = "Live one-minute chart"; chart.lifetime = .keepAlways; add(chart)
        app.buttons["Change ticker"].tap()
        let field = app.textFields["Stock or ETF symbol"]
        field.tap()
        if let s = field.value as? String { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: s.count)) }
        field.typeText("AAPL")
        app.buttons["Show chart"].tap()
        XCTAssertTrue(app.navigationBars["AAPL"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.descendants(matching: .any)["tickerCandlePlot"].firstMatch.waitForExistence(timeout: 25))
        for _ in 0..<6 where !app.buttons["Mute tape"].isHittable && !app.buttons["Enable tape sound"].isHittable { app.swipeUp() }
        let mute = app.buttons["Mute tape"], enable = app.buttons["Enable tape sound"]
        let initiallyOn = mute.exists
        (initiallyOn ? mute : enable).tap()
        XCTAssertTrue((initiallyOn ? enable : mute).waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Live ticks"].waitForExistence(timeout: 12))
    }
}

