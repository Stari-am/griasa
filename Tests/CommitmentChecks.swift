import Foundation

// Checks for the promise record's decoder. The file this guards holds every
// open promise the user has; a decoder that throws on one missing key loses all
// of them at once, because the array is decoded in a single call.

/// Returns the number of failed checks, so the entry point decides the exit code.
func runCommitmentChecks() -> Int {
var failures = 0

func check(_ passed: Bool, rule: String, meaning: String, saw: String) {
    if passed { return }
    failures += 1
    print("""

    ✗ \(rule)
      why it matters: \(meaning)
      what happened:  \(saw)
    """)
}

// The plain coders, deliberately: CommitmentStore uses `JSONDecoder()` and
// `JSONEncoder()` with no date strategy, so dates on disk are numbers. A check
// configured with .iso8601 passed every synthetic case and then failed on the
// real file — which is exactly the mistake this check exists to catch, made by
// the check itself.
let decoder = JSONDecoder()
let encoder = JSONEncoder()

// A file written before the closure fields existed — which is every file on
// every machine that has ever run this app.
do {
    let old = """
    [{"id":"6C7B5B4E-0000-4000-8000-000000000001","text":"Send the pricing model",
      "owner":"Petrov","isMine":false,"sourceTitle":"Pricing review",
      "date":778413600,"done":false}]
    """
    let items = try? decoder.decode([Commitment].self, from: Data(old.utf8))
    check(items?.count == 1 && items?.first?.suggestedDoneQuote == nil,
          rule: "a record saved before the closure fields existed still decodes",
          meaning: "the promises file is decoded as one array, so a decoder that throws on "
                 + "a missing key does not lose one record — it loses every record",
          saw: items == nil ? "decoding threw" : "decoded \(items!.count), quote "
             + "\(String(describing: items!.first?.suggestedDoneQuote))")
}

// Only `text` is genuinely required. Everything else has to survive absence,
// including fields that predate this change.
do {
    let sparse = #"[{"text":"Just the text"}]"#
    let items = try? decoder.decode([Commitment].self, from: Data(sparse.utf8))
    check(items?.count == 1 && items?.first?.isMine == true && items?.first?.done == false,
          rule: "a record with nothing but its text decodes to sensible defaults",
          meaning: "records have been written by four versions of this app; the decoder has "
                 + "to read all of them, not the newest shape",
          saw: items == nil ? "decoding threw" : "isMine \(items!.first!.isMine), "
             + "done \(items!.first!.done)")
}

// The evidence has to survive a round trip, or a detection is lost on quit and
// the same conversation gets re-analysed forever.
do {
    let item = Commitment(text: "Send the pricing model", owner: "Petrov", isMine: false,
                          sourceTitle: "Pricing review",
                          suggestedDoneQuote: "sent it this morning",
                          suggestedDoneAt: Date(timeIntervalSince1970: 1_800_000_000))
    let back = (try? encoder.encode(item)).flatMap {
        try? decoder.decode(Commitment.self, from: $0)
    }
    check(back?.suggestedDoneQuote == "sent it this morning"
          && back?.suggestedDoneAt == item.suggestedDoneAt,
          rule: "a detected closure and its quote survive being saved and read back",
          meaning: "the quote is the only thing that lets a person judge the detection in "
                 + "one glance; losing it turns the suggestion into an unexplained claim",
          saw: "quote \(String(describing: back?.suggestedDoneQuote))")
}

// A suggestion on an already-closed promise must not be offered again.
do {
    var item = Commitment(text: "x", owner: "Petrov", isMine: false, sourceTitle: "",
                          suggestedDoneQuote: "did it")
    let openHasIt = item.hasClosureSuggestion
    item.done = true
    check(openHasIt && !item.hasClosureSuggestion,
          rule: "a closed promise offers no closure suggestion",
          meaning: "otherwise a promise the user already ticked keeps asking to be ticked",
          saw: "open \(openHasIt), closed \(item.hasClosureSuggestion)")
}

// The chat source fields are optional and must not cost anyone their file: a
// record written before conversations existed has none of the three keys.
do {
    let old = #"[{"text":"Send the deck","owner":"Petrov","isMine":false,"sourceTitle":"Sync"}]"#
    let items = try? decoder.decode([Commitment].self, from: Data(old.utf8))
    check(items?.count == 1 && items?.first?.sourceChatID == nil
          && items?.first?.sourceChatDay == nil && items?.first?.sourceMessageID == nil,
          rule: "a record saved before chat sources existed still decodes",
          meaning: "the promises file is one array; a decoder that throws on a missing key loses every promise",
          saw: items == nil ? "decoding threw" : "decoded \(items!.count)")

    let item = Commitment(text: "Send the deck", owner: "Petrov", isMine: false, sourceTitle: "Chat",
                          sourceChatID: "chat7", sourceChatDay: "2026-10-20", sourceMessageID: "m91")
    let back = (try? encoder.encode(item)).flatMap { try? decoder.decode(Commitment.self, from: $0) }
    check(back?.sourceChatID == "chat7" && back?.sourceChatDay == "2026-10-20"
          && back?.sourceMessageID == "m91",
          rule: "a promise keeps its chat, day and message through save and load",
          meaning: "they are how the person gets from a promise back to the words it came from",
          saw: "\(String(describing: back?.sourceChatID)), \(String(describing: back?.sourceChatDay)), \(String(describing: back?.sourceMessageID))")
}

// The real file, because a synthetic case proves the decoder handles the shape
// somebody imagined, and this one proves it handles the shape on disk.
do {
    let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Griasa/commitments.json")
    if let data = try? Data(contentsOf: url) {
        let items = try? decoder.decode([Commitment].self, from: data)
        check(items != nil,
              rule: "the real commitments.json on this machine decodes",
              meaning: "this is the file the change is actually risking; a synthetic case "
                     + "only proves the shape somebody thought of",
              saw: items == nil ? "decoding threw" : "decoded \(items!.count)")
        if let items { print("  · the real commitments.json decodes: \(items.count) promises") }
    } else {
        print("  · no commitments.json on this machine — skipped the live decode")
    }
}

// Replacing a meeting's promises when its notes are rebuilt.
do {
    let entry = UUID(), other = UUID()
    func p(_ text: String, _ e: UUID?, done: Bool = false) -> Commitment {
        Commitment(text: text, owner: "Petrov", isMine: false, sourceTitle: "M", sourceEntryID: e, done: done)
    }
    let untouched = p("Send the deck", entry)
    let isDone = p("Pay the invoice", entry, done: true)
    var reviewed = p("Book the room", entry); reviewed.reviewedAt = Date()
    var suggested = p("Call legal", entry); suggested.suggestedDoneQuote = "I called them"
    var reassigned = p("Draft the spec", entry); reassigned.edited = true
    let foreign = p("Send the deck", other)
    let existing = [untouched, isDone, reviewed, suggested, reassigned, foreign]
    let plan = PromiseReplacement.plan(existing: existing, entryID: entry, incoming: [p("Something new", entry)])
    check(plan.remove == [untouched.id],
          rule: "only untouched promises of the rebuilt meeting are removed",
          meaning: "done, reviewed, closure-suggested and edited promises are the user's work; other meetings' promises are not this rebuild's business",
          saw: "\(plan.remove.count) removed")
    check(plan.add.map(\.text) == ["Something new"],
          rule: "new promises are added", meaning: "the rebuilt notes' promises replace the removed ones", saw: "\(plan.add.map(\.text))")
    let again = PromiseReplacement.plan(existing: existing, entryID: entry,
        incoming: [p("pay the invoice.", entry), p("Book the room", entry), p("Draft the spec", entry), p("Send the deck", entry)])
    check(again.add.map(\.text) == ["Send the deck"],
          rule: "an incoming promise matching a kept one of the same meeting is not added",
          meaning: "a closed promise must never come back after a rebuild; an untouched one is removed and re-added",
          saw: "\(again.add.map(\.text))")
    check(!untouched.isTouched && isDone.isTouched && reviewed.isTouched && suggested.isTouched && reassigned.isTouched,
          rule: "isTouched is done, reviewed, closure suggested or edited", meaning: "it decides what a rebuild may remove", saw: "")
    check(!PromiseReplacement.shouldReplace(requests: 1, unreadable: 1)
          && !PromiseReplacement.shouldReplace(requests: 0, unreadable: 0)
          && PromiseReplacement.shouldReplace(requests: 1, unreadable: 0),
          rule: "a rebuild replaces only after a clean, readable extraction",
          meaning: "an unreadable reply looks like 'no promises' and must not wipe the old ones", saw: "")
    let doneReworded = p("Send Anna Petrova the take-home assignment", entry, done: true)
    let reworded = PromiseReplacement.plan(existing: [doneReworded], entryID: entry,
        incoming: [p("Send Anna the take-home assignment", entry), p("Book the flights", entry)])
    check(reworded.add.map(\.text) == ["Book the flights"],
          rule: "an incoming promise that rewords a touched one of the same meeting is not added",
          meaning: "a rebuild's model words the same promise differently; a done promise must not return as a new open one",
          saw: "\(reworded.add.map(\.text))")
    var openOther = p("Send the deck", other)
    let dupes = PromiseReplacement.withoutOpenDuplicates([p("send the deck.", entry), p("New one", entry)], against: [openOther])
    openOther.done = true
    let closedOther = PromiseReplacement.withoutOpenDuplicates([p("Send the deck", entry)], against: [openOther])
    check(dupes.map(\.text) == ["New one"] && closedOther.count == 1,
          rule: "a rebuild adds nothing that a fresh extraction would refuse",
          meaning: "an open promise with the same text elsewhere is a duplicate; a closed one is not", saw: "\(dupes.map(\.text))")
    let old = #"[{"text":"x","owner":"A","isMine":true,"sourceTitle":"t"}]"#
    let oldItem = (try? decoder.decode([Commitment].self, from: Data(old.utf8)))?.first
    check(oldItem?.edited == false, rule: "a promise saved before the edited flag decodes as not edited",
          meaning: "old files must still load", saw: "\(String(describing: oldItem?.edited))")
    let rt = (try? encoder.encode(reassigned)).flatMap { try? decoder.decode(Commitment.self, from: $0) }
    check(rt?.edited == true, rule: "the edited flag survives save and load", meaning: "else a rebuild would delete an edited promise", saw: "")
}

return failures
}
