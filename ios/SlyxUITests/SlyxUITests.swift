// Copyright (C) 2026 YAi. All rights reserved.
import XCTest

final class SlyxUITests: XCTestCase {
    func testGuestOpensHomeAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-slyx-reset"]
        app.launch()
        let guest = app.buttons["profile-guest"]
        XCTAssertTrue(guest.waitForExistence(timeout: 8))
        guest.tap()
        XCTAssertTrue(app.buttons["tab-home"].waitForExistence(timeout: 5))
        app.buttons["tab-live"].tap()
        app.buttons["tab-guide"].tap()
        app.buttons["tab-movies"].tap()
        app.buttons["tab-search"].tap()
        app.buttons["tab-home"].tap()
        app.buttons["home-settings"].tap()
        XCTAssertTrue(app.buttons["settings-sources"].waitForExistence(timeout: 5))
        attach(app, name: "settings")
    }

    func testAddPlaylistPathShowsEditor() {
        let app = XCUIApplication()
        app.launchArguments = ["-slyx-reset"]
        app.launch()
        app.buttons["profile-guest"].tap()
        app.buttons["home-settings"].tap()
        app.buttons["settings-sources"].tap()
        let add = app.buttons["add-source"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.textFields["source-url"].waitForExistence(timeout: 5))
        attach(app, name: "source-editor")
    }

    func testDemoPlaylistOpensChannel() {
        let app = XCUIApplication()
        app.launchArguments = ["-slyx-reset"]
        app.launch()
        app.buttons["profile-guest"].tap()
        let demo = app.buttons["load-demo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        demo.tap()
        app.buttons["tab-live"].tap()
        let channel = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'live-' AND identifier != 'live-settings'")).firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 5))
        channel.tap()
        XCTAssertTrue(app.buttons["player-close"].waitForExistence(timeout: 8))
        attach(app, name: "player")
        for id in ["player-play", "player-audio", "player-subs", "player-aspect", "player-sleep", "player-fav"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 3), id)
            app.buttons[id].tap()
        }
        app.buttons["player-lock"].tap()
        XCTAssertTrue(app.buttons["player-unlock"].waitForExistence(timeout: 3))
        app.buttons["player-unlock"].tap()
        app.buttons["player-close"].tap()
    }

    func testGuideAndSearchAfterDemo() {
        let app = XCUIApplication()
        app.launchArguments = ["-slyx-reset"]
        app.launch()
        app.buttons["profile-guest"].tap()
        let demo = app.buttons["load-demo"]
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        demo.tap()
        app.buttons["tab-guide"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["guide-timeline"].waitForExistence(timeout: 5))
        attach(app, name: "guide")
        app.buttons["tab-search"].tap()
        XCTAssertTrue(app.textFields["global-search"].waitForExistence(timeout: 5))
        app.buttons["tab-series"].tap()
        app.buttons["tab-movies"].tap()
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
