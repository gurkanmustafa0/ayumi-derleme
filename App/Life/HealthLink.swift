import Foundation
import Observation
import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if MYAPP_HEALTHKIT && canImport(HealthKit)
import HealthKit
#endif










@MainActor
@Observable
final class HealthLink {
    static let shared = HealthLink()


    static var isBuiltIn: Bool {
        #if MYAPP_HEALTHKIT && canImport(HealthKit)
        return HKHealthStore.isHealthDataAvailable()
        #else
        return false
        #endif
    }

    private enum Key {
        static let connected = "health.connected"
        static let countWorkouts = "health.countWorkouts"
        static let lastImport = "health.lastImport"
        static let imported = "health.importedKeys"
    }


    struct DayFigures: Equatable {
        var day: LocalDay
        var steps: Int?
        var activeKcal: Int?

        var walkMinutes: Int? = nil

        var readAt: Date? = nil
    }

    private(set) var figures: DayFigures?


    private(set) var latestBodyFat: HealthImport.DayValue?
    private(set) var status: String?
    private(set) var busy = false
    private(set) var isConnecting = false
    private(set) var isConnected = UserDefaults.standard.bool(forKey: Key.connected)
    private(set) var countWorkouts = (UserDefaults.standard.object(forKey: Key.countWorkouts) as? Bool) ?? true
    private(set) var lastImport = UserDefaults.standard.object(forKey: Key.lastImport) as? Date
    @ObservationIgnored private var lastRead: Date?
    @ObservationIgnored private var connectionEpoch = UUID()


    @ObservationIgnored weak var life: LifePilotScreenModel?



    func todayText(on day: LocalDay?) -> String? {
        guard Self.isBuiltIn, isConnected, let day, let figures, figures.day == day else { return nil }
        let parts = [figures.steps.map { "\(Self.number($0)) adım" },
                     figures.walkMinutes.map { "yürüyüş \($0) dk" }].compactMap { $0 }
        return parts.isEmpty ? nil : "Bugün " + parts.joined(separator: " · ")
    }



    func readStatus(on day: LocalDay?, now: Date) -> HealthReadStatus {
        HealthReadStatus.evaluate(builtIn: Self.isBuiltIn, connected: isConnected, figuresDay: figures?.day,
                                  steps: figures?.steps, walkMinutes: figures?.walkMinutes,
                                  readAt: figures?.readAt, today: day, now: now)
    }



    func eveningHealth(now: Date, timeZone: TimeZone) -> DayFeedback.HealthToday? {
        guard Self.isBuiltIn, isConnected, let figures, let readAt = figures.readAt else { return nil }
        return DayFeedback.HealthToday.forEvening(figuresDay: figures.day, steps: figures.steps,
                                                  activeKcal: figures.activeKcal, readAt: readAt,
                                                  now: now, timeZone: timeZone)
    }



    static func foundText(samples: HealthImport.Samples, steps: Int?, kcal: Int? = nil, hourNow: Int) -> String {
        let nights = samples.sleep.isEmpty && samples.inBed.isEmpty
        var parts = [nights ? "Uyku verisi bulunamadı" : "Uyku verisi var",
                     steps.map { "Adım: \(number($0))" } ?? "Adım bulunamadı",
                     kcal.map { "Aktif kalori: \(number($0))" } ?? "Aktif kalori bulunamadı"]





        if nights || (steps == nil && hourNow >= 12) {
            parts.append(Self.permissionHint)
        }
        return parts.joined(separator: " · ")
    }


    static let permissionHint = "İzin: Sağlık uygulaması › sağ üstte profil › Uygulamalar › Ayumi › Tümünü Aç (ya da Ayarlar › Gizlilik ve Güvenlik › Sağlık › Ayumi). Sonra «Sağlık'tan şimdi al»a bas. Uyku için Saat ya da Sağlık'ta uyku planı gerekir."

