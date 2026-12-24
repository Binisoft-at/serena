import Foundation
import Observation
import BinisoftKitCore
import SerenaCore
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

/// iPhone ↔ Apple Watch over WatchConnectivity.
///
/// - The iPhone sends the brief and the settings as the application context (only the latest one counts), with a
///   user-info transfer as the fallback when the context can't be updated. The brief goes whole: it carries the
///   `ScoreBasis` the watch scores its own night with (only the App Group file is slimmed, `forWidgets()`). A
///   new Health night of this morning also goes to the watch face (`transferCurrentComplicationUserInfo`).
/// - The watch sends alarm events (`WatchEvent`) and its own settings changes (skip tomorrow, a new wake time):
///   a live message when the iPhone is reachable, else a user-info transfer that is delivered later.
///
/// Payloads are plain property-list dictionaries holding JSON `Data` of the Core types, so both sides decode
/// exactly the same values. Delegate callbacks arrive on a background queue: they decode there and hop to the
/// main actor. Demo launches, previews and the tour never call `activate()`.
@MainActor
@Observable
final class WatchLink: NSObject {
    static let shared = WatchLink()

    /// The counterpart answers live messages right now.
    private(set) var isReachable = false
    /// The session is activated (sending works).
    private(set) var isActivated = false
    // Observed properties stay outside `#if` blocks (the Observation macro must see them); the ones that only
    // mean something on one platform simply stay unset on the other.
    /// iPhone: an Apple Watch is paired with this iPhone.
    private(set) var isPaired = false
    /// iPhone: Serena is installed on the paired watch.
    private(set) var isWatchAppInstalled = false
    /// Watch: the latest brief from the iPhone (application context), cached for the next launch.
    private(set) var brief: SerenaBrief?
    /// Watch: when the brief arrived on this watch.
    private(set) var briefReceivedAt: Date?

    #if os(iOS)
    /// Events from the watch (alarm rang, stopped, snoozed, smart wake). Events that arrive before this is set are
    /// kept and handed over as soon as it is.
    @ObservationIgnored var onEvent: ((WatchEvent) -> Void)? {
        didSet { flushEvents() }
    }
    @ObservationIgnored private var pendingEvents: [WatchEvent] = []
    @ObservationIgnored private var lastBrief: SerenaBrief?
    @ObservationIgnored private var lastSettings: SerenaSettings?
    /// A context that couldn't go out yet (session not activated, watch app not installed).
    @ObservationIgnored private var pendingContext: [String: Any]?
    #endif

    #if os(watchOS)
    /// Called on the main actor whenever a newer brief arrived.
    @ObservationIgnored var onBrief: ((SerenaBrief) -> Void)?
    /// The iPhone's score bases (`SerenaBrief.scoreBasis`), one per wake day, the newest `ScoreBasis.cacheLimit`
    /// days: after 05:00 the brief already carries the next night's, while this morning's is still needed. Cached
    /// in the watch's UserDefaults (device-only, derived from Health: never iCloud, KVS or the App Group).
    @ObservationIgnored private(set) var scoreBases: [ScoreBasis] = []
    /// Messages waiting for the session to activate.
    @ObservationIgnored private var pendingOutgoing: [[String: Any]] = []
    #endif

    @ObservationIgnored private var activationRequested = false

    private override init() {
        super.init()
        #if os(watchOS)
        scoreBases = ScoreBasis.decodedList(UserDefaults.standard.data(forKey: Self.scoreBasisKey))
        if let cached = Self.cachedBrief() {
            brief = cached.brief
            briefReceivedAt = cached.receivedAt
            scoreBases = ScoreBasis.keeping(scoreBases, adding: cached.brief.scoreBasis)
        }
        #endif
    }

    // MARK: Activation

    /// Activates the session once (no-op where WatchConnectivity isn't supported, e.g. on iPad).
    func activate() {
        #if canImport(WatchConnectivity)
        guard !activationRequested, WCSession.isSupported() else { return }
        activationRequested = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
        AppLog.info("Watch link activating", category: "watch")
        #endif
    }

    // MARK: iPhone → watch

