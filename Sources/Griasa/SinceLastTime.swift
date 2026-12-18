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

    /// Longest stretch an old recording's calendar lookup may cover.
    static let lookupCap: TimeInterval = 4 * 3_600

    /// When an old recording ran, for finding its calendar event: from the start
    /// the recorder put in the folder name to when its audio (else its raw
    /// transcript) was last written, at most `lookupCap` later. Never the newest
    /// file in the folder: notes rebuilt days later would stretch it over other
    /// events. nil when the folder name is not the recorder's timestamp.
    static func recordingWindow(folderName: String, audioEnd: Date?, rawEnd: Date?) -> ClosedRange<Date>? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        guard let start = formatter.date(from: folderName) else { return nil }
        let end = min(audioEnd ?? rawEnd ?? start, start.addingTimeInterval(lookupCap))
        return start...max(start, end)
    }

    static func previous(before date: Date, seriesKey: String?, people: Set<String>,
                         among: [PastMeetingRef], excluding id: UUID? = nil) -> PastMeetingRef? {
        let earlier = among.filter { $0.date < date && $0.id != id }
        if let key = seriesKey {
            if let hit = earlier.filter({ $0.seriesKey == key }).max(by: { $0.date < $1.date }) { return hit }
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
        func one(_ s: String) -> String {
            s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
        var items: [String] = []
        for p in openPromises {
            var line = "- Promise: \(one(p.text)) (owner: \(one(p.owner)))"
            if let q = p.sourceQuote, !one(q).isEmpty { line += " — \"\(one(q))\"" }
            items.append(line)
        }
        for d in decisions {
            var line = "- Decision: \(one(d.text))"
            if let q = d.quote, !one(q).isEmpty { line += " — \"\(one(q))\"" }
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
