import XCTest

/// Uses the app as a person does, with the real Keychain and real folders.
/// Swift Testing has no UI tests, so this uses XCTest.
@MainActor
final class LocalMusicUITests: XCTestCase {
    private lazy var app = XCUIApplication()

    func testImportPlayAndSync() throws {
        continueAfterFailure = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("UITest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let music = folder.appendingPathComponent("Music"), shared = folder.appendingPathComponent("Shared")
        for url in [music, shared] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        let audio = wav(seconds: 30)
        try audio.write(to: music.appendingPathComponent("First Song.wav"))
        try wav(seconds: 30, pitch: 660).write(to: music.appendingPathComponent("Second Song.wav"))
        try Data("Second Song.wav\nFirst Song.wav\n".utf8).write(to: music.appendingPathComponent("Road Trip.m3u8"))

        app.launchEnvironment = [
            "UITEST_STARTS_OVER": "1", "UITEST_MUSIC_FOLDER": music.path, "UITEST_SYNC_FOLDER": shared.path
        ]
        app.launch()
        waitFor(app.buttons["Get Started"].firstMatch)
        keepScreenshot("0 First Launch")
        app.buttons["Get Started"].firstMatch.tap()
        waitFor(app.buttons["Import Music…"].firstMatch).tap()
        let alert = app.alerts["Import Finished"].firstMatch
        waitFor(alert)
        alert.buttons["OK"].firstMatch.tap()
        waitFor(button("First Song"))
        waitFor(button("Second Song"))
        keepScreenshot("1 Library")

        // The library must not need the files any more.
        try FileManager.default.removeItem(at: music)
        play("First Song")
        keepScreenshot("2 Now Playing")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        waitForWidth { $0.width > $0.height }
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Repeat'")).firstMatch.isHittable)
        keepScreenshot("2 Now Playing on Its Side")
        XCUIDevice.shared.orientation = .portrait
        waitForWidth { $0.width < $0.height }

        openTab("Library")
        turnOnSync()
        let files = try waitForUpload(to: shared, atLeast: 2 * audio.count)
        for file in files {
            XCTAssertNil(try Data(contentsOf: file).range(of: Data("First Song".utf8)), "\(file.lastPathComponent) is readable")
        }

        app.terminate()
        app.launchEnvironment = [:]
        app.launch()
        waitFor(button("First Song"))
        play("Second Song")
        if isPad {
            openTab("Road Trip")
        } else {
            openTab("Playlists")
            waitFor(button("Road Trip")).tap()
        }
        waitFor(app.staticTexts["Second Song"].firstMatch)
        keepScreenshot("5 Playlist")
    }

    // MARK: - Steps

    /// Plays a song, and waits until its time goes on.
    private func play(_ title: String) {
        button(title).tap()
        openTab("Now Playing")
        waitFor(app.staticTexts[title].firstMatch)
        waitFor(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "0:(0[2-9]|1[0-9])")).firstMatch)
    }

    /// Turns on sync where the library offers it, and looks at its page.
    private func turnOnSync() {
        let offer = waitFor(app.buttons["Turn On Sync"].firstMatch)
        keepScreenshot("3 Offer")
        offer.tap()
        let isSaved = app.switches["I’ve saved this code"].firstMatch
        waitFor(isSaved)
        scroll(to: isSaved)
        // The middle of the row isn't part of the switch.
        isSaved.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        keepScreenshot("3 Recovery Code")
        let start = app.buttons.matching(NSPredicate(format: "label == 'Turn On Sync' AND isEnabled == true")).allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(start)
        start?.tap()
        XCTAssertTrue(isSaved.waitForNonExistence(timeout: 30))
        // The offer is gone, and nothing else on the page says so.
        XCTAssertTrue(app.buttons["Not Now"].firstMatch.waitForNonExistence(timeout: 10))

        waitFor(app.buttons["Settings"].firstMatch).tap()
        waitFor(app.descendants(matching: .any)["sync"].firstMatch).tap()
        waitFor(app.buttons["Sync Now"].firstMatch)
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Up to date'")).firstMatch)
        keepScreenshot("4 Sync")
        waitFor(app.buttons["Add a Device…"].firstMatch).tap()
        waitFor(app.staticTexts["Scan this on the new device"].firstMatch)
        keepScreenshot("4 Add a Device")
    }

    /// Waits until the sync folder holds that many bytes, and returns its files.
    private func waitForUpload(to folder: URL, atLeast size: Int) throws -> [URL] {
        let end = Date(timeIntervalSinceNow: 60)
        var files: [URL] = [], found = 0
        repeat {
            let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
            files = []
            found = 0
            for case let file as URL in all ?? .init() {
                guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true else { continue }
                files.append(file)
                found += values.fileSize ?? 0
            }
            if found >= size { return files }
            Thread.sleep(forTimeInterval: 1)
        } while Date() < end
        XCTFail("The sync folder holds \(found) bytes in \(files.count) files, not \(size)")
        return files
    }

    // MARK: - Helpers

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Opens a tab, or on an iPad what the sidebar's row stands for.
    private func openTab(_ name: String) {
        let row = app.cells.containing(NSPredicate(format: "label == %@", name)).firstMatch
        waitFor(isPad ? row : app.tabBars.buttons[name].firstMatch).tap()
    }

    /// The first button whose label has `text`. A row's label joins its texts.
    private func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @discardableResult
    private func waitFor(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        if !element.waitForExistence(timeout: 30) {
            keepScreenshot("Failure")
            XCTFail("Not there: \(element)\n\(app.debugDescription)", file: file, line: line)
        }
        return element
    }

    /// Waits until the device has turned and the app has followed.
    private func waitForWidth(_ isRight: (CGRect) -> Bool) {
        for _ in 0..<20 where !isRight(app.frame) { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertTrue(isRight(app.frame))
        Thread.sleep(forTimeInterval: 1)
    }

    private func scroll(to element: XCUIElement) {
        for _ in 0..<5 where !element.isHittable { app.swipeUp() }
    }

    private func keepScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
