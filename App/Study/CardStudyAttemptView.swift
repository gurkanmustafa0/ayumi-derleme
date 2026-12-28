import Foundation
import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif






@MainActor
struct TUSCardStudyScreen: View {
    let workspace: PilotStudyWorkspace
    let commit: @MainActor (_ change: (inout PilotStudyWorkspace) throws -> Void) -> Bool


    struct Free: Equatable { let deck: UUID?; let topic: UUID? }
    var free: Free? = nil

    @State private var round: [UUID]?



    var onAttemptOpen: @MainActor (Bool) -> Void = { _ in }



    @State private var attempt: CardStudyAttempt?

    @State private var answered: [CardReviewEvent] = []

    @State private var pinned: UUID?
    @State private var message: String?
    @State private var clockTick = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let _ = clockTick
        if let today = TUSCards.today(), let schedule = try? workspace.cardSchedule(on: today) {
            content(today: today, schedule: schedule)
        } else {
            Section {
                Label("Kartlar okunamadı. Hiçbir şey değiştirilmedi.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.warning)
            }
        }
    }

    @ViewBuilder
    private func content(today: LocalDay, schedule: CardSchedule) -> some View {
        let queue = queue(schedule)
        let done = free == nil ? schedule.answeredToday : answered.count
        let total = done + queue.count
        let current = currentCard(queue)
        Section {
            HStack(spacing: 12) {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                Text(String(done) + " / " + String(total))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .accessibilityLabel(String(total) + " karttan " + String(done) + " tanesi bitti")
            }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { clockTick += 1 } }
        .onAppear { if let free, round == nil { round = schedule.free(workspace.cards(inDeck: free.deck, topic: free.topic)) } }
        .alert("Kartlar", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("Tamam", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }

        if let card = current {
            Section {
                CardStudyAttemptView(front: shownFront(card), answer: attempt?.cardID == card.id ? attempt?.revealedAnswer : nil,
                                     isNew: schedule.states[card.id] == .new,
                                     pending: attempt?.cardID == card.id && attempt?.assessment != nil,
                                     reveal: { reveal(card.id) },
                                     onAnswer: { give($0, today: today) },
                                     retry: { retry(today: today) })
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            .onAppear { onAttemptOpen(attempt != nil) }
            .onChange(of: attempt != nil) { _, open in onAttemptOpen(open) }
            .onDisappear { onAttemptOpen(false) }
        } else {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label(free == nil ? "Bugünkü kartlar bitti." : "Bu tur bitti.", systemImage: "checkmark.seal.fill")
                        .font(.title3.weight(.semibold)).foregroundStyle(Theme.completed)
                    if let free {
                        Button("Baştan çalış") { answered = []; round = schedule.free(workspace.cards(inDeck: free.deck, topic: free.topic)) }
                            .buttonStyle(ThemePrimaryButtonStyle())
                    } else {
                        Text(TUSCards.tomorrowText(workspace, today: today))
                            .font(.subheadline).foregroundStyle(Theme.muted)
                    }
                }
                .padding(.vertical, 6)
            }
        }

        if let last = answered.last {
            Section {
                Button { undo(last) } label: {
                    Label("Geri al (son cevap: " + (last.answer == .known ? "Bildim" : "Bilmedim") + ")",
                          systemImage: "arrow.uturn.backward")
                }
            }
        }
    }



    private func queue(_ schedule: CardSchedule) -> [UUID] {
        guard let free else { return schedule.queue }
        let done = Set(answered.map(\.cardID))
        return (round ?? schedule.free(workspace.cards(inDeck: free.deck, topic: free.topic))).filter { !done.contains($0) && schedule.states[$0] != nil }
    }



    private func currentCard(_ queue: [UUID]) -> StudyCard? {
        let store = workspace.cardStore
        let ids = Set(queue)
        for candidate in [pinned, attempt?.cardID] {
            if let id = candidate, ids.contains(id), let card = store.cards.first(where: { $0.id == id }) { return card }
        }
        guard let first = queue.first else { return nil }
        return store.cards.first { $0.id == first }
    }

