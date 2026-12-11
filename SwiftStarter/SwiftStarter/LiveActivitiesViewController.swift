#if canImport(ActivityKit)
import ActivityKit
#endif
import UIKit
import CleverTapSDK

// NOTE: No CleverTap protocol conformance is needed. The SDK reads the `wzrk` object from the
// activity's attributes + content-state generically (via Codable), so the shared
// FoodOrderActivityAttributes.swift stays free of any CleverTapSDK import (the widget compiles it too).

/// Demonstrates the CleverTap Live Activities client-side event APIs.
///
/// The table lists every **running** Live Activity, one cell per activity. Each cell has two
/// buttons — **Impression** and **Clicked** — that call the public SDK APIs with that activity's
/// real, backend-injected `wzrk` fields (so each call is bound to a specific activity; no guessing).
/// Each cell also shows the activity's update token (for `update` / `end` pushes from the Push
/// Notifications Console) with a button to copy it. A Push-to-Start token row and a log view are
/// shown for convenience; everything in the log is also printed to the Xcode console.
@available(iOS 13.0, *)
class LiveActivitiesViewController: UIViewController {

    // MARK: - UI

    private lazy var tableView: UITableView = {
        let tv = UITableView(frame: .zero, style: .insetGrouped)
        tv.translatesAutoresizingMaskIntoConstraints = false
        tv.dataSource = self
        tv.delegate = self
        tv.rowHeight = UITableView.automaticDimension
        tv.estimatedRowHeight = 120
        tv.register(UITableViewCell.self, forCellReuseIdentifier: "basic")
        tv.register(ActivityButtonsCell.self, forCellReuseIdentifier: ActivityButtonsCell.reuseId)
        tv.register(FollowMatchCell.self, forCellReuseIdentifier: FollowMatchCell.reuseId)
        tv.keyboardDismissMode = .onDrag
        return tv
    }()

    private lazy var logTextView: UITextView = {
        let tv = UITextView()
        tv.translatesAutoresizingMaskIntoConstraints = false
        tv.isEditable = false
        tv.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        tv.backgroundColor = UIColor.systemGray6
        tv.layer.cornerRadius = 8
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        tv.text = "Tap Impression / Clicked on an activity to call the SDK. Output appears here.\n"
        return tv
    }()

    private lazy var refreshControl: UIRefreshControl = {
        let rc = UIRefreshControl()
        rc.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        return rc
    }()

    // MARK: - Model

    /// One entry per running Live Activity. Holds the real `wzrk` extracted from the activity.
    private struct ActivityItem {
        let liveActivityId: String
        let title: String                 // wzrk_activityId (falls back to orderId)
        let detail: String                // a compact summary of the wzrk fields
        let wzrk: [AnyHashable: Any]      // the real, backend-injected wzrk for THIS activity
        let updateToken: String?          // hex push token for update / end pushes, once iOS has one
    }
    private var activities: [ActivityItem] = []
    /// Running Football Match activities (the broadcast sample).
    private var footballActivities: [ActivityItem] = []
    /// Last update token written to the log for each activity id, so a token is logged once
    /// when it first shows up (or changes) instead of on every reload.
    private var loggedUpdateTokens: [String: String] = [:]

    private enum Section: Int, CaseIterable {
        case pushToStart = 0
        case activities = 1
        case football = 2
    }

    /// Fixed rows at the top of the football section, before the running activities.
    private enum FootballRow: Int {
        case follow = 0
        case pushToStart = 1
        static let fixedCount = 2
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Live Activities"
        view.backgroundColor = .systemBackground
        setupLayout()
        tableView.refreshControl = refreshControl
        // A push-started activity gets its update token while the app is in the background, so
        // refresh whenever the app comes back to the front.
        NotificationCenter.default.addObserver(self, selector: #selector(appDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        reloadActivities()
    }

    @objc private func appDidBecomeActive() {
        reloadActivities()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadActivities()
    }

