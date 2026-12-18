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

return failures
}
