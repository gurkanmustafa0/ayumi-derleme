import SwiftUI
import UIKit
import UserNotifications
#if canImport(CoachDomain)
import CoachDomain
#endif


enum NotificationSwitch {
    static let key = "notifications.enabled"

    static let prefixes = [NotificationCoordinator.prefix] + NotificationCoordinator.legacyPrefixes



    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }



    static let generationKey = "notifications.generation"
    static var generation: Int { UserDefaults.standard.integer(forKey: generationKey) }



    static func bump() -> Int {
        let next = generation + 1
        UserDefaults.standard.set(next, forKey: generationKey)
        saveMirror(isOn)
        return next
    }





    static var mirrorURL: URL {
        URL.applicationSupportDirectory.appendingPathComponent("notifications-switch.json")
    }

    private struct Mirror: Codable {
        let on: Bool
        let changedAt: Date
    }

    static func saveMirror(_ on: Bool) {
        guard let data = try? JSONEncoder().encode(Mirror(on: on, changedAt: Date())) else { return }
        try? FileManager.default.createDirectory(at: mirrorURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: mirrorURL, options: .atomic)
    }




    static func restoreIfLost() {
        let defaults = UserDefaults.standard
        let mirror = (try? Data(contentsOf: mirrorURL)).flatMap { try? JSONDecoder().decode(Mirror.self, from: $0) }
        if defaults.object(forKey: key) == nil {
            if mirror?.on == true { defaults.set(true, forKey: key) }
        } else if isOn && mirror == nil {
            saveMirror(true)
        }
    }



    static let offCardHideDays = 7.0

    static func offCardHidden(dismissedAt: Double, now: Date = Date()) -> Bool {
        dismissedAt > 0 && now.timeIntervalSince1970 - dismissedAt < offCardHideDays * 86_400
    }


    static func mayAdd(_ started: Int) -> Bool { isOn && generation == started }

    static func removeNow() async {
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().map(\.identifier)
            .filter { id in prefixes.contains { id.hasPrefix($0) } }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }


    static func status() async -> String {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let count = await center.pendingNotificationRequests()
            .filter { r in prefixes.contains { r.identifier.hasPrefix($0) } }.count
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return "İzin var · bekleyen \(count) bildirim"
        case .denied: return "Ayarlar'da izin kapalı · bekleyen \(count)"
        default: return "Henüz izin istenmedi · bekleyen \(count)"
        }
    }
}

struct NotificationSettingsView: View {
    @AppStorage(NotificationSwitch.key) private var enabled = false
    @AppStorage(NotificationCoordinator.limitKey) private var limit = NotificationCoordinator.defaultLimit
    @AppStorage(NotificationCoordinator.quietStartKey) private var quietStart = NotificationCoordinator.defaultQuietStart
    @AppStorage(NotificationCoordinator.quietEndKey) private var quietEnd = NotificationCoordinator.defaultQuietEnd
    @AppStorage(DailyNotifier.detailsKey) private var eveningDetails = DailyNotifier.detailsDefault
    @AppStorage(DailyNotifier.followUpKey) private var followUp = false
    @AppStorage(NotificationCoordinator.planLeadKey) private var planLead = PlanStartNotices.defaultLead
    @AppStorage(PlanCountdownBridge.key) private var planCountdown = true
    @AppStorage("coach.checkIn.on") private var coachWritesFirst = true
    @AppStorage(DailyNotifier.motivationKey) private var motivation = true
    @AppStorage(DailyNotifier.nightQuizKey) private var nightQuiz = true

    @AppStorage(CoachNotifyDevice.key) private var coachHere = false
    @State private var status: String?
    @AppStorage(HomePlace.savedKey) private var homeSaved = false
    @AppStorage(HomePlace.onKey) private var homeOn = true
    @State private var homeStatus: String?
    @State private var findingHome = false

    @State private var locationProblem: String?
    @Environment(\.scenePhase) private var scenePhase
    #if canImport(CoreLocation)

