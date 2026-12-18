import SwiftUI
import AppKit

enum WhisperSetupStatus: Equatable {
    case checking
    case installingEngine
    case downloadingModel(percent: Int)
    case ready
    case fallback(String)

    /// Line shown in the menu while setup is in flight or degraded; nil when ready.
    var menuText: String? {
        switch self {
        case .checking, .ready: return nil
        case .installingEngine: return "Setting up Whisper speech engine…"
        case .downloadingModel(let percent): return "Downloading speech model… \(percent)%"
        case .fallback(let reason): return "Whisper unavailable — using Apple recognizer. \(reason)"
        }
    }
}

enum DictationStatus: Equatable {
    case idle
    case listening
    case processing

    var label: String {
        switch self {
        case .idle: return "Idle"
        case .listening: return "Listening…"
        case .processing: return "Formatting…"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var dictationStatus: DictationStatus = .idle
    @Published var isRecording = false
    @Published var recordingStartedAt: Date?
    @Published var isProcessingRecording = false
    @Published var lastMeetingTranscript: URL?
    @Published var lastTranscript: String = ""
    @Published var lastError: String?
    @Published var whisperSetup: WhisperSetupStatus = .checking

    // MARK: - Settings (persisted)
    @AppStorage("hotkey") var hotkeyRaw: String = HotkeyMonitor.Key.rightOption.rawValue
    @AppStorage("aiFormattingEnabled") var aiFormattingEnabled: Bool = true
    @AppStorage("autoRecordOnLaunch") var autoRecordOnLaunch: Bool = false
    @AppStorage("transcribeRecordings") var transcribeRecordings: Bool = true
    @AppStorage("openTranscriptWhenReady") var openTranscriptWhenReady: Bool = true
    @AppStorage("askParticipants") var askParticipants: Bool = true
    @AppStorage("liveNotesEnabled") var liveNotesEnabled: Bool = false
    @AppStorage("dictationLocales") var dictationLocales: String = AppState.defaultDictationLocales
    @AppStorage("customVocabulary") var customVocabulary: String = ""
    @AppStorage("useWhisperForDictation") var useWhisperForDictation: Bool = true
    @AppStorage("liveTyping") var liveTyping: Bool = true

    /// A recording nobody is speaking into gets a question, then stops itself.
    /// Defaults on, because the failure it prevents is not subtle: one session
    /// ran all night and filled the disk before macOS complained.
    @AppStorage("silenceWatchEnabled") var silenceWatchEnabled: Bool = true
    @AppStorage("silenceWatchMinutes") var silenceWatchMinutes: Int = 5
    @AppStorage("silenceReplyMinutes") var silenceReplyMinutes: Int = 2

    /// Lets an AI assistant already running on this Mac read Griasa over MCP.
    /// Off by default: it opens a door, so switching it on has to be a decision.
    @AppStorage("mcpEnabled") var mcpEnabled: Bool = false {
        didSet { MCPServer.shared.reconcile() }
    }

    /// Lets those assistants also *add* — chats for review, a proposal that a
    /// promise is done — and opens the local HTTP endpoint. Off by default, and
    /// closed whatever this says when an organisation forbids it.
    @AppStorage(AssistantWrites.switchKey) var assistantsMayAdd: Bool = false {
        didSet { MCPServer.shared.reconcile() }
    }

    /// Optional second home for finished meeting transcripts, so a coding agent
    /// or any tool pointed at that folder can read them. Empty = off, which is
    /// the default: copying meeting notes somewhere else should be a choice.
    @AppStorage("transcriptMirrorFolder") var transcriptMirrorFolder: String = ""

    /// Shipped default, and the fallback whenever the setting is unusable.
    static let defaultDictationLocales = "en-US"

    /// Languages recognized in parallel; the best-scoring one wins.
    ///
    /// Never empty. An emptied Languages field used to produce an empty list,
    /// which built no recognizers and failed with "No speech recognizer
    /// available for ." — dictation dead, and the message unable to say why.
    var localeList: [String] {
        let parsed = Self.parseLocales(dictationLocales)
        return parsed.isEmpty ? Self.parseLocales(Self.defaultDictationLocales) : parsed
    }

    static func parseLocales(_ raw: String) -> [String] {
        raw.split(separator: ",")
            .map { SpeechLocales.normalize($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.isEmpty }
    }

    /// Adds or removes a dictation language, refusing to remove the last one —
    /// an empty list is what left dictation with no recognizer at all.
    func toggleLocale(_ identifier: String) {
        var list = Self.parseLocales(dictationLocales)
        let id = SpeechLocales.normalize(identifier)
        if let index = list.firstIndex(of: id) {
            guard list.count > 1 else { return }
            list.remove(at: index)
        } else {
            list.append(id)
        }
        dictationLocales = list.joined(separator: ", ")
    }

    var vocabularyList: [String] {
        Vocabulary.combined(with: customVocabulary)
    }

    let dictation = DictationEngine()
    let recorder = ConversationRecorder()
    private var hotkey: HotkeyMonitor?
    private var processingWatchdog: Task<Void, Never>?
    private var actionHotkeys: ActionHotkeys?

    var hotkeyChoice: HotkeyMonitor.Key {
        get { HotkeyMonitor.Key(rawValue: hotkeyRaw) ?? .rightOption }
        set { hotkeyRaw = newValue.rawValue; installHotkey() }
    }

    /// True in builds made by `build.sh`, which sets the flag; false in anything
    /// `release.sh` produced. Both share a bundle identifier so privacy grants
    /// survive, which is exactly why a local build has to announce itself some
    /// other way — otherwise you cannot tell which one is in the menu bar.
    static let isDevBuild = Bundle.main.object(forInfoDictionaryKey: "GriasaDevBuild") as? Bool ?? false

    var menuBarMark: MenuBarMark.Variant {
        if isRecording { return .recording }
        switch dictationStatus {
        case .idle: return .idle
        case .listening: return .listening
        case .processing: return .processing
        }
    }

    func bootstrap() {
        // A screenshot run loads the stores, draws one window and exits. It has
        // no business claiming the hotkeys, binding the MCP port or starting a
        // speech server — all of which belong to whichever Griasa the person at
        // this Mac is actually using, and one of which sweeps the other's
        // subprocess away on the way past.
        // The prep watcher stays stopped too: it would poll the calendar and
        // replace the brief the screenshot is of.
        if AppDelegate.shotPath != nil { return }
        // Keys first: which provider an untouched install lands on depends on
        // which keys exist, and they have to be found where they now live.
        Secrets.migrate()
        LLMConfig.persistDefaultProviderIfUnset()
        // Recording housekeeping: at launch, then a few times a day for an app
        // that is rarely quit. Both settings are off unless turned on.
        Task { await RecordingStorage.maintain() }
        Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in await RecordingStorage.purgeAudio() }
        }
        Permissions.requestAll()
        installHotkey()
        setupWhisper()
        Task { @MainActor in await LocalModelSetup.shared.refresh() }
        // Retention first: raw chat text past an organisation's limit, and review
        // batches nobody answered. It rewrites the database file, so the queue
        // for chat days a quit cut off, or that waited for a model, starts after
        // it (`thenResume`), not alongside. Then daily for an app that is
        // rarely quit.
        ConversationRetention.runLive(thenResume: true)
        Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { _ in
            Task { @MainActor in ConversationRetention.runLive() }
        }
        // Straight into the session, with no per-partial main-actor hop: those
        // hops had no FIFO guarantee, and a transposed pair left Griasa's model
        // of the field describing something that wasn't there.
        dictation.onPartial = { text in TypingSession.shared.submit(text) }
        actionHotkeys = ActionHotkeys(
            onPreset: { id in Task { @MainActor in AppState.shared.runPreset(id: id) } },
            onCapture: { action in Task { @MainActor in CaptureController.run(action) } })
        SnippetExpander.shared.start()
        MeetingPrepWatcher.shared.start()
        Notifier.install()
        DailyBriefController.shared.start()
        PhoneInboxWatcher.shared.start()
        ReminderSyncController.shared.start()
        MCPServer.shared.reconcile()
        if autoRecordOnLaunch {
            Task { await startRecording() }
        }
        // First launch: show where the app went — it has no window and no Dock
        // icon — with the full permissions guide one click away, rather than
        // opening that whole guide on somebody who has not found the app yet.
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "welcomeShown") {
            defaults.set(true, forKey: "welcomeShown")
            FirstRunCoachmark.shared.show()
        }
        UpdateChecker.checkAutomatically()
    }