    // MARK: - Layout

    private func setupLayout() {
        view.addSubview(tableView)
        view.addSubview(logTextView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: 0.62),

            logTextView.topAnchor.constraint(equalTo: tableView.bottomAnchor, constant: 8),
            logTextView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            logTextView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            logTextView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
    }

    @objc private func pullToRefresh() {
        reloadActivities()
        refreshControl.endRefreshing()
    }

    // MARK: - Load running activities

    /// Rebuilds the list of running activities and extracts each one's real `wzrk`.
    private func reloadActivities() {
        var items: [ActivityItem] = []
        if #available(iOS 16.2, *) {
            for activity in Activity<FoodOrderActivityAttributes>.activities {
                var wzrk = Self.wzrk(from: activity)
                // Stamp the recording instance's account so multi-instance validation passes
                // (the backend sets this in production).
                if wzrk["wzrk_acct_id"] == nil, let acct = CleverTap.sharedInstance()?.config.accountId {
                    wzrk["wzrk_acct_id"] = acct
                }
                let title = activity.attributes.wzrk?.wzrk_activityId ?? activity.attributes.orderId
                // Read the token property rather than iterating pushTokenUpdates, so this screen
                // never competes with the SDK's own token stream.
                let token = activity.pushToken.map(Self.hex)
                let tokenLine = "update token: " + (token ?? "not yet, pull to refresh")
                items.append(ActivityItem(liveActivityId: activity.id,
                                          title: title,
                                          detail: Self.joinLines(Self.summary(of: wzrk), tokenLine),
                                          wzrk: wzrk,
                                          updateToken: token))
                logUpdateTokenIfNew(token, activityId: activity.id, title: title)
            }
        }
        activities = items

