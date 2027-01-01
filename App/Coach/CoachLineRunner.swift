import Foundation
#if canImport(MemoryAI)
import MemoryAI
#endif


struct CoachLineRunner {

    var run: @MainActor (CoachCommand, _ card: CoachActionCard, _ item: Int) async -> String?


    var stamp: @MainActor (CoachCommand) -> String?






    var stale: @MainActor (CoachCommand, String?) -> String?

    static var unavailable: CoachLineRunner {
        CoachLineRunner(run: { _, _, _ in "Uygulama hazır değil." }, stamp: { _ in nil }, stale: { _, _ in nil })
    }
}







enum CoachBoundLine {
    @MainActor
    static func held(_ stamp: () -> String?, through refresh: () -> Void) -> Bool {
        let before = stamp()
        refresh()
        return stamp() == before
    }

    static let movedText = "Bu kayıt kart yazıldığından beri değişti, silindi ya da doğrulanamadı. Hiçbir şey yazılmadı; güncel hâline bakıp yeniden iste."
}
