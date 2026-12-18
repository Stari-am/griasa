import Foundation

/// Post-recording pipeline: transcribe both tracks on-device, interleave them
/// by timestamp into a "You"/"Them" dialogue, then have the configured AI
/// provider turn that raw dialogue into a clean meeting transcript with a
/// summary and action items. Speech-to-text always happens locally; only the
/// resulting text is sent to the provider.
enum MeetingTranscriber {
    /// Returns the URL of the finished transcript markdown, or nil if there
    /// was nothing to transcribe.
    static func process(folder: URL, localeIdentifiers: [String], vocabulary: [String],
                        participants: [String] = [], myName: String = "",
                        notes: [LiveNote] = [], template: MeetingTemplate = .general,
                        previous: String? = nil) async -> URL? {
        let micURL = folder.appendingPathComponent("microphone.caf")
        let systemURL = folder.appendingPathComponent("system-audio.caf")

        let mic: [TranscriptSegment]
        let system: [TranscriptSegment]
        if WhisperTranscriber.isAvailable {
            // Whisper detects the language itself and is far more accurate than
            // the Apple recognizer. Run the tracks sequentially — each process
            // loads the full model into memory.
            mic = await WhisperTranscriber.transcribeSegments(audio: micURL, vocabulary: vocabulary,
                                                                meeting: true)
            system = await WhisperTranscriber.transcribeSegments(audio: systemURL, vocabulary: vocabulary,
                                                                meeting: true)
        } else {
            async let micTask = FileTranscriber.transcribeSegments(
                audio: micURL, localeIdentifiers: localeIdentifiers, vocabulary: vocabulary)
            async let systemTask = FileTranscriber.transcribeSegments(
                audio: systemURL, localeIdentifiers: localeIdentifiers, vocabulary: vocabulary)
            mic = await micTask
            system = await systemTask
        }
        guard !mic.isEmpty || !system.isEmpty else { return nil }

        // Interleave both tracks chronologically.
        let merged = (mic.map { (speaker: "You", segment: $0) } +
                      system.map { (speaker: "Them", segment: $0) })
            .sorted { $0.segment.start < $1.segment.start }

        // Weave the user's typed notes into the dialogue at their timecodes.
        let rawLines = (merged.map { entry in
            (time: entry.segment.start,
             line: "[\(timestamp(entry.segment.start))] \(entry.speaker): \(entry.segment.text)")
        } + notes.map { note in
            (time: note.time, line: "[\(timestamp(note.time))] 📝 NOTE: \(note.text)")
        })
        .sorted { $0.time < $1.time }
        .map(\.line)
        let raw = rawLines.joined(separator: "\n")
        try? raw.write(to: folder.appendingPathComponent("transcript-raw.txt"),
                       atomically: true, encoding: .utf8)

        let output = folder.appendingPathComponent("meeting-transcript.md")
        if AIFormatter.isConfigured {
            do {
                let formatted = try await aiFormat(raw: raw, participants: participants,
                                                   myName: myName, hasNotes: !notes.isEmpty,
                                                   actionsFile: LongMeetingNotes.actionsFile(besideNotes: output),
                                                   template: template, previous: previous)
                try TemplateMarker.stamped(formatted, id: template.id, name: template.name)
                    .write(to: output, atomically: true, encoding: .utf8)
                return output
            } catch {
                NSLog("Griasa: transcript formatting failed: %@", error.localizedDescription)
            }
        }

        // No provider (or the call failed): still deliver the raw merged transcript.
        let fallback = "# Meeting transcript (raw)\n\n_Configure an AI provider in Griasa Settings to get a cleaned-up transcript with summary and action items._\n\n```\n\(raw)\n```\n"
        // The marker keeps the chosen template for when the notes are made later.
        try? TemplateMarker.stamped(fallback, id: template.id, name: template.name)
            .write(to: output, atomically: true, encoding: .utf8)
        return output
    }

