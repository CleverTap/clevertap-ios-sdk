// Live Activities is an iOS-only (ActivityKit) feature. The whole file compiles to nothing on
// platforms without ActivityKit (e.g. tvOS), so it never leaks into those builds.
#if canImport(ActivityKit)
import ActivityKit
import Foundation

#if canImport(CleverTapSDK.Private)
import CleverTapSDK.Private
#endif

// MARK: - Storage key suffix for persisting tracked activities across launches
private let kCTLAActivityStoreSuffix = "CLTAP_LA_ACTIVITY_STORE"

// Keys used inside each persisted activity record.
private let kCTLAStoreActivityName = "activityName"
private let kCTLAStoreWzrk = "wzrk"
private let kCTLAStoreStarted = "started"
private let kCTLAStoreImpressed = "impressed"
private let kCTLAStoreTokenRegistered = "tokenRegistered"

// MARK: - Live Activity lifecycle event
// The four lifecycle stages are sent as a SINGLE event named "Live Activity"; the stage is carried
// in a `state` field inside evtData. Sent through the internal "Notification Viewed" pipeline
// (CleverTapEventTypeNotificationViewed), NOT the public recordEvent: API. (Impression & click reuse
// the push "Notification Viewed" / "Notification Clicked" events — see recordLiveActivityImpression/Clicked.)
private let kCTLAEventName = "Live Activity"
private let kCTLAStateStarted = "Started"
private let kCTLAStateUpdated = "Updated"
private let kCTLAStateEnded = "Ended"
private let kCTLAStateDismissed = "Dismissed"

/// Internal manager responsible for all Live Activity token observation, lifecycle events,
/// and backend communication.
///
/// One `CTLiveActivityManager` instance is created per `CleverTap` instance and stored via
/// an associated object. All ActivityKit observation runs in Swift `Task`s so the manager
/// requires iOS 16.2+; the associated-object accessor guards against older OS versions.
///
/// Every Live Activity event (lifecycle, impression, click) carries the same `wzrk` dictionary
/// (activityId, activityType, milestoneId, campaignId) assembled from the activity's attributes.
@available(iOS 16.2, *)
final class CTLiveActivityManager: NSObject {

    // MARK: - State

    private weak var cleverTap: CleverTap?
    private weak var dataQueue: (any CTLiveActivityDataQueue)?

    /// Account-scoped key for the persisted activity store ("<accountId>:<suffix>"). Captured at
    /// init so it stays available even after `cleverTap` is released.
    private let storeKey: String

    /// Active observation tasks keyed by `"act_<id>"`, `"__pts__<name>"`, `"__updates__<name>"`.
    private var tasks: [String: Task<Void, Never>] = [:]
    /// Guards this instance's in-memory maps and its read-modify-write of `storeKey`. An instance
    /// lock is sufficient because the key is per-account — two instances no longer share a store.
    private let lock = NSLock()
    private let tokenMessageLock = NSLock()

    /// Latest push-to-start token per activity-type name (for resend on user switch).
    private var ptsTokens: [String: String] = [:]

    /// Latest per-activity update token + attribution, keyed by `activity.id`.
    private struct ActivityTokenEntry {
        let activityName: String
        var wzrk: [String: Any]
        var tokenHex: String?
    }
    private var activityTokens: [String: ActivityTokenEntry] = [:]

    /// Handlers that end (dismiss) a specific activity's UI — captured at attach time so the
    /// non-generic user-switch path can terminate the previous user's activities.
    private var endHandlers: [String: () -> Void] = [:]

    // MARK: - Init

