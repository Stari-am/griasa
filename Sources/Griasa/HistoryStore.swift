import Foundation
import Combine

/// One entry in the transcription history.
struct HistoryEntry: Identifiable, Codable, Equatable {
    enum Kind: String, Codable {
        case dictation
        case meeting
        case action  // selection summary / grammar / preset
        case document  // generated from a template (PRD, RFC…)

        var label: String {
            switch self {
            case .dictation: return "Dictation"
            case .meeting: return "Meeting"
            case .action: return "Action"
            case .document: return "Document"
            }
        }
        var symbol: String {
            switch self {
            case .dictation: return "mic"
            case .meeting: return "record.circle"
            case .action: return "sparkles"
            case .document: return "doc.text"
            }
        }
    }

    var id = UUID()
    var date = Date()
    var kind: Kind
    /// Short label ("Dictation", meeting title, preset name).
    var title: String
    var text: String
    /// For meetings: the on-disk transcript file, so it can be revealed.
    var filePath: String?
    /// Owning project; nil = not yet categorized (shown as Inbox).
    var projectID: UUID?
    /// For meetings: who was on the call (drives the People pages). Optional
    /// so history saved before this field existed still decodes.
    var participants: [String]?
    /// For meetings: the template the notes were built with, its name at the
    /// time (shown if the template is later deleted), and the recurring
    /// calendar series it belonged to. Optional so older history decodes.
    var templateID: UUID?
    var templateName: String?
    var seriesKey: String?

    /// One-line preview for the sidebar. Skips Markdown headings and strips
    /// inline markers, because every meeting's first line is "## Summary" and a
    /// list where every row reads the same is a list you can't scan.
    var preview: String {
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            return line
                .replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "`", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "-*> "))
        }
        return text
    }
}

