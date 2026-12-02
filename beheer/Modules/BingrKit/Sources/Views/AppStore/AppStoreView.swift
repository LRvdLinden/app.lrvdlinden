import SwiftUI

/// App Store: alleen-lezen momentopname van Bingr uit App Store Connect (actie `appstore`, zelfde gegevens als de tab App Store van
/// het web-dashboard): versies en reviewstatus per platform, builds, TestFlight, klantreviews en producten. Er wordt niets aangepast;
/// nooit namen of e-mailadressen van testers of recensenten.
struct AppStoreView: View {
    @Environment(Session.self) private var session
    @State private var data: AppStoreSnapshot?
    @State private var error: String?
    @State private var busy = false

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let error { NoticeBanner(text: error) }
                if let d = data {
                    if !d.configured {
                        card { EmptyText(text: "App Store Connect staat niet aan: de GitHub-secrets ontbreken (workflow Backend).") }
                    } else {
                        card {
                            CardHeader(title: d.appName, subtitle: "Opgehaald \(Fmt.dateTime(d.at)) · rechtstreeks uit App Store Connect, alleen lezen")
                            if d.errors.isEmpty {
                                Chip(text: "Alles opgehaald", tone: .good, icon: "checkmark.circle.fill")
                            } else {
                                Chip(text: "\(d.errors.count) \(d.errors.count == 1 ? "onderdeel" : "onderdelen") niet opgehaald", tone: .warn, icon: "exclamationmark.triangle.fill")
                                Text(d.errors.keys.sorted().map { "\($0): \(AppStoreSnapshot.errorText(d.errors[$0] ?? ""))" }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(Color.textSecondary)
                            }
                            LazyVGrid(columns: columns, spacing: 12) {
                                KPITile(label: "Beoordeling", value: d.reviewAverage.map { String(format: "%.2f ★", $0).replacingOccurrences(of: ".", with: ",") } ?? "—",
                                        hint: d.hasReviews ? "\(Fmt.num(d.reviewTotal)) reviews" : "")
                                KPITile(label: "In review", value: Fmt.num(d.inReview), hint: "platforms")
                                KPITile(label: "Nieuwste build", value: d.builds.first?.build ?? "—", hint: "\(Fmt.num(d.buildsTotal)) builds in totaal")
                                KPITile(label: "Testers", value: d.hasTestflight ? Fmt.num(d.testers) : "—", hint: "\(d.groups.count) groepen")
                                KPITile(label: "Crashes (TestFlight)", value: d.hasTestflight ? Fmt.num(d.crashTotal) : "—", hint: "ingestuurd door testers")
                                KPITile(label: "Feedback (TestFlight)", value: d.hasTestflight ? Fmt.num(d.feedbackTotal) : "—", hint: "met schermafbeelding")
                            }
                        }
                        card {
                            CardHeader(title: "Versies en review", subtitle: "Nieuwste versie per platform")
                            if d.platforms.isEmpty { EmptyText(text: "Geen versies.") }
                            ForEach(d.platforms) { p in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text("\(p.platformText) · \(p.version)").font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text(AppStoreSnapshot.stateText(p.state)).font(.subheadline)
                                            .foregroundStyle(AppStoreSnapshot.isBad(p.state) ? Color.tone(.bad) : Color.textSecondary)
                                    }
                                    if let rs = p.reviewState {
                                        Text("Laatste reviewinzending: \(AppStoreSnapshot.stateText(rs)) · \(Fmt.dateTime(p.reviewSubmitted))").font(.caption).foregroundStyle(Color.textSecondary)
                                    }
                                }
                            }
                        }
                        card {
                            CardHeader(title: "Nieuwste builds", subtitle: "\(Fmt.num(d.buildsTotal)) builds in totaal")
                            if d.builds.isEmpty { EmptyText(text: "Geen builds.") }
                            ForEach(d.builds.prefix(15)) { b in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Build \(b.build) · \(b.platformText)").font(.subheadline.weight(.semibold))
                                        Text("\(b.version) · \(Fmt.dateTime(b.uploaded))").font(.caption).foregroundStyle(Color.textSecondary)
                                    }
                                    Spacer()
                                    Text(b.expired ? "Verlopen" : AppStoreSnapshot.stateText(b.state)).font(.caption)
                                        .foregroundStyle(AppStoreSnapshot.isBad(b.state) ? Color.tone(.bad) : Color.textSecondary)
                                }
                            }
                        }
                        card {
                            CardHeader(title: "Klantreviews", subtitle: d.hasReviews ? "Gemiddeld \(d.reviewAverage.map { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? "—") uit de laatste \(Fmt.num(d.reviewSample))" : "Niet opgehaald")
                            if d.hasReviews {
                                Text((0..<5).reversed().map { "\($0 + 1)★ \(Fmt.num(d.distribution[$0]))" }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(Color.textSecondary)
                                if d.reviews.isEmpty { EmptyText(text: "Nog geen reviews.") }
                            } else {
                                EmptyText(text: "Reviews niet opgehaald: \(AppStoreSnapshot.errorText(d.errors["reviews"] ?? "")).")
                            }
                            ForEach(d.reviews) { r in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(String(repeating: "★", count: max(0, min(5, r.rating)))).font(.subheadline).foregroundStyle(Color.tone(.warn))
                                        Spacer()
                                        Text("\(r.territory) · \(Fmt.dateTime(r.created))").font(.caption).foregroundStyle(Color.textSecondary)
                                    }
                                    if !r.title.isEmpty { Text(r.title).font(.subheadline.weight(.semibold)) }
                                    if !r.body.isEmpty { Text(r.body).font(.callout).foregroundStyle(Color.textSecondary) }
                                }
                            }
                        }
                        card {
                            CardHeader(title: "TestFlight", subtitle: d.hasTestflight ? "Testers: \(Fmt.num(d.testers)) · groepen: \(d.groups.isEmpty ? "—" : d.groups.joined(separator: ", "))" : "Niet opgehaald")
                            if d.hasTestflight, d.feedback.isEmpty { EmptyText(text: "Geen crashes of feedback.") }
                            if !d.hasTestflight { EmptyText(text: "TestFlight niet opgehaald: \(AppStoreSnapshot.errorText(d.errors["testflight"] ?? "")).") }
                            ForEach(d.feedback) { f in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text("\(f.kind) · \(f.device) · \(f.os)").font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text(Fmt.dateTime(f.created)).font(.caption).foregroundStyle(Color.textSecondary)
                                    }
                                    if !f.comment.isEmpty { Text(f.comment).font(.caption).foregroundStyle(Color.textSecondary) }
                                }
                            }
                        }
                        card {
                            CardHeader(title: "Producten", subtitle: "Abonnementen en Lifetime")
                            if d.products.isEmpty { EmptyText(text: d.errors["products"] == nil ? "Geen producten." : "Niet opgehaald.") }
                            ForEach(d.products) { p in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.productID).font(.subheadline.weight(.semibold))
                                        Text(p.period == "—" ? p.kind : "\(p.kind) · \(p.period)").font(.caption).foregroundStyle(Color.textSecondary)
                                    }
                                    Spacer()
                                    Text(AppStoreSnapshot.stateText(p.state)).font(.caption)
                                        .foregroundStyle(AppStoreSnapshot.isBad(p.state) ? Color.tone(.bad) : Color.textSecondary)
                                }
                            }
                            Text("Server-meldingen (V2) ingesteld: \(d.statusURLSet ? "ja (versie \(d.statusURLVersion.isEmpty ? "?" : d.statusURLVersion))" : "nee") · Analytics-aanvraag: \(d.analytics.isEmpty ? "geen" : d.analytics.joined(separator: ", "))")
                                .font(.caption2).foregroundStyle(Color.textDim)
                        }
                    }
                } else if error == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(24)
                }
            }
            .padding(16)
        }
        .screenBackground()
        .navigationTitle("App Store")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { Task { await load() } } label: { Label("Vernieuwen", systemImage: "arrow.clockwise") }.disabled(busy)
            }
        }
        .refreshableCommand { await load() }
        .task { if data == nil { await load() } }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
    }

    private func load() async {
        if busy { return }
        busy = true
        defer { busy = false }
        do {
            data = AppStoreSnapshot(try await session.call("appstore"))
            error = nil
        } catch {
            if !(error is CancellationError) { self.error = (error as? APIError)?.errorDescription ?? APIError.text("server_error") }
        }
    }
}
