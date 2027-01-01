import XCTest



final class NavigationUITests: XCTestCase {
    private var app: XCUIApplication!
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["AYUMI_SHOT"] = "bugun"
        app.launchEnvironment["AYUMI_FRESH"] = "1"

        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        app.launch()
        XCTAssertTrue(ring("Bateri").waitForExistence(timeout: 20))
    }

    private func ring(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ": ")).firstMatch
    }
    private func title(_ name: String) -> XCUIElement { app.navigationBars[name] }
    private func tab(_ name: String) {
        if isPad {
            let row = app.collectionViews.staticTexts[name].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "menüde \(name) yok")
            row.tap()
        } else { app.tabBars.buttons[name].tap() }
    }
    private func back() { app.navigationBars.buttons["Yaşam"].firstMatch.tap() }

    private var lifeHome: XCUIElement { app.staticTexts["Vücut ölçümleri"].firstMatch }

    func testARingOpensItsPageEveryTime() {
        for round in 1...6 {
            for (name, page) in [("Bateri", "Bateri"), ("Antrenman", "Antrenman")] {
                ring(name).tap()
                XCTAssertTrue(title(page).waitForExistence(timeout: 5), "\(round). tur: \(page) açılmadı")

                XCTAssertTrue(app.staticTexts[page == "Bateri" ? "Günlük hedef" : "/ 4 bu hafta"].waitForExistence(timeout: 3), "\(round). tur: \(page) boş")
                tab("Bugün")
                XCTAssertTrue(ring(name).waitForExistence(timeout: 5))
            }
        }
    }


    func testGoingBackAtOnceIsKept() {
        for round in 1...5 {
            ring("Bateri").tap()
            XCTAssertTrue(app.navigationBars.buttons["Yaşam"].firstMatch.waitForExistence(timeout: 5))
            back()
            XCTAssertTrue(lifeHome.waitForExistence(timeout: 3), "\(round). tur: geri dönülmedi")
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertFalse(title("Bateri").exists, "\(round). tur: kapatılan sayfa yeniden açıldı")
            XCTAssertTrue(lifeHome.isHittable)
            tab("Bugün")
            XCTAssertTrue(ring("Bateri").waitForExistence(timeout: 5))
        }
    }



    func testChangingTabsAtOnce() {
        for _ in 1...4 {
            ring("Antrenman").tap()
            tab("TUS")
            XCTAssertTrue(app.buttons["Başlat"].firstMatch.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue(app.buttons["Başlat"].firstMatch.isHittable, "TUS'un üstüne sayfa açıldı")
            tab("Yaşam")
            let there = lifeHome.waitForExistence(timeout: 3) || title("Antrenman").waitForExistence(timeout: 2)
            XCTAssertTrue(there, "Yaşam boş")
            tab("Bugün")
            XCTAssertTrue(ring("Antrenman").waitForExistence(timeout: 5))
        }
    }


    func testPagesOneAfterAnother() {
        tab("Yaşam")
        for name in ["Beslenme", "Uyku", "Vücut ölçümleri", "Apple Sağlık", "Beslenme"] {



            let row = app.staticTexts[name].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "Yaşam'da \(name) satırı yok")
            row.tap()
            XCTAssertTrue(title(name).waitForExistence(timeout: 5), name)
            back()
            XCTAssertTrue(lifeHome.waitForExistence(timeout: 5))
        }
    }


    func testTheStudyMenuOpensItsPageEveryTime() {
        tab("TUS")
        for round in 1...8 {
            for page in ["Kayıtlar", "Kitaplarım"] {
                let menu = app.buttons["TUS menüsü"].firstMatch
                XCTAssertTrue(menu.waitForExistence(timeout: 5))
                menu.tap()
                let item = app.buttons[page].firstMatch
                XCTAssertTrue(item.waitForExistence(timeout: 5))
                item.tap()



                if !title(page).waitForExistence(timeout: 5), item.exists, item.isHittable { item.tap() }
                XCTAssertTrue(title(page).waitForExistence(timeout: 15), "\(round). tur: \(page) açılmadı, menü \(item.exists ? "açık" : "kapalı")")
                app.navigationBars.buttons["TUS"].firstMatch.tap()
                XCTAssertTrue(app.buttons["Başlat"].firstMatch.waitForExistence(timeout: 5))
            }
        }
    }


    func testRetryAsksFirst() {
        app.terminate()
        app.launchEnvironment["AYUMI_SHOT"] = "koc-bekleyen"
        app.launchEnvironment["AYUMI_FRESH"] = "1"
        app.launch()
        let retry = app.buttons["Tekrar dene"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        retry.tap()
        XCTAssertTrue(app.staticTexts["Bu mesaj koça ulaşmış olabilir"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Yine de gönder"].exists)
        XCTAssertTrue(app.staticTexts["Örnek: 250 ml su içtim."].exists || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Örnek'")).count > 0)
    }


    func testTheTalkHasRoomWithTheKeyboard() {
        app.terminate()
        app.launchEnvironment["AYUMI_SHOT"] = "koc"
        app.launchEnvironment["AYUMI_FRESH"] = "1"
        app.launch()
        let box = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 15))
        box.tap()

        let keys = app.keyboards.firstMatch
        XCTAssertTrue(keys.waitForExistence(timeout: 10), "klavye açılmadı")
        XCTAssertGreaterThan(keys.frame.height, 150, "yazı klavyesi görünmüyor")
        XCTAssertTrue(box.isHittable)
        XCTAssertLessThanOrEqual(box.frame.maxY, keys.frame.minY + 1, "yazı alanı klavyenin altında")
        box.typeText("Merhaba")
        XCTAssertTrue((box.value as? String)?.contains("Merhaba") == true, "yazılan görünmüyor")
        let bar = app.navigationBars.firstMatch.frame.maxY
        let room = box.frame.minY - bar
        XCTAssertGreaterThan(room, app.frame.height * (isPad ? 0.25 : 0.33), "konuşma alanı \(room) pt")
    }
}
