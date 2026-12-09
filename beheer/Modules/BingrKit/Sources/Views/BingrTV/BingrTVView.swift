import Charts
import SwiftUI

/// Tab BingrTV (build 226): de eigen video's van Bingr opvoeren (titel, mp4-URL, cover-URL, optioneel 1080p-URL, beschrijving,
/// zichtbaar, volgorde), bewerken, verbergen en verwijderen, met daaronder de bekijkcijfers. Zelfde gegevens als de tab
/// BingrTV van het web-dashboard (acties `bingrtv_list` en `bingrtv_stats`).
struct BingrTVView: View {
    @Environment(Session.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage("bingrtvPeriod", store: UserDefaults.module) private var periodRaw = BingrTVPeriod.d30.rawValue
    @State private var list: BingrTVList?
    @State private var stats: BingrTVStats?
    @State private var error: String?
    @State private var statsError: String?
    @State private var editing: EditTarget?
    @State private var editingSeries: SeriesTarget?

    struct EditTarget: Identifiable {
        let id = UUID()
        let item: BingrTVItem?
    }

    struct SeriesTarget: Identifiable {
        let id = UUID()
        let item: BingrTVSeries?
    }

    private var period: BingrTVPeriod { BingrTVPeriod(rawValue: periodRaw) ?? .d30 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let error { NoticeBanner(text: error) }
                seriesCard
                itemsCard
                analytics
            }
            .padding(16)
        }
        .screenBackground()
        .navigationTitle("BingrTV")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { editing = EditTarget(item: nil) } label: { Label("Video opvoeren", systemImage: "film") }
                    Button { editingSeries = SeriesTarget(item: nil) } label: { Label("Serie opvoeren", systemImage: "rectangle.stack") }
                } label: { Label("Opvoeren", systemImage: "plus") }
            }
        }
        .sheet(item: $editing) { t in
            NavigationStack {
                BingrTVEditView(item: t.item, series: list?.series ?? []) { await loadList() }
            }
        }
        .sheet(item: $editingSeries) { t in
            NavigationStack {
                BingrTVSeriesEditView(item: t.item) { await loadList() }
            }
        }
        .refreshableCommand { await loadList(); await loadStats() }
        .task { await loadList() }
        .task(id: periodRaw) { await loadStats() }
    }

    // MARK: series

    private var seriesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: String(localized: "Series"), subtitle: String(localized: "Een serie bundelt video's als afleveringen; in Series verschijnt één kaart per serie"))
            if let l = list {
                if l.series.isEmpty {
                    EmptyText(text: String(localized: "Nog geen series. Kies + en dan Serie opvoeren."))
                }
                ForEach(l.series) { s in
                    Button { editingSeries = SeriesTarget(item: s) } label: { seriesRow(s) }
                        .buttonStyle(.plain)
                    if s.id != l.series.last?.id { Divider().overlay(Color.white.opacity(0.08)) }
                }
            } else if error == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .card()
    }

    private func seriesRow(_ s: BingrTVSeries) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(s.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Chip(text: s.visible ? String(localized: "Zichtbaar") : String(localized: "Verborgen"), tone: s.visible ? .good : .warn)
                    Text("volgorde \(s.sort)").font(.caption).foregroundStyle(Color.textSecondary)
                }
                Text(Fmt.plural(s.episodes, String(localized: "aflevering"), String(localized: "afleveringen")))
                    .font(.caption).foregroundStyle(Color.textDim)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.textDim)
        }
        .contentShape(Rectangle())
    }

    // MARK: video's

    private var itemsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: String(localized: "Video's"), subtitle: String(localized: "Elke video is een zender in Live TV en/of een aflevering in Series; tik om te bewerken of te verplaatsen"))
            if let l = list {
                if l.items.isEmpty {
                    EmptyText(text: String(localized: "Nog geen video's. Tik op + om er een op te voeren."))
                }
                ForEach(l.items) { it in
                    Button { editing = EditTarget(item: it) } label: { row(it) }
                        .buttonStyle(.plain)
                    if it.id != l.items.last?.id { Divider().overlay(Color.white.opacity(0.08)) }
                }
            } else if error == nil {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .card()
    }

    private func row(_ it: BingrTVItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(it.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Chip(text: it.visible ? String(localized: "Zichtbaar") : String(localized: "Verborgen"), tone: it.visible ? .good : .warn)
                    Chip(text: BingrTVPlacement(live: it.showLive, series: it.showSeries).title, tone: .neutral)
                    if it.videoHd != nil { Chip(text: "1080p") }
                    Text("volgorde \(it.sort)").font(.caption).foregroundStyle(Color.textSecondary)
                }
                if let line = seriesLine(it) {
                    Text(line).font(.caption).foregroundStyle(Color.textSecondary).lineLimit(1)
                }
                Text("\(Fmt.plural(it.plays, String(localized: "sessie"), String(localized: "sessies"))) · \(Fmt.duration(seconds: it.seconds))")
                    .font(.caption).foregroundStyle(Color.textDim)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.textDim)
        }
        .contentShape(Rectangle())
    }

    /// "Serienaam · S1 E2" voor een video in een serie, anders nil.
    private func seriesLine(_ it: BingrTVItem) -> String? {
        guard let sid = it.seriesId else { return nil }
        let name: String = list?.seriesTitle(sid) ?? String(localized: "Onbekende serie")
        return "\(name) · S\(it.season) E\(it.episode)"
    }

    // MARK: analytics

    @ViewBuilder private var analytics: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: String(localized: "Bekijkcijfers"), subtitle: String(localized: "Anoniem per afspeelsessie; geen account, e-mail of IP"))
            Picker("Periode", selection: $periodRaw) {
                ForEach(BingrTVPeriod.allCases) { p in Text(p.title).tag(p.rawValue) }
            }
            .pickerStyle(.segmented)
            if let statsError { NoticeBanner(text: statsError) }
        }
        .card()
        if let s = stats {
            let cols = [GridItem(.adaptive(minimum: sizeClass == .regular ? 200 : 150), spacing: 12)]
            LazyVGrid(columns: cols, spacing: 12) {
                KPITile(label: String(localized: "Kijktijd"), value: Fmt.duration(seconds: s.seconds), hint: hours(s.seconds))
                KPITile(label: String(localized: "Sessies"), value: Fmt.num(s.sessions), hint: String(localized: "\(Fmt.num(s.items)) video's bekeken"))
                KPITile(label: String(localized: "Apparaattypes"), value: Fmt.num(s.devices), hint: period.title)
                KPITile(label: String(localized: "Gemiddeld"), value: Fmt.duration(seconds: s.sessions > 0 ? s.seconds / s.sessions : 0), hint: String(localized: "per sessie"))
            }
            dayCard(s)
            splitCard(String(localized: "Per scherm"), rows: s.bySurface.map { BingrTVSplit.relabeled($0, BingrTVLabels.surface($0.label)) })
            splitCard(String(localized: "Per platform"), rows: s.byPlatform.map { BingrTVSplit.relabeled($0, Labels.platform($0.label)) })
            splitCard(String(localized: "Per apparaat"), rows: s.byDevice, note: String(localized: "Top 25"))
            itemSplitCard(s)
        }
    }

    private func hours(_ seconds: Int) -> String {
        let h = Double(seconds) / 3600
        return String(localized: "\(h.formatted(.number.precision(.fractionLength(0...1)).locale(Fmt.nl))) uur totaal")
    }

    private func dayCard(_ s: BingrTVStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: String(localized: "Per dag"), subtitle: String(localized: "Kijktijd in minuten"))
            if s.byDay.count < 1 {
                EmptyText(text: String(localized: "Nog geen gegevens."))
            } else {
                Chart(s.byDay) { d in
                    BarMark(x: .value("Dag", d.date ?? Date(), unit: .day), y: .value("Minuten", Double(d.seconds) / 60))
                        .foregroundStyle(Color.bingrRed)
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel()
                    }
                }
                .frame(height: 180)
            }
        }
        .card()
    }

    private func splitCard(_ title: String, rows: [BingrTVSplit], note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: title, subtitle: note ?? String(localized: "Kijktijd in minuten, tussen haakjes het aantal sessies"))
            HBarList(rows: rows.map {
                HBarList.Row(label: $0.label, detail: String(localized: "\(Fmt.num($0.sessions))×"), value: Int((Double($0.seconds) / 60).rounded()))
            })
        }
        .card()
    }

    private func itemSplitCard(_ s: BingrTVStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: String(localized: "Per video"), subtitle: String(localized: "Kijktijd in minuten; sessies in Live TV en Series"))
            HBarList(rows: s.byItem.map {
                HBarList.Row(label: $0.label, detail: String(localized: "\(Fmt.num($0.live)) live · \(Fmt.num($0.series)) series"),
                             value: Int((Double($0.seconds) / 60).rounded()))
            })
        }
        .card()
    }

    // MARK: laden

    private func loadList() async {
        do {
            let j = try await session.call("bingrtv_list")
            list = BingrTVList(j)
            error = nil
        } catch {
            if !(error is CancellationError) { self.error = Self.message(error) }
        }
    }

    private func loadStats() async {
        do {
            let j = try await session.call("bingrtv_stats", ["days": period.rawValue])
            stats = BingrTVStats(j)
            statsError = nil
        } catch {
            if !(error is CancellationError) { self.statsError = Self.message(error) }
        }
    }

    private static func message(_ e: Error) -> String {
        if let a = e as? APIError {
            if a.code == "unknown_action" { return String(localized: "De server kent BingrTV nog niet (workflow Admin-functie in bingr-beheer draaien).") }
            return a.errorDescription ?? APIError.text("server_error")
        }
        return APIError.text("server_error")
    }
}
