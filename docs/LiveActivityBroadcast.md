# Broadcast Live Activities - iOS sample usage

A broadcast Live Activity shows the same live event on many phones, such as the score of a
football match. Each phone does not get its own update push. CleverTap sends one push to an APNs
broadcast channel, and every phone that follows that channel updates.

This page shows how to use broadcast with the CleverTap iOS SDK, using the **Football Match**
sample in `SwiftStarter`. Read the [Live Activities integration guide](LiveActivity.md) first.
Broadcast uses the same setup and the same SDK APIs. This page covers only what is different.

> 📂 **Reference implementation:** the code below comes from these `SwiftStarter` files:
>
> - `SwiftStarter/FootballMatchActivityAttributes.swift` - the attributes type
> - `FootballMatchWidget/FootballMatchLiveActivityWidget.swift` - the Lock Screen and Dynamic Island UI
> - `FootballMatchWidget/FootballMatchWidgetBundle.swift` - the widget extension entry point
> - `SwiftStarter/AppDelegate.swift` - push-to-start registration and click handling
> - `SwiftStarter/LiveActivityImpressionObserver.swift` - impressions for both sample types
> - `SwiftStarter/LiveActivitiesViewController.swift` - the test screen (follow, end, tokens)

---

## Table of contents

1. [How broadcast differs from a 1:1 activity](#how-broadcast-differs-from-a-11-activity)
2. [Requirements](#requirements)
3. [Step 1 - Define the attributes](#step-1---define-the-attributes)
4. [Step 2 - Build the widget](#step-2---build-the-widget)
5. [Step 3 - Register push-to-start](#step-3---register-push-to-start)
6. [Step 4 - Record impressions and clicks](#step-4---record-impressions-and-clicks)
7. [What the SDK sends for a broadcast activity](#what-the-sdk-sends-for-a-broadcast-activity)
8. [Payloads your app receives](#payloads-your-app-receives)
9. [Try it in SwiftStarter](#try-it-in-swiftstarter)
10. [Troubleshooting](#troubleshooting)

---

## How broadcast differs from a 1:1 activity

| | 1:1 activity | Broadcast activity |
|---|---|---|
| Example | an order tracker for one user | a match score that many users follow |
| How it starts | a push-to-start push to each device | a push-to-start push to each device. Apple does not let a channel push start an activity. |
| How it updates and ends | a push to that activity's own update token | one push to a broadcast channel |
| Minimum iOS on the device | 17.2 | 18.0 |
| SDK code in your app | `registerPushToStart`, impression and click APIs | the same, nothing new |

---

## Requirements

Everything in the main guide's [requirements](LiveActivity.md#1-requirements) applies. On top of
that:

| Item | Minimum |
|------|---------|
| iOS on the device | **18.0+**. `PushType.channel(_:)` is iOS 18.0+, and Apple says a start push that names a channel does not start the activity on older versions. |
| CleverTap iOS SDK | **7.9.0+**. Broadcast needs no new SDK API. |
| Broadcast push for your App ID | turn it on in your Apple Developer account. See Apple's [Setting up broadcast push notifications](https://developer.apple.com/documentation/usernotifications/setting-up-broadcast-push-notifications). |

---

## Step 1 - Define the attributes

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
        var wzrk_channelId: String?   // the broadcast channel id (base64)

        enum CodingKeys: String, CodingKey {
            case wzrk_activityId, wzrk_activityType, wzrk_id, wzrk_acct_id, wzrk_channelId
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

`wzrk_channelId` is the only new field. ActivityKit has no API to read the channel back from a
running activity, so the channel id has to travel in the attributes if you want it in your
events. The SDK reads every `wzrk_` field it finds, so it needs no change for this.

> TODO(verify): `wzrk_channelId` is a placeholder key name until the SDK-6469 backend contract is
> final. Update this page and `FootballMatchActivityAttributes.swift` together when it is.

---

## Step 2 - Build the widget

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

The sample keeps the football widget in its own extension target, `FootballMatchWidget`, with its
own `@main` bundle:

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

## Step 3 - Register push-to-start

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

> **Register one type at a time for now.** iOS gives each attributes type its own push-to-start
> token. The SDK's `pts` register message carries the token but not the type name, and the
> CleverTap backend keeps one push-to-start token per device. If you register two types, the
> backend holds the token for only one of them, so only that type can be started from CleverTap.
>
> This is why `SwiftStarter` registers Food Order and keeps the Football registration commented
> out. To test the football card, swap them in `AppDelegate.swift`.

---

## Step 4 - Record impressions and clicks

Impressions and clicks work the same as in the main guide's
[Step 6](LiveActivity.md#step-6--record-impressions) and
[Step 7](LiveActivity.md#step-7--record-clicks-deep-links). If your app has more than one
attributes type, cover each one.

### Impressions

The sample uses one generic function for both types:

```swift
@available(iOS 16.2, *)
final class LiveActivityImpressionObserver {
    static let shared = LiveActivityImpressionObserver()
    private init() {}

    func start() {
        observe(FoodOrderActivityAttributes.self)
        observe(FootballMatchActivityAttributes.self)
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

### Clicks

Read the `type` query item from the link and search the matching activity list:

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
    if type == "FootballMatchActivityAttributes" {
        if let activity = Activity<FootballMatchActivityAttributes>.activities.first(where: {
            $0.attributes.wzrk?.wzrk_activityId == activityId
        }) {
            cleverTap?.recordLiveActivityClicked(activity)
            return
        }
    } else if let activity = Activity<FoodOrderActivityAttributes>.activities.first(where: {
        $0.attributes.wzrk?.wzrk_activityId == activityId
    }) {
        cleverTap?.recordLiveActivityClicked(activity)
        return
    }
    // The activity is gone, so report with what the link carried.
    cleverTap?.recordLiveActivityClicked(wzrk: ["wzrk_activityId": activityId])
}
```

If your app uses scenes, forward scene URLs to this handler. `SwiftStarter`'s `SceneDelegate`
does this for both cold and warm launches.

---

## What the SDK sends for a broadcast activity

The SDK does not know whether an activity is 1:1 or broadcast. It treats both the same way. What
changes is which tokens iOS hands it.

| What | Sent for a broadcast activity? | Why |
|------|------|------|
| `pts` register (push-to-start token) | Yes | Same as 1:1. This is how the START reaches the device. |
| `Live Activity` → `Started` | Yes | Sent once when the activity is active, or when it gets an update token. |
| `Live Activity` → `Updated` | Only while the app is running | The SDK sees content changes from inside your app's process. A channel update redraws the widget, but the SDK sees it only if your app is running. The same is true for 1:1 activities. |
| `Live Activity` → `Ended` / `Dismissed` | Yes | Same as 1:1, including the `Dismissed` check on the next launch. |
| `la` register (update token) | Only if iOS gives the activity an update token | The SDK sends whatever token `pushTokenUpdates` delivers. It sends nothing when there is no token. |
| `la` unregister | Yes, on end and dismiss | Sent even if no update token was ever registered. |
| `Notification Viewed` / `Notification Clicked` | Yes, when your app calls the APIs | Same as 1:1. |

The `wzrk` in each event is the same as for a 1:1 activity (see
[The `wzrk` attribution object](LiveActivity.md#the-wzrk-attribution-object)), plus
`wzrk_channelId` when the attributes carry it.

---

## Payloads your app receives

CleverTap sends your campaign's content to the device inside `aps` and adds its own fields:

- a `wzrk` object in `attributes` at start
- `wzrk_milestoneId` and `wzrk_pid` in `content-state` on every push
- `input-push-channel` on a broadcast START, so iOS subscribes the new activity to the channel

The examples below leave out the `content-state` fields that CleverTap adds.

### Start (push-to-start, from CleverTap)

```jsonc
{
  "aps": {
    "event": "start",
    "attributes-type": "FootballMatchActivityAttributes",
    "attributes": {
      "homeTeam": "Spain",
      "awayTeam": "Argentina",
      "homeShort": "ESP",
      "awayShort": "ARG",
      "competition": "World Cup 2026 Final",
      "matchId": "wc26-final",
      "wzrk": {
        "wzrk_activityId": "wc26-final-1",
        "wzrk_id": "1784798893_20260916",
        "wzrk_acct_id": "YOUR-ACCOUNT-ID",
        "W$rnv": true
      }
    },
    "content-state": {
      "homeScore": 0, "awayScore": 0, "minute": 0, "period": "1H",
      "lastEvent": "Kick off"
    },
    "relevance-score": 90.0,
    // Added by CleverTap. Apple's key that subscribes the new activity to the channel (iOS 18+).
    "input-push-channel": "<base64 channel id>",
    "alert": { "title": "ESP vs ARG", "body": "World Cup final, kick off!" }
  }
}
```

### Update and end (sent to the channel)

```json
{
  "aps": {
    "timestamp": 1798039380,
    "event": "update",
    "content-state": {
      "homeScore": 1, "awayScore": 0, "minute": 21, "period": "1H",
      "lastEvent": "Goal! ESP 21"
    },
    "alert": { "title": "GOAL", "body": "ESP 1 - 0 ARG" }
  }
}
```

```json
{
  "aps": {
    "timestamp": 1798044600,
    "event": "end",
    "content-state": {
      "homeScore": 2, "awayScore": 1, "minute": 90, "period": "FT",
      "lastEvent": "Full time"
    },
    "alert": { "title": "Full time", "body": "ESP 2 - 1 ARG" }
  }
}
```

- Set `timestamp` to the current time in seconds since 1970 on every send.
- Send every non-optional `ContentState` field on every update and end: `homeScore`,
  `awayScore`, `minute` and `period` here. A missing field makes the decode fail, the same way a
  wrong type breaks the start in the main guide.
- Apple says APNs may reorder pushes sent on the same channel, so do not rely on the order of two
  updates sent close together.

---

## Try it in SwiftStarter

Both options need a real device on iOS 18 or later. Open the app, then tap **Live Activities** on
the home list. The broadcast controls are in the **Football Broadcast (iOS 18+)** section.

### Option A - Follow a channel from the app

This tests the widget and the channel push with Apple's tools only. No CleverTap campaign is
needed.

1. In the [Push Notification Console](https://developer.apple.com/documentation/usernotifications/testing-notifications-using-the-push-notification-console),
   create a channel for the app's bundle id. Use the **development** environment for a debug
   build. Apple does not share channels between development and production.
2. Copy the channel id. It is a base64 string.
3. Optional: to see the SDK's lifecycle events for the football card, swap the
   `registerPushToStart` calls in `AppDelegate.swift` (see [Step 3](#step-3---register-push-to-start)).
   Without it, you still get the impression and click events.
4. In the app, paste the id into **Channel ID (base64) from Push Console** and tap
   **⚽️ Follow match**. A 0 - 0 card appears on the Lock Screen.
5. In the console, send a Live Activity push on that channel with the update payload above. Use
   the current time for `timestamp`. The card updates.
6. Tap the card to record a click.
7. End the match with **🏁 End** on the match row, or send the end payload on the channel.

**Follow match** starts the activity itself and joins the channel:

```swift
let activity = try Activity.request(
    attributes: attributes,                      // wzrk.wzrk_channelId = channelId
    content: ActivityContent(state: kickOff, staleDate: nil),
    pushType: .channel(channelId)                // iOS 18+
)
```

Leave the channel field empty to start a local-only card with no push. Use it to check the layout.
Nothing can update that card remotely.

### Option B - Broadcast from CleverTap

1. In `AppDelegate.swift`, register `FootballMatchActivityAttributes` for push-to-start instead
   of Food Order (see [Step 3](#step-3---register-push-to-start)).
2. Run the app once so the SDK sends the football push-to-start token. Tap
   **📲 Show Football Push-to-Start Token** to see it.
3. From your Live Activity campaign, send a broadcast START for `FootballMatchActivityAttributes`
   with the attributes and content-state in [Payloads your app receives](#payloads-your-app-receives).
   Then send updates and an end. Wait for the card to show before you send the first update.
4. Set `CleverTap.setDebugLevel(CleverTapLogLevel.debug.rawValue)` and watch the Xcode console for
   lines like these:

   ```text
   CTLiveActivityManager: sent push-to-start token for type 'FootballMatchActivityAttributes'
   CTLiveActivityManager: recorded 'Live Activity' (Started) for id 'wc26-final-1'
   ```

---

## Troubleshooting

| What you see | What to check |
|---|---|
| CleverTap accepts the START but no card shows | The app's bundle id and APNs environment (sandbox for a debug build, production for TestFlight and App Store) must match the iOS push settings of the CleverTap account. |
| The Food Order card starts but the football card does not | Only one type can be registered for push-to-start right now. Check which `registerPushToStart` call is active in `AppDelegate.swift`. |
| **Follow match** logs "Could not start the match card" | Apple says the activity fails to start if the channel id is not a valid channel. Check that you copied the whole id and used the right environment. |
| No card on an iOS 17 device | Broadcast needs iOS 18. Apple says a start push that names a channel does not start the activity on older versions. |
| `Started` and impressions show, but no `Updated` events | Expected when the app is not running. iOS redraws the widget without your app, so the SDK cannot see the update. |
| No `Started`, `Ended` or `Dismissed` for the football card | The type is not registered with `registerPushToStart`. The SDK tracks lifecycle events only for registered types. |
