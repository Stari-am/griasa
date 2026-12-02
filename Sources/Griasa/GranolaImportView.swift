import SwiftUI

@MainActor
final class GranolaImporter: ObservableObject {
    @Published var status = ""
    @Published var running = false

    func run(key pasted: String, includeTranscript: Bool, findPromises: Bool) async {
        guard let key = GranolaImport.cleanKey(pasted) else {
            status = "Paste the API key from Granola first."
            return
        }
        running = true
        defer { running = false }
        do {
            let client = GranolaClient(key: key)
            status = "Reading your list of notes…"
            let stubs = try await client.stubs { count in
                Task { @MainActor in self.status = "Reading your list of notes… \(count)" }
            }
            // The key works; keep it for the next time.
            Secrets.set(GranolaImporter.keyName, key)

            let store = HistoryStore.shared
            // History is one file; write it once, however this ends.
            defer { store.commit() }
            let plan = GranolaImport.plan(
                stubs: stubs,
                alreadyImported: GranolaImport.importedIDs(in: store.entries.map(\.text)),
                room: GranolaImport.room(existing: store.entries.count, cap: HistoryStore.maxEntries))

            var imported = 0, unreadable = 0
            for (index, stub) in plan.toFetch.enumerated() {
                status = "Importing \(index + 1) of \(plan.toFetch.count)…"
                guard let note = try await client.note(id: stub.id, transcript: includeTranscript),
                      let meeting = GranolaImport.meeting(from: note, includeTranscript: includeTranscript)
                else { unreadable += 1; continue }
                MeetingImport.file(body: meeting.body, title: meeting.title, date: meeting.date,
                                   participants: meeting.participants,
                                   extractPromises: findPromises, projectID: Project.inboxID,
                                   deferSave: true)
                imported += 1
            }
            status = GranolaImporter.summary(imported: imported, plan: plan, unreadable: unreadable)
        } catch is CancellationError {
            status = "Stopped. What was imported stays."
        } catch {
            status = error.localizedDescription
        }
    }

    static let keyName = "granolaAPIKey"

    /// Says what happened to every note Granola listed, so the numbers add up.
    static func summary(imported: Int, plan: GranolaImport.Plan, unreadable: Int) -> String {
        var parts = ["Imported \(imported) meeting\(imported == 1 ? "" : "s")."]
        if plan.alreadyHere > 0 { parts.append("\(plan.alreadyHere) were already here.") }
        if unreadable > 0 { parts.append("\(unreadable) had nothing Granola would send.") }
        if plan.deleted > 0 { parts.append("\(plan.deleted) were deleted in Granola.") }
        if plan.noRoom > 0 {
            parts.append("\(plan.noRoom) older ones were left out: History keeps \(HistoryStore.maxEntries) entries, and importing them would have removed your own oldest ones.")
        }
        return parts.joined(separator: " ")
    }
}

struct GranolaImportView: View {
    @StateObject private var importer = GranolaImporter()
    @State private var key = Secrets.value(GranolaImporter.keyName)
    @State private var includeTranscript = false
    @State private var findPromises = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import from Granola")
                .font(.title3.bold())
            Text("Your Granola notes become Griasa meetings: the summary, the notes you typed yourself, who was there, dated by when the meeting was scheduled. Griasa asks Granola for them with an API key you create yourself, and nothing else of Granola's is read.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 4) {
                SecureField("API key", text: $key)
                    .textFieldStyle(.roundedBorder)
                Text("In Granola: Settings → Connectors → API keys. Granola offers keys on its Business and Enterprise plans only. The key is kept in your Mac's keychain and sent only to Granola.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Toggle("Include transcripts", isOn: $includeTranscript)
                .help("Transcripts are large; History is one file, saved on every change. Off keeps it light.")
            Toggle("Find promises in them", isOn: $findPromises)
                .help("Sends each imported meeting to your AI provider to list who promised what. One request per meeting; leave it off to import without spending anything.")

            if !importer.status.isEmpty {
                Text(importer.status)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Close") { dismiss() }
                Spacer()
                Button("Import") {
                    Task { await importer.run(key: key, includeTranscript: includeTranscript,
                                              findPromises: findPromises) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(importer.running || GranolaImport.cleanKey(key) == nil)
            }
        }
        .padding(18)
        .frame(width: 460)
    }
}
