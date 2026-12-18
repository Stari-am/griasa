import Foundation

/// Rebuilding the notes of a finished meeting while the transcript under them stays exactly as it was.
enum NotesSplice {
    /// Everything before the first real `## Transcript` heading line (the template
    /// marker comment included), with trailing blank lines trimmed to one newline.
    static func notesPart(of markdown: String) -> String {
        let head = headingRange(in: markdown).map { String(markdown[..<$0.lowerBound]) } ?? markdown
        return trimmed(head)
    }

    /// New notes (any transcript in them dropped) + the old transcript section, unchanged.
    static func replacingNotes(in old: String, with newNotes: String) -> String {
        let notes = notesPart(of: newNotes)
        guard let heading = headingRange(in: old) else { return notes }
        return notes + "\n" + String(old[heading.lowerBound...])
    }

    /// The markdown without the `## <heading>` section: from that heading line up to
    /// the next `## ` heading line (or the end). Only a heading at the start of a line
    /// counts; text without the section comes back unchanged.
    static func withoutSection(_ heading: String, in markdown: String) -> String {
        let target = "## " + heading
        var kept: [String] = []
        var skipping = false
        var removed = false
        for line in markdown.components(separatedBy: "\n") {
            if line.hasPrefix("## ") {
                skipping = line.trimmingCharacters(in: .whitespaces) == target
                if skipping { removed = true }
            }
            if !skipping { kept.append(line) }
        }
        return removed ? kept.joined(separator: "\n") : markdown
    }

    /// The first line of the file written when no notes could be made (no provider, or the call failed).
    static let rawFallbackHeading = "# Meeting transcript (raw)"

    /// Whether this file is that raw fallback rather than real notes; there is nothing in it worth keeping as a previous version.
    static func isRawFallback(_ markdown: String) -> Bool {
        let firstLine = markdown.drop { $0.isWhitespace }.prefix { $0 != "\n" }
        return firstLine.trimmingCharacters(in: .whitespaces) == rawFallbackHeading
    }

    /// `meeting-transcript.previous.md` next to the notes file.
    static func previousVersionURL(besideNotes url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("meeting-transcript.previous.md")
    }

    private static func headingRange(in text: String) -> Range<String.Index>? {
        text.range(of: TranscriptAssembler.transcriptHeadingPattern, options: .regularExpression)
    }

    private static func trimmed(_ text: String) -> String {
        var end = text.endIndex
        while end > text.startIndex, text[text.index(before: end)].isWhitespace { end = text.index(before: end) }
        return String(text[..<end]) + "\n"
    }
}

/// The hidden last line of the notes part naming the template that made them:
/// `<!-- griasa-template: <uuid> <name> -->`. A file without one restores as General.
enum TemplateMarker {
    static func line(id: UUID, name: String) -> String {
        var clean = name.components(separatedBy: .newlines).joined(separator: " ")
        while clean.contains("-->") { clean = clean.replacingOccurrences(of: "-->", with: "->") }
        return "<!-- griasa-template: \(id.uuidString) \(clean.trimmingCharacters(in: .whitespaces)) -->"
    }

    /// The last marker in the notes part; one inside the transcript is ignored.
    static func parse(from markdown: String) -> (id: UUID, name: String)? {
        var found: (id: UUID, name: String)?
        for raw in NotesSplice.notesPart(of: markdown).components(separatedBy: "\n") {
            if let hit = match(raw) { found = hit }
        }
        return found
    }

    /// The markdown with any marker in its notes part removed and this one written
    /// as the notes' last line, right before `## Transcript` (or at the end).
    static func stamped(_ markdown: String, id: UUID, name: String) -> String {
        let notes = stripped(NotesSplice.notesPart(of: markdown))
        let marked = NotesSplice.notesPart(of: notes) + line(id: id, name: name) + "\n"
        return NotesSplice.replacingNotes(in: markdown, with: marked)
    }

    /// The text with every marker-shaped line removed.
    static func stripped(_ text: String) -> String {
        text.components(separatedBy: "\n").filter { !looksLikeMarker($0) }.joined(separator: "\n")
    }

    /// Any marker-shaped line, valid id or not: the model may copy or invent one.
    private static func looksLikeMarker(_ line: String) -> Bool {
        line.range(of: #"^\s*<!--\s*griasa-template:.*-->\s*$"#, options: .regularExpression) != nil
    }

    private static let pattern = #"^\s*<!-- griasa-template: ([0-9A-Fa-f-]{36})(?: (.*?))? -->\s*$"#

    private static func match(_ line: String) -> (id: UUID, name: String)? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let idRange = Range(m.range(at: 1), in: line),
              let id = UUID(uuidString: String(line[idRange])) else { return nil }
        let name = Range(m.range(at: 2), in: line).map { String(line[$0]) } ?? ""
        return (id, name)
    }
}
