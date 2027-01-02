#if AYUMI_SHOTS
import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif





@MainActor
enum ShotRoute {
    static let name = ProcessInfo.processInfo.environment["AYUMI_SHOT"] ?? "today"



    static func wipeIfAsked() {
        guard ProcessInfo.processInfo.environment["AYUMI_FRESH"] == "1" else { return }
        let base = URL.applicationSupportDirectory
        for file in (try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: file)
        }
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
    }

    static var studyPath: [StudyPilotPage] {
        switch name {
        case "tus-kitaplar": return [.library]
        case "tus-kaynaklar": return [.library, .catalog]
        case "tus-sira": return [.library, .bookOrder]
        case "tus-doldurma": return [.library, .fill]
        case "tus-oneri": return [.library, .plan]
        case "tus-kitap": return [.library, .book(bookA)]
        case "tus-kitap-bilgi": return [.library, .book(bookA), .bookInfo(bookA)]
        case "tus-raf", "tus-raf-tur", "tus-raf-bos": return [.library]
        case "tus-raf-kitap", "tus-raf-tur-kitap": return [.library, .book(bookA)]
        case "tus-raf-yeni": return [.library, .book(shelfNew)]
        case "tus-soru-kitabi": return [.library, .book(bookQ)]
        case "tus-tekrar": return [.reviews]
        case "tus-yanlis": return [.wrong]
        case "tus-kayitlar": return [.history]
        case "tus-kayit-ekle": return [.history, .record]
        case "tus-turlar": return [.library, .roadmap]
        case "tus-hedef": return [.library, .progress]
        case "tus-kartlar": return [.cards]
        case "tus-kart-deste": return [.cards, .cardDeck(deck)]
        case "tus-kart-serbest": return [.cards, .cardFree(deck: deck, topic: nil)]
        case "tus-toplu": return [.library, .catalog, .bulk]
        default: return []
        }
    }

    static var lifePath: [LifePage] {
        switch name {
        case "yasam-beslenme": return [.food]
        case "yasam-antrenman": return [.workout]
        case "yasam-bateri": return [.drums]
        case "yasam-uyku": return [.sleep]
        case "yasam-vucut": return [.body]
        case "yasam-saglik": return [.health]
        case "yasam-kartlar": return [.cards]
        default: return []
        }
    }

    static var studyOpened = false



    static func note(_ text: String) {
        guard let path = ProcessInfo.processInfo.environment["AYUMI_LOG"] else { return }
        let line = String(format: "%.3f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)) + text + "\n"
        if let file = FileHandle(forWritingAtPath: path) {
            file.seekToEndOfFile(); file.write(Data(line.utf8)); try? file.close()
        } else { try? Data(line.utf8).write(to: URL(fileURLWithPath: path)) }
    }

    static let bookA = UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!
    static let deck = UUID(uuidString: "00000000-0000-4000-8000-00000000000D")!
    static let bookQ = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
    static let shelfNew = UUID(uuidString: "00000000-0000-4000-8000-0000000000A2")!
    static let bookB = UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!



    private static func seedShelf(_ study: StudyPilotScreenModel, on day: LocalDay) {
        let reading = name.hasPrefix("tus-raf-tur")
        let filled = UUID(), third = UUID(), fourth = UUID()
        let problem = study.clockEdit { ws in
            let subjects: [(id: UUID, title: String)] = [(filled, "Patoloji"), (bookA, "Farmakoloji"), (third, "Mikrobiyoloji"),
                                                         (fourth, "Biyokimya"), (shelfNew, "Anatomi")]
            let sources = subjects.map { StudySourceDraft(id: $0.id, title: $0.title, course: $0.title, group: .basic, pageCount: 320) }
                + [StudySourceDraft(id: bookQ, title: "Farmakoloji Soru", course: "Farmakoloji", group: .basic, pageCount: nil)]
            let names = ["Genel farmakoloji", "Otonom sinir sistemi", "Kardiyovasküler", "Antibiyotikler", "Santral sinir sistemi"]
            let chapters = names.enumerated().map { StudyTopicDraft(id: UUID(), sourceID: bookA, parentID: nil, title: $1,
                                                                    firstPage: 1 + $0 * 60, lastPage: 60 + $0 * 60) }
            let asked = StudyTopicDraft(id: UUID(), sourceID: bookQ, parentID: nil, title: "Otonom sinir sistemi")
            let part = StudyTopicDraft(id: UUID(), sourceID: bookQ, parentID: asked.id, title: PilotFillStage.Part.allCases[0].title)
            let other = StudyTopicDraft(id: UUID(), sourceID: bookQ, parentID: asked.id, title: PilotFillStage.Part.allCases[1].title)
            try ws.updateCatalog(try StudyCatalog(sources: sources, topics: chapters + [asked, part, other]))
            try ws.setBookKind(bookQ, questions: true)
            try ws.setBookPlan(PilotBookPlan(order: subjects.map(\.id)))
            try ws.editFill { stage in
                var next = stage
                for (chapter, minutes) in zip(chapters, [240, 320, 290, 251, 250]) {
                    next = next.updatingTopic(chapter.id) { $0.videos = [.init(title: nil, minutes: minutes)] }
                }
                next = next.updatingBook(filled) { $0.videoMinutes = 1_500 }
                next = next.updatingBook(third) { $0.videoMinutes = 1_120 }
                next = next.updatingBook(fourth) { $0.videoMinutes = 560 }
                next = next.updatingTopic(part.id) { $0.part = PilotFillStage.Part.allCases[0]; $0.questions = 120 }
                return next.updatingTopic(other.id) { $0.part = PilotFillStage.Part.allCases[1]; $0.questions = 80 }
            }
            let before = try day.adding(days: -1)
            try ws.setBookFilled(true, source: filled, beforeApp: true, on: before)
            for chapter in chapters.prefix(2) { try ws.setChapterFilled(true, chapter: chapter.id, beforeApp: true, on: before) }
            if reading {
                for id in [bookA, third, fourth, shelfNew] { try ws.setBookFilled(true, source: id, beforeApp: true, on: before) }
                try ws.setBookPlan((ws.bookPlan ?? PilotBookPlan(order: [])).marking(filled, finishedOn: before))
                for back in 1...4 {
                    let r = try StudyWorkRecord(id: RecordID(UUID()), day: try day.adding(days: -back), sourceID: RecordID(bookA), topicID: nil,
                                                pages: PageSpan(first: 161 - back * 40, last: 200 - back * 40), secondsByPhase: [.firstLearning: 7_200])
                    try ws.appendStudy(PilotStudyEvent(operation: UUID(), mutation: .save(record: PilotStudyRecord(r), fromTimer: false)))
                }
            }
            let solved = try StudyWorkRecord(id: RecordID(UUID()), day: before, sourceID: RecordID(bookQ), topicID: RecordID(part.id), pages: nil,
                                             secondsByPhase: [.questions: 3_600], questions: QuestionResult(correct: 30, incorrect: 8, blank: 2))
            try ws.appendStudy(PilotStudyEvent(operation: UUID(), mutation: .save(record: PilotStudyRecord(solved), fromTimer: false)))
        }
        if let problem { print("SHOT shelf: \(problem)") }
    }

    static func seed(today: TodayScreenModel, study: StudyPilotScreenModel, life: LifePilotScreenModel) {
        defer {
            if ["odak", "calisiyor", "bitir", "bugun-ogun-sayac"].contains(name) { study.startFree() }
            if name == "odak" { study.focusOpen = true }
            if name == "bitir" { study.finish() }
        }
        guard let day = today.day, study.workspace?.journal.catalog.sources.isEmpty == true else { return }
        if name.hasPrefix("tus-raf") || name == "tus-soru-kitabi" {
            if name != "tus-raf-bos" { seedShelf(study, on: day) }

            today.addTask(title: "TUS çalışması", minutes: 180, tier: .minimum, module: .study)
            if let preview = today.makePreview() { _ = today.accept(preview) }
            return
        }
        let topic = UUID()
        let problem = study.clockEdit { ws in
            let sources = [StudySourceDraft(id: bookA, title: "Örnek Fizyoloji", course: "Fizyoloji", group: .basic, pageCount: 420),
                           StudySourceDraft(id: bookB, title: "Örnek Dahiliye", course: "Dahiliye", group: .clinical, pageCount: 600)]
            let topics = [StudyTopicDraft(id: topic, sourceID: bookA, parentID: nil, title: "Dolaşım", firstPage: 1, lastPage: 60),
                          StudyTopicDraft(id: UUID(), sourceID: bookA, parentID: topic, title: "Kalp döngüsü", firstPage: 10, lastPage: 24)]
            try ws.updateCatalog(try StudyCatalog(sources: sources, topics: topics))
            for back in 0..<10 where back != 4 && (name != "koc-toparlanma" || back > 4) {
                let d = try day.adding(days: -back)
                let r = try StudyWorkRecord(id: RecordID(UUID()), day: d, sourceID: RecordID(back == 0 ? UnassignedStudy.sourceID : bookA), topicID: nil,
                                            pages: back == 0 ? nil : PageSpan(first: 1 + back * 5, last: 5 + back * 5),
                                            secondsByPhase: [.firstLearning: TimeInterval(3600 + back * 900)],
                                            questions: back == 2 ? QuestionResult(correct: 30, incorrect: 8, blank: 2) : nil)
                try ws.appendStudy(PilotStudyEvent(operation: UUID(), mutation: .save(record: PilotStudyRecord(r), fromTimer: false)))
            }
            if name == "tus-prompt" {
                let r = try StudyWorkRecord(id: RecordID(UUID()), day: day, sourceID: RecordID(bookA), topicID: RecordID(topic),
                                            pages: PageSpan(first: 10, last: 14), secondsByPhase: [.firstLearning: 1800], note: "Örnek özel not")
                try ws.appendStudy(PilotStudyEvent(operation: UUID(), mutation: .save(record: PilotStudyRecord(r), fromTimer: false)))
            }
            for (offset, first) in [(-3, 42), (0, 60), (1, 80)] {
                let a = PilotReviewApproval(id: UUID(), subject: .pages(source: bookA, first: first, last: first + 7), due: PilotStudyDay(try day.adding(days: offset)))
                try ws.appendNotebook(.init(operation: UUID(), mutation: .approve(a)))
            }
            let wrong = PilotWrongNote(id: UUID(), sourceID: bookB, topicID: nil, day: PilotStudyDay(day), reason: .confusion, note: "Örnek soru: iki benzer tablo karıştı.")
            try ws.appendNotebook(.init(operation: UUID(), mutation: .addWrong(wrong)))
        }
        if let problem { print("SHOT seed: \(problem)") }
        if name.hasPrefix("tus-kart-") {
            let problem = study.clockEdit { ws in
                let rows = (1...30).map { "Örnek soru \($0)\tÖrnek cevap \($0)" }.joined(separator: "\n")
                let p = try ws.previewCardImport(Data(rows.utf8), format: .ankiText(fileName: "ornek.txt"), newDeckID: deck, title: "Örnek deste")
                _ = try ws.importCards(p)
            }
            if let problem { print("SHOT cards: \(problem)") }
        }
        _ = life.quickTap(.drums); _ = life.quickTap(.drums)
        for back in 1..<8 {
            _ = life.addMeasurement(.weight, value: 71 + Double(back) / 10, condition: .morning, confirmed: true,
                                    takenAt: Date().addingTimeInterval(-86_400 * Double(back)))
        }
        _ = life.addMeasurement(.neck, value: 38, condition: .morning, confirmed: true)
        _ = life.saveMeal(id: nil, title: "Örnek öğle", protein: 40, kcal: 650, carbs: 70, fat: 18, estimate: true)
        _ = life.saveRecipe(.init(name: "Örnek köfte", kilocalories: 450, proteinGrams: 35, carbsGrams: 20, fatGrams: 25, portionGrams: 150))
        let piece = UUID()
        _ = life.savePiece(.init(id: piece, title: "Örnek parça", part: "Nakarat", goalBPM: 120, hard: "Sol el ghost notlar", leftAt: "2. nakarat"))
        _ = life.markPiece(piece, bpm: 95)
        _ = today.addThought("Örnek kavramı akşam araştır")
        life.lastQuick = nil

        if ShotCoach.isOn {


            for block in CoachPilotState.wednesdayDrumsBlocks { _ = today.removeFixed(block.id, everyDay: true) }
            var intent = DayIntent(tasks: [.init(title: "Antrenman", minutes: 75, area: "yasam", start: "16:00")])
            intent.whole = true
            if let p = today.propose(intent, madeAt: Date(), ownerText: "") { _ = today.confirm(p) }
            return
        }
        today.addTask(title: "Antrenman", minutes: 75, tier: .minimum, module: .life)
        today.addTask(title: "TUS çalışması", minutes: 180, tier: .minimum, module: .study)
        if name.hasPrefix("bugun-etkinlik"), let today = life.day {
            life.saveEvent(.init(day: today, minute: 20 * 60, title: "Toplantı"))
            life.saveEvent(.init(day: today, minute: nil, title: "Araç bakımı"))
            if let next = try? today.adding(days: 1) {
                life.saveEvent(.init(day: next, minute: 150, title: "Gece randevusu"))
                life.saveEvent(.init(day: next, minute: 600, title: "Sabah randevusu"))
            }
        }
        if name == "bugun-sigmayan" {
            today.addTask(title: "Uzun iş", minutes: 700, tier: .normal, module: .life)
            today.addTask(title: "Uzun iş 2", minutes: 700, tier: .normal, module: .life)
            today.addTask(title: "Kargo (saatsiz)", minutes: 15, tier: .normal, module: .life)
        }
        if name.hasPrefix("bugun-ogun") {
            today.addTask(title: "Akşam yemeği", minutes: 40, tier: .minimum, module: .life)
            today.addTask(title: "Market", minutes: 10, tier: .normal, module: .life)
            today.addTask(title: "Eczane", minutes: 10, tier: .normal, module: .life)
        }
        if let preview = today.makePreview() { _ = today.accept(preview) }


        if name == "bugun-ileri", let later = try? day.adding(days: (9 - day.isoWeekday) % 7 + 1) {
            let intent = DayIntent(fixed: [.init(title: "Randevu", start: "11:00", end: "12:00")],
                                   tasks: [.init(title: "TUS", minutes: 240, area: "tus"), .init(title: "Market", minutes: 30, area: "yasam")])
            if let p = today.propose(intent, madeAt: Date(), ownerText: "", expectedDay: later, replacingEarlierPlan: true, fromClaude: true) { _ = today.confirm(p) }
            today.historyDay = later
        }
    }
}
#endif
