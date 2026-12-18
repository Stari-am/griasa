import Foundation

/// A kind of meeting and the sections its notes get. The frame (title, Summary,
/// Action items, Transcript) is fixed; a template only chooses what goes between
/// Summary and Action items.
struct MeetingTemplate: Identifiable, Codable, Equatable {
    struct Block: Codable, Equatable {
        var heading: String
        var instruction: String
    }

    var id: UUID
    var name: String
    var emoji: String
    /// Matched against the calendar title, case-insensitive.
    var titleWords: [String]
    /// People on the call other than the user.
    var minOthers: Int?
    var maxOthers: Int?
    var sinceLastTime: Bool
    var blocks: [Block]
    var shipped: Bool
    var edited: Bool

    static let generalID = UUID(uuidString: "B818521D-F143-4621-9EE8-AA0B0A9D8088")!

    static let noInvention = "Do not invent content that is not supported by the transcript."

    static let summaryLine = "## Summary            (3-6 sentences)"
    static let sinceLastTimeLine = "## Since last time (for each item listed under PREVIOUS MEETING: done / moved / not raised, with the quote from this meeting for done and moved; omit this section if there is no PREVIOUS MEETING input)"
    static let actionItemsLine = "## Action items       (bulleted, with owner \"You\"/\"Them\" when clear; write \"None\" if there are none)"
    /// The merge of a long meeting's parts keeps its own wording: the owners there are already names.
    static let reduceActionItemsLine = "## Action items       (bulleted, with owner when clear; write \"None\" if there are none)"

    /// General's one block keeps today's wording in the prompt, so its notes stay what they were.
    private static let generalKeyPointsInstruction = "Bulleted, in the order they came up. \(noInvention)"
    private static let legacyKeyPointsLine = "## Key points         (bulleted)"