        var footballItems: [ActivityItem] = []
        if #available(iOS 16.2, *) {
            for activity in Activity<FootballMatchActivityAttributes>.activities {
                var wzrk = Self.wzrk(from: activity)
                if wzrk["wzrk_acct_id"] == nil, let acct = CleverTap.sharedInstance()?.config.accountId {
                    wzrk["wzrk_acct_id"] = acct
                }
                let a = activity.attributes
                let s = activity.content.state
                let title = "\(a.homeShort) \(s.homeScore) - \(s.awayScore) \(a.awayShort) (\(s.period))"
                // Channel activities have no update token; only push-started ones do.
                let token = activity.pushToken.map(Self.hex)
                footballItems.append(ActivityItem(liveActivityId: activity.id,
                                                  title: title,
                                                  detail: Self.joinLines(Self.summary(of: wzrk),
                                                                         token.map { "update token: \($0)" }),
                                                  wzrk: wzrk,
                                                  updateToken: token))
                logUpdateTokenIfNew(token, activityId: activity.id, title: title)
            }
        }
        footballActivities = footballItems
        tableView.reloadData()
    }

    private var activitiesEmptyMessage: String {
        if #available(iOS 16.2, *) {
            return "No active Live Activities. Start one from the CleverTap backend, then pull to refresh."
        } else {
            return "Live Activities require iOS 16.2+."
        }
    }

    // MARK: - Client-side event APIs (public, wzrk-based)

    private func recordImpression(for item: ActivityItem) {
        CleverTap.sharedInstance()?.recordLiveActivityImpression(wzrk: item.wzrk)
        log("👁️ Impression (Notification Viewed) for '\(item.title)'\n   wzrk: \(item.wzrk)")
    }

    private func recordClick(for item: ActivityItem) {
        CleverTap.sharedInstance()?.recordLiveActivityClicked(wzrk: item.wzrk)
        log("👆 Click (Notification Clicked) for '\(item.title)'\n   wzrk: \(item.wzrk)")
    }

    // MARK: - Update token

    /// Copies the activity's update token so it can be pasted into the Push Notifications
    /// Console (Universal Clipboard carries it to a Mac signed in to the same Apple Account).
    private func copyUpdateToken(for item: ActivityItem) {
        guard let token = item.updateToken else { return }
        UIPasteboard.general.string = token
        log("📋 Copied update token for '\(item.title)'\n   \(token)")
    }

    private func logUpdateTokenIfNew(_ token: String?, activityId: String, title: String) {
        guard let token = token, loggedUpdateTokens[activityId] != token else { return }
        loggedUpdateTokens[activityId] = token
        log("🔑 Update token for '\(title)'\n   \(token)")
    }

    // MARK: - Push-to-Start token

    /// iOS gives each attributes type its own push-to-start token, so the caller picks the type.
    private func showPushToStartToken(forFootball: Bool = false) {
        if #available(iOS 17.2, *) {
            Task {
                let tokenHex = forFootball
                    ? await Self.firstPushToStartToken(for: FootballMatchActivityAttributes.self)
                    : await Self.firstPushToStartToken(for: FoodOrderActivityAttributes.self)
                let label = forFootball ? "FootballMatchActivityAttributes" : "FoodOrderActivityAttributes"
                log("📲 Push-to-Start Token (\(label))\n   \(tokenHex)")
            }
        } else {
            log("⚠️ Push-to-Start tokens require iOS 17.2+.")
        }
    }

    @available(iOS 17.2, *)
    private static func firstPushToStartToken<Attributes: ActivityAttributes>(for type: Attributes.Type) async -> String {
        for await tokenData in Activity<Attributes>.pushToStartTokenUpdates {
            return hex(tokenData)
        }
        return "<not yet available>"
    }

    // MARK: - Football broadcast (channel) sample

    /// Starts a Football Match Live Activity locally.
    ///
    /// - With a channel ID (iOS 18+): the activity joins that broadcast channel, so one push to
    ///   the channel from the Push Notifications Console updates it (and every other phone on
    ///   the same channel). The channel ID also goes into `wzrk` so the SDK can read it, because
    ///   ActivityKit offers no way to read the channel back from a running activity.
    /// - With an empty channel ID: a local-only activity with no push, handy for checking the
    ///   widget UI (for example in the Simulator). Nothing can update it remotely.
    private func followMatch(channelId rawChannelId: String) {
        let channelId = rawChannelId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard #available(iOS 16.2, *) else {
            log("⚠️ Live Activities require iOS 16.2+.")
            return
        }
        let matchId = "wc-final"
        let attributes = FootballMatchActivityAttributes(
            homeTeam: "Argentina",
            awayTeam: "France",
            homeShort: "ARG",
            awayShort: "FRA",
            competition: "World Cup Final",
            matchId: matchId,
            wzrk: FootballMatchActivityAttributes.Wzrk(
                wzrk_activityId: "match-\(matchId)",
                wzrk_acct_id: CleverTap.sharedInstance()?.config.accountId,
                wzrk_channelId: channelId.isEmpty ? nil : channelId
            )
        )
        let state = FootballMatchActivityAttributes.ContentState(
            homeScore: 0, awayScore: 0, minute: 0, period: "1H",
            lastEvent: "Kick off", wzrk_milestoneId: "kick_off", wzrk_pid: nil
        )
        let content = ActivityContent(state: state, staleDate: nil)

        do {
            if channelId.isEmpty {
                let activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
                log("⚽️ Started a local-only match card (no channel, UI check only)\n   id: \(activity.id)")
            } else if #available(iOS 18.0, *) {
                let activity = try Activity.request(attributes: attributes, content: content,
                                                    pushType: .channel(channelId))
                log("⚽️ Following match on channel \(channelId)\n   id: \(activity.id)")
            } else {
                log("⚠️ Broadcast channels require iOS 18+. Leave the channel empty for a local-only card.")
                return
            }
        } catch {
            log("⚠️ Could not start the match card: \(error.localizedDescription)\n   An invalid or deleted channel ID also makes the start fail.")
            return
        }
        reloadActivities()
    }

    /// Ends a football activity locally with a full time state, like an `end` push would.
    private func endMatch(_ item: ActivityItem) {
        guard #available(iOS 16.2, *),
              let activity = Activity<FootballMatchActivityAttributes>.activities.first(where: { $0.id == item.liveActivityId })
        else { return }
        var fullTime = activity.content.state
        fullTime.period = "FT"
        fullTime.lastEvent = "Full time"
        fullTime.wzrk_milestoneId = "full_time"
        Task { [weak self] in
            await activity.end(ActivityContent(state: fullTime, staleDate: nil), dismissalPolicy: .default)
            self?.log("🏁 Ended match card '\(item.title)'")
            await MainActor.run { self?.reloadActivities() }
        }
    }

    // MARK: - Helpers

    /// Extracts the backend-injected `wzrk` from a running activity (attributes + current
    /// content-state) into a dictionary — the same fields the SDK reads internally.
    @available(iOS 16.2, *)
    private static func wzrk(from activity: Activity<FoodOrderActivityAttributes>) -> [AnyHashable: Any] {
        var w: [AnyHashable: Any] = [:]
        let a = activity.attributes.wzrk
        if let v = a?.wzrk_activityId { w["wzrk_activityId"] = v }
        if let v = a?.wzrk_activityType { w["wzrk_activityType"] = v }
        if let v = a?.wzrk_id { w["wzrk_id"] = v }
        if let v = a?.wzrk_acct_id { w["wzrk_acct_id"] = v }
        if let v = a?.wzrk_rnv { w["wzrk_rnv"] = v }
        let s = activity.content.state
        if let v = s.wzrk_milestoneId { w["wzrk_milestoneId"] = v }
        if let v = s.wzrk_pid { w["wzrk_pid"] = v }
        return w
    }

    /// Same as above for a Football Match activity, plus its broadcast channel id.
    @available(iOS 16.2, *)
    private static func wzrk(from activity: Activity<FootballMatchActivityAttributes>) -> [AnyHashable: Any] {
        var w: [AnyHashable: Any] = [:]
        let a = activity.attributes.wzrk
        if let v = a?.wzrk_activityId { w["wzrk_activityId"] = v }
        if let v = a?.wzrk_activityType { w["wzrk_activityType"] = v }
        if let v = a?.wzrk_id { w["wzrk_id"] = v }
        if let v = a?.wzrk_acct_id { w["wzrk_acct_id"] = v }
        if let v = a?.wzrk_rnv { w["wzrk_rnv"] = v }
        if let v = a?.wzrk_channelId { w["wzrk_channelId"] = v }
        let s = activity.content.state
        if let v = s.wzrk_milestoneId { w["wzrk_milestoneId"] = v }
        if let v = s.wzrk_pid { w["wzrk_pid"] = v }
        return w
    }

    private static func summary(of wzrk: [AnyHashable: Any]) -> String {
        let order = ["wzrk_activityId", "wzrk_activityType", "wzrk_id", "wzrk_acct_id",
                     "wzrk_channelId", "wzrk_milestoneId", "wzrk_pid", "wzrk_rnv"]
        return order.compactMap { key in
            wzrk[key].map { "\(key): \($0)" }
        }.joined(separator: "\n")
    }

    private static func hex(_ data: Data) -> String {
        return data.map { String(format: "%02x", $0) }.joined()
    }

    /// Joins the non-empty lines with newlines.
    private static func joinLines(_ lines: String?...) -> String {
        return lines.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Writes to the on-screen log and to the Xcode console, so tokens can be copied on the Mac.
    private func log(_ message: String) {
        NSLog("[LiveActivities] %@", message)
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        DispatchQueue.main.async {
            let prev = self.logTextView.text ?? ""
            self.logTextView.text = "[\(ts)]\n\(message)\n\n" + prev
        }
    }
}

