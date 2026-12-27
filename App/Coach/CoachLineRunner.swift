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
