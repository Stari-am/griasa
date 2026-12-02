import Foundation

// Checks for bringing a Granola user's notes in through its documented API.
// The fixtures are shaped from the API reference, including the ways it says a
// field can be null, because the first real response will not be tidier.

/// Returns the number of failed checks, so the entry point decides the exit code.
func runGranolaChecks() -> Int {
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

func note(_ json: String) -> GranolaImport.Note? {
    try? GranolaImport.decoder().decode(GranolaImport.Note.self, from: Data(json.utf8))
}

let full = note("""
{"id":"not_1d3tmYTlCICgjy","object":"note","title":"Checkout weekly",
 "owner":{"name":"Dana","email":"dana@example.com"},
 "created_at":"2026-11-02T10:05:00Z","updated_at":"2026-11-02T11:00:00Z","deleted_at":null,
 "calendar_event":{"event_title":"Checkout sync","scheduled_start_time":"2026-11-02T10:00:00Z"},
 "attendees":[{"name":"Dana Ortiz","email":"dana@example.com"},
              {"name":null,"email":"lev@example.com"},
              {"name":"dana ortiz","email":"dana2@example.com"}],
 "summary_markdown":"## Decisions\\n- Ship Friday","summary_text":"Decisions: ship Friday",
 "private_notes_markdown":"ask Lev about the vendor","private_notes_text":"ask Lev about the vendor",
 "transcript":[
   {"speaker":{"source":"microphone","attribution":"me"},"text":"We ship Friday."},
   {"speaker":{"source":"speaker","diarization_label":"Speaker A"},"text":"Agreed."},
   {"speaker":{"source":"speaker","name":"Lev"},"text":"I will send the contract."},
   {"speaker":{"source":"speaker","attribution":"them"},"text":"   "}]}
""")
check(full != nil,
      rule: "a note decodes with snake_case keys, nulls and absent fields",
      meaning: "one unexpected shape must not stop an import of two hundred notes",
      saw: "decoding failed")

if let full {
    let without = GranolaImport.meeting(from: full, includeTranscript: false)
    let with = GranolaImport.meeting(from: full, includeTranscript: true)

    check(without?.title == "Checkout weekly",
          rule: "the note's own title wins over the calendar event's",
          meaning: "the title is what the user named it, and it is what they will search for",
          saw: without?.title ?? "nil")

    check(without?.date == GranolaImport.parseDate("2026-11-02T10:00:00Z"),
          rule: "the date is when the meeting was scheduled, not when the note was written",
          meaning: "an hour's difference moves a meeting across midnight, and deadlines like \"by Friday\" are worked out from this date",
          saw: String(describing: without?.date))

    check(without?.participants == ["Dana Ortiz", "lev"],
          rule: "participants keep their order, appear once however they are spelled, and an address alone is named by what precedes the @",
          meaning: "a person listed twice gets two pages; a person dropped has no promises tracked",
          saw: String(describing: without?.participants))

    let body = without?.body ?? ""
    check(body.contains("Ship Friday") && body.contains("## My notes") && body.contains("ask Lev about the vendor"),
          rule: "the summary and the user's own typed notes both come in, the notes under their own heading",
          meaning: "the typed notes are the part only this person wrote; dropping them loses what they cared about",
          saw: body)

    check(!body.contains("## Transcript") && !body.contains("We ship Friday."),
          rule: "the transcript stays out unless asked for",
          meaning: "a transcript is tens of kilobytes a meeting, and history is one file rewritten on every save",
          saw: body)

    let transcriptBody = with?.body ?? ""
    check(transcriptBody.contains("Me: We ship Friday.")
            && transcriptBody.contains("Speaker A: Agreed.")
            && transcriptBody.contains("Lev: I will send the contract.")
            && !transcriptBody.contains("Them:"),
          rule: "the transcript names the user, a named person, or a diarization label, and drops blank turns",
          meaning: "promises are attributed from who said them; an unlabelled turn would be nobody's",
          saw: transcriptBody)

    check(body.contains(GranolaImport.marker(for: "not_1d3tmYTlCICgjy"))
            && body.contains("Imported into Griasa from Granola"),
          rule: "an imported note says where it came from and carries its Granola id",
          meaning: "readers can tell it was not recorded here, and a second import can tell it is already here",
          saw: body)
}

// What a hostile or broken response may not do.
let noDate = note(#"{"id":"not_1d3tmYTlCICgjy","summary_text":"x"}"#)
let noContent = note(#"{"id":"not_1d3tmYTlCICgjy","created_at":"2026-11-02T10:00:00Z","summary_text":"  ","summary_markdown":null}"#)
let badID = note(#"{"id":"../../v1/notes","created_at":"2026-11-02T10:00:00Z","summary_text":"x"}"#)
check([noDate, noContent, badID].allSatisfy { $0 != nil }
        && GranolaImport.meeting(from: noDate!, includeTranscript: false) == nil
        && GranolaImport.meeting(from: noContent!, includeTranscript: false) == nil
        && GranolaImport.meeting(from: badID!, includeTranscript: false) == nil,
      rule: "a note with no date, no content, or a malformed id is skipped",
      meaning: "no date would put it on top of the history as the latest meeting; no content is an empty row; a bad id must never reach a URL",
      saw: "one of them became a meeting")

check(GranolaImport.noteURL(id: "../../x", transcript: false) == nil
        && GranolaImport.noteURL(id: "not_1d3tmYTlCICgjy", transcript: true)?.absoluteString
            == "https://public-api.granola.ai/v1/notes/not_1d3tmYTlCICgjy?include=transcript",
      rule: "a note URL is built only from a well-formed id",
      meaning: "an id comes from a server response and ends up in a path",
      saw: String(describing: GranolaImport.noteURL(id: "../../x", transcript: false)))

let list = GranolaImport.listURL(cursor: "abc=", updatedAfter: nil)?.absoluteString ?? ""
check(list.contains("page_size=30") && list.contains("cursor=abc%3D") && list.hasPrefix("https://public-api.granola.ai/v1/notes?"),
      rule: "listing asks for the largest page and passes the cursor back",
      meaning: "ten a page triples the requests, each one spending the five-a-second allowance",
      saw: list)

// The list is stubs; it must decode with the camelCase pagination fields.
let page = try? GranolaImport.decoder().decode(GranolaImport.Page.self, from: Data("""
{"notes":[{"id":"not_1d3tmYTlCICgjy","title":null,"created_at":"2026-11-02T10:00:00Z","updated_at":"2026-11-02T10:00:00Z","deleted_at":null}],
 "hasMore":true,"cursor":"next"}
""".utf8))
check(page?.hasMore == true && page?.cursor == "next" && page?.notes.count == 1,
      rule: "a list page decodes hasMore and cursor",
      meaning: "reading the wrong field name ends the import after the first page without saying so",
      saw: String(describing: page))

// Importing twice.
let stored = GranolaImport.meeting(from: full!, includeTranscript: false)!.body
check(GranolaImport.importedIDs(in: ["unrelated", stored]) == ["not_1d3tmYTlCICgjy"]
        && GranolaImport.importedIDs(in: ["<!-- granola:not_short -->"]).isEmpty,
      rule: "notes already in history are found by their stored marker, and a malformed marker counts for nothing",
      meaning: "running the import twice must not double every meeting and every promise in them",
      saw: String(describing: GranolaImport.importedIDs(in: [stored])))

// Room: an import never removes anything.
func stub(_ n: Int, deleted: Bool = false) -> GranolaImport.Stub {
    GranolaImport.Stub(id: "not_" + String(format: "%014d", n), title: nil, createdAt: nil, updatedAt: nil,
                       deletedAt: deleted ? "2026-01-01T00:00:00Z" : nil)
}
let plan = GranolaImport.plan(stubs: [stub(1), stub(2), stub(3, deleted: true), stub(4), stub(5)],
                              alreadyImported: [stub(2).id], room: 2)
check(plan.toFetch.map(\.id) == [stub(1).id, stub(4).id]
        && plan.alreadyHere == 1 && plan.deleted == 1 && plan.noRoom == 1,
      rule: "the newest notes that fit are fetched; duplicates, deleted notes and the overflow are counted apart",
      meaning: "the user must be told how many were left behind and why, not shown a smaller number",
      saw: "\(plan)")

check(GranolaImport.room(existing: 120, cap: 500) == 380 && GranolaImport.room(existing: 500, cap: 500) == 0
        && GranolaImport.room(existing: 700, cap: 500) == 0,
      rule: "room is what is left under the cap, never negative",
      meaning: "history drops its oldest entries past the cap, which would be the user's own recordings",
      saw: "\(GranolaImport.room(existing: 120, cap: 500)), \(GranolaImport.room(existing: 500, cap: 500)), \(GranolaImport.room(existing: 700, cap: 500))")

check(GranolaImport.retryDelay(attempt: 0) == 2 && GranolaImport.retryDelay(attempt: 1) == 4
        && GranolaImport.retryDelay(attempt: 9) == 30
        && GranolaImport.minimumInterval >= 0.2,
      rule: "a rate-limited request waits two seconds, then doubles up to thirty, and requests are spaced at most five a second",
      meaning: "hammering a limited key is what gets it blocked",
      saw: "\(GranolaImport.retryDelay(attempt: 0)), \(GranolaImport.retryDelay(attempt: 1)), \(GranolaImport.retryDelay(attempt: 9))")

check(GranolaImport.cleanKey("  grn_abc123\n") == "grn_abc123"
        && GranolaImport.cleanKey("grn abc") == nil && GranolaImport.cleanKey("  \n") == nil,
      rule: "a pasted key loses surrounding whitespace, and text with a space inside is not a key",
      meaning: "a key pasted with a trailing newline fails with an error that says nothing useful",
      saw: String(describing: GranolaImport.cleanKey("  grn_abc123\n")))

return failures
}
