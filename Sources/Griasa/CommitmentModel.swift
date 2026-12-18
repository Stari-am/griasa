import Foundation

/// One promise made in a meeting — the user's own ("My promises") or someone
/// else's ("Waiting on others"), so follow-ups don't get lost.
///
/// Foundation only, and moved here the moment it needed a new field, for the
/// reason `Person` was moved: Swift's synthesized decoder throws
/// `keyNotFound` for a missing key *even when the property has a default*, the
/// whole array is decoded in one go, and a file written before the field
/// existed would therefore take every promise on it down. The decoder below is
/// written by hand and `CommitmentChecks` decodes the real file on disk to
/// prove it.
struct Commitment: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    /// Display name of whoever made the promise.
    var owner: String
    var isMine: Bool
    /// The phrasing of the deadline as spoken ("by Friday"), when any.
    var dueHint: String?
    /// The deadline resolved to a real date, when the model was confident.
    var dueDate: Date?
    /// Meeting the promise came from; empty for manually added items.
    var sourceTitle: String
    var sourceEntryID: UUID?
    var date = Date()
    var done = false
    var doneAt: Date?

    /// The phrase from a later conversation that says this was finished.
    ///
    /// Stored rather than acted on. Closing a promise the user still owes is a
    /// far worse error than leaving a finished one open — the first is found out
    /// by the person who was promised, the second is a line of noise — so a
    /// detection waits here, with its evidence, until somebody agrees.
    var suggestedDoneQuote: String?
    var suggestedDoneAt: Date?

    /// When the user last confirmed this is still real, for a promise old
    /// enough to be worth asking about.
    var reviewedAt: Date?

    /// Set when the user changes the text, owner or date through the app. An
    /// edited promise survives a rebuild of its meeting's notes.
    var edited = false

    /// The words in the meeting this promise was taken from, and where they
    /// were said ("mm:ss"), when the transcript showed it. Optional: promises
    /// saved before this field, and ones added by hand, have neither.
    var sourceQuote: String?
    var sourceAt: String?

    /// Where a promise taken from a chat came from: the chat, the day, and the
    /// message. Optional for the same reason as the two above — promises from
    /// meetings and ones added by hand have none, and neither do files saved
    /// before conversations existed.
    var sourceChatID: String?
    var sourceChatDay: String?
    var sourceMessageID: String?

    var hasClosureSuggestion: Bool { !done && suggestedDoneQuote != nil }

    /// Records that something says this promise is finished, with the words that
    /// say so. Never closes it: `done` is the person's to set. False (and nothing
    /// changed) when it is already done.
    @discardableResult
    mutating func proposeClosure(quote: String, at date: Date = Date()) -> Bool {
        guard !done else { return false }
        suggestedDoneQuote = quote
        suggestedDoneAt = date
        return true
    }

    init(id: UUID = UUID(), text: String, owner: String, isMine: Bool,
         dueHint: String? = nil, dueDate: Date? = nil, sourceTitle: String,
         sourceEntryID: UUID? = nil, date: Date = Date(), done: Bool = false,
         doneAt: Date? = nil, suggestedDoneQuote: String? = nil,
         suggestedDoneAt: Date? = nil, reviewedAt: Date? = nil,
         sourceQuote: String? = nil, sourceAt: String? = nil,
         sourceChatID: String? = nil, sourceChatDay: String? = nil,
         sourceMessageID: String? = nil, edited: Bool = false) {
        self.id = id
        self.text = text
        self.owner = owner
        self.isMine = isMine
        self.dueHint = dueHint
        self.dueDate = dueDate
        self.sourceTitle = sourceTitle
        self.sourceEntryID = sourceEntryID
        self.date = date
        self.done = done
        self.doneAt = doneAt
        self.suggestedDoneQuote = suggestedDoneQuote
        self.suggestedDoneAt = suggestedDoneAt
        self.reviewedAt = reviewedAt
        self.sourceQuote = sourceQuote
        self.sourceAt = sourceAt
        self.sourceChatID = sourceChatID
        self.sourceChatDay = sourceChatDay
        self.sourceMessageID = sourceMessageID
        self.edited = edited
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try container.decode(String.self, forKey: .text)
        owner = try container.decodeIfPresent(String.self, forKey: .owner) ?? ""
        isMine = try container.decodeIfPresent(Bool.self, forKey: .isMine) ?? true
        dueHint = try container.decodeIfPresent(String.self, forKey: .dueHint)
        dueDate = try container.decodeIfPresent(Date.self, forKey: .dueDate)
        sourceTitle = try container.decodeIfPresent(String.self, forKey: .sourceTitle) ?? ""
        sourceEntryID = try container.decodeIfPresent(UUID.self, forKey: .sourceEntryID)
        date = try container.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        done = try container.decodeIfPresent(Bool.self, forKey: .done) ?? false
        doneAt = try container.decodeIfPresent(Date.self, forKey: .doneAt)
        suggestedDoneQuote = try container.decodeIfPresent(String.self, forKey: .suggestedDoneQuote)
        suggestedDoneAt = try container.decodeIfPresent(Date.self, forKey: .suggestedDoneAt)
        reviewedAt = try container.decodeIfPresent(Date.self, forKey: .reviewedAt)
        sourceQuote = try container.decodeIfPresent(String.self, forKey: .sourceQuote)
        sourceAt = try container.decodeIfPresent(String.self, forKey: .sourceAt)
        sourceChatID = try container.decodeIfPresent(String.self, forKey: .sourceChatID)
        sourceChatDay = try container.decodeIfPresent(String.self, forKey: .sourceChatDay)
        sourceMessageID = try container.decodeIfPresent(String.self, forKey: .sourceMessageID)
        edited = try container.decodeIfPresent(Bool.self, forKey: .edited) ?? false
    }

    /// Something the user did with this promise, so a rebuild of the notes it
    /// came from must leave it alone.
    var isTouched: Bool { done || reviewedAt != nil || suggestedDoneQuote != nil || edited }
}

