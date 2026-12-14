import Foundation
import Observation
import SwiftUI

// MARK: - Berichten (contactformulier op lrvdlinden.app/contact en het postvak), zelfde endpoint als site/beheer.html:
// inbox.php (achter de .htaccess-login): list, thread, reply, status, compose (nieuw bericht). E-mailadressen en berichten komen nooit in logs.

struct InboxThread: Decodable, Identifiable, Hashable {
    let id: String
    let email: String
    let name: String?
    let subject: String
    let topic: String?
    let app: String?
    let form: Bool?
    /// Zelf gestart gesprek (Nieuw bericht).
    let started: Bool?
    let count: Int
    let unread: Int
    let last: String?
    let status: String

    var displayName: String { (name?.isEmpty == false ? name : nil) ?? email }
    var lastDate: Date? { last.flatMap { ISO8601DateFormatter().date(from: $0) } }
}

struct InboxMessage: Decodable, Identifiable, Hashable {
    let dir: String
    let name: String?
    let email: String?
    let date: String
    let subject: String?
    let body: String
    var id: String { dir + date + String(body.hashValue) }
    var dateValue: Date? { ISO8601DateFormatter().date(from: date) }
}

struct InboxCounts: Decodable, Equatable {
    var new = 0, open = 0, waiting = 0, closed = 0, all = 0
}

private struct InboxList: Decodable { let threads: [InboxThread]; let counts: InboxCounts; let address: String? }
private struct InboxThreadResponse: Decodable { let thread: InboxThread; let messages: [InboxMessage] }

@MainActor
@Observable
final class LRInboxStore {
    static let shared = LRInboxStore()

    private(set) var threads: [InboxThread] = []
    private(set) var counts = InboxCounts()
    private(set) var address = ""
    private(set) var loading = false
    var error: String?
    /// Gezet door een pushmelding of deeplink (lrbeheer://lrvdlinden/inbox): het scherm Berichten openen.
    var openRequested = false

    private var client: SiteClient? { LRvdLindenStore.shared.account.client }

    static func text(for code: String) -> String {
        switch code {
        case "imap_not_configured": String(localized: "Het postvak is nog niet ingesteld (IMAP_* secrets).")
        case "smtp_not_configured": String(localized: "Versturen is nog niet ingesteld (SMTP_* secrets).")
        case "imap_connect": String(localized: "Kan het postvak niet bereiken.")
        case "smtp_connect": String(localized: "Kan de mailserver niet bereiken.")
        case "bad_body": String(localized: "Schrijf eerst een bericht.")
        case "bad_to": String(localized: "Vul een geldig e-mailadres in.")
        case "bad_subject": String(localized: "Vul een onderwerp in (maximaal 200 tekens).")
        case "too_long": String(localized: "Het bericht is te lang.")
        case "not_found": String(localized: "Dit gesprek bestaat niet meer.")
        default: code
        }
    }

    private func message(_ e: Error) -> String {
        if case let .server(code)? = e as? SiteClient.Failure { return Self.text(for: code) }
        return e.localizedDescription
    }

    func load() async {
        guard let client else { return }
        loading = true
        defer { loading = false }
        do {
            let d = try await client.request("GET", "inbox.php", query: ["action": "list"])
            let r = try JSONDecoder().decode(InboxList.self, from: d)
            threads = r.threads; counts = r.counts; address = r.address ?? ""; error = nil
        } catch is CancellationError {
        } catch {
            self.error = message(error)
        }
    }

    func thread(_ id: String) async throws -> (InboxThread, [InboxMessage]) {
        guard let client else { throw SiteClient.Failure.unauthorized }
        do {
            let d = try await client.request("GET", "inbox.php", query: ["action": "thread", "id": id])
            let r = try JSONDecoder().decode(InboxThreadResponse.self, from: d)
            return (r.thread, r.messages)
        } catch { throw InboxError(text: message(error)) }
    }

    func reply(_ id: String, body: String) async throws {
        guard let client else { throw SiteClient.Failure.unauthorized }
        do { _ = try await client.call("POST", "inbox.php", body: ["action": "reply", "id": id, "body": body]) }
        catch { throw InboxError(text: message(error)) }
    }

    /// Nieuw bericht aan een willekeurig adres; wordt een eigen gesprek. Geeft het id van dat gesprek.
    @discardableResult
    func compose(to: String, name: String, subject: String, body: String) async throws -> String {
        guard let client else { throw SiteClient.Failure.unauthorized }
        do {
            let o = try await client.call("POST", "inbox.php", body: ["action": "compose", "to": to, "toName": name, "subject": subject, "body": body])
            await load()
            return o["id"] as? String ?? ""
        } catch { throw InboxError(text: message(error)) }
    }

    func setStatus(_ id: String, _ status: String) async throws {
        guard let client else { throw SiteClient.Failure.unauthorized }
        do { _ = try await client.call("POST", "inbox.php", body: ["action": "status", "id": id, "status": status]) }
        catch { throw InboxError(text: message(error)) }
    }
}

