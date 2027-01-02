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

    var body: some View {
        if let day = TUSFill.day(), let progress = TUSFill.progress(workspace, on: day),
           let book = progress.book(RecordID(source)) {
            content(book, progress: progress, day: day)
        }
    }

    @ViewBuilder
    private func content(_ book: StudyFillProgress.Book, progress: StudyFillProgress, day: LocalDay) -> some View {





        if book.kind == .questions && !book.parts.contains(where: { $0.questions != nil }) {
            Section {
                Label("Bölümlere dokunup soru sayılarını gir.", systemImage: "exclamationmark.circle")
                    .font(.subheadline).foregroundStyle(Theme.warning)
            }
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
            } header: { Text(book.kind == .questions ? "Bölümler ve sorular" : "Bölümler") }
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
        Group {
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
            Button("Günde \(goal) video hedefini kaldır", role: .destructive) {
                _ = commit { ws in
                    guard ws.fillStage?.dailyVideoCountGoal == goal else { throw PilotFillStage.Problem.invalidValue }
                    try ws.editFill { $0.settingDailyVideoCountGoal(nil) }
                }
            }
        }
    }
}





private struct TUSBookDurationRow: View {
    let title: String
    let value: Int?
    let entry: PilotFillStage.Book?

    var zeroCounts = false
    let save: @MainActor (Int, PilotFillStage.Book?) -> Bool
    @State private var picking = false
    @State private var hours = 0
    @State private var minutes = 0
    @State private var expected: PilotFillStage.Book?
    @State private var initial: Int?
    @State private var maxHours = TUSFill.maxHours

    var body: some View {
        Button {
            let current = value ?? 0
            expected = entry
            initial = zeroCounts ? value : current
            hours = current / 60
            minutes = current % 60
            maxHours = max(TUSFill.maxHours, hours)
            picking = true
        } label: {
            HStack {
                Text(title).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                Text(value.map { StudyBookDelivery.short($0) } ?? "Seç").foregroundStyle(Theme.muted)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityIdentifier("book-duration-" + title)
        .sheet(isPresented: $picking) {
            NavigationStack {
                VStack {
                    HStack(spacing: 0) {
                        Picker("Saat", selection: $hours) {
                            ForEach(0...maxHours, id: \.self) { Text(String($0) + " sa").tag($0) }
                        }
                        .pickerStyle(.wheel).frame(maxWidth: .infinity).clipped()
                        Picker("Dakika", selection: $minutes) {
                            ForEach(TUSFill.minuteChoices, id: \.self) { Text(String($0) + " dk").tag($0) }
                        }
                        .pickerStyle(.wheel).frame(maxWidth: .infinity).clipped()
                    }
                    Spacer(minLength: 0)
                }
                .padding()
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { picking = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Kaydet") {
                            let selected = hours * 60 + minutes
                            if selected == initial || save(selected, expected) { picking = false }
                        }
                        .disabled(hours * 60 + minutes > PilotFillStage.minutesLimit)
                    }
                }
            }
            .presentationDetents([.height(340), .large])
        }
    }
}


struct TUSBookFillFacts: View {
    let workspace: PilotStudyWorkspace
    let source: UUID
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool

    private var entry: PilotFillStage.Book? { workspace.fillStage?.book(source) }

    var body: some View {
        if let day = TUSFill.day(), let book = TUSFill.progress(workspace, on: day)?.book(RecordID(source)), book.kind == .subject {
            if book.byChapter, let total = book.videoMinutes {
                LabeledContent("Toplam video", value: StudyBookDelivery.short(total))
            } else {
                TUSBookDurationRow(title: "Toplam video", value: entry?.videoMinutes, entry: entry) { v, expected in
                    commit { ws in
                        try check(ws, expected: expected)
                        guard let current = TUSFill.progress(ws, on: day)?.book(RecordID(source)),
                              !current.byChapter || current.videoMinutes == nil else {
                            throw PilotFillStage.Problem.invalidValue
                        }
                        try ws.editFill { $0.updatingBook(self.source) { $0.videoMinutes = v > 0 ? v : nil } }
                    }
                }
                TUSBookDurationRow(title: "Önceden izlenen", value: entry?.watchedBefore, entry: entry) { w, expected in
                    commit { ws in
                        try check(ws, expected: expected)
                        guard let current = TUSFill.progress(ws, on: day)?.book(RecordID(source)),
                              !current.byChapter || current.videoMinutes == nil else {
                            throw PilotFillStage.Problem.invalidValue
                        }
                        try ws.editFill { $0.updatingBook(self.source) { $0.watchedBefore = w > 0 ? w : nil } }
                    }
                }
            }
            if !book.isDone {



                TUSBookDurationRow(title: "Kalan", value: book.left, entry: entry, zeroCounts: true) { r, expected in
                    commit { ws in
                        try check(ws, expected: expected)
                        guard let now = TUSFill.day(), now == day,
                              let current = TUSFill.progress(ws, on: now)?.book(RecordID(source)),
                              !current.isDone, current.left == book.left else { throw PilotFillStage.Problem.invalidValue }
                        try ws.setRemaining(r, source: self.source, chapter: nil, on: now)
                    }
                }
            }
        }
    }

