import Foundation
import SharedKernel





public enum TodayText {

    public static func recordDay(_ key: String) -> String {
        guard let d = try? CoachPilotState.day(fromKey: key) else { return key }
        return dayName(d).split(separator: " ").prefix(2).joined(separator: " ")
    }


    public static func dayName(_ day: LocalDay) -> String {
        let months = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
        let days = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
        return "\(day.day) \(months[day.month - 1]) \(days[day.isoWeekday - 1])"
    }



    public static func clock(_ minute: Int) -> String {
        var m = min(max(minute, 0), MinuteRange.maxEnd)
        if m > 24 * 60 { m -= 24 * 60 }
        return String(format: "%02d:%02d", m / 60, m % 60)
    }



    public static func planned(_ item: PlannedItem, in input: CoachPilotState.InputRecord) -> String {
        CoachPilotState.mealIDs(in: input).contains(item.taskID.rawValue) ? "acıkınca · " + duration(item.range.duration) : range(item.range)
    }

    public static func range(_ r: MinuteRange) -> String { "\(clock(r.start))–\(clock(r.end))" }




    public static func typedClock(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 5 else { return nil }
        func digits(_ s: Substring) -> Bool { !s.isEmpty && s.allSatisfy { $0 >= "0" && $0 <= "9" } }
        var h: Int?, m: Int?
        let marks: Set<Character> = [":", ".", ",", " "]
        let parts = t.split(omittingEmptySubsequences: false, whereSeparator: { marks.contains($0) })
        if parts.count == 2, digits(parts[0]), digits(parts[1]), parts[0].count <= 2, parts[1].count == 2 {
            h = Int(parts[0]); m = Int(parts[1])
        } else if parts.count == 1, digits(parts[0]) {
            let d = parts[0]
            switch d.count {
            case 1, 2: h = Int(d); m = 0
            case 3, 4: h = Int(d.dropLast(2)); m = Int(d.suffix(2))
            default: return nil
            }
        }
        guard let h, let m, (0...23).contains(h), (0...59).contains(m) else { return nil }
        return String(format: "%02d:%02d", h, m)
    }

