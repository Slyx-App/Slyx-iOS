// Copyright (C) 2026 YAi. All rights reserved.
import Network
import XCTest

final class SlyxUITests: XCTestCase {
    func testGuestOpensHomeAndSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-slyx-reset"]
        app.launch()
        let guest = app.buttons["profile-guest"]
        XCTAssertTrue(guest.waitForExistence(timeout: 8))
        attach(app, name: "welcome")
        guest.tap()
        attach(app, name: "home")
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

    func testAddCheckSaveChannelsPlayback() throws {
        let server = try FixtureServer()
        defer { server.stop() }
        let app = XCUIApplication()
        app.launchArguments = ["-slyx-reset"]
        app.launch()
        XCTAssertTrue(app.buttons["profile-guest"].waitForExistence(timeout: 8))
        app.buttons["profile-guest"].tap()
        app.buttons["home-settings"].tap()
        app.buttons["settings-sources"].tap()
        app.buttons["add-source"].tap()
        let name = app.textFields["source-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Проверка")
        let url = app.textFields["source-url"]
        url.tap()
        url.typeText(server.playlistURL)
        app.swipeUp()
        app.buttons["source-check"].tap()
        XCTAssertTrue(app.staticTexts["OK"].waitForExistence(timeout: 12))
        app.buttons["source-save"].tap()
        XCTAssertTrue(app.buttons["add-source"].waitForExistence(timeout: 12))
        if app.buttons["BackButton"].waitForExistence(timeout: 3) {
            app.buttons["BackButton"].tap()
        }
        if app.buttons["settings-close"].waitForExistence(timeout: 3) {
            app.buttons["settings-close"].tap()
        } else {
            app.swipeDown()
        }
        XCTAssertTrue(app.buttons["tab-live"].waitForExistence(timeout: 5))
        app.buttons["tab-live"].tap()
        let channel = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'live-'")).firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 8))
        channel.tap()
        XCTAssertTrue(app.buttons["player-play"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["player-close"].exists)
        XCTAssertTrue(app.staticTexts["video-ready-AVPlayer"].waitForExistence(timeout: 35))
        attach(app, name: "playlist-path")
        app.buttons["player-close"].tap()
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
        _ = app.staticTexts["video-ready-AVPlayer"].waitForExistence(timeout: 18)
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
        app.buttons["guide-prev"].tap()
        app.buttons["guide-next"].tap()
        app.buttons["guide-archive"].tap()
        app.buttons["guide-now"].tap()
        app.buttons["tab-search"].tap()
        XCTAssertTrue(app.textFields["global-search"].waitForExistence(timeout: 5))
        app.buttons["tab-series"].tap()
        app.buttons["tab-movies"].tap()
    }

    func testVLCTransportStream() { verifyVideo("ts") }
    func testVLCMatroska() { verifyVideo("mkv") }

    private func verifyVideo(_ ext: String) {
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launchArguments = ["-slyx-reset", "-fixture-" + ext]
        app.launch()
        let started = app.staticTexts["video-ready-VLC"].waitForExistence(timeout: 30)
        attach(app, name: "vlc-" + ext)
        XCTAssertTrue(started, "VLC video output and clock " + ext)
        XCTAssertTrue(app.buttons["player-play"].isHittable)
        if app.buttons["player-eq"].exists {
            app.buttons["player-eq"].tap()
            XCTAssertTrue(app.switches["eq-toggle"].waitForExistence(timeout: 5))
            attach(app, name: "equalizer-" + ext)
        }
    }

    func testPadSidebar() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-slyx-reset"]
        app.launch()
        app.buttons["profile-guest"].tap()
        XCTAssertFalse(app.buttons["tab-home"].exists)
        let live = app.buttons["side-live"]
        XCTAssertTrue(live.waitForExistence(timeout: 10))
        if live.exists {
            live.tap()
            attach(app, name: "ipad-live")
            app.buttons["side-guide"].tap()
            attach(app, name: "ipad-guide")
            app.buttons["side-sources"].tap()
            attach(app, name: "ipad-sources")
        }
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}

/// Локальный выдуманный плейлист. Наружу не ходит, чужих названий каналов нет.
final class FixtureServer {
    private let listener: NWListener
    private(set) var playlistURL = ""
    private let body = """
    #EXTM3U
    #EXTINF:-1 group-title="Эфир",Проверочный эфир
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    """

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { [weak self] state in
            if case .ready = state, let port = self?.listener.port {
                self?.playlistURL = "http://127.0.0.1:\(port.rawValue)/list.m3u"
                ready.signal()
            }
        }
        listener.newConnectionHandler = { [body] connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { _, _, _, _ in
                let payload = body.data(using: .utf8) ?? Data()
                var header = "HTTP/1.1 200 OK\r\nContent-Type: audio/x-mpegurl\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n"
                var data = Data(header.utf8)
                data.append(payload)
                connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .global())
        if ready.wait(timeout: .now() + 5) == .timedOut || playlistURL.isEmpty {
            throw NSError(domain: "FixtureServer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Локальный плейлист не поднялся"])
        }
    }

    func stop() { listener.cancel() }
}