    /// Re-runs the AI summary for a meeting whose transcript is already on
    /// disk — used when the first attempt had no provider (or the call failed)
    /// and left only the raw fallback. Reads the saved raw dialogue next to the
    /// transcript file, rewrites the markdown in place, and returns it. Throws
    /// if the raw file is gone or the provider errors.
    ///
    /// The file as it was is kept as `meeting-transcript.previous.md` (one level)
    /// before the new one is written. With `keepTranscript` only the notes above
    /// `## Transcript` are rebuilt and the transcript stays exactly as it was; a
    /// file with no transcript section is rebuilt whole.
    static func reformat(transcriptFile: URL, participants: [String],
                         myName: String, allowCloudFallback: Bool = true,
                         requireLocal: Bool = false, meetingDate: Date = Date(),
                         template: MeetingTemplate = .general, previous: String? = nil,
                         keepTranscript: Bool = false) async throws -> String {
        let rawURL = transcriptFile.deletingLastPathComponent()
            .appendingPathComponent("transcript-raw.txt")
        guard let raw = try? String(contentsOf: rawURL, encoding: .utf8),
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "Griasa", code: 11, userInfo: [
                NSLocalizedDescriptionKey: "The raw transcript for this meeting isn't on disk anymore, so it can't be re-summarized."
            ])
        }
        let current = try? String(contentsOf: transcriptFile, encoding: .utf8)
        let spliced = keepTranscript && current.map {
            $0.range(of: TranscriptAssembler.transcriptHeadingPattern, options: .regularExpression) != nil
        } == true
        let formatted = try await aiFormat(raw: raw, participants: participants,
                                           myName: myName, hasNotes: raw.contains("📝 NOTE:"),
                                           allowCloudFallback: allowCloudFallback,
                                           requireLocal: requireLocal,
                                           actionsFile: LongMeetingNotes.actionsFile(besideNotes: transcriptFile),
                                           meetingDate: meetingDate, template: template, previous: previous,
                                           includeTranscript: !spliced)
        let body = spliced ? NotesSplice.replacingNotes(in: current!, with: formatted) : formatted
        let output = TemplateMarker.stamped(body, id: template.id, name: template.name)
        // Kept only once the new notes are in hand, so a failed rebuild leaves the last backup alone.
        if let current {
            try current.write(to: NotesSplice.previousVersionURL(besideNotes: transcriptFile),
                              atomically: true, encoding: .utf8)
        }
        try output.write(to: transcriptFile, atomically: true, encoding: .utf8)
        return output
    }

    /// The raw dialogue saved beside a meeting's notes file, if it is still there.
    static func rawTranscript(besideNotes path: String) -> String? {
        let url = URL(fileURLWithPath: path).deletingLastPathComponent()
            .appendingPathComponent("transcript-raw.txt")
        guard let raw = try? String(contentsOf: url, encoding: .utf8),
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return raw
    }

    /// Extracts the "# Meeting notes — Title" line for history labeling.
    static func title(fromMarkdown text: String) -> String {
        for line in text.split(separator: "\n") {
            if line.hasPrefix("# ") {
                return line.dropFirst(2)
                    .replacingOccurrences(of: "Meeting notes — ", with: "")
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        return "Meeting"
    }

    /// How the notes are produced. `automatic` is what the app does; the
    /// others force a path so the evaluation probe can compare them.
    enum NotesMode { case automatic, singlePass, chunked }

    static func aiFormat(raw: String, participants: [String], myName: String,
                         hasNotes: Bool, allowCloudFallback: Bool = true,
                         requireLocal: Bool = false, config configOverride: LLMConfig? = nil,
                         mode: NotesMode = .automatic, actionsFile: URL? = nil,
                         meetingDate: Date = Date(), timeout: TimeInterval = 300,
                         template: MeetingTemplate = .general, previous: String? = nil,
                         includeTranscript: Bool = true) async throws -> String {
        // The promises of a previous summary of this meeting are not these notes'.
        if let actionsFile { try? FileManager.default.removeItem(at: actionsFile) }
        let config = configOverride ?? LLMConfig.current()
        // A long meeting on a local model is read in parts rather than cut: the
        // single pass kept only the end and lost the agenda and the early decisions.
        let inParts = mode == .chunked
            || (mode == .automatic && TranscriptChunker.shouldChunk(
                    isLocal: config.runsOnThisMac, characters: raw.count,
                    maxChars: TranscriptChunker.chunkSize(contextCharLimit: config.contextCharLimit)))
        if inParts {
            do {
                let output = try await LongMeetingNotes.make(
                    raw: raw, participants: participants, myName: myName, hasNotes: hasNotes,
                    allowCloudFallback: allowCloudFallback, requireLocal: requireLocal,
                    config: configOverride, meetingDate: meetingDate, timeout: timeout,
                    template: template, previous: previous)
                if let actionsFile, let data = try? JSONEncoder().encode(output.actions) {
                    try? data.write(to: actionsFile, options: .atomic)
                }
                return output.markdown
            } catch {
                // A summary is worth more than the better way of making it: fall
                // back to today's single pass, which keeps the end of the meeting.
                // Not when the catch-up is waiting for a model that is slow or
                // away — that meeting stays queued and is tried again whole.
                let kind = LocalFailure.kind(of: error)
                if error is CancellationError || mode == .chunked || kind == .slow
                    || (requireLocal && kind == .unreachable) { throw error }
                NSLog("Griasa: notes in parts failed (%@), using the single pass", error.localizedDescription)
            }
        }

        // Keep the request under the provider's context limit rather than
        // failing. Cloud models have 1M-token windows (~400k chars barely
        // dents them); a local model's budget is the one the meeting just
        // exceeded only when `singlePass` is forced.
        var transcript = raw
        let limit = config.contextCharLimit
        if transcript.count > limit {
            transcript = String(transcript.suffix(limit))
            transcript = "[…earlier part of the meeting truncated to fit the model's context…]\n" + transcript
        }

        var speakerRules = """
        The two speaker labels mean: "You" is the user's microphone, "Them" is everything the \
        computer played (all remote participants, mixed into one track).
        """
        if !participants.isEmpty {
            let mine = myName.isEmpty ? "the user" : myName
            speakerRules += """


            Participants on this call: \(participants.joined(separator: ", ")).
            Attribute speakers to these real names in the Transcript:
            - Label the "You" track as \(mine).
            - Split the "Them" track among the other participants using conversational cues — \
            self-introductions, people addressing each other by name (e.g. "Вань, расскажешь…" → the \
            next "Them" speaker is Ваня), topic ownership, and turn-taking. Use "**Name:**" labels.
            - When you genuinely cannot tell which participant is speaking, use "**Speaker:**" rather \
            than guessing. Never invent names beyond the provided list.
            In Action items, attribute owners to these names too.
            """
        }

        var noteRules = ""
        if hasNotes {
            noteRules = """


            Lines in the form "[mm:ss] 📝 NOTE: …" are notes the user typed by hand during the \
            meeting — their own words, not recognized speech, so they are highly reliable. \
            Reflect their content prominently in Summary, Key points and Action items, and keep \
            each one in the Transcript at its place as a Markdown blockquote: \
            "> 📝 **Note [mm:ss]:** …".
            """
        }

        let system = Prompts.text(.meetingNotes)
            .filling(["speakerRules": speakerRules, "noteRules": noteRules])
            .filling(Prompts.notesFill(template: template, previous: previous,
                                       includeTranscript: includeTranscript))

        return try await AIFormatter.complete(system: system, user: transcript,
                                              tier: .smart, maxTokens: 16000, timeout: timeout,
                                              // The one place a meeting asks about the cloud:
                                              // the parts never do.
                                              allowCloudFallback: allowCloudFallback,
                                              requireLocal: requireLocal, config: configOverride)
    }

    private static func timestamp(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