    /// First-launch provisioning: install whisper-cpp and download the model
    /// automatically so the app works at full quality out of the box. Dictation
    /// and recording stay usable throughout via the Apple-recognizer fallback.
    func setupWhisper() {
        // Models already on disk are checked before anything loads them —
        // once per file, then remembered. One that fails is moved aside, and
        // the setup below finds it missing and downloads a verified copy.
        Task {
            await WhisperInstaller.setAsideUnverifiedModels()
            Task { await WhisperInstaller.downloadVADModelIfNeeded() }
            continueWhisperSetup()
        }
    }

    private func continueWhisperSetup() {
        if WhisperTranscriber.isAvailable {
            whisperSetup = .ready
            prewarmWhisperServer()
            return
        }
        Task { @MainActor in
            if WhisperTranscriber.binaryPath == nil {
                guard WhisperInstaller.brewPath != nil else {
                    whisperSetup = .fallback("Homebrew not found — install it, then run: brew install whisper-cpp")
                    return
                }
                whisperSetup = .installingEngine
                guard await WhisperInstaller.installEngine() else {
                    whisperSetup = .fallback("`brew install whisper-cpp` failed — try it in a terminal.")
                    return
                }
            }
            if !FileManager.default.fileExists(atPath: WhisperTranscriber.modelURL.path) {
                whisperSetup = .downloadingModel(percent: 0)
                do {
                    try await WhisperInstaller.downloadModel { percent in
                        Task { @MainActor in
                            if case .downloadingModel = AppState.shared.whisperSetup {
                                AppState.shared.whisperSetup = .downloadingModel(percent: percent)
                            }
                        }
                    }
                } catch {
                    whisperSetup = .fallback("Model download failed: \(error.localizedDescription) Use Settings → Retry.")
                    return
                }
            }
            whisperSetup = WhisperTranscriber.isAvailable
                ? .ready
                : .fallback("Setup finished but Whisper still isn't usable — use Settings → Retry.")
            if case .ready = whisperSetup {
                prewarmWhisperServer()
            }
        }
    }

