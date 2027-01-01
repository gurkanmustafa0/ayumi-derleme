import Foundation
import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif






enum TUSFill {
    static func day(_ date: Date = Date()) -> LocalDay? { try? LocalDay(planningDayContaining: date, in: .current) }

    static func progress(_ workspace: PilotStudyWorkspace, on day: LocalDay) -> StudyFillProgress? {
        try? workspace.fillProgress(on: day)
    }

    static func countLine(_ b: StudyFillProgress.Book) -> String? {
        switch (b.watchedVideoCount, b.videoCount) {
        case let (seen?, total?): return "\(seen)/\(total) video izlendi"
        case let (seen?, nil): return "\(seen) video izlendi · toplam adet bilinmiyor"
        case let (nil, total?): return "\(total) video · izlenen adet bilinmiyor"
        case (nil, nil): return nil
        }
    }


    static func summary(_ b: StudyFillProgress.Book, today: LocalDay) -> String {
        if b.kind == .questions {
            guard let total = b.questionTotal else { return "Soru: " + String(b.solved) + " çözüldü" }

            if b.questionTotalIsPartial {
                return "Soru: " + String(b.solved) + " çözüldü · bilinen toplam " + String(total) + " · bazı kısımların soru sayısı yok"
            }
            return "Soru: " + String(b.solved) + "/" + String(total) + " çözüldü"
        }
        if b.isDone { return "Dolduruldu ✓" + (countLine(b).map { " · " + $0 } ?? "") }
        var parts: [String] = []
        if let line = countLine(b) { parts.append(line) }
        if let percent = b.fillPercent { parts.append("doldurma %\(percent)") }
        if !b.chapters.isEmpty { parts.append(String(b.filledChapters) + "/" + String(b.chapters.count) + " bölüm dolduruldu") }
        if let left = b.left { parts.append("kalan " + (b.leftIsApproximate ? "~" : "") + StudyBookDelivery.short(left)) }
        else if b.watched > 0 { parts.append(StudyBookDelivery.short(b.watched) + " izlendi") }

        if b.looksFinished { parts.append("videolar bitti görünüyor; bitirdiysen Dolduruldu olarak işaretle") }
        if let f = b.finish { parts.append("bu hızla " + TUSBooks.day(f, today: today)) }
        return parts.isEmpty ? "Doldurma başlamadı" : parts.joined(separator: " · ")
    }

    static func chapterLine(_ c: StudyFillProgress.Chapter) -> String {
        var parts: [String] = []
        switch c.status {
        case .done: parts.append("Dolduruldu ✓")
        case .inProgress(let watched): if watched > 0 { parts.append(StudyBookDelivery.short(watched) + " izlendi") }
        case .notStarted: parts.append("Başlanmadı")
        }
        if let v = c.videoMinutes { parts.append("video " + StudyBookDelivery.short(v)) }
        if c.filled == nil, let left = c.left { parts.append("kalan " + StudyBookDelivery.short(left)) }
        if c.looksFinished { parts.append("videolar bitti görünüyor") }
        return parts.joined(separator: " · ")
    }



    static let maxHours = 400
    static let minuteChoices = Array(0...59)
}


struct TUSDurationPicker: View {
    let title: String
    @Binding var minutes: Int
    var maxHours = TUSFill.maxHours
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Text(title).fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Picker("Saat", selection: Binding(get: { minutes / 60 }, set: { minutes = $0 * 60 + minutes % 60 })) {
                ForEach(0...maxHours, id: \.self) { Text(String($0) + " sa").tag($0) }
            }
            .labelsHidden().pickerStyle(.menu)
            Picker("Dakika", selection: Binding(get: { minutes % 60 }, set: { minutes = (minutes / 60) * 60 + $0 })) {
                ForEach(TUSFill.minuteChoices, id: \.self) { Text(String($0) + " dk").tag($0) }
            }
            .labelsHidden().pickerStyle(.menu)
        }
    }
}



struct TUSFillSection: View {
    let workspace: PilotStudyWorkspace
    let source: UUID
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool

    var startVideo: ((UUID, UUID?) -> Void)? = nil

    var showTimer: (() -> Void)? = nil

    @State private var editing: TUSChapterRef?
    @State private var bookVideo = 0
    @State private var watchedBefore = 0
    @State private var remaining = 0
    @State private var loaded = false
    @State private var unmarkingBook = false

    var body: some View {
        if let day = TUSFill.day(), let progress = TUSFill.progress(workspace, on: day),
           let book = progress.book(RecordID(source)) {
            content(book, progress: progress, day: day)
        }
    }

