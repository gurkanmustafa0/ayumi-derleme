import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif



struct TUSRoadmapView: View {
    let facts: StudyBookFacts
    @Environment(\.dismiss) private var dismiss


    @State private var roadmap: StudyRoadmap?
    @State private var memoryFilter: StudyRoadmap.MemoryStatus? = nil


    private struct Key: Equatable {
        let today: LocalDay
        let catalog: StudyCatalog
        let records: [StudyWorkRecord]
        let plan: PilotBookPlan?
        let fill: PilotFillStage?
        let queue: ReviewQueueSnapshot


        let completed: [Completed]
        let wrongSources: [RecordID: RecordID]
        let wrongTopics: [RecordID: RecordID]
    }

    private struct Completed: Equatable {
        let subject: ReviewSubject
        let evidence: ReviewEvidence
    }

    private var key: Key {
        let completed: [Completed] = facts.completed.map { (c: (subject: ReviewSubject, evidence: ReviewEvidence)) -> Completed in
            Completed(subject: c.subject, evidence: c.evidence)
        }
        return Key(today: facts.today, catalog: facts.catalog, records: facts.records, plan: facts.plan,
                   fill: facts.fill, queue: facts.queue, completed: completed,
                   wrongSources: facts.wrongSources, wrongTopics: facts.wrongTopics)
    }



    var embedded = false

