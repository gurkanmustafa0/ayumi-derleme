#if canImport(AppIntents)
import AppIntents
#if canImport(CoachDomain)
import CoachDomain
#endif













@available(iOS 17.0, *)
struct AddWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Su ekle"
    static let openAppWhenRun = true


    @Parameter(title: "Miktar (ml)", requestValueDialog: IntentDialog("Ne kadar içtin? (ml)"))
    var milliliters: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let request = ShortcutRequest.water(milliliters) else {
            throw $milliliters.needsValueError(IntentDialog("50 ile 2000 ml arasında bir miktar söyle."))
        }
        guard HomeQuickActions.shared.enqueue(request.action) else {
            return .result(dialog: IntentDialog("Bekleyen çok istek var; kaydetmedim. Önce Ayumi'yi aç."))
        }
        return .result(dialog: IntentDialog("Ayumi açılıyor; su kaydı orada yapılır, sonucu orada görürsün."))
    }
}

@available(iOS 17.0, *)
struct LogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "Kilo kaydet"
    static let openAppWhenRun = true

    @Parameter(title: "Kilo (kg)", requestValueDialog: IntentDialog("Kaç kilo?"))
    var kilograms: Double

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let request = ShortcutRequest.weight(kilograms) else {
            throw $kilograms.needsValueError(IntentDialog("30 ile 250 kg arasında bir değer söyle."))
        }
        guard HomeQuickActions.shared.enqueue(request.action) else {
            return .result(dialog: IntentDialog("Bekleyen çok istek var; kaydetmedim. Önce Ayumi'yi aç."))
        }
        return .result(dialog: IntentDialog("Ayumi açılıyor; kilo kaydı orada yapılır, sonucu orada görürsün."))
    }
}


@available(iOS 17.0, *)
struct AddThoughtIntent: AppIntent {
    static let title: LocalizedStringResource = "Aklıma geldi"
    static let openAppWhenRun = true

    @Parameter(title: "Not", requestValueDialog: IntentDialog("Ne geldi aklına?"))
    var note: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let request = ShortcutRequest.thought(said: note) else { throw $note.needsValueError(IntentDialog("Ne geldi aklına?")) }
        guard HomeQuickActions.shared.enqueue(request.action) else {
            return .result(dialog: IntentDialog("Bekleyen çok istek var; kaydetmedim. Önce Ayumi'yi aç."))
        }
        return .result(dialog: IntentDialog("Ayumi açılıyor; notun orada bekler."))
    }
}



@available(iOS 17.0, *)
struct OpenStudyTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "TUS sayacını aç"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        HomeQuickActions.shared.enqueue(ShortcutRequest.openStudy.action)
        return .result()
    }
}

@available(iOS 17.0, *)
struct OpenTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Bugünkü planı göster"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        HomeQuickActions.shared.enqueue(ShortcutRequest.openToday.action)
        return .result()
    }
}

@available(iOS 17.0, *)
struct MyappShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddWaterIntent(),
                    phrases: ["\(.applicationName)'de su ekle", "\(.applicationName) ile su ekle",
                              "\(.applicationName) su içtim"],
                    shortTitle: "Su ekle", systemImageName: "drop.fill")
        AppShortcut(intent: AddThoughtIntent(),
                    phrases: ["\(.applicationName)'de aklıma geldi", "\(.applicationName) aklıma geldi", "\(.applicationName)'ye not al"],
                    shortTitle: "Aklıma geldi", systemImageName: "lightbulb.fill")
        AppShortcut(intent: OpenStudyTimerIntent(),
                    phrases: ["\(.applicationName)'de TUS sayacını aç", "\(.applicationName)'de TUS ekranını aç",
                              "\(.applicationName) TUS sayacı"],
                    shortTitle: "TUS sayacını aç", systemImageName: "timer")
        AppShortcut(intent: OpenTodayIntent(),
                    phrases: ["\(.applicationName)'de bugünkü planımı göster", "\(.applicationName) bugünkü plan",
                              "\(.applicationName)'de bugünü aç"],
                    shortTitle: "Bugünkü plan", systemImageName: "sun.max")
        AppShortcut(intent: LogWeightIntent(),
                    phrases: ["\(.applicationName)'de kilo kaydet", "\(.applicationName) ile kilomu kaydet"],
                    shortTitle: "Kilo kaydet", systemImageName: "scalemass")
    }
}
#endif
