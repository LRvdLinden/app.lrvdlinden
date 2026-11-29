import SwiftUI

/// Build 59 (LRbeheer 85): verplichte update, zoals de tab App-update van het web-dashboard. Per groep (Apple, Android) een schakelaar, een
/// minimum build (met Nieuwste) en een optionele https-link; aanzetten vraagt een bevestiging. Daaronder het sjabloon voor oude
/// builds (pushmelding naar toestellen met een lagere build). Acties app_update, app_update_set en app_update_old_push.
struct AppUpdateView: View {
    @Environment(Session.self) private var session
    @State private var overview: AppUpdateOverview?
    @State private var loadError: String?

    var body: some View {
        Form {
            Section {
                Text("Wie een oudere build heeft dan het minimum, krijgt een blokkerende popup met een knop naar de App Store (Apple) of de APK (Android). Web en Windows krijgen hem niet. Dit werkt alleen in builds die de popup bevatten (build 201 en nieuwer); oudere builds zien niets.")
                    .font(.footnote).foregroundStyle(Color.textDim)
            }
            if let o = overview {
                ForEach(AppUpdateOverview.groups, id: \.id) { g in
                    AppUpdateGroupSection(group: g, overview: o, onChange: { await load() })
                }
            } else if let loadError {
                Text(loadError).foregroundStyle(Color.warn)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("App-update")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            overview = AppUpdateOverview(try await session.call("app_update"))
            loadError = nil
        } catch {
            if (error as? APIError)?.code != "auth" { loadError = error.localizedDescription }
        }
    }
}

private struct AppUpdateGroupSection: View {
    let group: (id: String, title: String)
    let overview: AppUpdateOverview
    let onChange: () async -> Void

    @Environment(Session.self) private var session
    @State private var enabled = false
    @State private var minText = ""
    @State private var urlText = ""
    @State private var belowText = ""
    @State private var busy = false
    @State private var errorText: String?
    @State private var countText: String?
    @State private var confirmEnable = false
    @State private var confirmPush = false
    @State private var pendingCount: OldBuildsCount?

    private var current: AppUpdateSetting { overview.settings[group.id] ?? AppUpdateSetting() }
    private var latest: Int? { overview.latest[group.id] }

    var body: some View {
        Group {
            Section {
                HStack {
                    Text("Status")
                    Spacer()
                    Chip(text: current.enabled ? String(localized: "Verplicht aan") : String(localized: "Uit"), tone: current.enabled ? .bad : .neutral)
                }
                Toggle("Verplichte update", isOn: $enabled).tint(.bingrRed).disabled(busy)
                HStack {
                    TextField("Minimum build", text: $minText).keyboardType(.numberPad)
                    Button("Nieuwste") { if let n = latest { minText = String(n) } }
                        .disabled(latest == nil)
                }
                TextField("Link (optioneel, https)", text: $urlText)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Opslaan") { save() }.disabled(busy)
                if let errorText { Text(errorText).font(.footnote).foregroundStyle(Color.warn) }
            } header: {
                Text(group.title)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if group.id == "apple" {
                        Text("iPhone, iPad, Apple TV en Mac. De knop in de popup opent de App Store.")
                    } else {
                        Text("Telefoons, tablets en Android TV. De knop in de popup opent de APK-download.")
                    }
                    if let latest {
                        Text("Nieuwste bekende build: \(latest).")
                    } else {
                        Text("Nieuwste build onbekend: vul de versies in bij Downloads.")
                    }
                }
            }

            Section {
                TextField("Builds ouder dan", text: $belowText).keyboardType(.numberPad)
                Button("Tel toestellen") { Task { await count() } }.disabled(busy)
                Button("Stuur bericht") { Task { await prepareSend() } }.disabled(busy)
                if let countText { Text(countText).font(.footnote).foregroundStyle(Color.textDim) }
            } header: {
                Text("Oude builds (\(group.title))")
            } footer: {
                Text("Builds van vóór de popup kunnen niets tonen. Wel te bereiken met een pushmelding, alleen naar toestellen die pushmeldingen hebben toegestaan (niet Apple TV en Android TV).")
            }
        }
        .onAppear(perform: fill)
        .onChange(of: current) { _, _ in fill() }
        .alert("Verplichte update aanzetten?", isPresented: $confirmEnable) {
            Button("Aanzetten", role: .destructive) { Task { await send(confirm: true) } }
            Button("Annuleren", role: .cancel) {}
        } message: {
            Text(enableMessage)
        }
        .alert("Pushmelding versturen?", isPresented: $confirmPush) {
            Button("Versturen", role: .destructive) { Task { await sendPush() } }
            Button("Annuleren", role: .cancel) {}
        } message: {
            Text(pushMessage)
        }
    }

