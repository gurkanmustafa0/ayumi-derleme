import XCTest




final class LongPictures: XCTestCase {
    private var folder = ""
    private var app: XCUIApplication!

    private func open(_ screen: String) {
        app = XCUIApplication()
        app.launchEnvironment["AYUMI_SHOT"] = screen
        app.launchEnvironment["AYUMI_FRESH"] = "1"
        app.launchEnvironment["TZ"] = DayClock.zone
        app.launch()
        Thread.sleep(forTimeInterval: 4)
    }
    private func save(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let data = XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.85)
        try? data?.write(to: URL(fileURLWithPath: folder + "/\(name).jpg"))
    }
    private func tap(_ label: String) {
        let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        for _ in 0..<5 where !(button.exists && button.isHittable) { app.swipeUp() }
        if button.exists { button.tap() } else { print("DOKUNULAMADI \(label)") }
    }

    func testTakeThem() throws {
        guard let out = ProcessInfo.processInfo.environment["AYUMI_LONG"] else { throw XCTSkip("no folder") }
        folder = out
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for (screen, pages) in [("bugun", 3), ("bugun-sigmayan", 4), ("bugun-ogun", 3), ("bugun-ileri", 3), ("tus", 3), ("tus-kitap", 2), ("tus-yanlis", 1),
                                ("tus-hedef", 2), ("tus-kart-deste", 2), ("yasam", 2), ("yasam-beslenme", 2), ("yasam-antrenman", 2),
                                ("yasam-bateri", 2), ("yasam-uyku", 2), ("aliskanlik", 2), ("ilerleme", 5), ("koc", 2), ("ayarlar", 3), ("koc-toparlanma", 2), ("aklima", 1),
                                ("sayfa-simulasyon", 3), ("sayfa-ogrendiklerim", 1), ("sayfa-tarifler", 1), ("sayfa-tarif", 2), ("sayfa-parca", 2)] {
            open(screen)
            save("\(screen)-1")
            for page in stride(from: 2, through: pages, by: 1) { app.swipeUp(); save("\(screen)-\(page)") }
        }
        open("bugun-sigmayan"); tap("İşlemler: Uzun iş 2"); save("ac-is-menusu"); tap("Süre"); save("ac-sure")
        open("bugun-ileri"); tap("İşlemler: Market"); tap("Sil"); save("ac-ileri-sil")
        open("bugun-ileri"); tap("İşlemler: Market"); tap("Saat"); save("ac-ileri-saat")
        open("odak"); tap("Atanmamış çalışma"); save("ac-kitap-ata")
        open("tus-kart-serbest"); tap("Cevabı göster"); save("ac-kart-cevap")
        open("tus-yanlis"); app.cells.element(boundBy: 0).swipeLeft(); save("ac-yanlis-sil")
        open("bugun-ileri"); app.buttons.matching(NSPredicate(format: "label CONTAINS 'Çarşamba'")).firstMatch.tap(); save("ac-gun-sec")
        open("ayarlar"); tap("Plan ayarları"); save("ac-plan-ayar-1"); app.swipeUp(); save("ac-plan-ayar-2"); app.swipeUp(); save("ac-plan-ayar-3")
        open("bugun-ogun-sayac"); for _ in 0..<4 where !app.buttons["Şimdi başla: Market"].firstMatch.isHittable { app.swipeUp() }
        tap("Şimdi başla: Market"); save("ac-baslatilamadi")
        open("bugun-sigmayan"); tap("İşlemler: Kargo"); save("ac-saatsiz-menu")
        open("tus-tekrar"); save("ac-tekrarlar")
        open("ilerleme"); app.swipeUp(); tap("İyi"); save("ac-gun-rengi")
        open("bugun"); tap("Bateri"); save("ac-bateri")
    }
}