    var body: some View {
        if embedded {
            page.navigationTitle("TUS yol haritası")
        } else {
            NavigationStack {
                page
                    .navigationTitle("TUS yol haritası")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } } }
            }
        }
    }

    private var page: some View {
        Group {
            if let roadmap {
                content(roadmap)
            } else {
                ProgressView()
            }
        }
        .task(id: key) {
            let made: StudyRoadmap = StudyRoadmap.make(facts, exam: TUSExam.day)
            roadmap = made
        }
    }

    private func content(_ roadmap: StudyRoadmap) -> some View {
        List { Group {
            Section {
                Text("Kayıtlı \(roadmap.books.count) kitap · tüm eklenen kaynaklar")
                    .font(.subheadline).foregroundStyle(Theme.text)
                Text("Yüzdeler sadece kayıtlı kapsamı gösterir; eksik kitaplar ve soru sayıları tahmini tamamlanmış gösterilmez.")
                    .font(.caption).foregroundStyle(Theme.muted)
                if roadmap.fillingActive {
                    Label("Önce bütün kitapları doldur, ardından 1. tur.", systemImage: "play.rectangle")
                        .foregroundStyle(Theme.currentAccent)
                    Text("Konu kitaplarının tekrarları doldurma bitene kadar bekler; tarihleri değişmez.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                meter("Doldurulan kitaplar", roadmap.fill, unit: "kitap")
                meter("1. tur · okunan", roadmap.first, unit: "sayfa")
                meter("2. tur · tekrar edilen", roadmap.second, unit: "sayfa")
                meter("Soru denemesi hedefi", roadmap.questions, unit: "deneme")
                Text("Bilinen kısım hedeflerinde kayıtlı denemeler sayılır (en çok hedef kadar); benzersiz soru kimliği yok, tekrar denemesi de sayılabilir. Girilmemiş kısım/adedin kapsamı belirsizdir; açıkça 0 girildiyse iş yoktur.")
                    .font(.caption).foregroundStyle(Theme.muted)
                if let start = roadmap.secondStartsAfter {
                    Text("2. tur: " + StudyTurkish.date(start) + " sonrasındaki kayıtlı tekrar sayfaları.")
                        .font(.caption).foregroundStyle(Theme.muted)
                } else {
                    Text("2. tur, doldurmada izlenen kitaplar dolup tüm konu kitaplarının 1. turu bittikten sonra sayılır. Ara tekrarlar ayrı tutulur.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            } header: { Text("TUS yol haritası") }

            Section {
                LabeledContent("Hedef sınav", value: TUSExam.label)
                workload("Doldurma", roadmap.fillWork)
                workload("1. tur", roadmap.firstWork)
                workload("2. tur", roadmap.secondWork)
                workload("Soru denemesi hedefi", roadmap.questionWork)
                if let rate = roadmap.recentMinutesPerDay, rate < Double(Int.max) {
                    LabeledContent("Son 14 gün / gün", value: TUSBooks.minutes(max(0, Int(rate.rounded(.down)))))
                } else {
                    Text("Günlük ölçülen hız için veri yetersiz.").font(.caption).foregroundStyle(Theme.muted)
                }
                if let end = roadmap.finish {
                    LabeledContent("Tahmini bitiş", value: StudyTurkish.date(end))
                } else {
                    Text("Tüm aşamalar için yeterli ölçüm ve kapsam olmadan toplam bitiş tahmini yapılmaz.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                if let required = roadmap.minutesPerDayForExam {
                    LabeledContent("Hedefe kadar / gün", value: TUSBooks.minutes(required))
                }
                if let extra = roadmap.extraMinutesPerDay {
                    LabeledContent("Son hıza ek / gün", value: TUSBooks.minutes(extra))
                }
                Text("Aynı aşamaya ait en az iki günün ölçümü gerekir. 1. tur hızı yalnız yeni benzersiz sayfaların artışından; 2. tur ve soru denemesi tahmini brüt kayıt hızından hesaplanır, tekrar eden sayfa/denemeler bu tahmini iyimser yapabilir. Günlük ortalama son 14 takvim gününe bölünür; eksik günler kaydedilen çalışma yoktur, gerçek müsaitlik değildir. Gelecekteki tempo ve sınav başarısı garanti değildir.")
                    .font(.caption).foregroundStyle(Theme.muted)
            } header: { Text("Sınava yetişiyor muyum?") }

            memoryOverview(roadmap)

            ForEach(roadmap.books) { book in
                Section {
                    if book.questionBook {
                        if let q = book.questions { meter("Kayıtlı deneme / hedef", q, unit: "deneme") }
                    } else {
                        let icon: String = book.filled ? "checkmark.circle.fill" : "circle"
                        Label(fillLabel(book), systemImage: icon)
                            .foregroundStyle(book.filled ? Theme.completed : Theme.muted)
                        if book.firstPassFinished {
                            Label("1. tur tamamlandı", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.completed)
                        }
                        if let f = book.first { meter("1. tur", f, unit: "sayfa") }
                        if let s = book.second { meter("2. tur", s, unit: "sayfa") }
                    }
                    DisclosureGroup(memoryTitle(book)) {
                        memoryRow(book.bookMemory)
                        Text("Kitap düzeyi öz değerlendirmesi konulara aktarılmaz. Konuya güvenle bağlanamayan tekrarlar kitap satırında kalır.")
                            .font(.caption).foregroundStyle(Theme.muted)
                        if book.memory.isEmpty {
                            Text("Henüz konu listesi eklenmemiş.").font(.caption).foregroundStyle(Theme.muted)
                        } else {
                            memoryCounts(book.memoryCounts)
                            let shown: [StudyRoadmap.Memory] = visible(book.memory)
                            if shown.isEmpty {
                                Text("Bu filtrede konu yok.").font(.caption).foregroundStyle(Theme.muted)
                            }
                            ForEach(shown) { m in
                                memoryRow(m)
                                    .padding(.leading, indent(m))
                            }
                        }
                    }
                } header: {
                    Text(book.course + " · " + book.title)
                }
            }
        }.listRowBackground(Theme.card) }
        .themedList()
    }

    private func memoryTitle(_ book: StudyRoadmap.Book) -> String {
        "Hafıza haritası · " + String(book.memory.count) + " konu/bölüm"
    }

    private func visible(_ rows: [StudyRoadmap.Memory]) -> [StudyRoadmap.Memory] {
        guard let filter = memoryFilter else { return rows }
        return rows.filter { (m: StudyRoadmap.Memory) -> Bool in m.status == filter }
    }

    private func indent(_ m: StudyRoadmap.Memory) -> CGFloat {
        CGFloat(min(max(m.depth, 0), 3)) * 10
    }

    private func memoryText(_ status: StudyRoadmap.MemoryStatus) -> String {
        switch status {
        case .strong: return "Güçlü"
        case .medium: return "Orta"
        case .weak: return "Zayıf"
        case .unmeasured: return "Hatırlama ölçülmedi"
        case .unstudied: return "Çalışılmamış"
        }
    }

    private func memoryIcon(_ status: StudyRoadmap.MemoryStatus) -> String {
        switch status {
        case .strong: return "checkmark.circle.fill"
        case .medium: return "circle.lefthalf.filled"
        case .weak: return "exclamationmark.circle.fill"
        case .unmeasured: return "questionmark.circle"
        case .unstudied: return "circle"
        }
    }

    private func memoryColor(_ status: StudyRoadmap.MemoryStatus) -> Color {
        switch status {
        case .strong: return Theme.completed
        case .medium: return Theme.text
        case .weak: return Theme.warning
        case .unmeasured, .unstudied: return Theme.muted
        }
    }

    private func filterTitle() -> String {
        guard let filter = memoryFilter else { return "Tüm konular" }
        return memoryText(filter)
    }

    private func weakLine(_ m: StudyRoadmap.Memory) -> String {
        if m.due > 0 { return "Vadesi gelen tekrar var; TUS → Tekrar listesi." }
        if m.held > 0 { return "Tekrarı doldurma bitince gelir; tarihi değişmez." }
        return "Son öz değerlendirme zayıf; sonraki çalışmanda yeniden ölç."
    }

    private func nextLine(_ m: StudyRoadmap.Memory, _ next: LocalDay) -> String {
        var line: String = "Kayıtlı en yakın tekrar: " + StudyTurkish.date(next)
        if m.due == 0 && m.held > 0 {
            line += " · doldurma bitince"
        }
        return line
    }

    private func memoryCounts(_ counts: [StudyRoadmap.MemoryStatus: Int]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(StudyRoadmap.MemoryStatus.allCases, id: \.rawValue) { (status: StudyRoadmap.MemoryStatus) in
                LabeledContent {
                    Text(String(counts[status] ?? 0)).monospacedDigit()
                } label: {
                    Label(memoryText(status), systemImage: memoryIcon(status))
                        .foregroundStyle(memoryColor(status))
                }
                .font(.caption)
            }
        }
    }

    private func memoryOverview(_ roadmap: StudyRoadmap) -> some View {
        let total: Int = roadmap.memoryCounts.values.reduce(0, +)
        let weak: [StudyRoadmap.WeakTopic] = roadmap.weakTopics
        return Section {
            if total == 0 {
                Text("Konu listeleri eklenince harita oluşur.").font(.caption).foregroundStyle(Theme.muted)
            } else {
                memoryCounts(roadmap.memoryCounts)
                Menu {
                    Button("Tüm konular") { memoryFilter = nil }
                    ForEach(StudyRoadmap.MemoryStatus.allCases, id: \.rawValue) { (status: StudyRoadmap.MemoryStatus) in
                        Button(memoryText(status)) { memoryFilter = status }
                    }
                } label: {
                    Label(filterTitle(), systemImage: "line.3.horizontal.decrease.circle")
                        .frame(minHeight: 44)
                }
                Text("Filtre, aşağıdaki kitapların konu listelerini değiştirir; sayımlar tüm kayıtlı konu/bölüm satırlarınındır.")
                    .font(.caption).foregroundStyle(Theme.muted)
                if !weak.isEmpty {
                    Text("Önce gözden geçir").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.warning)
                    ForEach(Array(weak.prefix(5).enumerated()), id: \.offset) { (entry: (offset: Int, element: StudyRoadmap.WeakTopic)) in
                        weakRow(entry.element)
                    }
                    if weak.count > 5 {
                        Button("Tüm zayıf konuları filtrele (\(weak.count))") { memoryFilter = .weak }
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
            }
            Text("Son kayıtlı öz değerlendirme: 1–2/5 zayıf, 3/5 orta, 4–5/5 güçlü. Aynı gün farklı puanlar varsa düşük olan gösterilir. Tarih ve ölçüm günleri örneklemin sınırını belirtir; gerçek unutmayı tahmin etmez. Çalışma/doldurma kaydı olup puan yoksa «Hatırlama ölçülmedi». «Çalışılmamış» yalnız bu konu için kayıtlı çalışma kanıtı yok demek; geçmişte hiç çalışmadığın anlamına gelmez. Çalışma süresi, sayfa ve yanlış sayısı tek başına hâkimiyet değildir. Doldurma sürerken konu kitaplarının tekrarları bekler. Plan ve tekrar günleri değişmez.")
                .font(.caption).foregroundStyle(Theme.muted)
        } header: {
            Text("Hafıza haritası")
        }
    }

    private func weakRow(_ item: StudyRoadmap.WeakTopic) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.bookTitle + " · " + item.memory.title).font(.subheadline)
            Text(weakLine(item.memory))
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func memoryRow(_ m: StudyRoadmap.Memory) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(m.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
            Label(memoryText(m.status), systemImage: memoryIcon(m.status))
                .font(.caption.weight(.semibold)).foregroundStyle(memoryColor(m.status))
            if let recall = m.recall, let day = m.day {
                Text("Son puan: \(recall.rawValue)/5 · " + StudyTurkish.date(day) + " · \(m.measuredDays) ölçüm günü")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Text(reviewLine(m))
                .font(.caption).foregroundStyle(Theme.muted)
            if let next = m.nextReview {
                let color: Color = m.due > 0 ? Theme.warning : Theme.muted
                Text(nextLine(m, next))
                    .font(.caption).foregroundStyle(color)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func fillLabel(_ book: StudyRoadmap.Book) -> String {
        if book.filled { return "Dolduruldu" }
        if book.trackedForFill { return "Doldurma sürüyor" }
        return "Doldurmada izlenmiyor"
    }

    private func reviewLine(_ m: StudyRoadmap.Memory) -> String {
        var line: String = "Yanlış notu: \(m.wrongNotes) · vadesi gelen tekrar: \(m.due)"
        if m.held > 0 {
            line += " · doldurma bitince gelecek tekrar: \(m.held)"
        }
        return line
    }

    private func percentText(_ c: StudyRoadmap.Coverage) -> String {
        if let percent = c.percent { return "%\(percent)" }
        if c.remaining == 0 { return "İş yok" }
        return "Belirsiz"
    }

    private func meter(_ title: String, _ c: StudyRoadmap.Coverage, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(percentText(c))
                    .font(.caption.weight(.semibold)).monospacedDigit()
            }
            if let percent = c.percent {
                ProgressView(value: Double(percent), total: 100)
                    .tint(percent == 100 ? Theme.completed : Theme.currentAccent)
            }
            if c.overflow {
                Text("Kapsam hesap aralığını aşıyor.").font(.caption).foregroundStyle(Theme.warning)
            } else if c.total > 0 {
                Text("\(c.done) / \(c.total) \(unit)" + (c.unknown > 0 ? " · yalnız bilinen kapsam" : ""))
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            if c.unknown > 0 {
                Text("\(c.unknown) kapsam eksik; toplam yüzde gösterilmez.")
                    .font(.caption).foregroundStyle(Theme.warning)
            } else if c.total == 0 {
                Text(c.known > 0 ? "Kapsam açıkça 0; iş yok." : "Kayıtlı kapsam yok.").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func workload(_ title: String, _ estimate: StudyRoadmap.Forecast) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            LabeledContent(title, value: estimate.minutes.map(TUSBooks.minutes) ?? "Belirsiz")
            if !estimate.missing.isEmpty {
                ForEach(Array(estimate.missing.enumerated()), id: \.offset) { item in
                    Text(item.element).font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}
