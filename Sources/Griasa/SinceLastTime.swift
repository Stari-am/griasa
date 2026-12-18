import Foundation

/// A finished meeting reduced to what choosing a previous one needs.
struct PastMeetingRef: Equatable {
    var id: UUID
    var date: Date
    var seriesKey: String?
    var people: Set<String>
    /// The notes above `## Transcript`.
    var notes: String
}

/// Which earlier meeting "Since last time" compares against, and what is shown
/// of it. No link is better than a wrong one, so every doubtful case is nil.
enum SinceLastTime {
    static let window: TimeInterval = 60 * 86_400
    static let notesCap = 6_000
    static let maxItems = 15

    /// "<seriesID>|<lowercased title>", nil for a non-recurring event.
    static func seriesKey(seriesID: String?, title: String) -> String? {
        guard let id = seriesID, !id.isEmpty else { return nil }
        return "\(id)|\(title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    /// Participants without the user, trimmed and lowercased. Alias
    /// canonicalization is the caller's job.
    static func people(_ participants: [String], myName: String) -> Set<String> {
        var out = Set<String>()
        for p in participants {
            let n = p.trimmingCharacters(in: .whitespacesAndNewlines)
            if n.isEmpty { continue }
            if PromiseOwner.isMe(n, myName: myName) || PromiseOwner.isMe(myName, myName: n) { continue }
            out.insert(n.lowercased())
        }
        return out
    }

    static func previous(before date: Date, seriesKey: String?, people: Set<String>,
                         among: [PastMeetingRef], excluding id: UUID? = nil) -> PastMeetingRef? {
        let earlier = among.filter { $0.date < date && $0.id != id }
        if let key = seriesKey {
            return earlier.filter { $0.seriesKey == key }.max { $0.date < $1.date }
        }
        guard !people.isEmpty else { return nil }
        return earlier
            .filter { $0.people == people && date.timeIntervalSince($0.date) <= window }
            .max { $0.date < $1.date }
    }

    /// The PREVIOUS MEETING block for the prompt; nil when there is nothing usable.
    static func input(previous: PastMeetingRef, openPromises: [Commitment],
                      decisions: [Decision]) -> String? {
        let notes = String(previous.notes.trimmingCharacters(in: .whitespacesAndNewlines).prefix(notesCap))
        var items: [String] = []
        for p in openPromises {
            var line = "- Promise: \(p.text) (owner: \(p.owner))"
            if let q = p.sourceQuote, !q.isEmpty { line += " — \"\(q)\"" }
            items.append(line)
        }
        for d in decisions {
            var line = "- Decision: \(d.text)"
            if let q = d.quote, !q.isEmpty { line += " — \"\(q)\"" }
            items.append(line)
        }
        items = Array(items.prefix(maxItems))
        if items.isEmpty && notes.isEmpty { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        var out = "PREVIOUS MEETING\nThese items and notes are from the previous meeting on \(f.string(from: previous.date)), not from this one.\n"
        if !items.isEmpty { out += "\nItems from the previous meeting:\n" + items.joined(separator: "\n") + "\n" }
        if !notes.isEmpty { out += "\nPrevious notes:\n" + notes + "\n" }
        return out
    }
}
