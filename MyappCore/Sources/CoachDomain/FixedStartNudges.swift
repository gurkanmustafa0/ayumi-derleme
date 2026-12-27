import Foundation
import SharedKernel







public enum FixedStartNudges {


    public static let defaultsKey = "today.fixedNudge.off"


    public static let limit = 200


    public static func offIDs(_ stored: [String]?) -> Set<UUID> {
        Set((stored ?? []).compactMap(UUID.init(uuidString:)))
    }



    public static func setting(_ stored: [String]?, id: UUID, on: Bool) -> [String] {
        var ids = (stored ?? []).compactMap(UUID.init(uuidString:)).filter { $0 != id }
        if !on { ids.append(id) }
        var seen = Set<UUID>()
        ids = ids.reversed().filter { seen.insert($0).inserted }.reversed()
        return ids.suffix(limit).map(\.uuidString)
    }




    public static func due(_ blocks: [CoachPilotState.BlockRecord], nowMinute: Int, off: Set<UUID>,
                           mark: (UUID) -> CoachPilotState.FixedMark?) -> [CoachPilotState.BlockRecord] {
        blocks.filter { $0.start > nowMinute && mark($0.id) == nil && !off.contains($0.id) }
    }
}
