import Foundation
import SharedKernel





extension PilotStudyWorkspace {
    public mutating func setVideoWatched(_ watched: Bool, video id: UUID, chapter: UUID, on day: LocalDay) throws {
        guard let source = journal.catalog.topics.first(where: { $0.id == chapter })?.sourceID,
              let entry = fillStage?.topic(chapter), let at = entry.videos.firstIndex(where: { $0.id == id }) else {
            throw PilotFillStage.Problem.invalidValue
        }
        let old = entry.videos[at]
        guard (old.watched != nil) != watched else { return }
        let before = try chapterLeft(source, chapter, on: day)
        var videos = entry.videos
        videos[at].watched = nil
        var next = self
        if watched {
            let after = min(before, PilotFillStage.Topic.unwatched(videos) - old.minutes)
            let took = before - after
            let bookNote = try next.moveBookNote(source, by: -took, on: day)
            videos[at].watched = .init(day: PilotStudyDay(day), took: took, tookOffBook: bookNote)
            try next.editFill { $0.updatingTopic(chapter) { $0.videos = videos } }
            if took > 0 { try next.setRemaining(after, source: source, chapter: chapter, on: day) }
        } else {
            let mark = old.watched!
            try next.editFill { $0.updatingTopic(chapter) { $0.videos = videos } }
            if entry.remaining != nil, mark.took > 0 {
                let after = min(before + mark.took, PilotFillStage.Topic.unwatched(videos))

                var plain = next
                try plain.setRemaining(nil, source: source, chapter: chapter, on: day)
                if try !videos.contains(where: { $0.watched != nil }) && plain.chapterLeft(source, chapter, on: day) == after {
                    next = plain
                } else {
                    try next.setRemaining(after, source: source, chapter: chapter, on: day)
                }
            }
            if let back = mark.tookOffBook { _ = try next.moveBookNote(source, by: back, on: day) }
        }
        self = next
    }

    private func chapterLeft(_ source: UUID, _ chapter: UUID, on day: LocalDay) throws -> Int {
        try fillProgress(on: day).book(RecordID(source))?.chapters.first { $0.id.rawValue == chapter }?.left ?? 0
    }


    private mutating func moveBookNote(_ source: UUID, by minutes: Int, on day: LocalDay) throws -> Int? {
        guard minutes != 0, fillStage?.book(source)?.remaining != nil,
              let left = try fillProgress(on: day).book(RecordID(source))?.left else { return nil }
        let after = max(0, left + minutes)
        try setRemaining(after, source: source, chapter: nil, on: day)
        return left - after
    }
}

extension PilotFillStage.Topic {




    mutating func replaceVideos(_ new: [PilotFillStage.Video]) {
        let moved = Self.unwatched(new) - Self.unwatched(videos)
        if moved != 0, let r = remaining, videos.contains(where: { $0.watched != nil }) {
            remaining = .init(minutes: max(0, r.minutes + moved), baseline: r.baseline, day: r.day, dayBaseline: r.dayBaseline)
        }
        videos = new
    }

    static func unwatched(_ videos: [PilotFillStage.Video]) -> Int {
        videos.reduce(0) { $0 + ($1.watched == nil ? $1.minutes : 0) }
    }
}

extension PilotStudyWorkspace {

    public mutating func replaceVideos(_ videos: [PilotFillStage.Video], chapter: UUID) throws {
        try editFill { $0.updatingTopic(chapter) { $0.replaceVideos(videos) } }
    }
}
