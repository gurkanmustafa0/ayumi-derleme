import SwiftUI
import SharedKernel
import CoachDomain




struct AwaySheet: View {
    @Bindable var model: TodayScreenModel
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date()
    @State private var end = Date()
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    DatePicker(selection: $start, displayedComponents: .date) { Label("Başlangıç", systemImage: "airplane.departure") }
                    DatePicker(selection: $end, in: start..., displayedComponents: .date) { Label("Dönüş", systemImage: "airplane.arrival") }
                    TextField("Not (isteğe bağlı): Tatil, İzmir…", text: $note)
                    Button {
                        if model.markAway(start: start, end: end, note: note) { note = "" }
                    } label: {
                        Label("İşaretle", systemImage: "checkmark.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ThemePrimaryButtonStyle())
                } footer: {
                    Text("Bu günler boş geçmiş gün sayılmaz: “gündür yok” uyarısı, TUS hatırlatması ve alışkanlık zinciri onları atlar. Tatildeyken de her şeyi girebilirsin.")
                }
                if !model.awayList.isEmpty {
                    Section("İşaretli günler") {
                        ForEach(model.awayList) { a in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Self.span(a)).monospacedDigit()
                                    if let n = a.note { Text(n).font(.caption).foregroundStyle(Theme.muted) }
                                }
                                Spacer()
                                Button(role: .destructive) { model.unmarkAway(a.id) } label: {
                                    Image(systemName: "minus.circle.fill").foregroundStyle(Theme.warning.opacity(0.8))
                                }
                                .buttonStyle(.borderless).accessibilityLabel("İşareti kaldır")
                            }
                        }
                    }
                }
                if let message = model.message {
                    Section { Text(message).foregroundStyle(Theme.warning) }
                }
            }.listRowBackground(Theme.card) }
            .themedList()
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .navigationTitle("Tatil / şehir dışı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Tamam") { dismiss() } } }
            .onAppear { model.message = nil }
        }
    }


    static func span(_ a: CoachPilotState.AwayDays) -> String {
        a.start == a.end ? GoalsFormat.shortDay(a.start) : GoalsFormat.shortDay(a.start) + " – " + GoalsFormat.shortDay(a.end)
    }
}
