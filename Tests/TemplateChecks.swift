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
