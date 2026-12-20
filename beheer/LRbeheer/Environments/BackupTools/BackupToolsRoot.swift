import SwiftUI

/// Beheeromgeving BackupTools: de statistieken van stats.lrvdlinden.app (App Store, Android met minimumversie,
/// website, updates, TestFlight-feedback, reviews, TestFlight en weekoverzicht), net als Weekdot.
/// Het web-beheer staat op backuptools.lrvdlinden.app/beheer (update-meldingen naar iPhone/iPad en Mac).
struct BackupToolsRoot: View {
    var body: some View {
        StatsSection(env: .backuptools)
    }
}
