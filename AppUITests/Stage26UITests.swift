import XCTest


final class Stage26UITests: XCTestCase {
    private func start(_ screen: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["AYUMI_SHOT"] = screen
        app.launchEnvironment["AYUMI_FRESH"] = "1"
        app.launchEnvironment["TZ"] = DayClock.zone
        app.launch()
        return app
    }


    func testANoteBecomesWork() {
        let app = start("aklima")
        let turn = app.buttons["Dönüştür"].firstMatch
        XCTAssertTrue(turn.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)

        turn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let work = app.buttons["Görev yap"].firstMatch
        XCTAssertTrue(work.waitForExistence(timeout: 5)); work.tap()
        XCTAssertTrue(app.navigationBars["Görev yap"].waitForExistence(timeout: 5))
        app.navigationBars["Görev yap"].buttons["Kaydet"].tap()
        XCTAssertTrue(app.staticTexts["Bugünün işlerine eklendi."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Dönüştür"].exists)
    }



    func testAnOldNoteFormAsksBeforeANewRecord() {
        let app = start("aklima-eski-form")
        let turn = app.buttons["Dönüştür"].firstMatch
        XCTAssertTrue(turn.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 1)
        turn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let work = app.buttons["Görev yap"].firstMatch
        XCTAssertTrue(work.waitForExistence(timeout: 5)); work.tap()
        let form = app.navigationBars["Görev yap"], ask = app.alerts["Yeni kayıt oluşturulsun mu?"]
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 4)

        form.buttons["Kaydet"].doubleTap()
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        ask.buttons["Vazgeç"].tap()
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Bugünün işlerine eklendi."].exists)
        form.buttons["Kaydet"].tap()
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        ask.buttons["Yeni kayıt oluştur"].tap()
        XCTAssertTrue(app.staticTexts["Bugünün işlerine eklendi."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Dönüştür"].exists)
    }


    func testATempoIsKept() {
        let app = start("sayfa-parca")
        let again = app.buttons["Yine 95 BPM"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 20)); again.tap()
        let save = app.buttons["Bugünü kaydet"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 20)); save.tap()
        XCTAssertTrue(app.staticTexts["Kaydedildi."].waitForExistence(timeout: 5))
    }


    func testTheRecoveryPlanIsWritten() {
        let app = start("koc-toparlanma")
        let look = app.buttons["Bak"].firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 20)); look.tap()
        let write = app.buttons["Günlere yaz"].firstMatch
        XCTAssertTrue(write.waitForExistence(timeout: 10)); write.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Toparlanma planı günlerinde'")).firstMatch.waitForExistence(timeout: 10))
    }

    func testTheSimulationAnswers() {
        let app = start("sayfa-simulasyon")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Sınav'")).firstMatch.waitForExistence(timeout: 20))

        XCTAssertFalse(app.steppers.firstMatch.exists)
    }
}
