# Change Log
All notable changes to this project will be documented in this file.

### [Version 7.9.3](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.9.3) (December 30, 2026)
#### Added
- **Advanced In-App Builder Full Screen:** Adds support for full screen Advanced In-App Builder In-Apps that draw edge to edge, behind the status bar and the home indicator.
    * The `safeArea` setting controls how the In-App handles the status bar and the home indicator:
        * `content` (default): The background fills the whole screen. If an element would sit under the status bar, the SDK moves the elements down to clear it.
        * `full`: The In-App fills the whole screen and the SDK does not move anything. The creative handles the status bar and home indicator areas itself.
        * `none`: The In-App stays inside the safe areas, so it does not cover the status bar or the home indicator. This applies in portrait only.
- **PiP In-App Enhancements:** Adds configurable tap behaviour for Picture-in-Picture (PiP) In-Apps. A tap on the PiP can show or hide its controls, perform its click action, or expand and collapse it.
    * Adds an option to close the PiP automatically when the user navigates away from the screen it was shown on, and tracks this dismissal as a `Notification Clicked` event.
    * **Note:** Closing the PiP on navigation does not work in some cases, such as SwiftUI in-place navigation, split view, custom views, and hybrid apps like Flutter and React Native. In these cases, call the existing `dismissPipInApp()` method to close the PiP In-App when your app's screen changes.
- **Live Activity Broadcast (iOS 18+):** Adds an integration guide and a `SwiftStarter` sample for broadcast Live Activities, where a single push to an APNs broadcast channel updates the same Live Activity on every subscribed device. Broadcast uses the existing Live Activity APIs, so no new SDK methods are required.
    * See [docs/LiveActivityBroadcast.md](docs/LiveActivityBroadcast.md) for the integration guide.
- **Text Scaling up to 2x:** In-App text now scales with the device text size, up to 2x of its default size.
    * Cover, Interstitial, Half-Interstitial, Header and Footer In-Apps cap the title, message and button text at 2x. Button titles are truncated with "..." instead of shrinking to fit.
    * Custom HTML In-Apps receive the text scale through the `--ct-font-scale` CSS variable and a root `font-size`, so text sized in `rem` or `em` scales with the device text size. An open HTML In-App updates when the device text size changes.
    * Adds an option to turn off In-App text scaling with the `CleverTapInAppFontScaleEnabled` key in Info.plist (set it to `NO`), or with the `inAppFontScaleEnabled` property on `CleverTapInstanceConfig` for additional instances. Text scaling is enabled by default.
    * **Note:** When text scaling is turned off, native In-Apps keep their default text size. Previously, they scaled with the device text size without a cap. Advanced In-App Builder In-Apps are not scaled yet.

#### Changed
- The SDK now also tries to send queued events when the app moves to the background. If the device is offline, they stay queued and are sent later.
- Migrates the internal file download, validation and nested data handling classes from Objective-C to Swift.

#### Fixed
- Fixes a potential crash at `CTVariables varsPayload` that could occur while syncing variables when variables were defined or updated at the same time.
- Fixes a bug where the Live Activity token unregister was sent twice per activity, and for activities that never registered a token.
- Fixes a bug where the previous user's Live Activity Ended event and token unregister were sent with the new user's identity on `onUserLogin`.

### [Version 7.9.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.9.2) (December 1, 2026)
#### Changed
- Advanced In-App Builder Interstitial (center) draws their overlay edge to edge, behind the status bar and the home indicator.
- Advanced In-App Builder Footer now sits flush with the bottom edge of the screen instead of leaving room for the home indicator.

#### Fixed
- Fixes In-App layouts on foldable iPhones such as iPhone Duo to fit the active screen and avoid system UI. HTML In-Apps now resize correctly on rotation and unfolding, with close buttons positioned safely.
- Fixes a bug where an Advanced In-App Builder Footer showed at a different height on iOS 26 and iOS 27.

### [Version 7.9.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.9.1) (October 30, 2026)
#### Added
- **Xcode 27 and iOS 27 support:** The SDK builds with Xcode 27 and runs on iOS 27, tvOS 27 and watchOS 27.
    * Minimum deployment targets are now **iOS 15.0**, **tvOS 15.0** and **watchOS 9.0** (previously iOS 9.0, tvOS 9.0 and watchOS 2.0). Xcode 27 does not build targets below this range.
    * CocoaPods users may also need a `post_install` hook that raises every pod target to iOS 15, because dependencies such as `SDWebImage` carry their own lower minimums.
    * Apps built with the iOS 26 or 27 SDK must adopt the UIScene lifecycle. The sample apps (`ObjCStarter`, `SPMStarter`, `SwiftStarter`, `SwiftUIStarter`) now use it. The only CleverTap feature affected is deep link attribution through `openURL` swizzling. Push handling is unchanged.
    * See [the iOS 27 Support doc](docs/iOS27Support.md) for the migration steps.

#### Changed
- Podspec and README now carry a CocoaPods sunset notice. CocoaPods trunk becomes read-only on December 2, 2026. Add `source 'https://github.com/CleverTap/podspecs.git'` and `source 'https://cdn.cocoapods.org/'` to the top of your Podfile to keep receiving updates. Existing installs are unaffected.

#### Fixed
- Fixes a bug where events raised after `onUserLogin` were queued again on every call and never sent.
- Fixes a bug where a full screen HTML In-App was centered inside the safe area, which pushed the web view up under the status bar.