// MARK: - UITableViewDataSource & UITableViewDelegate

@available(iOS 13.0, *)
extension LiveActivitiesViewController: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .pushToStart: return 1
        case .activities:  return activities.isEmpty ? 1 : activities.count
        case .football:    return FootballRow.fixedCount + footballActivities.count
        }
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .pushToStart: return "Push-to-Start Token (iOS 17.2+)"
        case .activities:  return "Active Live Activities"
        case .football:    return "Football Broadcast (iOS 18+)"
        }
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .pushToStart:
            return "Activities are started by the CleverTap backend. registerPushToStart is called in AppDelegate at launch."
        case .activities:
            return "One row per running activity. Each button calls the public API with that activity's real wzrk: recordLiveActivityImpression(wzrk:) / recordLiveActivityClicked(wzrk:). Copy update token copies the token for update and end pushes; it is also printed to the Xcode console."
        case .football:
            return "Follow match joins the broadcast channel you paste (create it in the Push Notifications Console). Score pushes to that channel update every phone on it. Leave the channel empty for a local-only card to check the UI."
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section)! {
        case .pushToStart:
            let cell = tableView.dequeueReusableCell(withIdentifier: "basic", for: indexPath)
            cell.textLabel?.text = "📲 Show Push-to-Start Token"
            cell.textLabel?.numberOfLines = 0
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
            return cell

        case .activities:
            guard !activities.isEmpty else {
                let cell = tableView.dequeueReusableCell(withIdentifier: "basic", for: indexPath)
                cell.textLabel?.text = activitiesEmptyMessage
                cell.textLabel?.numberOfLines = 0
                cell.textLabel?.textColor = .secondaryLabel
                cell.accessoryType = .none
                cell.selectionStyle = .none
                return cell
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: ActivityButtonsCell.reuseId, for: indexPath) as! ActivityButtonsCell
            let item = activities[indexPath.row]
            cell.configure(title: item.title, detail: item.detail)
            cell.onImpression = { [weak self] in self?.recordImpression(for: item) }
            cell.onClick = { [weak self] in self?.recordClick(for: item) }
            if item.updateToken != nil {
                cell.onCopyToken = { [weak self] in self?.copyUpdateToken(for: item) }
            }
            return cell

        case .football:
            switch FootballRow(rawValue: indexPath.row) {
            case .follow:
                let cell = tableView.dequeueReusableCell(withIdentifier: FollowMatchCell.reuseId, for: indexPath) as! FollowMatchCell
                cell.onFollow = { [weak self] channelId in self?.followMatch(channelId: channelId) }
                return cell
            case .pushToStart:
                let cell = tableView.dequeueReusableCell(withIdentifier: "basic", for: indexPath)
                cell.textLabel?.text = "📲 Show Football Push-to-Start Token"
                cell.textLabel?.numberOfLines = 0
                cell.textLabel?.textColor = .label
                cell.accessoryType = .disclosureIndicator
                cell.selectionStyle = .default
                return cell
            case .none:
                let cell = tableView.dequeueReusableCell(withIdentifier: ActivityButtonsCell.reuseId, for: indexPath) as! ActivityButtonsCell
                let item = footballActivities[indexPath.row - FootballRow.fixedCount]
                cell.configure(title: item.title, detail: item.detail)
                cell.onImpression = { [weak self] in self?.recordImpression(for: item) }
                cell.onClick = { [weak self] in self?.recordClick(for: item) }
                cell.onEnd = { [weak self] in self?.endMatch(item) }
                if item.updateToken != nil {
                    cell.onCopyToken = { [weak self] in self?.copyUpdateToken(for: item) }
                }
                return cell
            }
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch Section(rawValue: indexPath.section)! {
        case .pushToStart:
            showPushToStartToken()
        case .football where indexPath.row == FootballRow.pushToStart.rawValue:
            showPushToStartToken(forFootball: true)
        default:
            break
        }
    }
}

