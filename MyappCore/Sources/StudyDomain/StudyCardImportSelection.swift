import Foundation




public struct StudyCardImportSelection: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case invalidReplacement(String)
        case warningNotAcknowledged
    }

    public let preview: StudyCardImport.Preview
    public private(set) var replacing: Set<String> = []
    public private(set) var warningAcknowledged = false

    public init(preview: StudyCardImport.Preview) {
        self.preview = preview
    }

    public var hasControlWarning: Bool {
        preview.metadataControlWarning || !preview.controlWarningRows.isEmpty
    }
    public var canConfirm: Bool { !hasControlWarning || warningAcknowledged }
    public var insertionCount: Int { preview.newCards.count }
    public var replacementCount: Int { replacing.count }
    public var keptConflictCount: Int { preview.conflicts.count - replacing.count }

    public mutating func setReplacement(_ id: String, selected: Bool) throws {
        guard preview.conflicts.contains(where: { $0.incoming.id == id }) else {
            throw Failure.invalidReplacement(id)
        }
        if selected { replacing.insert(id) } else { replacing.remove(id) }
    }

    public mutating func acknowledgeWarning(_ acknowledged: Bool) {
        warningAcknowledged = acknowledged && hasControlWarning
    }



    public func confirmedReplacements() throws -> Set<String> {
        guard canConfirm else { throw Failure.warningNotAcknowledged }
        return replacing
    }




    public static func displayText(_ value: String) -> String {
        var result = ""
        for scalar in value.unicodeScalars {
            let category = scalar.properties.generalCategory
            if scalar.value != 10 && scalar.value != 13 && scalar.value != 9 &&
                (category == .control || category == .format) {
                result += "[U+" + String(scalar.value, radix: 16, uppercase: true) + "]"
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
