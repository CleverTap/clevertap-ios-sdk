# Broadcast Live Activities - iOS sample usage

A broadcast Live Activity shows the same live event on many phones, such as the score of a
football match. Each phone does not get its own update push. CleverTap sends one push to an APNs
broadcast channel, and every phone that follows that channel updates.

This page shows how to use broadcast with the CleverTap iOS SDK, using the **Football Match**
sample in `SwiftStarter`. Read the [Live Activities integration guide](LiveActivity.md) first.
Broadcast uses the same setup and the same SDK APIs. This page covers only what is different.

How broadcast differs from a 1:1 activity:

| | 1:1 activity | Broadcast activity |
|---|---|---|
| Example | an order tracker for one user | a match score that many users follow |
| How it starts | a push-to-start push to each device | a push-to-start push to each device. Apple does not let a channel push start an activity. |
| How it updates and ends | a push to that activity's own update token | one push to a broadcast channel |
| Minimum iOS on the device | 17.2 | 18.0 |
| SDK code in your app | `registerPushToStart`, impression and click APIs | the same, nothing new |

> 📂 **Reference implementation:** the code below comes from these files in the `SwiftStarter`
> sample:
>
> - `FootballMatchActivityAttributes.swift` - the attributes type
> - `FootballMatchWidget/FootballMatchLiveActivityWidget.swift` - the Lock Screen and Dynamic Island UI
> - `FootballMatchWidget/FootballMatchWidgetBundle.swift` - the widget extension entry point
> - `AppDelegate.swift` - push-to-start registration and click handling
> - `LiveActivityImpressionObserver.swift` - impressions
> - `LiveActivitiesViewController.swift` - the test screen (follow, end, tokens)

---

## Table of contents

