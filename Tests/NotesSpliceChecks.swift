import Foundation

// Checks for rebuilding the notes of a finished meeting without touching the
// transcript under them.

/// Returns the number of failed checks, so the entry point decides the exit code.
func runNotesSpliceChecks() -> Int {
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

func tail(_ s: String) -> String {
    guard let r = s.range(of: #"(?m)^## Transcript[ \t]*$"#, options: .regularExpression) else { return "" }
    return String(s[r.lowerBound...])
}
func headingCount(_ s: String) -> Int {
    s.components(separatedBy: "\n").filter { $0.hasPrefix("## Transcript") }.count
}

let transcript = "## Transcript\n\n**You:** Hello  \n\n> 📝 **Note [00:01]:** a  note\n\n\n  tail with spaces  \n\n"
let old = "# Meeting notes — Sync\n\n## Summary\nOld.\n\n<!-- griasa-template: 1 Sales -->\n\n\n" + transcript
let fresh = "# Meeting notes — Sync\n\n## Summary\nNew.\n\n## Сильные стороны\n- да\n\n<!-- griasa-template: 2 Other -->\n"

let result = NotesSplice.replacingNotes(in: old, with: fresh)
check(tail(result) == transcript, rule: "the transcript section is kept byte for byte",
      meaning: "a rebuild of the notes must never alter what was said",
      saw: "got \(tail(result).debugDescription)")
check(result.hasPrefix("# Meeting notes — Sync\n\n## Summary\nNew."), rule: "the new notes replace the old ones",
      meaning: "the template change has to show", saw: result)
check(!result.contains("Old.") && result.contains("## Сильные стороны"), rule: "Russian block headings survive, old notes are gone",
      meaning: "non-English templates are first-class", saw: result)
check(result.contains("<!-- griasa-template: 2 Other -->\n\n## Transcript"), rule: "the new marker sits right above the transcript, one blank line between",
      meaning: "the template is restored from that line", saw: result)

let withOwn = NotesSplice.replacingNotes(in: old, with: fresh + "\n## Transcript\n\nmade up\n")
check(headingCount(withOwn) == 1 && !withOwn.contains("made up") && tail(withOwn) == transcript,
      rule: "a transcript in the new notes is dropped",
      meaning: "the model must not be able to rewrite or duplicate the transcript", saw: withOwn)

let bare = NotesSplice.replacingNotes(in: "# Imported\n\nSome notes\n", with: "# New\n\n## Summary\nX\n\n\n")
check(bare == "# New\n\n## Summary\nX\n", rule: "old notes without a transcript give the new notes and nothing else",
      meaning: "imported notes have no transcript to keep", saw: bare.debugDescription)

let part = NotesSplice.notesPart(of: old)
check(part == "# Meeting notes — Sync\n\n## Summary\nOld.\n\n<!-- griasa-template: 1 Sales -->\n",
      rule: "notesPart stops at the transcript heading and keeps the marker, trailing blanks trimmed to one newline",
      meaning: "the previous version and the 'since last time' source are the notes only", saw: part.debugDescription)
check(NotesSplice.notesPart(of: "# A\n\n## Сильные стороны\n- x\n\n## Transcript\nhi") == "# A\n\n## Сильные стороны\n- x\n",
      rule: "notesPart keeps Russian headings", meaning: "non-English notes are whole", saw: "")
check(NotesSplice.notesPart(of: "# A\n\nno heading\n\n") == "# A\n\nno heading\n",
      rule: "notesPart of a file without transcript is all of it", meaning: "imported notes", saw: "")

let mid = "# A\n\nWe said ## Transcript is a heading.\n\n## Transcript\nreal"
check(NotesSplice.notesPart(of: mid) == "# A\n\nWe said ## Transcript is a heading.\n",
      rule: "a mid-line '## Transcript' is not the heading", meaning: "same rule as the assembler", saw: NotesSplice.notesPart(of: mid))
check(tail(NotesSplice.replacingNotes(in: mid, with: "# B\n")) == "## Transcript\nreal",
      rule: "splice finds the real heading, not a mid-line mention", meaning: "no cut in the middle of a sentence", saw: "")

let url = URL(fileURLWithPath: "/tmp/x/meeting-transcript.md")
check(NotesSplice.previousVersionURL(besideNotes: url).path == "/tmp/x/meeting-transcript.previous.md",
      rule: "the previous version lives beside the notes", meaning: "one level of undo, easy to find", saw: NotesSplice.previousVersionURL(besideNotes: url).path)

let marked = "## Summary\nS\n  <!-- griasa-template: not-a-uuid Odd -->\n<!-- griasa-template: 2FA425D6-5617-44C2-89E7-64242D91770A 1-1 -->\n"
let unmarked = TemplateMarker.stripped(marked)
check(unmarked == "## Summary\nS\n",
      rule: "stripped removes every marker-shaped line and nothing else",
      meaning: "previous notes handed to the model carry no hidden template line", saw: unmarked.debugDescription)

let rawFallback = NotesSplice.rawFallbackHeading + "\n\n_Configure an AI provider…_\n\n```\nhi\n```\n" + TemplateMarker.line(id: UUID(), name: "General") + "\n"
check(NotesSplice.isRawFallback(rawFallback) && !NotesSplice.isRawFallback("# Meeting notes — X\n\n## Summary\nWe read # Meeting transcript (raw) aloud.\n"),
      rule: "the raw fallback file is recognised by its first line only",
      meaning: "rebuilding a raw fallback must not overwrite the previous version of real notes",
      saw: "")

// The previous meeting's recap is not read again as this meeting's promises or decisions.
let withRecap = "# Meeting notes — Sync\n\n## Summary\nS.\n\n## Since last time\n- Send the deck — done: \"sent it\"\n\n## Key points\n- K\n\n## Action items\n- A\n\n## Transcript\n\n**You:** hi\n"
let noRecap = NotesSplice.withoutSection("Since last time", in: withRecap)
check(!noRecap.contains("Since last time") && !noRecap.contains("Send the deck"),
      rule: "withoutSection removes the section from its heading to the next heading",
      meaning: "last meeting's items must not be extracted again as this meeting's", saw: noRecap.debugDescription)
check(noRecap == "# Meeting notes — Sync\n\n## Summary\nS.\n\n## Key points\n- K\n\n## Action items\n- A\n\n## Transcript\n\n**You:** hi\n",
      rule: "withoutSection leaves the other sections and the transcript untouched",
      meaning: "only the recap is hidden from extraction", saw: noRecap.debugDescription)
let recapLast = NotesSplice.withoutSection("Since last time", in: "## Summary\nS\n## Since last time\n- x\n")
check(recapLast == "## Summary\nS",
      rule: "withoutSection runs to the end when no heading follows", meaning: "a recap at the end is removed too", saw: recapLast.debugDescription)
let plain = "# A\n\n## Summary\nS\n\n## Action items\n- a\n"
check(NotesSplice.withoutSection("Since last time", in: plain) == plain,
      rule: "withoutSection leaves a file without the section unchanged", meaning: "older notes extract as before", saw: "")
let midRecap = "# A\n\n## Summary\nWe wrote ## Since last time in the doc.\n\n## Action items\n- a\n"
check(NotesSplice.withoutSection("Since last time", in: midRecap) == midRecap,
      rule: "a mid-line '## Since last time' is not a heading", meaning: "no cut in the middle of a sentence", saw: "")

return failures
}
