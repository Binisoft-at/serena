import Foundation
import Observation
import SerenaCore

/// Where the Buddy's question history lives on this iPhone (`QuestionLog`): UserDefaults `QuestionLog.storageKey`
/// as JSON – device-only, never iCloud, key-value storage or the CSV. It holds question ids, wake days and the
/// answers "Nein", "Weiß nicht" and the offers (a "Ja" is also a diary tag), when a pin was settled and when a muted
/// question was allowed again; no Health value. Lost on reinstall, which only resets the back-off.
///
/// Demo launches, the tour's practice page and a launch before the first unlock use an in-memory copy
/// (`practice`), so nothing done there reaches the real log.
@MainActor
@Observable
final class QuestionLogStore {
    static let shared = QuestionLogStore(defaults: .standard)
    /// Demo launches, the tour and a launch before the first unlock: in memory only.
    static let practice = QuestionLogStore(defaults: nil)

    /// The log for a model: `practice` when the model's data is a practice, demo or locked one.
    static func store(ephemeral: Bool) -> QuestionLogStore {
        ephemeral ? practice : shared
    }

    /// The current log. Change it with `update(_:)`.
    private(set) var log: QuestionLog
    /// In memory only (`practice`).
    let isPractice: Bool

    @ObservationIgnored private let defaults: UserDefaults?

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        isPractice = defaults == nil
        log = QuestionLog.decoded(defaults?.data(forKey: QuestionLog.storageKey))
    }

    /// Changes the log and saves it when `change` reports a change. It starts from what is stored, so a copy read
    /// while the data couldn't be read yet (before the first unlock) never overwrites the real one. Returns true
    /// when the log changed.
    @discardableResult
    func update(_ change: (inout QuestionLog) -> Bool) -> Bool {
        let stored = defaults.map { QuestionLog.decoded($0.data(forKey: QuestionLog.storageKey)) } ?? log
        var next = stored
        guard change(&next) else {
            if stored != log { log = stored }
            return false
        }
        guard let defaults else {
            log = next
            return true
        }
        let data = next.encoded()
        defaults.set(data, forKey: QuestionLog.storageKey)
        // The log as stored (its dates as the JSON numbers give them back), so the next update doesn't find the
        // stored copy different from this one and redraw every view that reads the log once more for nothing.
        log = data.isEmpty ? next : QuestionLog.decoded(data)
        return true
    }
}
