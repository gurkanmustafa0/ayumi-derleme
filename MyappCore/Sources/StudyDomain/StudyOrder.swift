import Foundation
import SharedKernel








extension PilotStudyWorkspace {

    public func isQuestionBook(_ source: UUID) -> Bool { fillStage?.kind(source) == .questions }











    public var studyOrder: [UUID] {
        (bookPlan?.order ?? fillStage?.order ?? []).filter { id in
            !isQuestionBook(id) && journal.catalog.sources.contains { $0.id == id }
        }
    }






    public var questionBookLeadingThePlan: UUID? {
        guard let plan = bookPlan,
              let head = plan.order.first(where: { plan.finishedDay($0) == nil }),
              isQuestionBook(head), journal.catalog.sources.contains(where: { $0.id == head }) else { return nil }
        return head
    }

    public var studyPlan: PilotBookPlan? {
        bookPlan.map { plan in plan.replacingOrder(plan.order.filter { !isQuestionBook($0) }) }
    }






    public mutating func addBook(_ book: StudySourceDraft, questionBook: Bool) throws {
        var next = self
        let before = journal.catalog
        let catalog = try StudyCatalog(sources: before.sources + [book], topics: before.topics)
        if questionBook {
            try next.updateCatalog(catalog, fillStage: (fillStage ?? PilotFillStage()).updatingBook(book.id) { $0.kind = .questions })
        } else {
            try next.updateCatalog(catalog)


            let othersWaiting = bookPlan == nil && studyOrder.isEmpty && before.sources.contains { !isQuestionBook($0.id) }
            if !othersWaiting {
                let plan = next.bookPlan ?? PilotBookPlan(order: studyOrder)
                try next.setBookPlan(plan.replacingOrder(plan.order + [book.id]))
            }
        }
        self = next
    }




    public mutating func setBookKind(_ source: UUID, questions: Bool) throws {
        guard isQuestionBook(source) != questions else { return }
        var next = self
        try next.editFill { $0.updatingBook(source) { $0.kind = questions ? .questions : nil } }
        if !questions, let plan = next.bookPlan, !plan.order.contains(source) {
            try next.setBookPlan(plan.replacingOrder(plan.order + [source]))
        }
        self = next
    }



    public mutating func setStudyOrder(_ order: [UUID]) throws {
        guard !order.contains(where: isQuestionBook) else { throw PilotBookPlan.Problem.questionBook }
        let plan = bookPlan ?? PilotBookPlan(order: [])
        let kept = plan.order.filter { isQuestionBook($0) && !order.contains($0) }
        try setBookPlan(plan.replacingOrder(order + kept))
    }
}
