import Foundation

/// Bringing a Granola user's own notes into Griasa through Granola's documented
/// Personal API, using a key the user creates and pastes in themselves.
///
/// Nothing here reads Granola's files on disk or its keychain entries: the
/// local cache is encrypted and changes with each release, and reaching into
/// another app's credentials is not something to build a product on.
///
/// The API (docs.granola.ai, read 2026-11-30): `GET /v1/notes` lists notes,
/// newest first, as stubs only — id, title, owner, three timestamps — with at
/// most 30 per page and a cursor to continue. `GET /v1/notes/{id}` returns the
/// note itself: summary, the owner's own typed notes, attendees, the calendar
/// event, and the transcript when asked for. Only notes that have a generated
/// summary exist for the API. Keys are rate limited to five requests a second,
/// and creating one needs a Business or Enterprise plan.
///
/// Foundation only, so `test.sh` can reach the rules.
enum GranolaImport {
    static let host = "https://public-api.granola.ai"
    static let source = "Granola"
    static let pageSize = 30

    // MARK: - What the API sends
    //
    // Everything is optional. The documentation marks most fields required but
    // several nullable, and a field that arrives missing must cost one note, not
    // the whole import. Decoded with `.convertFromSnakeCase`, which leaves
    // `hasMore` alone.

    struct Person: Decodable, Equatable {
        var name: String?
        var email: String?
    }

    struct Stub: Decodable, Equatable {
        var id: String
        var title: String?
        var createdAt: String?
        var updatedAt: String?
        var deletedAt: String?
    }

    struct Page: Decodable {
        var notes: [Stub]
        var hasMore: Bool?
        var cursor: String?
    }

    struct CalendarEvent: Decodable, Equatable {
        var eventTitle: String?
        var scheduledStartTime: String?
    }

    struct Segment: Decodable, Equatable {
        struct Speaker: Decodable, Equatable {
            var source: String?
            var attribution: String?
            var diarizationLabel: String?
            var name: String?
        }
        var speaker: Speaker?
        var text: String?
    }

    struct Note: Decodable, Equatable {
        var id: String
        var title: String?
        var createdAt: String?
        var updatedAt: String?
        var calendarEvent: CalendarEvent?
        var attendees: [Person]?
        var summaryMarkdown: String?
        var summaryText: String?
        var privateNotesMarkdown: String?
        var privateNotesText: String?
        var transcript: [Segment]?
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    // MARK: - Requests

    /// An id from the server goes into a URL path, so it is checked against the
    /// documented shape first. A malformed one is skipped, not requested.
    static func isNoteID(_ id: String) -> Bool {
        id.range(of: "^not_[a-zA-Z0-9]{14}$", options: .regularExpression) != nil
    }

    static func listURL(cursor: String?, updatedAfter: Date? = nil) -> URL? {
        var components = URLComponents(string: host + "/v1/notes")
        var items = [URLQueryItem(name: "page_size", value: String(pageSize))]
        if let cursor, !cursor.isEmpty { items.append(URLQueryItem(name: "cursor", value: cursor)) }
        if let updatedAfter {
            items.append(URLQueryItem(name: "updated_after", value: iso(updatedAfter)))
        }
        components?.queryItems = items
        return components?.url
    }

    static func noteURL(id: String, transcript: Bool) -> URL? {
        guard isNoteID(id) else { return nil }
        var components = URLComponents(string: host + "/v1/notes/" + id)
        if transcript { components?.queryItems = [URLQueryItem(name: "include", value: "transcript")] }
        return components?.url
    }

    /// A key as pasted: surrounding whitespace and line breaks go, and anything
    /// with whitespace left inside is not a key.
    static func cleanKey(_ pasted: String) -> String? {
        let trimmed = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
        else { return nil }
        return trimmed
    }

    // MARK: - Pace

    /// Five requests a second is the limit; stay under it, because a limit that
    /// is hit costs more time in waiting than staying under it costs in pacing.
    static let minimumInterval: TimeInterval = 0.25
    static let maximumRetries = 5

    /// How long to wait before trying a rate-limited request again: doubling,
    /// capped, starting at two seconds.
    static func retryDelay(attempt: Int) -> TimeInterval {
        min(30, 2 * pow(2, Double(max(0, attempt))))
    }

    // MARK: - Dates

    static func parseDate(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        return ISO8601DateFormatter().date(from: text)
    }