### [Version 7.9.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.9.0) (October 15, 2026)
#### Added
- **Live Activities (iOS 17.2+):** Adds support for CleverTap-driven Live Activities using Apple's Push-to-Start model, so your backend can start, update, and end an activity through push without the user opening the app.
    * `registerPushToStart(_:name:)` registers an `ActivityAttributes` type for Push-to-Start and forwards the push-to-start token to CleverTap. Call it early in `didFinishLaunchingWithOptions`.
    * `recordLiveActivityImpression(_:)` and `recordLiveActivityClicked(_:)` raise the `Notification Viewed` and `Notification Clicked` events for an activity. Overloads taking the `wzrk` dictionary directly are also available.
    * Lifecycle events - Started, Updated, Ended and Dismissed and activity token register or unregister states are handled automatically.
    * **Note:** These APIs are Swift-only, since ActivityKit is a Swift-only framework. `ActivityKit` is linked as a weak framework, so apps on older deployment targets are unaffected. Live Activities are excluded from tvOS.
    * See [docs/LiveActivity.md](docs/LiveActivity.md) for the full integration guide and the `SwiftStarter` sample app for a working reference.
- **Native Display Frequency Caps:** Native Display campaigns now honour the frequency caps set in the dashboard. A campaign's own limits are evaluated on the device and only the eligible campaigns are reported to CleverTap, so content is not sent for a campaign that has already hit its cap. The account-wide daily and per-session caps are applied again at delivery, and capped units are dropped before they reach your app.
    * New `fetchNativeDisplayMeta()` asks CleverTap for a fresh set of cap rules mid-session. Rules are also delivered on app launch. The refreshed rules arrive on a later response and replace the ones the SDK holds.
    * **Note:** Caps are counted from `recordDisplayUnitViewedEventForID:`. The SDK does not draw display units, so a campaign is only held back once your app has told the SDK about those views. Call it once per view, and not from a reused table or collection view cell.
- **Native Display Split of Clicks:** Adds per-element click and view attribution for Native Display units, so individual carousel slides can be tracked separately from the unit as a whole.
    * New `recordDisplayUnitElementViewedEventForID:additionalProperties:` raises `Notification Viewed` for a single element of a unit.
    * New `metaData(forContentAt:)` on `CleverTapDisplayUnit` and a `metaData` property on `CleverTapDisplayUnitContent` expose the `wzrk_*` attribution for a content item, so you can pass it back when recording the event.
- **Recommendations Support in In-Apps and Native Display:** Adds support for In-App campaigns personalized with recommendations, ensuring only one In-App is shown on app launch. Native Display Units from a recommendations response are merged into the ones already delivered, matched by unit ID — they no longer replace the whole set.

#### Fixed
- Fixes a bug where event name and property validation warnings were accumulated on the validator and replayed on later calls. Warnings are now collected per call and the actual validation message is logged instead of a count.

### [Version 7.8.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.8.2) (September 4, 2026)
#### Fixed
- Fixes a bug where In-App campaigns triggered by custom events could not match device and app properties.
- Fixes a bug where discarded event names were stored in preferences and sent back to the server on every request.
- Fixes a bug where stored Client-Side and Server-Side In-Apps were cleared when the delivery mode was missing.

### [Version 7.8.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.8.1) (August 7, 2026)
#### Added
- **Spin-the-Wheel and Scratch Card Templates:** Adds Spin-the-Wheel and Scratch Card gamified template support to Advanced InApp Builder in-app notifications.
- **Dismiss PIP In-App API:** New `dismissPipInApp()` method on `CleverTapAPI` dismisses the currently visible Picture-in-Picture (PIP) In-App notification.
    * **Note:** Dismissing frees the in-app display slot, so the next queued in-app (if any) may show immediately. To keep a screen free of all in-apps, pair this with
      `suspendInAppNotifications()` on screen entry and `resumeInAppNotifications()` on exit.
#### Fixed
- **App Inbox Pull-to-Refresh:** Fixes an issue where the built-in App Inbox did not repaint the message list after a pull-to-refresh.

### [Version 7.8.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.8.0) (July 28, 2026)
#### Added
- **Split of Clicks:** Adds per-element click attribution to In-Apps `Notification Clicked` event across all in-app templates. Also adds configurable tap-outside and swipe-to-dismiss gestures for In-Apps, and tracks these dismissals as Notification Clicked events.
- **Accessibility Improvements:** Enhances accessibility support across In-App notifications and App Inbox, including VoiceOver labels, a larger dismiss-button tap area, and better handling of image content descriptions, to help apps meet accessibility standards.
#### Fixed
- Fixes a bug where CS InApps were not persisted when empty array was received.
- Fixes a bug where the AIB in-app would not respect safe area for full-screen cover inapps.
- Fixes a potential crash at `NSKeyedArchiver replaceObject:` that could occur while saving variable diffs.
- Fixes a potential concurrency-related crash during simultaneous `variants` updates.
- Fixes a bug where the `Notification Clicked` event was not including deeplink properties for HTML In-Apps.
- Fixes a bug where InApps that were missed while the app was in the background were not shown when the app returned to the foreground.

