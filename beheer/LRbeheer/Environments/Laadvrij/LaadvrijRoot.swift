import SwiftUI

/// Beheeromgeving Laadvrij: de statistieken van stats.lrvdlinden.app (App Store, Android, website, updates,
/// TestFlight-feedback, reviews, TestFlight en weekoverzicht), net als Weekdot en BackupTools.
/// Gevolgde laadpalen en verstuurde laadpaalmeldingen staan in het web-beheer: laadvrij.lrvdlinden.app/beheer.
struct LaadvrijRoot: View {
    var body: some View {
        StatsSection(env: .laadvrij)
    }
}
