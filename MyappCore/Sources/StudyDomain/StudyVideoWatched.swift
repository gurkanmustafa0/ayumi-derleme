import Foundation
import SharedKernel





extension PilotFillStage.Topic {



    public struct Marks: Codable, Equatable, Sendable {
        public internal(set) var records: [UUID]
        public internal(set) var gone: [Gone]
        public struct Gone: Codable, Equatable, Sendable {
            public let minutes: Int
            public let mark: PilotFillStage.Video.Watched
        }
    }


    mutating func replaceVideos(_ new: [PilotFillStage.Video]) {
        let kept = Set(new.map(\.id))

        let gone = videos.filter { $0.watched != nil && !kept.contains($0.id) }
        marks?.gone += gone.compactMap { v in v.watched.map { .init(minutes: v.minutes, mark: $0) } }
        videos = new
    }

    var usesMarks: Bool { marks?.gone.isEmpty == false || videos.contains { $0.watched != nil } }
}

extension PilotFillStage.Video {


    func isAlone(in all: [PilotFillStage.Video]) -> Bool {
        let name = title.map(StudyBookDelivery.key)
        return !all.contains { $0.id != id && $0.minutes == minutes && $0.title.map(StudyBookDelivery.key) == name && $0.watched != watched }
    }
}

extension StudyFillProgress {




    static func markedLeft(_ t: PilotFillStage.Topic, records: [StudyWorkRecord]) -> Int? {
        guard let marks = t.marks, t.usesMarks, !t.videos.isEmpty else { return nil }
        let order = Dictionary(marks.records.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        var pool = records.map { (at: order[$0.id.rawValue], day: $0.day, minutes: videoMinutes($0)) }
        var typed = Double(max(0, t.watchedBefore ?? 0))
        let marked = marks.gone.map { ($0.minutes, $0.mark) } + t.videos.compactMap { v in v.watched.map { (v.minutes, $0) } }
        for (length, mark) in marked.enumerated().sorted(by: { ($0.element.1.seen, $0.offset) < ($1.element.1.seen, $1.offset) }).map(\.element) {
            var room = Double(length)
            let day = try? mark.day.value()
            func take(_ minutes: inout Double) { let m = min(room, minutes); room -= m; minutes -= m }
            take(&typed)
            for i in pool.indices {

                if let at = pool[i].at { guard at < mark.seen else { continue } }
                else { guard let day, pool[i].day < day else { continue } }
                take(&pool[i].minutes)
            }
        }
        let open = t.videos.reduce(0) { $0 + ($1.watched == nil ? $1.minutes : 0) }
        return max(0, open - whole(pool.reduce(typed) { $0 + $1.minutes }))
    }
}

extension PilotStudyWorkspace {
    public mutating func setVideoWatched(_ watched: Bool, video id: UUID, chapter: UUID, on day: LocalDay) throws {
        guard let source = journal.catalog.topics.first(where: { $0.id == chapter })?.sourceID,
              let entry = fillStage?.topic(chapter), let at = entry.videos.firstIndex(where: { $0.id == id }) else {
            throw PilotFillStage.Problem.invalidValue
        }
        guard (entry.videos[at].watched != nil) != watched else { return }
        let catalog = journal.catalog
        let records = watched ? try journal.projection().records.filter { r in
            r.sourceID.rawValue == source && StudyFillProgress.videoMinutes(r) > 0
                && r.topicID.map { StudyFillProgress.chapter(of: $0.rawValue, in: catalog) == chapter } ?? false
        }.map(\.id.rawValue) : []
        try editFill {
            $0.updatingTopic(chapter) { t in
                if watched {
                    var marks = t.marks ?? .init(records: [], gone: [])
                    let known = Set(marks.records)
                    marks.records += records.filter { !known.contains($0) }
                    t.marks = marks
                    t.videos[at].watched = .init(day: PilotStudyDay(day), seen: marks.records.count)
                } else {
                    t.videos[at].watched = nil
                    if !t.usesMarks { t.marks = nil }
                }
            }
        }
    }


    public mutating func replaceVideos(_ videos: [PilotFillStage.Video], chapter: UUID) throws {
        try editFill { $0.updatingTopic(chapter) { $0.replaceVideos(videos) } }
    }
}
