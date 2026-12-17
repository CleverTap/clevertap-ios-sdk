import WidgetKit
import SwiftUI

@main
struct FootballMatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 16.2, *) {
            FootballMatchLiveActivityWidget()
        }
    }
}