/// Persistent, searchable history of everything Griasa produced. Backed by a
/// single JSON file; keeps the most recent `maxEntries`.
@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    @Published private(set) var entries: [HistoryEntry] = []
    /// Progress line for the bulk "Categorize existing history" pass.
    @Published var categorizeStatus: String?
    /// Entries currently being re-summarized / mined for commitments — drives
    /// the per-entry spinner in the History detail pane.
    @Published private(set) var working: Set<UUID> = []

    /// What history keeps. Importers read it to know how many entries fit
    /// without pushing the user's own oldest ones out. It was 500, which a
    /// few months of dictation alone could fill, leaving an import no room.
    /// The whole history is one file rewritten on every save, so the number
    /// is bounded by what that costs: at the size a recorded meeting takes
    /// here, this is tens of megabytes, and bulk paths save once.
    static let maxEntries = 2000
    private let fileURL: URL = StoreRoot.file("history.json")

    init() { load() }

    /// Pass `projectID` when the owning project is already known (e.g. Ask
    /// Project answers); otherwise Claude classifies the entry in the background.
    /// Returns the new entry's id (nil when the text was empty and nothing was
    /// saved) so callers can reference the entry later.
    @discardableResult
    func add(kind: HistoryEntry.Kind, title: String, text: String, filePath: String? = nil,
             projectID: UUID? = nil, participants: [String]? = nil, date: Date = Date(),
             deferSave: Bool = false, id: UUID = UUID(), templateID: UUID? = nil,
             templateName: String? = nil, seriesKey: String? = nil) -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var entry = HistoryEntry(id: id, kind: kind, title: title, text: trimmed, filePath: filePath,
                                 participants: participants, templateID: templateID,
                                 templateName: templateName, seriesKey: seriesKey)
        entry.date = date
        // Newest first, which every reader assumes. Something recorded now goes
        // on top as before; notes imported from an older meeting go where that
        // meeting belongs.
        entries.insert(entry, at: ImportedNotes.insertionIndex(of: date, in: entries.map(\.date)))
        if entries.count > Self.maxEntries { entries.removeLast(entries.count - Self.maxEntries) }
        if !deferSave { save() }
        if let projectID {
            assign(entryID: entry.id, to: projectID, save: !deferSave)
        } else {
            classifyAndFile(entry)
        }
        return entry.id
    }

    /// Files a fresh entry into a project in the background: Claude picks one
    /// by name; no key / no projects / failure → Inbox. Saving never waits.
    private func classifyAndFile(_ entry: HistoryEntry) {
        Task { @MainActor in
            let projects = ProjectStore.shared.projects
            var projectID = Project.inboxID
            if AIFormatter.isConfigured, !projects.isEmpty,
               let match = await ProjectAI.classify(text: entry.text, projects: projects) {
                projectID = match
            }
            assign(entryID: entry.id, to: projectID)
        }
    }

    /// Sets an entry's project and moves its Markdown mirror file.
    func assign(entryID: UUID, to projectID: UUID, save persist: Bool = true) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        let oldProjectID = entries[index].projectID
        entries[index].projectID = projectID
        if persist { save() }
        let entry = entries[index]
        let oldName = ProjectStore.shared.displayName(for: oldProjectID)
        let newName = ProjectStore.shared.displayName(for: projectID)
        Task.detached {
            if let oldProjectID, oldProjectID != projectID {
                ProjectFiles.remove(entry: entry, projectName: oldName)
            }
            ProjectFiles.write(entry: entry, projectName: newName)
        }
        // The recording folder follows its notes, when that is switched on.
        if RecordingStorage.byProject { RecordingStorage.place(entry) }
    }

    /// Points an entry at its recording's new location after the folder moved.
    func setFilePath(_ path: String, for id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }),
              entries[index].filePath != path else { return }
        entries[index].filePath = path
        save()
    }

    /// Re-tags all entries of a deleted project as Inbox (files are merged on
    /// disk by ProjectStore.delete).
    func moveEntries(from projectID: UUID, to newProjectID: UUID) {
        for index in entries.indices where entries[index].projectID == projectID {
            entries[index].projectID = newProjectID
        }
        save()
    }

    /// One-time pass over entries that predate the Projects feature.
    func categorizeAll() {
        Task { @MainActor in
            let projects = ProjectStore.shared.projects
            guard AIFormatter.isConfigured else {
                categorizeStatus = "Configure an AI provider in AI & Actions first."
                return
            }
            guard !projects.isEmpty else {
                categorizeStatus = "Add at least one project first."
                return
            }
            let untagged = entries.filter { $0.projectID == nil }
            guard !untagged.isEmpty else {
                categorizeStatus = "Nothing to categorize."
                return
            }
            for (done, entry) in untagged.enumerated() {
                categorizeStatus = "Categorizing… \(done)/\(untagged.count)"
                let projectID = await ProjectAI.classify(
                    text: entry.text, projects: projects) ?? Project.inboxID
                assign(entryID: entry.id, to: projectID)
            }
            categorizeStatus = "Done — \(untagged.count) entries categorized."
        }
    }

    /// Replaces an entry's title and text in place (used after re-summarizing)
    /// and refreshes its Markdown mirror on disk.
    func updateEntry(id: UUID, title: String, text: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].title = title
        entries[index].text = text
        save()
        let entry = entries[index]
        let projectName = ProjectStore.shared.displayName(for: entry.projectID)
        Task.detached { ProjectFiles.write(entry: entry, projectName: projectName) }
    }

    /// Part of the rename in `PersonStore.rename`. Only the stored participant
    /// list is rewritten — the transcript text keeps the spelling that was used
    /// at the time, because a transcript is a record of what was said and
    /// editing it would make the notes disagree with the audio they came from.
    /// Returns how many meetings were touched, so the UI can say what happened.
    @discardableResult
    func renameParticipant(_ oldName: String, to newName: String) -> Int {
        var touched = 0
        for index in entries.indices {
            guard let participants = entries[index].participants,
                  participants.contains(where: {
                      $0.caseInsensitiveCompare(oldName) == .orderedSame
                  }) else { continue }
            var seen = Set<String>()
            entries[index].participants = participants
                .map { $0.caseInsensitiveCompare(oldName) == .orderedSame ? newName : $0 }
                .filter { seen.insert($0.lowercased()).inserted }
            touched += 1
        }
        if touched > 0 { save() }
        return touched
    }

    /// What `reprocessMeeting` returns while another run for the same meeting is going.
    static let alreadyWorking = "Already working on this meeting."

    /// Re-run the AI meeting summary from the saved raw transcript — for
    /// meetings the AI couldn't process the first time (no provider / failure),
    /// a plain "Re-summarize", or a template change in History.
    /// Rebuilds the notes, updates the entry, then refreshes commitments.
    /// Returns a short status line for the UI.
    ///
    /// The notes it replaces are kept as the previous version (`reformat` does
    /// that), and the promises and decisions of this meeting that the user has
    /// not touched are replaced by the new ones, so a rebuild never adds them twice.
    ///
    /// - Parameters:
    ///   - template: a template picked in History. Only the notes above
    ///     `## Transcript` are rebuilt, the transcript is carried over as it is,
    ///     and the choice is remembered for the meeting's calendar series.
    ///     nil (Re-summarize, catch-up) rebuilds the whole file with the
    ///     meeting's own template, General when it is not known.
    ///   - allowCloudFallback: false for the background catch-up, which must
    ///     never ask about, or use, a cloud provider.
    ///   - requireExtraction: true for the catch-up, where the promises are half
    ///     the point. A failed extraction then fails the run (a "✗" status).
    ///     The new summary is in History either way — `reformat` has already
    ///     written it to the meeting's file, and History must not show the raw
    ///     text beside a file that says otherwise — so the catch-up records that
    ///     only the promises are owed (`PendingSummaries.summarySaved`) and
    ///     collects them next time.
    ///   - requireLocal: true for the catch-up: every request goes only to the
    ///     model on this Mac (see `AIFormatter.complete`).
    ///   - replacePromises: false for the catch-up, which adds as it always has:
    ///     a meeting it summarizes for the first time has nothing to replace, and
    ///     one unreadable part must not cost every promise found.
    ///
    /// Promises collected here, by any caller, settle the meeting in the
    /// catch-up queue, so the catch-up never collects them a second time.
    func reprocessMeeting(_ entry: HistoryEntry, template picked: MeetingTemplate? = nil,
                          allowCloudFallback: Bool = true,
                          requireExtraction: Bool = false, requireLocal: Bool = false,
                          replacePromises: Bool = true) async -> String {
        guard entry.kind == .meeting, let path = entry.filePath else {
            return "Only meeting recordings can be re-summarized."
        }
        guard AIFormatter.isConfigured else {
            return "Configure an AI provider in AI & Actions first."
        }
        // A second run while the first is going (a click during catch-up)
        // would summarize twice and add the promises twice.
        guard !working.contains(entry.id) else { return Self.alreadyWorking }
        working.insert(entry.id)
        defer { working.remove(entry.id) }
        let participants = entry.participants ?? []
        let myName = ParticipantRoster.shared.myName
        let templates = MeetingTemplateStore.shared
        let template = picked ?? templates.template(id: entry.templateID)
            ?? templates.template(id: MeetingTemplate.generalID) ?? .general
        // Only a series memory write or a "Since last time" lookup needs the series.
        let seriesKey = picked != nil || template.sinceLastTime ? seriesKey(for: entry) : entry.seriesKey
        let notesURL = URL(fileURLWithPath: path)
        let previous = AppState.sinceLastTimeInput(
            template: template, meetingDate: entry.date, seriesKey: seriesKey,
            participants: participants, myName: myName, excluding: entry.id,
            folder: notesURL.deletingLastPathComponent())
        do {
            let markdown = try await MeetingTranscriber.reformat(
                transcriptFile: notesURL,
                participants: participants, myName: myName,
                allowCloudFallback: allowCloudFallback, requireLocal: requireLocal,
                meetingDate: entry.date, template: template, previous: previous,
                keepTranscript: picked != nil)
            let title = MeetingTranscriber.title(fromMarkdown: markdown)
            // The file now holds the new summary; History says the same.
            setTemplate(id: entry.id, templateID: template.id, templateName: template.name)
            updateEntry(id: entry.id, title: title, text: markdown)
            // A template chosen here is an explicit choice: the series' next
            // meeting starts from it.
            if picked != nil, let seriesKey { templates.remember(template.id, forSeries: seriesKey) }
            let count: Int
            do {
                count = try await CommitmentExtractor.extract(
                    markdown: markdown, participants: participants, myName: myName,
                    sourceTitle: title, sourceEntryID: entry.id, meetingDate: entry.date,
                    requireLocal: requireLocal, replacingEntry: replacePromises)
                // Only after a clean extraction: a refused or failed one is still owed.
                LocalModelSetup.shared.promisesCollected(entry.id)
            } catch {
                if requireExtraction {
                    return "✗ Summary rebuilt, but promises could not be collected: \(error.localizedDescription)"
                }
                return "✓ Summary rebuilt · promises not refreshed: \(error.localizedDescription)"
            }
            guard count > 0 else { return "✓ Summary rebuilt" }
            // Replacing re-adds the meeting's open promises, so "added" would overstate it.
            return "✓ Summary rebuilt · \(count) commitment\(count == 1 ? "" : "s")" + (replacePromises ? "" : " added")
        } catch {
            return "✗ \(error.localizedDescription)"
        }
    }

    /// Puts the notes the last rebuild replaced back, and keeps the ones it
    /// replaces as the previous version, so restoring again flips back. No model
    /// is asked for notes: the title and template come from the restored file
    /// (General when it names none), then the meeting's untouched promises and
    /// decisions are collected again from it.
    func restorePreviousVersion(_ entry: HistoryEntry) async -> String {
        guard entry.kind == .meeting, let path = entry.filePath else {
            return "Only meeting recordings have a previous version."
        }
        let notesURL = URL(fileURLWithPath: path)
        let backupURL = NotesSplice.previousVersionURL(besideNotes: notesURL)
        guard let restored = try? String(contentsOf: backupURL, encoding: .utf8) else {
            return "There is no previous version of this meeting's notes."
        }
        guard !working.contains(entry.id) else { return Self.alreadyWorking }
        working.insert(entry.id)
        defer { working.remove(entry.id) }
        do {
            try Self.swap(notesURL, backupURL)
        } catch {
            return "✗ \(error.localizedDescription)"
        }
        // Promises saved by a rebuild made in parts belong to the notes just
        // swapped out; left there, the extraction below would read them instead.
        try? FileManager.default.removeItem(at: LongMeetingNotes.actionsFile(besideNotes: notesURL))
        let title = MeetingTranscriber.title(fromMarkdown: restored)
        let marker = TemplateMarker.parse(from: restored)
        let templateID = marker?.id ?? MeetingTemplate.generalID
        let storedName = MeetingTemplateStore.shared.template(id: templateID)?.name
        let name = marker.flatMap { $0.name.isEmpty ? nil : $0.name } ?? storedName ?? MeetingTemplate.general.name
        setTemplate(id: entry.id, templateID: templateID, templateName: name)
        updateEntry(id: entry.id, title: title, text: restored)
        guard AIFormatter.isConfigured else {
            return "✓ Previous version restored · promises not refreshed (no AI provider)"
        }
        let participants = entry.participants ?? []
        do {
            let added = try await CommitmentExtractor.extract(
                markdown: restored, participants: participants,
                myName: ParticipantRoster.shared.myName, sourceTitle: title,
                sourceEntryID: entry.id, meetingDate: entry.date, replacingEntry: true)
            return added > 0
                ? "✓ Previous version restored · \(added) commitment\(added == 1 ? "" : "s")"
                : "✓ Previous version restored"
        } catch {
            return "✓ Previous version restored · promises not refreshed: \(error.localizedDescription)"
        }
    }

    /// Exchanges two files by renaming, so neither version is lost if a step
    /// fails. A missing `a` just takes `b`'s place.
    private static func swap(_ a: URL, _ b: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: a.path) else { return try fm.moveItem(at: b, to: a) }
        let temp = a.deletingLastPathComponent().appendingPathComponent(".swap-\(UUID().uuidString).md")
        try fm.moveItem(at: b, to: temp)
        do { try fm.moveItem(at: a, to: b) } catch { try? fm.moveItem(at: temp, to: b); throw error }
        do { try fm.moveItem(at: temp, to: a) } catch {
            try? fm.moveItem(at: b, to: a)
            try? fm.moveItem(at: temp, to: b)
            throw error
        }
    }

    /// The meeting's recurring calendar series: the one stored on it, else the
    /// event its recording overlapped, looked up now and stored. nil without
    /// calendar access, without a matching event, or when it does not repeat.
    private func seriesKey(for entry: HistoryEntry) -> String? {
        if let key = entry.seriesKey { return key }
        guard let path = entry.filePath else { return nil }
        let folder = URL(fileURLWithPath: path).deletingLastPathComponent()
        func modified(_ name: String) -> Date? {
            try? folder.appendingPathComponent(name)
                .resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }
        let audioEnd = ["microphone.caf", "system-audio.caf"].compactMap(modified).max()
        // The folder name is when the recording started; the entry's date is
        // when its notes were made, so without the name, the hour before that.
        let window = SinceLastTime.recordingWindow(folderName: folder.lastPathComponent, audioEnd: audioEnd,
                                                   rawEnd: modified("transcript-raw.txt"))
            ?? entry.date.addingTimeInterval(-3600)...entry.date
        guard let event = ParticipantsPrompt.event(for: window),
              let key = SinceLastTime.seriesKey(seriesID: event.seriesID, title: event.title)
        else { return nil }
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index].seriesKey = key
            save()
        }
        return key
    }

    /// Records which template the entry's notes were made with; saved by the
    /// `updateEntry` that always follows.
    private func setTemplate(id: UUID, templateID: UUID, templateName: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].templateID = templateID
        entries[index].templateName = templateName
    }

    /// Mine an existing entry's text for commitments retrospectively — for
    /// meetings recorded before the tracker existed, or where extraction had
    /// failed. Returns a short status line.
    func collectCommitments(_ entry: HistoryEntry, requireLocal: Bool = false) async -> String {
        guard AIFormatter.isConfigured else {
            return "Configure an AI provider in AI & Actions first."
        }
        working.insert(entry.id)
        defer { working.remove(entry.id) }
        let participants = entry.participants ?? []
        let myName = ParticipantRoster.shared.myName
        do {
            let added = try await CommitmentExtractor.extract(
                markdown: entry.text, participants: participants, myName: myName,
                sourceTitle: entry.title, sourceEntryID: entry.id, requireLocal: requireLocal)
            LocalModelSetup.shared.promisesCollected(entry.id)
            return added > 0
                ? "✓ \(added) commitment\(added == 1 ? "" : "s") added — see the Commitments tab"
                : "No new commitments found in this text."
        } catch {
            return "✗ \(error.localizedDescription)"
        }
    }

    func delete(_ entry: HistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
        DecisionStore.shared.removeAll(forEntry: entry.id)
        let projectName = ProjectStore.shared.displayName(for: entry.projectID)
        Task.detached { ProjectFiles.remove(entry: entry, projectName: projectName) }
    }

    func clear() {
        entries.removeAll()
        save()
    }

    func filtered(_ query: String, project: UUID? = nil,
                  people: [String] = [], mode: MeetingPeople.Mode = .all) -> [HistoryEntry] {
        var result = entries
        if let project {
            result = result.filter { ($0.projectID ?? Project.inboxID) == project }
        }
        // People take part in meetings, not in dictations.
        if !MeetingPeople.cleaned(people).isEmpty {
            result = result.filter {
                $0.kind == .meeting
                    && MeetingPeople.matches(participants: $0.participants, text: $0.text, people: people, mode: mode)
            }
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return result }
        return result.filter {
            $0.text.lowercased().contains(q) || $0.title.lowercased().contains(q)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([HistoryEntry].self, from: data) else { return }
        entries = decoded
    }

    /// Writes history once, after a run of `add(deferSave: true)`.
    func commit() { save() }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(entries)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Griasa: failed to save history: %@", error.localizedDescription)
        }
    }
}