    public static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        switch (h, m) {
        case (0, _): return "\(m) dk"
        case (_, 0): return "\(h) sa"
        default: return "\(h) sa \(m) dk"
        }
    }





    public static func studyShortfall(goal: Int?, fitted: Int, ahead: Bool = false) -> String? {
        guard let goal, goal > 0, fitted < goal else { return nil }
        let when = ahead ? "O gün" : "Bugün"
        let placed = fitted > 0 ? "plana \(duration(fitted)) girdi" : "plana TUS süresi girmedi"
        return "\(when) \(duration(goal)) sığmıyor; \(placed)."
    }






    public static func dayTarget(hasPlan: Bool, plannedStudy: Int?, unplaced: Int) -> String {
        guard hasPlan else { return "Plan henüz oluşturulmadı" }
        let planned = plannedStudy ?? 0
        let left = unplaced > 0 ? "\(duration(unplaced)) sığmadı" : nil
        if planned == 0 {
            return left.map { "Plana TUS girmedi; \($0)" } ?? "Bu planda TUS süresi yok"
        }
        return "Plandaki TUS: \(duration(planned))" + (left.map { " · \($0)" } ?? "")
    }

    public static func state(_ s: TodayItemState) -> String {
        switch s {
        case .done: return "Bitti"
        case .inProgress: return "Sürüyor"
        case .now: return "Şimdi"
        case .upcoming: return "Sırada"
        case .timePassed: return "Saati geçti"
        }
    }

    public static func dayType(_ t: DayType) -> String {
        switch t {
        case .normal: return "Normal"
        case .shift: return "Nöbet günü"
        case .lowEnergy: return "Yorgun"
        }
    }

    public static func level(_ l: PlanLevel) -> String {
        switch l {
        case .a: return "Dolu gün"
        case .b: return "Normal gün"
        case .c: return "Hafif gün"
        }
    }

    public static func tier(_ t: TaskTier) -> String {
        switch t {
        case .minimum: return "Mutlaka"
        case .normal: return "Normal"
        case .ideal: return "Fırsat olursa"
        }
    }

    public static func overflow(_ r: OverflowReason) -> String {
        switch r {
        case .notInLevel: return "Bu seviyede yok"
        case .capacityExceeded: return "Bugünkü süreye sığmadı"
        case .noFreeSlot: return "Bugün kalan saatlere sığmadı"
        case .conflictingTask: return "Aynı iş iki farklı şekilde kayıtlı"
        case .tiredDay: return "Yorgun gün: başka güne kaldı"
        case .tooLate: return "20.00'den önce yer kalmadı"
        }
    }


    public static func conflict(_ c: PlanConflict, title: (RecordID) -> String) -> String {
        switch c {
        case .lockedOverlapsBlock(let t, _): return "Kilitli “\(title(t))” sabit bir zamanla çakışıyor"
        case .lockedOverlapsLocked(let a, let b): return "Kilitli “\(title(a))” ile “\(title(b))” çakışıyor"
        case .lockedOutsideWindow(let t): return "Kilitli “\(title(t))” uyanık saatlerin dışında"
        case .conflictingLock(let t): return "“\(title(t))” için iki farklı kilit var"
        case .conflictingBlock: return "Bir sabit zaman iki farklı şekilde kayıtlı"
        case .lockedStudyTooLate(let t): return "Kilitli “\(title(t))” dersin son saatinden (00:30) sonra bitiyor"
        case .overCapacity(let used, let cap):
            return "Biten ve kilitli işler (\(duration(used))) bugünkü süreyi (\(duration(cap))) aşıyor"
        }
    }


    public static func diffSummary(_ d: PlanDiff) -> [String] {
        guard !d.identical else { return [] }
        var lines: [String] = []
        func add(_ n: Int, _ text: String) { if n > 0 { lines.append("\(n) iş \(text)") } }
        add(d.added.count, "plana giriyor")
        add(d.moved.count, "başka saate taşınıyor")
        add(d.newlyOverflowed.count, "bekleyenlere gidiyor")
        add(d.leftOverflow.count, "bekleyenlerden plana dönüyor")
        add(d.removed.count, "plandan çıkıyor")
        if !d.keptLocked.isEmpty { lines.append("Kilitli \(d.keptLocked.count) iş yerinde kalıyor") }
        if d.dayTypeChanged || d.levelChanged { lines.append("Enerji seçimi değişiyor") }
        if !d.conflictsAdded.isEmpty { lines.append("\(d.conflictsAdded.count) yeni çakışma kararını bekliyor") }
        if !d.conflictsResolved.isEmpty { lines.append("\(d.conflictsResolved.count) çakışma çözülüyor") }
        if lines.isEmpty { lines.append("Küçük düzenlemeler") }
        return lines
    }




    public static func greeting(hour: Int, name: String?) -> String {
        let word: String
        switch hour {
        case 5..<12: word = "Günaydın"
        case 12..<18: word = "İyi günler"
        default: word = "İyi akşamlar"
        }
        guard let name = name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return word }
        return "\(word) \(name)"
    }


    public static let dailyLines: [String] = [
        "Bugün tek bir işi bitirmek, hiç başlamamaktan iyidir.",
        "Odak bir kas gibidir; her oturum onu biraz güçlendirir.",
        "Mükemmel gün yok; yapılmış gün var.",
        "Önce başla, motivasyon arkadan gelir.",
        "Küçük adımlar, büyük sınavları kazandırır.",
        "Bugün çalıştığın her konu, sınav günü sana geri döner.",
        "Telefonu uzağa koy, 25 dakika yeter.",
        "Yorulduğunda dur, ama bırakma.",
        "Dün ne olduysa oldu; bugün yeni bir sayfa.",
        "Düzenli az, düzensiz çoktan iyidir.",
        "Bir soru daha, bir sayfa daha.",
        "Hedefin uzak görünebilir; yol bugünden geçiyor.",
        "Zor konu, en çok kazandıran konudur.",
        "Dinlenmek de planın bir parçası.",
        "Kendinle yarış, başkasıyla değil.",
        "Sabır, en iyi çalışma yöntemidir.",
        "Bugün kendine teşekkür edeceğin bir iş yap.",
        "Bir saatlik derin odak, dört saatlik dağınıklıktan iyidir.",
        "Başladığın işi bitir, sonra yenisine geç.",
        "Bedenine iyi bak; zihnin de iyi çalışsın.",
        "Her gün biraz, her hafta çok.",
        "Planın sana hizmet eder, sen plana değil.",
        "Bugünün emeği, yarının rahatlığı.",
        "Zorlandığın yerde öğreniyorsun.",
        "Erteleme değil, ilk beş dakika.",
        "Tekrar, kalıcılığın anahtarıdır.",
        "Bir mola ver, su iç, devam et.",
        "Sen bu yola boşuna çıkmadın.",
        "Yavaş da olsa ilerliyorsun; bu yeter.",
        "Bugün de masaya otur; gerisi gelir.",
        "Disiplin, motivasyonun bittiği yerde başlar.",
    ]

    public static func dailyLine(for day: LocalDay) -> String {
        let epoch = (try? LocalDay(year: 2000, month: 1, day: 1)) ?? day
        let n = dailyLines.count
        return dailyLines[((day.days(since: epoch) % n) + n) % n]
    }



    public static func line(step: Int) -> String {
        let n = dailyLines.count
        return dailyLines[((step % n) + n) % n]
    }


    public static func startNudge(title: String) -> (title: String, body: String) {
        let t = title.lowercased(with: Locale(identifier: "tr_TR"))
        let head: String
        if t.contains("tus") || t.contains("ders") || t.contains("konu") || t.contains("soru")
            || t.contains("tekrar") || t.contains("deneme") || t.contains("çalış") {
            head = "Hadi derse! 📚"
        } else if t.contains("spor") || t.contains("antrenman") || t.contains("koşu") || t.contains("yürüyüş") {
            head = "Hadi spora! 💪"
        } else if t.contains("bateri") || t.contains("davul") {
            head = "Hadi bateriye! 🥁"
        } else if t.contains("okuma") || t.contains("kitap") {
            head = "Hadi okumaya! 📖"
        } else {
            head = "Sıradaki işin zamanı ⏰"
        }
        return (head, title)
    }
}