### [Version 7.7.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.7.1) (June 04, 2026)
#### Added
- **Silent-in-foreground push notification**: Push notifications can now be suppressed when your app is in the foreground via the `wzrk_sif:true` key-value pair in the push payload.
  - The notification will be delivered silently to the tray instead of appearing as a heads-up notification. This will only work if the method `willPresent` of `UNUserNotificationCenterDelegate` is implemented.
  - Adds a new method `handleWillPresentNotification:` which handles a UNNotification in the foreground to support silent-in-foreground behaviour when using manual SDK integration (i.e. without `autoIntegrate`). This should be called from your method `willPresent` of `UNUserNotificationCenterDelegate` and is not required when using `autoIntegrate`.
- Adds a new method `recordDisplayUnitElementClickedEventForID:` which records a `Notification Clicked` event for a specific element within a Display Unit.
- Adds a new public method `setDisplayUnitCache:` which lets external SDKs (e.g. the CleverTap Native Display SDK) inject a custom Display Unit store.
#### Fixed
- Fixes a bug where server-side InApps evaluation IDs were being duplicated in UserDefaults.
- Fixes a bug where apps were freezing when InApps were being shown in low network conditions.

### [Version 7.7.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.7.0) (May 19, 2026)
#### New Features
* **App Inbox Cross-Device Sync:** App Inbox messages now sync across a user's devices. If a user deletes or reads a message on one device, it is automatically reflected on their other devices.
  * **New Inbox Fetch API:** The SDK already fetches inbox messages automatically on app launch and user login. Two new public methods have been added to this with on-demand refresh support:
    * `fetchInbox()` — triggers an inbox refresh from the server (fire-and-forget).
    * `fetchInbox(callback:)` — same as above, but invokes the callback with a success/failure result when the fetch completes.
    * **Note:** Both methods are throttled to once every 5 minutes between consecutive calls. This throttle is shared with the built-in pull-to-refresh gesture.
  * **Pull-to-Refresh in Built-in Inbox:** The built-in App Inbox now includes a pull-to-refresh gesture. Manual inbox fetches — including those triggered by `fetchInbox()` — are throttled to once every 5 minutes between consecutive calls.
  * **Inbox Viewed and Clicked Event Deduplication:** Rapid duplicate `Notification Viewed` and `Notification Clicked` events for the same inbox message are now automatically suppressed to prevent analytics inflation. Additionally, a `Notification Viewed` event is not raised for messages that have already been read on another device.
    * **Note:** For custom inbox implementations, ensure `recordInboxNotificationViewedEvent(messageId)` is called when a message becomes visible to the user, before calling `markReadInboxMessage(messageId)` — calling them in reverse order will silently drop the Viewed event.
    * **Note:** The already read suppression applies only to accounts enabled for App Inbox Cross-Device Sync. For accounts not using this feature, `Notification Viewed` continues to be raised regardless of read state, preserving existing behaviour.

#### Fixed
- Fixes a crash in `CTInAppEvaluationManager` corrupting NSUserDefaults.

### [Version 7.6.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.6.0) (April 17, 2026)
#### Added
- **Picture-in-Picture (PiP) In-App Notifications:** Introduces Picture-in-Picture in-app notifications — a compact, draggable floating overlay that persists over app content. Supports image, GIF, and video media with configurable controls.
- **InApp Media Support:** Adds GIF and video playback support across all in-app notification templates, enabling richer media experiences within the app.
- **App Inbox Default Media View:** Introduces a fallback media view for App Inbox entries that lack a specified media orientation, rendering images, GIFs, video posters, and audio thumbnails at their natural aspect ratio.
- Adds support for backend-driven mute durations via the `X-WZRK-MUTE-DURATION` response header for more precise, server-controlled mute windows.

### [Version 7.5.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.5.1) (March 4, 2026)
#### Added
- Adds deep link URL capture in InApp notification click events, providing consistent attribution with Push notifications. Supports button-level deep links for CTA clicks and template-level deep links for image-only and HTML templates.
#### Fixed
- Fixes a bug where onUserLogin was creating additional guids only for encryption level `high`.

### [Version 7.5.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.5.0) (February 9, 2026)
#### Added
- Nested Objects Ingestion: Adds support for ingestion of nested objects in both event and profile properties, enabling richer engagement through more structured analytics. Please contact the `CleverTap` team to enable it for your account.
- Inaction In-App Notifications: Adds support for triggering In-App messages based on user inaction. You can now configure an inaction duration (1-1200 seconds) to display In-App notifications when a user does NOT perform an expected action within the specified time window. This feature enables powerful re-engagement scenarios—for example, showing a cart abandonment reminder if a user adds items to cart but doesn't proceed to checkout within 60 seconds, or displaying a content recommendation if a user launches the app but doesn't start watching within 30 seconds.
- Adds SPM support for tvOS.

#### Fixed
- Refactors console logs to use OSLog instead of NSLog.

### [Version 7.4.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.4.2) (January 14, 2026)
#### Fixed
- Fixes a bug where DOB value is passed incorrectly when performing profile events.
- Optimizes app initialization sequence by loading variable and variant caches earlier in the startup process.

### [Version 7.4.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.4.1) (December 02, 2025)
#### Added
- Adds a public method called `variants` to fetch A/B experiment variants for the user.

#### Fixed
- Fixes a bug where `App Launched` events were being recorded when the app was woken up by silent push notifications.
- Fixes a bug where HTML inapp previews weren't rendering gradient colors.

