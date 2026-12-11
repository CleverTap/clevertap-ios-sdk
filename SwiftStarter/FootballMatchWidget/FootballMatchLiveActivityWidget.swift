import ActivityKit
import WidgetKit
import SwiftUI

// MARK: - Football Match Live Activity Widget

@available(iOS 16.2, *)
struct FootballMatchLiveActivityWidget: Widget {

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FootballMatchActivityAttributes.self) { context in
            // Lock Screen and notification banner
            FootballMatchLockScreenView(attributes: context.attributes, state: context.state)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                // A fixed dark pitch colour with white text. A system background turns into
                // light glass on the Lock Screen, where grey secondary text becomes unreadable.
                .activityBackgroundTint(FootballMatchLockScreenView.pitch)
                .activitySystemActionForegroundColor(.white)
                // widgetURL is not shared between surfaces, so set it here and on the island.
                .widgetURL(Self.clickURL(for: context.attributes))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    FootballTeamScoreView(name: context.attributes.homeShort, score: context.state.homeScore)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FootballTeamScoreView(name: context.attributes.awayShort, score: context.state.awayScore)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(Self.clockText(for: context.state))
                        .font(.caption)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(.green)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.lastEvent ?? context.attributes.competition)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            } compactLeading: {
                Text("\(context.attributes.homeShort) \(context.state.homeScore)")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .monospacedDigit()
            } compactTrailing: {
                Text("\(context.state.awayScore) \(context.attributes.awayShort)")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .monospacedDigit()
            } minimal: {
                Image(systemName: "soccerball")
                    .foregroundColor(.green)
            }
            .widgetURL(Self.clickURL(for: context.attributes))
            .keylineTint(.green)
        }
    }

    /// Deep link used by both the Lock Screen and the Dynamic Island, so a tap on either one
    /// reaches `application(_:open:options:)` and is recorded as a click. Carries
    /// `wzrk_activityId` (falls back to the match id) and the attributes type, so the app looks
    /// up the right activity list. Built with URLComponents so reserved characters survive.
    static func clickURL(for attributes: FootballMatchActivityAttributes) -> URL? {
        let tag = attributes.wzrk?.wzrk_activityId ?? "football-\(attributes.matchId)"
        var components = URLComponents()
        components.scheme = "swiftstarter"
        components.host = "liveactivity"
        components.queryItems = [
            URLQueryItem(name: "tag", value: tag),
            URLQueryItem(name: "type", value: "FootballMatchActivityAttributes")
        ]
        return components.url
    }

    /// "67'" while the ball is in play, otherwise the period in words.
    static func clockText(for state: FootballMatchActivityAttributes.ContentState) -> String {
        switch state.period {
        case "HT": return "Half time"
        case "FT": return "Full time"
        default: return "\(state.minute)'"
        }
    }
}

// MARK: - Team and score (Dynamic Island expanded)

@available(iOS 16.2, *)
struct FootballTeamScoreView: View {
    let name: String
    let score: Int

    var body: some View {
        VStack(spacing: 2) {
            Text(name)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text("\(score)")
                .font(.title2)
                .fontWeight(.bold)
                .monospacedDigit()
        }
    }
}

// MARK: - Lock Screen / Banner View

@available(iOS 16.2, *)
struct FootballMatchLockScreenView: View {
    let attributes: FootballMatchActivityAttributes
    let state: FootballMatchActivityAttributes.ContentState

    /// Dark pitch green behind the Lock Screen card.
    static let pitch = Color(red: 0.05, green: 0.22, blue: 0.12)
    /// Bright green for the live clock, readable on `pitch`.
    private static let live = Color(red: 0.45, green: 0.95, blue: 0.55)
    private static let muted = Color.white.opacity(0.7)

    var body: some View {
        VStack(spacing: 10) {
            // Header: competition + match clock
            HStack {
                Image(systemName: "soccerball")
                    .foregroundColor(Self.live)
                Text(attributes.competition)
                    .font(.caption)
                    .foregroundColor(Self.muted)
                    .lineLimit(1)
                Spacer()
                Text(FootballMatchLiveActivityWidget.clockText(for: state))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundColor(state.period == "FT" ? Self.muted : Self.live)
            }

            // Scoreboard
            HStack(alignment: .center) {
                teamColumn(name: attributes.homeTeam, short: attributes.homeShort)
                Spacer()
                Text("\(state.homeScore)  -  \(state.awayScore)")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                Spacer()
                teamColumn(name: attributes.awayTeam, short: attributes.awayShort)
            }

            // Latest highlight
            if let lastEvent = state.lastEvent, !lastEvent.isEmpty {
                Text(lastEvent)
                    .font(.subheadline)
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func teamColumn(name: String, short: String) -> some View {
        VStack(spacing: 2) {
            Text(short)
                .font(.headline)
                .foregroundColor(.white)
            Text(name)
                .font(.caption2)
                .foregroundColor(Self.muted)
                .lineLimit(1)
        }
        .frame(width: 80)
    }
}
