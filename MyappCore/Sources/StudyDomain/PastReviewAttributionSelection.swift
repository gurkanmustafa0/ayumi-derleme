import Foundation
import SharedKernel



public struct PastReviewAttributionSelection: Codable, Equatable, Sendable {
    public let source: PilotStudyRecord
    public let review: PilotReviewApproval

    public var stamp: String? { PilotStudyWorkspace.coachFingerprint(self).map { "past-review|" + $0 } }
}

extension PilotStudyWorkspace {



    public func coachPastReviewSelection(book: String, target: StudyCoachEdit.ReviewTarget, on day: LocalDay,
                                         originalMinutes: Int?, movedMinutes: Int) throws -> PastReviewAttributionSelection {
        guard ChatStudyTime.minutes.contains(movedMinutes) else { throw StudyCoachRefusal("Aktarılacak süre 1–720 dakika olmalı.") }
        if let originalMinutes, !ChatStudyTime.minutes.contains(originalMinutes) || originalMinutes < movedMinutes {
            throw StudyCoachRefusal("Kaynak süre 1–720 dakika ve aktarılacak süreden az olmamalı.")
        }
        let projection = try journal.projection()
        let found = projection.records.filter {
            guard UnassignedStudy.isUnassigned($0.sourceID.rawValue), $0.day == day,
                  let seconds = $0.totalSeconds, seconds > 0 else { return false }
            return originalMinutes.map { seconds == TimeInterval($0 * 60) } ?? true
        }
        guard let old = found.first, found.count == 1 else {
            throw StudyCoachRefusal(found.isEmpty ? "Bu tarihte eşleşen atanmamış süre yok; hiçbir kayıt değiştirilmedi."
                                                    : "Bu tarihte birden fazla atanmamış süre var; hangi kaydı kastettiğini belirle.")
        }
        guard journal.sessionOfRecord(old.id.rawValue) == nil, projection.coordinator.sessions[old.id] == nil else {
            throw StudyCoachRefusal("Bu süre sayaçla ölçülmüş. Ölçülen süreyi parçalayıp değiştirmedim; TUS kaydında elle kontrol et.")
        }
        guard old.topicID == nil, old.pages == nil, old.questions == nil, old.recall == nil,
              old.secondsByPhase.count == 1, let seconds = old.totalSeconds, seconds.isFinite,
              seconds.truncatingRemainder(dividingBy: 60) == 0, seconds <= 720 * 60 else {
            throw StudyCoachRefusal("Seçilen süre basit, elle girilmiş atanmamış kayıt değil; değiştirilmedi.")
        }
        guard seconds >= TimeInterval(movedMinutes * 60) else {
            throw StudyCoachRefusal("Aktarılacak süre seçilen kayıttaki süreden fazla; hiçbir kayıt değiştirilmedi.")
        }
        let source = try StudyCoachEdit.book(book, in: journal.catalog)
        let subject = try reviewSubject(source, target)
        let current = try notebook()
        let matching = current.scheduled.filter { $0.subject == subject }
        guard let review = matching.first, matching.count == 1,
              let due = try? review.due.value(), due <= day else {
            throw StudyCoachRefusal("Bu konu veya sayfa aralığının o tarihte açık, günü gelmiş tek tekrarı bulunamadı.")
        }
        guard !current.completed.contains(where: { item in
            item.approval.subject == subject && ((try? item.evidence.day.value()).map { $0 >= day } ?? true)
        }) else {
            throw StudyCoachRefusal("Bu konunun aynı gün veya sonrasında tamamlanmış tekrarı var; geçmiş kayıt değiştirilmedi.")
        }
        return .init(source: PilotStudyRecord(old), review: review)
    }




    @discardableResult
    public mutating func coachAttributePastReview(book: String, target: StudyCoachEdit.ReviewTarget, on day: LocalDay,
                                                  originalMinutes: Int?, movedMinutes: Int, recall: RecallRating?,
                                                  expectedStamp: String, operation: UUID,
                                                  planReview: ReviewPlanner) throws -> PastReviewAttributionReceipt {
        let selected = try coachPastReviewSelection(book: book, target: target, on: day,
                                                     originalMinutes: originalMinutes, movedMinutes: movedMinutes)
        guard selected.stamp == expectedStamp else {
            throw StudyCoachRefusal("Süre veya tekrar karttan sonra değişti; hiçbir kayıt değiştirilmedi.")
        }


        var candidate = self
        _ = try candidate.attributePastReview(from: selected.source, to: selected.review,
                                               minutes: movedMinutes, recall: recall, operation: operation, planReview: planReview)
        guard let receipt = candidate.pastReviewAttributionReceipt(operation: operation, expectedSource: selected.source,
                                                                   expectedReview: selected.review, minutes: movedMinutes, recall: recall),
              receipt.currentRecordsMatch else {
            throw StudyCoachRefusal("Aktarımın kayıt makbuzu doğrulanamadı; hiçbir yeni kayıt yazılmadı.")
        }
        self = candidate
        return receipt
    }
}
