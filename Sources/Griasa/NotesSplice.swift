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
