import SwiftUI

/// Beheeromgeving Weekdot: sinds de overstap naar stats.lrvdlinden.app dezelfde statistieken als de andere apps
/// (App Store, Android met minimumversie, website, updates, TestFlight-feedback, reviews, TestFlight en weekoverzicht).
/// Het web-beheer staat op stats.lrvdlinden.app/#weekdot.
struct WeekdotRoot: View {
    var body: some View {
        StatsSection(env: .weekdot)
    }
}