struct InboxError: LocalizedError { let text: String; var errorDescription: String? { text } }

enum InboxLabels {
    static func topic(_ t: String?) -> LocalizedStringKey? {
        switch t {
        case "vraag": "Vraag over een app"
        case "idee": "App-idee"
        case "info": "App-informatie of pers"
        case "anders": "Anders"
        default: nil
        }
    }

    @ViewBuilder static func status(_ s: String) -> some View {
        switch s {
        case "new": StatusPill(text: "Nieuw", fg: Theme.build, bg: Theme.buildSoft)
        case "waiting": StatusPill(text: "Beantwoord", fg: Theme.good, bg: Theme.betaSoft)
        case "closed": StatusPill(text: "Afgehandeld", fg: .secondary, bg: Color.secondary.opacity(0.12))
        default: StatusPill(text: "Open", fg: Theme.accent, bg: Brand.accentSoft)
        }
    }
}

// MARK: - Lijst

struct LRInboxView: View {
    @State private var inbox = LRInboxStore.shared
    @State private var filter = "active"
    @State private var composing = false
    @State private var toast: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Picker("Filter", selection: $filter) {
                Text("Actief").tag("active")
                Text("Nieuw").tag("new")
                Text("Beantwoord").tag("waiting")
                Text("Afgehandeld").tag("closed")
                Text("Alles").tag("all")
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            if let e = inbox.error {
                ResultBanner(kind: .bad, text: String(localized: "Berichten laden mislukt.") + " " + e) { inbox.error = nil }
            }
            ForEach(shown) { t in
                NavigationLink(value: t) { InboxRow(thread: t) }
            }
            if !inbox.loading && inbox.error == nil && shown.isEmpty {
                ContentUnavailableView(inbox.threads.isEmpty ? LocalizedStringKey("Nog geen berichten") : LocalizedStringKey("Geen gesprekken voor dit filter"),
                                       systemImage: "tray",
                                       description: Text("Berichten via lrvdlinden.app/contact en mail naar het postvak komen hier."))
            }
        }
        .navigationTitle("Berichten")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: InboxThread.self) { LRThreadView(thread: $0) }
        .overlay { if inbox.loading && inbox.threads.isEmpty { ProgressView() } }
        .refreshable { await inbox.load() }
        .task { await inbox.load() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Sluiten") { dismiss() } }
            ToolbarItem(placement: .primaryAction) {
                Button { composing = true } label: { Label("Nieuw bericht", systemImage: "square.and.pencil") }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $composing) {
            NavigationStack { LRComposeView { toast = String(localized: "Bericht verstuurd") } }
        }
        .toast($toast)
    }

    private var shown: [InboxThread] {
        inbox.threads.filter { t in
            switch filter {
            case "all": true
            case "active": t.status != "closed"
            default: t.status == filter
            }
        }
    }
}

