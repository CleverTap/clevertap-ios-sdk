import UIKit
import UserNotifications
import CleverTapSDK
import WatchConnectivity
#if canImport(ActivityKit)
import ActivityKit
#endif

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate, WCSessionDelegate, CleverTapPushNotificationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Override point for customization after application launch.
        // register for push notifications
        registerForPush()
        CleverTap.registerCustom(inAppTemplates: CTCustomTemplatesProducer())
        
        // Configure and init the default shared CleverTap instance (add CleverTap Account ID and Account Token in your .plist file)
        CleverTap.autoIntegrate()
        CleverTap.setDebugLevel(CleverTapLogLevel.debug.rawValue)
        CleverTap.sharedInstance()?.enableDeviceNetworkInfoReporting(true)
        
        // Configure and init an additional instance
        let ctConfig = CleverTapInstanceConfig.init(accountId: "R65-RR9-9R5Z", accountToken: "c22-562")
        ctConfig.logLevel = .off
        ctConfig.disableIDFV = true
        ctConfig.enableFileProtection = false
        let cleverTapAdditionalInstance = CleverTap.instance(with: ctConfig)
        NSLog("additional CleverTap instance created for accountID: %@", cleverTapAdditionalInstance.config.accountId)
        
        cleverTapAdditionalInstance.setPushNotificationDelegate(self)
        
        // watchOS session
        checkSession()

        // ── CleverTap Live Activities Setup (Push-to-Start, iOS 17.2+) ─────────
        //
        // Activities are started by the CleverTap backend only. Register the PTS
        // capability early so iOS delivers the push-to-start token to the SDK and the
        // SDK re-attaches to any running activities. Must be called as early as possible —
        // iOS only generates PTS tokens on the first launch after a device restart.
        //
        if #available(iOS 17.2, *) {
            CleverTap.sharedInstance()?.registerPushToStart(
                Activity<FoodOrderActivityAttributes>.self,
                name: "FoodOrderActivityAttributes"
            )
            // Football match is the broadcast (channel) sample. Each attributes type gets its own
            // push-to-start token from iOS, but the backend keeps only one token per device, so
            // register one type at a time. To test the football card, uncomment this and comment
            // out the Food Order registration above.