    /// The section lines put into the notes prompt, from `## Summary` to `## Action items`.
    func sections(withSinceLastTime: Bool, actionItems: String = MeetingTemplate.actionItemsLine) -> String {
        var lines = [Self.summaryLine]
        if withSinceLastTime { lines.append(Self.sinceLastTimeLine) }
        // A section whose heading was cleared in the editor is left out; with none left, General's.
        var used = blocks.filter { !$0.heading.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if used.isEmpty { used = Self.general.blocks }
        for block in used {
            // General must print today's exact prompt line, so its unedited Key points block maps to the legacy wording.
            if block.heading == "Key points", block.instruction == Self.generalKeyPointsInstruction {
                lines.append(Self.legacyKeyPointsLine)
            } else {
                lines.append("## \(block.heading)            (\(block.instruction))")
            }
        }
        lines.append(actionItems)
        return lines.joined(separator: "\n")
    }

    /// Headings the fixed frame owns; a block cannot use one.
    static let frameHeadings = ["Summary", "Since last time", "Action items", "Transcript"]

    static func isFrameHeading(_ heading: String) -> Bool {
        let h = heading.trimmingCharacters(in: .whitespacesAndNewlines)
        return frameHeadings.contains { $0.caseInsensitiveCompare(h) == .orderedSame }
    }

    /// The library as it should be after loading `stored`: shipped templates in shipped order
    /// (the user's copy when edited, the current shipped version otherwise; new ones added),
    /// then custom ones in stored order. Ids are unique and General is always present.
    static func merged(stored: [MeetingTemplate], shipped: [MeetingTemplate]) -> [MeetingTemplate] {
        var seen = Set<UUID>()
        var result: [MeetingTemplate] = []
        // With duplicate ids in a damaged list, an edited copy wins over an unedited one.
        var best: [UUID: MeetingTemplate] = [:]
        for t in stored where best[t.id] == nil || (t.edited && best[t.id]?.edited == false) { best[t.id] = t }
        for s in shipped {
            guard seen.insert(s.id).inserted else { continue }
            if let mine = best[s.id], mine.edited {
                var kept = mine
                kept.shipped = true
                result.append(kept)
            } else {
                result.append(s)
            }
        }
        if !seen.contains(generalID) { result.insert(general, at: 0); seen.insert(generalID) }
        for t in stored where seen.insert(t.id).inserted {
            var custom = best[t.id] ?? t
            custom.shipped = false
            result.append(custom)
        }
        return result
    }

    static var general: MeetingTemplate { shippedSet[0] }

    private static func block(_ heading: String, _ text: String) -> Block {
        Block(heading: heading, instruction: "\(text) \(noInvention)")
    }

    private static func make(_ id: String, _ name: String, _ emoji: String, words: [String] = [],
                             min: Int? = nil, max: Int? = nil, blocks: [Block]) -> MeetingTemplate {
        MeetingTemplate(id: UUID(uuidString: id)!, name: name, emoji: emoji, titleWords: words,
                        minOthers: min, maxOthers: max, sinceLastTime: true, blocks: blocks,
                        shipped: true, edited: false)
    }

    static let shippedSet: [MeetingTemplate] = [
        make("B818521D-F143-4621-9EE8-AA0B0A9D8088", "General", "📝", blocks: [
            Block(heading: "Key points", instruction: generalKeyPointsInstruction),
        ]),
        make("2FA425D6-5617-44C2-89E7-64242D91770A", "1-1", "🤝",
             words: ["1:1", "1-1", "1 on 1", "one on one", "1х1", "один на один"], max: 1, blocks: [
            block("What's in the way", "What blocks the person, and the questions they asked. Keep their questions as questions."),
            block("Feedback both ways", "Feedback given by each side to the other, attributed to whoever said it."),
            block("Signals", "Only if said aloud: workload, burnout, thoughts of leaving. Leave the section out otherwise."),
            block("Agreements", "What the two of them agreed on, one line each."),
            block("Topics for next time", "Topics that were postponed or explicitly set aside for the next conversation."),
        ]),
        make("E7E370D3-7F64-448F-84C5-66A0AEDB9153", "Interview", "🎯",
             words: ["interview", "собес", "собеседование", "интервью"], blocks: [
            block("Role and context", "The role, the team and what the interviewers said they need."),
            block("Experience", "Facts about the candidate's work. Separate what the candidate did personally from what the team did."),
            block("Strengths", "Each strength with a short quote from the candidate that supports it."),
            block("Doubts and red flags", "Each doubt or red flag with a short quote that supports it."),
            block("How they think on unfamiliar problems", "How the candidate approached questions they did not know the answer to: what they asked, assumed and tried."),
            block("Assessment by criteria", "A short assessment per criterion, taking the criteria from the job or the interviewer's questions when they were stated."),
            block("Debrief after the candidate left", "What the interviewers said to each other after the candidate left. Keep it apart from the candidate's own words and never mix the two."),
            block("Verdict and next step", "The verdict if one was reached, and the agreed next step with its owner."),
        ]),
        make("6B4F05D5-0898-42F1-8936-17844FEC25E9", "Team status sync", "📊",
             words: ["sync", "синк", "weekly", "еженедел", "статус"], min: 3, blocks: [
            block("Status by area", "For each area discussed: status, blocker, date and owner, each on its own line, only the ones that were said."),
            block("Decisions", "Decisions made in the meeting, one line each."),
            block("Risks", "Risks raised, with who raised them and what was said about them."),
        ]),
        make("8D43F3B6-D5DA-40E9-ABC5-94F3B1F94186", "Introduction", "👋",
             words: ["intro", "introduction", "знакомство", "познакомиться"], blocks: [
            block("Who the person is", "The person's area, role and experience as they described it."),
            block("How they can help and what they need", "What the person offered and what they asked for."),
            block("How we agreed to work", "Agreements on communication, cadence and next contact."),
        ]),
        make("B0CA4633-F9C1-4123-A93A-75070082D2CC", "Goals / KPI review", "🎯",
             words: ["goals", "okr", "kpi", "цели", "метрики"], blocks: [
            block("Goals", "For each goal discussed: plan against actual, the points that were disputed, and the decision taken."),
        ]),
        make("451BB1CD-F447-40D2-89A6-5EF5039FDD9F", "Partner / vendor call", "🏢",
             words: ["partner", "vendor", "партнер", "партнёр", "вендор"], blocks: [
            block("What they offer", "What the other side offers, in their terms."),
            block("Terms and prices", "Prices, terms and conditions exactly as stated, with numbers."),
            block("Technical limits", "Technical limits and requirements the other side named."),
            block("Open questions", "Questions that were left unanswered, and who owes the answer."),
            block("Next step", "The agreed next step, its owner and date."),
        ]),
        make("508FF49B-30EF-4F72-B9F3-19C408801FB2", "Release readiness / daily", "🚀",
             words: ["release", "релиз", "daily", "дейли", "standup"], blocks: [
            block("What's in", "What is included in the release or was done since the last time."),
            block("Blockers", "What blocks the release or the work, with owners."),
            block("Go / no-go", "The go or no-go call and who makes it. Leave out if it was not discussed."),
        ]),
        make("9CE9EA09-44D0-42DE-A79A-9D4440910E74", "Sales call", "💼",
             words: ["demo", "sales", "discovery", "демо", "продаж"], blocks: [
            block("Pain", "The problems the prospect described, in their words."),
            block("Budget", "Anything said about budget or price, with numbers."),
            block("Decision maker and process", "Who decides, who else is involved and how the decision gets made."),
            block("Timeline", "Dates and deadlines the prospect named."),
            block("Objections", "Objections raised, each with the answer given, if any."),
            block("Next step", "The agreed next step, its owner and date."),
        ]),
        make("F5B9475C-8661-4765-96AA-255CAB425DAE", "Customer / user interview", "🎤",
             words: ["customer interview", "user interview", "user research", "кастдев", "custdev"], blocks: [
            block("Verbatim quotes", "The most telling quotes from the customer, word for word."),
            block("Observed behaviour", "What the customer actually does or did, as opposed to what they think."),
            block("Problems as the customer put them", "The problems in the customer's own framing, without interpretation or proposed solutions."),
            block("Surprises", "Anything that contradicted what the interviewers expected."),
        ]),
        make("23241049-943B-4E74-8965-40E27A2A5C56", "Retrospective", "🔁",
             words: ["retro", "ретро"], blocks: [
            block("What worked", "Things the team said went well."),
            block("What didn't", "Things the team said went badly or got in the way."),
            block("What we change", "Each change agreed, with who owns it."),
        ]),
        make("1A354943-8476-494E-A9CE-E12AE822F4B0", "Decision / design review", "🧭",
             words: ["design review", "decision", "architecture", "adr", "дизайн-ревью", "архитектур"], blocks: [
            block("Options", "The options that were on the table, one line each."),
            block("Arguments for and against", "For each option, the arguments for and against, attributed when clear."),
            block("Chosen and why", "The chosen option and the reasons given for it."),
            block("Rejected and why", "The rejected options and the reasons given."),
        ]),
        make("1CC4AC4B-61C5-498C-92AC-7D7F2ECFCEA0", "Investor / board", "📈",
             words: ["investor", "board", "инвестор", "совет директоров"], blocks: [
            block("Metrics shared", "Metrics presented, with the numbers and periods as stated."),
            block("Asks", "What each side asked of the other."),
            block("Concerns raised", "Concerns and objections raised, and by whom."),
            block("Follow-ups", "Follow-ups promised, with owner and date."),
        ]),
    ]
}

/// Chooses the template pre-selected for a meeting: series memory, title words,
/// one other person, then General.
enum TemplatePick {
    enum Reason: Equatable { case series, title(String), oneToOne, fallback }

