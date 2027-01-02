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

        guard entry.filled == nil, fillStage?.book(source)?.filled == nil else { throw PilotFillStage.Problem.invalidValue }
        let before = try chapterLeft(source, chapter, on: day)
        var videos = entry.videos
        var next = self
        if watched {
            let after = min(before, PilotFillStage.Topic.unwatched(videos) - old.minutes)
            let took = before - after
            let bookNote = try next.moveBookNote(source, by: -took, on: day)
            videos[at].watched = .init(day: PilotStudyDay(day), took: took, tookOffBook: bookNote)
            try next.editFill { $0.updatingTopic(chapter) { $0.videos = videos } }



            if took > 0 || entry.remaining?.isTyped != true {
                let typed = entry.remaining.map { $0.isTyped || $0.overTyped == true } ?? false
                try next.noteRemaining(after, source: source, chapter: chapter, on: day, byMarks: true, overTyped: typed)
            }
        } else {
            let mark = old.watched!
            videos[at].watched = nil
            try next.editFill { $0.updatingTopic(chapter) { $0.videos = videos } }
            if let note = entry.remaining, !note.isTyped {
                let marked = videos.contains { $0.watched != nil }
                if !marked, note.overTyped != true {
                    try next.noteRemaining(nil, source: source, chapter: chapter, on: day)
                } else {
                    try next.noteRemaining(min(before + mark.took, PilotFillStage.Topic.unwatched(videos)), source: source,
                                           chapter: chapter, on: day, byMarks: marked, overTyped: marked && note.overTyped == true)
                }
            }
            if let back = mark.tookOffBook { _ = try next.moveBookNote(source, by: back, on: day) }
        }
        self = next
    }


    mutating func noteMarks(_ source: UUID, _ chapter: UUID, on day: LocalDay) throws {
        guard let entry = fillStage?.topic(chapter), entry.filled == nil, fillStage?.book(source)?.filled == nil,
              entry.videos.contains(where: { $0.watched != nil }) else { return }
        let left = min(try chapterLeft(source, chapter, on: day), PilotFillStage.Topic.unwatched(entry.videos))
        try noteRemaining(left, source: source, chapter: chapter, on: day, byMarks: true)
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
        if let r = remaining, !r.isTyped {
            remaining = new.isEmpty ? nil : .init(minutes: max(0, r.minutes + moved), baseline: r.baseline, day: r.day,
                                                  dayBaseline: r.dayBaseline, byMarks: true, overTyped: r.overTyped == true)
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
