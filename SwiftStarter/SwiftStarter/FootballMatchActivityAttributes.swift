#if canImport(ActivityKit)
import ActivityKit
import Foundation

/// Static and dynamic data for the Football Match Live Activity.
///
/// This activity is the sample for Apple's broadcast push (iOS 18+). Many phones follow the same
/// match, so a score update goes to one channel instead of one push per phone.
///
/// - Static attributes are set once when the activity starts and never change.
/// - `ContentState` changes with every kick off, goal, half time and full time push.
///
/// Both the app and the FootballMatchWidget extension compile this file, so it must not import
/// CleverTapSDK.
@available(iOS 16.2, *)
struct FootballMatchActivityAttributes: ActivityAttributes {

    // MARK: - ContentState (dynamic, sent again with every update or end push)

    struct ContentState: Codable, Hashable {
        /// Goals for the home team.
        var homeScore: Int
        /// Goals for the away team.
        var awayScore: Int
        /// Match minute shown next to the score, e.g. 67.
        var minute: Int
        /// Match period: "1H", "HT", "2H" or "FT".
        var period: String
        /// Latest highlight, e.g. "Goal! Silva 67'".
        var lastEvent: String?
        /// CleverTap milestone id. It changes across start, update and end, so it rides in
        /// `content-state`, the only part the app can read on update and end.
        var wzrk_milestoneId: String?
        /// CleverTap per-send push id. It changes on every push, so it lives here too.
        var wzrk_pid: String?
    }

    // MARK: - CleverTap wzrk (fixed fields, inside aps.attributes at start)
    //
    // Same fields as FoodOrderActivityAttributes, plus the broadcast channel id. Declare every
    // field with the type the backend sends. A type that does not match the JSON makes the whole
    // attributes decode fail, and the activity does not start.
    struct Wzrk: Codable, Hashable {
        var wzrk_activityId: String?
        var wzrk_activityType: Int?
        var wzrk_id: String?        // campaign id, a composite string such as "1784798893_20260916"
        var wzrk_acct_id: String?   // account id, used by the SDK to check the recording instance
        var wzrk_rnv: Bool?         // JSON key is "W$rnv" (mapped below)
        /// The broadcast channel this activity listens to, as the base64 APNs channel id.
        /// TODO(verify): placeholder key name until the SDK-6469 backend contract is final.
        var wzrk_channelId: String?

        enum CodingKeys: String, CodingKey {
            case wzrk_activityId, wzrk_activityType, wzrk_id, wzrk_acct_id, wzrk_channelId
            case wzrk_rnv = "W$rnv"
        }
    }

    // MARK: - Static attributes

    /// Full team names, e.g. "Argentina".
    var homeTeam: String
    var awayTeam: String
    /// Three letter codes for tight spaces like the Dynamic Island, e.g. "ARG".
    var homeShort: String
    var awayShort: String
    /// Competition name shown in the header, e.g. "World Cup Final".
    var competition: String
    /// Match identifier, used for the click deep link when there is no wzrk_activityId.
    var matchId: String
    /// Fixed CleverTap campaign attribution, injected by the backend into `aps.attributes` at start.
    var wzrk: Wzrk?
}
#endif