    static let oneOnOneID = UUID(uuidString: "2FA425D6-5617-44C2-89E7-64242D91770A")!

    static func pick(eventTitle: String?, seriesKey: String?, others: Int?,
                     seriesMemory: [String: UUID], templates: [MeetingTemplate])
        -> (template: MeetingTemplate, reason: Reason) {
        if let key = seriesKey, let id = seriesMemory[key], let t = templates.first(where: { $0.id == id }) {
            return (t, .series)
        }
        if let title = eventTitle {
            var best: (template: MeetingTemplate, length: Int)?
            for t in templates where allows(t, others: others) {
                let longest = t.titleWords.filter { matches($0, in: title) }.map { $0.count }.max() ?? 0
                if longest > (best?.length ?? 0) { best = (t, longest) }
            }
            if let best { return (best.template, .title(title)) }
        }
        if others == 1, let t = templates.first(where: { $0.id == oneOnOneID }) {
            return (t, .oneToOne)
        }
        let general = templates.first { $0.id == MeetingTemplate.generalID } ?? MeetingTemplate.general
        return (general, .fallback)
    }

    private static func allows(_ t: MeetingTemplate, others: Int?) -> Bool {
        guard let n = others else { return true }
        if let lo = t.minOthers, n < lo { return false }
        if let hi = t.maxOthers, n > hi { return false }
        return true
    }

    /// Case-insensitive; the character before a match must not be a letter or digit.
    private static func matches(_ word: String, in title: String) -> Bool {
        guard !word.isEmpty else { return false }
        var from = title.startIndex
        while let r = title.range(of: word, options: .caseInsensitive, range: from..<title.endIndex) {
            if r.lowerBound == title.startIndex { return true }
            let before = title[title.index(before: r.lowerBound)]
            if !(before.isLetter || before.isNumber) { return true }
            from = title.index(after: r.lowerBound)
        }
        return false
    }
}

/// Tolerant decoding: a field missing from the stored library (written by an older or newer
/// build) takes a default instead of failing the whole list and wiping the user's templates.
extension MeetingTemplate {
    private enum CodingKeys: String, CodingKey {
        case id, name, emoji, titleWords, minOthers, maxOthers, sinceLastTime, blocks, shipped, edited
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? "📝"
        titleWords = try c.decodeIfPresent([String].self, forKey: .titleWords) ?? []
        minOthers = try c.decodeIfPresent(Int.self, forKey: .minOthers)
        maxOthers = try c.decodeIfPresent(Int.self, forKey: .maxOthers)
        sinceLastTime = try c.decodeIfPresent(Bool.self, forKey: .sinceLastTime) ?? true
        blocks = try c.decodeIfPresent([Block].self, forKey: .blocks) ?? []
        shipped = try c.decodeIfPresent(Bool.self, forKey: .shipped) ?? false
        // Unknown means kept as the user has it: an update must not overwrite it.
        edited = try c.decodeIfPresent(Bool.self, forKey: .edited) ?? true
    }
}

extension MeetingTemplate.Block {
    private enum CodingKeys: String, CodingKey { case heading, instruction }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        heading = try c.decodeIfPresent(String.self, forKey: .heading) ?? ""
        instruction = try c.decodeIfPresent(String.self, forKey: .instruction) ?? ""
    }
}
