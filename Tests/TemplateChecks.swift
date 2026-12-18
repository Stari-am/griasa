import Foundation

// Checks for the shipped meeting templates and the section lines they put into
// the notes prompt. The frame headings are relied on by History, search and the
// brief, so a template that could shadow one is a bug.

/// Returns the number of failed checks, so the entry point decides the exit code.
func runTemplateChecks() -> Int {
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

func headings(_ text: String) -> [String] {
    text.split(separator: "\n", omittingEmptySubsequences: true)
        .map(String.init).filter { $0.hasPrefix("## ") }
}

do {
    let shipped = MeetingTemplate.shippedSet
    var unedited = shipped[1]; unedited.blocks = [.init(heading: "Old", instruction: "old")]
    var edited = shipped[2]; edited.name = "Mine"; edited.edited = true
    var custom = shipped[3]; custom.id = UUID(); custom.shipped = false; custom.name = "Custom"
    let m = MeetingTemplate.merged(stored: [custom, edited, unedited], shipped: shipped)
    check(m.prefix(shipped.count).map { $0.id } == shipped.map { $0.id } && m.last?.id == custom.id && m.count == shipped.count + 1,
          rule: "merge puts shipped first in shipped order, then custom; new shipped ids are added",
          meaning: "an app update that adds a template must show it, and order must be stable", saw: "\(m.map { $0.name })")
    check(m[1] == shipped[1], rule: "an unedited shipped template takes the current shipped version",
          meaning: "wording fixes reach users who never touched it", saw: "\(m[1].blocks)")
    check(m[2].name == "Mine" && m[2].edited, rule: "an edited shipped template is kept",
          meaning: "the user's edits must survive an update", saw: m[2].name)
    let noGeneral = MeetingTemplate.merged(stored: [custom], shipped: [shipped[1]])
    check(noGeneral.contains { $0.id == MeetingTemplate.generalID },
          rule: "General is never missing after a merge", meaning: "template picking falls back to General", saw: "\(noGeneral.map { $0.name })")
    let dupe = custom
    let corrupt = MeetingTemplate.merged(stored: [custom, dupe, unedited, unedited, edited, edited], shipped: shipped)
    check(Set(corrupt.map { $0.id }).count == corrupt.count,
          rule: "duplicate ids in a stored list still give unique ids", meaning: "ForEach and lookups by id break on duplicates", saw: "\(corrupt.count)")
    check(MeetingTemplate.isFrameHeading(" summary ") && MeetingTemplate.isFrameHeading("Since last time")
            && MeetingTemplate.isFrameHeading("Action items") && MeetingTemplate.isFrameHeading("Transcript")
            && !MeetingTemplate.isFrameHeading("Key points"),
          rule: "frame headings are recognised, case-insensitively", meaning: "a block named Summary would break the notes structure", saw: "")
}

do {
    let shipped = MeetingTemplate.shippedSet
    var a = shipped[1]; a.edited = false; a.name = "stale"
    var b = shipped[1]; b.edited = true; b.name = "mine"
    let m = MeetingTemplate.merged(stored: [a, b], shipped: shipped)
    check(m[1].name == "mine", rule: "with duplicate ids an edited copy wins over an unedited one",
          meaning: "a damaged list must not throw away the user's edit", saw: m[1].name)
    MainActor.assumeIsolated {
        let suite = "griasa-checks-meeting-templates"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        let store = MeetingTemplateStore(defaults: d)
        let id = shipped[1].id
        store.edit(id) { $0.titleWords = $0.titleWords; $0.minOthers = $0.minOthers; $0.name = $0.name }
        check(store.template(id: id)?.edited == false, rule: "saving an unchanged template does not mark it edited",
              meaning: "opening a template must not freeze it against updates", saw: "edited")
        store.edit(id) { $0.blocks[0].instruction = "MINE" }
        check(store.template(id: id)?.edited == true, rule: "a real change marks it edited", meaning: "edits must be kept on update", saw: "not edited")
        check(MeetingTemplateStore(defaults: d).template(id: id)?.blocks[0].instruction == "MINE",
              rule: "an edit survives a reload", meaning: "persistence", saw: "lost")
        store.reset(id)
        check(store.template(id: id) == shipped[1], rule: "reset restores the shipped wording and edited false",
              meaning: "Reset must give back the shipped template", saw: "\(String(describing: store.template(id: id)?.edited))")
        store.delete(MeetingTemplate.generalID)
        check(store.template(id: MeetingTemplate.generalID) != nil, rule: "General can't be deleted", meaning: "General is the fallback", saw: "deleted")
        let before = store.templates.count
        store.delete(shipped[3].id)
        check(store.template(id: shipped[3].id) != nil && store.templates.count == before,
              rule: "deleting a shipped template is a no-op",
              meaning: "a shipped template comes back on the next launch, so deleting it only looks like it worked",
              saw: "deleted")
        let copy = store.duplicate(id)
        let c = store.template(id: copy)
        check(c != nil && c?.id != id && c?.shipped == false && c?.edited == true && c?.blocks == shipped[1].blocks,
              rule: "duplicate yields a custom copy with a new id", meaning: "a copy must not be treated as the shipped one", saw: "\(String(describing: c?.shipped))")
        let custom = store.add()
        store.reset(custom)
        check(store.template(id: custom)?.name == "New template", rule: "reset is a no-op for a custom template", meaning: "custom has nothing to reset to", saw: "changed")
        store.delete(custom)
        check(store.template(id: custom) == nil, rule: "a custom template can be deleted", meaning: "Delete stays for templates the user made", saw: "kept")
        d.removePersistentDomain(forName: suite)
    }
}

let general = MeetingTemplate.general
let gen = headings(general.sections(withSinceLastTime: false))
check(gen.count == 3 && gen[0].hasPrefix("## Summary") && gen[1].hasPrefix("## Key points") && gen[2].hasPrefix("## Action items"),
      rule: "General's sections are Summary, Key points, Action items and nothing else",
      meaning: "General is today's notes; anything extra changes what existing users get",
      saw: "\(gen)")

let genText = general.sections(withSinceLastTime: false)
check(genText == """
## Summary            (3-6 sentences)
## Key points         (bulleted)
## Action items       (bulleted, with owner "You"/"Them" when clear; write "None" if there are none)
""", rule: "General's section lines equal today's prompt lines",
      meaning: "with General the notes must not change at all",
      saw: genText)

// A heading cleared in the editor.
do {
    var t = MeetingTemplate.shippedSet[1]
    t.blocks[0].heading = "  "
    let h = headings(t.sections(withSinceLastTime: false))
    check(h.count == t.blocks.count + 1 && !h.contains { $0.trimmingCharacters(in: .whitespaces) == "##" || $0.hasPrefix("##  ") },
          rule: "a block with an empty heading is left out of the prompt",
          meaning: "the editor keeps an empty heading while typing; the model must not get a nameless section", saw: "\(h)")
    t.blocks = t.blocks.map { var b = $0; b.heading = ""; return b }
    check(t.sections(withSinceLastTime: false) == MeetingTemplate.general.sections(withSinceLastTime: false),
          rule: "a template whose headings are all empty falls back to General's sections",
          meaning: "the notes still get Key points rather than nothing between Summary and Action items",
          saw: t.sections(withSinceLastTime: false))
}

// A stored library from another build, with fields missing.
do {
    let json = #"[{"id":"0C6B9B57-6F4E-4D4B-9A43-3C1C2F0B9E11","name":"Mine","blocks":[{"heading":"Notes"}]}]"#
    let decoded = try? JSONDecoder().decode([MeetingTemplate].self, from: Data(json.utf8))
    let t = decoded?.first
    check(t?.name == "Mine" && t?.blocks.first?.heading == "Notes" && t?.blocks.first?.instruction == ""
            && t?.titleWords == [] && t?.sinceLastTime == true && t?.edited == true && t?.shipped == false,
          rule: "a stored template with missing fields still decodes, with defaults",
          meaning: "a new or dropped field must not make the whole library fail to load and be replaced",
          saw: "\(String(describing: t))")
}

let suffix = "Do not invent content that is not supported by the transcript."
let frame: Set<String> = ["Summary", "Since last time", "Action items", "Transcript"]
for t in MeetingTemplate.shippedSet {
    let h = headings(t.sections(withSinceLastTime: false))
    check(h.first?.hasPrefix("## Summary") == true && h.last?.hasPrefix("## Action items") == true,
          rule: "\(t.name): Summary is the first section and Action items the last",
          meaning: "History, the brief and promise extraction read the frame by position and name",
          saw: "\(h)")
    check(!t.sections(withSinceLastTime: true).split(separator: "\n").contains { $0 == "## Transcript" },
          rule: "\(t.name): the sections never include Transcript",
          meaning: "the frame owns the transcript section",
          saw: t.sections(withSinceLastTime: true))
    check(t.blocks.allSatisfy { !frame.contains($0.heading) },
          rule: "\(t.name): no block heading equals a frame heading",
          meaning: "a block called Summary or Action items would shadow the frame",
          saw: "\(t.blocks.map { $0.heading })")
    let with = t.sections(withSinceLastTime: true).split(separator: "\n").map(String.init)
    check(with.count > 1 && with[1].hasPrefix("## Since last time"),
          rule: "\(t.name): Since last time comes directly after Summary when asked for",
          meaning: "the order is part of the notes contract",
          saw: "\(with.prefix(3))")
    check(!t.sections(withSinceLastTime: false).contains("Since last time"),
          rule: "\(t.name): Since last time is never mentioned when not asked for",
          meaning: "the model would invent a section with no previous notes",
          saw: t.sections(withSinceLastTime: false))
    check(t.blocks.allSatisfy { $0.instruction.hasSuffix(suffix) },
          rule: "\(t.name): every block instruction ends with the no-invention rule",
          meaning: "the notes must stay supported by the transcript",
          saw: "\(t.blocks.filter { !$0.instruction.hasSuffix(suffix) }.map { $0.heading })")
    check(t.shipped && !t.edited && t.sinceLastTime,
          rule: "\(t.name): shipped, unedited, Since last time on",
          meaning: "updates reach only unedited shipped templates",
          saw: "shipped \(t.shipped) edited \(t.edited) since \(t.sinceLastTime)")
}

let set = MeetingTemplate.shippedSet
check(set.count == 13, rule: "13 templates ship", meaning: "the set is a product promise", saw: "\(set.count)")
check(Set(set.map { $0.id }).count == set.count, rule: "shipped ids are unique",
      meaning: "an id names one template for updates", saw: "\(set.map { $0.id })")
check(set.first?.id == MeetingTemplate.generalID, rule: "General is first and has the fixed id",
      meaning: "the fallback is found by id", saw: "\(String(describing: set.first?.id))")

if let data = try? JSONEncoder().encode(set), let back = try? JSONDecoder().decode([MeetingTemplate].self, from: data) {
    check(back == set, rule: "the shipped set survives JSON round-trip", meaning: "templates are stored as JSON", saw: "decoded set differs")
} else {
    check(false, rule: "the shipped set survives JSON round-trip", meaning: "templates are stored as JSON", saw: "encode or decode failed")
}

let interview = set.first { $0.name == "Interview" }
check(interview?.blocks.contains { $0.instruction.contains("apart from the candidate's own words") } == true,
      rule: "Interview keeps the debrief apart from the candidate's own words",
      meaning: "interviewers' talk after the candidate left must never read as the candidate's",
      saw: "\(String(describing: interview?.blocks.map { $0.instruction }))")

// Auto-pick.
func pickName(_ title: String?, series: String? = nil, others: Int? = nil, memory: [String: UUID] = [:],
              templates: [MeetingTemplate] = set) -> (String, TemplatePick.Reason) {
    let r = TemplatePick.pick(eventTitle: title, seriesKey: series, others: others, seriesMemory: memory, templates: templates)
    return (r.template.name, r.reason)
}
func id(_ name: String) -> UUID { set.first { $0.name == name }!.id }
func expect(_ got: (String, TemplatePick.Reason), _ name: String, _ reason: TemplatePick.Reason, _ rule: String) {
    check(got.0 == name && got.1 == reason, rule: rule, meaning: "the post-call screen pre-selects what the spec's order says",
          saw: "\(got)")
}

expect(pickName("Weekly sync", series: "s1", others: 8, memory: ["s1": id("Retrospective")]), "Retrospective", .series,
       "a remembered series template wins over a matching title")
expect(pickName("Weekly sync", series: "s1", others: 8, memory: ["s1": UUID()]), "Team status sync", .title("Weekly sync"),
       "a remembered id that no longer exists falls through to the title rule")
expect(pickName("Weekly sync", series: "other", others: 8, memory: ["s1": id("Retrospective")]), "Team status sync", .title("Weekly sync"),
       "memory for another series is ignored")
expect(pickName("Weekly sync", others: 8), "Team status sync", .title("Weekly sync"), "Weekly sync with 8 others is Team status sync")
check(pickName("Weekly sync", others: 2).0 != "Team status sync", rule: "Weekly sync with 2 others is not Team status sync (minOthers 3)",
      meaning: "the participant range is respected", saw: "\(pickName("Weekly sync", others: 2))")
expect(pickName("Weekly sync", others: nil), "Team status sync", .title("Weekly sync"), "unknown participant count never excludes a title match")
expect(pickName("1:1 Aik / Ilya"), "1-1", .title("1:1 Aik / Ilya"), "1:1 in the title picks 1-1")
expect(pickName("Собеседование: ML lead"), "Interview", .title("Собеседование: ML lead"), "a Russian title word matches")
expect(pickName("INTERVIEW with Anna"), "Interview", .title("INTERVIEW with Anna"), "title words match case-insensitively")
expect(pickName("Customer interview: onboarding"), "Customer / user interview", .title("Customer interview: onboarding"),
       "the longest matched word wins (Customer interview over interview)")
check(pickName("async review").0 != "Team status sync", rule: "sync does not match inside async",
      meaning: "a word needs a boundary on its left", saw: "\(pickName("async review"))")
expect(pickName("Еженедельный синк"), "Team status sync", .title("Еженедельный синк"), "a stem matches the longer word (еженедел in еженедельный)")
expect(pickName("Team-sync"), "Team status sync", .title("Team-sync"), "punctuation counts as a left boundary")
expect(pickName(nil, others: 1), "1-1", .oneToOne, "no title and one other person is a 1-1")
expect(pickName("Lunch", others: 1), "1-1", .oneToOne, "an unmatched title with one other person is a 1-1")
expect(pickName(nil, others: nil), "General", .fallback, "no title and unknown count is General")
expect(pickName("Lunch", others: 4), "General", .fallback, "nothing matches is General")
// tie: both match with equal length, earlier template wins
let a = MeetingTemplate(id: UUID(), name: "A", emoji: "", titleWords: ["plan"], minOthers: nil, maxOthers: nil, sinceLastTime: false, blocks: [], shipped: false, edited: false)
var b = a; b.id = UUID(); b.name = "B"
expect(pickName("plan", templates: [MeetingTemplate.general, a, b]), "A", .title("plan"), "equal-length matches go to templates order")
expect(pickName("plan", templates: [MeetingTemplate.general, b, a]), "B", .title("plan"), "equal-length matches go to templates order (reversed)")

return failures
}