### [Version 7.4.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.4.0) (November 21, 2025)
#### Added
- Adds support for previewing all types of InApps from the dashboard.
- Extends the `discardInAppNotifications()` method to support an optional `dismissInAppIfVisible` parameter to control whether an active InApp notification should be immediately dismissed.
- Adds support for delayed InApp notifications.
- Adds support for complete encryption of all data stored in the SDK. Please refer to [Encryption.md](/docs/Encryption.md) file to read more on how to enable/disable encryption.

> ⚠️ **NOTE**
After upgrading the SDK to v7.4.0+, do not downgrade in subsequent app releases if you have enabled additional encryption. If you encounter any issues, please contact the CleverTap support team for assistance.

### [Version 7.3.4](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.3.4) (October 29, 2025)
#### Fixed
- Mitigates a potential crash related to Core Data concurrency for App Inbox.
- Fixes a bug where multiple profiles were created when `onUserLogin` was called via a custom CleverTap instance.
- Fixes conflicts with SDWebImage when apps used other packages also using SDWebImage via Swift Package Manager.

### [Version 7.3.3](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.3.3) (September 11, 2025)
#### Fixed
- Fixes a bug where the updated values of variables were not fetched right after a profile push.
- Optimises queuing behaviour of various type of clevertap events in a single batch.

### [Version 7.3.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.3.2) (August 08, 2025)
#### Added
- Added Swift Package Manager (SPM) support for `CleverTapWatchOS`.

#### Fixed
- Fixes a crash in `CTInAppHTMLViewController` when HTML InApp is presented.
- Fixes Push Primer class methods not exposed when integrated via SPM.
- Mitigates a potential error attempted to dereference garbage pointer in `persistOrClearQueues` when app is killed.

### [Version 7.3.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.3.1) (July 15, 2025)

#### Fixed
- Fixed a bug where some system events were dropped in case of partial opt-outs.

### [Version 7.3.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.3.0) (July 11, 2025)

#### Added
- Introduces support for linked content within `Native Display` units, enabling richer interactive experiences.
- Enhances security by implementing encryption in transit for all SDK network communications.
- Improves `GDPR` opt-out functionality by adding an option to allow critical system events while respecting user privacy choices.
- Introduces enhanced tracking for Push Primer local In-App button interactions, providing additional parameters in callbacks:
    * The `onDismissed` callback now includes `actionExtras` with `wzrk_c2a` (button text) and `wzrk_id` when a button is interacted with.

#### Fixed
- Fixes a `No new templates are synced` error while syncing new custom templates.
- Fixes a Local Push Primer crash when asking for push permission using promptForPushPermission

### [Version 7.2.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.2.1) (June 27, 2025)

#### Added
* Adds Accessibility support for the `App-Inbox` and `In-app messages` channels.
* Adds an overloaded API to support setting a contentDescription for the image in a PushPrimer to improve accessibility.
  * `- (void)setImageUrl:(NSString *)imageUrl contentDescription:(NSString * _Nullable)contentDescription`: Sets the content description for the image to improve accessibility.

### [Version 7.2.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.2.0) (May 27, 2025)

