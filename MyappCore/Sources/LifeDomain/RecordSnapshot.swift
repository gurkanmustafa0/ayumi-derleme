import Foundation
import SharedKernel







struct RecordSnapshot<Item: Hashable> {
    let items: [Item]
    let conflicts: [RecordID]

    init(_ input: [Item], id: (Item) -> RecordID) {
        var first: [RecordID: Item] = [:]
        var order: [RecordID] = []
        var conflicting = Set<RecordID>()
        for item in input {
            let key = id(item)
            if let existing = first[key] {
                if existing != item { conflicting.insert(key) }
            } else {
                first[key] = item
                order.append(key)
            }
        }
        items = order.filter { !conflicting.contains($0) }.map { first[$0]! }
        conflicts = conflicting.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
    }
}
