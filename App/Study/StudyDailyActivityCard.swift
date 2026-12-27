import Foundation
import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif


struct StudyDailyActivityCard: View {
    let workspace: PilotStudyWorkspace?
    var openStudy: (() -> Void)? = nil

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 14) {
                Label("Bugünkü TUS", systemImage: "books.vertical")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
                if let workspace,
                   let day = try? LocalDay(planningDayContaining: context.date, in: .current),
                   let activity = try? StudyDailyActivity.read(from: workspace, on: day) {
                    summary(activity)
                } else {
                    Label("TUS kayıtları doğrulanamadı.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                if let openStudy {
                    Button(action: openStudy) {
                        Label("TUS'a git", systemImage: "arrow.right")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius))
        }
    }

    @ViewBuilder private func summary(_ activity: StudyDailyActivity) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) { stats(activity) }
            VStack(alignment: .leading, spacing: 12) { stats(activity) }
        }
        if activity.savedRecordCount == 0 {
            Text("Bu gün için henüz çalışma kaydı yok.")
                .font(.subheadline).foregroundStyle(Theme.muted)
        } else if activity.timedRecordCount < activity.savedRecordCount {
            Text("Süresi girilmemiş kayıtlar toplama katılmaz.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        if activity.unsavedFinishedCount > 0 {
            Label("Bitirilen \(activity.unsavedFinishedCount) oturum kaydedilmeyi bekliyor.", systemImage: "clock.badge.exclamationmark")
                .font(.subheadline).foregroundStyle(Theme.muted)
        }
        if activity.openTimerCount > 0 {
            Label("Açık oturum henüz kayıtlı süreye dahil değil.", systemImage: "timer")
                .font(.subheadline).foregroundStyle(Theme.muted)
        }
        if activity.confirmationNeededCount > 0 {
            Label("Belirsiz süre için onay gerekiyor.", systemImage: "exclamationmark.circle")
                .font(.subheadline).foregroundStyle(Theme.muted)
        }
        if activity.reviewsDueToday > 0 || activity.overdueReviews > 0 {
            Divider()
            Label("\(activity.reviewsDueToday) bugün · \(activity.overdueReviews) geciken tekrar", systemImage: "arrow.clockwise")
                .font(.subheadline)
        }

        if activity.heldReviews > 0 {
            Text("\(activity.heldReviews) kitap tekrarı doldurma bitince başlar.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
        if activity.reviewsNeedingAttention > 0 {
            Text("Bazı tekrar kayıtları karar bekliyor.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder private func stats(_ activity: StudyDailyActivity) -> some View {
        stat(activity.savedSeconds.map(duration) ?? (activity.savedRecordCount == 0 ? "Kayıt yok" : "Süre kaydı yok"), title: "Kayıtlı süre")
        stat(String(activity.savedRecordCount), title: "Çalışma kaydı")
    }

    private func stat(_ value: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0, seconds <= StudyTimeReading.maximumSecondsPerDay else { return "Doğrulanamadı" }
        let value = Int(seconds)
        if value < 60 { return "\(value) sn" }
        let hours = value / 3600, minutes = (value / 60) % 60
        return hours == 0 ? "\(minutes) dk" : "\(hours) sa \(minutes) dk"
    }
}