// MARK: - Follow match cell (channel id field + button)

@available(iOS 13.0, *)
private final class FollowMatchCell: UITableViewCell, UITextFieldDelegate {

    static let reuseId = "FollowMatchCell"

    /// Called with the channel id typed in the field (may be empty).
    var onFollow: ((String) -> Void)?

    private let channelField = UITextField()
    private let followButton = UIButton(type: .system)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        channelField.placeholder = "Channel ID (base64) from Push Console"
        channelField.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        channelField.borderStyle = .roundedRect
        channelField.autocapitalizationType = .none
        channelField.autocorrectionType = .no
        channelField.clearButtonMode = .whileEditing
        channelField.returnKeyType = .done
        channelField.delegate = self

        followButton.setTitle("⚽️ Follow match", for: .normal)
        followButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        followButton.backgroundColor = UIColor.systemGray6
        followButton.layer.cornerRadius = 8
        followButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        followButton.addTarget(self, action: #selector(followTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [channelField, followButton])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func followTapped() {
        channelField.resignFirstResponder()
        onFollow?(channelField.text ?? "")
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

// MARK: - Activity cell (title + wzrk summary + Impression / Clicked buttons)

@available(iOS 13.0, *)
private final class ActivityButtonsCell: UITableViewCell {

    static let reuseId = "ActivityButtonsCell"

    var onImpression: (() -> Void)?
    var onClick: (() -> Void)?
    /// When set, an End button is shown (used by the football rows).
    var onEnd: (() -> Void)? {
        didSet { endButton.isHidden = onEnd == nil }
    }
    /// When set, a full width Copy update token button is shown under the other buttons.
    var onCopyToken: (() -> Void)? {
        didSet { copyTokenButton.isHidden = onCopyToken == nil }
    }

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let impressionButton = UIButton(type: .system)
    private let clickButton = UIButton(type: .system)
    private let endButton = UIButton(type: .system)
    private let copyTokenButton = UIButton(type: .system)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none

        titleLabel.font = .boldSystemFont(ofSize: 15)
        titleLabel.numberOfLines = 0

        detailLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0

        configure(button: impressionButton, title: "👁️ Impression")
        configure(button: clickButton, title: "👆 Clicked")
        configure(button: endButton, title: "🏁 End")
        endButton.isHidden = true
        configure(button: copyTokenButton, title: "📋 Copy update token")
        copyTokenButton.isHidden = true
        impressionButton.addTarget(self, action: #selector(impressionTapped), for: .touchUpInside)
        clickButton.addTarget(self, action: #selector(clickTapped), for: .touchUpInside)
        endButton.addTarget(self, action: #selector(endTapped), for: .touchUpInside)
        copyTokenButton.addTarget(self, action: #selector(copyTokenTapped), for: .touchUpInside)

        let buttons = UIStackView(arrangedSubviews: [impressionButton, clickButton, endButton])
        buttons.axis = .horizontal
        buttons.distribution = .fillEqually
        buttons.spacing = 10

        let stack = UIStackView(arrangedSubviews: [titleLabel, detailLabel, buttons, copyTokenButton])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String, detail: String) {
        titleLabel.text = "Activity: \(title)"
        detailLabel.text = detail
    }

    private func configure(button: UIButton, title: String) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        button.backgroundColor = UIColor.systemGray6
        button.layer.cornerRadius = 8
        button.contentEdgeInsets = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
    }

    @objc private func impressionTapped() { onImpression?() }
    @objc private func clickTapped() { onClick?() }
    @objc private func endTapped() { onEnd?() }
    @objc private func copyTokenTapped() { onCopyToken?() }

    override func prepareForReuse() {
        super.prepareForReuse()
        onImpression = nil
        onClick = nil
        onEnd = nil
        onCopyToken = nil
    }
}