/// What a rebuild of a meeting's notes does to its promises: the untouched ones
/// go, the new ones come in, and nothing the user closed or edited comes back
/// as a second copy.
enum PromiseReplacement {
    /// Same normalisation `CommitmentStore.add` uses to spot a repeated promise.
    static func normalized(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".", with: "")
    }

    /// Whether an extraction may replace anything: it must have asked the model
    /// at least once and been able to read every reply. A reply that could not
    /// be read looks the same as "no promises" and must not wipe the old ones.
    static func shouldReplace(requests: Int, unreadable: Int) -> Bool { requests > 0 && unreadable == 0 }

    /// Drops incoming promises that `CommitmentStore.add` would refuse: the same
    /// text as a still-open promise already on the list (any meeting).
    static func withoutOpenDuplicates(_ incoming: [Commitment], against remaining: [Commitment]) -> [Commitment] {
        var open = Set(remaining.filter { !$0.done }.map { normalized($0.text) })
        return incoming.filter { open.insert(normalized($0.text)).inserted }
    }

    static func plan(existing: [Commitment], entryID: UUID, incoming: [Commitment])
        -> (remove: Set<UUID>, add: [Commitment]) {
        let mine = existing.filter { $0.sourceEntryID == entryID }
        let remove = Set(mine.filter { !$0.isTouched }.map(\.id))
        let touched = mine.filter(\.isTouched)
        var seen = Set(touched.map { normalized($0.text) })
        // The rebuilt notes' model words a promise its own way: a reworded copy
        // of a touched one (same owner, near-same words or quote) is that one.
        let touchedSeen = touched.map { PromiseDuplicate.entry(text: $0.text, owner: $0.owner, quote: $0.sourceQuote) }
        var add: [Commitment] = []
        for item in incoming where seen.insert(normalized(item.text)).inserted {
            guard !PromiseDuplicate.isDuplicate(text: item.text, owner: item.owner, quote: item.sourceQuote,
                                                of: touchedSeen) else { continue }
            add.append(item)
        }
        return (remove, add)
    }
}
