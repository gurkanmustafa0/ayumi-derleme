import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif







@MainActor
enum TUSBookQueue {



    static func queue(_ text: String, workspace: PilotStudyWorkspace?, link: ClaudeLink,
                      groupOf: (String) -> StudyCourseGroup, now: Date = Date(), id: UUID = UUID()) -> String? {
        guard let workspace else { return "TUS verisi okunamadı; kitap gelen kutusuna konmadı." }
        guard let day = try? LocalDay(planningDayContaining: now, in: .current) else {
            return "Gün okunamadı; kitap gelen kutusuna konmadı."
        }
        switch StudyBookDelivery.prepareForInbox(text, workspace: workspace, today: day, groupOf: groupOf) {
        case .failure(let refusal): return refusal.message
        case .success(let ready): return link.queueLocalDelivery(book: ready.book, text: ready.text, id: id)
        }
    }
}