    init(cleverTap: CleverTap) {
        self.cleverTap = cleverTap
        self.dataQueue = cleverTap as? CTLiveActivityDataQueue
        self.storeKey = CTPreferences.storageKey(withSuffix: kCTLAActivityStoreSuffix,
                                                 config: cleverTap.config)
        super.init()
        if dataQueue == nil {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.info.rawValue, message: "CTLiveActivityManager: CleverTap instance does not conform to CTLiveActivityDataQueue; no Live Activity token or event will be sent")
        }
        dataQueue?.registerLiveActivitySwitchUserDelegate(self)
    }

    deinit { cancelAllTasks() }

    // MARK: - Push-to-Start Flow (production)

    @available(iOS 17.2, *)
    func registerPushToStart<Attributes: ActivityAttributes>(
        activityType: Activity<Attributes>.Type,
        name: String
    ) {
        // Each of the two settings below stops the token from arriving.
        // ActivityKit does not report either one as an error. The token stream stays silent.
        // Check these two first when a client reports that Live Activities never start.
        if Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool != true {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.info.rawValue, message: "CTLiveActivityManager: NSSupportsLiveActivities is missing or false in Info.plist; no push-to-start token will arrive for type '\(name)'")
        }
        if !ActivityAuthorizationInfo().areActivitiesEnabled {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.info.rawValue, message: "CTLiveActivityManager: Live Activities are turned off for this app in iOS Settings; no push-to-start token will arrive for type '\(name)'")
        }

        let ptsKey = "__pts__\(name)"
        let ptsTask = Task { [weak self] in
            for await token in Activity<Attributes>.pushToStartTokenUpdates {
                guard let self = self, !Task.isCancelled else { break }
                self.sendPushToStartToken(token, activityType: name)
            }
        }
        setTask(ptsTask, for: ptsKey)

        observeActivities(activityType: activityType, name: name)
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: registered push-to-start monitoring for type '\(name)'")
    }

    func observeActivities<Attributes: ActivityAttributes>(
        activityType: Activity<Attributes>.Type,
        name: String
    ) {
        // Attach to activities already running (re-attach on relaunch) and to any the backend
        // starts while the app is alive. No dismissal reconciliation here.
        for activity in Activity<Attributes>.activities {
            attach(to: activity, activityName: name)
        }

        let key = "__updates__\(name)"
        let task = Task { [weak self] in
            for await activity in Activity<Attributes>.activityUpdates {
                guard let self = self, !Task.isCancelled else { break }
                self.attach(to: activity, activityName: name)
            }
        }
        setTask(task, for: key)

        // Detect activities dismissed while the app was terminated and report them (Dismissed
        // event, plus a token unregister if a register was sent). Polls over a grace window first
        // so ActivityKit's slow/empty cold-launch doesn't cause a misfire on a still-live activity.
        let reconcileKey = "__reconcile__\(name)"
        let reconcileTask = Task { [weak self] in
            guard let self = self else { return }
            await self.reportDismissedWhileTerminated(activityType: activityType, name: name)
        }
        setTask(reconcileTask, for: reconcileKey)
    }

    /// Reports activities that vanished while the app was terminated as `Dismissed` (event, plus a
    /// token `unregister` if a register was sent, same as a live dismissal).
    ///
    /// Polls `Activity.activities` over a grace window and attaches to any restored activity that
    /// appears (ActivityKit can be empty/slow at cold launch), so only activities that stay absent
    /// the whole window are reported. This minimizes — but cannot fully eliminate — the chance of a
    /// false positive (a live activity iOS never surfaces within the window), which would send a
    /// spurious `Dismissed` (and `unregister`, if a register was sent).
    private func reportDismissedWhileTerminated<Attributes: ActivityAttributes>(
        activityType: Activity<Attributes>.Type,
        name: String
    ) async {
        let persistedForType = persistedActivities().filter { $0.value[kCTLAStoreActivityName] == name }
        guard !persistedForType.isEmpty else { return }

        var seen = trackedActivityIDs()
        let scans = 5
        for attempt in 0..<scans {   // ~ up to 12s (5 scans, 3s apart)
            let running = Activity<Attributes>.activities
            for activity in running where !trackedActivityIDs().contains(activity.id) {
                attach(to: activity, activityName: name)   // restored activity is alive — track it
            }
            seen.formUnion(running.map { $0.id })
            seen.formUnion(trackedActivityIDs())
            if persistedForType.keys.allSatisfy({ seen.contains($0) }) { break }
            if attempt < scans - 1 {
                try? await Task.sleep(nanoseconds: 3_000_000_000)  // 3s between scans
            }
        }

        for (activityID, info) in persistedForType {
            if seen.contains(activityID) { continue }
            let wzrk = Self.wzrkFromJSON(info[kCTLAStoreWzrk])
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: activity '\(activityID)' absent across reconcile window; reporting Dismissed.")
            // Raise the "Dismissed" event and unregister the LA token if a register was sent (same as a live dismissal).
            sendActivityDismissed(liveActivityId: activityID, wzrk: wzrk)
            removePersistedActivity(activityID: activityID)
        }
    }

    // MARK: - Per-activity observation

    private func attach<Attributes: ActivityAttributes>(
        to activity: Activity<Attributes>,
        activityName: String
    ) {
        let liveActivityId = activity.id   // ActivityKit per-activity id
        // wzrk is rebuilt fresh at each event from the CURRENT content-state (so a changing
        // milestone is always current); `startWzrk` is the value at attach/start.
        let startWzrk = Self.buildWzrk(attributes: activity.attributes, contentState: activity.content.state)

        let key = "act_\(activity.id)"

        lock.lock()
        let alreadyHadToken = activityTokens[activity.id]?.tokenHex != nil
        lock.unlock()

        setActivityEntry(activityID: activity.id, entry: ActivityTokenEntry(
            activityName: activityName, wzrk: startWzrk, tokenHex: nil))
        persistTrackedActivity(activityID: activity.id, activityName: activityName, wzrk: startWzrk)

        // Capture an end handler so a later user switch can dismiss this activity.
        setEndHandler(activityID: activity.id) {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }

        // The "Started" state fires when the activity is displayed OR its token is received.
        if activity.activityState == .active {
            reportActivityStartedIfNeeded(activityID: activity.id, wzrk: startWzrk)
        }

        // Send the initial token if iOS already has one and we haven't sent it before.
        if !alreadyHadToken, let token = activity.pushToken {
            sendActivityToken(token, liveActivityId: liveActivityId, wzrk: startWzrk)
        } else if !alreadyHadToken {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: attached to activity '\(liveActivityId)' but iOS has no update token for it yet; waiting for pushTokenUpdates")
        }

        let task = Task { [weak self] in
            guard let self = self else { return }
            await withTaskGroup(of: Void.self) { group in
                group.addTask { [weak self] in
                    for await token in activity.pushTokenUpdates {
                        guard let self = self, !Task.isCancelled else { break }
                        let w = Self.buildWzrk(attributes: activity.attributes, contentState: activity.content.state)
                        self.sendActivityToken(token, liveActivityId: liveActivityId, wzrk: w)
                    }
                }

                // Content updates → "Live Activity" event with state "Updated".
                // `contentUpdates` emits the CURRENT content when observation begins (right after
                // the activity starts). That initial content is already represented by "Started",
                // so we baseline on it and only emit "Updated" when the state actually changes.
                group.addTask { [weak self] in
                    var lastState = activity.content.state
                    for await content in activity.contentUpdates {
                        guard let self = self, !Task.isCancelled else { break }
                        guard content.state != lastState else { continue }
                        lastState = content.state
                        // Rebuild wzrk from THIS content-state (milestone may have changed) and
                        // ALWAYS track it as the latest — even the final content of an `end` push
                        // arrives here, and the terminal "Ended"/"Dismissed" event must use that
                        // (not the possibly-stale `activity.content.state` property).
                        let w = Self.buildWzrk(attributes: activity.attributes, contentState: content.state)
                        self.updateTrackedWzrk(activityID: activity.id, wzrk: w)
                        // Only emit "Updated" while the activity is still live — the `end` push's
                        // final content is represented by the terminal "Ended" event, not "Updated".
                        guard activity.activityState == .active else { continue }
                        self.recordLifecycleEvent(state: kCTLAStateUpdated, wzrk: w)
                    }
                }

                // State updates → ended / dismissed. Use the latest tracked wzrk (fed by the
                // contentUpdates stream above), which reflects the `end` push's final milestone —
                // reading `activity.content.state` here can be stale when the state notification
                // arrives before the content is surfaced on the property.
                group.addTask { [weak self] in
                    for await state in activity.activityStateUpdates {
                        guard let self = self, !Task.isCancelled else { break }
                        if state == .ended {
                            // The end push's final content-state can surface AFTER the .ended
                            // notification, so wait briefly for it to settle before reading.
                            let w = await self.settledWzrk(for: activity)
                            self.recordLifecycleEvent(state: kCTLAStateEnded, wzrk: w)
                            self.sendActivityDeactivate(liveActivityId: liveActivityId, wzrk: w)
                            // Drop the in-memory entry + end handler now that the terminal Ended
                            // has fired, so a later deviceIdWillChange (user switch) can't iterate a
                            // stale entry and re-send Ended + unregister. The observation task is
                            // intentionally kept alive (no cancel/break) so the subsequent
                            // .dismissed — when iOS removes the activity from screen — is still
                            // reported (see below); its wzrk is rebuilt from the activity directly.
                            self.removeActivityEntry(activityID: activity.id)
                            self.removeEndHandler(activityID: activity.id)
                            self.removePersistedActivity(activityID: activity.id)
                        } else if state == .dismissed {
                            let w = await self.settledWzrk(for: activity)
                            self.sendActivityDismissed(liveActivityId: liveActivityId, wzrk: w)
                            self.cancelTask(for: key)
                            self.removeActivityEntry(activityID: activity.id)
                            self.removeEndHandler(activityID: activity.id)
                            self.removePersistedActivity(activityID: activity.id)
                            break
                        }
                    }
                }
            }
        }
        setTask(task, for: key)
    }

    // MARK: - Client-side APIs (customer-invoked): impression & click
    //
    // These behave EXACTLY like push impression / click: a "Notification Viewed" event
    // (NotificationViewed queue) and a "Notification Clicked" event (Raised queue), whose
    // `evtData` is the `wzrk` dictionary from the activity payload.

    func recordLiveActivityImpression(wzrk: [AnyHashable: Any]) {
        guard wzrkTargetsThisInstance(wzrk, "impression (Notification Viewed)") else { return }
        dataQueue?.recordLiveActivityViewedEvent(withData: wzrk)
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: recorded Live Activity impression (Notification Viewed).")
    }

    func recordLiveActivityClicked(wzrk: [AnyHashable: Any]) {
        guard wzrkTargetsThisInstance(wzrk, "click (Notification Clicked)") else { return }
        dataQueue?.recordLiveActivityClickedEvent(withData: wzrk)
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: recorded Live Activity click (Notification Clicked).")
    }

    // Convenience: extract the `wzrk` dict from the activity (attributes + current content-state) —
    // no manual dict-building.
    //
    // De-duplicates: records at most ONE impression per activity (persisted across launches),
    // mirroring how "Started" is reported once. This lets the host app call it on every `.active`
    // transition / relaunch without re-sending impressions. The raw
    // `recordLiveActivityImpression(wzrk:)` variant is NOT de-duped — the caller owns that.
    func recordLiveActivityImpression<Attributes: ActivityAttributes>(activity: Activity<Attributes>) {
        guard !isImpressionReported(activityID: activity.id) else {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: impression already recorded for '\(activity.id)'; skipping.")
            return
        }
        let wzrk = Self.buildWzrk(attributes: activity.attributes, contentState: activity.content.state)
        // Checked before the flag is written: a dropped impression must not mark itself reported,
        // or it would permanently suppress the impression on the instance that owns the activity.
        guard wzrkTargetsThisInstance(wzrk, "impression (Notification Viewed)") else { return }
        recordLiveActivityImpression(wzrk: wzrk)
        setImpressionReported(activityID: activity.id)
    }

    func recordLiveActivityClicked<Attributes: ActivityAttributes>(activity: Activity<Attributes>) {
        recordLiveActivityClicked(wzrk: Self.buildWzrk(attributes: activity.attributes, contentState: activity.content.state))
    }

    // MARK: - Switch-user (CTSwitchUserDelegate)

    /// Before the device id changes: end the previous user's active activities, raise
    /// "Live Activity" (state "Ended") and deactivate their tokens under the old user.
    @objc func deviceIdWillChange() {
        let endedCount = endTrackedActivities()
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: device id will change; ended \(endedCount) activity(ies) for old user.")
    }

    /// After the device id changes: end any activity that attached during the switch, then
    /// re-send the PTS token(s) for the new user.
    @objc func deviceIdDidChange(_ newDeviceId: String) {
        let endedCount = endTrackedActivities()

        lock.lock()
        let pts = ptsTokens
        lock.unlock()

        for (name, hex) in pts {
            sendPushToStartTokenHex(hex, activityType: name)
        }
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: device id changed; ended \(endedCount) activity(ies) that attached during the switch and re-sent \(pts.count) PTS token(s).")
    }

    private func endTrackedActivities() -> Int {
        lock.lock()
        let entries = activityTokens
        let handlers = endHandlers
        lock.unlock()

        for (activityID, entry) in entries {
            recordLifecycleEvent(state: kCTLAStateEnded, wzrk: entry.wzrk)
            sendActivityDeactivate(liveActivityId: activityID, wzrk: entry.wzrk)
            cancelTask(for: "act_\(activityID)")
            handlers[activityID]?()             // end the visible activity
            removeActivityEntry(activityID: activityID)
            removeEndHandler(activityID: activityID)
            removePersistedActivity(activityID: activityID)
        }
        return entries.count
    }

    // MARK: - Multi-instance account guard

    /// Returns `true` when `wzrk` belongs to this instance's account.
    ///
    /// An app may run one `CleverTap` instance per account, but `Activity.activities` is
    /// process-global — so EVERY manager sees EVERY activity and would otherwise send tokens and
    /// events for activities owned by another account.
    ///
    /// `CleverTap.m` has the same check (`ct_liveActivityWzrkTargetsThisInstance:`) but it only
    /// covers the three event entry points, and it runs after the SDK has already done the work.
    /// Checking here, before anything is sent, additionally covers the **token** path
    /// (`pushLiveActivityData:` carries no `wzrk_acct_id`, so the ObjC guard can never gate it)
    /// and stops the wrong instance writing a `started`/`impressed` flag for an event that would
    /// then be dropped.
    ///
    /// Fails open, matching the ObjC guard: a payload with no `wzrk_acct_id` imposes no constraint.
    private func wzrkTargetsThisInstance(_ wzrk: [AnyHashable: Any], _ action: String) -> Bool {
        // Key mirrors CLTAP_WZRK_ACCT_ID in CTConstants.h.
        guard let acctId = wzrk["wzrk_acct_id"] as? String, !acctId.isEmpty else { return true }
        guard let myAcctId = cleverTap?.config.accountId, !myAcctId.isEmpty else { return true }
        guard acctId != myAcctId else { return true }
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: \(action) dropped — wzrk_acct_id '\(acctId)' does not match this instance's account '\(myAcctId)'. Use the CleverTap instance that owns the activity.")
        return false
    }

    // MARK: - Private: lifecycle events (via Notification Viewed pipeline)

    private func reportActivityStartedIfNeeded(activityID: String, wzrk: [String: Any]) {
        guard !isStartedReported(activityID: activityID) else { return }
        // Checked before the flag is written: a dropped event must not mark itself reported.
        guard wzrkTargetsThisInstance(wzrk, "'Live Activity' (Started)") else { return }
        recordLifecycleEvent(state: kCTLAStateStarted, wzrk: wzrk)
        setStartedReported(activityID: activityID)
    }

    /// Sends the single "Live Activity" event. `evtData` is the `wzrk` dictionary plus a `state`
    /// field ("Started" / "Updated" / "Ended" / "Dismissed").
    private func recordLifecycleEvent(state: String, wzrk: [String: Any]) {
        guard wzrkTargetsThisInstance(wzrk, "'Live Activity' (\(state))") else { return }
        var props = wzrk
        props["state"] = state
        // Sent through the Notification Viewed pipeline, not the public recordEvent: API.
        dataQueue?.recordLiveActivityEventNamed(kCTLAEventName, data: props)
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: recorded 'Live Activity' (\(state)) for id '\(wzrk["wzrk_activityId"] ?? "?")'")
    }

    private func sendActivityDismissed(liveActivityId: String, wzrk: [String: Any]) {
        recordLifecycleEvent(state: kCTLAStateDismissed, wzrk: wzrk)
        sendActivityDeactivate(liveActivityId: liveActivityId, wzrk: wzrk)
    }

    // MARK: - Private: backend communication (data channel — token BE contract)

    private func sendActivityToken(_ tokenData: Data, liveActivityId: String, wzrk: [String: Any]) {
        // The token payload carries no `wzrk_acct_id`, so `pushLiveActivityData:` cannot gate it
        // downstream — without this check the wrong account would register an update token and
        // could then address an activity it does not own.
        guard wzrkTargetsThisInstance(wzrk, "activity token register") else { return }
        let tokenHex = Self.hex(from: tokenData)
        updateActivityToken(activityID: liveActivityId, tokenHex: tokenHex)
        var payload: [AnyHashable: Any] = [
            "id": tokenHex,
            "type": "la",
            "action": "register",
            "liveActivityId": liveActivityId
        ]
        // `activityId`/`activityType` = the client-supplied wzrk_activityId / wzrk_activityType
        // (from the start payload), added alongside the ActivityKit `liveActivityId`.
        if let activityId = wzrk["wzrk_activityId"] { payload["activityId"] = activityId }
        if let activityType = wzrk["wzrk_activityType"] { payload["activityType"] = activityType }
        tokenMessageLock.lock()
        guard setTokenRegistered(activityID: liveActivityId) else {
            tokenMessageLock.unlock()
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: skipped activity token for liveActivityId '\(liveActivityId)'; the activity has already ended")
            return
        }
        dataQueue?.enqueueLiveActivityData(payload)
        tokenMessageLock.unlock()
        // The "Started" state also fires on token receipt.
        reportActivityStartedIfNeeded(activityID: liveActivityId, wzrk: wzrk)
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: sent activity token for liveActivityId '\(liveActivityId)'")
    }

    private func sendActivityDeactivate(liveActivityId: String, wzrk: [String: Any]) {
        guard wzrkTargetsThisInstance(wzrk, "activity token unregister") else { return }
        tokenMessageLock.lock(); defer { tokenMessageLock.unlock() }
        guard consumeTokenRegistered(activityID: liveActivityId) else {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: skipped token-deactivation for liveActivityId '\(liveActivityId)'; no update token was registered for it, or it was already deactivated")
            return
        }
        var payload: [AnyHashable: Any] = [
            "type": "la",
            "action": "unregister",
            "liveActivityId": liveActivityId
        ]
        if let activityId = wzrk["wzrk_activityId"] { payload["activityId"] = activityId }
        if let activityType = wzrk["wzrk_activityType"] { payload["activityType"] = activityType }
        dataQueue?.enqueueLiveActivityData(payload)
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: sent token-deactivation for liveActivityId '\(liveActivityId)'")
    }

    private func sendPushToStartToken(_ tokenData: Data, activityType: String) {
        let tokenHex = Self.hex(from: tokenData)
        lock.lock(); ptsTokens[activityType] = tokenHex; lock.unlock()
        sendPushToStartTokenHex(tokenHex, activityType: activityType)
        CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: sent push-to-start token for type '\(activityType)'")
    }

    private func sendPushToStartTokenHex(_ tokenHex: String, activityType: String) {
        dataQueue?.enqueueLiveActivityData([
            "id": tokenHex,
            "type": "pts",
            "action": "register"
        ])
    }

    // MARK: - Private: helpers

    private static func hex(from data: Data) -> String {
        return data.map { String(format: "%02x", $0) }.joined()
    }

    /// Extracts wzrk key/values from any `Encodable` (the activity's attributes or its
    /// content-state) via JSON re-encoding — no protocol conformance required. Reads a nested
    /// `wzrk` object if present, else flat `wzrk_*` keys.
    private static func extractWzrk<T: Encodable>(from value: T) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(value),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: could not read campaign fields from '\(T.self)'; it did not encode to a JSON object")
            return [:]
        }
        if let nested = dict["wzrk"] as? [String: Any] { return normalizeWzrkKeys(nested) }
        return normalizeWzrkKeys(dict.filter { $0.key.hasPrefix("wzrk_") || $0.key.hasPrefix("W$") })
    }

    /// Normalizes CleverTap campaign keys so events always carry the `wzrk_` form: any key the
    /// backend sends with the `W$` prefix (e.g. `W$rnv`) is renamed to `wzrk_` + suffix
    /// (`wzrk_rnv`). This mirrors the push pipeline (`CTEventBuilder` renames `W$` → `wzrk_`), so
    /// client `ActivityAttributes` structs don't need custom Codable just to re-key one field —
    /// they can declare the field with its natural `wzrk_` name (mapping the JSON `W$…` via a plain
    /// `CodingKeys` raw value) and let synthesis do the rest. An existing `wzrk_` key is not
    /// overwritten.
    private static func normalizeWzrkKeys(_ dict: [String: Any]) -> [String: Any] {
        var out = dict.filter { !$0.key.hasPrefix("W$") }
        for (key, value) in dict where key.hasPrefix("W$") {
            let renamed = "wzrk_" + key.dropFirst(2)   // "W$rnv" -> "wzrk_rnv"
            if out[renamed] == nil { out[renamed] = value }
        }
        return out
    }

    /// Builds the wzrk dict for an event. Fixed fields come from the (immutable) START
    /// `attributes`; per-state fields — e.g. a `wzrk_milestoneId` that changes across
    /// start/update/end — come from the CURRENT `content-state` and override. This is required
    /// because `attributes` are frozen at start, so a changing milestone can only travel in
    /// `content-state` (the only field readable on update/end). Values are used as-is; the
    /// ActivityKit per-activity id is never substituted here (it travels as `liveActivityId`).
    static func buildWzrk<Attributes: ActivityAttributes>(attributes: Attributes,
                                                          contentState: Attributes.ContentState) -> [String: Any] {
        var wzrk = extractWzrk(from: attributes)
        for (key, value) in extractWzrk(from: contentState) { wzrk[key] = value }  // content-state wins
        if wzrk.isEmpty {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.info.rawValue, message: "CTLiveActivityManager: no wzrk_ fields found on '\(Attributes.self)' or its content state; Live Activity events for it will have no campaign attribution")
        }
        return wzrk
    }

    private static func wzrkJSON(_ wzrk: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(wzrk),
              let data = try? JSONSerialization.data(withJSONObject: wzrk),
              let str = String(data: data, encoding: .utf8) else {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: campaign fields could not be stored because they are not valid JSON; after an app restart this activity will report with no attribution")
            return nil
        }
        return str
    }

    private static func wzrkFromJSON(_ json: String?) -> [String: Any] {
        guard let json = json, let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return obj
    }

    // MARK: - Private: task lifecycle

    private func setTask(_ task: Task<Void, Never>, for key: String) {
        lock.lock(); tasks[key]?.cancel(); tasks[key] = task; lock.unlock()
    }

    private func cancelTask(for key: String) {
        lock.lock(); tasks[key]?.cancel(); tasks.removeValue(forKey: key); lock.unlock()
    }

    private func cancelAllTasks() {
        lock.lock(); tasks.values.forEach { $0.cancel() }; tasks.removeAll(); lock.unlock()
    }

    // MARK: - Private: in-memory caches

    /// IDs of activities attached this session (from `Activity.activities` or `activityUpdates`).
    /// Used by terminated-dismissal reconcile as a signal that an activity is alive.
    private func trackedActivityIDs() -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        return Set(activityTokens.keys)
    }

    private func setActivityEntry(activityID: String, entry: ActivityTokenEntry) {
        lock.lock()
        var newEntry = entry
        newEntry.tokenHex = activityTokens[activityID]?.tokenHex ?? entry.tokenHex
        activityTokens[activityID] = newEntry
        lock.unlock()
    }

    private func updateActivityToken(activityID: String, tokenHex: String) {
        lock.lock(); activityTokens[activityID]?.tokenHex = tokenHex; lock.unlock()
    }

    /// Returns the latest tracked wzrk for an activity (falls back to empty if unknown).
    private func trackedWzrk(activityID: String) -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        return activityTokens[activityID]?.wzrk ?? [:]
    }

    /// Reads the wzrk for a terminal (`.ended`/`.dismissed`) event.
    ///
    /// ActivityKit delivers the `.ended` state and the end push's final `content-state` on two
    /// independent async streams; the state can arrive first, so `activity.content` may still hold
    /// the previous milestone at that instant. There is no synchronous "content applied" signal,
    /// so we wait for the content to arrive — but event-driven, not by polling:
    /// - If the end content is already applied, return it immediately (the common, content-first case).
    /// - Otherwise await the NEXT `contentUpdates` value (wakes exactly when it lands), with a single
    ///   1s timeout as a safety net (an end push may carry no new content, so we must not wait forever).
    private func settledWzrk<Attributes: ActivityAttributes>(for activity: Activity<Attributes>) async -> [String: Any] {
        let previousMilestone = trackedWzrk(activityID: activity.id)["wzrk_milestoneId"] as? String
        let immediate = Self.buildWzrk(attributes: activity.attributes, contentState: activity.content.state)
        if (immediate["wzrk_milestoneId"] as? String) != previousMilestone {
            return immediate   // end content already applied — no wait needed
        }

        let settled: [String: Any]? = await withTaskGroup(of: [String: Any]?.self) { group in
            group.addTask {
                for await content in activity.contentUpdates {
                    return Self.buildWzrk(attributes: activity.attributes, contentState: content.state)
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 1_000_000_000)  // safety timeout
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        if settled == nil {
            CTLogger.logWithLevel(CTLogger.getDebugLevel(), type: CTLogType.debug.rawValue, message: "CTLiveActivityManager: no final content arrived for activity '\(activity.id)' within 1s; the terminal event may carry the previous milestone")
        }
        return settled ?? Self.buildWzrk(attributes: activity.attributes, contentState: activity.content.state)
    }

    /// Updates the latest wzrk (in-memory + persisted) so a later user switch / terminated-app
    /// dismissal reports the most recent milestone rather than the start-time one.
    private func updateTrackedWzrk(activityID: String, wzrk: [String: Any]) {
        lock.lock(); activityTokens[activityID]?.wzrk = wzrk; lock.unlock()
        lock.lock()
        var store = storedActivityMap()
        if var record = store[activityID] {
            if let json = Self.wzrkJSON(wzrk) { record[kCTLAStoreWzrk] = json }
            store[activityID] = record
            CTPreferences.put(store, forKey: storeKey)
        }
        lock.unlock()
    }

    private func removeActivityEntry(activityID: String) {
        lock.lock(); activityTokens.removeValue(forKey: activityID); lock.unlock()
    }

    private func setEndHandler(activityID: String, _ handler: @escaping () -> Void) {
        lock.lock(); endHandlers[activityID] = handler; lock.unlock()
    }

    private func removeEndHandler(activityID: String) {
        lock.lock(); endHandlers.removeValue(forKey: activityID); lock.unlock()
    }

    // MARK: - Private: persisted activity store

    private func persistTrackedActivity(activityID: String, activityName: String, wzrk: [String: Any]) {
        lock.lock()
        var store = storedActivityMap()
        var record = store[activityID] ?? [:]
        if record[kCTLAStoreTokenRegistered] == nil {
            record[kCTLAStoreTokenRegistered] = "0"
        }
        record[kCTLAStoreActivityName] = activityName
        if let wzrkJSON = Self.wzrkJSON(wzrk) { record[kCTLAStoreWzrk] = wzrkJSON }
        store[activityID] = record
        CTPreferences.put(store, forKey: storeKey)
        lock.unlock()
    }

    private func removePersistedActivity(activityID: String) {
        lock.lock()
        var store = storedActivityMap()
        if store[activityID] != nil {
            store.removeValue(forKey: activityID)
            CTPreferences.put(store, forKey: storeKey)
        }
        lock.unlock()
    }

    private func persistedActivities() -> [String: [String: String]] {
        lock.lock(); defer { lock.unlock() }
        return storedActivityMap()
    }

    private func isStartedReported(activityID: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return storedActivityMap()[activityID]?[kCTLAStoreStarted] == "1"
    }

    private func setStartedReported(activityID: String) {
        lock.lock()
        var store = storedActivityMap()
        if var record = store[activityID] {
            record[kCTLAStoreStarted] = "1"
            store[activityID] = record
            CTPreferences.put(store, forKey: storeKey)
        }
        lock.unlock()
    }

    private func setTokenRegistered(activityID: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        var store = storedActivityMap()
        guard var record = store[activityID] else { return false }
        record[kCTLAStoreTokenRegistered] = "1"
        store[activityID] = record
        CTPreferences.put(store, forKey: storeKey)
        return true
    }

    private func consumeTokenRegistered(activityID: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        var store = storedActivityMap()
        guard var record = store[activityID], record[kCTLAStoreActivityName] != nil else { return false }
        let savedBeforeMarkerExisted = record[kCTLAStoreTokenRegistered] == nil
        guard savedBeforeMarkerExisted || record[kCTLAStoreTokenRegistered] == "1" else { return false }
        record[kCTLAStoreTokenRegistered] = "0"
        store[activityID] = record
        CTPreferences.put(store, forKey: storeKey)
        return true
    }

    private func isImpressionReported(activityID: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return storedActivityMap()[activityID]?[kCTLAStoreImpressed] == "1"
    }

    private func setImpressionReported(activityID: String) {
        lock.lock()
        var store = storedActivityMap()
        // Upsert the record: an impression may be recorded before the SDK has attached/persisted
        // this activity, so create a minimal record if absent (merged later by persistTrackedActivity).
        var record = store[activityID] ?? [:]
        record[kCTLAStoreImpressed] = "1"
        store[activityID] = record
        CTPreferences.put(store, forKey: storeKey)
        lock.unlock()
    }

    /// Reads the raw store. Callers must hold `lock`.
    private func storedActivityMap() -> [String: [String: String]] {
        return CTPreferences.getObjectForKey(storeKey) as? [String: [String: String]] ?? [:]
    }
}

#endif