    @State private var homeFinder: HomePlaceFinder?
    #endif

    let resync: () -> Void

    var body: some View {


        Group {
            Form { Group {
                Section {
                    Toggle("Bildirimleri aç", isOn: $enabled)
                        .onChange(of: enabled) { _, on in
                            _ = NotificationSwitch.bump()
                            Task {



                                if on { resync() } else { PlanCountdownBridge.refresh([]); await NotificationCoordinator.shared.rebuild() }
                                try? await Task.sleep(nanoseconds: 1_000_000_000)
                                status = await Self.statusLine()
                            }
                        }
                    if let status {
                        Text(status).font(.footnote).foregroundStyle(Theme.muted)
                    }
                } footer: {
                    Text(Self.switchFooter)
                }
                if UIDevice.current.userInterfaceIdiom != .phone {
                    Section {
                        Toggle("Koç bildirimleri bu cihaza da gelsin", isOn: $coachHere)
                            .onChange(of: coachHere) { _, _ in resync() }
                    } footer: {
                        Text("Kapalıyken sabah, akşam, tekrar ve Koç hatırlatmaları yalnız telefona gelir. Planındaki işlerin bildirimi ve uzun süren sayaç sorusu bundan etkilenmez.")
                    }
                }
                Section {
                    Picker("Planlı işten önce haber ver", selection: $planLead) {
                        ForEach(PlanStartNotices.leads, id: \.self) { Text(PlanStartNotices.leadText($0)).tag($0) }
                    }
                    .onChange(of: planLead) { _, _ in resync() }
                    if PlanCountdownBridge.isAvailable && planLead > 0 {
                        Toggle("Kilit ekranında geri sayım", isOn: $planCountdown)
                            .onChange(of: planCountdown) { _, _ in resync() }
                    }
                }
                Section {
                    Toggle("Öğleden sonra motivasyon sözü (14:30)", isOn: $motivation)
                        .onChange(of: motivation) { _, _ in resync() }
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        Toggle("Plan gecikirse Koç hatırlatsın", isOn: $followUp)
                            .onChange(of: followUp) { _, _ in resync() }
                    }
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        Toggle("Koç'u açınca fark ettiğini ilk o yazsın", isOn: $coachWritesFirst)
                    }
                    Toggle("Gece soruları (23:00)", isOn: $nightQuiz)
                        .onChange(of: nightQuiz) { _, _ in resync() }
                } footer: {
                    Text("“İlk o yazsın” açıkken Koç ekranını açtığında, plandan belirgin geride kaldıysan ya da son haftalarda gidişatın değiştiyse Koç bunu kendi cümlesiyle yazar. Günde en çok 2 kez; her biri ücretli bir Koç mesajıdır. Yalnız iPhone'da çalışır, bildirim göndermez. Çalışırken, sabit işin sırasında, sessiz saatlerde ve “Her mesajdan önce sor” açıkken yazmaz.")
                }
                Section {
                    Toggle("Akşam bildiriminde günün rakamlarını göster", isOn: $eveningDetails)
                        .onChange(of: eveningDetails) { _, _ in resync() }
                } footer: {
                    Text("Varsayılan: açık. Kapalıyken 23:30 bildirimi rakam yazmaz, yalnız “Bugün nasıldı? Takvimde gününü işaretle, yarının işlerini ekle.” der; yarın için hazırlık varsa altına “Yarına hazırlık: …” satırı eklenir. Pazar raporu da rakamsız gelir. Açıkken TUS süresi, spor, yemek (protein), su ve uyku rakamları, Sağlık bağlıysa bugünkü adım ve aktif enerji (son okuma saatiyle; veri yoksa hiç yazılmaz) ve haftalık rapor rakamları bildirimin içinde yazar; kilit ekranında başkası görebilir.")
                }
                homeSection
                Section {
                    Picker("Günde en fazla", selection: $limit) {
                        Text("Sınırsız").tag(NotificationCoordinator.unlimited)
                        ForEach(0...12, id: \.self) { Text("\($0) bildirim").tag($0) }
                    }
                    Picker("Sessiz saat başlangıcı", selection: $quietStart) {
                        ForEach(Self.hours, id: \.self) { Text(Self.clock($0)).tag($0) }
                    }
                    Picker("Sessiz saat bitişi", selection: $quietEnd) {
                        ForEach(Self.hours, id: \.self) { Text(Self.clock($0)).tag($0) }
                    }
                } header: { Text("Sınır") } footer: {
                    Text("Varsayılan: sınırsız. Bir sayı seçersen bütün bildirimler toplam bu sayıya dahildir; sığmayanlar ertesi güne taşınmaz. Sıra: etkinlikler ve hatırlatıcılar, planlı işler ve tekrarlar, sabah, eve geliş, akşam (23:30), gece soruları (23:00), işaretlenmemiş işler (22:30) ve haftalık rapor, motivasyon. Sessiz saatte bildirim gelmez. Kilit ekranında ne görüneceğini cihazın Ayarlar › Bildirimler › Önizlemeleri Göster belirler; “Kilitli değilken” seçiliyse kilit ekranında yalnız “Ayumi hatırlatması” yazar.")
                }
                .onChange(of: limit) { _, _ in resync() }
                .onChange(of: quietStart) { _, _ in resync() }
                .onChange(of: quietEnd) { _, _ in resync() }
                Section("Gelecek bildirimler") {

                    Group {
                        Label("07:30 · Günaydın ve günün sözü", systemImage: "sun.max")
                        Label("08:00 · O günün TUS tekrarları", systemImage: "arrow.clockwise")
                        if motivation { Label("14:30 · Kısa motivasyon sözü", systemImage: "flame") }
                        if followUp && UIDevice.current.userInterfaceIdiom == .phone {
                            Label("14:00, 15:30, 18:00 · Gecikme takibi", systemImage: "clock")
                        }
                        Label("Hatırlatıcı gününde · seçtiğin saatte (saat yoksa 09:00)", systemImage: "checklist")
                        Label(planLead == 0 ? "Planlı iş başlayınca · adı ve saati" : "Planlı işten \(planLead) dk önce · adı ve saati", systemImage: "bell")
                        Label("Eve gelince · günün kalan işi, günde bir kez (ev kayıtlıysa)", systemImage: "house")
                    }
                    Group {
                        Label("22:30 · İşaretlenmemiş iş varsa", systemImage: "checklist.unchecked")
                        Label("23:00 · Gece soruları (TUS çalıştığın gün, açıksa)", systemImage: "moon.stars")
                        Label("23:30 · Bugün nasıldı?", systemImage: "moon")
                        Label("Pazar 20:00 · Haftalık rapor", systemImage: "chart.bar")
                        Label("2 gün TUS yoksa 19:00 · Hatırlatma", systemImage: "books.vertical")
                        Label("Etkinlikten önceki akşam 20:00", systemImage: "calendar")
                    }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .navigationTitle("Bildirimler")
            .task {
                NotificationCoordinator.migrateLimitIfNeeded()
                locationProblem = HomePlace.locationProblem()
                if enabled { status = await Self.statusLine() }
            }
            .onChange(of: scenePhase) { _, phase in

                if phase == .active { locationProblem = HomePlace.locationProblem() }
            }
        }
    }



    @MainActor @ViewBuilder private var homeSection: some View {
        Section {
            if homeSaved {
                Toggle("Eve gelince hatırlat", isOn: $homeOn)
                    .onChange(of: homeOn) { _, _ in refreshHome() }
                if let locationProblem {
                    Label(locationProblem, systemImage: "location.slash")
                        .font(.footnote).foregroundStyle(Theme.warning)
                }
            }
            Button {
                saveHome()
            } label: {
                Label(findingHome ? "Konum alınıyor…" : "Şu an evdeyim — burayı ev olarak kaydet",
                      systemImage: "location")
            }
            .disabled(findingHome)
            if homeSaved {
                Button("Evi sil", role: .destructive) {
                    HomePlace.remove()
                    homeSaved = false
                    homeStatus = "Ev silindi."
                    refreshHome()
                }
            }
            if let line = homeStatus ?? savedHomeLine {
                Text(line).font(.footnote).foregroundStyle(Theme.muted)
            }
        } header: { Text("Eve gelince hatırlat") } footer: {
            Text("Eve geldiğinde günün kalan işini söyler, ör. “Eve geldin. Oturma, direkt spora: 1 saat.” Evin çevresindeki yaklaşık 150 m sayılır; günde en fazla bir kez çalar. Hatırlatma uygulama 06:00–23:00 arasında açıldığında, o anki metniyle kurulur ve sonra metni değişmez; bugün iş kalmadıysa kurulmaz. 23:00'ten sonra ya da sessiz saatte uygulama açılınca kaldırılır. Uygulamayı gün içinde sonra hiç açmazsan bildirim geç saatte, sessiz saatte ya da ertesi gün eski metniyle gelebilir. Evin konumu yalnız bu cihazda kalır: hiçbir yere gönderilmez, Ayumi yedeğine ve iPad eşitlemesine girmez. “Bildirimleri aç” da açık olmalı.")
        }
    }

    private var savedHomeLine: String? {
        guard homeSaved, let place = HomePlace.saved else { return nil }
        let meters = Int(place.accuracy.rounded())
        return place.accuracy > HomePlace.maxAccuracyMeters
            ? "Ev kayıtlı ama konum zayıf (±\(meters) m). Evdeyken pencere yanında yeniden kaydet."
            : "Ev kayıtlı · doğruluk ±\(meters) m"
    }

    @MainActor private func refreshHome() {
        Task { await OpenWorkNotifier.refresh() }
    }

    @MainActor private func saveHome() {
        #if canImport(CoreLocation)
        let finder = homeFinder ?? HomePlaceFinder()
        homeFinder = finder
        findingHome = true
        homeStatus = nil
        Task {
            let outcome = await finder.findOnce()
            findingHome = false
            switch outcome {
            case .found(let place):
                HomePlace.save(place)
                homeSaved = true
                homeOn = true
                homeStatus = "Ev kaydedildi · doğruluk ±\(Int(place.accuracy.rounded())) m"
                refreshHome()
            case .weak(let accuracy):
                homeStatus = "Konum zayıf (±\(Int(accuracy.rounded())) m), kaydedilmedi: en fazla ±\(Int(HomePlace.maxAccuracyMeters)) m olmalı. Pencere yanında birkaç saniye bekleyip tekrar dene."
            case .reducedAccuracy:
                homeStatus = HomePlace.reducedAccuracyText
            case .denied:
                homeStatus = "Konum izni yok. Ayarlar'dan bu uygulamaya konum izni ver (“Uygulamayı Kullanırken”)."
            case .failed:
                homeStatus = "Konum alınamadı. Biraz sonra tekrar dene."
            }
            locationProblem = HomePlace.locationProblem()
        }
        #else
        homeStatus = "Bu cihazda konum yok."
        #endif
    }


    @MainActor private static func statusLine() async -> String {
        let line = await NotificationSwitch.status()
        let failed = NotificationCoordinator.shared.failedAdds
        return failed > 0 ? line + " · \(failed) bildirim kurulamadı" : line
    }

    private static var switchFooter: String {
        "Açınca bu cihaz izin isteyecek; “İzin ver” de. Kapatınca bu cihazdaki bekleyen bütün bildirimler silinir. iPhone ve iPad'in ikisinde de açarsan aynı hatırlatma iki cihazda birden çalar; birinde kapalı tut."
    }

    private static let hours = Array(stride(from: 0, to: 1440, by: 30))

    private static func clock(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}
