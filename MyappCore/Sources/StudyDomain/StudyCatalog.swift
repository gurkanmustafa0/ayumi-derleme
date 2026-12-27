import Foundation
import SharedKernel

public enum StudyCourseGroup: String, Codable, Sendable { case basic, clinical }


public struct StudySourceDraft: Codable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let course: String
    public let group: StudyCourseGroup
    public let pageCount: Int?
    public init(id: UUID, title: String, course: String, group: StudyCourseGroup, pageCount: Int? = nil) {
        self.id = id; self.title = title; self.course = course; self.group = group; self.pageCount = pageCount
    }
    public var recordID: RecordID { RecordID(id) }
}

public struct StudyTopicDraft: Codable, Equatable, Sendable {
    public let id: UUID
    public let sourceID: UUID
    public let parentID: UUID?
    public let title: String
    public let firstPage: Int?
    public let lastPage: Int?
    public init(id: UUID, sourceID: UUID, parentID: UUID? = nil, title: String,
                firstPage: Int? = nil, lastPage: Int? = nil) {
        self.id = id; self.sourceID = sourceID; self.parentID = parentID; self.title = title
        self.firstPage = firstPage; self.lastPage = lastPage
    }
    public var recordID: RecordID { RecordID(id) }
}

public enum StudyCatalogError: Error, Equatable, Sendable {
    case duplicateID(UUID), emptyTitle(UUID), invalidPages(UUID), unknownSource(UUID)
    case invalidParent(UUID), cycle(UUID), outsideSource(UUID)
}



public struct StudyPageOverlap: Equatable, Sendable {
    public let firstID: UUID
    public let secondID: UUID
}



public struct StudyCatalog: Codable, Equatable, Sendable {
    public let sources: [StudySourceDraft]
    public let topics: [StudyTopicDraft]

    public init(sources: [StudySourceDraft] = [], topics: [StudyTopicDraft] = []) throws {
        var ids = Set<UUID>()
        var sourceMap: [UUID: StudySourceDraft] = [:]
        for s in sources {
            guard ids.insert(s.id).inserted else { throw StudyCatalogError.duplicateID(s.id) }
            guard !s.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !s.course.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw StudyCatalogError.emptyTitle(s.id)
            }
            if let count = s.pageCount, count <= 0 { throw StudyCatalogError.invalidPages(s.id) }
            sourceMap[s.id] = s
        }
        var topicMap: [UUID: StudyTopicDraft] = [:]
        for t in topics {
            guard ids.insert(t.id).inserted else { throw StudyCatalogError.duplicateID(t.id) }
            guard !t.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw StudyCatalogError.emptyTitle(t.id)
            }
            guard let source = sourceMap[t.sourceID] else { throw StudyCatalogError.unknownSource(t.id) }
            switch (t.firstPage, t.lastPage) {
            case (nil, nil): break
            case let (first?, last?) where first > 0 && last >= first:
                if let count = source.pageCount, last > count { throw StudyCatalogError.outsideSource(t.id) }
            default: throw StudyCatalogError.invalidPages(t.id)
            }
            topicMap[t.id] = t
        }
        for t in topics {
            var seen: Set<UUID> = [t.id]
            var parent = t.parentID
            while let p = parent {
                guard seen.insert(p).inserted else { throw StudyCatalogError.cycle(t.id) }
                guard let ancestor = topicMap[p], ancestor.sourceID == t.sourceID else {
                    throw StudyCatalogError.invalidParent(t.id)
                }
                parent = ancestor.parentID
            }
        }
        self.sources = sources; self.topics = topics
    }

    private enum CodingKeys: String, CodingKey { case sources, topics }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(sources: c.decode([StudySourceDraft].self, forKey: .sources),
                      topics: c.decode([StudyTopicDraft].self, forKey: .topics))
    }

    public func children(sourceID: UUID, parentID: UUID? = nil) -> [StudyTopicDraft] {
        topics.filter { $0.sourceID == sourceID && $0.parentID == parentID }
    }

    public var siblingOverlaps: [StudyPageOverlap] {
        var result: [StudyPageOverlap] = []
        for (i, lhs) in topics.enumerated() {
            guard let first = lhs.firstPage, let last = lhs.lastPage else { continue }
            for rhs in topics.dropFirst(i + 1) where
                rhs.sourceID == lhs.sourceID && rhs.parentID == lhs.parentID {
                guard let rFirst = rhs.firstPage, let rLast = rhs.lastPage else { continue }
                if first <= rLast && rFirst <= last {
                    result.append(StudyPageOverlap(firstID: lhs.id, secondID: rhs.id))
                }
            }
        }
        return result
    }
}