    @ViewBuilder
    private func content(_ book: StudyFillProgress.Book, progress: StudyFillProgress, day: LocalDay) -> some View {
        let entry = bookEntry
        Section {
            Picker("Kitap türü", selection: Binding(get: { book.kind }, set: { kind in
                _ = commit { try $0.editFill { $0.updatingBook(self.source) { $0.kind = kind == .subject ? nil : kind } } }
            })) {
                Text("Konu kitabı").tag(PilotFillStage.BookKind.subject)
                Text("Soru kitabı").tag(PilotFillStage.BookKind.questions)
            }
            Text(TUSFill.summary(book, today: day)).font(.subheadline.weight(.medium))
            if book.kind == .questions && !book.parts.contains(where: { $0.questions != nil }) {
                Label("Soru sayılarını gir: bölüme dokunup Bilmeden Olmaz ve Çözmeden Olmaz soru sayısını yaz. Sayılar olmadan bu kitaptan plan çıkmaz.",
                      systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(Theme.warning)
            }
            if book.kind == .subject, let start = startVideo, !book.isDone {





                if TUSFill.timerIsOpen(workspace) {
                    TUSOpenTimerRow(showTimer: showTimer)
                } else {
                    Button { start(source, progress.next(limit: 50).first { $0.source.rawValue == source }?.chapter?.rawValue) } label: {
                        Label("Video / Doldurma başlat", systemImage: "play.rectangle")
                    }
                }
            }
        } header: { Text("Doldurma") } footer: {
            Text(book.kind == .questions
                 ? "Soru kitabında her bölümün Bilmeden Olmaz ve Çözmeden Olmaz kısmı vardır; çözdüğün soruları doğru/yanlış/boş olarak kaydedince ilerleme artar."
                 : "Doldurma: videoyu izleyip kitaba not alma. Sayaçta \"Video / Doldurma\" ile kaydettiğin süre çalışma süresine sayılır ve bölümü ilerletir.")
        }

        if book.kind == .subject {
            Section {
                if entry?.filled != nil {


                    Button { unmarkingBook = true } label: { Label("Kitabın Dolduruldu işaretini kaldır", systemImage: "arrow.uturn.backward") }
                } else if book.isDone {
                    Text("Bütün bölümler tek tek işaretli. Bir bölümün işaretini o bölümden kaldırabilirsin.")
                        .font(.caption).foregroundStyle(Theme.muted)
                } else {
                    Button { _ = commit { try $0.setBookFilled(true, source: self.source, beforeApp: true, on: day) } } label: {
                        Label("Kitabın tamamı dolduruldu", systemImage: "checkmark.seal")
                    }
                }
                TUSDurationPicker(title: "Kitabın toplam video süresi", minutes: $bookVideo)
                TUSDurationPicker(title: "Uygulamadan önce izlediğim", minutes: $watchedBefore)
                Button("Bu iki süreyi kaydet") {
                    let v = bookVideo, w = watchedBefore
                    _ = commit { try $0.editFill { $0.updatingBook(self.source) { b in
                        b.videoMinutes = v > 0 ? v : nil
                        b.watchedBefore = w > 0 ? w : nil
                    } } }
                }
                TUSDurationPicker(title: "Kalan süre", minutes: $remaining)
                HStack {
                    Button("Kalanı kaydet") {
                        let r = remaining
                        _ = commit { try $0.setRemaining(r, source: self.source, chapter: nil, on: day) }
                    }
                    .buttonStyle(.bordered)
                    if entry?.remaining != nil {
                        Button("Kalanı sil", role: .destructive) {
                            _ = commit { try $0.setRemaining(nil, source: self.source, chapter: nil, on: day) }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            } header: { Text("Uygulamadan önce") } footer: {
                Text("Bunlar günlük ve haftalık çalışma süresine, grafiklere ve seriye sayılmaz; yalnız doldurma ilerlemesini ve tahmini değiştirir. Bölüm bölüm bilgi için aşağıdan bölüme dokun.")
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                load(bookEntry)
            }


            .onChange(of: bookEntry) { _, now in load(now) }
            .confirmationDialog("Kitabın Dolduruldu işareti kaldırılsın mı?", isPresented: $unmarkingBook, titleVisibility: .visible) {
                Button("Kaldır", role: .destructive) {
                    _ = commit { try $0.setBookFilled(false, source: self.source, beforeApp: true, on: day) }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: { Text("Bu tuşla işaretlenen bölümlerin tikleri de kalkar; bölüme tek tek koyduğun tikler kalır.") }
            TUSVideoCountEditor(workspace: workspace, source: source, day: day, commit: commit)
            TUSFillForecastSection(progress: progress, book: book.id, commit: nil)
        }

        if !book.chapters.isEmpty {
            Section {
                ForEach(book.chapters) { c in
                    Button { editing = TUSChapterRef(id: c.id.rawValue) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Image(systemName: chapterMark(c).symbol)
                                    .foregroundStyle(chapterMark(c).tint)
                                Text(c.title).foregroundStyle(Theme.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if book.kind == .questions {
                                Text(partsLine(book, chapter: c.id)).font(.caption).foregroundStyle(Theme.muted)
                            } else {
                                Text(TUSFill.chapterLine(c)).font(.caption)
                                    .foregroundStyle(c.looksFinished ? Theme.warning : Theme.muted)
                            }
                        }
                    }
                }
            } header: { Text(book.kind == .questions ? "Bölümler ve sorular" : "Bölümler") } footer: {
                Text("Bölüme dokun: videolarını ekle ya da sil, Dolduruldu işaretle, izlediğini ya da kalan süreyi yaz.")
            }
            .sheet(item: $editing) { ref in
                TUSChapterFillEditor(workspace: workspace, source: source, chapter: ref.id, commit: commit,
                                     startVideo: startVideo, showTimer: showTimer)
            }
        }
    }

    private func chapterMark(_ chapter: StudyFillProgress.Chapter) -> (symbol: String, tint: Color) {
        switch chapter.status {
        case .done: return ("checkmark.circle.fill", Theme.completed)
        case .inProgress: return ("circle.lefthalf.filled", Theme.currentAccent)
        case .notStarted: return ("circle", Theme.muted)
        }
    }

    private var bookEntry: PilotFillStage.Book? { workspace.fillStage?.book(source) }

    private func load(_ entry: PilotFillStage.Book?) {
        bookVideo = entry?.videoMinutes ?? 0
        watchedBefore = entry?.watchedBefore ?? 0
        remaining = entry?.remaining?.minutes ?? 0
    }

    private func partsLine(_ book: StudyFillProgress.Book, chapter: RecordID) -> String {
        let parts = book.parts.filter { $0.chapter == chapter }
        if parts.isEmpty { return "Bilmeden Olmaz / Çözmeden Olmaz eklenmedi" }
        return parts.map { p in
            p.part.title + " " + String(p.solved) + (p.questions.map { "/" + String($0) } ?? "")
        }.joined(separator: " · ")
    }
}

struct TUSChapterRef: Identifiable, Hashable { let id: UUID }




struct TUSChapterFillEditor: View {
    let workspace: PilotStudyWorkspace
    let source: UUID
    let chapter: UUID
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool
    var startVideo: ((UUID, UUID?) -> Void)? = nil
    var showTimer: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var videoTitle = ""
    @State private var videoMinutes = 0
    @State private var watched = 0
    @State private var remaining = 0
    @State private var counts: [PilotFillStage.Part: String] = [:]
    @State private var loaded = false

    private var title: String { workspace.journal.catalog.topics.first { $0.id == chapter }?.title ?? "Bölüm" }
    private var entry: PilotFillStage.Topic? { workspace.fillStage?.topic(chapter) }
    private var isQuestionBook: Bool { workspace.fillStage?.kind(source) == .questions }
    private var bookMarked: Bool { workspace.fillStage?.book(source)?.filled != nil }


    private struct Stored: Equatable {
        var watched: Int?, remaining: Int?
        var counts: [PilotFillStage.Part: Int?]
    }
    private var stored: Stored {
        var c: [PilotFillStage.Part: Int?] = [:]
        for p in PilotFillStage.Part.allCases { c[p] = partTopic(p).flatMap { workspace.fillStage?.topic($0)?.questions } }
        return Stored(watched: entry?.watchedBefore, remaining: entry?.remaining?.minutes, counts: c)
    }

    private func load() {
        let s = stored
        watched = s.watched ?? 0
        remaining = s.remaining ?? 0
        for p in PilotFillStage.Part.allCases { counts[p] = (s.counts[p] ?? nil).map { String($0) } ?? "" }
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                if let day = TUSFill.day() {
                    if isQuestionBook { questionSections(day) } else { videoSections(day) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle(title)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                load()
            }


            .onChange(of: stored) { _, _ in load() }
        }
    }

    @ViewBuilder
    private func videoSections(_ day: LocalDay) -> some View {
        let videos = entry?.videos ?? []
        Section {
            ForEach(videos) { v in
                LabeledContent(v.title ?? "Video", value: StudyBookDelivery.short(v.minutes))
            }
            .onDelete { offsets in
                let ids = offsets.map { videos[$0].id }
                _ = commit { try $0.editFill { $0.updatingTopic(self.chapter) { t in t.videos.removeAll { ids.contains($0.id) } } } }
            }
            if videos.isEmpty { Text("Henüz video süresi yok.").foregroundStyle(Theme.muted) }
            TextField("Video adı (isteğe bağlı)", text: $videoTitle)
            TUSDurationPicker(title: "Süre", minutes: $videoMinutes, maxHours: 24)
            Button("Videoyu ekle") {
                let m = videoMinutes
                let typed = String(videoTitle.trimmingCharacters(in: .whitespacesAndNewlines).prefix(PilotFillStage.titleLimit))
                let t: String? = typed.isEmpty ? nil : typed
                guard m > 0 else { return }
                if commit({ try $0.editFill { $0.updatingTopic(self.chapter) { $0.videos.append(.init(title: t, minutes: m)) } } }) {
                    videoTitle = ""; videoMinutes = 0
                }
            }
            .disabled(videoMinutes <= 0)
        } header: {
            Text("Videolar" + (entry?.videoMinutes.map { " · toplam " + StudyBookDelivery.short($0) } ?? ""))
        } footer: { Text("Silmek için videoyu sola kaydır. Video süresini değiştirmek kayıtlı çalışmalarına dokunmaz.") }

        Section {
            Toggle("Dolduruldu", isOn: Binding(get: { entry?.filled != nil || bookMarked }, set: { on in
                _ = commit { try $0.setChapterFilled(on, chapter: self.chapter, beforeApp: true, on: day) }
            }))
            TUSDurationPicker(title: "Uygulamadan önce izlediğim", minutes: $watched)
            Button("İzlediğimi kaydet") {
                let w = watched
                _ = commit { try $0.editFill { $0.updatingTopic(self.chapter) { $0.watchedBefore = w > 0 ? w : nil } } }
            }
            TUSDurationPicker(title: "Kalan süre", minutes: $remaining)
            HStack {
                Button("Kalanı kaydet") {
                    let r = remaining
                    _ = commit { try $0.setRemaining(r, source: self.source, chapter: self.chapter, on: day) }
                }
                .buttonStyle(.bordered)
                if entry?.remaining != nil {
                    Button("Kalanı sil", role: .destructive) {
                        _ = commit { try $0.setRemaining(nil, source: self.source, chapter: self.chapter, on: day) }
                    }
                    .buttonStyle(.borderless)
                }
            }
        } header: { Text("Durum") } footer: {
            Text((bookMarked ? "Kitabın tamamı Dolduruldu işaretli: bu bölümün tikini kaldırırsan kitabın işareti kalkar, diğer bölümler işaretli kalır. " : "")
                 + "Bu süreler çalışma süresine sayılmaz. Kalan süreyi yazarsan, bundan sonra sayaçla izlediğin süre ondan düşülür.")
        }
        if let startVideo, entry?.filled == nil, !bookMarked {
            Section {
                if TUSFill.timerIsOpen(workspace) {
                    TUSOpenTimerRow(showTimer: showTimer.map { go in { dismiss(); go() } })
                } else {
                    Button { dismiss(); startVideo(source, chapter) } label: {
                        Label("Bu bölüm için Video / Doldurma başlat", systemImage: "play.rectangle")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func questionSections(_ day: LocalDay) -> some View {
        Section {
            ForEach(PilotFillStage.Part.allCases, id: \.self) { p in
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Text(p.title).fixedSize(horizontal: false, vertical: true)
                    if !typeSize.isAccessibilitySize { Spacer() }
                    TextField("Soru sayısı", text: Binding(get: { counts[p] ?? "" }, set: { counts[p] = $0 }))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 90)
                }
            }
            Button("Soru sayılarını kaydet") { saveCounts() }
        } header: { Text("Soru sayıları") } footer: {
            Text("Çözdüğün soruları kaydederken konu olarak bu bölümün Bilmeden Olmaz ya da Çözmeden Olmaz kısmını seç.")
        }
    }


    private func partTopic(_ part: PilotFillStage.Part) -> UUID? {
        let kids = workspace.journal.catalog.children(sourceID: source, parentID: chapter)
        if let tagged = kids.first(where: { workspace.fillStage?.topic($0.id)?.part == part }) { return tagged.id }
        return kids.first { $0.title == part.title }?.id
    }


    private func saveCounts() {
        var values: [PilotFillStage.Part: Int?] = [:]
        for p in PilotFillStage.Part.allCases {
            let t = (counts[p] ?? "").trimmingCharacters(in: .whitespaces)
            if t.isEmpty { values[p] = .some(nil); continue }
            guard let n = Int(t), n >= 0, n <= PilotFillStage.questionLimit else { return }
            values[p] = n
        }
        let chapter = self.chapter, source = self.source
        _ = commit { ws in
            var catalog = ws.journal.catalog
            var ids: [PilotFillStage.Part: UUID] = [:]
            for p in PilotFillStage.Part.allCases {
                let kids = catalog.children(sourceID: source, parentID: chapter)
                if let found = kids.first(where: { ws.fillStage?.topic($0.id)?.part == p }) ?? kids.first(where: { $0.title == p.title }) {
                    ids[p] = found.id
                } else {
                    let id = UUID()
                    catalog = try StudyCatalog(sources: catalog.sources, topics: catalog.topics + [
                        StudyTopicDraft(id: id, sourceID: source, parentID: chapter, title: p.title)])
                    ids[p] = id
                }
            }
            var stage = ws.fillStage ?? PilotFillStage()
            for (p, id) in ids {
                let value = values[p] ?? nil
                stage = stage.updatingTopic(id) { $0.part = p; $0.questions = value }
            }
            try ws.updateCatalog(catalog, fillStage: stage)
        }
    }
}



struct TUSFillScreen: View {
    let workspace: PilotStudyWorkspace
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var targetDate = StudyPilotView.planningNoon(Date().addingTimeInterval(60 * 86_400))

    private var catalog: StudyCatalog { workspace.journal.catalog }

    var body: some View {
        if let day = TUSFill.day(), let progress = TUSFill.progress(workspace, on: day) {
            Section {
                if let total = progress.totalLeft {
                    LabeledContent("Kalan doldurma", value: StudyBookDelivery.short(total))
                } else if progress.isTracked {
                    Text("Bazı kitapların video süresi ya da kalan süresi yok; toplam hesaplanamıyor.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                if let count = progress.totalVideoCountRemaining {
                    LabeledContent("Kalan video adedi", value: String(count))
                }
                if let pace = progress.pace {
                    LabeledContent("Son günlerin hızı", value: StudyBookDelivery.short(Int(pace.rounded())) + " / gün")
                    if let finish = progress.finish {
                        Text("Doldurma bu hızla " + TUSBooks.day(finish, today: day) + " günü biter (tahmin).")
                            .font(.subheadline.weight(.medium))
                    }
                } else {
                    Text("Tahmin için en az birkaç gün sayaçla Video / Doldurma kaydı gerekiyor.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            } header: { Text("Doldurma") } footer: {
                Text("Hız yalnız sayaçla kaydettiğin video süresinden hesaplanır; uygulamadan önce izlediklerin hıza ve çalışma süresine sayılmaz.")
            }

            Section {
                if let target = progress.target, progress.targetPassed {
                    LabeledContent("Hedef gün", value: TUSBooks.day(target, today: day))
                    Label("Hedef tarihi geçti — yeni tarih seç", systemImage: "calendar.badge.exclamationmark")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Theme.warning)
                    Text(progress.targetUsesVideoCount ? "Geçmiş bir adet hedefinden günlük adet çıkarılmaz." : "Geçmiş bir hedef için günlük süre istenmez; plan her gün bir video bloğu ayırır.")
                        .font(.caption).foregroundStyle(Theme.muted)
                    DatePicker("Yeni hedef gün", selection: $targetDate, in: Date()..., displayedComponents: .date)
                    Button("Yeni hedefi kaydet") {
                        guard let d = try? LocalDay(containing: targetDate, in: .current) else { return }
                        _ = commit { try $0.editFill { stage in
                            stage.targetUsesVideoCount == true ? stage.settingVideoCountTarget(d) : stage.settingTarget(d)
                        } }
                    }
                    Button("Hedefi kaldır", role: .destructive) { _ = commit { try $0.editFill { $0.settingTarget(nil) } } }
                } else if let target = progress.target {
                    LabeledContent("Hedef gün", value: TUSBooks.day(target, today: day))
                    if progress.targetUsesVideoCount {
                        if let perDay = progress.perDayVideoCountForTarget {
                            Text("Hedefe yetişmek için günde \(perDay) video gerekiyor (bugün dahil).")
                                .font(.caption).foregroundStyle(Theme.muted)
                        } else {
                            Text("Gerekli adet için bütün açık kitapların toplam ve izlenen video sayıları gerekir.")
                                .font(.caption).foregroundStyle(Theme.muted)
                        }
                    } else if let perDay = progress.perDayForTarget {
                        Text("Hedefe yetişmek için günde " + StudyBookDelivery.short(perDay) + " video/doldurma gerekiyor (bugün dahil, günün başından sayılır). Günün planı bundan bugün izlediğini düşer (günlük hedefini aşmadan).")
                            .font(.caption).foregroundStyle(Theme.muted)
                    } else if let gap = progress.targetGap {

                        Text(gapText(gap))
                            .font(.caption).foregroundStyle(Theme.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Hedefi kaldır", role: .destructive) { _ = commit { try $0.editFill { $0.settingTarget(nil) } } }
                } else {
                    DatePicker("Hedef gün", selection: $targetDate, in: Date()..., displayedComponents: .date)
                    Button("Hedefi kaydet") {
                        guard let d = try? LocalDay(containing: targetDate, in: .current) else { return }
                        _ = commit { try $0.editFill { $0.settingTarget(d) } }
                    }
                }
            } header: { Text("Bitirme hedefi · tüm doldurma sırası") }
            TUSDailyVideoCountGoalRemoval(workspace: workspace, commit: commit)
            TUSFillForecastSection(progress: progress, book: nil, commit: commit)

            Section {
                let order = progress.order.map(\.rawValue)
                ForEach(order, id: \.self) { id in
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        Text(name(id)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                        if let b = progress.book(RecordID(id)) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                if b.isDone { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.completed) }
                                Text(TUSFill.summary(b, today: day)).font(.caption).foregroundStyle(Theme.muted)
                                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                            }
                        }
                    }
                }
                .onMove { from, to in
                    var next = order
                    next.move(fromOffsets: from, toOffset: to)
                    _ = commit { try $0.editFill { $0.settingOrder(next) } }
                }
                let rest = catalog.sources.filter { s in !order.contains(s.id) && workspace.fillStage?.kind(s.id) != .questions }
                ForEach(rest, id: \.id) { s in
                    Button { _ = commit { try $0.editFill { $0.settingOrder(order + [s.id]) } } } label: {
                        Label(TUSBooks.name(s), systemImage: "plus.circle")
                    }
                }
            } header: { Text("Doldurma sırası") } footer: {
                Text("Planın video bloğu bu sıradaki ilk doldurulmamış bölümden gelir. Sırayı tutamaçtan sürükle. Soru kitapları burada yok.")
            }
        } else {
            Section { Label("Kayıtlar doğrulanamadı.", systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
        }
    }

    private func name(_ id: UUID) -> String {
        catalog.sources.first { $0.id == id }.map(TUSBooks.name) ?? "Kitap"
    }

    private func gapText(_ gap: StudyFillProgress.TargetGap) -> String {
        switch gap {
        case .noVideoTime(let books):
            return "Günlük süre hesaplanamıyor: şu kitapların video süresi yok: "
                + books.map { name($0.rawValue) }.joined(separator: ", ")
                + ". Kitabın sayfasında Doldurma'dan toplam video süresini ya da kalan süreyi gir."
        case .nothingLeft:
            return "Sıradaki kitaplarda izlenecek video kalmadı; günlük süre gerekmiyor. Bitirdiğin kitabı Dolduruldu olarak işaretle."
        case .allFilled:
            return "Sıradaki bütün kitaplar doldu; günlük süre gerekmiyor."
        }
    }
}





struct TUSBookPackagesCard: View {
    let items: [(id: String, book: String, text: String)]
    @Binding var previewing: TUSBookPackageRef?
    let finish: (String) -> Bool
    @State private var dismissing: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Gelen kitaplar", systemImage: "books.vertical")
                .font(.headline)
            ForEach(items, id: \.id) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: "Kitap: " + (StudyBookDelivery.bookName(item.text) ?? item.book)).font(.subheadline.weight(.semibold))
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        Button("Önizle") { previewing = TUSBookPackageRef(id: item.id, text: item.text) }
                            .buttonStyle(ThemePrimaryButtonStyle())
                        Button("Yoksay", role: .destructive) { dismissing = item.id }
                            .buttonStyle(.bordered)
                    }
                }
            }
            Text("Önizle'de eklenecek her şeyi görürsün. \"Ekle\"ye basmadan hiçbir şey yazılmaz.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.separator, lineWidth: 0.5))
        .confirmationDialog("Bu kitap gönderisi yoksayılsın mı?", isPresented: Binding(get: { dismissing != nil }, set: { if !$0 { dismissing = nil } }),
                            titleVisibility: .visible) {
            Button("Yoksay", role: .destructive) { if let id = dismissing { _ = finish(id) }; dismissing = nil }
            Button("Vazgeç", role: .cancel) { dismissing = nil }
        } message: { Text("Gelen kutusundan silinir; hiçbir şey eklenmez.") }
    }
}

struct TUSBookPackageRef: Identifiable, Equatable {
    let id: String
    let text: String
}



struct TUSBookPackagePreview: View {
    let workspace: PilotStudyWorkspace
    let package: TUSBookPackageRef
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool
    let finish: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var done: String?

    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List { Group {
                if let done {
                    Section { Label(done, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.completed) }
                } else if let day = TUSFill.day() {
                    let preview = StudyBookDelivery.parse(package.text, workspace: workspace, today: day, groupOf: TUSCourses.group(of:))
                    if let failure {
                        Section { Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning).font(.callout) }
                    }
                    TUSBookPackageRows(preview: preview, catalog: workspace.journal.catalog)
                    Section {
                        Button {
                            add(day)
                        } label: {
                            Label(preview.mode == .update ? "Güncelle" : "Ekle", systemImage: "plus.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ThemePrimaryButtonStyle())
                        .disabled(!preview.canApply)
                    } footer: {
                        Text("Hiçbir kayıt silinmez. Uygulamadan önce izlenenler ve işaretler çalışma süresine sayılmaz.")
                    }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Kitap önizlemesi")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(done == nil ? "Vazgeç" : "Kapat") { dismiss() } } }
        }
    }

    private func add(_ day: LocalDay) {
        let text = package.text

        let preview = StudyBookDelivery.parse(text, workspace: workspace, today: day, groupOf: TUSCourses.group(of:))

        var trial = workspace
        do {
            try preview.apply(to: &trial, today: day, groupOf: TUSCourses.group(of:))
        } catch {
            failure = StudyBookDelivery.text(applying: error)
            return
        }
        if commit({ try preview.apply(to: &$0, today: day, groupOf: TUSCourses.group(of:)) }) {
            failure = nil
            var saved = preview.mode == .update ? "Kitap güncellendi." : "Kitap eklendi."

            if !finish(package.id) {
                saved += " Ancak gelen kutusundan kaldırılamadı; bu paketi yeniden uygulama. Ayarlardan gelen kutusuna bak."
            }
            done = saved
        } else {
            failure = "Kaydedilemedi; hiçbir şey yazılmadı. Kitap verisi değişmiş olabilir: önizlemeye yeniden bak."
        }
    }
}



struct TUSBookPackageRows: View {
    let preview: StudyBookDelivery
    let catalog: StudyCatalog

    var body: some View {
        Section {
            LabeledContent("Kitap", value: preview.targetTitle(in: catalog))
            Text(targetLine).font(.caption).foregroundStyle(Theme.muted)
            ForEach(preview.bookLines, id: \.self) { Text($0).font(.callout) }
        } header: { Text(preview.mode == .update ? "Güncelleme" : "Eklenecek") }
        if !preview.rows.isEmpty {
            Section(preview.mode == .update ? "Değişecek bölümler" : "Bölümler") {
                ForEach(preview.rows, id: \.line) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(repeating: "    ", count: row.depth) + row.title
                             + (row.firstPage.map { f in " · \(f)–\(row.lastPage ?? f)" } ?? ""))
                            .font(.callout)
                        if !row.detail.isEmpty {
                            Text(String(repeating: "    ", count: row.depth) + row.detail).font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
        }
        if !preview.problems.isEmpty || !preview.warnings.isEmpty {
            Section("Kontrol") {
                ForEach(preview.problems, id: \.self) { Text($0).foregroundStyle(Theme.warning).font(.caption) }
                ForEach(preview.warnings, id: \.self) { Text($0).foregroundStyle(Theme.warning).font(.caption) }
            }
        }
    }

    private var targetLine: String {
        switch preview.target {
        case .new(_, let course, let group, _): return "Yeni kitap · " + course + " · " + (group == .basic ? "temel bilimler" : "klinik bilimler")
        case .existing: return preview.mode == .update ? "Var olan kitap güncellenir; kitap ikinci kez eklenmez." : "Var olan kitaba eklenir; kitap ikinci kez eklenmez."
        case .none: return "Kitap belli değil."
        }
    }
}





private struct TUSVideoCountEditor: View {
    let workspace: PilotStudyWorkspace
    let source: UUID
    let day: LocalDay
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool
    @State private var total = ""
    @State private var watched = ""
    @State private var watchedToday = ""

    private var stored: [PilotFillStage.VideoCountDay]? { workspace.fillStage?.book(source)?.videoCounts }
    private var fields: [String] { [total, watched, watchedToday] }
    private func number(_ text: String) -> Int? { Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
    private var valid: Bool {
        guard fields.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || number($0) != nil }) else { return false }
        let t = number(total), w = number(watched), d = number(watchedToday)
        if let t, !(1...PilotFillStage.videoCountLimit).contains(t) { return false }
        if let w, !(0...(t ?? PilotFillStage.videoCountLimit)).contains(w) { return false }
        if let d { guard let w, (0...w).contains(d) else { return false } }
        return true
    }
    private func load() {
        let current = stored?.last
        total = current?.total.map { String($0) } ?? ""
        watched = current?.watched.map { String($0) } ?? ""
        watchedToday = current.flatMap { (try? $0.day.value()) == day ? $0.watchedToday : nil }.map { String($0) } ?? ""
    }

    var body: some View {
        Section {
            TextField("Toplam video adedi", text: $total).keyboardType(.numberPad)
            TextField("Toplam izlediğim video adedi", text: $watched).keyboardType(.numberPad)
            TextField("Bugün izlediğim (isteğe bağlı)", text: $watchedToday).keyboardType(.numberPad)
            if !valid { Text("Adetleri kontrol et: izlenen toplamı aşamaz; bugünkü adet izleneni aşamaz.").font(.caption).foregroundStyle(Theme.warning) }
            Button("Video adetlerini kaydet") {
                let t = number(total), w = number(watched), d = number(watchedToday), expected = stored
                _ = commit { ws in
                    guard TUSFill.day() == day, ws.fillStage?.book(source)?.videoCounts == expected else {
                        throw PilotFillStage.Problem.invalidDay
                    }
                    try ws.setVideoCounts(source: source, total: t, watched: w, watchedToday: d, on: day)
                }
            }.disabled(!valid)
        } header: { Text("Video adedi") } footer: {
            Text("Ör. 70 toplam, 7 izledim. Bugünkü adedi ayrıca yaz; genel sayıyı güncellemek geçmişten süre ya da bugünkü ilerleme üretmez. Boş bırakırsan o sayı bilinmiyor. Süre ve adet birlikte biliniyorsa doldurma yüzdesi süreden gelir.")
        }
        .onAppear(perform: load)
        .onChange(of: stored) { _, _ in load() }
        .onChange(of: day) { _, _ in load() }
    }
}



private struct TUSDailyVideoCountGoalRemoval: View {
    let workspace: PilotStudyWorkspace
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool

    var body: some View {
        if let goal = workspace.fillStage?.dailyVideoCountGoal {
            Section {
                Button("Günlük adet hedefini kaldır", role: .destructive) {
                    _ = commit { ws in
                        guard ws.fillStage?.dailyVideoCountGoal == goal else { throw PilotFillStage.Problem.invalidValue }
                        try ws.editFill { $0.settingDailyVideoCountGoal(nil) }
                    }
                }
            } header: { Text("Günde \(goal) video hedefin duruyor") }
        }
    }
}

private struct TUSFillForecastSection: View {
    let progress: StudyFillProgress
    let book: RecordID?

    let commit: (@MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool)?
    @State private var unit = StudyFillForecast.Unit.minutes
    @State private var hours = "2"
    @State private var count = "5"
    private var rate: Int {
        switch unit {
        case .minutes: return StudyBookDelivery.minutes(hours + " saat") ?? 0
        case .videos: return Int(count) ?? 0
        }
    }
    private var remaining: Int? { progress.forecastRemaining(unit: unit, book: book) }
    private var outcome: StudyFillForecast.Outcome {
        StudyFillForecast.estimate(remaining: remaining, rate: rate, unit: unit, today: progress.today)
    }
    var body: some View {
        Section {
            Picker("Günlük birim", selection: $unit) {
                Text("Saat").tag(StudyFillForecast.Unit.minutes)
                Text("Video adedi").tag(StudyFillForecast.Unit.videos)
            }.pickerStyle(.segmented)
            if unit == .minutes {
                TextField("Günde kaç saat? Ör. 2,5", text: $hours).keyboardType(.decimalPad)
            } else {
                TextField("Günde kaç video?", text: $count).keyboardType(.numberPad)
            }
            switch outcome {
            case .invalidRate: Text("Geçerli ve sıfırdan büyük bir günlük hedef gir.").font(.caption).foregroundStyle(Theme.muted)
            case .unknownRemaining: Text("Veri yetersiz; kalan süre ya da toplam/izlenen video adetlerini tamamla.").font(.caption).foregroundStyle(Theme.muted)
            case .noRemaining: Text("Bu birimde kalan yok; gerekiyorsa Dolduruldu işaretini sen koy.").font(.caption)
            case .outOfRange: Text("Bitiş tarihi hesaplama aralığının dışında.").font(.caption)
            case let .finish(date, days):
                Text("Tahmini bitiş: " + TUSBooks.day(date, today: progress.today) + " · \(days) gün")
                    .font(.subheadline.weight(.semibold))
                if book == nil, let commit {
                    Button("Bu tarihi tüm sıra için hedef yap") {
                        let u = unit, expected = remaining
                        _ = commit { ws in
                            guard TUSFill.day() == progress.today else { throw PilotFillStage.Problem.invalidDay }
                            let current = try ws.fillProgress(on: progress.today)
                            guard current.order == progress.order, current.target == progress.target,
                                  current.targetUsesVideoCount == progress.targetUsesVideoCount,
                                  current.forecastRemaining(unit: u) == expected else { throw PilotFillStage.Problem.invalidValue }
                            try ws.editFill { stage in
                                u == .minutes ? stage.settingTarget(date) : stage.settingVideoCountTarget(date)
                            }
                        }
                    }
                }
            }
        } header: { Text(book == nil ? "Günde X yaparsam? · tüm sıra" : "Günde X yaparsam? · bu kitap") } footer: {
            Text(book == nil ? "Bugün dahil, kalan işten itibaren her gün bu hızla devam varsayılır. Sayı süreye çevrilmez. Girilen hız kaydolmaz; yalnız düğmeye basarsan tüm sıra için hedef tarih değişir." : "Yalnız bu kitabın tahminidir; tüm sıra hedefini değiştirmez. Bugün dahil, kalan işe göre hesaplanır.")
        }
    }
}

extension TUSFill {


    static func timerIsOpen(_ workspace: PilotStudyWorkspace) -> Bool {
        (try? workspace.journal.projection()).flatMap { StudyCoachEdit.openSession($0) } != nil
    }
}


struct TUSOpenTimerRow: View {
    var showTimer: (() -> Void)?

    var body: some View {
        if let showTimer {
            Button(action: showTimer) {
                HStack {
                    Label("Sayaç açık. Yenisi için önce onu bitir", systemImage: "timer")
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                }
            }
            .accessibilityIdentifier("tus-open-timer-row")
        } else {
            Label("Sayaç açık. Yenisi için önce onu bitir", systemImage: "timer").foregroundStyle(Theme.muted)
        }
    }
}