    private var enableMessage: String {
        let minValue = Int(minText) ?? 0
        var text = String(localized: "Alle \(group.title)-apps met build lager dan \(minValue) (met de popup erin: build 201 of nieuwer) krijgen een blokkerende popup met een knop naar de update.")
        if (latest ?? 0) < minValue {
            text += " " + String(localized: "Let op: \(minValue) is nieuwer dan de nieuwste bekende build; gebruikers kunnen dan mogelijk nog niet bijwerken.")
        }
        return text
    }

    private var pushMessage: String {
        String(localized: "\(pendingCount?.devices ?? 0) toestellen met build lager dan \(belowText) krijgen een pushmelding met een link naar de update. Dit kan niet ongedaan worden gemaakt.")
    }

    private func fill() {
        enabled = current.enabled
        minText = current.minBuild > 0 ? String(current.minBuild) : ""
        urlText = current.url
        if belowText.isEmpty { belowText = current.minBuild > 0 ? String(current.minBuild) : (latest.map(String.init) ?? "") }
    }

    private func save() {
        errorText = nil
        let raw = minText.trimmingCharacters(in: .whitespaces)
        let minValue = raw.isEmpty ? 0 : (Int(raw) ?? -1)
        if minValue < 0 || minValue > 100000 { errorText = APIError.text("bad_min_build"); return }
        if enabled && minValue < 1 { errorText = APIError.text("min_build_required"); return }
        if enabled && !current.enabled { confirmEnable = true } else { Task { await send(confirm: false) } }
    }

    private func send(confirm: Bool) async {
        busy = true
        defer { busy = false }
        let raw = minText.trimmingCharacters(in: .whitespaces)
        do {
            try await session.call("app_update_set", [
                "group": group.id, "enabled": enabled, "min_build": raw.isEmpty ? 0 : Int(raw),
                "url": urlText.trimmingCharacters(in: .whitespaces), "confirm": confirm ? true : nil,
            ])
            session.show(enabled ? String(localized: "\(group.title): verplichte update staat AAN.") : String(localized: "\(group.title): verplichte update staat uit."))
            await onChange()
        } catch {
            if let e = error as? APIError, e.code == "bad_url" || e.code == "bad_request" {
                errorText = String(localized: "Ongeldige invoer: controleer het minimum en de https-link.")
            } else if (error as? APIError)?.code != "auth" {
                errorText = error.localizedDescription
            }
        }
    }

    private func below() -> Int? {
        guard let n = Int(belowText.trimmingCharacters(in: .whitespaces)), n >= 1, n <= 100000 else {
            countText = APIError.text("bad_min_build")
            return nil
        }
        return n
    }

    private func count() async {
        guard let n = below() else { return }
        busy = true
        defer { busy = false }
        do {
            let c = OldBuildsCount(try await session.call("app_update_old_push", ["group": group.id, "below_build": n, "count_only": true]))
            countText = c.devices.map { String(localized: "\($0) toestellen met build lager dan \(n).") } ?? String(localized: "Nog niet te tellen.")
        } catch {
            if (error as? APIError)?.code != "auth" { countText = error.localizedDescription }
        }
    }

    private func prepareSend() async {
        guard let n = below() else { return }
        busy = true
        defer { busy = false }
        do {
            let c = OldBuildsCount(try await session.call("app_update_old_push", ["group": group.id, "below_build": n, "count_only": true]))
            guard let d = c.devices, d > 0 else { countText = String(localized: "Geen toestellen om te bereiken."); return }
            pendingCount = c
            confirmPush = true
        } catch {
            if (error as? APIError)?.code != "auth" { countText = error.localizedDescription }
        }
    }

    private func sendPush() async {
        guard let n = below() else { return }
        busy = true
        defer { busy = false }
        do {
            let r = try await session.call("app_update_old_push", ["group": group.id, "below_build": n, "confirm": true])
            countText = String(localized: "Verstuurd naar \(r["devices"].int ?? 0) toestellen. Voortgang bij Berichten.")
            session.show(String(localized: "Pushmelding voor oude builds verstuurd."))
        } catch {
            if (error as? APIError)?.code != "auth" { countText = error.localizedDescription }
        }
    }
}
