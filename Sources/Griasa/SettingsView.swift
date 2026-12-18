import SwiftUI
import AppKit
import Combine

struct SettingsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        TabView {
            DictationSettings(state: state)
                .tabItem { Label("Dictation", systemImage: "mic") }
            RecordingSettings(state: state)
                .tabItem { Label("Meetings", systemImage: "record.circle") }
            AISettings(state: state)
                .tabItem { Label("AI & Actions", systemImage: "sparkles") }
            CaptureSettings()
                .tabItem { Label("Capture", systemImage: "camera.viewfinder") }
            PhoneSettings()
                .tabItem { Label("iPhone", systemImage: "iphone") }
            SnippetsSettings()
                .tabItem { Label("Snippets", systemImage: "text.badge.plus") }
            ProjectsSettings()
                .tabItem { Label("Projects", systemImage: "folder") }
            SystemSettings(state: state)
                .tabItem { Label("System", systemImage: "gearshape") }
        }
        // Fixed, screen-safe size; each tab scrolls internally if it overflows.
        .frame(width: 620, height: 460)
    }
}

/// Wraps a tab's Form so it never grows past the window and scrolls instead.
private struct SettingsTab<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        Form { content }
            .formStyle(.grouped)
    }
}

private struct DictationSettings: View {
    @ObservedObject var state: AppState
    var body: some View {
        SettingsTab {
            Section("Dictation") {
                Picker("Hold-to-talk key", selection: Binding(
                    get: { state.hotkeyChoice },
                    set: { state.hotkeyChoice = $0 }
                )) {
                    ForEach(HotkeyMonitor.Key.allCases) { key in
                        Text(key.displayName).tag(key)
                    }
                }
                DictationLanguagePicker()
                TextField("Custom vocabulary", text: $state.customVocabulary)
                    .help("Comma-separated extra terms passed to the recognizer, added to the built-in tech/crypto list (GitHub, staking, jetton…). Useful for product names and jargon.")
                Toggle("Live typing while speaking", isOn: $state.liveTyping)
                    .help("Words appear in the target app as you speak (fast on-device recognizer); when you release the hotkey, the text is corrected in place with the polished Whisper + Claude version. Off = everything is pasted once at the end.")
                LabeledContent("Typing reliability") {
                    Button("Run test…") {
                        HubController.shared.open(.typingDiagnostics)
                    }
                    .help("Measures how much of what Griasa types actually lands in a given app, and whether that app allows atomic text replacement. Run it in any app where live typing misbehaves.")
                }
            }

            Section("Speech engine") {
                LabeledContent("Whisper (large-v3-turbo)") {
                    switch state.whisperSetup {
                    case .ready:
                        Label("Ready", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    case .checking:
                        Text("Checking…").foregroundStyle(.secondary)
                    case .installingEngine:
                        Label("Installing engine…", systemImage: "arrow.down.circle")
                            .foregroundStyle(.secondary)
                    case .downloadingModel(let percent):
                        Label("Downloading model… \(percent)%", systemImage: "arrow.down.circle")
                            .foregroundStyle(.secondary)
                    case .fallback:
                        Label("Unavailable — Apple fallback", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
                .help("Installed automatically on first launch (whisper-cpp via Homebrew + the ggml-large-v3-turbo model). Until it's ready, the Apple recognizer is used.")
                if case .fallback(let reason) = state.whisperSetup {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Retry Whisper Setup") { state.setupWhisper() }
                }
                Toggle("Use Whisper for dictation", isOn: $state.useWhisperForDictation)
                    .help("Much higher accuracy and automatic language detection, at the cost of a moment of processing after you release the hotkey. Meetings always use Whisper when it's installed.")
            }
        }
    }
}

/// Picks dictation languages from what `SFSpeechRecognizer` actually supports.
///
/// This replaced a free-text field, which is how the setting ended up empty and
/// left dictation with no recognizer at all. Choosing from a list makes both a
/// typo'd locale code and an empty selection impossible: the last language
/// can't be removed.
private struct DictationLanguagePicker: View {
    @EnvironmentObject var state: AppState

    private var selected: [String] { AppState.parseLocales(state.dictationLocales) }

    private var summary: String {
        let names = selected.map(SpeechLocales.name(for:))
        if names.isEmpty { return "\(SpeechLocales.name(for: AppState.defaultDictationLocales)) (default)" }
        return names.joined(separator: ", ")
    }

    var body: some View {
        LabeledContent("Languages") {
            VStack(alignment: .leading, spacing: 4) {
                Menu {
                    ForEach(SpeechLocales.available) { choice in
                        Button {
                            state.toggleLocale(choice.id)
                        } label: {
                            if selected.contains(choice.id) {
                                Label(choice.name, systemImage: "checkmark")
                            } else {
                                Text(choice.name)
                            }
                        }
                    }
                } label: {
                    Text(summary).lineLimit(1)
                }
                .frame(maxWidth: 260)

                if selected.count > 2 {
                    Text("\(selected.count) languages run \(selected.count) recognizers on every phrase — pick only the ones you actually dictate in.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let unsupported = selected.first(where: { !SpeechLocales.isSupported($0) }) {
                    Text("\(SpeechLocales.name(for: unsupported)) isn't available on this Mac and will be skipped — add it under System Settings → Keyboard → Dictation.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .help("Languages recognized in parallel; the best-scoring one wins, per phrase for dictation and per 30-second chunk for meetings. Only languages this Mac's speech recognizer supports are listed.")
    }
}

private struct RecordingSettings: View {
    @ObservedObject var state: AppState
    @ObservedObject private var roster = ParticipantRoster.shared
    @AppStorage("prepBriefEnabled") private var prepBriefEnabled = true
    @AppStorage("prepLeadMinutes") private var prepLeadMinutes = 5
    @AppStorage(DailyBriefController.enabledKey) private var dailyBriefEnabled = true
    @AppStorage(DailyBriefController.timeKey) private var dailyBriefTime = "08:00"
    @AppStorage(DailyBriefController.weekdaysOnlyKey) private var dailyBriefWeekdaysOnly = true
    @AppStorage(DailyBriefController.notesKey) private var dailyBriefToNotes = true
    @ObservedObject private var dailyBrief = DailyBriefController.shared
    @AppStorage(RecordingStorage.retentionKey) private var audioRetentionDays = 0
    @AppStorage(RecordingStorage.byProjectKey) private var recordingsByProject = false
    @State private var audioUsage: (total: Int64, freeable: Int64, recordings: Int)?
    @State private var pendingRetention: Int?
    @State private var confirmPurgeNow = false
    @State private var storageStatus = ""
    @AppStorage(RecordingNotice.enabledKey) private var recordingNotice = false
    @AppStorage(RecordingNotice.textKey) private var recordingNoticeText = ""
    private var policy: ManagedPolicy { .live }
    /// Choosing a shorter period is a deletion, so it says how much before it
    /// happens; choosing a longer one, or Never, just takes effect.
    private var retentionBinding: Binding<Int> {
        Binding(get: { audioRetentionDays }, set: { newValue in
            guard newValue > 0 else { audioRetentionDays = newValue; Task { await refreshUsage() }; return }
            Task {
                let usage = await RecordingStorage.usage(days: newValue)
                if usage.freeable > 0 {
                    audioUsage = usage
                    pendingRetention = newValue
                } else {
                    audioRetentionDays = newValue
                    await refreshUsage()
                }
            }
        })
    }

    private var retentionAlertTitle: String {
        let usage = audioUsage
        let bytes = ByteCountFormatter.string(fromByteCount: usage?.freeable ?? 0, countStyle: .file)
        let count = usage?.recordings ?? 0
        return "Delete \(bytes) of audio from \(count) recording\(count == 1 ? "" : "s")?"
    }

    private func usageLine(_ usage: (total: Int64, freeable: Int64, recordings: Int)) -> String {
        let total = ByteCountFormatter.string(fromByteCount: usage.total, countStyle: .file)
        guard audioRetentionDays > 0 else { return "Recording audio on this Mac: \(total)." }
        let freeable = ByteCountFormatter.string(fromByteCount: usage.freeable, countStyle: .file)
        return usage.freeable > 0
            ? "Recording audio on this Mac: \(total), of which \(freeable) is past the limit."
            : "Recording audio on this Mac: \(total). Nothing is past the limit yet."
    }

    private func refreshUsage() async {
        audioUsage = await RecordingStorage.usage(days: audioRetentionDays)
    }

    private func purge(days: Int) async {
        storageStatus = "Deleting audio…"
        let result = await RecordingStorage.purgeAudio(days: days)
        storageStatus = "Deleted \(ByteCountFormatter.string(fromByteCount: result.bytes, countStyle: .file)) of audio from \(result.files) file\(result.files == 1 ? "" : "s")."
        await refreshUsage()
    }

    var body: some View {
        SettingsTab {
            Section("Conversation recording") {
                Toggle("Start recording when Griasa launches", isOn: $state.autoRecordOnLaunch)
                Toggle("Transcribe meetings when recording stops", isOn: $state.transcribeRecordings)
                    .help("Speech-to-text runs on-device; the AI provider set in AI & Actions then produces cleaned notes with a summary and action items.")
                Toggle("Open the transcript when it's ready", isOn: $state.openTranscriptWhenReady)
            }
            Section("Recordings on disk") {
                Picker("Delete audio of transcribed recordings", selection: retentionBinding) {
                    Text("Never").tag(0)
                    Text("After a day").tag(1)
                    Text("After a week").tag(7)
                    Text("After a month").tag(30)
                    Text("After 3 months").tag(90)
                }
                .disabled(policy.isLocked(RecordingStorage.retentionKey))
                .help("Only the audio goes. The transcript and the meeting notes stay, and re-summarizing still works; only running speech recognition again needs the audio. A recording that has no transcript yet is never touched.")
                if let usage = audioUsage {
                    Text(usageLine(usage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if audioRetentionDays > 0, usage.freeable > 0 {
                        Button("Delete it now…") { confirmPurgeNow = true }
                    }
                }
                if policy.isLocked(RecordingStorage.retentionKey) {
                    managedNote("Set by your organization.")
                }
                Toggle("Keep recordings in their project's folder", isOn: $recordingsByProject)
                    .help("Each recording folder moves beside its project's meeting notes, in Documents → Griasa → Projects → <project> → Recordings, and follows the meeting if you move it to another project. Unsorted ones go to Inbox. Turning this off moves them back.")
                if !storageStatus.isEmpty {
                    Text(storageStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .task { await refreshUsage() }
            .onChange(of: recordingsByProject) { _, _ in
                storageStatus = "Moving recording folders…"
                RecordingStorage.applyLayout()
                storageStatus = recordingsByProject
                    ? "Recordings now live in their project folders."
                    : "Recordings moved back to Documents → Griasa Recordings."
            }
            .alert(retentionAlertTitle, isPresented: Binding(
                get: { pendingRetention != nil }, set: { if !$0 { pendingRetention = nil } })) {
                Button("Delete", role: .destructive) {
                    if let days = pendingRetention {
                        audioRetentionDays = days
                        Task { await purge(days: days) }
                    }
                    pendingRetention = nil
                }
                Button("Cancel", role: .cancel) { pendingRetention = nil }
            } message: {
                Text("Transcripts and notes are kept. This can't be undone.")
            }
            .alert(retentionAlertTitle, isPresented: $confirmPurgeNow) {
                Button("Delete", role: .destructive) { Task { await purge(days: audioRetentionDays) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Transcripts and notes are kept. This can't be undone.")
            }
            Section("Telling people") {
                Toggle("Remind me to tell everyone the call is recorded", isOn: $recordingNotice)
                    .disabled(policy.isLocked(RecordingNotice.enabledKey))
                    .help("When a recording starts, shows a sentence to paste into the call's chat. The other side gets no recording indicator from macOS — only you do.")
                if recordingNotice || policy.isLocked(RecordingNotice.enabledKey) {
                    TextField("What to say", text: $recordingNoticeText,
                              prompt: Text(RecordingNotice.defaultText), axis: .vertical)
                        .lineLimit(2...4)
                        .disabled(policy.isLocked(RecordingNotice.textKey))
                }
                if policy.isLocked(RecordingNotice.enabledKey) || policy.isLocked(RecordingNotice.textKey) {
                    managedNote("Set by your organization.")
                }
            }
            Section("Silence") {
                Toggle("Ask before recording silence forever", isOn: $state.silenceWatchEnabled)
                Stepper("Ask after: \(state.silenceWatchMinutes) min without speech",
                        value: $state.silenceWatchMinutes, in: 1...120)
                    .disabled(!state.silenceWatchEnabled)
                Stepper("Then stop by itself after: \(state.silenceReplyMinutes) min",
                        value: $state.silenceReplyMinutes, in: 1...60)
                    .disabled(!state.silenceWatchEnabled)
                Text("Silence means neither the microphone nor the Mac's own audio "
                     + "carried speech. Answering \"Keep recording\" restarts the clock, "
                     + "so the same wait asks again. With no answer the recording stops, "
                     + "gets transcribed as usual, and the transcript says it stopped by itself.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Speakers & live notes") {
                TextField("Your name", text: $roster.myName)
                    .help("Used to label your microphone track in transcripts.")
                Toggle("Ask who was on the call, then name speakers", isOn: $state.askParticipants)
                    .help("After a recording, pick the participants; Claude attributes the transcript to their names using conversational cues.")
                Toggle("Show live notes while recording", isOn: $state.liveNotesEnabled)
                    .help("A floating window transcribes the call in real time and refreshes a running summary every minute. Requires Whisper.")
            }
            Section("Meeting prep") {
                Toggle("Show a brief before meetings", isOn: $prepBriefEnabled)
                    .help("Shortly before a calendar event with participants or a call link, the Prep tab opens quietly (without stealing focus): who's on the call, last meeting's summary, open promises. Needs Calendar access — granted on first use of “Prep Next Meeting” or the {slot} snippet.")
                Stepper("Lead time: \(prepLeadMinutes) min", value: $prepLeadMinutes, in: 1...30)
                    .help("How many minutes before the meeting the brief appears.")
            }
            Section("Morning brief") {
                Toggle("Show the day's brief every morning", isOn: $dailyBriefEnabled)
                    .help("At the time below — or the first minute after it that the Mac is awake — a banner says what the day holds and the Today tab opens quietly: today's meetings with what is owed across each table, overdue promises on both sides, decisions to look at again. Built from what Griasa already keeps; no model, nothing sent anywhere.")
                if dailyBriefEnabled {
                    DatePicker("Time", selection: Binding(
                        get: {
                            let (h, m) = DailyBrief.clock(dailyBriefTime)
                            return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
                        },
                        set: {
                            let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                            dailyBriefTime = String(format: "%02d:%02d", c.hour ?? 8, c.minute ?? 0)
                        }), displayedComponents: .hourAndMinute)
                    Toggle("Weekdays only", isOn: $dailyBriefWeekdaysOnly)
                    Toggle("Also write it to Apple Notes", isOn: $dailyBriefToNotes)
                        .help("The note “Griasa — Today” in the Notes folder “Griasa”, rewritten each morning, so the brief is on your phone. It goes wherever your Notes sync: with iCloud and Advanced Data Protection on, it is end-to-end encrypted; without it, Apple holds the keys.")
                    if let error = dailyBrief.notesError, dailyBriefToNotes {
                        Text("Notes: \(error)").font(.caption).foregroundStyle(.red)
                    }
                    Button("Show today's brief now") { HubController.shared.open(.today) }
                }
            }
            Section("Folders") {
                TextField("Transcript mirror folder", text: $state.transcriptMirrorFolder)
                    .help("Every finished meeting transcript is also copied here — point it at a coding agent's project folder, a notes vault, a repo, anything that reads plain Markdown. Empty (the default) disables the copy.")
                LabeledContent("Recordings folder") {
                    Button("Open") { state.openRecordingsFolder() }
                }
            }
        }
    }
}

private struct AISettings: View {
    @ObservedObject var state: AppState
    @ObservedObject private var presets = PresetStore.shared
    @ObservedObject private var templates = TemplateStore.shared
    @ObservedObject private var meetingTemplates = MeetingTemplateStore.shared
    @State private var editingMeetingTemplate: UUID?
    @State private var deletingMeetingTemplate: UUID?
    @State private var editing: PromptPreset.ID?
    @State private var editingTemplate: DocTemplate.ID?
    @State private var promptsStatus = ""

    // Provider settings — keys mirror LLMConfig.config(for:).
    @AppStorage("llmProvider") private var providerRaw = LLMProvider.custom.rawValue
    // API keys live in the keychain, not in preferences — loaded when the
    // screen appears and written back as they are edited.
    @State private var anthropicAPIKey = ""
    @State private var openAIKey = ""
    @State private var geminiKey = ""
    @AppStorage("customBaseURL") private var customBaseURL = ""
    @State private var customAPIKey = ""
    @State private var keysLoaded = false
    @AppStorage("anthropicFastModel") private var anthropicFast = ""
    @AppStorage("anthropicSmartModel") private var anthropicSmart = ""
    @AppStorage("openAIFastModel") private var openAIFast = ""
    @AppStorage("openAISmartModel") private var openAISmart = ""
    @AppStorage("geminiFastModel") private var geminiFast = ""
    @AppStorage("geminiSmartModel") private var geminiSmart = ""
    @AppStorage("customFastModel") private var customFast = ""
    @AppStorage("customSmartModel") private var customSmart = ""
    @AppStorage("customContextLimit") private var customContextLimit = 24_000
    @AppStorage("claudeCLIFastModel") private var claudeCLIFast = ""
    @AppStorage("claudeCLISmartModel") private var claudeCLISmart = ""
    @AppStorage("codexCLIFastModel") private var codexCLIFast = ""
    @AppStorage("codexCLISmartModel") private var codexCLISmart = ""
    @AppStorage("claudeCLIPath") private var claudeCLIPath = ""
    @AppStorage("codexCLIPath") private var codexCLIPath = ""

    @ObservedObject private var localSetup = LocalModelSetup.shared
    @AppStorage(LocalModelSetup.chosenIDKey) private var chosenID = ""
    @AppStorage(LocalModelSetup.preferredEngineKey) private var preferredEngine = ""
    /// Typing in the server and model fields refreshes the status once the
    /// typing stops, not at every keystroke.
    @State private var localRefreshDebounce: Task<Void, Never>?
    @State private var testResult = ""
    @State private var testing = false
    @State private var availableModels: [String] = []

    /// What the app will actually use: the saved choice, unless an
    /// organisation's profile forbids it. Never a cloud provider by accident.
    private var provider: LLMProvider {
        LLMProvider(rawValue: policy.effectiveProvider(providerRaw)) ?? .custom
    }
    private var policy: ManagedPolicy { .live }

    var body: some View {
        SettingsTab {
            if provider == .custom { localModelSection }
            Section("AI provider") {
                Picker("Provider", selection: effectiveProviderBinding) {
                    ForEach(LLMProvider.allCases.filter { policy.allows(provider: $0.rawValue) }) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                    }
                }
                .disabled(policy.isLocked("llmProvider"))
                if !policy.anyCloudAllowed {
                    managedNote("Your organization allows only on-device AI. Cloud providers aren't available, and nothing is ever offered to send text off this Mac.")
                } else if LLMProvider.allCases.contains(where: { !policy.allows(provider: $0.rawValue) }) {
                    managedNote("Some providers are turned off by your organization.")
                }
                if policy.anyCloudAllowed, policy.isLocked("llmProvider") {
                    managedNote("The provider is set by your organization.")
                }

                switch provider {
                case .anthropic:
                    SecureField("Anthropic API key", text: $anthropicAPIKey)
                        .help("Also read from the ANTHROPIC_API_KEY environment variable.")
                    modelFields(fast: $anthropicFast, smart: $anthropicSmart)
                case .openAI:
                    SecureField("OpenAI API key", text: $openAIKey)
                        .help("Also read from the OPENAI_API_KEY environment variable.")
                    modelFields(fast: $openAIFast, smart: $openAISmart)
                case .gemini:
                    SecureField("Gemini API key", text: $geminiKey)
                        .help("Also read from the GEMINI_API_KEY environment variable. Get one at aistudio.google.com.")
                    modelFields(fast: $geminiFast, smart: $geminiSmart)
                case .custom:
                    modelFields(fast: $customFast, smart: $customSmart,
                                fastLocked: policy.isLocked("customFastModel"),
                                smartLocked: policy.isLocked("customSmartModel"))
                    // The base URL's own note sits beside it, inside Local model → Advanced.
                    if policy.isLocked("customFastModel") || policy.isLocked("customSmartModel") {
                        managedNote("The local models are set by your organization.")
                    }
                    TextField("Context limit (characters)", value: $customContextLimit,
                              format: .number)
                        .help("Meeting transcripts are trimmed to this before summarizing — local models rarely fit more than ~32k tokens of context.")
                    Text("Fully offline setup: Whisper transcribes locally, and with Ollama the AI features never leave this Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .claudeCLI:
                    cliStatus(path: CLIRunner.locate(.claudeCLI),
                              installHint: "Install Claude Code (claude.com/product/claude-code) and log in with your Claude subscription — no API key needed.")
                    TextField("CLI path (optional)", text: $claudeCLIPath,
                              prompt: Text("~/.local/bin/claude"))
                        .help("Only needed if the claude binary isn't in a standard location.")
                    modelFields(fast: $claudeCLIFast, smart: $claudeCLISmart)
                    Text("Uses your Claude Pro/Max subscription via the claude CLI — models are aliases (haiku / sonnet / opus). Expect ~5–10 s per request. Dictation cleanup falls back to the local rule-based cleanup on CLI providers — subprocess latency is too high for the typing path.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .codexCLI:
                    cliStatus(path: CLIRunner.locate(.codexCLI),
                              installHint: "Install the Codex CLI (npm i -g @openai/codex) and run `codex login` with your ChatGPT account.")
                    TextField("CLI path (optional)", text: $codexCLIPath,
                              prompt: Text("/opt/homebrew/bin/codex"))
                        .help("Only needed if the codex binary isn't in a standard location.")
                    modelFields(fast: $codexCLIFast, smart: $codexCLISmart)
                    Text("Uses your ChatGPT Plus/Pro subscription via `codex exec`. Leave models empty for the CLI's default. Expect ~5–10 s per request. Dictation cleanup falls back to the local rule-based cleanup on CLI providers — subprocess latency is too high for the typing path.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Button(testing ? "Testing…" : "Test") { runTest() }
                        .disabled(testing)
                    if [.openAI, .gemini, .custom].contains(provider) {
                        Button("Load model list") { loadModels() }
                    }
                    if !testResult.isEmpty {
                        Text(testResult)
                            .font(.caption)
                            .foregroundStyle(testResult.hasPrefix("✓") ? .secondary : Color.red)
                            .lineLimit(2)
                    }
                }

                Text("Fast model handles quick tasks (dictation cleanup, reminder parsing, classification); smart model handles heavy ones (presets, summaries, Ask Project, meeting notes).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("AI formatting") {
                Toggle("Clean up dictation with AI", isOn: $state.aiFormattingEnabled)
                    .help("Without a configured provider, a local rule-based cleanup is used — dictation always works.")
            }
            Section("Prompt presets (selected text)") {
                ForEach($presets.presets) { $preset in
                    DisclosureGroup(isExpanded: Binding(
                        get: { editing == preset.id },
                        set: { editing = $0 ? preset.id : nil }
                    )) {
                        TextField("Name", text: $preset.name)
                        TextField("Emoji", text: $preset.emoji)
                        Toggle("Offer “Replace Selection”", isOn: $preset.replacesSelection)
                        HotkeyField(label: "Hotkey", stored: $preset.hotkey, fallback: "")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Instruction to Claude").font(.caption).foregroundStyle(.secondary)
                            TextEditor(text: $preset.systemPrompt)
                                .font(.callout)
                                .frame(height: 90)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                        }
                        Button(role: .destructive) { presets.delete(preset) } label: {
                            Label("Delete preset", systemImage: "trash")
                        }
                    } label: {
                        HStack {
                            Text("\(preset.emoji)  \(preset.name)")
                            Spacer()
                            if let combo = KeyCombo.parse(preset.hotkey) {
                                Text(combo.display).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Button { presets.add() } label: { Label("Add preset", systemImage: "plus") }
                Text("Assign a hotkey no app uses for editing — global hotkeys can't be swallowed on macOS, so the frontmost app also sees the keystroke.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Document templates (New Document)") {
                ForEach($templates.templates) { $template in
                    DisclosureGroup(isExpanded: Binding(
                        get: { editingTemplate == template.id },
                        set: { editingTemplate = $0 ? template.id : nil }
                    )) {
                        TextField("Name", text: $template.name)
                        TextField("Emoji", text: $template.emoji)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Skeleton — headings the AI fills in; <!-- comments --> guide it and are removed from the result")
                                .font(.caption).foregroundStyle(.secondary)
                            TextEditor(text: $template.skeleton)
                                .font(.callout.monospaced())
                                .frame(height: 140)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                        }
                        Button(role: .destructive) { templates.delete(template) } label: {
                            Label("Delete template", systemImage: "trash")
                        }
                    } label: {
                        Text("\(template.emoji)  \(template.name)")
                    }
                }
                HStack {
                    Button { templates.add() } label: { Label("Add template", systemImage: "plus") }
                    Button("Restore defaults") { templates.restoreDefaults() }
                }
            }

            Section("Meeting templates") {
                Text("Each template chooses the sections your notes get between Summary and Action items. Edits are kept when the app updates; Reset brings back the shipped wording.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(meetingTemplates.templates) { t in
                    HStack {
                        Text("\(t.emoji)  \(t.name)")
                        if t.edited { Text(t.shipped ? "edited" : "custom").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Edit") { editingMeetingTemplate = t.id }
                        Button("Duplicate") { _ = meetingTemplates.duplicate(t.id) }
                        if t.shipped && t.edited {
                            Button("Reset") { meetingTemplates.reset(t.id) }
                        }
                        // Shipped templates come back with every update, so they offer Reset, not Delete.
                        if !t.shipped {
                            Button(role: .destructive) { deletingMeetingTemplate = t.id } label: { Image(systemName: "trash") }
                        }
                    }
                }
                Button { editingMeetingTemplate = meetingTemplates.add() } label: { Label("Add template", systemImage: "plus") }
            }
            .confirmationDialog("Delete this template?",
                                isPresented: Binding(get: { deletingMeetingTemplate != nil }, set: { if !$0 { deletingMeetingTemplate = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let id = deletingMeetingTemplate { meetingTemplates.delete(id) }
                    deletingMeetingTemplate = nil
                }
                Button("Cancel", role: .cancel) { deletingMeetingTemplate = nil }
            } message: {
                Text("\(deletingMeetingTemplate.flatMap { meetingTemplates.template(id: $0)?.name } ?? "This template") will be removed. This can't be undone.")
            }
            .sheet(item: Binding(
                get: { editingMeetingTemplate.map { IdentifiedID(id: $0) } },
                set: { editingMeetingTemplate = $0?.id }
            )) { item in
                MeetingTemplateEditor(id: item.id)
            }

            Section("System prompts") {
                Text("Every instruction Griasa sends to a model lives in one file — dictation cleanup, meeting notes, commitments, dossiers, inline answers. Export writes the current wording to a JSON file you can edit; any key you leave out keeps the shipped version.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Export for editing") {
                        do {
                            let url = try Prompts.exportForEditing()
                            promptsStatus = "✓ Written to \(url.lastPathComponent)"
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } catch {
                            promptsStatus = "✗ \(error.localizedDescription)"
                        }
                    }
                    Button("Reload edits") {
                        let count = Prompts.reload()
                        promptsStatus = count == 0
                            ? "No overrides found — using the shipped prompts."
                            : "✓ \(count) prompt\(count == 1 ? "" : "s") overridden."
                    }
                    if !promptsStatus.isEmpty {
                        Text(promptsStatus)
                            .font(.caption)
                            .foregroundStyle(promptsStatus.hasPrefix("✗") ? Color.red : .secondary)
                    }
                }
            }
            AssistantSettings(state: state)
        }
        .onAppear {
            LocalModelCard.showIfNeeded()
            guard !keysLoaded else { return }
            anthropicAPIKey = Secrets.value("anthropicAPIKey")
            openAIKey = Secrets.value("openAIKey")
            geminiKey = Secrets.value("geminiKey")
            customAPIKey = Secrets.value("customAPIKey")
            keysLoaded = true
        }
        // Saved as typed, like the preference fields around them. Gated on
        // the load having happened, so the empty initial values can never be
        // written over a key that exists.
        .onChange(of: customBaseURL) { _, _ in scheduleLocalRefresh() }
        .onChange(of: customFast) { _, _ in scheduleLocalRefresh() }
        .onChange(of: customSmart) { _, _ in scheduleLocalRefresh() }
        .onChange(of: chosenID) { _, _ in
            // A model picked here outranks a step-down Griasa made on its own.
            // A download of the model picked before stops.
            Task { await LocalModelSetup.shared.modelPickedByPerson() }
        }
        .onChange(of: preferredEngine) { _, _ in Task { await LocalModelSetup.shared.enginePreferenceChanged() } }
        .onChange(of: providerRaw) { _, _ in Task { await LocalModelSetup.shared.providerChanged() } }
        .onChange(of: anthropicAPIKey) { _, new in if keysLoaded { Secrets.set("anthropicAPIKey", new) } }
        .onChange(of: openAIKey) { _, new in if keysLoaded { Secrets.set("openAIKey", new) } }
        .onChange(of: geminiKey) { _, new in if keysLoaded { Secrets.set("geminiKey", new) } }
        .onChange(of: customAPIKey) { _, new in if keysLoaded { Secrets.set("customAPIKey", new) } }
    }

    private func scheduleLocalRefresh() {
        localRefreshDebounce?.cancel()
        localRefreshDebounce = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            // Status only: no catch-up against a half-typed model name.
            await LocalModelSetup.shared.refresh(.typing)
        }
    }

    /// Detection line for CLI providers — found (with path) or an install hint.
    @ViewBuilder
    private func cliStatus(path: String?, installHint: String) -> some View {
        if let path {
            Label {
                Text("Found: \(path)").font(.caption).foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        } else {
            Label {
                Text(installHint).font(.caption)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }

    /// Settings → AI & Actions → Local model: what is set up, and the
    /// overrides for people who know what a model is. Model and engine names
    /// are allowed here; the consent card avoids them.
    @ViewBuilder
    private var localModelSection: some View {
        let memoryGB = Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824)
        Section("Local model") {
            switch localSetup.state {
            case .ready(.userServer, _, _):
                Text("Using your own server").foregroundStyle(.secondary)
            case .ready(let engine, _, let name):
                if let silent = localSetup.notAnswering {
                    Text(ProviderDefault.notAnsweringAdvice(storedEngine: silent.rawValue))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Ready · \(name) · \(engineLabel(engine))").foregroundStyle(.secondary)
                }
            case .downloading(let p):
                Text(localSetup.waitingForNetwork ? "Waiting for the network… \(p)%" : localSetup.resuming ? "Resuming download… \(p)%" : "Downloading… \(p)%")
                    .foregroundStyle(.secondary)
            case .installing:
                Text("Installing…").foregroundStyle(.secondary)
            case .needsConsent, .noSpace:
                HStack {
                    Text("Not set up").foregroundStyle(.secondary)
                    Button("Set up…") { HubController.shared.open(.localModel) }
                }
            case .failed(let message):
                Text(message).font(.caption).foregroundStyle(.secondary)
            case .checking:
                Text("Checking…").foregroundStyle(.secondary)
            }
            DisclosureGroup("Advanced") {
                Picker("Model", selection: $chosenID) {
                    Text("Automatic").tag("")
                    // A pinned (or organization-set) tier this Mac would not pick
                    // still needs a row, or the picker has nothing to show.
                    ForEach(pickerEntries(memoryGB: memoryGB), id: \.id) { entry in
                        Text("\(entry.displayName) — \(String(format: "%.1f GB", Double(entry.pinned.size) / 1e9))")
                            .tag(entry.id)
                    }
                }
                .disabled(policy.isLocked(LocalModelSetup.chosenIDKey))
                Picker("Engine", selection: $preferredEngine) {
                    Text("Auto").tag("")
                    Text("Ollama").tag(LocalEngine.ollama.rawValue)
                    Text("LM Studio").tag(LocalEngine.lmStudio.rawValue)
                    Text("Griasa").tag(LocalEngine.griasa.rawValue)
                }
                .disabled(policy.isLocked(LocalModelSetup.preferredEngineKey))
                Button("Remove model", role: .destructive) { localSetup.removeModel() }
                    .disabled(policy.isLocked(LocalModelSetup.chosenIDKey))
                if policy.isLocked(LocalModelSetup.chosenIDKey) || policy.isLocked(LocalModelSetup.preferredEngineKey) {
                    managedNote("Set by your organization.")
                }
                Text("Your own server (overrides everything above)")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("Base URL", text: $customBaseURL,
                          prompt: Text("http://localhost:11434/v1"))
                    .disabled(policy.isLocked("customBaseURL"))
                    .help("Any OpenAI-compatible endpoint. Ollama: http://localhost:11434/v1 · LM Studio: http://localhost:1234/v1")
                if policy.isLocked("customBaseURL") {
                    managedNote("The local endpoint is set by your organization.")
                }
                SecureField("API key (optional)", text: $customAPIKey)
                    .help("Leave empty for Ollama and LM Studio.")
            }
        }
    }

    private func pickerEntries(memoryGB: Int) -> [LocalModelEntry] {
        var entries = LocalModelCatalog.runnable(memoryGB: memoryGB)
        if let pinned = LocalModelCatalog.entry(id: chosenID), !entries.contains(where: { $0.id == pinned.id }) {
            entries.append(pinned)
        }
        return entries
    }

    private func engineLabel(_ engine: LocalEngine) -> String {
        switch engine {
        case .ollama: return "Ollama"
        case .lmStudio: return "LM Studio"
        case .griasa: return "Griasa"
        case .userServer: return "your server"
        }
    }

    /// Fast/smart fields with the provider's defaults as placeholders; empty
    /// means "use the default". After "Load model list", each field gets a
    /// picker of what the endpoint actually serves.
    @ViewBuilder
    private func modelFields(fast: Binding<String>, smart: Binding<String>,
                             fastLocked: Bool = false, smartLocked: Bool = false) -> some View {
        modelField("Fast model", text: fast, fallback: provider.defaultFastModel)
            .disabled(fastLocked)
        modelField("Smart model", text: smart, fallback: provider.defaultSmartModel)
            .disabled(smartLocked)
    }

    /// The picker shows what is in effect, so a saved cloud choice that a
    /// profile forbids reads as the local provider rather than as a blank.
    private var effectiveProviderBinding: Binding<String> {
        Binding(get: { provider.rawValue }, set: { providerRaw = $0 })
    }

    @ViewBuilder
    private func modelField(_ label: String, text: Binding<String>, fallback: String) -> some View {
        HStack {
            TextField(label, text: text, prompt: Text(fallback))
            if !availableModels.isEmpty {
                Menu {
                    ForEach(availableModels, id: \.self) { model in
                        Button(model) { text.wrappedValue = model }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 24)
            }
        }
    }

    private func runTest() {
        testing = true
        testResult = ""
        let selected = provider
        Task { @MainActor in
            testResult = await AIFormatter.test(provider: selected)
            testing = false
        }
    }

    private func loadModels() {
        // LLMConfig already resolves the base URL and key (incl. env
        // fallbacks) for every provider — no per-provider branching here.
        let config = LLMConfig.config(for: provider)
        let base = config.baseURL
        let key = config.apiKey
        testResult = ""
        Task { @MainActor in
            do {
                availableModels = try await AIFormatter.listModels(baseURL: base, apiKey: key)
                testResult = availableModels.isEmpty
                    ? "✗ The endpoint returned no models."
                    : "✓ \(availableModels.count) models loaded — use the pickers next to the fields."
            } catch {
                availableModels = []
                testResult = "✗ \(error.localizedDescription)"
            }
        }
    }
}

private struct CaptureSettings: View {
    // Keys and defaults mirror CaptureAction.storageKey / .defaultHotkey.
    @AppStorage("captureRemindHotkey") private var remindHotkey = "ctrl+opt+cmd+r"
    @AppStorage("captureOCRHotkey") private var ocrHotkey = "ctrl+opt+cmd+o"
    @AppStorage("captureReplyHotkey") private var replyHotkey = "ctrl+opt+cmd+y"

    var body: some View {
        SettingsTab {
            Section("Capture actions (work in any app)") {
                HotkeyField(label: "⏰ Remind me", stored: $remindHotkey, fallback: "ctrl+opt+cmd+r")
                HotkeyField(label: "🔤 OCR region", stored: $ocrHotkey, fallback: "ctrl+opt+cmd+o")
                HotkeyField(label: "💬 Draft reply", stored: $replyHotkey, fallback: "ctrl+opt+cmd+y")
                Text("Remind me uses your text selection, or lets you drag a screen region if nothing is selected. OCR region and Draft reply screenshot the screen and read it with on-device text recognition. Set a modifier to “None” to disable a hotkey.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Reminders") {
                LabeledContent("Apple Reminders access") {
                    Image(systemName: Permissions.remindersGranted ? "checkmark.circle.fill" : "xmark.circle")
                        .foregroundStyle(Permissions.remindersGranted ? .green : .orange)
                }
                Text("“Remind me” creates reminders in the Reminders app, so they sync to your iPhone and Watch. You'll be asked to grant access the first time; Griasa uses it only to add the reminders you ask for, and — when Settings → iPhone → Reminders is on — to keep its own list “Griasa” in step. This is the one permission the feature itself needs — every other Capture action works without it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Convenience extra: when a reminder is captured in a browser, macOS asks once per browser for Automation access so Griasa can attach the page's address (with a jump-to-text link) to the reminder. Decline it and reminders work exactly the same — they just won't link back to the page. Other apps need nothing: the source app and window are noted automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Clipboard") {
                Text("Run any prompt preset on the current clipboard from the menu bar → “Run on clipboard”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The iPhone side: an iCloud Drive folder the phone drops notes and
/// recordings into, and the "Griasa" list in Reminders.
private struct PhoneSettings: View {
    @ObservedObject private var inbox = PhoneInboxWatcher.shared
    @ObservedObject private var reminders = ReminderSyncController.shared
    @AppStorage(PhoneInboxWatcher.enabledKey) private var inboxOn = false
    @AppStorage(ReminderSyncController.enabledKey) private var remindersOn = false

    var body: some View {
        SettingsTab {
            Section("Notes and recordings from iPhone") {
                Toggle("Take notes and recordings from iCloud Drive", isOn: Binding(
                    get: { inboxOn }, set: { on in Task { await inbox.setEnabled(on) } }))
                    .help("Griasa watches iCloud Drive → Griasa → Inbox. A text file becomes a note, a recording is turned into text on this Mac; either is filed as a meeting, so the promises in it land in Commitments. Read files move to Inbox → Imported.")
                if let problem = inbox.problem {
                    Text(problem).font(.caption).foregroundStyle(.red)
                }
                if !inboxOn {
                    Text("Dictate in the car; it is waiting on the Mac as a meeting. No iPhone app is needed: whatever lands in iCloud Drive → Griasa → Inbox is filed as a meeting, and recordings are transcribed on this Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if inboxOn {
                    if let working = inbox.working {
                        Text("Reading \(working)…").font(.caption).foregroundStyle(.secondary)
                    } else if let last = inbox.lastImported {
                        Text("Last: \(last)").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Show the Inbox folder") { NSWorkspace.shared.activateFileViewerSelecting([inbox.folder]) }
                    Text("""
                    On the iPhone, three ways in:
                    • Dictate, hands-free: in Shortcuts make “Griasa note” with two actions — Dictate Text, then Save File to iCloud Drive/Griasa/Inbox (Ask Where to Save off). In the car: “Hey Siri, Griasa note”.
                    • A voice memo: Share → Save to Files → iCloud Drive → Griasa → Inbox.
                    • A recorded call: in Notes, open the recording, Share → Save to Files → the same folder.
                    """)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            Section("Reminders") {
                Toggle("Keep my promises in Reminders", isOn: Binding(
                    get: { remindersOn }, set: { on in Task { await reminders.setEnabled(on) } }))
                    .help("Your promises with a date go to the list “Griasa” in Reminders, so they are on the iPhone and the Watch. Tick one there and it closes here; close it here and it is ticked there. Overdue promises older than a week are left off.")
                if let problem = reminders.problem {
                    Text(problem).font(.caption).foregroundStyle(.red)
                }
                if !remindersOn {
                    Text("Your dated promises on the iPhone, Watch and CarPlay, both ways: a \"Griasa\" list in Apple Reminders. Tick one there and it closes here; close it here and it is ticked there.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if remindersOn {
                    if let last = reminders.lastSync {
                        Text("In step \(last.formatted(.relative(presentation: .named))).")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Anything added to the list becomes a promise too — in the car: “Hey Siri, add send Ivan the deck to my Griasa list”.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct ProjectsSettings: View {
    @ObservedObject private var store = ProjectStore.shared
    @ObservedObject private var history = HistoryStore.shared
    @AppStorage("captureAskProjectHotkey") private var askHotkey = "ctrl+opt+cmd+p"
    @State private var editing: Project.ID?

    var body: some View {
        SettingsTab {
            Section("Projects") {
                ForEach($store.projects) { $project in
                    DisclosureGroup(isExpanded: Binding(
                        get: { editing == project.id },
                        set: { editing = $0 ? project.id : nil }
                    )) {
                        TextField("Name", text: $project.name)
                        TextField("Emoji", text: $project.emoji)
                        TextField("What belongs here (guides auto-categorization)",
                                  text: $project.about, axis: .vertical)
                        ForEach(project.sourceFolders, id: \.self) { path in
                            HStack {
                                Text(path)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button {
                                    $project.wrappedValue.sourceFolders.removeAll { $0 == path }
                                } label: {
                                    Image(systemName: "minus.circle")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        Button {
                            addSourceFolder(to: $project)
                        } label: {
                            Label("Add source folder…", systemImage: "folder.badge.plus")
                        }
                        Button(role: .destructive) { store.delete(project) } label: {
                            Label("Delete project (entries move to Inbox)", systemImage: "trash")
                        }
                    } label: {
                        Text("\(project.emoji)  \(project.name)")
                    }
                }
                Button { store.add() } label: { Label("Add project", systemImage: "plus") }
                Text("New dictations, meetings, and captures are filed automatically by your AI model using each project's name and description. Each project mirrors its entries as Markdown in Documents/Griasa/Projects.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Ask Project") {
                HotkeyField(label: "🗂 Ask project", stored: $askHotkey, fallback: "ctrl+opt+cmd+p")
                Text("Opens a window where your AI model answers questions using the project's entries plus the source folders above as context.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("History") {
                Button("Categorize existing history") { history.categorizeAll() }
                if let status = history.categorizeStatus {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Projects folder") {
                    Button("Open") {
                        try? FileManager.default.createDirectory(
                            at: ProjectFiles.root, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(ProjectFiles.root)
                    }
                }
            }
        }
    }

    private func addSourceFolder(to project: Binding<Project>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Attach"
        guard panel.runModal() == .OK else { return }
        let existing = Set(project.wrappedValue.sourceFolders)
        project.wrappedValue.sourceFolders
            .append(contentsOf: panel.urls.map(\.path).filter { !existing.contains($0) })
    }
}

private struct SnippetsSettings: View {
    @ObservedObject private var store = SnippetStore.shared
    @State private var editing: Snippet.ID?

    @AppStorage("snippetExpansionEnabled") private var expansionEnabled = true
    @AppStorage("meetLink") private var meetLink = ""
    @AppStorage("snippetWorkStart") private var workStart = 10
    @AppStorage("snippetWorkEnd") private var workEnd = 18
    @AppStorage("snippetMinSlotMinutes") private var minSlot = 30
    @AppStorage("snippetWeekdaysOnly") private var weekdaysOnly = true

    var body: some View {
        SettingsTab {
            Section("Snippets") {
                Toggle("Expand abbreviations while typing", isOn: $expansionEnabled)
                    .help("Type an abbreviation (e.g. \";meet\") in any app and it expands in place. Off = snippets stay available from the menu bar.")
                LabeledContent("Ask AI inline") {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Type \(SnippetExpander.askOpener) your question \(SnippetExpander.askCloser) in any app — the whole thing is replaced by the answer.")
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Built in, so it needs no snippet of its own. Needs an AI provider; Escape or moving the caret cancels.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach($store.snippets) { $snippet in
                    DisclosureGroup(isExpanded: Binding(
                        get: { editing == snippet.id },
                        set: { editing = $0 ? snippet.id : nil }
                    )) {
                        TextField("Name", text: $snippet.name)
                        TextField("Abbreviation", text: $snippet.abbreviation,
                                  prompt: Text(";something"))
                            .help("What you type to trigger the expansion. Start with a character that never appears mid-word, like \";\". Leave empty for menu-only snippets.")
                        Toggle("Enabled", isOn: $snippet.enabled)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Template").font(.caption).foregroundStyle(.secondary)
                            TextEditor(text: $snippet.template)
                                .font(.callout)
                                .frame(height: 70)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.quaternary))
                        }
                        Button(role: .destructive) { store.delete(snippet) } label: {
                            Label("Delete snippet", systemImage: "trash")
                        }
                    } label: {
                        HStack {
                            Text(snippet.name)
                                .foregroundStyle(snippet.enabled ? .primary : .secondary)
                            Spacer()
                            Text(snippet.abbreviation)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button { store.add() } label: { Label("Add snippet", systemImage: "plus") }
                Text("Placeholders resolved at insert time: {date} {date+3d} {time} {time+2h} {clipboard} {meetlink} {slot} {slots:3} {commitments} {commitments:mine} {commitments:theirs} {ai: instruction}. They nest — {ai: Summarize in 3 bullets: {clipboard}} rewrites whatever you copied, right where you're typing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Meeting link — {meetlink}") {
                TextField("My meeting room", text: $meetLink,
                          prompt: Text("https://meet.google.com/xxx-xxxx-xxx"))
                    .help("Your permanent Zoom Personal Meeting Room or reusable Google Meet link. {meetlink} pastes it into proposals.")
            }

            Section("Free time — {slot}") {
                Stepper("Workday starts at \(workStart):00", value: $workStart, in: 0...23)
                Stepper("Workday ends at \(workEnd):00", value: $workEnd, in: 1...24)
                Picker("Minimum slot", selection: $minSlot) {
                    Text("30 min").tag(30)
                    Text("45 min").tag(45)
                    Text("1 hour").tag(60)
                }
                Toggle("Weekdays only", isOn: $weekdaysOnly)
                Text("{slot} reads your calendars (read-only, asked on first use) and proposes the nearest gap in the next 7 days. Without Calendar access, every other snippet still works.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// What assistants and the search model may do with Griasa: the MCP endpoint,
/// the switch that lets assistants add to it, and search by meaning. Shown in
/// the AI & Actions tab, with the rest of the AI settings.
private struct AssistantSettings: View {
    @ObservedObject var state: AppState
    @State private var tokenCopied = false
    @ObservedObject private var mcp = MCPServer.shared
    @ObservedObject private var search = SemanticSearch.shared
    /// "Let assistants add to Griasa": the one switch for both MCP write tools
    /// and the local HTTP endpoint. An organisation can only close it; when its
    /// profile says no the switch is locked off, and when it says yes the
    /// person still decides.
    @ViewBuilder private var addToGriasa: some View {
        let policy = ManagedPolicy.live
        let key = ManagedPolicy.conversationIngestEnabledKey
        let forcedOff = policy.isLocked(key) && !policy.conversationIngestAllowed
        // Closed by an organisation: the switch reads off, whatever was saved.
        let closed = forcedOff || !policy.conversationsEnabled || policy.mcpForcedOff
        Toggle("Let assistants add to Griasa",
               isOn: Binding(get: { state.assistantsMayAdd && !closed },
                             set: { state.assistantsMayAdd = $0; tokenCopied = false }))
            .disabled(closed)
        if closed {
            managedNote("Set by your organization.")
        } else if policy.isLocked(key) {
            managedNote("Allowed by your organization.")
        }
        Text("Added chats wait for your review in the Conversations tab. A proposal that a promise is done lands in Looks done, for you to confirm. Nothing is changed or deleted.")
            .font(.caption).foregroundStyle(.secondary)
        if AssistantWrites.isOpen(userSwitch: state.assistantsMayAdd, policy: policy) {
            if mcp.isRunning {
                LabeledContent("Conversations endpoint", value: mcp.ingestEndpoint).font(.caption)
                HStack {
                    Button(tokenCopied ? "Copied" : "Copy token") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(mcp.ingestToken(), forType: .string)
                        tokenCopied = true
                    }
                    Button("Rotate token") { mcp.rotateIngestToken(); tokenCopied = false }
                        .help("Invalidates the token already handed out")
                }
                Text("POST a chat as JSON with the header Authorization: Bearer <token>. The token is kept in your keychain and is separate from the assistant token above.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let error = mcp.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
            } else {
                Text("Starting…").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// The optional search model: download, progress, a switch to pause it,
    /// and removal, which also deletes the index built with it.
    @ViewBuilder private var searchByMeaning: some View {
        let allowed = search.allowed
        switch search.state {
        case .notDownloaded:
            HStack {
                Text("Off — searches match words").foregroundStyle(.secondary)
                Spacer()
                Button("Download model (634 MB)") { search.downloadModel() }
                    .disabled(!allowed)
            }
        case .downloading(let percent):
            HStack {
                ProgressView(value: Double(percent), total: 100)
                Text("\(percent)%").font(.caption).monospacedDigit()
                Button("Cancel") { search.cancelDownload() }
            }
        case .indexing(let done, let total):
            HStack {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                Text("Indexing meetings \(done) of \(total)").font(.caption).monospacedDigit()
            }
        case .ready(let meetings):
            Text("Ready · \(meetings) meetings indexed").foregroundStyle(.secondary)
        case .off:
            Text("Paused — searches match words").foregroundStyle(.secondary)
        case .failed(let message):
            HStack {
                Text(message).font(.caption).foregroundStyle(.red)
                Button("Try again") { search.downloadModel() }.disabled(!allowed)
            }
        }
        if EmbeddingServer.isDownloaded {
            Toggle("Search by meaning", isOn: Binding(get: { search.userOn && allowed },
                                                      set: { search.userOn = $0 }))
                .disabled(!allowed)
            Button("Remove model and index", role: .destructive) { search.removeModel() }
        }
        if !allowed { managedNote("Turned off by your organization.") }
        Text("A local model (bge-m3) lets assistants find meetings by what was meant, across Russian, Ukrainian and English, not only by the words typed. It runs on this Mac; meeting text and the index built from it stay here.")
            .font(.caption).foregroundStyle(.secondary)
    }

    var body: some View {
        Group {
            Section("AI assistants (MCP)") {
                Toggle("Let assistants on this Mac read Griasa", isOn: $state.mcpEnabled)
                    .disabled(ManagedPolicy.live.isLocked("mcpEnabled"))
                if ManagedPolicy.live.isLocked("mcpEnabled") {
                    managedNote(state.mcpEnabled ? "Turned on by your organization."
                                                 : "Turned off by your organization.")
                }
                if state.mcpEnabled {
                    if mcp.isRunning {
                        LabeledContent("Endpoint", value: mcp.endpoint)
                            .font(.caption)
                        HStack {
                            Button("Add to Claude Desktop") { mcp.installInClaudeDesktop() }
                                .disabled(mcp.isInstalling)
                                .help("Builds a Griasa extension and opens it in Claude Desktop, which asks you to confirm")
                            Button("Copy client configuration") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(mcp.clientConfiguration, forType: .string)
                            }
                            Button("New token") { mcp.rotateToken() }
                                .help("Invalidates any configuration already handed out")
                        }
                        if let message = mcp.lastInstallMessage {
                            Text(message).font(.caption).foregroundStyle(.red)
                        }
                    } else if let error = mcp.lastError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    } else {
                        Text("Starting…").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Claude Desktop installs in one click with Add to Claude Desktop; Claude Code, "
                   + "Codex and anything else speaking MCP use the copied configuration. Either "
                   + "can then ask what was promised, by whom, and what the next meeting is about. Reachable only from "
                   + "this Mac, and only with the token.\n\nWorth knowing: audio still never "
                   + "leaves your machine, but whatever an assistant reads goes wherever that "
                   + "assistant sends its context. Summaries and promises are separate from "
                   + "transcripts for exactly this reason — asking about commitments cannot pull "
                   + "months of conversation into a cloud model by accident.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                addToGriasa
            }
            Section("Search by meaning") {
                searchByMeaning
            }
        }
    }
}

private struct SystemSettings: View {
    @ObservedObject var state: AppState
    @ObservedObject private var stats = UsageStats.shared

    var body: some View {
        SettingsTab {
            Section("Permissions") {
                PermissionsList()
            }

            Section("Updates") {
                LabeledContent("Version", value: AppInfo.version)
                if UpdateChecker.isConfigured {
                    Button("Check for Updates…") {
                        Task { await UpdateChecker.check(userInitiated: true) }
                    }
                    Text(UpdateChecker.install == .direct
                         ? "Griasa checks the GitHub Releases page once a day while it runs, never during a recording. Nothing is sent — it only reads the latest version number."
                         : "Griasa checks the GitHub Releases page once a day while it runs, never during a recording. It was installed with Homebrew, so an update runs “brew upgrade --cask griasa” in Terminal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Update checks activate once a GitHub repository is set in BuildConfig.swift (updateRepo).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Support") {
                if let summary = stats.summary {
                    Text(summary)
                        .foregroundStyle(.secondary)
                }
                if SupportLinks.canSendFeedback {
                    Button("Send Feedback…") { SupportLinks.sendFeedback(topic: .settings) }
                        .help("Opens a mail draft with your app and macOS version pre-filled.")
                }
                if SupportLinks.canDonate {
                    Button("♥ Support Griasa") { SupportLinks.openDonate() }
                }
                Button("Open Welcome Guide") { HubController.shared.open(.welcome) }
            }
        }
    }

    private func permissionRow(_ name: String, granted: Bool, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(name) {
                Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(granted ? .green : .orange)
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Every access Griasa uses, what it is for, and where it stands — checked
/// again every few seconds while the list is open, so an answer given in
/// System Settings shows up here without reopening the window.
private struct PermissionsList: View {
    @State private var statuses: [Access: Access.Status] = [:]
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        ForEach(Access.allCases) { access in
            VStack(alignment: .leading, spacing: 2) {
                LabeledContent(access.name) {
                    HStack(spacing: 8) {
                        switch statuses[access] {
                        case .granted:
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        case .notAsked:
                            Button("Allow…") { Task { await access.request(); await refresh() } }
                        case .denied:
                            Button("Open Settings") { Task { await access.request(); await refresh() } }
                            Image(systemName: "xmark.circle").foregroundStyle(.orange)
                        case nil:
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                Text(access.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Text("Each permission unlocks only the features listed next to it — nothing else stops working if you decline one. Browsers are asked separately, the first time “Remind me” links a reminder to a page.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .task { await refresh() }
            .onReceive(tick) { _ in Task { await refresh() } }
    }

    private func refresh() async {
        var next: [Access: Access.Status] = [:]
        for access in Access.allCases { next[access] = await access.status() }
        statuses = next
    }
}

/// Modifier-preset picker + single-letter field, stored as "ctrl+opt+cmd+s".
private struct HotkeyField: View {
    let label: String
    @Binding var stored: String
    let fallback: String

    private static let modifierPresets: [(id: String, display: String)] = [
        ("", "None"),
        ("ctrl+opt+cmd", "⌃⌥⌘"),
        ("opt+cmd", "⌥⌘"),
        ("ctrl+opt", "⌃⌥"),
        ("ctrl+cmd", "⌃⌘"),
        ("shift+opt+cmd", "⇧⌥⌘"),
        ("ctrl+shift+cmd", "⌃⇧⌘"),
    ]

    private var parts: (mods: String, key: String) {
        let pieces = stored.lowercased().split(separator: "+").map(String.init)
        if pieces.count >= 2 {
            return (pieces.dropLast().joined(separator: "+"), pieces.last!)
        }
        // Empty / unset — default key letter comes from the fallback if any.
        let f = fallback.split(separator: "+").map(String.init)
        return ("", f.last ?? "s")
    }

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 6) {
                Picker("", selection: Binding(
                    get: { parts.mods },
                    set: { stored = $0.isEmpty ? "" : "\($0)+\(parts.key)" }
                )) {
                    ForEach(Self.modifierPresets, id: \.id) { preset in
                        Text(preset.display).tag(preset.id)
                    }
                }
                .labelsHidden()
                .frame(width: 110)

                TextField("", text: Binding(
                    get: { parts.key.uppercased() },
                    set: { newValue in
                        if let last = newValue.lowercased().last(where: { $0.isLetter || $0.isNumber }),
                           !parts.mods.isEmpty {
                            stored = "\(parts.mods)+\(last)"
                        }
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 40)
                .multilineTextAlignment(.center)
                .disabled(parts.mods.isEmpty)

                Text(KeyCombo.parse(stored)?.display ?? "—")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .frame(width: 60, alignment: .leading)
            }
        }
    }
}

/// The line under a setting an MDM profile controls. Without it, a picker that
/// will not move looks like a bug.
@ViewBuilder
func managedNote(_ text: String) -> some View {
    Label(text, systemImage: "building.2")
        .font(.caption)
        .foregroundStyle(.secondary)
}

private struct IdentifiedID: Identifiable { let id: UUID }

/// Edit sheet for one meeting template. Every change marks it edited.
private struct MeetingTemplateEditor: View {
    let id: UUID
    @ObservedObject private var store = MeetingTemplateStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var minText = ""
    @State private var maxText = ""
    @State private var problem: String?
    /// View-only identities so reordering keeps each row's text field in place.
    @State private var blockIDs: [UUID] = []

    private var index: Int? { store.templates.firstIndex { $0.id == id } }

    /// Applies a change; the store marks the template edited only when something changed.
    private func update(_ change: (inout MeetingTemplate) -> Void) {
        store.edit(id, change)
    }

    private func blockBinding(_ n: Int, _ keyPath: WritableKeyPath<MeetingTemplate.Block, String>) -> Binding<String> {
        Binding(
            get: { index.map { store.templates[$0].blocks.indices.contains(n) ? store.templates[$0].blocks[n][keyPath: keyPath] : "" } ?? "" },
            set: { new in
                if keyPath == \.heading, MeetingTemplate.isFrameHeading(new) {
                    problem = "\u{201C}\(new.trimmingCharacters(in: .whitespaces))\u{201D} is part of the fixed frame; pick another heading."
                    return
                }
                // An empty heading is kept while typing (a section without one is left out of the notes).
                let empty = keyPath == \.heading && new.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                problem = empty ? "A section needs a heading." : nil
                update { if $0.blocks.indices.contains(n) { $0.blocks[n][keyPath: keyPath] = new } }
            })
    }

    var body: some View {
        if let t = index.map({ store.templates[$0] }) {
            VStack(alignment: .leading, spacing: 10) {
                Form {
                    TextField("Name", text: Binding(get: { t.name }, set: { v in update { $0.name = v } }))
                    TextField("Emoji", text: Binding(get: { t.emoji }, set: { v in update { $0.emoji = v } }))
                    TextField("Title words (comma-separated)", text: $words)
                        .onChange(of: words) { _, v in
                            let list = v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                            update { $0.titleWords = list }
                        }
                    HStack {
                        TextField("Min other people", text: $minText)
                        TextField("Max other people", text: $maxText)
                    }
                    .onChange(of: minText) { _, v in update { $0.minOthers = Int(v.trimmingCharacters(in: .whitespaces)) } }
                    .onChange(of: maxText) { _, v in update { $0.maxOthers = Int(v.trimmingCharacters(in: .whitespaces)) } }
                    Toggle("Since last time", isOn: Binding(get: { t.sinceLastTime }, set: { v in update { $0.sinceLastTime = v } }))
                }
                Text("Sections").font(.headline)
                if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(blockIDs.enumerated()), id: \.element) { n, _ in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    TextField("Heading", text: blockBinding(n, \.heading))
                                    Button { blockIDs.swapAt(n, n - 1); update { $0.blocks.swapAt(n, n - 1) } } label: { Image(systemName: "arrow.up") }
                                        .disabled(n == 0)
                                    Button { blockIDs.swapAt(n, n + 1); update { $0.blocks.swapAt(n, n + 1) } } label: { Image(systemName: "arrow.down") }
                                        .disabled(n == t.blocks.count - 1)
                                    Button(role: .destructive) { blockIDs.remove(at: n); update { $0.blocks.remove(at: n) } } label: { Image(systemName: "trash") }
                                        .disabled(t.blocks.count <= 1)
                                }
                                TextField("Instruction", text: blockBinding(n, \.instruction), axis: .vertical)
                                    .lineLimit(2...5)
                            }
                        }
                    }
                }
                HStack {
                    Button { blockIDs.append(UUID()); update { $0.blocks.append(.init(heading: "New section", instruction: "What belongs here. \(MeetingTemplate.noInvention)")) } } label: {
                        Label("Add section", systemImage: "plus")
                    }
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
            .frame(width: 520, height: 560)
            .onAppear {
                words = t.titleWords.joined(separator: ", ")
                minText = t.minOthers.map(String.init) ?? ""
                maxText = t.maxOthers.map(String.init) ?? ""
                blockIDs = t.blocks.map { _ in UUID() }
            }
        } else {
            Text("This template no longer exists.").padding(40)
        }
    }
}