/// The notes pipeline's prompts, filled the way `aiFormat` and `LongMeetingNotes` fill them.
func runTemplatePipelineChecks() -> Int {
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

// The shipped meetingNotes prompt as it was before templates, placeholders for the
// speaker and note rules left in.
let before = """
    You turn raw meeting transcripts into polished meeting notes. The input is an \
    automatically merged transcript of two audio tracks. {{speakerRules}}{{noteRules}} Timestamps mark \
    30-second chunks, so adjacent lines from the same speaker often belong together and \
    speech recognition errors are common — fix obvious mis-transcriptions from context.

    Language rules:
    - The meeting may be in any language and may switch languages; write the notes and \
    cleaned transcript in the language that dominates the conversation. Never translate \
    the content into another language.
    - Speakers often mix in English technology and crypto terms (GitHub, deploy, staking, \
    jetton, seed phrase, mainnet…). Keep those terms in English exactly as spoken — do not \
    translate or transliterate them — and fix ones the recognizer mangled or transliterated \
    phonetically (e.g. "гит хаб" → "GitHub", "стейкинг" → "staking" when clearly the English \
    term was meant as a term of art).

    Produce a Markdown document with exactly these sections:
    # Meeting notes — <infer a short title>
    ## Summary            (3-6 sentences)
    ## Key points         (bulleted)
    ## Action items       (bulleted, with owner "You"/"Them" when clear; write "None" if there are none)
    ## Transcript         (cleaned dialogue with "**Speaker:**" labels per the speaker rules above, \
    merge consecutive lines from one speaker, keep a [mm:ss] timestamp roughly every few minutes)

    Do not invent content that is not supported by the transcript.
    """
let general = MeetingTemplate.general
let notes = Prompts.shippedText(.meetingNotes)
let filledGeneral = notes.filling(Prompts.notesFill(template: general, previous: nil, includeTranscript: true))
check(filledGeneral == before,
      rule: "General with no previous meeting fills meetingNotes to exactly today's prompt",
      meaning: "existing users' notes must not change at all with General",
      saw: filledGeneral)
check(filledGeneral == notes.filling(Prompts.notesFill(template: general, previous: "  \n", includeTranscript: true)),
      rule: "an empty previous-meeting input is the same as none",
      meaning: "a blank block would add an empty PREVIOUS MEETING to the prompt",
      saw: "differs")
for line in ["## Summary            (3-6 sentences)", "## Key points         (bulleted)",
             "## Action items       (bulleted, with owner \"You\"/\"Them\" when clear; write \"None\" if there are none)",
             "## Transcript         (cleaned dialogue"] {
    check(filledGeneral.contains(line), rule: "filled General prompt keeps the line \(line)",
          meaning: "General is today's notes", saw: filledGeneral)
}
let set = MeetingTemplate.shippedSet
let interview = set.first { $0.name == "Interview" }!
let previousBlock = "PREVIOUS MEETING\nThese items and notes are from the previous meeting on 2026-12-01, not from this one.\n\nItems from the previous meeting:\n- Promise: send the deck (owner: Them)\n"
for t in set {
    for prev in [nil, previousBlock] {
        for full in [true, false] {
            let fill = Prompts.notesFill(template: t, previous: prev, includeTranscript: full)
            let filled = notes.filling(fill)
            check(!filled.contains("{{sections}}") && !filled.contains("{{previous}}") && !filled.contains("{{transcriptLine}}"),
                  rule: "\(t.name): no template placeholder reaches the model (previous \(prev != nil), transcript \(full))",
                  meaning: "a literal {{sections}} would leave the model without sections",
                  saw: filled)
            check(filled.contains(t.sections(withSinceLastTime: prev != nil)),
                  rule: "\(t.name): the prompt carries the template's sections (previous \(prev != nil))",
                  meaning: "the notes are built from the chosen template",
                  saw: filled)
            let system = Prompts.notesSystem(notes, template: t, previous: prev, includeTranscript: full,
                                             participants: ["Anna", "Boris"], myName: "Aik", hasNotes: true)
            let user = Prompts.notesUserInput(transcript: "[00:00] You: hi", previous: prev)
            check(!system.contains("not from this one") && !system.contains("{{"),
                  rule: "\(t.name): the previous meeting never goes into the system prompt, no placeholder left",
                  meaning: "earlier notes are model-written data, not instructions",
                  saw: system)
            check(user.contains("not from this one") == (prev != nil) && user.hasSuffix("[00:00] You: hi"),
                  rule: "\(t.name): the user message carries the PREVIOUS MEETING block exactly when given, transcript last",
                  meaning: "Since last time needs it, and without it must not be asked for",
                  saw: user)
            check(filled.contains("## Transcript") == full,
                  rule: "\(t.name): ## Transcript is asked for only when the transcript is rebuilt (\(full))",
                  meaning: "a notes-only rebuild keeps the transcript under them as it was",
                  saw: filled)
        }
    }
}
let notesOnly = notes.filling(["sections": general.sections(withSinceLastTime: false), "previous": "", "transcriptLine": "",
                                "speakerRules": "", "noteRules": ""])
check(!notesOnly.contains("## Transcript") && !notesOnly.contains("{{"),
      rule: "filled with an empty transcriptLine the prompt has no ## Transcript",
      meaning: "a rebuild of the notes alone must not ask for the transcript",
      saw: notesOnly)

let reduce = Prompts.shippedText(.meetingReduce)
let reduceInterview = reduce.filling(Prompts.reduceFill(template: interview, previous: nil)).filling(["speakerRules": ""])
for block in interview.blocks {
    check(reduceInterview.contains("## \(block.heading)"),
          rule: "the merge prompt for Interview asks for \(block.heading)",
          meaning: "a long meeting gets the same template as a short one",
          saw: reduceInterview)
}
check(!reduceInterview.contains("{{sections}}") && !reduceInterview.contains("{{"),
      rule: "the merge prompt has no placeholder left",
      meaning: "a literal {{sections}} would leave the model without sections",
      saw: reduceInterview)
check(reduceInterview.contains("no others") && !reduceInterview.contains("## Since last time"),
      rule: "the merge prompt keeps \"no others\" and has no Since last time without a previous meeting",
      meaning: "the merged notes have exactly the template's sections",
      saw: reduceInterview)
let reduceGeneral = reduce.filling(Prompts.reduceFill(template: general, previous: nil))
check(reduceGeneral.contains("## Action items       (bulleted, with owner when clear; write \"None\" if there are none)")
        && !reduceGeneral.contains("\"You\"/\"Them\""),
      rule: "the merge prompt keeps its own Action items wording, owner when clear",
      meaning: "General's long-meeting merge must ask for what it asked before templates",
      saw: reduceGeneral)
check(reduce.filling(Prompts.reduceFill(template: interview, previous: previousBlock)).contains("## Since last time"),
      rule: "the merge prompt asks for Since last time when there is a previous meeting",
      meaning: "long meetings get Since last time too",
      saw: "missing")
check(Prompts.reduceInput(parts: ["P1", "P2"], previous: previousBlock, instructions: "INSTR")
        == "P1\n\nP2\n\n" + previousBlock.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\nINSTR"
      && Prompts.reduceInput(parts: ["P1"], previous: nil, instructions: "INSTR") == "P1\n\nINSTR",
      rule: "the previous block sits between the parts and the merge instructions",
      meaning: "the instructions stay last, where the engine rereads them",
      saw: Prompts.reduceInput(parts: ["P1", "P2"], previous: previousBlock, instructions: "INSTR"))

// The single pass's rules as they were before templates (participants Anna, Boris; me Aik; typed notes).
let oldSpeakerRules = """
The two speaker labels mean: "You" is the user's microphone, "Them" is everything the \
computer played (all remote participants, mixed into one track).

Participants on this call: Anna, Boris.
Attribute speakers to these real names in the Transcript:
- Label the "You" track as Aik.
- Split the "Them" track among the other participants using conversational cues — \
self-introductions, people addressing each other by name (e.g. "Вань, расскажешь…" → the \
next "Them" speaker is Ваня), topic ownership, and turn-taking. Use "**Name:**" labels.
- When you genuinely cannot tell which participant is speaking, use "**Speaker:**" rather \
than guessing. Never invent names beyond the provided list.
In Action items, attribute owners to these names too.
"""
let oldNoteRules = """


Lines in the form "[mm:ss] 📝 NOTE: …" are notes the user typed by hand during the \
meeting — their own words, not recognized speech, so they are highly reliable. \
Reflect their content prominently in Summary, Key points and Action items, and keep \
each one in the Transcript at its place as a Markdown blockquote: \
"> 📝 **Note [mm:ss]:** …".
"""
let todaySystem = before.filling(["speakerRules": oldSpeakerRules, "noteRules": oldNoteRules])
let generalSystem = Prompts.notesSystem(notes, template: general, previous: nil, includeTranscript: true,
                                        participants: ["Anna", "Boris"], myName: "Aik", hasNotes: true)
check(generalSystem == todaySystem,
      rule: "General, no previous meeting, full rebuild: the whole system prompt is today's, rules included",
      meaning: "existing users' notes must not change at all with General",
      saw: generalSystem)
let bare = Prompts.notesSystem(notes, template: general, previous: nil, includeTranscript: true,
                               participants: [], myName: "", hasNotes: false)
check(bare == before.filling(["speakerRules": """
The two speaker labels mean: "You" is the user's microphone, "Them" is everything the \
computer played (all remote participants, mixed into one track).
""", "noteRules": ""]),
      rule: "General with no participants and no typed notes is today's prompt",
      meaning: "existing users' notes must not change at all with General", saw: bare)
check(Prompts.notesUserInput(transcript: "T", previous: nil) == "T",
      rule: "with no previous meeting the user message is the transcript alone",
      meaning: "General with no previous meeting sends what it sent before", saw: Prompts.notesUserInput(transcript: "T", previous: nil))
let interviewSystem = Prompts.notesSystem(notes, template: interview, previous: nil, includeTranscript: true,
                                          participants: ["Anna"], myName: "Aik", hasNotes: true)
check(interviewSystem.contains("Summary, the other sections and Action items") && !interviewSystem.contains("Key points"),
      rule: "the typed-notes rule names the template's sections, not Key points, outside General",
      meaning: "Interview has no Key points section to put typed notes in", saw: interviewSystem)
for t in [general, interview] {
    let notesOnly = Prompts.notesSystem(notes, template: t, previous: previousBlock, includeTranscript: false,
                                        participants: ["Anna", "Boris"], myName: "Aik", hasNotes: true)
    for phrase in ["## Transcript", "in the Transcript", "cleaned transcript", "**Speaker:**", "**Name:**", "blockquote"] {
        check(!notesOnly.contains(phrase),
              rule: "\(t.name): a notes-only rebuild has no transcript rule (\(phrase))",
              meaning: "the transcript under the notes is kept as it is; the model must not be invited to write one",
              saw: notesOnly)
    }
    check(notesOnly.contains("Anna, Boris") && notesOnly.contains("Aik") && notesOnly.contains(Prompts.noTranscriptLine),
          rule: "\(t.name): a notes-only rebuild still names the people and says to stop before a transcript",
          meaning: "owners of action items still come from the participant list", saw: notesOnly)
}

// Merging a long meeting with a previous meeting.
let reduceShipped = Prompts.shippedText(.meetingReduce)
check(reduceShipped.contains("done or moved if any part shows it done or moved")
      && reduceShipped.contains("not raised only if no part mentions it")
      && reduceShipped.contains("overrides keeping the later one"),
      rule: "the merge prompt says an item is done/moved if any part shows it, not raised only if no part mentions it",
      meaning: "a later group's \"not raised\" must not hide an earlier group's \"done\"", saw: reduceShipped)
let plainBudget = Prompts.mergeBudget(contextCharLimit: 38_000, previous: nil)
let prevTrimmed = previousBlock.trimmingCharacters(in: .whitespacesAndNewlines)
check(plainBudget == max(38_000 - 8_000, TranscriptChunker.chunkSize(contextCharLimit: 38_000)),
      rule: "with no previous meeting the merge budget is what it was",
      meaning: "long meetings without a previous one merge exactly as before", saw: "\(plainBudget)")
check(Prompts.mergeBudget(contextCharLimit: 38_000, previous: previousBlock) == plainBudget - prevTrimmed.count,
      rule: "the previous meeting's block comes out of the merge budget",
      meaning: "parts + previous block + instructions must fit a local model's context",
      saw: "\(Prompts.mergeBudget(contextCharLimit: 38_000, previous: previousBlock))")
let bigPrevious = String(repeating: "x", count: 9_000)
check(Prompts.mergeBudget(contextCharLimit: 38_000, previous: bigPrevious) == plainBudget - 9_000,
      rule: "a full-size previous block (6,000 notes + 15 items) is subtracted in full",
      meaning: "38,000 local context with ~9k of previous meeting must still leave room for the parts", saw: "\(Prompts.mergeBudget(contextCharLimit: 38_000, previous: bigPrevious))")
check(Prompts.mergeBudget(contextCharLimit: 8_000, previous: bigPrevious) == 4_000,
      rule: "the merge budget never drops below one small part",
      meaning: "grouping needs room for at least one part's notes", saw: "\(Prompts.mergeBudget(contextCharLimit: 8_000, previous: bigPrevious))")

// A meeting that fits a local model alone but not beside the previous meeting goes to parts, not cut.
do {
    let context = 24_000, previousChars = 7_000, meeting = 17_500
    let single = TranscriptChunker.singlePassLimit(contextCharLimit: context, previousChars: previousChars)
    let oldDecision = TranscriptChunker.shouldChunk(isLocal: true, characters: meeting,
                                                    maxChars: TranscriptChunker.chunkSize(contextCharLimit: context))
    let newDecision = TranscriptChunker.shouldChunk(isLocal: true, characters: meeting,
                                                    maxChars: TranscriptChunker.chunkSize(contextCharLimit: single))
    check(single == 17_000 && meeting > single && !oldDecision && newDecision,
          rule: "the chunk decision uses the context left after the previous meeting's block",
          meaning: "otherwise the single pass silently drops the start of the meeting to make room",
          saw: "single \(single), without previous \(oldDecision), with previous \(newDecision)")
    check(TranscriptChunker.singlePassLimit(contextCharLimit: context, previousChars: 0) == context
          && TranscriptChunker.singlePassLimit(contextCharLimit: 8_000, previousChars: 9_000) == 4_000,
          rule: "with no previous meeting the single-pass limit is the context; it never drops below 4,000",
          meaning: "meetings without a previous one are decided exactly as before", saw: "")
}

// A user's own prompt without the new placeholders still works.
let custom = "My own notes prompt. {{speakerRules}}"
check(custom.filling(Prompts.notesFill(template: interview, previous: previousBlock, includeTranscript: false)) == custom,
      rule: "an override without the new placeholders is left as written",
      meaning: "people who edited Griasa Prompts.json keep their prompt",
      saw: custom.filling(Prompts.notesFill(template: interview, previous: previousBlock, includeTranscript: false)))

// The template marker.
let id = UUID()
for name in ["General", "Customer / user interview", "Еженедельный синк — команда"] {
    let line = TemplateMarker.line(id: id, name: name)
    check(line == "<!-- griasa-template: \(id.uuidString) \(name) -->",
          rule: "the marker line has the fixed shape", meaning: "older builds and people read it", saw: line)
    let parsed = TemplateMarker.parse(from: "# Meeting notes — X\n\n## Summary\nS\n\n" + line + "\n\n## Transcript\n\nT\n")
    check(parsed?.id == id && parsed?.name == name,
          rule: "the marker round-trips for \(name)", meaning: "a template change restores the chosen template",
          saw: "\(String(describing: parsed))")
}
check(TemplateMarker.parse(from: "# Meeting notes — X\n\n## Summary\nS\n\n## Transcript\n\nT\n") == nil,
      rule: "no marker parses to nil", meaning: "a file without it restores as General", saw: "not nil")
check(TemplateMarker.parse(from: "# Meeting notes — X\n\n## Summary\nS\n\n## Transcript\n\n" + TemplateMarker.line(id: id, name: "Interview") + "\n") == nil,
      rule: "a marker inside the transcript is ignored", meaning: "only the notes part says which template made them", saw: "parsed")
check(TemplateMarker.line(id: id, name: "a -->\nb").components(separatedBy: "-->").count == 2
      && !TemplateMarker.line(id: id, name: "a -->\nb").contains("\n"),
      rule: "a name cannot close the comment early or break the line",
      meaning: "the marker must stay one hidden line", saw: TemplateMarker.line(id: id, name: "a -->\nb"))

check(TemplateMarker.stamped("# N\n\n## Summary\nS\n<!-- griasa-template: not-a-uuid Fake -->\n<!--griasa-template: 123 -->\n\n## Transcript\n\nT\n", id: id, name: "General")
        == "# N\n\n## Summary\nS\n" + TemplateMarker.line(id: id, name: "General") + "\n\n## Transcript\n\nT\n",
      rule: "marker lines the model wrote are removed even without a valid id",
      meaning: "a stray marker-shaped line must not survive beside the real one",
      saw: TemplateMarker.stamped("# N\n\n## Summary\nS\n<!-- griasa-template: not-a-uuid Fake -->\n\n## Transcript\n\nT\n", id: id, name: "General"))
let other = UUID()
let modelOutput = "# Meeting notes — X\n\n## Summary\nS\n" + TemplateMarker.line(id: other, name: "Fake") + "\n\n## Action items\nNone\n\n## Transcript\n\n**You:** hi\n"
let stamped = TemplateMarker.stamped(modelOutput, id: id, name: "Interview")
check(stamped == "# Meeting notes — X\n\n## Summary\nS\n\n## Action items\nNone\n" + TemplateMarker.line(id: id, name: "Interview") + "\n\n## Transcript\n\n**You:** hi\n",
      rule: "the marker is the last line of the notes, any model-made marker removed, transcript untouched",
      meaning: "one marker, right before ## Transcript", saw: stamped)
check(TemplateMarker.stamped("# N\n\n## Summary\nS\n", id: id, name: "General") == "# N\n\n## Summary\nS\n" + TemplateMarker.line(id: id, name: "General") + "\n",
      rule: "without a transcript the marker ends the file", meaning: "the marker is the last line of the notes part; with no transcript section that is the end of the file", saw: TemplateMarker.stamped("# N\n\n## Summary\nS\n", id: id, name: "General"))
check(TemplateMarker.stamped(stamped, id: id, name: "Interview") == stamped,
      rule: "stamping twice gives one marker", meaning: "a rebuild must not stack markers", saw: TemplateMarker.stamped(stamped, id: id, name: "Interview"))
check(NotesSplice.replacingNotes(in: stamped, with: TemplateMarker.stamped("# Y\n\n## Summary\nZ\n", id: other, name: "1-1"))
        == "# Y\n\n## Summary\nZ\n" + TemplateMarker.line(id: other, name: "1-1") + "\n\n## Transcript\n\n**You:** hi\n",
      rule: "a notes-only rebuild keeps the transcript and carries the new marker",
      meaning: "a template change replaces only the notes", saw: "differs")
let summaryLines = stamped.components(separatedBy: "\n")
check(summaryLines.first == "# Meeting notes — X" && TemplateMarker.parse(from: stamped)?.name == "Interview",
      rule: "the title line is unaffected by the marker", meaning: "History titles come from the first # line", saw: stamped)

return failures
}
