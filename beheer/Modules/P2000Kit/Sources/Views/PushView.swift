import SwiftUI

struct PushView: View {
    @Environment(Session.self) private var session
    @State private var title = "A-Alerts"
    @State private var message = ""
    @State private var plaatsen: Set<String> = []
    @State private var history: [BroadcastItem] = []
    @State private var gepland: [GeplandItem] = []
    @State private var bewerk: GeplandBewerk?
    @State private var confirm = false
    @State private var busy = false
    @State private var result: String?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titel", text: $title)
                    TextField("Bericht", text: $message, axis: .vertical).lineLimit(3...8)
                } header: {
                    Text("Bericht")
                } footer: {
                    Text("Wordt als echte pushmelding verstuurd naar iedereen die pushmeldingen aan heeft. Binnen een minuut verstuurd.")
                }
                Section {
                    NavigationLink {
                        PlaatsPicker(selection: $plaatsen)
                    } label: {
                        LabeledContent("Ontvangers", value: plaatsen.isEmpty ? "Iedereen" : plaatsen.sorted().joined(separator: ", "))
                    }
                } footer: {
                    Text("Kies plaatsen om alleen gebruikers te bereiken die meldingen voor die plaatsen krijgen. Gebruikers zonder plaatsfilter krijgen het bericht altijd.")
                }
                Section {
                    Button {
                        confirm = true
                    } label: {
                        HStack {
                            if busy { ProgressView() }
                            Label("Verstuur pushmelding", systemImage: "paperplane.fill").fontWeight(.semibold)
                        }
                    }
                    .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty || message.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let result { Label(result, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green) }
                    if let error { Text(error).foregroundStyle(.red) }
                }
                Section {
                    if gepland.isEmpty {
                        Text("Niets ingepland").foregroundStyle(.secondary)
                    }
                    ForEach(gepland) { g in
                        Button { bewerk = GeplandBewerk(item: g) } label: { GeplandRij(item: g) }
                            .buttonStyle(.plain)
                    }
                    Button { bewerk = GeplandBewerk(item: nil) } label: {
                        Label("Nieuw bericht inplannen", systemImage: "calendar.badge.plus")
                    }
                } header: {
                    Text("Gepland")
                } footer: {
                    Text("Gaat op het gekozen moment naar iedereen, op Apple en Android. {jaar} in de tekst wordt het jaar van verzending.")
                }
                Section("Eerder verstuurd") {
                    if history.isEmpty {
                        Text("Nog niets verstuurd").foregroundStyle(.secondary)
                    }
                    ForEach(history) { b in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(b.title).font(.callout.weight(.semibold))
                                Spacer()
                                Text(Fmt.relative(b.at)).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(b.body).font(.callout).foregroundStyle(.secondary)
                            Text("\((b.plaatsen ?? []).isEmpty ? "Iedereen" : (b.plaatsen ?? []).joined(separator: ", ")) · \(b.ontvangers ?? 0) toestellen")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Push")
            .task { await loadHistory() }
            .refreshable { await loadHistory() }
            .sheet(item: $bewerk) { b in
                GeplandEditView(item: b.item) { await loadHistory() }
            }
            .confirmationDialog("Pushmelding versturen?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Verstuur naar \(plaatsen.isEmpty ? "iedereen" : "\(plaatsen.count) plaats(en)")") { Task { await send() } }
                Button("Annuleer", role: .cancel) {}
            } message: {
                Text("\(title)\n\(message)")
            }
        }
    }

    private func loadHistory() async {
        history = (try? await session.call { try await BeheerAPI.shared.broadcastHistory(token: $0) }) ?? history
        gepland = (try? await session.call { try await BeheerAPI.shared.gepland(token: $0) }) ?? gepland
    }

    private func send() async {
        busy = true
        defer { busy = false }
        result = nil
        error = nil
        do {
            let req = BeheerAPI.BroadcastRequest(title: title.trimmingCharacters(in: .whitespaces),
                                                 body: message.trimmingCharacters(in: .whitespacesAndNewlines),
                                                 plaatsen: plaatsen.sorted(), guid: nil)
            let n = try await session.call { try await BeheerAPI.shared.broadcast(req, token: $0) }
            result = "In de wachtrij voor \(n) toestel\(n == 1 ? "" : "len")"
            message = ""
            await loadHistory()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct PlaatsPicker: View {
    @Binding var selection: Set<String>
    var body: some View {
        List {
            Button {
                selection.removeAll()
            } label: {
                HStack {
                    Text("Iedereen")
                    Spacer()
                    if selection.isEmpty { Image(systemName: "checkmark").foregroundStyle(Theme.red) }
                }
            }
            ForEach(PLAATSEN, id: \.self) { p in
                Button {
                    if selection.contains(p) { selection.remove(p) } else { selection.insert(p) }
                } label: {
                    HStack {
                        Text(p)
                        Spacer()
                        if selection.contains(p) { Image(systemName: "checkmark").foregroundStyle(Theme.red) }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .navigationTitle("Plaatsen")
    }
}

// MARK: - Planned pushes (2.1.1)

struct GeplandBewerk: Identifiable {
    let id = UUID()
    let item: GeplandItem?
}

struct GeplandRij: View {
    let item: GeplandItem
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Image(systemName: item.herhaal == "jaarlijks" ? "repeat" : "clock").foregroundStyle(Theme.red)
                Text(item.title).font(.callout.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            Text(item.body).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            Text(regel).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
    private var regel: String {
        let op = Fmt.parse(item.op).map { Fmt.dateTime($0) } ?? item.op
        let wie = (item.plaatsen ?? []).isEmpty ? "Iedereen" : (item.plaatsen ?? []).joined(separator: ", ")
        return "\(op)\(item.herhaal == "jaarlijks" ? " · elk jaar" : "") · \(wie)"
    }
}

struct GeplandEditView: View {
    let item: GeplandItem?
    let klaar: () async -> Void
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var title = "A-Alerts"
    @State private var message = ""
    @State private var titleEN = ""
    @State private var messageEN = ""
    @State private var op = Date().addingTimeInterval(3600)
    @State private var jaarlijks = false
    @State private var plaatsen: Set<String> = []
    @State private var busy = false
    @State private var error: String?
    @State private var vraagVerwijder = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titel", text: $title)
                    TextField("Bericht", text: $message, axis: .vertical).lineLimit(3...8)
                } header: {
                    Text("Nederlands")
                }
                Section {
                    TextField("Title", text: $titleEN)
                    TextField("Message", text: $messageEN, axis: .vertical).lineLimit(2...6)
                } header: {
                    Text("Engels (optioneel)")
                } footer: {
                    Text("Voor toestellen in een andere taal. Leeg laten: iedereen krijgt de Nederlandse tekst.")
                }
                Section {
                    DatePicker("Moment", selection: $op, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                    Toggle("Elk jaar herhalen", isOn: $jaarlijks)
                    NavigationLink {
                        PlaatsPicker(selection: $plaatsen)
                    } label: {
                        LabeledContent("Ontvangers", value: plaatsen.isEmpty ? "Iedereen" : plaatsen.sorted().joined(separator: ", "))
                    }
                } footer: {
                    Text("Nederlandse tijd. Vertrekt binnen de eerste minuut van het gekozen moment. {jaar} in de tekst wordt het jaar van verzending.")
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                if item != nil {
                    Section {
                        Button(role: .destructive) { vraagVerwijder = true } label: {
                            Label("Verwijder dit geplande bericht", systemImage: "trash")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(item == nil ? "Inplannen" : "Gepland bericht")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuleer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bewaar") { Task { await bewaar() } }
                        .disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty || message.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Gepland bericht verwijderen?", isPresented: $vraagVerwijder, titleVisibility: .visible) {
                Button("Verwijder", role: .destructive) { Task { await verwijder() } }
                Button("Annuleer", role: .cancel) {}
            } message: {
                Text(item?.herhaal == "jaarlijks" ? "Het bericht wordt ook in de jaren daarna niet meer verstuurd." : "Het bericht wordt niet verstuurd.")
            }
            .onAppear(perform: vul)
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    private func vul() {
        guard let item else { return }
        title = item.title; message = item.body
        titleEN = item.en?.title ?? ""; messageEN = item.en?.body ?? ""
        op = Fmt.parse(item.op) ?? op
        jaarlijks = item.herhaal == "jaarlijks"
        plaatsen = Set(item.plaatsen ?? [])
    }

    private func bewaar() async {
        busy = true
        defer { busy = false }
        error = nil
        let tEN = titleEN.trimmingCharacters(in: .whitespaces), mEN = messageEN.trimmingCharacters(in: .whitespacesAndNewlines)
        let req = BeheerAPI.GeplandRequest(title: title.trimmingCharacters(in: .whitespaces),
                                           body: message.trimmingCharacters(in: .whitespacesAndNewlines),
                                           op: ISO8601DateFormatter().string(from: op),
                                           herhaal: jaarlijks ? "jaarlijks" : nil,
                                           en: tEN.isEmpty || mEN.isEmpty ? nil : GeplandTekst(title: tEN, body: mEN),
                                           plaatsen: plaatsen.sorted())
        do {
            try await session.call { try await BeheerAPI.shared.planOpslaan(req, id: item?.id, token: $0) }
            await klaar()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func verwijder() async {
        guard let item else { return }
        busy = true
        defer { busy = false }
        do {
            try await session.call { try await BeheerAPI.shared.planVerwijder(item.id, token: $0) }
            await klaar()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