    #if os(iOS)
    /// Sends the brief and the settings to the watch. Unchanged content isn't sent again.
    func send(brief: SerenaBrief, settings: SerenaSettings) {
        if brief.hasSameContent(as: lastBrief), settings == lastSettings, pendingContext == nil { return }
        guard let briefData = try? JSONEncoder().encode(brief) else { return }
        let context: [String: Any] = [
            WatchLinkKey.brief: briefData,
            WatchLinkKey.settings: settings.encoded(),
            WatchLinkKey.sentAt: Date(),
        ]
        lastBrief = brief
        lastSettings = settings
        #if canImport(WatchConnectivity)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else {
            pendingContext = context
            return
        }
        pendingContext = nil
        Self.push(context: context, session: session)
        pushToFace(context, brief: brief, session: session)
        #endif
    }

    private func flushEvents() {
        guard let onEvent, !pendingEvents.isEmpty else { return }
        let events = pendingEvents
        pendingEvents = []
        for event in events { onEvent(event) }
    }

    private func receive(_ event: WatchEvent) {
        AppLog.info("Watch event \(event.kind.rawValue) for \(event.wakeDay)", category: "watch")
        if let onEvent {
            onEvent(event)
        } else {
            pendingEvents.append(event)
        }
    }

    private func sendPendingContext() {
        #if canImport(WatchConnectivity)
        guard let context = pendingContext, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        pendingContext = nil
        Self.push(context: context, session: session)
        if let lastBrief { pushToFace(context, brief: lastBrief, session: session) }
        #endif
    }

    #if canImport(WatchConnectivity)
    /// The wake day last handed to the watch face (a day, no value; device-only UserDefaults).
    private static let facePushKey = "serena.watch.facePushDay"

    /// A new Health night of this morning also goes to the watch face: `transferCurrentComplicationUserInfo` is
    /// delivered ahead of the context and wakes the watch app, which publishes it to its complications. Once per
    /// morning, only while a Serena complication is on the active face and the daily budget (50) lasts. The watch
    /// reads it like any user info (`session(_:didReceiveUserInfo:)`).
    private func pushToFace(_ context: [String: Any], brief: SerenaBrief, session: WCSession) {
        guard let night = brief.lastNight, night.basis == .health, night.score != nil,
              night.wakeDay == DayClock.current.day(Date()),
              UserDefaults.standard.string(forKey: Self.facePushKey) != night.wakeDay,
              session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0 else { return }
        session.transferCurrentComplicationUserInfo(context)
        UserDefaults.standard.set(night.wakeDay, forKey: Self.facePushKey)
        AppLog.info("This morning's night sent to the watch face", category: "watch")
    }
    #endif
    #endif

    // MARK: Watch → iPhone

    #if os(watchOS)
    /// Sends an alarm event to the iPhone: live when it is reachable, else queued for later delivery.
    func send(_ event: WatchEvent) {
        let message = event.message
        guard !message.isEmpty else { return }
        AppLog.info("Sending \(event.kind.rawValue) for \(event.wakeDay)", category: "watch")
        deliver(message)
    }

    /// Sends settings changed on the watch (skip tomorrow, a new wake time), so the iPhone's alarms follow at once
    /// instead of waiting for iCloud.
    func send(settings: SerenaSettings) {
        deliver([WatchLinkKey.settings: settings.encoded(), WatchLinkKey.sentAt: Date()])
    }

    private func deliver(_ message: [String: Any]) {
        #if canImport(WatchConnectivity)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            pendingOutgoing.append(message)
            activate()
            return
        }
        Self.transmit(message, session: session)
        #endif
    }

    private func flushOutgoing() {
        #if canImport(WatchConnectivity)
        guard !pendingOutgoing.isEmpty, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let messages = pendingOutgoing
        pendingOutgoing = []
        for message in messages { Self.transmit(message, session: session) }
        #endif
    }

    private func receive(brief incoming: SerenaBrief) {
        keep(incoming.scoreBasis)
        if let current = brief, incoming.generatedAt < current.generatedAt { return }
        // The same brief again (WatchConnectivity re-applies the last context at every launch): nothing to publish
        // or recompute.
        if let current = brief, incoming.generatedAt == current.generatedAt, incoming == current { return }
        let now = Date()
        brief = incoming
        briefReceivedAt = now
        Self.cache(incoming, receivedAt: now)
        onBrief?(incoming)
    }

    /// Adds a basis to the cache (`ScoreBasis.keeping`: the latest one per wake day wins).
    private func keep(_ basis: ScoreBasis?) {
        guard let basis else { return }
        let kept = ScoreBasis.keeping(scoreBases, adding: basis)
        guard kept != scoreBases else { return }
        scoreBases = kept
        if let data = ScoreBasis.encoded(kept) { UserDefaults.standard.set(data, forKey: Self.scoreBasisKey) }
    }

    /// Waits until WatchConnectivity has handed over what it holds for this watch (`hasContentPending` false
    /// on an activated session), at most `timeout`, then a moment more for the payloads' hop to the main actor.
    /// For the WatchConnectivity background task, which should end once the content is in.
    func waitUntilDelivered(timeout: Duration = .seconds(8)) async {
        #if canImport(WatchConnectivity)
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline, session.activationState != .activated || session.hasContentPending {
            try? await Task.sleep(for: .milliseconds(250))
        }
        // The delegate decodes on WatchConnectivity's queue and hops here (`apply`): let those hops run first.
        try? await Task.sleep(for: .milliseconds(250))
        #endif
    }

    private static let briefKey = "serena.watch.brief"
    private static let briefDateKey = "serena.watch.briefReceivedAt"
    private static let scoreBasisKey = "serena.watch.scoreBasis"

    private static func cache(_ brief: SerenaBrief, receivedAt: Date) {
        guard let data = try? JSONEncoder().encode(brief) else { return }
        UserDefaults.standard.set(data, forKey: briefKey)
        UserDefaults.standard.set(receivedAt, forKey: briefDateKey)
    }

    private static func cachedBrief() -> (brief: SerenaBrief, receivedAt: Date?)? {
        guard let data = UserDefaults.standard.data(forKey: briefKey),
              let brief = try? JSONDecoder().decode(SerenaBrief.self, from: data) else { return nil }
        return (brief, UserDefaults.standard.object(forKey: briefDateKey) as? Date)
    }
    #endif

    // MARK: Incoming (main actor)

    fileprivate func apply(_ payload: WatchLinkPayload) {
        if let settings = payload.settings {
            SettingsStore.shared.adopt(settings)
        }
        #if os(iOS)
        if let event = payload.event { receive(event) }
        #endif
        #if os(watchOS)
        if let brief = payload.brief { receive(brief: brief) }
        #endif
    }

    fileprivate func update(reachable: Bool, activated: Bool? = nil, paired: Bool? = nil, installed: Bool? = nil) {
        isReachable = reachable
        if let activated { isActivated = activated }
        #if os(iOS)
        if let paired { isPaired = paired }
        if let installed { isWatchAppInstalled = installed }
        if isActivated { sendPendingContext() }
        #endif
        #if os(watchOS)
        if isActivated { flushOutgoing() }
        #endif
    }
}

