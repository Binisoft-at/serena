import Foundation
import SwiftData
import SerenaCore

// A Buddy question answered with "Ja" (`BuddyQuestions`): the question's tag goes onto the diary night of its wake
// day, exactly like a tag from the check-in – a self-report the person tapped, never derived from Apple Health.
// The same code on the iPhone and the watch, and each device writes only its own answers (the watch's store is
// the single writer for an answer given there; the iPhone doesn't apply it again). "Nein", "Weiß nicht" and the
// offers stay in the iPhone's device-only `QuestionLog`, never here.

/// What adding or removing an answer's tag did.
enum AnswerTagResult: Equatable {
    /// The tag was written (added or removed).
    case changed
    /// Nothing to write: the tag was already on the night (add) or wasn't on it (remove).
    case unchanged
    /// Saving failed; the change stays in the context, as with every failed save (`SerenaStore.save`).
    case failed
}

extension SerenaStore {
    /// "Ja": adds the tag `id` to the diary night of `wakeDay`, keeping its other tags, rating, energy and note.
    /// Goes through `checkIn`, so it lands in the record that holds the night's times and in the day's other
    /// records too. A day without any record gets one without times – it never makes an analysed night on its own,
    /// and "Ins Bett" for that night reuses it.
    @discardableResult
    func addTag(_ id: String, wakeDay: String) -> AnswerTagResult {
        let tag = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty else { return .unchanged }
        let current = diaryNight(wakeDay: wakeDay)?.tags ?? []
        guard !current.contains(tag) else { return .unchanged }
        let saved = checkIn(wakeDay: wakeDay, quality: nil, energy: nil, tags: Self.orderedTags(current + [tag]),
                            note: nil)
        return saved ? .changed : .failed
    }

    /// "Rückgängig" after "Ja": takes the tag `id` off the diary night of `wakeDay` again. Never creates a record.
    @discardableResult
    func removeTag(_ id: String, wakeDay: String) -> AnswerTagResult {
        let tag = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let current = diaryNight(wakeDay: wakeDay)?.tags, current.contains(tag) else { return .unchanged }
        let saved = checkIn(wakeDay: wakeDay, quality: nil, energy: nil,
                            tags: Self.orderedTags(current.filter { $0 != tag }), note: nil)
        return saved ? .changed : .failed
    }

    /// Tags in the order the check-in saves them: the known tags in catalog order, then the person's own ones as
    /// they were. No repeats.
    static func orderedTags(_ tags: [String]) -> [String] {
        let set = Set(tags)
        let known = NightTag.all.map(\.id).filter { set.contains($0) }
        var seen = Set(known)
        let custom = tags.filter { NightTag.named($0) == nil && seen.insert($0).inserted }
        return known + custom
    }
}