    static func iso(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    // MARK: - From a Granola note to a Griasa meeting

    struct Meeting: Equatable {
        var noteID: String
        var title: String
        var date: Date
        var participants: [String]
        var body: String
    }

    /// Nil when the note has nothing to keep or no usable date. A note with no
    /// date cannot be placed in a newest-first history, and guessing "now" would
    /// put it on top, where every brief takes the first meeting to be the last.
    static func meeting(from note: Note, includeTranscript: Bool) -> Meeting? {
        guard isNoteID(note.id) else { return nil }
        guard let date = parseDate(note.calendarEvent?.scheduledStartTime)
            ?? parseDate(note.createdAt) ?? parseDate(note.updatedAt) else { return nil }

        let summary = firstNonEmpty(note.summaryMarkdown, note.summaryText)
        let mine = firstNonEmpty(note.privateNotesMarkdown, note.privateNotesText)
        var parts: [String] = []
        if let summary { parts.append(summary) }
        if let mine { parts.append("## My notes\n\n" + mine) }
        if includeTranscript, let transcript = transcriptText(note.transcript) {
            parts.append("## Transcript\n\n" + transcript)
        }
        guard !parts.isEmpty else { return nil }

        let title = firstNonEmpty(note.title, note.calendarEvent?.eventTitle)
            ?? ImportedNotes.title(from: summary ?? mine ?? "")
        let body = ImportedNotes.clean(parts.joined(separator: "\n\n"))
            + ImportedNotes.provenance(source: source) + "\n" + marker(for: note.id)
        return Meeting(noteID: note.id, title: title, date: date,
                       participants: participantNames(note.attendees), body: body)
    }

    private static func firstNonEmpty(_ values: String?...) -> String? {
        for value in values {
            if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ImportedNotes.clean(value)
            }
        }
        return nil
    }

    /// Names as Granola has them, in order, each once. A person with only an
    /// address is named by the part before the `@`, which beats dropping them.
    static func participantNames(_ people: [Person]?) -> [String] {
        var seen = Set<String>(), names: [String] = []
        for person in people ?? [] {
            let name = firstNonEmpty(person.name)
                ?? person.email.flatMap { $0.split(separator: "@").first.map(String.init) }
            guard let name, !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
            names.append(name)
        }
        return names
    }

    /// One line per turn: who said it, then what. The microphone is the user.
    static func transcriptText(_ segments: [Segment]?) -> String? {
        let lines = (segments ?? []).compactMap { segment -> String? in
            guard let text = segment.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return nil }
            return "\(speakerLabel(segment.speaker)): \(text)"
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func speakerLabel(_ speaker: Segment.Speaker?) -> String {
        if let name = firstNonEmpty(speaker?.name) { return name }
        if speaker?.attribution == "me" || speaker?.source == "microphone" { return "Me" }
        if let label = firstNonEmpty(speaker?.diarizationLabel) { return label }
        return "Them"
    }

    // MARK: - Importing the same note twice

    /// Stored with the notes, so the check needs no second file that could
    /// disagree with the history it describes.
    static func marker(for noteID: String) -> String { "<!-- granola:\(noteID) -->" }

    static func importedIDs(in texts: [String]) -> Set<String> {
        var found = Set<String>()
        let pattern = "<!-- granola:(not_[a-zA-Z0-9]{14}) -->"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return found }
        for text in texts {
            let range = NSRange(text.startIndex..., in: text)
            for match in regex.matches(in: text, range: range) {
                if let r = Range(match.range(at: 1), in: text) { found.insert(String(text[r])) }
            }
        }
        return found
    }

    // MARK: - How many will fit

    /// What an import may bring in without removing anything. History keeps the
    /// newest `cap` entries and drops the oldest; an import of old meetings sorts
    /// to the bottom, so past the cap it would delete the user's own older
    /// recordings to make room for somebody else's notes. It never does.
    static func room(existing: Int, cap: Int) -> Int { max(0, cap - existing) }

    struct Plan: Equatable {
        var toFetch: [Stub]
        var alreadyHere: Int
        var deleted: Int
        var noRoom: Int
    }

    /// `stubs` arrive newest first, and the newest are the ones kept when there
    /// is not room for all.
    static func plan(stubs: [Stub], alreadyImported: Set<String>, room: Int) -> Plan {
        var plan = Plan(toFetch: [], alreadyHere: 0, deleted: 0, noRoom: 0)
        for stub in stubs {
            if stub.deletedAt != nil || !isNoteID(stub.id) { plan.deleted += 1; continue }
            if alreadyImported.contains(stub.id) { plan.alreadyHere += 1; continue }
            if plan.toFetch.count < room { plan.toFetch.append(stub) } else { plan.noRoom += 1 }
        }
        return plan
    }
}
