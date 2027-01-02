import XCTest





final class JourneyUITests: XCTestCase {
    private var app: XCUIApplication!
    private let zone = DayClock.zone

    private let lesson = "TUS çalışması"
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() {
        continueAfterFailure = false
        if isPad { XCUIDevice.shared.orientation = .landscapeLeft }
        start(fresh: true)
    }


    private func start(fresh: Bool, asks: Bool = false) {
        app = XCUIApplication()
        app.launchEnvironment["AYUMI_SHOT"] = "akis"
        if asks { app.launchEnvironment["AYUMI_SOR"] = "1" }
        if fresh { app.launchEnvironment["AYUMI_FRESH"] = "1" }
        app.launchEnvironment["TZ"] = zone
        app.launch()


        if app.navigationBars["Günümü planla"].waitForExistence(timeout: fresh ? 8 : 2) {
            app.navigationBars["Günümü planla"].buttons["Kapat"].firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Günümü planla"].waitForNonExistence(timeout: 5), "sabah sayfası kapanmadı")
        }
        XCTAssertTrue(app.staticTexts["Bugünün planı"].waitForExistence(timeout: 20), "Bugün açılmadı")
    }


    private func reopen() { app.terminate(); start(fresh: false) }



    private func any(_ words: String...) -> XCUIElement {
        let all = NSCompoundPredicate(andPredicateWithSubpredicates: words.map { NSPredicate(format: "label CONTAINS %@", $0) })
        return app.descendants(matching: .any).matching(all).firstMatch
    }
    private func tab(_ name: String) {
        if isPad {
            let row = app.collectionViews.staticTexts[name].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "menüde \(name) yok")
            row.tap()
        } else { app.tabBars.buttons[name].tap() }
    }
    private func show(_ e: XCUIElement, _ what: String) {
        for _ in 0..<8 where !(e.exists && e.isHittable) { app.swipeUp() }



        for _ in 0..<6 where e.exists && covered(e) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
        XCTAssertTrue(e.waitForExistence(timeout: 5) && e.isHittable, "\(what) yok")
        XCTAssertFalse(covered(e), "\(what) çubuğun arkasında kaldı")
    }

    private func covered(_ e: XCUIElement) -> Bool {
        let box = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        var top = app.windows.firstMatch.frame.maxY
        for bar in [app.tabBars.firstMatch, box, app.keyboards.firstMatch] where bar.exists && bar.frame.minY > app.windows.firstMatch.frame.midY {
            top = min(top, bar.frame.minY)
        }
        return e.frame.maxY > top
    }
    private func closeKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }

        let done = app.toolbars.buttons["Tamam"]
        if done.exists, done.isHittable {
            done.tap()
            if app.keyboards.firstMatch.waitForNonExistence(timeout: 2) { return }
        }
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.98)))


        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 2)
    }


    private func say(_ text: String, twice: Bool = false, answer: String) {
        let box = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10), "yazı alanı yok")
        box.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "klavye açılmadı")
        box.typeText(text)
        let send = app.buttons["Gönder"].firstMatch
        XCTAssertTrue(send.isEnabled, "Gönder kapalı")
        if twice { send.doubleTap() } else { send.tap() }
        XCTAssertTrue(any(answer).waitForExistence(timeout: 20), "cevap gelmedi: \(answer)")
        closeKeyboard()
    }

    private func applyPlan() {
        let apply = app.buttons.matching(NSPredicate(format: "label == 'Planı uygula'"))
        XCTAssertTrue(apply.firstMatch.waitForExistence(timeout: 10), "Planı uygula yok")
        let last = apply.element(boundBy: apply.count - 1)
        show(last, "Planı uygula")
        last.tap()

        XCTAssertTrue(app.buttons["Planı uygula"].firstMatch.waitForNonExistence(timeout: 10), "plan uygulanmadı")
    }
    private func planHas(_ clock: String, _ job: String, _ length: String) {
        XCTAssertTrue(any(job, length).waitForExistence(timeout: 10), "\(job) \(length) planda yok")
        XCTAssertTrue(app.staticTexts[clock].exists, "\(clock) planda yok")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Tamamla: " + job)).count, 1, "\(job) bir kez olmalı")
    }





    func testAMessageBecomesThePlanAndStays() {
        tab("Koç")
        say("Merhaba", answer: "Merhaba, buradayım.")
        say("Bugün 14.17 Fizyo 53 dk", answer: "Planı yazdım.")
        XCTAssertTrue(any("14:17", "Fizyo", "53 dk").waitForExistence(timeout: 10), "önizlemede yok")

        tab("Bugün")
        XCTAssertFalse(app.buttons["Tamamla: TUS çalışması"].exists, "kabul edilmeden plana girdi")
        tab("Koç")
        applyPlan()
        tab("Bugün")
        planHas("14:17", lesson, "53 dk")
        reopen()
        planHas("14:17", lesson, "53 dk")
        tab("Koç")
        XCTAssertTrue(any("Planı yazdım.").waitForExistence(timeout: 10), "sohbet kalmadı")
        XCTAssertFalse(app.buttons["Planı uygula"].exists, "aynı plan ikinci kez uygulanabiliyor")
    }



    func testNoSportAndACorrection() {
        XCTAssertTrue(any("Antrenman").waitForExistence(timeout: 10))
        tab("Koç")
        say("Bugün spor yok, 14.17 Fizyo 53 dk", answer: "Sporsuz plan.")
        applyPlan()
        tab("Bugün")
        planHas("14:17", lesson, "53 dk")
        XCTAssertFalse(app.buttons["Tamamla: Antrenman"].exists, "spor planda kaldı")
        tab("Koç")
        say("Fizyo 40 dk olsun", answer: "Kısalttım.")
        applyPlan()
        tab("Bugün")
        planHas("14:17", lesson, "40 dk")
        XCTAssertFalse(any(lesson, "53 dk").exists, "eski süre kaldı")
        XCTAssertFalse(app.buttons["Tamamla: Antrenman"].exists, "spor geri geldi")
    }


    func testAnEventWithTravelIsKept() {
        tab("Koç")
        say("Bugün 20.00-22.00 doğum günü var, yol 30 dk", answer: "Takvime ekliyorum.")
        let go = app.buttons["Yap"].firstMatch
        if go.waitForExistence(timeout: 5) { show(go, "Yap"); go.tap() }
        XCTAssertTrue(app.buttons["Yap"].waitForNonExistence(timeout: 10), "etkinlik eklenmedi")
        reopen()
        let event = any("20:00", "Doğum günü")
        for _ in 0..<6 where !event.exists { app.swipeUp() }
        XCTAssertTrue(event.exists, "doğum günü Bugün'de yok")
        eventHasItsHours()
        theWayThereIsTaken()
    }



    private func cardHasRun(_ why: String) {
        let go = app.buttons["Yap"].firstMatch
        if go.waitForExistence(timeout: 5) { show(go, "Yap"); go.tap() }
        XCTAssertTrue(app.buttons["Yap"].waitForNonExistence(timeout: 10), why)
    }
    private func newestUndo() {
        let undo = app.buttons.matching(NSPredicate(format: "label == 'Geri al'"))
        XCTAssertTrue(undo.firstMatch.waitForExistence(timeout: 10), "Geri al yok")
        let last = undo.element(boundBy: undo.count - 1)
        show(last, "Geri al")
        last.tap()
    }
    private func eventOnToday(_ clock: String) -> XCUIElement {
        let event = any(clock, "Doğum günü")
        for _ in 0..<6 where !event.exists { app.swipeUp() }
        return event
    }








    func testAnEventIsTakenAwayBroughtBackAndChanged() {
        tab("Koç")
        say("Bugün 20.00-22.00 doğum günü var, yol 30 dk", answer: "Takvime ekliyorum.")
        cardHasRun("etkinlik eklenmedi")
        tab("Bugün")
        XCTAssertTrue(eventOnToday("20:00").exists, "doğum günü Bugün'de yok")
        tab("Koç")
        say("Doğum gününü takvimden sil", answer: "Siliyorum.")
        cardHasRun("etkinlik silinmedi")
        tab("Bugün")
        XCTAssertTrue(any("Doğum günü").waitForNonExistence(timeout: 10), "etkinlik Bugün'de duruyor")
        tab("Koç")
        newestUndo()
        tab("Bugün")
        XCTAssertTrue(eventOnToday("20:00").waitForExistence(timeout: 10), "geri alınan etkinlik dönmedi")
        tab("Koç")
        say("Doğum gününün saatini değiştir", answer: "Saati değiştiriyorum.")
        cardHasRun("saat değişmedi")
        tab("Bugün")
        XCTAssertTrue(eventOnToday("21:00").waitForExistence(timeout: 10), "etkinlik 21:00'e geçmedi")
    }



    private func tickAndRun(_ line: String, _ why: String) {
        let tick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", line)).firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 10), "bekleyen satır yok: \(line)")
        show(tick, line)
        tick.tap()
        let go = app.buttons.matching(NSPredicate(format: "label == 'Yap' AND enabled == true"))
        XCTAssertTrue(go.firstMatch.waitForExistence(timeout: 5), "Yap açılmadı: \(why)")
        XCTAssertEqual(go.count, 1, "yalnız seçilen kartın Yap'ı açık olmalı")
        let one = go.firstMatch
        show(one, "Yap")
        one.tap()
        XCTAssertTrue(tick.waitForNonExistence(timeout: 15), why)
    }








    func testAWaitingDeleteCardTakesOnlyItsOwnEvent() {
        tab("Koç")
        say("Bugün 20.00-22.00 doğum günü var, yol 30 dk", answer: "Takvime ekliyorum.")
        cardHasRun("etkinlik eklenmedi")
        tab("Bugün")
        XCTAssertTrue(eventOnToday("20:00").exists, "doğum günü Bugün'de yok")
        app.terminate()
        start(fresh: false, asks: true)
        tab("Koç")

        say("Doğum gününü takvimden sil", answer: "Siliyorum.")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Takvimden sil'")).firstMatch.waitForExistence(timeout: 10), "silme kartı beklemiyor")

        say("Doğum gününün saatini değiştir", answer: "Saati değiştiriyorum.")
        tickAndRun("Etkinliği düzelt", "saat değişmedi")

        tickAndRun("Takvimden sil", "eski kart bitmedi")
        XCTAssertTrue(any("kart yazıldığından beri değişti").waitForExistence(timeout: 10), "eski kart neden yapmadığını söylemedi")
        tab("Bugün")
        XCTAssertTrue(eventOnToday("21:00").exists, "saati değişen etkinlik silinmiş ya da değişmemiş")
        app.terminate()
        start(fresh: false, asks: true)
        XCTAssertTrue(eventOnToday("21:00").exists, "yeniden açınca etkinlik yok")
        XCTAssertFalse(any("20:00", "Doğum günü").exists, "eski saatli ikinci bir etkinlik var")

        tab("Koç")
        say("Doğum gününü yine takvimden sil", answer: "Siliyorum.")
        tickAndRun("Takvimden sil", "etkinlik silinmedi")
        tab("Bugün")
        XCTAssertTrue(any("Doğum günü").waitForNonExistence(timeout: 10), "etkinlik Bugün'de duruyor")
        tab("Koç")
        newestUndo()
        tab("Bugün")
        XCTAssertTrue(eventOnToday("21:00").waitForExistence(timeout: 10), "geri alınan etkinlik dönmedi")
        app.terminate()
        start(fresh: false)
        XCTAssertTrue(eventOnToday("21:00").exists, "yeniden açınca geri alınan etkinlik yok")
    }




    private func planTheHour() {
        tab("Bugün")
        let note = any("plana henüz yerleşmedi")
        for _ in 0..<6 where !note.exists { app.swipeDown() }
        XCTAssertTrue(note.waitForExistence(timeout: 10), "eklenen saat Bugün'de söylenmiyor")
        tab("Koç")
        say("Bugün spor yok, 14.17 Fizyo 53 dk", answer: "Sporsuz plan.")
        applyPlan()
        tab("Bugün")
    }

    private func fixedRow(_ label: String) -> XCUIElement {
        let row = app.buttons[label].firstMatch
        _ = row.waitForExistence(timeout: 2)
        for _ in 0..<6 where !row.exists { app.swipeUp() }
        return row
    }




    func testASentPhotoIsSeenAndStays() {
        tab("Koç")
        let more = app.buttons["Ekle ve seçenekler"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 10), "Ekle düğmesi yok")

        more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let add = app.buttons["Fotoğraf ekle"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Fotoğraf ekle yok")
        add.tap()
        let samples = app.images.matching(NSPredicate(format: "identifier == 'PXGGridLayout-Info' OR label BEGINSWITH 'Photo,' OR label BEGINSWITH 'Fotoğraf,'"))
        XCTAssertTrue(samples.firstMatch.waitForExistence(timeout: 30), "fotoğraf seçici boş: "
            + app.images.allElementsBoundByIndex.prefix(8).map { $0.identifier + "|" + $0.label }.joined(separator: " ; "))

        samples.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let remove = any("Fotoğrafı kaldır")
        XCTAssertTrue(remove.waitForExistence(timeout: 20), "seçilen fotoğraf yazı alanına gelmedi")
        say("Bu fotoğrafa bak", answer: "Merhaba, buradayım.")
        let sent = app.buttons["Gönderilen fotoğrafı aç"].firstMatch
        func isSeen(_ when: String) {
            XCTAssertTrue(sent.waitForExistence(timeout: 10), "fotoğraf sohbette yok (\(when))")
            XCTAssertGreaterThan(sent.frame.height, 60, "fotoğraf görünmeyecek kadar küçük (\(when))")
            XCTAssertFalse(any("Fotoğraf bu cihazda bulunmuyor").exists, when)
        }
        isSeen("gönderince")
        show(sent, "gönderilen fotoğraf")
        sent.tap()
        XCTAssertTrue(app.images["Gönderilen fotoğraf"].firstMatch.waitForExistence(timeout: 10), "büyük hâli açılmadı")
        let picture = XCTAttachment(screenshot: app.screenshot()); picture.lifetime = .keepAlways; self.add(picture)
        app.navigationBars["Fotoğraf"].buttons["Kapat"].tap()
        XCTAssertTrue(app.navigationBars["Fotoğraf"].waitForNonExistence(timeout: 5), "kapanmadı")
        reopen()
        tab("Koç")
        isSeen("yeniden açınca")
    }




    func testAFixedHourIsTakenAwayAndComesBack() {
        tab("Koç")
        say("Şimdi bir saat kurs var, sabit yaz", answer: "Sabit saati yazıyorum.")
        cardHasRun("sabit saat eklenmedi")
        planTheHour()
        XCTAssertTrue(fixedRow("Tamamla: Kurs").waitForExistence(timeout: 10), "sabit saat Bugün'de yok")
        tab("Koç")
        say("Kursu bugünden kaldır", answer: "Sabit saati kaldırıyorum.")
        cardHasRun("sabit saat kaldırılmadı")
        tab("Bugün")
        XCTAssertTrue(app.buttons["Tamamla: Kurs"].waitForNonExistence(timeout: 10), "sabit saat Bugün'de duruyor")
        tab("Koç")
        newestUndo()
        tab("Bugün")
        XCTAssertTrue(fixedRow("Tamamla: Kurs").waitForExistence(timeout: 10), "geri alınan sabit saat dönmedi")
        reopen()
        XCTAssertTrue(fixedRow("Tamamla: Kurs").exists, "yeniden açınca sabit saat yok")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Tamamla: Kurs'")).count, 1, "sabit saat bir kez olmalı")
    }






    func testAWeeklyFixedHourComesBackWithItsMark() {
        tab("Koç")
        say("Bundan sonra her gün nöbet var, sabit yaz", answer: "Sabit saati yazıyorum.")
        cardHasRun("haftalık sabit saat eklenmedi")
        planTheHour()
        let open = fixedRow("Tamamla: Nöbet")
        XCTAssertTrue(open.waitForExistence(timeout: 10), "haftalık sabit saat Bugün'de yok")
        show(open, "Tamamla: Nöbet")
        open.tap()
        XCTAssertTrue(app.buttons["Geri al: Nöbet"].waitForExistence(timeout: 10), "sabit saat işaretlenmedi")
        tab("Koç")
        say("Nöbeti kalıcı kaldır", answer: "Sabit saati kaldırıyorum.")

        tickAndRun("Sabit zamanı kalıcı kaldır", "haftalık sabit saat kaldırılmadı")
        XCTAssertTrue(any("Sabit zamanı kalıcı kaldır").waitForExistence(timeout: 10), "kaldırma kartı yok")
        newestUndo()
        XCTAssertTrue(any("Geri alındı").waitForExistence(timeout: 10), "kart geri alınmadı")
        tab("Bugün")
        XCTAssertTrue(fixedRow("Geri al: Nöbet").waitForExistence(timeout: 10), "geri alınca işaret gitmiş")
        reopen()
        XCTAssertTrue(fixedRow("Geri al: Nöbet").exists, "yeniden açınca işaret yok")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Geri al: Nöbet'")).count, 1, "sabit saat bir kez olmalı")
        XCTAssertFalse(app.buttons["Tamamla: Nöbet"].exists, "işaretsiz ikinci bir sabit saat var")
    }


    func testAnEventWrittenByHandKeepsItsEndAndTravel() {

        writeDay("19:00-19:30 Kitap okuma")
        XCTAssertTrue(app.staticTexts["Bugünün planı"].waitForExistence(timeout: 5))
        openDay()

        let plus = app.navigationBars["Takvim"].buttons["Etkinlik ekle"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 5), "Etkinlik ekle yok"); plus.tap()
        XCTAssertTrue(app.navigationBars["Yeni etkinlik"].waitForExistence(timeout: 5), "Yeni etkinlik açılmadı")
        let name = app.textFields["Etkinlik adı"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5)); name.tap(); name.typeText("Doğum günü\n")
        setClock("Başlangıç", hour: "20")
        setClock("Bitiş", hour: "22")

        let travel = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Gidiş süresi'")).firstMatch
        show(travel, "Gidiş süresi"); travel.tap()
        let minutes = app.pickerWheels.element(boundBy: 1)
        show(minutes, "Gidiş süresi çarkı"); minutes.adjust(toPickerWheelValue: "30 dk")
        XCTAssertTrue(travel.waitForExistence(timeout: 5)); XCTAssertEqual(travel.value as? String, "30 dk", "yol 30 dk olmadı")
        let add = app.navigationBars["Yeni etkinlik"].buttons["Ekle"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "Ekle yok"); add.tap()

        XCTAssertTrue(app.navigationBars["Yeni etkinlik"].waitForNonExistence(timeout: 5), "19:30'da biten iş çakışma sayıldı")
        XCTAssertTrue(any("20:00–22:00 · 30 dk yol").waitForExistence(timeout: 5), "etkinlik saatleriyle eklenmedi")
        app.navigationBars["Takvim"].buttons["Kapat"].tap()
        reopen()
        eventHasItsHours()
        tab("Bugün")
        let before = any("Kitap okuma")
        for _ in 0..<6 where !before.exists { app.swipeUp() }
        XCTAssertTrue(before.exists, "19:30'da biten iş kalmadı")
        theWayThereIsTaken()
    }



    func testAnEventOnAcceptedWorkIsSaid() {
        writeDay("20:15-20:45 Kitap okuma")
        XCTAssertTrue(app.staticTexts["Bugünün planı"].waitForExistence(timeout: 5))
        tab("Koç")
        say("Bugün 20.00-22.00 doğum günü var, yol 30 dk", answer: "Takvime ekliyorum.")
        let go = app.buttons["Yap"].firstMatch
        if go.waitForExistence(timeout: 5) { show(go, "Yap"); go.tap() }
        tab("Bugün")
        let clash = any("20:15", "takvimle çakışan")
        for _ in 0..<4 where !clash.exists { app.swipeDown() }
        XCTAssertTrue(clash.waitForExistence(timeout: 5), "çakışma söylenmedi")
        let work = any("Kitap okuma")
        for _ in 0..<6 where !work.exists { app.swipeUp() }
        XCTAssertTrue(work.exists, "kabul edilmiş iş kayboldu")
        eventHasItsHours()
    }


    private func openDay() {
        tab("İlerleme")
        XCTAssertTrue(app.navigationBars["İlerleme"].waitForExistence(timeout: 10))
        show(app.buttons["Günü düzenle"].firstMatch, "Günü düzenle")
        Thread.sleep(forTimeInterval: 1)
        app.buttons["Günü düzenle"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Takvim"].waitForExistence(timeout: 5), "günün takvimi açılmadı")
    }

    private func eventHasItsHours() {
        openDay()
        let row = any("20:00–22:00 · 30 dk yol")
        for _ in 0..<4 where !row.exists { app.swipeUp() }
        XCTAssertTrue(row.exists, "bitiş ya da yol kalmadı")
        app.navigationBars["Takvim"].buttons["Kapat"].tap()
        XCTAssertTrue(app.navigationBars["Takvim"].waitForNonExistence(timeout: 5))
        tab("Bugün")
        for _ in 0..<6 { app.swipeDown() }
    }

    private func theWayThereIsTaken() {
        writeDay("19:20-19:50 Dolap düzeni", apply: false)
        XCTAssertTrue(any("çakış").waitForExistence(timeout: 5), "yol saatine iş yazılabildi")
        XCTAssertFalse(app.navigationBars["Plan önizlemesi"].exists)
    }
    private func turnOn(_ name: String) {
        let toggle = app.switches[name].firstMatch
        show(toggle, name)

        for _ in 0..<3 where toggle.value as? String == "0" {
            toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertEqual(toggle.value as? String, "1", "\(name) açılmadı")
    }

    private func setClock(_ name: String, hour: String) {


        let named = app.datePickers[name].firstMatch
        if named.waitForExistence(timeout: 2) {
            show(named, name); named.buttons.firstMatch.tap()
        } else {
            let all = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Saat Seçici' OR label CONTAINS[c] 'Time Picker'"))
            let button = all.element(boundBy: name == "Bitiş" ? 1 : 0)
            show(button, name); button.tap()
        }
        let wheel = app.pickerWheels.firstMatch
        XCTAssertTrue(wheel.waitForExistence(timeout: 5), "\(name) tekerleği açılmadı")
        wheel.adjust(toPickerWheelValue: hour)


        app.navigationBars["Yeni etkinlik"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(wheel.waitForNonExistence(timeout: 5), "\(name) tekerleği kapanmadı")
    }


    func testTomorrowsPlanIsNotToday() {
        tab("Koç")
        say("Yarın 14.17 Fizyo 53 dk", answer: "Yarının planı.")
        applyPlan()
        tab("Bugün")
        XCTAssertTrue(app.staticTexts["Bugünün planı"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Tamamla: TUS çalışması"].exists, "yarının işi bugüne yazıldı")
        XCTAssertTrue(any("Antrenman").exists, "bugünün planı değişti")
        app.buttons["Sonraki gün"].firstMatch.tap()
        XCTAssertTrue(any(lesson, "53 dk").waitForExistence(timeout: 10), "yarının planı yarında yok")
        app.buttons["Bugüne dön"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Bugünün planı"].waitForExistence(timeout: 5))
    }


    func testTheAppliedPlanIsTakenBack() {
        tab("Koç")
        say("Bugün spor yok, 14.17 Fizyo 53 dk", answer: "Sporsuz plan.")
        applyPlan()
        tab("Bugün")
        planHas("14:17", lesson, "53 dk")
        let undo = app.buttons["Planı geri al"].firstMatch
        for _ in 0..<4 where !(undo.exists && undo.isHittable) { app.swipeDown() }
        XCTAssertTrue(undo.waitForExistence(timeout: 5)); undo.tap()
        XCTAssertTrue(app.buttons["Tamamla: TUS çalışması"].waitForNonExistence(timeout: 5), "geri alınmadı")
        XCTAssertTrue(any("Antrenman").waitForExistence(timeout: 5), "önceki plan dönmedi")
    }


    func testADoubleTapSendsOnce() {
        tab("Koç")
        say("250 ml su içtim", twice: true, answer: "Yazdım.")

        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == '250 ml su içtim'")).count, 1, "mesaj iki kez gitti")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Su: +250 ml'")).count, 1, "iki işlem kartı var")
        tab("İlerleme")
        let water = any("Su: 250 ml")
        for _ in 0..<6 where !water.exists { app.swipeUp() }
        XCTAssertTrue(water.exists, "su bir kez yazılmadı")
    }


    func testABrokenAnswerWritesNothing() {
        tab("Koç")
        say("Bugün 14.17 Fizyo 53 dk, bunu yarıda kes", answer: "Yanıt yarım kaldı")
        XCTAssertTrue(any("Yarım kalan örnek").exists, "okunan kısım gösterilmedi")
        XCTAssertFalse(app.buttons["Planı uygula"].exists, "yarım plan uygulanabiliyor")
        say("Bugün 14.17 Fizyo 53 dk, bunu başta kes", answer: "Bağlantı koptu")
        XCTAssertFalse(app.buttons["Planı uygula"].exists, "yarım plan uygulanabiliyor")
        tab("Bugün")
        XCTAssertFalse(app.buttons["Tamamla: TUS çalışması"].exists)
        reopen()
        XCTAssertFalse(app.buttons["Tamamla: TUS çalışması"].exists)
        XCTAssertTrue(any("Antrenman").exists)
    }





    func testATickedLessonTakesHisTime() {
        tab("Koç")
        say("Bugün 14.17 Fizyo 53 dk", answer: "Planı yazdım.")
        applyPlan()
        tab("Bugün")
        let tick = app.buttons["Tamamla: TUS çalışması"].firstMatch
        show(tick, lesson); tick.tap()
        let ask = app.alerts["Ne kadar çalıştın?"]
        XCTAssertTrue(ask.waitForExistence(timeout: 5), "süre sorulmadı")
        XCTAssertTrue(ask.buttons["Planlanan kadar: 53 dk"].exists)
        ask.textFields.firstMatch.tap()
        ask.textFields.firstMatch.typeText("17")
        ask.buttons["Yazdığım süreyi kaydet"].tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Geri al: TUS çalışması"].waitForExistence(timeout: 5))
        reopen()
        XCTAssertTrue(app.buttons["Geri al: TUS çalışması"].waitForExistence(timeout: 5), "işaret kalmadı")
        tab("TUS")
        app.buttons["TUS menüsü"].firstMatch.tap()
        let records = app.buttons["Kayıtlar"].firstMatch
        XCTAssertTrue(records.waitForExistence(timeout: 5)); records.tap()
        XCTAssertTrue(app.navigationBars["Kayıtlar"].waitForExistence(timeout: 15))
        XCTAssertTrue(any("Fizyo", "17 dk").waitForExistence(timeout: 5), "17 dk kaydı yok")
    }


    func testTheStopwatchIsSaved() {
        let before = unassignedRecords()
        reopen()
        tab("TUS")
        let begin = app.buttons["Başlat"].firstMatch
        XCTAssertTrue(begin.waitForExistence(timeout: 10)); begin.tap()
        let pause = app.buttons["Duraklat"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 10)); Thread.sleep(forTimeInterval: 2); pause.tap()
        let on = app.buttons["Devam et"].firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 5)); on.tap()
        let end = app.buttons["Bitir"].firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 5)); end.tap()
        let page = app.navigationBars["Çalışmayı kaydet"]
        XCTAssertTrue(page.waitForExistence(timeout: 10), "kaydetme sayfası açılmadı")
        page.buttons["Kaydet"].tap()


        if app.staticTexts["Kaydedildi"].waitForExistence(timeout: 3) { page.buttons["Kapat"].tap() }
        XCTAssertTrue(page.waitForNonExistence(timeout: 5), "kaydetme sayfası kapanmadı")
        XCTAssertTrue(app.buttons["Başlat"].firstMatch.waitForExistence(timeout: 5))
        reopen()
        XCTAssertEqual(unassignedRecords(), before + 1, "tek yeni atanmamış kayıt olmalı")
    }


    private func unassignedRecords() -> Int {
        tab("TUS")
        app.buttons["TUS menüsü"].firstMatch.tap()
        let records = app.buttons["Kayıtlar"].firstMatch
        XCTAssertTrue(records.waitForExistence(timeout: 5)); records.tap()
        XCTAssertTrue(app.navigationBars["Kayıtlar"].waitForExistence(timeout: 15))
        app.segmentedControls.buttons["Atanmamış"].tap()
        Thread.sleep(forTimeInterval: 1)
        return app.buttons.matching(NSPredicate(format: "label CONTAINS 'Atanmamış çalışma'")).count
    }


    func testTheDayIsWrittenByHand() {
        writeDay("21:10-21:35 Kitap okuma")
        XCTAssertTrue(app.staticTexts["Bugünün planı"].waitForExistence(timeout: 5))
        for again in [false, true] {
            if again { reopen() }
            let row = any("Kitap okuma", "25 dk")
            for _ in 0..<6 where !row.exists { app.swipeUp() }
            XCTAssertTrue(row.exists, "yazılan iş 25 dk olarak planda yok")

            let clock = app.staticTexts["21:10"].firstMatch
            XCTAssertTrue(clock.exists, "21:10 planda yok")
            XCTAssertLessThan(abs(clock.frame.midY - row.frame.midY), 60, "saat başka işin yanında")
        }
    }


    private func writeDay(_ text: String, apply: Bool = true) {
        let open = app.buttons["Günümü planla"].firstMatch
        show(open, "Günümü planla"); open.tap()
        let box = app.textViews["Gün planın"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 5)); box.tap()
        box.typeText(text)
        closeKeyboard()
        let look = app.buttons["Saatli planı önizle"].firstMatch
        show(look, "Saatli planı önizle"); look.tap()
        guard apply else { return }
        XCTAssertTrue(app.navigationBars["Plan önizlemesi"].waitForExistence(timeout: 5), "önizleme açılmadı")
        let button = app.buttons["Planı uygula"].firstMatch
        show(button, "Planı uygula"); button.tap()
    }


    func testPastDaysAndEveryPageOpen() {
        app.buttons["Önceki gün"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Bugüne dön"].firstMatch.waitForExistence(timeout: 5))

        tab("Yaşam")
        let bar = app.descendants(matching: .any)["past-day-bar"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "Yaşam dünü göstermiyor")
        app.buttons["15 dakika bateri ekle"].firstMatch.tap()
        XCTAssertTrue(any("Bateri +15 dk eklendi · ").waitForExistence(timeout: 5), "dünün kaydı denmedi")
        bar.buttons["Bugüne dön"].firstMatch.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bateri' AND label CONTAINS '15 dk'")).firstMatch.exists, "dünün kaydı bugüne yazıldı")
        tab("Bugün")
        XCTAssertTrue(app.staticTexts["Bugünün planı"].waitForExistence(timeout: 5))
        tab("Yaşam")
        XCTAssertTrue(app.staticTexts["Vücut ölçümleri"].firstMatch.waitForExistence(timeout: 10))
        tab("İlerleme")
        XCTAssertTrue(app.navigationBars["İlerleme"].waitForExistence(timeout: 10))
        tab("Koç")
        XCTAssertTrue(app.buttons["Gönder"].firstMatch.waitForExistence(timeout: 10))
        tab("TUS")
        XCTAssertTrue(app.buttons["Başlat"].firstMatch.waitForExistence(timeout: 10))

        XCTAssertFalse(app.buttons["Yol haritası"].exists)
    }
}
