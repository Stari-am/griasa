import Foundation

// Checks for choosing the previous meeting and building the input of the
// "Since last time" section. No link is better than a wrong one, so most of
// these are about the cases that must find nothing.

/// Returns the number of failed checks, so the entry point decides the exit code.
func runSinceLastTimeChecks() -> Int {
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

let now = Date(timeIntervalSince1970: 1_800_000_000)
func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
func ref(_ days: Double, series: String? = nil, people: Set<String> = [], notes: String = "n") -> PastMeetingRef {
    PastMeetingRef(id: UUID(), date: ago(days), seriesKey: series, people: people, notes: notes)
}

// Series
let oldSeries = ref(200, series: "s|weekly", people: ["x"])
let newerSamePeople = ref(3, series: nil, people: ["a", "b"])
let pick1 = SinceLastTime.previous(before: now, seriesKey: "s|weekly", people: ["a", "b"],
                                   among: [newerSamePeople, oldSeries])
check(pick1?.id == oldSeries.id, rule: "the same calendar series wins whatever its age",
      meaning: "A weekly meeting skipped for months is still the same meeting", saw: "\(String(describing: pick1))")

let s1 = ref(20, series: "s|weekly"), s2 = ref(10, series: "s|weekly")
check(SinceLastTime.previous(before: now, seriesKey: "s|weekly", people: [], among: [s1, s2])?.id == s2.id,
      rule: "of several in the series the newest is the previous one",
      meaning: "Last week, not last month", saw: "wrong pick")

check(SinceLastTime.previous(before: now, seriesKey: "s|other", people: [], among: [oldSeries]) == nil,
      rule: "a different series never matches", meaning: "Unrelated meetings must not be linked", saw: "matched")

// People
let p1 = ref(30, people: ["a", "b"]), p2 = ref(5, people: ["a", "b"])
check(SinceLastTime.previous(before: now, seriesKey: nil, people: ["a", "b"], among: [p1, p2])?.id == p2.id,
      rule: "without a series the newest meeting with exactly the same people is picked",
      meaning: "Same room, same topic", saw: "wrong pick")
check(SinceLastTime.previous(before: now, seriesKey: nil, people: ["a", "b", "c"], among: [p2]) == nil,
      rule: "one extra person means no match", meaning: "A different group is a different meeting", saw: "matched")
check(SinceLastTime.previous(before: now, seriesKey: nil, people: ["a"], among: [p2]) == nil,
      rule: "one missing person means no match", meaning: "A different group is a different meeting", saw: "matched")
check(SinceLastTime.previous(before: now, seriesKey: nil, people: ["a", "b"], among: [ref(61, people: ["a", "b"])]) == nil,
      rule: "61 days old is outside the window", meaning: "Stale context reports invented progress", saw: "matched")
check(SinceLastTime.previous(before: now, seriesKey: nil, people: ["a", "b"], among: [ref(59, people: ["a", "b"])]) != nil,
      rule: "59 days old is inside the window", meaning: "The window is 60 days", saw: "no match")
check(SinceLastTime.previous(before: now, seriesKey: nil, people: [], among: [ref(2, people: [])]) == nil,
      rule: "no people and no series never guesses", meaning: "An empty set matches every solo recording", saw: "matched")

// Time and identity
let future = ref(-1, people: ["a", "b"])
check(SinceLastTime.previous(before: now, seriesKey: nil, people: ["a", "b"], among: [future]) == nil,
      rule: "only meetings strictly before the date count", meaning: "A later meeting is not 'last time'", saw: "matched")
let same = PastMeetingRef(id: UUID(), date: now, seriesKey: nil, people: ["a", "b"], notes: "n")
check(SinceLastTime.previous(before: now, seriesKey: nil, people: ["a", "b"], among: [same]) == nil,
      rule: "a meeting at the same instant is not before it", meaning: "The meeting must not be its own previous", saw: "matched")
let selfRef = ref(1, series: "s|weekly")
check(SinceLastTime.previous(before: now, seriesKey: "s|weekly", people: [], among: [selfRef], excluding: selfRef.id) == nil,
      rule: "the meeting itself never matches", meaning: "Notes cannot be compared with themselves", saw: "matched")

// people() and seriesKey()
check(SinceLastTime.people(["Aik", "Ilya Shvetsov"], myName: "Aik") == ["ilya shvetsov"],
      rule: "people drops the user and lowercases", meaning: "Sets compare equal across spellings", saw: "\(SinceLastTime.people(["Aik", "Ilya Shvetsov"], myName: "Aik"))")
check(SinceLastTime.people(["Aik Sargsian", " Ilya "], myName: "Aik") == ["ilya"],
      rule: "the user written in full is dropped too", meaning: "The calendar says Aik Sargsian, the settings say Aik", saw: "\(SinceLastTime.people(["Aik Sargsian", " Ilya "], myName: "Aik"))")
check(SinceLastTime.seriesKey(seriesID: nil, title: "Weekly") == nil && SinceLastTime.seriesKey(seriesID: "", title: "W") == nil,
      rule: "a non-recurring event has no series key", meaning: "Never link by title alone", saw: "key")
check(SinceLastTime.seriesKey(seriesID: "abc", title: "Weekly Sync") == "abc|weekly sync",
      rule: "series key is id plus lowercased title", meaning: "Renamed occurrences of one series are separate", saw: "\(String(describing: SinceLastTime.seriesKey(seriesID: "abc", title: "Weekly Sync")))")

// input
let prev = ref(7, notes: String(repeating: "x", count: 7_000))
let pr = Commitment(text: "Send the deck", owner: "Ilya", isMine: false, sourceTitle: "Weekly", sourceQuote: "I will send the deck")
let out1 = SinceLastTime.input(previous: prev, openPromises: [pr], decisions: [])
check(out1?.hasPrefix("PREVIOUS MEETING") == true && out1?.contains("I will send the deck") == true && out1?.contains("Send the deck") == true,
      rule: "input starts with PREVIOUS MEETING and carries each promise's text and quote",
      meaning: "The model must see what was promised and in whose words", saw: "\(String(describing: out1?.prefix(200)))")
let xs = out1?.filter { $0 == "x" }.count ?? 0
check(xs == 6_000, rule: "previous notes are cut to 6,000 characters", meaning: "Bounded request size", saw: "\(xs) x characters")

let many = (0..<10).map { Commitment(text: "P\($0)", owner: "O", isMine: false, sourceTitle: "W") }
let decs = (0..<10).map { Decision(text: "D\($0)", sourceTitle: "W") }
let out2 = SinceLastTime.input(previous: ref(7, notes: ""), openPromises: many, decisions: decs) ?? ""
let listed = out2.components(separatedBy: "\n").filter { $0.hasPrefix("- ") }
check(listed.count == 15 && out2.contains("P9") && !out2.contains("D5") && out2.contains("D4"),
      rule: "at most 15 items, promises first", meaning: "Bounded request size, promises matter most", saw: "\(listed.count) listed")
check(SinceLastTime.input(previous: ref(7, notes: ""), openPromises: [], decisions: []) == nil,
      rule: "nothing usable gives nil", meaning: "No empty section", saw: "non-nil")
check(out2.contains("previous meeting on"), rule: "the block says it is from the previous meeting and its date",
      meaning: "The model must not read old items as today's", saw: "\(out2.prefix(120))")

// Series given but empty: fall back to the people rule
check(SinceLastTime.previous(before: now, seriesKey: "s|new", people: ["a", "b"], among: [p1, p2])?.id == p2.id,
      rule: "a series with no earlier meeting falls back to the same people",
      meaning: "The first recorded occurrence still has a previous meeting", saw: "no match")
check(SinceLastTime.previous(before: now, seriesKey: "s|new", people: ["z"], among: [p1, p2]) == nil,
      rule: "a series with no earlier meeting and no people match finds nothing",
      meaning: "No link is better than a wrong one", saw: "matched")

let multi = Commitment(text: "Send\nthe deck", owner: "Ilya", isMine: false, sourceTitle: "W", sourceQuote: "I will\n\nsend it")
let out3 = SinceLastTime.input(previous: ref(7, notes: ""), openPromises: [multi],
                               decisions: [Decision(text: "Ship\nFriday", quote: "ok\nship", sourceTitle: "W")]) ?? ""
check(out3.components(separatedBy: "\n").filter { $0.hasPrefix("- ") }.count == 2 && out3.contains("Send the deck") && out3.contains("I will send it"),
      rule: "newlines inside an item are collapsed so each item is one line",
      meaning: "A multi-line quote must not break the list", saw: "\(out3)")

// The calendar window an old meeting is looked up in.
let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd HH.mm.ss"
let startAt = fmt.date(from: "2026-12-01 10.00.00")!
let w1 = SinceLastTime.recordingWindow(folderName: "2026-12-01 10.00.00", audioEnd: startAt.addingTimeInterval(3_000), rawEnd: startAt.addingTimeInterval(9 * 86_400))
check(w1 == startAt...startAt.addingTimeInterval(3_000),
      rule: "the window ends when the audio stopped, whatever was written later",
      meaning: "notes rewritten days later must not stretch the window over other events", saw: "\(String(describing: w1))")
let w2 = SinceLastTime.recordingWindow(folderName: "2026-12-01 10.00.00", audioEnd: nil, rawEnd: startAt.addingTimeInterval(5 * 86_400))
check(w2 == startAt...startAt.addingTimeInterval(4 * 3_600),
      rule: "the window is at most four hours", meaning: "a raw transcript written days later must not pick a wrong event", saw: "\(String(describing: w2))")
let w3 = SinceLastTime.recordingWindow(folderName: "2026-12-01 10.00.00", audioEnd: nil, rawEnd: startAt.addingTimeInterval(-60))
check(w3 == startAt...startAt && SinceLastTime.recordingWindow(folderName: "Imported notes", audioEnd: nil, rawEnd: nil) == nil,
      rule: "an end before the start is the start; a folder not named by the recorder has no window",
      meaning: "never an invalid range, never a guess", saw: "\(String(describing: w3))")

return failures
}
