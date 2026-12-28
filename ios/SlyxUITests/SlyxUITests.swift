// Copyright (C) 2026 YAi. All rights reserved.
import XCTest

final class SlyxUITests: XCTestCase {
    func testGuestOpensHomeAndSettings() {
        let app = XCUIApplication()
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
        app.buttons["player-close"].tap()
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