    /// Keeps the whisper-server loaded so dictation is near-instant and
    /// meeting regions transcribe without per-call model loads.
    private func prewarmWhisperServer() {
        let vocabulary = vocabularyList
        Task.detached(priority: .utility) {
            _ = await WhisperServer.shared.ensureRunning(vocabulary: vocabulary)
        }
    }

    /// When a recorded folder was made and when it was last written, from the
    /// folder itself. Returns nil rather than guessing if the name is not the
    /// timestamp the recorder writes.
    static func window(of folder: URL) -> ClosedRange<Date>? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        guard let start = formatter.date(from: folder.lastPathComponent) else { return nil }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let end = contents
            .compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey])
                                 .contentModificationDate }
            .max() ?? start
        return start...max(start, end)
    }

    private func installHotkey() {
        hotkey = HotkeyMonitor(key: hotkeyChoice,
                               onPress: { [weak self] in Task { @MainActor in self?.beginDictation() } },
                               onRelease: { [weak self] in Task { @MainActor in await self?.endDictation() } })
    }

    // MARK: - Dictation

    /// A transcription that never returns leaves `dictationStatus` at
    /// `.processing`, and from then on every hotkey press is refused by
    /// `beginDictation`'s guard — the app looks dead with nothing on screen to
    /// say why. Whisper over HTTP allows itself ten minutes and a CLI provider
    /// can hang indefinitely, so recovery cannot depend on those calls
    /// returning.
    private func startProcessingWatchdog() {
        processingWatchdog?.cancel()
        processingWatchdog = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90_000_000_000)
            guard !Task.isCancelled, dictationStatus == .processing else { return }
            TypingTrace.log("processing watchdog fired — transcription never returned, resetting to idle")
            lastError = "Transcription timed out — dictation is ready again."
            TypingSession.shared.end()
            dictationStatus = .idle
        }
    }

    func beginDictation() {
        guard dictationStatus == .idle else {
            TypingTrace.log("beginDictation ignored, status=\(dictationStatus)")
            return
        }
        TypingSession.shared.begin(liveTyping: liveTyping)
        do {
            try dictation.start(localeIdentifiers: localeList, vocabulary: vocabularyList)
            dictationStatus = .listening
            lastError = nil
            TypingTrace.log("dictation started, locales=\(localeList.joined(separator: ", "))")
        } catch {
            TypingSession.shared.end()
            lastError = "Dictation failed to start: \(error.localizedDescription)"
            TypingTrace.log("dictation FAILED to start: \(error.localizedDescription)")
        }
    }

    func endDictation() async {
        guard dictationStatus == .listening else {
            TypingTrace.log("endDictation ignored, status=\(dictationStatus)")
            // Idle means nothing is in flight, so a session still open here is a
            // leak — and it leaves a global key monitor behind with it.
            if dictationStatus == .idle { TypingSession.shared.end() }
            return
        }
        dictationStatus = .processing
        startProcessingWatchdog()
        var raw = await dictation.stop()
        TypingTrace.log("apple raw=\(raw.count) chars")

        // Prefer Whisper's transcription of the captured audio — much more
        // accurate than the live Apple result, with built-in language detection.
        if useWhisperForDictation, WhisperTranscriber.isAvailable, let audioURL = dictation.lastAudioURL {
            let whisperText = await WhisperTranscriber.transcribeText(audio: audioURL, vocabulary: vocabularyList)
            if !whisperText.isEmpty {
                TypingTrace.log("whisper=\(whisperText.count) chars (replacing apple's \(raw.count))")
                raw = whisperText
            }
            try? FileManager.default.removeItem(at: audioURL)
        }

        guard !raw.isEmpty else {
            // Nothing final — keep whatever live typing already produced.
            let live = TypingSession.shared.typedText()
            TypingSession.shared.end()
            if !live.isEmpty { lastTranscript = live }
            processingWatchdog?.cancel()
            dictationStatus = .idle
            return
        }
        let targetApp = NSWorkspace.shared.frontmostApplication?.localizedName
        var formatted = await AIFormatter.format(raw,
                                                 targetApp: targetApp,
                                                 aiEnabled: aiFormattingEnabled)
        // Cleanup adds punctuation and fixes words; it never has a reason to
        // double the length. When it does, the model has started writing rather
        // than cleaning — a small or garbled transcript invites exactly that —
        // and the user's own words are the safer answer.
        let ceiling = raw.count * 2 + 40
        if formatted.count > ceiling {
            TypingTrace.log("cleanup rejected — grew \(raw.count) -> \(formatted.count) chars, over ceiling \(ceiling); using raw")
            formatted = raw
        }
        lastTranscript = formatted
        UsageStats.shared.recordDictation(formatted)
        HistoryStore.shared.add(kind: .dictation, title: "Dictation", text: formatted)
        let outcome = TypingSession.shared.finish(with: formatted)
        TypingTrace.log("formatted=\(formatted.count) chars, outcome=\(outcome)")
        switch outcome {
        case .nothingTyped:
            TextInserter.insert(formatted)
        case .corrected:
            break  // the live text was replaced in place
        case .keptAsTyped:
            // The user typed or switched away mid-dictation. Their text stands;
            // the polished version is in History and the HUD said so.
            break
        }
        processingWatchdog?.cancel()
        dictationStatus = .idle
    }

    // MARK: - Prompt presets on selected text

    func runPreset(id: UUID) {
        guard let preset = PresetStore.shared.presets.first(where: { $0.id == id }) else { return }
        runPreset(preset)
    }

    func runPreset(_ preset: PromptPreset) {
        MenuBarPanel.dismiss()
        Task { @MainActor in
            let sourceApp = NSWorkspace.shared.frontmostApplication
            guard let text = await SelectionGrabber.grab(), text.count >= 3 else {
                PopupController.shared.showMessage(
                    title: preset.name,
                    message: "No text selected. Select some text, then trigger the action again.")
                return
            }
            guard AIFormatter.isConfigured else {
                PopupController.shared.showMessage(
                    title: preset.name,
                    message: "Configure an AI provider in Settings → AI & Actions to use this feature.")
                return
            }
            PopupController.shared.showLoading(title: "\(preset.emoji) \(preset.name)",
                                               canReplace: preset.replacesSelection,
                                               sourceApp: sourceApp)
            let result = await SelectionAI.run(preset: preset, text: text)
            if let result {
                PopupController.shared.showResult(result)
                HistoryStore.shared.add(kind: .action, title: preset.name, text: result)
            } else {
                PopupController.shared.showResult("Request failed — check your network connection and API key.")
            }
        }
    }

    // MARK: - Snippets (menu path; typing path lives in SnippetExpander)

    func insertSnippet(_ snippet: Snippet) {
        MenuBarPanel.dismiss()
        Task { @MainActor in
            // Give focus a beat to return to the app the user was in.
            try? await Task.sleep(nanoseconds: 250_000_000)
            do {
                let text = try await SnippetEngine.render(snippet.template)
                TextInserter.insert(text)
            } catch {
                PopupController.shared.showMessage(title: snippet.name,
                                                   message: error.localizedDescription)
            }
        }
    }

    // MARK: - Conversation recording

    func startRecording() async {
        guard !isRecording else { return }
        do {
            recorder.onMicFailure = { [weak self] message in
                Task { @MainActor in self?.lastError = message }
            }
            try await recorder.start()
            isRecording = true
            // After the start, not before: the reminder is about a recording
            // that exists, and it must never be the reason one fails to begin.
            let defaults = UserDefaults.standard
            if RecordingNotice.isOn(defaults.object(forKey: RecordingNotice.enabledKey)) {
                PopupController.shared.showMessage(
                    title: "Tell everyone this call is recorded",
                    message: RecordingNotice.text(defaults.object(forKey: RecordingNotice.textKey)))
            }
            recordingStartedAt = Date()
            lastError = recorder.micFailure
            if liveNotesEnabled {
                LiveNotesController.shared.start(vocabulary: vocabularyList,
                                                 myName: ParticipantRoster.shared.myName,
                                                 recorder: recorder)
            }
            // Started last, and only once the recorder is actually running, so
            // a failed start cannot leave a watchdog counting down against a
            // session that never began.
            SilenceWatch.shared.start()
        } catch {
            lastError = "Recording failed to start: \(error.localizedDescription)"
        }
    }

    /// - Parameter autoStoppedAfterSilence: minutes of silence that ended the
    ///   session, when the silence watch stopped it rather than the user. The
    ///   number rides all the way to the bottom of the transcript, so a file
    ///   that ends mid-sentence says why.
    func stopRecording(autoStoppedAfterSilence: Int? = nil) async {
        guard isRecording else { return }
        SilenceWatch.shared.stop()
        if liveNotesEnabled { LiveNotesController.shared.stop() }
        let folder = await recorder.stop()
        recorder.onSystemBuffer = nil
        isRecording = false
        // Kept before it is cleared: the participants question uses it to find
        // the calendar event this recording overlapped.
        let recordingWindow = recordingStartedAt.map { $0...Date() }
        recordingStartedAt = nil

        guard transcribeRecordings, let folder else { return }
        let autoStopNote = autoStoppedAfterSilence.map {
            "Recording stopped automatically after \($0) min without speech "
            + "on either input, and nobody answered the prompt."
        }

        // Notes typed in the live window ride into the final transcript at
        // their timecodes.
        let meetingNotes = liveNotesEnabled ? LiveNotesController.shared.sessionNotes() : []

        // Ask who was on the call, so the AI can name the speakers — unless
        // disabled or there's no provider to attribute with.
        let meetingDate = recordingWindow?.lowerBound ?? Date()
        if askParticipants, AIFormatter.isConfigured {
            ParticipantsPrompt.shared.ask(recording: recordingWindow) { [weak self] names, template, confirmed in
                ParticipantRoster.shared.remember(names)
                self?.runMeetingPipeline(folder: folder, participants: names,
                                        notes: meetingNotes, autoStopNote: autoStopNote,
                                        template: template, confirmed: confirmed,
                                        seriesKey: ParticipantsPrompt.shared.seriesKey,
                                        meetingDate: meetingDate)
            }
        } else {
            // No question, so no screen to choose on: the calendar alone picks,
            // and the template can be changed later in History.
            let pick = ParticipantsPrompt.calendarPick(for: recordingWindow)
            runMeetingPipeline(folder: folder, participants: [], notes: meetingNotes,
                               autoStopNote: autoStopNote, template: pick.template, confirmed: false,
                               seriesKey: pick.seriesKey, meetingDate: meetingDate)
        }
    }

    private func runMeetingPipeline(folder: URL, participants: [String], notes: [LiveNote],
                                    autoStopNote: String? = nil, template: MeetingTemplate,
                                    confirmed: Bool, seriesKey: String?, meetingDate: Date) {
        isProcessingRecording = true
        let locales = localeList
        let vocabulary = vocabularyList
        let myName = ParticipantRoster.shared.myName
        // Only a template the user confirmed (Transcribe on the post-call screen)
        // is remembered for the series. Remembering an auto-pick would shadow
        // title matching for good and call a choice nobody made "same as last time".
        if confirmed, let seriesKey { MeetingTemplateStore.shared.remember(template.id, forSeries: seriesKey) }
        let newEntryID = UUID()
        let previous = Self.sinceLastTimeInput(template: template, meetingDate: meetingDate,
                                               seriesKey: seriesKey, participants: participants,
                                               myName: myName, excluding: newEntryID, folder: folder)
        Task.detached(priority: .userInitiated) {
            let url = await MeetingTranscriber.process(folder: folder,
                                                       localeIdentifiers: locales,
                                                       vocabulary: vocabulary,
                                                       participants: participants,
                                                       myName: myName,
                                                       notes: notes,
                                                       template: template,
                                                       previous: previous)
            await MainActor.run {
                let state = AppState.shared
                state.isProcessingRecording = false
                state.lastMeetingTranscript = url
                if let url {
                    // Appended before the mirror copy is made and before the
                    // text is read for history, so all three copies of the
                    // transcript carry the same ending.
                    if let autoStopNote {
                        AppState.appendFooter(autoStopNote, to: url)
                    }
                    state.mirrorTranscript(url)
                    if let text = try? String(contentsOf: url, encoding: .utf8) {
                        let title = MeetingTranscriber.title(fromMarkdown: text)
                        let entryID = HistoryStore.shared.add(
                            kind: .meeting, title: title, text: text, filePath: url.path,
                            participants: participants.isEmpty ? nil : participants,
                            id: newEntryID, templateID: template.id, templateName: template.name,
                            seriesKey: seriesKey)
                        // No model yet, or the summary fell back to the raw transcript:
                        // summarize it when the local model is ready.
                        // Local provider only: a cloud user's raw fallback is a
                        // provider failure, not a model still to be set up.
                        if LLMConfig.current().provider == .custom,
                           !AIFormatter.isConfigured || text.contains("Meeting transcript (raw)") {
                            if let entryID { LocalModelSetup.shared.enqueuePending(entryID) }
                            LocalModelCard.showIfNeeded()
                        }
                        // Quietly pull out who promised what — the list in the
                        // Commitments tab just grows, nothing pops up.
                        Task {
                            _ = try? await CommitmentExtractor.extract(
                                markdown: text, participants: participants, myName: myName,
                                sourceTitle: title, sourceEntryID: entryID)
                            // Then the opposite direction: which promises does
                            // this conversation say are already finished. Second,
                            // so the promises this meeting just produced are on
                            // the list and can themselves be closed by it — a
                            // call where something is promised and delivered in
                            // the same hour is ordinary.
                            await CommitmentExtractor.detectClosures(
                                markdown: text, participants: participants)
                        }
                    }
                    if state.openTranscriptWhenReady {
                        NSWorkspace.shared.open(url)
                    }
                } else if let autoStopNote {
                    // Nothing was transcribed, so there is no file to write the
                    // footer into. The reason still has to reach the user
                    // somewhere, or a session simply vanishes.
                    state.lastError = autoStopNote + " Nothing was transcribed."
                } else {
                    state.lastError = "No speech was detected in the recording."
                }
            }
        }
    }

    /// Prompts for a recording folder and runs the full meeting pipeline on it
    /// — for sessions that were interrupted (a crash mid-recording) or never
    /// processed. Defaults the panel to the recordings root.
    func pickAndProcessRecording() {
        let panel = NSOpenPanel()
        panel.title = "Process a recording"
        panel.message = "Pick a recording folder to transcribe and summarize."
        panel.prompt = "Process"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = ConversationRecorder.recordingsRoot
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        processRecordingFolder(folder)
    }

    /// Transcribes and summarizes an existing recording folder, reusing the
    /// normal meeting pipeline (history entry + retrospective commitments).
    func processRecordingFolder(_ folder: URL) {
        guard !isProcessingRecording else { return }
        let hasAudio = ["microphone.caf", "system-audio.caf"].contains {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
        guard hasAudio else {
            lastError = "That folder has no recording audio (microphone.caf / system-audio.caf)."
            return
        }
        let window = Self.window(of: folder)
        let meetingDate = window?.lowerBound ?? Date()
        if askParticipants, AIFormatter.isConfigured {
            // Re-processing a folder recorded earlier: its name is the moment
            // the recording started, and the newest file in it is roughly when
            // it stopped. Worth the guess — this is the case where the user has
            // had time to forget who was on the call.
            ParticipantsPrompt.shared.ask(recording: window) { [weak self] names, template, confirmed in
                ParticipantRoster.shared.remember(names)
                self?.runMeetingPipeline(folder: folder, participants: names, notes: [],
                                        template: template, confirmed: confirmed,
                                        seriesKey: ParticipantsPrompt.shared.seriesKey,
                                        meetingDate: meetingDate)
            }
        } else {
            let pick = ParticipantsPrompt.calendarPick(for: window)
            runMeetingPipeline(folder: folder, participants: [], notes: [], template: pick.template,
                               confirmed: false, seriesKey: pick.seriesKey, meetingDate: meetingDate)
        }
    }

    /// The previous-meeting input for "Since last time"; nil when the template
    /// has the block off or no earlier meeting qualifies.
    ///
    /// Candidates are recorded meetings only (a meeting entry with a transcript
    /// file): imported notes, phone memos and this recording folder's own
    /// earlier entries are left out. Names on both sides go through the People
    /// lookup first, so "Anna" and "Anna Petrova" are one person.
    /// Also used by History when a finished meeting is rebuilt.
    static func sinceLastTimeInput(template: MeetingTemplate, meetingDate: Date,
                                           seriesKey: String?, participants: [String],
                                           myName: String, excluding id: UUID,
                                           folder: URL) -> String? {
        guard template.sinceLastTime else { return nil }
        let roster = PersonStore.shared.candidates
        func people(_ names: [String]) -> Set<String> {
            let canonical = names.map { name in
                PersonIdentity.resolve(name: name, email: nil, among: roster)?.name ?? name
            }
            return SinceLastTime.people(canonical, myName: myName)
        }
        let thisFolder = folder.standardizedFileURL.path
        let refs: [PastMeetingRef] = HistoryStore.shared.entries.compactMap { entry in
            guard entry.kind == .meeting, let path = entry.filePath else { return nil }
            let entryFolder = URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL.path
            guard entryFolder != thisFolder else { return nil }
            // Notes stay empty here: choosing the previous meeting does not read
            // them, so only the chosen entry's are worked out below.
            return PastMeetingRef(id: entry.id, date: entry.date, seriesKey: entry.seriesKey,
                                  people: people(entry.participants ?? []), notes: "")
        }
        guard var previous = SinceLastTime.previous(before: meetingDate, seriesKey: seriesKey,
                                                    people: people(participants),
                                                    among: refs, excluding: id),
              let entry = HistoryStore.shared.entries.first(where: { $0.id == previous.id })
        else { return nil }
        previous.notes = TemplateMarker.stripped(NotesSplice.notesPart(of: entry.text))
        let open = CommitmentStore.shared.commitments.filter { $0.sourceEntryID == previous.id && !$0.done }
        // All of its decisions: which call for action is the model's call.
        let decisions = DecisionStore.shared.decisions.filter { $0.sourceEntryID == previous.id }
        return SinceLastTime.input(previous: previous, openPromises: open, decisions: decisions)
    }

    func openRecordingsFolder() {
        NSWorkspace.shared.open(ConversationRecorder.recordingsRoot)
    }

    /// Copies a finished meeting transcript into the configured mirror folder,
    /// so whatever reads that folder — a coding agent's project directory, a
    /// synced notes vault, a git repo — sees the meeting too.
    func mirrorTranscript(_ transcript: URL) {
        let path = transcriptMirrorFolder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        let dir = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            // The session folder name is the recording timestamp.
            let sessionName = transcript.deletingLastPathComponent().lastPathComponent
            let dest = dir.appendingPathComponent("\(sessionName) meeting.md")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: transcript, to: dest)
        } catch {
            lastError = "Couldn't copy transcript to project folder: \(error.localizedDescription)"
        }
    }

    /// Adds a closing note to a finished transcript. Read-modify-write rather
    /// than an append handle: the file is small, already closed, and this way a
    /// missing trailing newline cannot glue the note onto the last sentence.
    static func appendFooter(_ note: String, to url: URL) {
        guard var text = try? String(contentsOf: url, encoding: .utf8) else { return }
        if !text.hasSuffix("\n") { text += "\n" }
        text += "\n---\n\n_\(note)_\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
