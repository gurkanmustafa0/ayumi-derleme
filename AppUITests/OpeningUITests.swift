import XCTest




final class OpeningUITests: XCTestCase {
    private var log: String { ProcessInfo.processInfo.environment["AYUMI_LOG"] ?? "" }

    private func start(_ screen: String) -> XCUIApplication {
        try? FileManager.default.removeItem(atPath: log)
        let app = XCUIApplication()
        app.launchEnvironment["AYUMI_SHOT"] = screen
        app.launchEnvironment["AYUMI_LOG"] = log
        app.launch()
        return app
    }

    private func count(_ name: String, _ times: Int, _ open: () -> Bool) {
        var failed: [String] = []
        for round in 1...times where !open() {
            failed.append("\(round): " + ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "kayıt yok").replacingOccurrences(of: "\n", with: " | "))
        }
        print("ACILIS \(name): \(times - failed.count)/\(times)")
        failed.prefix(4).forEach { print("ACILMADI \(name) \($0)") }
        XCTAssertTrue(failed.isEmpty, "\(name): \(failed.count)/\(times) açılmadı")
    }

    override func setUpWithError() throws {
        try XCTSkipIf(log.isEmpty, "no log")
        continueAfterFailure = true
    }

    func testStudyPageAtLaunch() {
        count("TUS açılışta", 40) { start("tus-kayitlar").navigationBars["Kayıtlar"].waitForExistence(timeout: 8) }
    }

    func testLifePageAtLaunch() {
        count("Yaşam açılışta", 40) { start("yasam-bateri").navigationBars["Bateri"].waitForExistence(timeout: 8) }
    }


    func testTheFirstRingTap() {
        count("Halka ilk dokunuş", 25) {
            let app = start("bugun")
            let ring = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bateri: '")).firstMatch
            guard ring.waitForExistence(timeout: 20) else { return false }
            ring.tap()
            return app.navigationBars["Bateri"].waitForExistence(timeout: 8)
        }
    }
}