    static func number(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "tr_TR")))
    }

    func setCountWorkouts(_ on: Bool) {
        countWorkouts = on
        UserDefaults.standard.set(on, forKey: Key.countWorkouts)
    }

    struct Preview {
        var day: LocalDay
        var steps: Int?
        var energy: Int?
        var walk: Int?
        var night: HealthImport.Night?
        var weight: Double?
        var workout: Bool
        var readAt: Date
        var partial: Bool
    }


    func preview(on day: LocalDay, zone: TimeZone) async throws -> Preview {
        #if MYAPP_HEALTHKIT && canImport(HealthKit)
        let epoch = connectionEpoch
        let now = Date()
        guard Self.isBuiltIn, isConnected, day <= (try LocalDay(planningDayContaining: now, in: zone)) else {
            throw CancellationError()
        }
        let start = try day.start(in: zone)
        let until = try day.adding(days: 1).start(in: zone)
        let end = min(now, until.addingTimeInterval(TimeInterval(LocalDay.planningRolloverMinutes * 60)))
        let steps = try await optionalSum(.stepCount, unit: .count(), dayStart: start, epoch: epoch)
        try Task.checkCancellation()
        let energy = try await optionalSum(.activeEnergyBurned, unit: .kilocalorie(), dayStart: start, epoch: epoch)
        try Task.checkCancellation()
        var result = Preview(day: day, steps: steps, energy: energy, walk: nil, night: nil,
                             weight: nil, workout: false, readAt: now, partial: false)
        do {
            let samples = try await read(from: start.addingTimeInterval(-36 * 3600), to: end, epoch: epoch)
            result.walk = HealthImport.walkMinutes(samples.workouts, on: day, timeZone: zone)
            result.night = HealthImport.displayNights(samples, now: now, timeZone: zone).first { $0.day == day }
            result.weight = HealthImport.latestPerDay(samples.bodyMass, timeZone: zone).first { $0.day == day }?.value
            result.workout = HealthImport.workoutDays(samples.workouts, timeZone: zone).contains(day)
        } catch is CancellationError { throw CancellationError() }
        catch { result.partial = true }
        try checkReadConnection(epoch)
        try Task.checkCancellation()
        return result
        #else
        throw CancellationError()
        #endif
    }


    func disconnect() {
        connectionEpoch = UUID()
        isConnected = false
        UserDefaults.standard.set(false, forKey: Key.connected)
        figures = nil
        latestBodyFat = nil
        status = "Okuma durdu. İzni Sağlık uygulamasından da kapatabilirsin."
    }

    private var importedKeys: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Key.imported) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: Key.imported) }
    }

    #if MYAPP_HEALTHKIT && canImport(HealthKit)
    private let store = HKHealthStore()

    private static var readTypes: Set<HKObjectType> {
        [HKCategoryType(.sleepAnalysis), HKQuantityType(.stepCount), HKQuantityType(.bodyMass),
         HKQuantityType(.bodyFatPercentage), HKQuantityType(.activeEnergyBurned), HKObjectType.workoutType()]
    }
    #endif


    func connect() async {
        #if MYAPP_HEALTHKIT && canImport(HealthKit)
        guard Self.isBuiltIn else { status = "Bu cihazda Sağlık yok."; return }
        guard !isConnected, !isConnecting, !busy else { return }
        isConnecting = true
        let epoch = connectionEpoch
        defer { isConnecting = false }
        do {
            try await store.requestAuthorization(toShare: [], read: Self.readTypes)
        } catch {
            guard connectionEpoch == epoch else { return }
            status = "Sağlık izni istenemedi."
            return
        }
        guard connectionEpoch == epoch else { return }
        isConnected = true
        UserDefaults.standard.set(true, forKey: Key.connected)
        await refresh(force: true)
        #endif
    }





    func askAgainAndRefresh() async {
        #if MYAPP_HEALTHKIT && canImport(HealthKit)
        guard Self.isBuiltIn, isConnected, !busy, !isConnecting else { return }
        isConnecting = true
        let epoch = connectionEpoch
        try? await store.requestAuthorization(toShare: [], read: Self.readTypes)
        isConnecting = false
        guard connectionEpoch == epoch else { return }
        await refresh(force: true)
        #endif
    }


    func refresh(force: Bool = false) async {
        #if MYAPP_HEALTHKIT && canImport(HealthKit)
        guard Self.isBuiltIn, isConnected, !busy, let life else { return }
        let now = Date()
        if !force, let lastRead, now.timeIntervalSince(lastRead) < 60 { return }
        life.refreshClock()
        let zone = life.timeZone
        let options = HealthImport.Options(countWorkouts: countWorkouts)
        guard let today = life.day, let first = try? today.adding(days: -(options.lookbackDays - 1)),
              let firstStart = try? first.start(in: zone), let todayStart = try? today.start(in: zone) else { return }
        busy = true
        defer { busy = false }
        let epoch = connectionEpoch
        lastRead = now
        do {


            let steps = try await optionalSum(.stepCount, unit: .count(), dayStart: todayStart, epoch: epoch)
            let kcal = try await optionalSum(.activeEnergyBurned, unit: .kilocalorie(), dayStart: todayStart, epoch: epoch)


            let samples: HealthImport.Samples
            do {
                samples = try await read(from: firstStart.addingTimeInterval(-12 * 3600), to: now, epoch: epoch)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try checkReadConnection(epoch)
                if life.timeZone == zone {
                    figures = DayFigures(day: today, steps: steps, activeKcal: kcal, readAt: now)
                }
                status = "Adım ve kalori alındı; uyku, kilo ve antrenman okunamadı. Yeniden dene."
                return
            }
            try checkReadConnection(epoch)
            guard life.timeZone == zone else {
                figures = nil
                latestBodyFat = nil
                status = "Saat dilimi değişti. Sağlık verisini yeniden al."
                return
            }
            figures = DayFigures(day: today, steps: steps, activeKcal: kcal,
                                 walkMinutes: HealthImport.walkMinutes(samples.workouts, on: today, timeZone: zone),
                                 readAt: now)
            latestBodyFat = HealthImport.latestPerDay(samples.bodyFat, timeZone: zone).last
            let known = importedKeys

            let currentOptions = HealthImport.Options(countWorkouts: countWorkouts)
            let result = life.importHealth(samples, imported: known, options: currentOptions, now: now)
            let added: [String]

            let found = Self.foundText(samples: samples, steps: steps, kcal: kcal,
                                       hourNow: Calendar.current.component(.hour, from: now))
            switch result {
            case .added(let keys):
                added = keys
                status = "\(keys.count) kayıt eklendi. " + found
            case .noNewRecords:
                added = []
                status = "Yeni kayıt yok. " + found
            case .saveFailed:
                status = "Sağlık verisi okundu ancak kaydın sonucu doğrulanamadı; bir kısmı yazılmış olabilir. Yaşam'dan kontrol et, sonra yeniden dene."
                return
            case .unavailable:
                status = "Yaşam kayıtları şu an kullanılamıyor. Sağlık aktarımı yapılmadı."
                return
            }
            importedKeys = HealthImport.prune(known.union(added), keepingFrom: (try? first.adding(days: -30)) ?? first)
            lastImport = now
            UserDefaults.standard.set(now, forKey: Key.lastImport)
        } catch {
            guard isConnected, connectionEpoch == epoch else { return }
            figures = nil
            latestBodyFat = nil
            status = "Sağlık verisi okunamadı."
        }
        #endif
    }

    #if MYAPP_HEALTHKIT && canImport(HealthKit)


    private func checkReadConnection(_ epoch: UUID) throws {
        guard isConnected, connectionEpoch == epoch else { throw CancellationError() }
    }

    private func read(from start: Date, to end: Date, epoch: UUID) async throws -> HealthImport.Samples {
        try checkReadConnection(epoch)
        let window = HKQuery.predicateForSamples(withStart: start, end: end)

        let asleep = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let sleepQuery = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: window)],
            sortDescriptors: [])
        let sleepRows = try await sleepQuery.result(for: store)
        let sleep = sleepRows.filter { asleep.contains($0.value) }
            .map { HealthImport.SleepSample(start: $0.startDate, end: $0.endDate) }
        let inBed = sleepRows.filter { $0.value == HKCategoryValueSleepAnalysis.inBed.rawValue }
            .map { HealthImport.SleepSample(start: $0.startDate, end: $0.endDate) }

        try checkReadConnection(epoch)
        let massQuery = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bodyMass), predicate: window)], sortDescriptors: [])
        let mass = try await massQuery.result(for: store)
            .map { HealthImport.ValueSample(value: $0.quantity.doubleValue(for: .gramUnit(with: .kilo)), date: $0.startDate) }

        try checkReadConnection(epoch)
        let fatQuery = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bodyFatPercentage), predicate: window)], sortDescriptors: [])

        let fat = try await fatQuery.result(for: store)
            .map { HealthImport.ValueSample(value: $0.quantity.doubleValue(for: .percent()) * 100, date: $0.startDate) }

        try checkReadConnection(epoch)
        let workoutQuery = HKSampleQueryDescriptor(predicates: [.workout(window)], sortDescriptors: [])
        let workouts = try await workoutQuery.result(for: store)
            .map { w in
                HealthImport.WorkoutSample(activity: w.workoutActivityType.rawValue, start: w.startDate, duration: w.duration,
                                           isWalk: w.workoutActivityType == .walking || w.workoutActivityType == .hiking)
            }

        try checkReadConnection(epoch)
        return HealthImport.Samples(sleep: sleep, inBed: inBed, bodyMass: mass, bodyFat: fat, workouts: workouts)
    }


    private func optionalSum(_ id: HKQuantityTypeIdentifier, unit: HKUnit, dayStart: Date, epoch: UUID) async throws -> Int? {
        do { return try await dailySum(id, unit: unit, dayStart: dayStart, epoch: epoch) } catch is CancellationError {
            throw CancellationError()
        } catch {
            try checkReadConnection(epoch)
            return nil
        }
    }


    private func dailySum(_ id: HKQuantityTypeIdentifier, unit: HKUnit, dayStart: Date, epoch: UUID) async throws -> Int? {
        try checkReadConnection(epoch)
        let dayEnd = dayStart.addingTimeInterval(36 * 3600)
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id),
                                       predicate: HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd)),
            options: .cumulativeSum, anchorDate: dayStart, intervalComponents: DateComponents(day: 1))
        let collection = try await query.result(for: store)
        try checkReadConnection(epoch)
        guard let sum = collection.statistics(for: dayStart)?.sumQuantity() else { return nil }
        return Int(sum.doubleValue(for: unit).rounded())
    }
    #endif
}