    private func check(_ ws: PilotStudyWorkspace, expected: PilotFillStage.Book?) throws {
        guard ws.fillStage?.book(source) == expected, !ws.isQuestionBook(source),
              ws.journal.catalog.sources.contains(where: { $0.id == source }) else { throw PilotFillStage.Problem.invalidValue }
    }
}




struct TUSBookTargetRows: View {
    let workspace: PilotStudyWorkspace
    let source: UUID
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool
    @State private var picking = false

    @State private var halfHours = 4

    private static func date(_ day: LocalDay) -> Date {
        ((try? day.start(in: .current)) ?? Date()).addingTimeInterval(12 * 3600)
    }

    var body: some View {
        if let day = TUSFill.day(), let progress = TUSFill.progress(workspace, on: day),
           let book = progress.book(RecordID(source)), book.kind == .subject, !book.isDone {
            let target: StudyFillProgress.BookTarget? = progress.bookTargets[RecordID(source)]
            if target != nil || picking {
                DatePicker("Hedef gün", selection: Binding(get: {
                    target.map { Self.date($0.day) } ?? Self.date(day)
                }, set: { picked in
                    guard let d = try? LocalDay(containing: picked, in: .current) else { return }
                    _ = commit { try $0.setBookTarget(d, source: self.source) }
                }), displayedComponents: .date)
                .accessibilityIdentifier("book-target-day")
            } else {
                Button { picking = true } label: {
                    HStack {
                        Text("Hedef gün").foregroundStyle(Theme.text)
                        Spacer(minLength: 8)
                        Text("Seç").foregroundStyle(Theme.muted)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                    }
                }
                .accessibilityIdentifier("book-target-day")
            }
            if let target {
                if target.day < day {
                    Text("Hedef günü geçti").font(.subheadline).foregroundStyle(Theme.warning)
                } else if let per = target.perDay {
                    LabeledContent("Yetişmek için günde", value: StudyBookDelivery.short(per))
                }
            }
            if let left = progress.forecastRemaining(unit: .minutes, book: RecordID(source)), left > 0 {
                DisclosureGroup {
                    Stepper(Self.hours(halfHours) + " / gün", value: $halfHours, in: 1...32)
                } label: {
                    HStack {
                        Text("Günde " + Self.hours(halfHours) + " ile")
                        Spacer(minLength: 8)
                        Text(paceResult(left, today: day)).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
    }

    private static func hours(_ halves: Int) -> String { StudyBookDelivery.short(halves * 30) }

    private func paceResult(_ left: Int, today: LocalDay) -> String {
        switch StudyFillForecast.estimate(remaining: left, rate: halfHours * 30, unit: .minutes, today: today) {
        case let .finish(date, _): return TUSBooks.day(date, today: today)
        default: return ""
        }
    }
}




struct TUSBookFillOther: View {
    let workspace: PilotStudyWorkspace
    let source: UUID
    let showFillMark: Bool
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool

    var body: some View {
        if let day = TUSFill.day() {
            Picker("Kitap türü", selection: Binding(get: { workspace.isQuestionBook(source) }, set: { questions in
                _ = commit { try $0.setBookKind(self.source, questions: questions) }
            })) {
                Text("Konu kitabı").tag(false)
                Text("Soru kitabı").tag(true)
            }
            .accessibilityIdentifier("book-kind")
            if !workspace.isQuestionBook(source) {
                if showFillMark { TUSBookFillMark(workspace: workspace, source: source, commit: commit) }
                DisclosureGroup("Video adedi") {
                    TUSVideoCountEditor(workspace: workspace, source: source, day: day, commit: commit)
                    TUSDailyVideoCountGoalRemoval(workspace: workspace, commit: commit)
                }
                .accessibilityIdentifier("book-video-count")
            }
        }
    }
}


struct TUSBookFillMark: View {
    let workspace: PilotStudyWorkspace
    let source: UUID
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool
    @State private var unmarkingBook = false



    static func applies(_ workspace: PilotStudyWorkspace, _ source: UUID) -> Bool {
        guard !workspace.isQuestionBook(source), let day = TUSFill.day() else { return false }
        return workspace.fillStage?.book(source)?.filled != nil
            || TUSFill.progress(workspace, on: day)?.book(RecordID(source))?.isDone != true
    }

    var body: some View {
        if let day = TUSFill.day(), Self.applies(workspace, source) { mark(day) }
    }

    @ViewBuilder private func mark(_ day: LocalDay) -> some View {
        if workspace.fillStage?.book(source)?.filled != nil {
            Button { unmarkingBook = true } label: { Label("Kitabın Dolduruldu işaretini kaldır", systemImage: "arrow.uturn.backward") }
                .confirmationDialog("Kitabın Dolduruldu işareti kaldırılsın mı?", isPresented: $unmarkingBook, titleVisibility: .visible) {
                    Button("Kaldır", role: .destructive) {
                        _ = commit { try $0.setBookFilled(false, source: self.source, beforeApp: true, on: day) }
                    }
                    Button("Vazgeç", role: .cancel) {}
                } message: { Text("Bu tuşla işaretlenen bölümlerin tikleri de kalkar; bölüme tek tek koyduğun tikler kalır.") }
        } else {
            Button { _ = commit { try $0.setBookFilled(true, source: self.source, beforeApp: true, on: day) } } label: {
                Label("Kitabın tamamı dolduruldu", systemImage: "checkmark.seal")
            }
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