#### Added
- Introduces System App Functions (Open Url, App Rating, Push Permission Request - as mentioned [here](/docs/SystemInAppFunctions.md)) which can be triggered either as a button action within an in-app message or as a standalone campaign action in CleverTap, enriching client workflows.
- Adds support for Advanced InApp Builder templates. This feature enables easy creation of visually appealing in-app messages that seamlessly integrate with your app's look and feel. It includes support for non-intrusive HTML banners with flexible configuration options, triggered via in-app event-based actions.
- Upgrades the algorithm used for [encryption of PII data](https://github.com/CleverTap/clevertap-ios-sdk/blob/master/docs/Encryption.md), making it compliant with [OWASP](https://mas.owasp.org/MASTG/0x04g-Testing-Cryptography/). Uses Keychain for securely backing up encryption key on iOS 13+.

> ⚠️ **NOTE**
After upgrading the SDK to v7.2.0+, do not downgrade in subsequent app releases if you have enabled additional encryption. If you encounter any issues, please contact the CleverTap support team for assistance.

#### Fixed
- Fixes a bug where the TTL of in-app messages was compared with an int instead of NSTimeInterval.
- Improves in-app content display with updated layout guidelines, ensuring HTML views respect safe area boundaries on devices with notches and other screen features.
- Fixes a bug where certain webview resources were not cleaned up after HTML in-app messages were dismissed.

### [Version 7.1.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.1.1) (March 17, 2025)

#### Added
- Adds `dismissInAppNotification` action to dismiss custom HTML in-Apps

#### Fixed
- Fixes custom in-app device orientation check

### [Version 7.1.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.1.0) (January 21, 2025)

#### Added
- Adds support for triggering InApps based on first-time event filtering in multiple triggers. Now you can create campaign triggers that combine recurring and first-time events. For example: Trigger a campaign when "Charged" occurs (every time) OR "App Launched" occurs (first time only).
- Adds new user-level event log tracking system to store and manage user event history. New APIs include:
  - `getUserEventLog(:)`: Get details about a specific event
  - `getUserEventLogCount(:)`: Get count of times an event occurred
  - `getUserLastVisitTs()`: Get timestamp of user's last app visit
  - `getUserAppLaunchCount()`: Get total number of times user has launched the app
  - `getUserEventLogHistory()`: Get full event history for current user
- Adds `inAppNotificationDidShow:` to the `CleverTapInAppNotificationDelegate` delegate.

#### API Changes

- **Deprecated:**  The old event tracking APIs tracked events at the device level rather than the user level, making it difficult to maintain accurate user-specific event histories, especially in multi-user scenarios. The following methods have been deprecated in favor of new user-specific event tracking APIs that provide more accurate, user-level analytics. These deprecated methods will be removed in future versions with prior notice:
  - `eventGetDetail(:)`: Use `getUserEventLog()` instead for user-specific event details
  - `eventGetOccurrences(:)`: Use `getUserEventLogCount()` instead for user-specific event counts
  - `eventGetFirstTime(:)`: Use `getUserEventLog()` instead for user-specific first occurrence timestamp
  - `eventGetLastTime(:)`: Use `getUserEventLog()` instead for user-specific last occurrence timestamp
  - `userGetPreviousVisitTime()`: Use `getUserLastVisitTs()` instead for user-specific last visit timestamp
  - `userGetTotalVisits()`: Use `getUserAppLaunchCount()` instead for user-specific app launch count
  - `userGetEventHistory()`: Use `getUserEventLogHistory()` instead for user-specific event history

### [Version 7.0.3](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.0.3) (November 29, 2024)

#### Added
- Adds a method `setCredentials` for setting custom handshake domains.
- Adds support for previewing in-apps created through the new dashboard advanced builder.
- Adds parsing of urls for `open-url` action to track parameters in the url for `Notification Clicked` events in HTML in-app messages.
- Adds support for `promptForPushPermission` method in JS Interface and HTML in-apps.

#### Fixed
- Mitigates a potential crash related to the `CTValidationResultStack` class.
- Mitigates a potential crash on `[CTInAppHTMLViewController hideFromWindow:]`.
- Changes campaign triggering evaluation of event names, event properties, and profile properties to ignore letter case and whitespace.
- Fixes an issue where the `wzrk_c2a` value is passed as null to backend when we receive null for `callToAction` value in a webView message handler.

### [Version 7.0.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.0.2) (October 10, 2024)

#### Added
- Adds support for custom handshake domains.
- Adds support for custom code in-app templates definitions through a json scheme.

### [Version 7.0.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.0.1) (August 22, 2024)

#### Fixed
- Fixes a bug where some user properties were being sent with an incorrect prefix

### [Version 7.0.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/7.0.0) (August 07, 2024)

#### Added
- Adds support for Custom Code Templates. Please refer to the [Custom Code Templates doc](/docs/CustomCodeTemplates.md) to read more on how to integrate this in your app.
- Adds support for File Type Variables in Remote Config. Please refer to the [Remote Config Variables doc](/docs/Variables.md) to read more on how to integrate this in your app.
- Adds support for triggering in-app notifications on User Attribute Change.
- Adds the CleverTap SDK version in the JS interface for HTML in-app notifications.

#### Fixed
- Fix HTML view controller `CTInAppHTMLViewController` presented before scene became active.
- Use keyWindow supported orientations for `CTInAppDisplayViewController`.

### [Version 6.2.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/6.2.1) (April 12, 2024)

#### Fixed
- Fixes a build error related to privacy manifests when statically linking the SDK using Cocoapods.

### [Version 6.2.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/6.2.0) (April 4, 2024)

#### Changed
- Updates privacy manifests.

#### Fixed
- Fixes a bug where client side in-apps were not discarded when rendering status is set to "discard".

### [Version 6.1.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/6.1.0) (February 22, 2024)

#### Added
- Adds privacy manifests.

#### Fixed
- Fixes crash due to out of bounds in NSLocale implementation.

### [Version 6.0.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/6.0.0) (January 15, 2024)

#### Added
- Adds support for client-side in-apps.

#### Fixed
- Fixes a bug where some in-apps were not being dismissed.

### [Version 5.2.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/5.2.2) (November 21, 2023)

#### Fixed
- Fixes build warnings.
- Mitigates a potential crash when apps would go to the background.

### [Version 5.2.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/5.2.1) (September 29, 2023)

#### Added
- Adds support to enable `NSFileProtectionComplete` to secure App’s document directory.
- Adds support for Integration Debugger to show errors and events on the dashboard when `debugLevel` is set to 3.
- Adds support to send `locale` - lanugage and country data using NSLocale and Adds public API `setLocale` to set custom locale, for LP Parity.

#### Changed
- Updated logic to retrieve country code using NSLocale above iOS 16 as `CTCarrier` is deprecated above iOS 16 with no replacements, see [apple doc](https://developer.apple.com/documentation/coretelephony/ctcarrier)
- Updated logic to not send carrier name above iOS 16 in `CTCarrier` field.

#### Fixed
- Fixes a crash in iOS 17/Xcode 15 related to alert inapps.
- Fixes a failing `test_clevertap_instance_nscoding` test case.

### [Version 5.2.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/5.2.0) (August 16, 2023)

#### Added
- Adds support for encryption of PII data wiz. Email, Identity, Name and Phone. 
  Please refer to [Encryption.md](/docs/Encryption.md) file to read more on how to
  enable/disable encryption.
- Adds support for custom KV pairs common to all inbox messages in AppInbox.
- Adds sample SwiftUIStarter app to support CleverTap iOS SDK for SwiftUI, added steps to track screen views in SwiftUI. Refer to [SwiftUI doc](/docs/SwiftUI.md) for more details.

### [Version 5.1.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/5.1.2) (July 28, 2023)

#### Fixed
- Fixed a bug where the App Inbox would appear empty.

### [Version 5.1.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/5.1.1) (July 13, 2023)

#### Fixed
- Fixed Cocoapods Generated duplicate UUIDs warnings.

### [Version 5.1.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/5.1.0) (June 28, 2023)

#### Added
- Adds public methods of the `Leanplum` class from the `Leanplum` SDK.

#### Fixed
- Mitgates potential App Inbox errors.

### [Version 5.0.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/5.0.1) (May 17, 2023)

#### Breaking API Changes
- The `enableLocation` method has been removed and the `getLocationWithSuccess` method has been moved to a new module called `CleverTapLocation`. Please import this module via Cocoapods, SPM or manual integration. Please refer to the [Location doc](/docs/CleverTapLocation.md) for more details.
- The macro `CLEVERTAP_LOCATION` is no longer needed and has been removed.

### [Version 5.0.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/5.0.0) (May 05, 2023)

#### Added
- Adds support for Remote Config Variables. Please refer to the [Remote Config Variables doc](/docs/Variables.md) to read more on how to integrate this to your app.

#### Fixed
- Fixes a bug where the `getLocationWithSuccess` method would cause crashes.
- Adds minor improvements to saving session data in background state.
- Streamlines the argument key of `recordEventWithProps` in `CleverTapJSInterface`.

#### Deprecated
- The following methods related to Product Config and Feature Flags have been marked as deprecated in this release. These methods will be removed in the future with prior notice
    - Feature Flags
        - `- (void)ctFeatureFlagsUpdated;`
        - `- (BOOL)get:(NSString* _Nonnull)key withDefaultValue:(BOOL)defaultValue`
    - Product Config
        - `- (void)ctProductConfigFetched`
        - `- (void)ctProductConfigActivated`
        - `- (void)ctProductConfigInitialized`
        - `- (void)fetch`
        - `- (void)fetchWithMinimumInterval:(NSTimeInterval)minimumInterval`
        - `- (void)setMinimumFetchInterval:(NSTimeInterval)minimumFetchInterval`
        - `- (void)activate`
        - `- (void)fetchAndActivate`
        - `- (void)setDefaults:(NSDictionary<NSString *, NSObject *> *_Nullable)defaults`
        - `- (void)setDefaultsFromPlistFileName:(NSString *_Nullable)fileName`
        - `- (CleverTapConfigValue *_Nullable)get:(NSString* _Nonnull)key`
        - `- (NSDate *_Nullable)getLastFetchTimeStamp`
        - `- (void)reset`

### [Version 4.2.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.2.2) (April 03, 2023)

#### Fixed
- Fixed compilation errors in xcode 14.3+.
- Added guard rails to prevent crashes for background state tasks.

### [Version 4.2.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.2.1) (March 22, 2023)

#### Added
- Adds a public method `dismissAppInbox` to dismiss App Inbox.
- Adds a public method `enableLocation` for enabling location API in case of SPM.
- Adds a public method `markReadInboxMessagesForIDs` for marking multiple App Inbox messages as read by passing a collection of `messageID`s.
- Fixes a bug where CoreData would crash with threading inconsistency exceptions.
- Fixes a bug where the method `deleteInboxMessagesForIDs` would cause a crash when the message ID was null or invalid.

### [Version 4.2.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.2.0) (December 13, 2022)

#### Added
- Adds a new `CTLocalInApp` builder class to create half-interstitial & alert local in-apps.
- Adds below new public APIs for supporting push notification runtime permission.
    - `promptPushPrimer`, `promptForPushPermission`, and `getNotificationPermissionStatusWithCompletionHandler`
- Adds push permission callback method `onPushPermissionResponse` which returns true/false after user allow/deny notification permission.
- Refer [Push Primer doc](/docs/PushPrimer.md) for more details.
- Updated `SDWebImage` dependency.

### [Version 4.1.6](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.1.6) (November 28, 2022)

#### Added
- Adds a public instance method `deleteInboxMessagesforID` for deleting multiple App Inbox messages by passing a collection of `messageID`s.

#### Fixed
- Fixes a bug where embedded videos were not rendering in html inapp messages.
- Fixes a bug where incorrect events were being fired for Signed Call iOS SDK.

### [Version 4.1.5](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.1.5) (November 15, 2022)

#### Added
- Adds a class method `getGlobalInstance` to retrieve a CleverTap SDK instance for an account ID.

### [Version 4.1.4](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.1.4) (October 24, 2022)

#### Changed
- Allows additional special characters when setting a custom CleverTap ID.

### [Version 4.1.3](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.1.3) (October 11, 2022)

##### Fixed
- Fixes the value of `wzrk_c2a` key for image-only in-app notification CTAs.
- Possible fix for crashes related to profile caches.
- Updates support for CleverTap Signed Call iOS SDK.

### [Version 4.1.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.1.2) (September 16, 2022)

##### Fixed
- Fixes possible App Inbox crashes.
- Fixes NSKeyedUnarchiver console warnings

### [Version 4.1.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.1.1) (July 06, 2022)
  
##### Added
- Adds support to call `onUserLogin`, `profileIncrementValueBy`, `profileDecrementValueBy` methods in a WebView.
- Updates certificates for SSL Pinning.

##### Fixed
- Fixes possible App Inbox crashes.

### [Version 4.1.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.1.0) (June 16, 2022)
  
##### Added
- Adds analytics support for upcoming CleverTap Signed Call iOS SDK.
- `CleverTap.sharedInstance()?.profileRemoveValue(forKey: )` can now remove PII data like Email, Phone and Date Of Birth.

##### Fixed
- Fixes possible crashes by applying locks to make shared instance thread safe.
- Mitigates FileManager deprecated APIs.
- Mitigates UIKit deprecated APIs.


### [Version 4.0.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.0.1) (April 12, 2022)
  
##### Fixed
- Fixes deviceID so that it will be fetched from storage instead of memory variables.
- Fixes compile time errors when building sdk with CLEVERTAP_NO_INBOX_SUPPORT.
- Adds a check for uname() method when fetching platform name to avoid possible runtime crashes.

### [Version 4.0.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/4.0.0) (February 7, 2022)
  
##### Added
- Adds Custom Proxy Domain functionality for Push Impressions and Events
- Adds support for configurable CleverTap Profile identifiers

#### Changed
- Use `resource_bundle` instead of `resources` in podspec

### [Version 3.10.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.10.0) (Aug 23, 2021)

##### Added
- Adds public methods for suspending/discarding & resuming InApp Notifications
- Adds public methods to increment/decrement values set via User properties
- Custom Deep-link handling for App inbox, push notifications and in-app notifications

##### Changed
- Usage `clevertap-prod.com` instead of `wzrkt.com` 
- Usage `spiky.clevertap-prod.com` instead of `spiky.wzrkt.com`
- Refactor and Addresses iOS 15 beta fixes related to App inbox 
- Synchronize access for `deviceName` and `model` property

##### Fixed
- https://github.com/CleverTap/clevertap-ios-sdk/issues/103
- https://github.com/CleverTap/clevertap-ios-sdk/issues/137

### [Version 3.9.4](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.9.4) (May 17, 2021)

##### Added
- Adds `setFirstTabTitle` method to set the name of the first tab in App Inbox
- Adds `recordChargedEvent` to `CTJSInterface` class to allow raising Charged Event from JS
- Adds a feature to opt-out IDFV based on a flag in Info.plist or while setting up additional instances/configs

##### Changed
- Removes `profilePushGraphUser` and `profilePushGooglePlusUser` APIs

### [Version 3.9.3](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.9.3) (April 12, 2021)

##### Added
- Adds support for installation via Swift Package Manager
- Addresses - https://github.com/CleverTap/clevertap-ios-sdk/issues/70

##### Changed
- Refactored code related to `CTTelephonyNetworkInfo` to address - https://github.com/CleverTap/clevertap-ios-sdk/issues/103
- Removes Product Experiences (Screen AB/Dynamic Variables) related code

### [Version 3.9.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.9.2) (February 5, 2021)

##### Fixed
- Removes unknown JSON attributes while handling Test In-App Notification, Test App Inbox or Test Display Unit
- Makes `model` property `atomic` (thread-safe)
- Minor Performance improvements

### [Version 3.9.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.9.1) (October 8, 2020)

##### Added
- Adds TTL for In-Apps
- Allow choosing text(with colour) when no messages to display in App Inbox

##### Fixed
- Fixes misalignment of video for Interstitial In-Apps in landscape mode
- Handles header with icon misalignment in case of overflowing characters in portrait mode
- Handles In-App alignment when status bar is hidden

##### Changed
- Update minimum deployment target to iOS 9.0

### [Version 3.9.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.9.0) (August 29, 2020)

##### Added
- Adds support for Geofence

##### Changed
- Stop capturing IDFA and removes code that has the ability to access the device’s advertising identifier (IDFA)

### [Version 3.8.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.8.2) (August 4, 2020)

##### Fixed
- Removes radio listener `CTRadioAccessTechnologyDidChangeNotification` to fix the noticeable crashes in 13.x
- Fixes carthage build error on v3.8.1
  - Addresses - https://github.com/CleverTap/clevertap-ios-sdk/issues/72

##### Changed
- Use `serviceCurrentRadioAccessTechnology` over deprecated `currentRadioAccessTechnology` in CTTelephonyNetworkInfo

### [Version 3.8.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.8.1) (July 2, 2020)

- Adds public API to raise Notification Clicked event for Push Notifications
- Adds a callback to provide Push Notifications custom key-value pairs
- Performance improvements

### [Version 3.8.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.8.0) (May 11, 2020)
- Adds support for Product Config and Feature Flag as a part of Product Experiences feature
- Performance improvements

### [Version 3.7.3](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.7.3) (March 11, 2020)
- Adds public APIs for raising Notification Clicked and Viewed events for App Inbox
- Adds public APIS for marking inbox message as read and deleting inbox message per message ID
- Bug fixes and performance improvements

### [Version 3.7.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.7.2) (December 11, 2019)
- Adds support for Native Display
- Bug fixes and performance improvements

### [Version 3.7.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.7.1) (October 17, 2019)
- Bug fixes and performance improvements

### [Version 3.7.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.7.0) (September 25, 2019)
- Adds support for AB Tests. (in closed Beta)
- Adds support for SDWebImage version 5.1
- Disable Location API calls unless CLEVERTAP_LOCATION macro is set
- Bug fixes and performance improvements

### [Version 3.6.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.6.0) (May 30, 2019)
- Adds support for SDWebImage version 5.0 

### [Version 3.5.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.5.0) (May 17, 2019)
- Adds the ability to set a custom Device ID
- Adds the ability to record Notification Viewed event for Push Notifications
- Adds support to record events in a WebView
- Enables Javascript in Custom HTML In-Apps
- In-Apps and App Inbox Landscape layout improvements
- Fixes setting Facebook as the referrer from a Facebook login deeplink

### [Version 3.4.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.4.2) (March 3, 2019)
- Fix OnUserLogin bug

### [Version 3.4.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.4.1) (February 5, 2019)
- Added support for Landscape mode in custom HTML InApps and App Inbox
- Performance improvements for App Inbox

### [Version 3.4.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.4.0) (January 14, 2019)
- Adds support for App Inbox

### [Version 3.3.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.3.0) (October 26, 2018)
- Adds support for Native InApp Notifications

### [Version 3.2.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.2.2) (September 26, 2018)
- Update Build Info

### [Version 3.2.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.2.1) (September 26, 2018)
- Fix method swizzling issue

### [Version 3.2.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.2.0) (September 5, 2018)
- Adds support to create multiple instances
- Adds support for SSL-pinning
- Adds ability to go offline (disable sending logged events to server)
- Added support for integration via Carthage
- Moved from static to dynamic framework
- Various performance enhancements

### [Version 3.1.7](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.1.7) (May 3, 2018)
- Methods for GDPR compliance
- Various performance improvements

### [Version 3.1.6](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.1.6) (October 13, 2018)
- Fix AppEx deployment target in podspec

### [Version 3.1.5](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.1.5) (September 19, 2017)
- iOS 11/Xcode 9 update

### [Version 3.1.4](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.1.4) (June 30, 2017)
- Adds API to record Screen Views
- Adds tvOS support 
- Adds modulemap for Swift import

### [Version 3.1.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.1.2) (January 31, 2017)
- Various performance enhancements

### [Version 3.1.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.1.1) (December 15, 2016)
- Various performance enhancements

### [Version 3.1.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.1.0) (October 20, 2016)
- Various performance enhancements

### [Version 3.0.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/3.0.0) (September 24, 2016)
- iOS 10/Xcode 8 release, supports iOS versions 8+
- Adds support for Rich Push Notifications, App Extensions and watchOS apps

### [Version 2.2.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.2.2) (August 18, 2016)
- Fixes Xcode 8 -> Xcode 7 archiving issue

### [Version 2.2.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.2.1) (July 21, 2016)
- Patches NSDate handling in onUserLogin

### [Version 2.2.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.2.0) (July 19, 2016)
- Adds `onUserLogin` API to support multiple distinct user profiles per device
- Adds `getLocation` API

### [Version 2.1.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.1.2) (June 29, 2016)
- Fixes handling of deep links embedded in push notifications on app launch

### [Version 2.1.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.1.1) (June 24, 2016)
- Sending non primitive values for profile/event properties doesn’t abort the entire push (just skips that particular property)

### [Version 2.1.0](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.1.0) (May 08, 2016)
- Adds ability to receive InApp Notification button click callbacks with custom key-value pairs
- Adds support for dashboard analytics on specific InApp Notification button clicks

### [Version 2.0.10](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.0.10) (April 06, 2016)
- Adds support for Segment bundled integration
- Removes support for Segment webhook integration
- Fixes rare thread deadlock issue

### [Version 2.0.9](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.0.9) (March 15, 2016)
- Adds support for migrating from Parse.com push notifications
- Adds support for multi-value (JSONArray) user profile properties
- Adds support for In-App Notification display frequency capping

### [Version 2.0.7](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.0.7) (February 09, 2016)
- Handles obscure exception regarding UIViewController detection

### [Version 2.0.6](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.0.6) (February 03, 2016)
- Fixes extremely rare issue relating to CTTelephonyNetworkInfo

### [Version 2.0.5](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.0.5) (January 09, 2016)
- Added `setLocation` API: if your application is collecting location you can pass it to CleverTap for, among other things, more fine-grained geo-targeting and segmentation purposes
- Added support for Segment webhook/server-side integration

### [Version 2.0.4](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.0.4) (December 09, 2015)
- Dropped support for iOS 6 - only support 7.0 and above
- Added optional autoIntegrate method to automatically handle device token registration and
push notification/url referrer tracking, and set up a singleton instance of the CleverTap class. This is accomplished by proxying the AppDelegate and "inserting" a CleverTap AppDelegate behind the AppDelegate. The proxy will first call the AppDelegate and then call the CleverTap AppDelegate.
- Added notification of application code of User Profile synchronization via CleverTapSyncDelegate and/or NSNotification broadcast mechanism.
- Added ability to record custom error events: `recordErrorWithMessage:(NSString -)message andErrorCode:(int)code`

### [Version 2.0.2](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.0.2) (September 28, 2015)
- Added iOS 9/Xcode 7 bitcode support

### [Version 2.0.1](https://github.com/CleverTap/clevertap-ios-sdk/releases/tag/2.0.1) (September 5, 2015)
- We’re now CleverTap! All the existing APIs have been changed from WizRocket to CleverTap.