struct HealthSettingsSection: View {
    @State private var link = HealthLink.shared

    var body: some View {
        Section {
            if link.isConnected {
                Button { Task { await link.askAgainAndRefresh() } } label: {
                    Label("Sağlık'tan şimdi al", systemImage: "arrow.down.heart")
                }
                .disabled(link.busy || link.isConnecting)
            } else {
                Button { Task { await link.connect() } } label: {
                    Label(link.isConnecting ? "Bağlantı bekleniyor…" : "Sağlık'a bağlan", systemImage: "heart.text.square")
                }
                .disabled(link.isConnecting || link.busy)
            }
            LabeledContent("Son tamamlanan alım", value: link.lastImport.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Henüz yok")
            Toggle("Sağlık antrenmanlarını spora say", isOn: Binding(get: { link.countWorkouts },
                                                                     set: { link.setCountWorkouts($0) }))
            if let f = link.figures, f.steps != nil || f.activeKcal != nil {
                LabeledContent("Bugün", value: [f.steps.map { "\(HealthLink.number($0)) adım" },
                                                f.activeKcal.map { "\(HealthLink.number($0)) kcal aktif" }]
                    .compactMap { $0 }.joined(separator: " · "))
            }
            if let fat = link.latestBodyFat {
                LabeledContent("Son yağ oranı", value: "%" + LifeNumber.format(fat.value))
            }
            if let status = link.status {
                Text(status).foregroundStyle(Theme.muted)
            }
            if link.isConnected || link.isConnecting {
                Button(link.isConnected ? "Okumayı durdur" : "Bağlantıyı iptal et", role: .destructive) { link.disconnect() }
            }
        } header: {
            Text("Sağlık")
        } footer: {
            Text("Sağlık verileri bu cihazda tutulur. Yalnız iPhone–iPad eşitlemesini ya da Claude bağlantısını açarsan, oradaki kurallarla paylaşılır. Uyku, kilo ve antrenman yalnız boş günlere eklenir; senin girdiğin değer değişmez. Yürüyüş spora sayılmaz.")
        }
    }
}