// MARK: - Payloads

/// Keys of the WatchConnectivity dictionaries. `WatchEvent.message` uses "event".
enum WatchLinkKey {
    static let brief = "brief"
    static let settings = "settings"
    static let event = "event"
    static let sentAt = "sentAt"
}

/// A decoded WatchConnectivity dictionary (Sendable, so it can cross to the main actor).
struct WatchLinkPayload: Sendable {
    var brief: SerenaBrief?
    var settings: SerenaSettings?
    var event: WatchEvent?

    var isEmpty: Bool { brief == nil && settings == nil && event == nil }

    init(_ dictionary: [String: Any]) {
        if let data = dictionary[WatchLinkKey.brief] as? Data {
            brief = try? JSONDecoder().decode(SerenaBrief.self, from: data)
        }
        settings = SerenaSettings.decoded(dictionary[WatchLinkKey.settings] as? Data)
        event = WatchEvent(message: dictionary)
    }
}

#if canImport(WatchConnectivity)
extension WatchLink {
    /// Updates the application context; falls back to a user-info transfer when that fails.
    nonisolated static func push(context: [String: Any], session: WCSession) {
        do {
            try session.updateApplicationContext(context)
        } catch {
            AppLog.warning("Watch context not updated (\(error.localizedDescription)), sending as user info",
                           category: "watch")
            session.transferUserInfo(context)
        }
    }

    /// A live message when the counterpart is reachable (user info when that fails), else a user-info transfer.
    nonisolated static func transmit(_ message: [String: Any], session: WCSession) {
        guard session.isReachable else {
            session.transferUserInfo(message)
            return
        }
        session.sendMessage(message, replyHandler: nil) { error in
            AppLog.notice("Live message failed (\(error.localizedDescription)), queued instead", category: "watch")
            session.transferUserInfo(message)
        }
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let activated = activationState == .activated
        let reachable = session.isReachable
        let message = error?.localizedDescription
        #if os(iOS)
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        Task { @MainActor in
            if let message { AppLog.warning("Watch link not activated: \(message)", category: "watch") }
            self.update(reachable: reachable, activated: activated, paired: paired, installed: installed)
        }
        #else
        // The latest context may have arrived while the app wasn't running.
        let latest = WatchLinkPayload(session.receivedApplicationContext)
        Task { @MainActor in
            if let message { AppLog.warning("Watch link not activated: \(message)", category: "watch") }
            self.update(reachable: reachable, activated: activated)
            if !latest.isEmpty { self.apply(latest) }
        }
        #endif
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in self.update(reachable: reachable) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let payload = WatchLinkPayload(applicationContext)
        Task { @MainActor in self.apply(payload) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let payload = WatchLinkPayload(userInfo)
        Task { @MainActor in self.apply(payload) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let payload = WatchLinkPayload(message)
        Task { @MainActor in self.apply(payload) }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in self.update(reachable: false) }
    }

    /// Switching to another watch: activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        Task { @MainActor in self.update(reachable: reachable, paired: paired, installed: installed) }
    }
    #endif
}
#endif