    private func shownFront(_ card: StudyCard) -> String {
        if let attempt, attempt.cardID == card.id { return attempt.front }
        return card.front
    }

    private func reveal(_ id: UUID) {
        do {
            var next = try CardStudyAttempt(cardID: id, store: workspace.cardStore, catalog: workspace.journal.catalog)
            next.revealAnswer()
            attempt = next
        } catch {
            message = "Bu kart artık çalışılamıyor (arşivlenmiş ya da silinmiş olabilir)."
        }
    }

    private func give(_ answer: CardAnswer, today: LocalDay) {
        guard var current = attempt, current.assessment == nil else { return }
        do {
            try current.rate(answer, at: Date())
        } catch {
            return
        }
        attempt = current
        save(current)
    }


    private func retry(today: LocalDay) {
        guard let current = attempt, current.assessment != nil else { return }
        save(current)
    }

    private func save(_ current: CardStudyAttempt) {
        do {
            let assessment = try current.validateForWrite(current: workspace.cardStore, catalog: workspace.journal.catalog)

            guard let day = TUSCards.today(assessment.ratedAt) else { return }
            let event = assessment.event(on: day)
            var copy = workspace
            try copy.recordCardReview(event)
            guard commit({ _ = try $0.recordCardReview(event) }) else { return }
            answered.append(event)
            if pinned == event.cardID { pinned = nil }
            attempt = nil
        } catch {
            attempt = nil
            message = TUSCards.problemText(error)
        }
    }

    private func undo(_ last: CardReviewEvent) {
        var copy = workspace
        do {


            guard try copy.undoCardReview(last.id) else {
                answered.removeLast()
                message = "Bu cevap artık geri alınamıyor."
                return
            }
        } catch {
            answered.removeLast()
            message = "Bu cevap geri alınamadı; kart o günden sonra yeniden cevaplanmış."
            return
        }
        guard commit({ _ = try $0.undoCardReview(last.id) }) else { return }
        answered.removeLast()
        attempt = nil
        pinned = last.cardID
    }
}


@MainActor
struct CardStudyAttemptView: View {
    let front: String

    let answer: String?
    var isNew = false

    var pending = false
    let reveal: @MainActor () -> Void
    let answerTapped: @MainActor (CardAnswer) -> Void
    let retry: @MainActor () -> Void

    init(front: String, answer: String?, isNew: Bool = false, pending: Bool = false,
         reveal: @escaping @MainActor () -> Void, onAnswer answerTapped: @escaping @MainActor (CardAnswer) -> Void,
         retry: @escaping @MainActor () -> Void) {
        self.front = front
        self.answer = answer
        self.isNew = isNew
        self.pending = pending
        self.reveal = reveal
        self.answerTapped = answerTapped
        self.retry = retry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Soru").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                    if isNew {
                        Text("Yeni").font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Theme.accent.opacity(0.15), in: Capsule())
                            .foregroundStyle(Theme.accent)
                    }
                }
                Text(verbatim: front)
                    .font(.title3.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let answer {
                    Divider()
                    Text("Cevap").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                    Text(verbatim: answer)
                        .font(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))

            if answer == nil {
                Button { reveal() } label: {
                    Text("Cevabı göster").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(ThemePrimaryButtonStyle())
            } else if pending {
                Text("Cevap kaydedilemedi.").font(.subheadline).foregroundStyle(Theme.warning)
                Button { retry() } label: {
                    Text("Tekrar kaydet").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(ThemePrimaryButtonStyle())
            } else {
                HStack(spacing: 12) {
                    Button { answerTapped(.unknown) } label: {
                        Label("Bilmedim", systemImage: "xmark").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 64)
                    }
                    .buttonStyle(ThemePrimaryButtonStyle(fill: Theme.bad, ink: Theme.onBad))
                    .accessibilityHint("Kart yarın yeniden gelir.")
                    Button { answerTapped(.known) } label: {
                        Label("Bildim", systemImage: "checkmark").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 64)
                    }
                    .buttonStyle(ThemePrimaryButtonStyle(fill: Theme.completed, ink: Theme.onCompleted))
                    .accessibilityHint("Kart daha sonra yeniden gelir.")
                }
            }
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
    }
}