//            CleverTap.sharedInstance()?.registerPushToStart(
//                Activity<FootballMatchActivityAttributes>.self,
//                name: "FootballMatchActivityAttributes"
//            )
        }

        // IMPRESSION: start the observer that fires the impression API automatically when an
        // activity is shown (see LiveActivityImpressionObserver).
        if #available(iOS 16.2, *) {
            LiveActivityImpressionObserver.shared.start()
        }
        // ─────────────────────────────────────────────────────────────────────

        return true
    }

    func checkSession() {
        guard WCSession.isSupported() else {
            print("Session is not supported")
            return
        }
        
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }
  
    // MARK: - Setup Push Notifications
    
    func registerForPush() {
        // Register for Push notifications
        UNUserNotificationCenter.current().delegate = self
        // request Permissions
        UNUserNotificationCenter.current().requestAuthorization(options: [.sound, .badge, .alert], completionHandler: {granted, error in
            if granted {
                DispatchQueue.main.async {
                    UIApplication.shared.registerForRemoteNotifications()
                }
            }
        })
    }
    
    // MARK: - Notification Delegates
    
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        NSLog("%@: failed to register for remote notifications: %@", self.description, error.localizedDescription)
    }
    
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        NSLog("%@: registered for remote notifications: %@", self.description, deviceToken.description)
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        
        NSLog("%@: did receive notification response: %@", self.description, response.notification.request.content.userInfo)
        completionHandler()
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        NSLog("%@: will present notification: %@", self.description, notification.request.content.userInfo)
        CleverTap.handleWillPresent(notification, withDefaultOptions: [.badge, .sound, .alert], completionHandler: completionHandler)
    }
    
    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable : Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        NSLog("%@: did receive remote notification completionhandler: %@", self.description, userInfo)
        completionHandler(UIBackgroundFetchResult.noData)
    }
    
    func pushNotificationTapped(withCustomExtras customExtras: [AnyHashable : Any]!) {
        NSLog("pushNotificationTapped: customExtras: ", customExtras)
    }
    
    // MARK: - Handle URL
    
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey : Any] = [:]) -> Bool {
        NSLog("%@: open  url: %@ with options: %@", self.description, url.absoluteString, options)

        // Record a "Live Activity Clicked" event when the user taps the Food Order Live
        // Activity on the lock screen or Dynamic Island. Click is an opt-in client-side API.
        // The widget's widgetURL carries only the activity id (a URL can't carry the live,
        // changing wzrk). So we look up the running Activity and let the SDK read the full wzrk
        // (attributes + CURRENT content-state) — the same 4 fields, with the milestone current
        // at click time — exactly like the impression.
        // widgetURL: swiftstarter://liveactivity?tag=<wzrk_activityId>&type=<type>
        if url.scheme == "swiftstarter", url.host == "liveactivity",
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            let activityId = components.queryItems?.first(where: { $0.name == "tag" })?.value ?? ""
            let type = components.queryItems?.first(where: { $0.name == "type" })?.value
            if !activityId.isEmpty, #available(iOS 16.2, *) {
                recordLiveActivityClick(activityId: activityId, type: type)
            }
        }

        return true
    }

    /// Looks up the tapped activity in the list for its attributes type (the `type` query item
    /// of the widget URL) and records the click with its current wzrk.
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
        // The activity is no longer running, so report with what the deep link carried.
        cleverTap?.recordLiveActivityClicked(wzrk: ["wzrk_activityId": activityId])
    }
    
    // MARK: - Application Life cycle

    func applicationWillResignActive(_ application: UIApplication) {
        // Sent when the application is about to move from active to inactive state. This can occur for certain types of temporary interruptions (such as an incoming phone call or SMS message) or when the user quits the application and it begins the transition to the background state.
        // Use this method to pause ongoing tasks, disable timers, and invalidate graphics rendering callbacks. Games should use this method to pause the game.
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        // Use this method to release shared resources, save user data, invalidate timers, and store enough application state information to restore your application to its current state in case it is terminated later.
        // If your application supports background execution, this method is called instead of applicationWillTerminate: when the user quits.
    }

    func applicationWillEnterForeground(_ application: UIApplication) {
        // Called as part of the transition from the background to the active state; here you can undo many of the changes made on entering the background.
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        // Restart any tasks that were paused (or not yet started) while the application was inactive. If the application was previously in the background, optionally refresh the user interface.
    }

    func applicationWillTerminate(_ application: UIApplication) {
        // Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
    }
    
    //MARK: - WCSessionDelegate
    
    /** Called when the session has completed activation. If session state is WCSessionActivationStateNotActivated there will be an error with more details. */
    @available(iOS 9.3, *)
    public func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        // no-op for demo purposes
    }
    
    /** Called when the session can no longer be used to modify or add any new transfers and, all interactive messages will be cancelled, but delegate callbacks for background transfers can still occur. This will happen when the selected watch is being changed. */
    @available(iOS 9.3, *)
    public func sessionDidBecomeInactive(_ session: WCSession) {
        // no-op for demo purposes
    }
    
    
    /** Called when all delegate callbacks for the previously selected watch has occurred. The session can be re-activated for the now selected watch using activateSession. */
    @available(iOS 9.3, *)
    public func sessionDidDeactivate(_ session: WCSession) {
        // no-op for demo purposes
    }
    
    /** Called on the delegate of the receiver. Will be called on startup if the incoming message caused the receiver to launch. */
    @available(iOS 9.0, *)
    public func session(_ session: WCSession, didReceiveMessage message: [String : Any]) {
        let handled = CleverTap.sharedInstance()?.handleMessage(message, forWatch: session)
        if (!handled!) {
            // handle the message as its not a CleverTap Message
        }
    }
    
    /** Called on the delegate of the receiver when the sender sends a message that expects a reply. Will be called on startup if the incoming message caused the receiver to launch. */
    @available(iOS 9.0, *)
    public func session(_ session: WCSession, didReceiveMessage message: [String : Any], replyHandler: @escaping ([String : Any]) -> Swift.Void) {
        let handled = CleverTap.sharedInstance()?.handleMessage(message, forWatch: session)
        if (!handled!) {
            // handle the message as its not a CleverTap Message
        }
    }
}

// MARK: - UIScene lifecycle
//
// Built with the Xcode 27 SDK, the UIScene lifecycle is a launch requirement: without a
// scene manifest + delegate the app only warns on iOS 26 but fails to launch on iOS 27,
// so the window is created here instead of relying on the legacy app-delegate `window`.
// See Info.plist > UIApplicationSceneManifest.
class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = UIStoryboard(name: "Main", bundle: nil).instantiateInitialViewController()
        self.window = window
        window.makeKeyAndVisible()

        // Cold-start deep link (e.g. tapping the Food Order Live Activity) arrives here now.
        connectionOptions.urlContexts.forEach { forwardDeepLink($0.url) }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        // Warm deep links reach the scene delegate instead of application(_:open:options:).
        URLContexts.forEach { forwardDeepLink($0.url) }
    }

    private func forwardDeepLink(_ url: URL) {
        _ = (UIApplication.shared.delegate as? AppDelegate)?
            .application(UIApplication.shared, open: url, options: [:])
    }
}

