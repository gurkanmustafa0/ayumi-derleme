import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif








struct HabitsPage: View {
    @Bindable var model: TodayScreenModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if model.habitsToday.isEmpty && model.flexHabitsToday.isEmpty {
                        ContentUnavailableView("Bugün alışkanlık yok", systemImage: "checkmark.seal",
                                               description: Text("Bugün › ••• › Bugünün işleri'nde her gün tekrar eden bir işi alışkanlık yapabilirsin."))
                    } else { HabitsCard(model: model) }
                }
                .padding(16).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Alışkanlıklar").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Tamam") { dismiss() } } }
        }
        .tint(Theme.accent)
    }
}


@MainActor
struct HabitsCard: View {
    @Bindable var model: TodayScreenModel

    var body: some View {
        let habits = model.habitsToday
        let flexible = model.flexHabitsToday
        if !habits.isEmpty || !flexible.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                header
                if model.isBadDay {
                    Text("Kötü gün: bugün alt sınırlar yeter. Küçük de olsa yap, zincir kopmasın.")
                        .font(.subheadline).foregroundStyle(Theme.warning)
                }
                VStack(spacing: 0) {
                    ForEach(Array(habits.enumerated()), id: \.element.id) { index, habit in
                        if index > 0 { Divider().padding(.leading, 52) }
                        row(habit)
                    }
                }
                if !flexible.isEmpty {
                    if !habits.isEmpty { Divider() }
                    Text("Haftalık, günü serbest").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                    ForEach(flexible) { FlexibleHabitRow(model: model, habit: $0) }
                }
                if !habits.isEmpty && !model.hasMinimums && !model.isBadDay {
                    Text("Kötü gün düğmesi için bir alışkanlığa alt sınır ekle: Bugün › ••• › Bugünün işleri.")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay {
                if model.isBadDay {
                    RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                        .strokeBorder(Theme.warning.opacity(0.4), lineWidth: 1)
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Label("Alışkanlıklar", systemImage: "checkmark.seal").font(.headline)
            Spacer()
            if model.hasMinimums || model.isBadDay {
                Button { model.toggleBadDay() } label: {
                    Label(model.isBadDay ? "Normal güne dön" : "Kötü gün",
                          systemImage: model.isBadDay ? "sun.max" : "cloud.rain")
                }
                .buttonStyle(.bordered)
                .tint(model.isBadDay ? Theme.accent : Theme.warning)
                .accessibilityHint(model.isBadDay ? "Bugünün işleri tam hâline döner"
                                                  : "Bugün yalnız alt sınırlar listeye girer")
            }
        }
    }

    private func row(_ habit: CoachPilotState.HabitDay) -> some View {
        let canUndo = habit.done
        return HStack(alignment: .top, spacing: 8) {
            Button {
                if habit.done { model.undoHabitDone(habit.id) } else { model.markHabitDone(habit.id) }
            } label: {
                Image(systemName: habit.done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(habit.done ? Theme.completed : Color.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(habit.done ? "\(habit.item.task.title): yaptım" : "\(habit.item.task.title): yaptım olarak işaretle")
            .accessibilityHint(canUndo ? "Dokununca geri alınır; bugün kayıttan yeniden işaretlenmez" : "")
            HabitRowText(habit: habit)


                .contextMenu {
                    ForEach([5, 10, 15, 20, 30], id: \.self) { m in
                        Button("\(m) dk yaptım (ayrı giriş)") { model.logHabit(habit.id, minutes: m) }
                    }
                    if let last = habit.logs.last {
                        Button("Son girişi geri al (\(last.minutes) dk)", role: .destructive) { model.removeHabitLog(last.id) }
                    }
                }
            Spacer(minLength: 4)
            Text(HabitText.week(habit.week))
                .font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(Theme.accent)
                .padding(.top, 12)
        }
        .padding(.vertical, 4)
    }
}




@MainActor
private struct FlexibleHabitRow: View {
    @Bindable var model: TodayScreenModel
    let habit: CoachPilotState.HabitDay

    private var choices: [Int] {
        Array(Set([5, 10, 15, 20, 30, 45, 60, habit.item.task.minutes])).sorted()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(habit.item.task.title).font(.body.weight(.medium))
                    Text("\(DailyRoutine.repeatText(habit.item)) · \(habit.item.task.minutes) dk")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 4)
                Text(HabitText.week(habit.week, flexible: true))
                    .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.accent)
            }
            HStack(spacing: 10) {
                Menu {
                    ForEach(choices, id: \.self) { m in
                        Button("\(m) dk yaptım") { model.logHabit(habit.id, minutes: m) }
                    }
                } label: { Label("Yaptım", systemImage: "plus.circle") }
                .buttonStyle(.bordered)
                .accessibilityLabel("\(habit.item.task.title): yaptığın süreyi gir")
                if let last = habit.logs.last {
                    Text("Bugün: " + habit.logs.map { "\($0.minutes) dk" }.joined(separator: " + "))
                        .font(.caption).foregroundStyle(Theme.muted)
                    Button("Geri al") { model.removeHabitLog(last.id) }
                        .font(.caption)
                        .accessibilityLabel("\(habit.item.task.title): son \(last.minutes) dakikalık girişi geri al")
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct HabitRowText: View {
    let habit: CoachPilotState.HabitDay

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let anchor = habit.anchor {
                Text("\(anchor) →").font(.caption).foregroundStyle(Theme.muted)
            }
            Text(habit.item.task.title)
                .font(.body.weight(.medium))
                .strikethrough(habit.done)
                .foregroundStyle(habit.done ? Color.secondary : Color.primary)
            if habit.onMinimum, let minimum = habit.item.habit?.minimum {
                Text("Alt sınır: \(minimum)").font(.caption).foregroundStyle(Theme.warning)
            }
            if let identity = habit.item.habit?.identity {
                Text(identity).font(.caption).italic().foregroundStyle(Theme.muted)
            }
            if habit.missedYesterday && !habit.done {
                Text(HabitText.missedYesterday(habit.item.habit))
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.warning)
            }
        }
        .padding(.top, 10)
    }
}


struct HabitLineField: View {
    let title: String
    let prompt: String
    @Binding var text: String

    var body: some View {
        TextField(title, text: $text, prompt: Text(prompt))
            .submitLabel(.done)
    }
}



@MainActor
struct HabitEditView: View {
    @Bindable var model: TodayScreenModel
    let itemID: UUID
    @Environment(\.dismiss) private var dismiss

    private enum Anchor: Hashable {
        case unlinked, item(UUID), text
    }

    @State private var identity = ""
    @State private var minimum = ""
    @State private var minimumMinutes = 2
    @State private var anchor: Anchor = .unlinked
    @State private var anchorText = ""
    @State private var prep = ""
    @State private var loaded = false

    private var item: DailyRoutine.Item? { model.routine.items.first { $0.id == itemID } }

    private var others: [DailyRoutine.Item] { model.routine.items.filter { $0.id != itemID } }

    var body: some View {
        Form { Group {
            if let item {
                Section {
                    Text(item.task.title).font(.headline)
                    Text(TodayText.duration(item.task.minutes) + " · " + DailyRoutine.repeatText(item))
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
                identitySection
                minimumSection
                anchorSection
                Section {
                    HabitLineField(title: "Hazırlık", prompt: "Örn. Bagetler setin üstünde", text: $prep)
                } header: {
                    Text("Hazırlık")
                } footer: {
                    Text("Bir gece önceden hazırlayacağın şey; başlamayı kolaylaştırır.")
                }
                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.warning) }
                }
            } else {
                Text("Bu iş artık listede yok.").foregroundStyle(Theme.muted)
            }
        }.listRowBackground(Theme.card) }
        .themedList()
        .navigationTitle("Alışkanlık")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Kaydet") { save() }
                    .fontWeight(.semibold)
                    .disabled(item == nil || model.routineVault.isLocked)
            }
        }
        .onAppear(perform: load)
    }

    private var identitySection: some View {
        Section {
            HabitLineField(title: "Kimlik", prompt: "Örn. Ben antrenmanı kaçırmayan biriyim", text: $identity)
        } header: {
            Text("Kim olmak istiyorsun?")
        } footer: {
            Text("Bugün ekranında alışkanlığın altında görünür. Her “yaptım” bu kimliğe bir oy.")
        }
    }

    private var minimumSection: some View {
        Section {
            HabitLineField(title: "Alt sınır", prompt: "Örn. Bagetleri alıp 2 dk çal", text: $minimum)
            if !minimum.trimmingCharacters(in: .whitespaces).isEmpty {
                NumberField(title: "Süresi", unit: "dk", value: $minimumMinutes,
                            range: DailyRoutine.Habit.minimumMinutesRange)
            }
        } header: {
            Text("Alt sınır (iki dakika kuralı)")
        } footer: {
            Text("Kötü günde bu iş bu küçük hâline iner. Onu yapınca da yapıldı sayılır; zincir kopmaz.")
        }
    }

    private var anchorSection: some View {
        Section {
            Picker("Neyin ardından?", selection: $anchor) {
                Text("Yok").tag(Anchor.unlinked)
                ForEach(others) { other in
                    Text(other.task.title + " sonrası").tag(Anchor.item(other.id))
                }
                Text("Kendim yazayım").tag(Anchor.text)
            }
            if anchor == .text {
                HabitLineField(title: "Ne zaman?", prompt: "Örn. Kahvaltıdan sonra", text: $anchorText)
            }
        } header: {
            Text("Alışkanlık zinciri")
        } footer: {
            Text("Yeni işi var olanın arkasına bağla. Bugün ekranında bu sırayla görünür.")
        }
    }

    private func load() {
        guard !loaded, let h = item?.habit else { loaded = true; return }
        loaded = true
        identity = h.identity ?? ""
        minimum = h.minimum ?? ""
        minimumMinutes = h.minimumMinutes ?? 2
        prep = h.prep ?? ""
        if let id = h.afterItem, others.contains(where: { $0.id == id }) {
            anchor = .item(id)
        } else if let text = h.afterText {
            anchor = .text
            anchorText = text
        }
    }

    private func save() {
        var afterItem: UUID?
        var afterText: String?
        switch anchor {
        case .unlinked: break
        case .item(let id): afterItem = id
        case .text: afterText = anchorText
        }
        let hasMinimum = !minimum.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let habit = DailyRoutine.Habit(identity: identity, minimum: minimum,
                                       minimumMinutes: hasMinimum ? minimumMinutes : nil,
                                       afterItem: afterItem, afterText: afterText, prep: prep)
        if model.saveHabit(habit, for: itemID) { dismiss() }
    }
}