1. [Requirements](#requirements)
2. [Step 1 - Add a Widget Extension target](#step-1---add-a-widget-extension-target)
3. [Step 2 - Enable capabilities (Push Notifications + Live Activities)](#step-2---enable-capabilities-push-notifications--live-activities)
4. [Step 3 - Define your ActivityAttributes](#step-3---define-your-activityattributes)
5. [Step 4 - Build the widget (Live Activity UI)](#step-4---build-the-widget-live-activity-ui)
6. [Step 5 - Register push-to-start](#step-5---register-push-to-start)
7. [Step 6 - Record impressions](#step-6---record-impressions)
8. [Step 7 - Record clicks (deep links)](#step-7---record-clicks-deep-links)
9. [onUserLogin behaviour](#onuserlogin-behaviour)
10. [Troubleshooting](#troubleshooting)
11. [Note: more than one attributes type](#note-more-than-one-attributes-type)
12. [Note: resent and late updates](#note-resent-and-late-updates)

---

## Requirements

Everything in the main guide's [requirements](LiveActivity.md#1-requirements) applies. On top of
that:

| Item | Minimum |
|------|---------|
| iOS on the device | **18.0+**. `PushType.channel(_:)` is iOS 18.0+, and Apple says a start push that names a channel does not start the activity on older versions. |
| CleverTap iOS SDK | **7.9.0+**. Broadcast needs no new SDK API. |
| Broadcast push for your App ID | required. See [Step 2](#step-2---enable-capabilities-push-notifications--live-activities). |

---

## Step 1 - Add a Widget Extension target

Follow the main guide's [Step 1](LiveActivity.md#step-1--add-a-widget-extension-target). A
broadcast activity needs nothing extra here.

The sample gives the football card its own extension target, `FootballMatchWidget`:

| Setting | Value in the sample |
|---------|-------|
| **Minimum Deployment** | iOS 16.2 (broadcast itself needs an iOS 18 device) |
| **Bundle Identifier** | `com.clevertap.demo.FootballMatchWidget` |
| `NSExtensionPointIdentifier` | `com.apple.widgetkit-extension` in the extension's `Info.plist` |

The extension can stay at iOS 16.2. The widget code has no broadcast API in it. iOS joins the card
to the channel when the START push arrives, so only the device needs iOS 18.

If your app has more than one Live Activity widget, you can also put them all in one extension and
list them in its `WidgetBundle`.

---

## Step 2 - Enable capabilities (Push Notifications + Live Activities)

Follow the main guide's
[Step 2](LiveActivity.md#step-2--enable-capabilities-push-notifications--live-activities):

- the **Push Notifications** capability on the app target
- `NSSupportsLiveActivities` in the app target's `Info.plist`

The sample's app `Info.plist` also sets `NSSupportsLiveActivitiesFrequentUpdates`. The main guide
recommends it for fast-changing activities like live scores.

Broadcast needs one more thing: turn on broadcast push for your App ID in your Apple Developer
account. See Apple's
[Setting up broadcast push notifications](https://developer.apple.com/documentation/usernotifications/setting-up-broadcast-push-notifications).

---

## Step 3 - Define your ActivityAttributes

Follow the main guide's [Step 3](LiveActivity.md#step-3--define-your-activityattributes). The same
rules apply:

- Share the file with the app target and the widget extension target.
- Do not import `CleverTapSDK` in it.
- Put the fixed CleverTap fields in a nested `wzrk` object in the static attributes.
- Put `wzrk_milestoneId` and `wzrk_pid` in `ContentState`, because they change on every push.

This is the sample's football type:

```swift
import ActivityKit
import Foundation

@available(iOS 16.2, *)
struct FootballMatchActivityAttributes: ActivityAttributes {

    // Dynamic. Sent again with every update or end push.
    struct ContentState: Codable, Hashable {
        var homeScore: Int
        var awayScore: Int
        var minute: Int           // match minute, e.g. 67
        var period: String        // "1H", "HT", "2H" or "FT"
        var lastEvent: String?    // latest highlight, e.g. "Goal! Silva 67'"

        // CleverTap fields. Add these as-is.
        var wzrk_milestoneId: String?
        var wzrk_pid: String?
    }

    // CleverTap fields. The backend injects this object into aps.attributes at start.
    struct Wzrk: Codable, Hashable {
        var wzrk_activityId: String?
        var wzrk_activityType: Int?
        var wzrk_id: String?          // campaign id, a string
        var wzrk_acct_id: String?
        var wzrk_rnv: Bool?           // JSON key is "W$rnv"

        enum CodingKeys: String, CodingKey {
            case wzrk_activityId, wzrk_activityType, wzrk_id, wzrk_acct_id
            case wzrk_rnv = "W$rnv"
        }
    }

    // Static. Set once at start.
    var homeTeam: String          // "Argentina"
    var awayTeam: String          // "France"
    var homeShort: String         // "ARG", for small spaces like the Dynamic Island
    var awayShort: String         // "FRA"
    var competition: String       // "World Cup Final"
    var matchId: String           // used in the click link when there is no wzrk_activityId
    var wzrk: Wzrk?
}
```

The `wzrk` fields are the same as for a 1:1 activity. You do not add a channel field. CleverTap
puts the channel in the START push, and iOS uses it to subscribe the activity.

---

## Step 4 - Build the widget (Live Activity UI)

Follow the main guide's [Step 4](LiveActivity.md#step-4--build-the-widget-live-activity-ui). The
layout is yours. Only two things matter to CleverTap:

1. Set `widgetURL` on **both** the Lock Screen view and the Dynamic Island.
2. Build the link with `URLComponents`, and add a `type` query item when your app has more than one
   attributes type. The app uses `type` to know which activity list to search when it records the
   click.

```swift
@available(iOS 16.2, *)
struct FootballMatchLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FootballMatchActivityAttributes.self) { context in
            FootballMatchLockScreenView(attributes: context.attributes, state: context.state)
                .widgetURL(Self.clickURL(for: context.attributes))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    FootballTeamScoreView(name: context.attributes.homeShort, score: context.state.homeScore)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FootballTeamScoreView(name: context.attributes.awayShort, score: context.state.awayScore)
                }
            } compactLeading: {
                Text("\(context.attributes.homeShort) \(context.state.homeScore)")
            } compactTrailing: {
                Text("\(context.state.awayScore) \(context.attributes.awayShort)")
            } minimal: {
                Image(systemName: "soccerball")
            }
            .widgetURL(Self.clickURL(for: context.attributes))
        }
    }

    static func clickURL(for attributes: FootballMatchActivityAttributes) -> URL? {
        let tag = attributes.wzrk?.wzrk_activityId ?? "football-\(attributes.matchId)"
        var components = URLComponents()
        components.scheme = "swiftstarter"        // a URL scheme registered in your app
        components.host = "liveactivity"
        components.queryItems = [
            URLQueryItem(name: "tag", value: tag),
            URLQueryItem(name: "type", value: "FootballMatchActivityAttributes")
        ]
        return components.url
    }
}
```

### Make the widget the extension's entry point

List the widget in the extension's `@main` bundle. In the sample that is
`FootballMatchWidgetBundle`:

```swift
@main
struct FootballMatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 16.2, *) {
            FootballMatchLiveActivityWidget()
        }
    }
}
```

The full widget in `FootballMatchLiveActivityWidget.swift` also animates updates. On iOS 17 and
later the score and clock roll when they change, and a new highlight slides in. It skips the
animation when the screen is dimmed for Always On (`isLuminanceReduced`).

---

## Step 5 - Register push-to-start

A broadcast START reaches the device through the push-to-start token, the same way a 1:1 START
does. CleverTap adds Apple's `input-push-channel` key to it, so iOS subscribes the new activity to
the broadcast channel. Your app does nothing extra, and the call is the same as in the main
guide's [Step 5](LiveActivity.md#step-5--register-pushtostart):

```swift
if #available(iOS 17.2, *) {
    CleverTap.sharedInstance()?.registerPushToStart(
        Activity<FootballMatchActivityAttributes>.self,
        name: "FootballMatchActivityAttributes"
    )
}
```

`registerPushToStart` also turns on lifecycle tracking for that type. The SDK records `Started`,
`Updated`, `Ended` and `Dismissed` only for types you registered with it.

---

## Step 6 - Record impressions

Follow the main guide's [Step 6](LiveActivity.md#step-6--record-impressions). If your app has
more than one attributes type, observe each one. The sample uses one generic function, so each
type needs one line:

```swift
@available(iOS 16.2, *)
final class LiveActivityImpressionObserver {
    static let shared = LiveActivityImpressionObserver()
    private init() {}

    func start() {
        observe(FootballMatchActivityAttributes.self)
        // Call observe(_:) here for every other attributes type in your app.
    }

    private func observe<Attributes: ActivityAttributes>(_ type: Attributes.Type) {
        // Activities already running at launch.
        for activity in Activity<Attributes>.activities {
            recordImpressionIfShown(activity)
        }
        // Activities that start while the app is alive.
        Task { [weak self] in
            for await activity in Activity<Attributes>.activityUpdates {
                self?.recordImpressionIfShown(activity)
            }
        }
    }

    private func recordImpressionIfShown<Attributes: ActivityAttributes>(_ activity: Activity<Attributes>) {
        guard activity.activityState == .active else { return }
        // The SDK reads the wzrk from the activity and records one impression per activity.
        CleverTap.sharedInstance()?.recordLiveActivityImpression(activity)
    }
}
```

The file in `SwiftStarter` also watches `activityStateUpdates`, so it catches an activity that
becomes `.active` later. The main guide explains when you need that.

---

## Step 7 - Record clicks (deep links)

Follow the main guide's [Step 7](LiveActivity.md#step-7--record-clicks-deep-links). If your app
has more than one attributes type, read the `type` query item from the link (see
[Step 4](#step-4---build-the-widget-live-activity-ui)) and search the matching activity list:

```swift
func application(_ app: UIApplication, open url: URL,
                 options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    guard url.scheme == "swiftstarter", url.host == "liveactivity",
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
    let activityId = components.queryItems?.first(where: { $0.name == "tag" })?.value ?? ""
    let type = components.queryItems?.first(where: { $0.name == "type" })?.value
    if !activityId.isEmpty, #available(iOS 16.2, *) {
        recordLiveActivityClick(activityId: activityId, type: type)
    }
    return true
}

@available(iOS 16.2, *)
private func recordLiveActivityClick(activityId: String, type: String?) {
    let cleverTap = CleverTap.sharedInstance()
    if type == "FootballMatchActivityAttributes",
       let activity = Activity<FootballMatchActivityAttributes>.activities.first(where: {
           $0.attributes.wzrk?.wzrk_activityId == activityId
       }) {
        cleverTap?.recordLiveActivityClicked(activity)
        return
    }
    // Add the same lookup here for every other attributes type in your app.

    // The activity is gone, so report with what the link carried.
    cleverTap?.recordLiveActivityClicked(wzrk: ["wzrk_activityId": activityId])
}
```

If your app uses scenes, forward scene URLs to this handler. `SwiftStarter`'s `SceneDelegate`
does this for both cold and warm launches.

---

## onUserLogin behaviour

This works the same as for a 1:1 activity. See the main guide's
[onUserLogin behaviour](LiveActivity.md#onuserlogin-behaviour).

When `onUserLogin` switches to a different user, the SDK:

1. Ends every running card of a type you registered with `registerPushToStart`. For each card it
   records a `Live Activity` event with state `Ended` and removes the card from the screen right
   away. A broadcast card never gets an update token, so the SDK sends no unregister for it.
2. Sends the push-to-start token again, so CleverTap can start new cards for the new user.

You do not need to do anything beyond the normal `onUserLogin` call.

For a broadcast card, this means the match card leaves the screen when the user logs in, even if
the match is still going on. The SDK does not bring it back. The new user sees the card again only
after a new START push reaches the device.

---

## Troubleshooting

| What you see | What to check |
|---|---|
| CleverTap accepts the START but no card shows | The app's bundle id and APNs environment (sandbox for a debug build, production for TestFlight and App Store) must match the iOS push settings of the CleverTap account. |
| `Activity.request` with `pushType: .channel(id)` throws | Apple says the activity fails to start if the channel id is not a valid channel. Check that you copied the whole id, and that the channel is in the same APNs environment as the build. |
| No card on an iOS 17 device | Broadcast needs iOS 18. Apple says a start push that names a channel does not start the activity on older versions. |
| `Started` and impressions show, but no `Updated` events | Expected when the app is not running. iOS redraws the widget without your app, so the SDK cannot see the update. |
| No `Started`, `Ended` or `Dismissed` events for a card | Its type is not registered with `registerPushToStart`. The SDK tracks lifecycle events only for registered types. |
| The card leaves the screen when the user logs in | Expected. `onUserLogin` ends the running cards of the old user. See [onUserLogin behaviour](#onuserlogin-behaviour). |

---

## Note: more than one attributes type

Your app can use more than one attributes type, for example a 1:1 order tracker and a broadcast
match card. Call `registerPushToStart` once for each type. The SDK tracks each type you register
and sends a push-to-start token for each one.

The `SwiftStarter` sample registers both its Food Order (1:1) and Football Match (broadcast) types.
See [`AppDelegate.swift`](https://github.com/CleverTap/clevertap-ios-sdk/blob/master/SwiftStarter/SwiftStarter/AppDelegate.swift).

---

## Note: resent and late updates

The iOS SDK does not check `milestoneSeq`. If you send an update with a `milestoneSeq` that was
already used, or a lower one, it still reaches the device and replaces what the card shows. For
example, a late score update can overwrite the current score.

The SDK cannot block these updates. iOS changes the card without your app, so the SDK sees an
update only after it is on screen, and only while the app is running.

Send updates in order, and do not resend an update that was already accepted.
