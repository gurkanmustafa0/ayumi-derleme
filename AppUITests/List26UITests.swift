import XCTest


final class List26UITests: XCTestCase {
    private func start(_ screen: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["AYUMI_SHOT"] = screen
        app.launchEnvironment["AYUMI_FRESH"] = "1"
        app.launchEnvironment["TZ"] = DayClock.zone
        app.launch()
        return app
    }

    private func menu(_ app: XCUIApplication, _ job: String, _ action: String) {
        let more = app.buttons["İşlemler: \(job)"].firstMatch
        for _ in 0..<6 where !(more.exists && more.isHittable) { app.swipeUp() }
        XCTAssertTrue(more.waitForExistence(timeout: 10), "\(job) yok")
        more.tap()
        let item = app.buttons[action].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "\(action) yok")
        item.tap()
    }


    func testWorkThatDoesNotFitIsRemovedInPlace() {
        let app = start("bugun-sigmayan")
        menu(app, "Uzun iş 2", "Sil")
        let confirm = app.buttons["Sil"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        XCTAssertTrue(app.buttons["İşlemler: Uzun iş 2"].waitForNonExistence(timeout: 5))
    }


    func testWorkWithoutATimeIsTicked() {
        let app = start("bugun-sigmayan")
        let tick = app.buttons["Tamamla: Kargo"].firstMatch
        for _ in 0..<6 where !(tick.exists && tick.isHittable) { app.swipeUp() }
        XCTAssertTrue(tick.waitForExistence(timeout: 10)); tick.tap()
        XCTAssertTrue(app.buttons["Geri al: Kargo"].waitForExistence(timeout: 5))
    }


    func testALaterDaysPlanIsChanged() {
        let app = start("bugun-ileri")
        XCTAssertTrue(app.staticTexts["Randevu"].firstMatch.waitForExistence(timeout: 20))
        menu(app, "Market", "Sil")
        let confirm = app.buttons["Sil"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        XCTAssertTrue(app.buttons["İşlemler: Market"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Randevu"].firstMatch.exists)
    }


    func testAWeeklyTimeIsLeftOutOnOneDay() throws {
        let app = start("bugun-ileri")
        XCTAssertTrue(app.staticTexts["Randevu"].firstMatch.waitForExistence(timeout: 20))
        let weekly = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'İşlemler: Bateri dersi' OR label BEGINSWITH 'İşlemler: Evde bateri'")).firstMatch
        guard weekly.waitForExistence(timeout: 5) else { throw XCTSkip("o gün haftalık saat yok; denenmedi") }
        weekly.tap(); app.buttons["Bu gün yok"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'bu gün yok'")).firstMatch.waitForExistence(timeout: 5))
    }


    func testTheRunningSessionGetsABook() {
        let app = start("odak")
        let name = app.buttons["Atanmamış çalışma"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 20)); name.tap()
        let book = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitap'")).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 5)); book.tap()
        let choice = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Örnek Fizyoloji'")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5)); choice.tap()
        let topic = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Konu'")).firstMatch
        XCTAssertTrue(topic.waitForExistence(timeout: 5)); topic.tap()
        let part = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dolaşım'")).firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 5)); part.tap()
        app.navigationBars.buttons["Kaydet"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dolaşım'")).firstMatch.waitForExistence(timeout: 5))
    }


    func testCardsGoOnPastTheDailyLimit() {
        let app = start("tus-kart-serbest")
        for n in 1...22 {
            let show = app.buttons["Cevabı göster"].firstMatch
            XCTAssertTrue(show.waitForExistence(timeout: 10), "\(n). kart yok"); show.tap()
            let known = app.buttons["Bildim"].firstMatch
            XCTAssertTrue(known.waitForExistence(timeout: 5)); known.tap()
        }
        XCTAssertTrue(app.staticTexts["22 / 30"].firstMatch.waitForExistence(timeout: 5) || app.buttons["Cevabı göster"].exists)
    }


    func testADayTakesHisColour() {
        let app = start("ilerleme")



        XCTAssertTrue(app.navigationBars["İlerleme"].waitForExistence(timeout: 90))
        XCTAssertTrue(app.buttons["Günü düzenle"].firstMatch.waitForExistence(timeout: 90))

        func edit() {
            let open = app.buttons["Günü düzenle"].firstMatch
            for _ in 0..<8 where !(open.exists && open.isHittable) { app.swipeUp() }
            XCTAssertFalse(app.buttons["İyi"].exists)
            Thread.sleep(forTimeInterval: 1)
            open.tap()
        }
        func pick(_ name: String) {

            let line = app.buttons["gun-rengi"].firstMatch
            XCTAssertTrue(line.waitForExistence(timeout: 5), "renk satırı yok"); line.tap()
            let chip = app.buttons[name].firstMatch
            XCTAssertTrue(chip.waitForExistence(timeout: 5)); chip.tap()
            let done = app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Kapat','Bitti','Tamam'}")).firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 5)); done.tap()
        }
        edit()
        pick("İyi")
        XCTAssertTrue(app.staticTexts["Renk: İyi (elle seçildi)"].firstMatch.waitForExistence(timeout: 5))
        edit()
        pick("Otomatik")
        XCTAssertFalse(app.staticTexts["Renk: İyi (elle seçildi)"].firstMatch.waitForExistence(timeout: 2))
    }


    func testTheDaysEventsAreOnToday() {
        let app = start("bugun-etkinlik")
        let event = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '20:00' AND label CONTAINS 'Toplantı'"))
        let untimed = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Saat yok' AND label CONTAINS 'Araç bakımı'"))
        XCTAssertTrue(event.firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(untimed.firstMatch.exists)

        let night = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '02:30' AND label CONTAINS 'Gece randevusu'"))
        XCTAssertTrue(night.firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Yarın' AND label CONTAINS 'Gece randevusu'")).firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Oca 10:00' OR label CONTAINS 'Ara 10:00'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Bugünün planı"].exists)
        app.buttons["Bugün menüsü"].firstMatch.tap()
        app.buttons["Ana ekranı düzenle"].firstMatch.tap()
        let plan = app.switches["Bugünün planı"].firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        plan.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()


        func off() -> Bool {
            XCTWaiter.wait(for: [expectation(for: NSPredicate(format: "value == '0'"), evaluatedWith: plan)], timeout: 3) == .completed
        }
        if !off() { plan.switches.firstMatch.tap(); XCTAssertTrue(off()) }
        app.navigationBars["Ana ekran"].buttons["Tamam"].tap()
        XCTAssertTrue(app.buttons["Bugün menüsü"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Bugünün planı"].exists)
        XCTAssertTrue(event.firstMatch.exists && untimed.firstMatch.exists && night.firstMatch.exists)
    }



    func testTheTUSPromptIsCopied() {
        let app = start("tus-prompt")
        let menu = app.buttons["TUS menüsü"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Sohbette başlat"].exists)
        menu.tap()
        let item = app.buttons["TUS soru promptu"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5)); item.tap()
        XCTAssertTrue(app.navigationBars["TUS soru promptu"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Fizyoloji · Örnek Fizyoloji · Dolaşım · s. 10–14"].firstMatch.waitForExistence(timeout: 5))
        let copy = app.buttons["Promptu kopyala"].firstMatch
        for _ in 0..<4 where !(copy.exists && copy.isHittable) { app.swipeUp() }
        XCTAssertTrue(app.buttons["Promptu paylaş"].firstMatch.exists)
        copy.tap()
        XCTAssertTrue(app.buttons["Kopyalandı"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'özel not'")).firstMatch.exists)
        app.buttons["Kapat"].firstMatch.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
    }


    func testTheMealHasNoHourAndWorkStartsNow() {
        let app = start("bugun-ogun")
        let meal = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Akşam yemeği' AND label CONTAINS 'acıkınca'")).firstMatch
        for _ in 0..<6 where !meal.exists { app.swipeUp() }
        XCTAssertTrue(meal.waitForExistence(timeout: 10))

        let go = app.buttons.matching(NSPredicate(format: "label IN {'Şimdi başla: Market', 'Şimdi başla: Eczane'}")).firstMatch
        for _ in 0..<6 where !(go.exists && go.isHittable) { app.swipeUp() }
        XCTAssertTrue(go.waitForExistence(timeout: 5))
        let label = go.label
        go.tap()
        XCTAssertTrue(app.buttons[label].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.images["Kilitli"].firstMatch.waitForExistence(timeout: 5) || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Kilitli'")).firstMatch.exists)
    }


    func testStartingWorkUnderTheStopwatchSaysWhy() {
        let app = start("bugun-ogun-sayac")
        let go = app.buttons.matching(NSPredicate(format: "label IN {'Şimdi başla: Market', 'Şimdi başla: Eczane'}")).firstMatch
        for _ in 0..<8 where !(go.exists && go.isHittable) { app.swipeUp() }
        XCTAssertTrue(go.waitForExistence(timeout: 10)); go.tap()
        XCTAssertTrue(app.alerts["Başlatılamadı"].waitForExistence(timeout: 5))
        app.alerts.buttons["Tamam"].tap()
        XCTAssertTrue(go.waitForExistence(timeout: 5))
    }


    func testTheDateOpensACalendar() {
        let app = start("bugun-ileri")
        XCTAssertTrue(app.staticTexts["Randevu"].firstMatch.waitForExistence(timeout: 20))
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Çarşamba'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Güne git"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Git"].tap()
        XCTAssertTrue(app.staticTexts["Randevu"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Bugüne dön"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Bugünün planı"].firstMatch.waitForExistence(timeout: 5))
    }


    func testWaitingReviewsAreOneTapAway() {
        let app = start("tus")
        let line = app.buttons.matching(NSPredicate(format: "label CONTAINS 'gecikmiş tekrar'")).firstMatch
        for _ in 0..<4 where !(line.exists && line.isHittable) { app.swipeUp() }
        XCTAssertTrue(line.waitForExistence(timeout: 10)); line.tap()
        XCTAssertTrue(app.navigationBars["Tekrarlar"].waitForExistence(timeout: 5))
    }


    func testNoHelperBoxOnToday() {
        let app = start("bugun")
        XCTAssertTrue(app.staticTexts["Bugün"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["Claude'dan gelenler"].exists)
    }



    func testABookLengthIsPickedOnOneWheel() {
        let app = start("tus-kitap-bilgi")
        let total = app.buttons["Toplam video, Seç"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 20)); total.tap()
        let hours = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hours.waitForExistence(timeout: 5))
        hours.adjust(toPickerWheelValue: "3 sa")
        app.navigationBars["Toplam video"].buttons["Kaydet"].tap()
        XCTAssertTrue(app.buttons["Toplam video, 3 sa"].firstMatch.waitForExistence(timeout: 5))

        app.buttons["Kalan, 3 sa"].firstMatch.tap()
        XCTAssertTrue(hours.waitForExistence(timeout: 5))
        hours.adjust(toPickerWheelValue: "0 sa")
        app.navigationBars["Kalan"].buttons["Kaydet"].tap()
        XCTAssertTrue(app.buttons["Kalan, 0 dk"].firstMatch.waitForExistence(timeout: 5))
        let mark = app.buttons["Kitabın tamamı dolduruldu"].firstMatch
        for _ in 0..<4 where !(mark.exists && mark.isHittable) { app.swipeUp() }
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Video adedi"].firstMatch.exists)
        XCTAssertFalse(app.buttons["Video adetlerini kaydet"].exists)
        XCTAssertFalse(app.staticTexts["Durum"].exists)
        app.buttons["Başka işlemler"].firstMatch.tap()
        let clear = app.buttons["Kalanı sil"].firstMatch
        for _ in 0..<3 where !(clear.exists && clear.isHittable) { app.swipeUp() }
        clear.tap()
        let left = app.buttons["Kalan, 3 sa"].firstMatch
        for _ in 0..<5 where !left.exists { app.swipeDown() }
        XCTAssertTrue(left.waitForExistence(timeout: 5))
    }



    func testTheBooksAndABookArePlain() {
        let app = start("tus-raf")
        let now = app.descendants(matching: .any)["library-now"].firstMatch
        XCTAssertTrue(now.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Kitap sırası"].exists)


        app.buttons["Kitaplarım menüsü"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        for item in ["Kitap ekle", "İçindekileri toplu ekle", "Kaynaklar ve konular", "TUS yol haritası", "İçerik hedefi", "Sınav ve süre hedefi"] {
            XCTAssertTrue(app.buttons[item].firstMatch.waitForExistence(timeout: 5), item)
        }
        app.buttons["Kitap sırası"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Kitap sırası"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["Kitaplarım"].firstMatch.tap()
        XCTAssertTrue(now.waitForExistence(timeout: 5)); now.tap()
        XCTAssertTrue(app.navigationBars["Farmakoloji"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '13 sa 11 dk'")).firstMatch.waitForExistence(timeout: 5)
            || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '13 sa 11 dk'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Devam et"].firstMatch.exists)
        let info = app.buttons["Kitap bilgileri"].firstMatch
        for _ in 0..<4 where !(info.exists && info.isHittable) { app.swipeUp() }
        info.tap()
        XCTAssertTrue(app.navigationBars["Kitap bilgileri"].waitForExistence(timeout: 5))
        let history = app.buttons["Geçmiş"].firstMatch
        for _ in 0..<4 where !(history.exists && history.isHittable) { app.swipeUp() }
        XCTAssertTrue(history.exists)
    }



    func testAVideoIsWatchedWithASwipeAndTheTargetTurns() {
        let app = start("tus-raf-kitap")
        let chapter = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kardiyovasküler'")).firstMatch
        XCTAssertTrue(chapter.waitForExistence(timeout: 20))
        for _ in 0..<4 where !chapter.isHittable { app.swipeUp() }
        chapter.tap()


        XCTAssertTrue(app.buttons["Videoyu ekle"].firstMatch.waitForExistence(timeout: 5))
        let video = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Video' AND label CONTAINS '4 sa 50 dk' AND NOT label CONTAINS 'toplam'")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        video.swipeLeft(velocity: .slow)
        let seen = app.buttons["İzledim"].firstMatch
        if seen.waitForExistence(timeout: 3) { seen.tap() }
        let marked = app.descendants(matching: .any).matching(NSPredicate(format: "value == 'İzlendi'")).firstMatch
        XCTAssertTrue(marked.waitForExistence(timeout: 5), "izlendi işareti yok")
        marked.swipeRight(velocity: .slow)
        XCTAssertTrue(app.buttons["Sil"].firstMatch.waitForExistence(timeout: 3), "sağa kaydırınca Sil çıkmadı")
        app.buttons["Bitti"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '8 sa 21 dk'")).firstMatch.waitForExistence(timeout: 5), "süre kalandan düşmedi")

        let info = app.buttons["Kitap bilgileri"].firstMatch
        for _ in 0..<5 where !(info.exists && info.isHittable) { app.swipeUp() }
        info.tap()
        let pick = app.buttons["book-target-day"].firstMatch
        for _ in 0..<4 where !(pick.exists && pick.isHittable) { app.swipeUp() }
        pick.tap()
        let turn = app.buttons["book-target-switch"].firstMatch
        XCTAssertTrue(turn.waitForExistence(timeout: 5)); turn.tap()
        let hours = app.steppers["book-target-hours"].firstMatch
        XCTAssertTrue(hours.waitForExistence(timeout: 5), "hedef saat gelmedi")
        XCTAssertTrue(app.staticTexts["2 sa"].firstMatch.exists)
        XCTAssertFalse(app.datePickers["book-target-day"].exists)
        hours.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["2 sa 30 dk"].firstMatch.waitForExistence(timeout: 5))
        turn.tap()
        XCTAssertTrue(app.datePickers["book-target-day"].firstMatch.waitForExistence(timeout: 5), "hedef gün geri gelmedi")
        XCTAssertFalse(hours.exists)
    }



    func testTheStopwatchAsksShortcutsForTheFocus() {
        let app = start("odak-ayar")
        let on = app.switches["Kronometreyle Odak"].firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 20))
        XCTAssertEqual(on.value as? String, "0")
        on.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(app.switches.matching(NSPredicate(format: "label == 'Kronometreyle Odak' AND value == '1'")).firstMatch.waitForExistence(timeout: 5))

        app.buttons["“Odak aç”ı dene"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'kestirmesi çalışmadı'")).firstMatch.waitForExistence(timeout: 30), "neden çalışmadığı yazmıyor")
        for text in ["“Odak aç”ı dene", "“Odak kapat”ı dene", "Yeni kestirme aç"] { XCTAssertTrue(app.buttons[text].exists, text) }
        app.navigationBars.buttons["Ayarlar"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Bitti"].firstMatch.waitForExistence(timeout: 5)); app.buttons["Bitti"].firstMatch.tap()
        let go = app.buttons["Başlat"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 5)); go.tap()

        let why = app.alerts["Kronometre"].firstMatch
        XCTAssertTrue(why.waitForExistence(timeout: 30), "Kestirmeler'e gidip dönmedi")
        why.buttons["Tamam"].tap()
        XCTAssertTrue(app.buttons["Duraklat"].firstMatch.waitForExistence(timeout: 10), "kronometre sürmüyor")
    }


    func testAWrongWithoutABookIsKeptAndReminded() {
        let app = start("tus-yanlis")
        let add = app.buttons["Yanlış ekle"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20)); add.tap()
        let save = app.navigationBars["Yanlış ekle"].buttons["Kaydet"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
        let question = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        question.tap(); question.typeText("Kitapsiz soru")
        XCTAssertEqual(app.switches["Kart olarak da ekle"].firstMatch.value as? String, "0")
        XCTAssertTrue(save.isEnabled); save.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitapsiz soru, Atanmamış'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5)); row.swipeLeft()
        let remind = app.buttons["Hatırlat"].firstMatch
        XCTAssertTrue(remind.waitForExistence(timeout: 5)); remind.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitapsiz soru, Atanmamış' AND label CONTAINS 'tekrar'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.datePickers.count, 0)
    }


    func testAMockExamIsChosenInTheBooksPlace() {
        let app = start("tus-kayitlar")
        let add = app.buttons["Çalışma kaydı ekle"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Denemeler"].exists)
        add.tap()
        let book = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitap'")).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 5)); book.tap()
        let exam = app.buttons["Deneme"].firstMatch
        XCTAssertTrue(exam.waitForExistence(timeout: 5)); exam.tap()
        for (name, text) in [("Doğru", "70"), ("Yanlış", "20"), ("Boş", "10")] {
            let field = app.textFields[name].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))

            for _ in 0..<3 {
                field.tap()
                let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
                if XCTWaiter.wait(for: [focused], timeout: 3) == .completed { break }
            }
            field.typeText(text)
        }
        XCTAssertEqual(app.switches.count, 0)
        XCTAssertFalse(app.textFields["İlk"].exists)
        app.navigationBars.buttons["Kaydet"].firstMatch.tap()
        let list = app.buttons["Denemeler"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 10)); list.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Net 65'")).firstMatch.waitForExistence(timeout: 5))
    }


    func testMeasurementsAreTypedOnOnePage() {
        let app = start("yasam-vucut")
        let add = app.navigationBars.buttons["Ölçüm ekle"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20)); add.tap()
        let save = app.navigationBars.buttons["Kaydet"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5)); XCTAssertFalse(save.isEnabled)
        XCTAssertEqual(app.pickerWheels.count, 0)
        for name in ["Kilo, kg", "Yağ, %", "Bel, cm", "Boyun, cm"] {
            XCTAssertTrue(app.textFields[name].firstMatch.waitForExistence(timeout: 5), name)
        }
        for (name, text) in [("Kilo, kg", "73,4"), ("Bel, cm", "81,5")] {
            let field = app.textFields[name].firstMatch
            field.tap(); field.typeText(text)
        }
        XCTAssertTrue(save.isEnabled); save.tap()
        XCTAssertTrue(app.staticTexts["73,4 kg"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["81,5 cm"].firstMatch.exists)
    }
}
