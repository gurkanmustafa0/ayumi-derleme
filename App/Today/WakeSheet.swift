import SwiftUI
import CoachDomain
import SharedKernel






struct WakeSheet: View {
    @Bindable var model: TodayScreenModel
    @Environment(\.dismiss) private var dismiss
    @State private var seen: WakeSeen?
    @State private var picked = Date()
    @State private var result: String?

    @State private var mustRecheck = false

    @State private var uncertain: String?

    @State private var pending: WakeRecordConfirmation?
    @State private var pendingSeen: [UUID] = []


    @State private var kept: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let seen {
                        LabeledContent("Gün", value: "\(TodayText.dayName(seen.day)), \(seen.day.description)")
                        LabeledContent(mustRecheck ? "Son okunan kayıt" : "Kayıtlı kalkış", value: seen.woke.map(TodayText.clock) ?? "Yok")
                        DatePicker("Kalkış saati", selection: $picked, displayedComponents: .hourAndMinute)
                    } else {
                        Text("Kayıt şu an okunamıyor.")
                    }
                } footer: {
                    if let result { Text(result) }
                }
                Section {
                    if mustRecheck || seen == nil {
                        Button("Kaydı yeniden oku") { reread() }.frame(maxWidth: .infinity)
                    } else {
                        Button("Kaydet") { save() }.frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Kalkış saati")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } } }
        }
        .presentationDetents([.medium])
        .onAppear { show(model.wakeSeen(), said: nil) }
    }






    private func reread() {
        guard let tried = pending else {
            guard let now = model.wakeSeen() else { return show(nil, said: kept) }
            return show(now, said: [kept, "Kayıt yeniden okundu; güncel durum yukarıda."].compactMap { $0 }.joined(separator: " "))
        }
        guard let attempt = model.wakeAttempt(tried, seen: pendingSeen), let now = model.wakeSeen() else { return show(nil, said: uncertain) }
        let clock = TodayText.clock(tried.minute)
        let day = "\(TodayText.dayName(tried.day)), \(tried.day.description)"
        let said: String
        switch attempt {
        case .written: said = "Önceki deneme doğrulandı: \(day) için kalkış \(clock) kayıtlı."
        case .writtenThenChanged(let later):
            said = "Önceki deneme yazılmıştı (\(day), \(clock)); o günün kaydı sonra değişti, şu an: \(later.map(TodayText.clock) ?? "yok")."
        case .notWritten: said = "Önceki deneme (\(day), \(clock)) yazılmamış."
        case .unverified:
            said = "Önceki denemenin (\(day), \(clock)) yazılıp yazılmadığı artık doğrulanamıyor; geçerli olan yukarıdaki güncel kayıttır."
        }
        pending = nil
        uncertain = nil
        kept = said
        show(now, said: said + (now.day == tried.day ? "" : " Gün değişti; yukarıdaki bugünün kaydıdır."))
    }






    private func show(_ now: WakeSeen?, said: String?) {
        guard let now else {
            seen = nil
            mustRecheck = true
            result = [said, "Kayıt şu an okunamıyor; okunmadan yeni kayıt yapılmaz."].compactMap { $0 }.joined(separator: " ")
            return
        }
        let minute = (now.woke ?? model.nowMinute) % (24 * 60)
        guard let clock = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) else {

            seen = nil
            mustRecheck = true
            result = [said, "Kayıtlı saat gösterilemedi; yeni kayıt yapılmaz."].compactMap { $0 }.joined(separator: " ")
            return
        }
        seen = now
        picked = clock
        mustRecheck = false
        result = said
    }

    private func save() {
        guard let seen, !mustRecheck else { return }
        kept = nil
        let minute = model.minute(of: picked)
        let clock = TodayText.clock(minute)
        switch model.wakeEntry(minute, seen: seen) {
        case nil:

            mustRecheck = true
            result = "Kayıt okunamadı; bu dokunuşla kalkış saati yazılmadı."
        case .changed(let now):
            show(now, said: "Sayfa açıkken gün ya da kayıt değişti; bu dokunuşla hiçbir şey yazılmadı. Güncel durum yukarıda, istersen saati yeniden seçip kaydet.")
        case .same:
            result = "Kalkış saatin zaten \(clock) olarak kayıtlı."
        case .invalidClock:
            result = "Bu saat henüz gelmedi ya da bugüne ait değil; kalkış saati yazılmadı."
        case .ready(let shown):
            switch model.confirmWake(shown) {
            case .outcome(.saved(let receipt)):
                kept = "Kalkış \(TodayText.clock(receipt.savedMinute)) kaydedildi (\(TodayText.dayName(receipt.day)))."
                show(model.wakeSeen(), said: kept)
            case .outcome(.alreadyRecorded):
                show(model.wakeSeen(), said: "Kalkış saatin \(clock) olarak kayıtlı.")
            case .outcome(.stale):
                show(model.wakeSeen(), said: "Kayıt bu arada değişti; bu dokunuşla kalkış saati yazılmadı.")
            case .outcome(.dayChanged):
                show(model.wakeSeen(), said: "Gün değişti; bu dokunuşla kalkış saati yazılmadı.")
            case .outcome(.invalidClock): result = "Bu saat şu an için geçerli değil; kalkış saati yazılmadı."
            case .notWritten: result = "Kaydedilemedi; kalkış saati yazılmadı."
            case .writtenThenChanged:
                kept = "Kalkış \(clock) yazıldı, sonra kayıt yeniden değişti."
                show(model.wakeSeen(), said: kept)
            case .unknown:
                pending = shown
                pendingSeen = seen.operations
                uncertain = "Son kaydetme denemesinin (\(TodayText.dayName(shown.day)), \(clock)) sonucu doğrulanamadı: yazılmış da olabilir, yazılmamış da."
                mustRecheck = true
                result = uncertain
            }
        }
    }
}