struct InboxRow: View {
    let thread: InboxThread

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if thread.unread > 0 { Circle().fill(Theme.accent).frame(width: 8, height: 8) }
                Text(thread.displayName).font(.subheadline.weight(thread.unread > 0 ? .bold : .semibold)).lineLimit(1)
                Spacer()
                if let d = thread.lastDate {
                    Text(d, format: .dateTime.day().month(.abbreviated).hour().minute()).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(thread.subject).font(.subheadline).lineLimit(1)
            HStack(spacing: 6) {
                InboxLabels.status(thread.status)
                if thread.form == true { StatusPill(text: "Formulier", fg: .secondary, bg: Color.secondary.opacity(0.12)) }
                if thread.started == true { StatusPill(text: "Zelf gestart", fg: .secondary, bg: Color.secondary.opacity(0.12)) }
                if thread.count > 1 { Text("\(thread.count) berichten").font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Gesprek

struct LRThreadView: View {
    let thread: InboxThread
    @State private var current: InboxThread?
    @State private var messages: [InboxMessage] = []
    @State private var loading = true
    @State private var error: String?
    @State private var reply = ""
    @State private var sending = false
    @State private var toast: String?
    @FocusState private var focused: Bool

    private var t: InboxThread { current ?? thread }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t.subject).font(.headline)
                    Link(t.email, destination: URL(string: "mailto:" + t.email) ?? URL(string: "mailto:")!).font(.subheadline)
                    HStack(spacing: 6) {
                        if let topic = InboxLabels.topic(t.topic) { StatusPill(text: topic, fg: .secondary, bg: Color.secondary.opacity(0.12)) }
                        if let app = t.app, !app.isEmpty { StatusPill(text: LocalizedStringKey(app), fg: Theme.good, bg: Theme.betaSoft) }
                        InboxLabels.status(t.status)
                    }
                }
            }
            if let error { ResultBanner(kind: .bad, text: error) { self.error = nil } }
            Section {
                ForEach(messages) { m in
                    VStack(alignment: m.dir == "out" ? .trailing : .leading, spacing: 4) {
                        HStack {
                            Text(m.dir == "out" ? String(localized: "Jij") : (m.name ?? m.email ?? ""))
                            if let d = m.dateValue { Text(d, format: .dateTime.day().month(.abbreviated).hour().minute()) }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        Text(m.body).font(.callout).textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: m.dir == "out" ? .trailing : .leading)
                            .background(m.dir == "out" ? Brand.accentSoft : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .listRowSeparator(.hidden)
                }
            }
            Section {
                TextEditor(text: $reply)
                    .frame(minHeight: 140)
                    .focused($focused)
                    .overlay(alignment: .topLeading) {
                        if reply.isEmpty {
                            Text("Schrijf je antwoord. Je handtekening komt er automatisch onder.")
                                .foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
                Button {
                    Task { await send() }
                } label: {
                    Label(sending ? "Bezig met versturen…" : "Versturen", systemImage: "paperplane.fill")
                }
                .disabled(sending || reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("Antwoord aan \(t.displayName)")
            } footer: {
                if !LRInboxStore.shared.address.isEmpty { Text("Wordt verstuurd vanaf \(LRInboxStore.shared.address).") }
            }
        }
        .navigationTitle(t.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if loading && messages.isEmpty { ProgressView() } }
        .toast($toast)
        .refreshable { await load() }
        .task { await load() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if t.status == "closed" {
                    Button { Task { await setStatus("open") } } label: { Label("Heropenen", systemImage: "arrow.uturn.left") }
                } else {
                    Button { Task { await setStatus("closed") } } label: { Label("Afhandelen", systemImage: "checkmark.circle") }
                }
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let (th, msgs) = try await LRInboxStore.shared.thread(thread.id)
            current = th; messages = msgs; error = nil
            await LRInboxStore.shared.load()
        } catch {
            self.error = String(localized: "Gesprek laden mislukt.") + " " + error.localizedDescription
        }
    }

    private func send() async {
        let body = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        sending = true
        defer { sending = false }
        do {
            try await LRInboxStore.shared.reply(thread.id, body: body)
            reply = ""; focused = false
            toast = String(localized: "Antwoord verstuurd")
            await load()
        } catch {
            self.error = String(localized: "Versturen mislukt.") + " " + error.localizedDescription
        }
    }

    private func setStatus(_ s: String) async {
        do {
            try await LRInboxStore.shared.setStatus(thread.id, s)
            toast = s == "closed" ? String(localized: "Afgehandeld") : String(localized: "Heropend")
            await load()
        } catch {
            self.error = String(localized: "Mislukt.") + " " + error.localizedDescription
        }
    }
}

// MARK: - Nieuw bericht

/// Nieuw bericht vanaf het postvak van lrvdlinden.app aan een willekeurig adres. Wordt een eigen gesprek in Berichten;
/// antwoorden van de ontvanger komen in hetzelfde gesprek.
struct LRComposeView: View {
    var onSent: () -> Void = {}
    @State private var to = ""
    @State private var name = ""
    @State private var subject = ""
    @State private var text = ""
    @State private var sending = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    private enum Field { case to, name, subject, body }
    @FocusState private var focus: Field?

    private var valid: Bool {
        to.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil
            && !subject.trimmingCharacters(in: .whitespaces).isEmpty
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            if let error { ResultBanner(kind: .bad, text: error) { self.error = nil } }
            Section {
                TextField("Aan", text: $to, prompt: Text(verbatim: "naam@voorbeeld.nl"))
                    .textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focus, equals: .to).submitLabel(.next).onSubmit { focus = .name }
                TextField("Naam (optioneel)", text: $name)
                    .textContentType(.name)
                    .focused($focus, equals: .name).submitLabel(.next).onSubmit { focus = .subject }
                TextField("Onderwerp", text: $subject)
                    .focused($focus, equals: .subject).submitLabel(.next).onSubmit { focus = .body }
            }
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 220)
                    .focused($focus, equals: .body)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Schrijf je bericht. Je handtekening komt er automatisch onder.")
                                .foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
            } footer: {
                if !LRInboxStore.shared.address.isEmpty { Text("Wordt verstuurd vanaf \(LRInboxStore.shared.address).") }
            }
        }
        .navigationTitle("Nieuw bericht")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(sending || !text.isEmpty)
        .task { focus = .to }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuleren") { dismiss() }.disabled(sending) }
            ToolbarItem(placement: .confirmationAction) {
                if sending { ProgressView() } else {
                    Button { Task { await send() } } label: { Label("Versturen", systemImage: "paperplane.fill") }
                        .disabled(!valid)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            try await LRInboxStore.shared.compose(to: to.trimmingCharacters(in: .whitespaces), name: name.trimmingCharacters(in: .whitespaces),
                                                  subject: subject.trimmingCharacters(in: .whitespaces),
                                                  body: text.trimmingCharacters(in: .whitespacesAndNewlines))
            onSent()
            dismiss()
        } catch {
            self.error = String(localized: "Versturen mislukt.") + " " + error.localizedDescription
        }
    }
}
