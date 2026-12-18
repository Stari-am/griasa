import SwiftUI
import AppKit

/// Remembered participant names, so recurring colleagues are one click away.
@MainActor
final class ParticipantRoster: ObservableObject {
    static let shared = ParticipantRoster()

    @Published var names: [String] = [] { didSet { save() } }
    /// The user's own display name — used to label the "You" (mic) track.
    @Published var myName: String {
        didSet { UserDefaults.standard.set(myName, forKey: "myDisplayName") }
    }

    private static let key = "participantRoster"

    init() {
        myName = UserDefaults.standard.string(forKey: "myDisplayName") ?? ""
        if let data = Self.storedData(),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            names = decoded
        }
    }

    /// UserDefaults normally, a file beside the other stores when they have been
    /// redirected: `GRIASA_STORE` cannot reach UserDefaults, and a roster of real
    /// colleagues appearing in a screenshot of invented ones is exactly the
    /// mistake this override exists to make impossible.
    private static func storedData() -> Data? {
        guard StoreRoot.isOverridden else { return UserDefaults.standard.data(forKey: key) }
        return try? Data(contentsOf: StoreRoot.file("roster.json"))
    }

    func remember(_ newNames: [String]) {
        for name in newNames where !name.isEmpty && !names.contains(name) {
            names.append(name)
        }
    }

    /// Case-insensitively, like every other name comparison in the app: the
    /// roster spelling and the spelling being removed come from different
    /// places and need not agree on capitals.
    func remove(_ name: String) {
        names.removeAll { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Part of the rename in `PersonStore.rename`; not meant to be called alone,
    /// or the roster disagrees with the history it came from. Deduplicates,
    /// because the new spelling may already be in the list.
    func rename(_ oldName: String, to newName: String) {
        var seen = Set<String>()
        names = names
            .map { $0.caseInsensitiveCompare(oldName) == .orderedSame ? newName : $0 }
            .filter { seen.insert($0.lowercased()).inserted }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(names) else { return }
        if StoreRoot.isOverridden {
            try? data.write(to: StoreRoot.file("roster.json"))
        } else {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

/// After a recording, asks which known people were on the call (plus any new
/// names). The chosen names are handed to Claude so it can attribute the
/// "Them" track to real speakers using conversational cues (self-intros,
/// people addressing each other by name) — content-based attribution, since
/// the two tracks are mic vs. everything-else, not per-speaker audio.
/// Runs the question as a hub tab. The completion always fires — Skip,
/// closing the tab, or closing the hub window all count as "no names" — so
/// the meeting pipeline never stalls waiting for an answer.
@MainActor
final class ParticipantsPrompt {
    static let shared = ParticipantsPrompt()
    private var completion: (([String], MeetingTemplate, Bool) -> Void)?

    /// Names already ticked when the question appears, and the event they came
    /// from. Worked out once, when the question is asked, rather than in the
    /// view: the view is rebuilt whenever anything on it changes, and a guess
    /// that recomputes would undo the user's own ticks as they made them.
    private(set) var preselected: [String] = []
    private(set) var preselectedFrom: String?

    /// The template pre-selected for the notes and the rule that chose it, from
    /// the same calendar event. Skip and closing the tab keep this pick.
    private(set) var pickedTemplate: MeetingTemplate = .general
    private(set) var pickReason: TemplatePick.Reason = .fallback
    /// False for imported notes: they are filed as they are, so no template is offered.
    private(set) var offersTemplate = true
    private var eventTitle: String?
    /// The recurring series of the overlapping event, nil when it does not repeat.
    private(set) var seriesKey: String?

    func ask(recording window: ClosedRange<Date>?, offersTemplate: Bool = true,
             completion: @escaping ([String], MeetingTemplate, Bool) -> Void) {
        self.completion = completion
        self.offersTemplate = offersTemplate
        preselected = []
        preselectedFrom = nil
        eventTitle = nil
        seriesKey = nil
        if let window, let event = Self.event(for: window) {
            eventTitle = event.title.isEmpty ? nil : event.title
            seriesKey = SinceLastTime.seriesKey(seriesID: event.seriesID, title: event.title)
            let names = MeetingAttendance.preselected(
                from: event, roster: PersonStore.shared.candidates)
            if !names.isEmpty {
                preselected = names
                preselectedFrom = event.title.isEmpty ? nil : event.title
            }
        }
        (pickedTemplate, pickReason) = autoPick(names: preselected)
        HubController.shared.open(.participants)
    }

    /// The calendar event a recording overlapped, if any.
    static func event(for window: ClosedRange<Date>) -> MeetingAttendance.Event? {
        MeetingAttendance.event(for: window, among: MeetingPrepWatcher.events(overlapping: window))
    }

    /// The pick when there is no question to ask: the calendar alone, so the
    /// count of people cannot decide it.
    static func calendarPick(for window: ClosedRange<Date>?)
        -> (template: MeetingTemplate, seriesKey: String?) {
        let event = window.flatMap { Self.event(for: $0) }
        let key = event.flatMap { SinceLastTime.seriesKey(seriesID: $0.seriesID, title: $0.title) }
        let title = event.flatMap { $0.title.isEmpty ? nil : $0.title }
        let store = MeetingTemplateStore.shared
        let pick = TemplatePick.pick(eventTitle: title, seriesKey: key, others: nil,
                                     seriesMemory: store.seriesMemory, templates: store.templates)
        return (pick.template, key)
    }

    /// The auto-pick for these ticked names. Nobody ticked means the count is
    /// unknown, not zero, so it does not decide anything.
    func autoPick(names: [String]) -> (template: MeetingTemplate, reason: TemplatePick.Reason) {
        let others = SinceLastTime.people(names, myName: ParticipantRoster.shared.myName).count
        let store = MeetingTemplateStore.shared
        return TemplatePick.pick(eventTitle: eventTitle, seriesKey: seriesKey,
                                 others: others == 0 ? nil : others,
                                 seriesMemory: store.seriesMemory, templates: store.templates)
    }

    /// `confirmed` is true only for Transcribe: pressing it confirms the template
    /// shown, so only then is it remembered for the series.
    func finish(_ names: [String], template: MeetingTemplate, confirmed: Bool) {
        HubController.shared.close(.participants)
        let done = completion
        completion = nil
        done?(names, template, confirmed)
    }

    func skip() { finish([], template: pickedTemplate, confirmed: false) }

    /// The line under the picker saying why this template was chosen.
    static func caption(for reason: TemplatePick.Reason) -> String? {
        switch reason {
        case .title(let title): return "from “\(title)”"
        case .series: return "same as last time"
        case .oneToOne: return "two people"
        case .fallback: return nil
        }
    }
}

struct WhoIsWhoView: View {
    @ObservedObject var roster: ParticipantRoster
    /// Names, template, and whether Transcribe (not Skip) was pressed.
    let onDone: ([String], MeetingTemplate, Bool) -> Void

    @ObservedObject private var templates = MeetingTemplateStore.shared
    @State private var selected: Set<String> = []
    @State private var templateID = MeetingTemplate.generalID
    @State private var pickReason: TemplatePick.Reason = .fallback
    /// Set once the user chooses a template; from then on ticking names no longer re-picks it.
    @State private var templateChosen = false
    @State private var newName = ""
    @State private var search = ""
    @State private var preselectedFrom: String?

    /// The roster, filtered by the search box. A name already ticked stays in
    /// the list whatever is typed: hiding a tick makes it invisible, and an
    /// invisible tick is a name on a transcript that nobody chose.
    private var visible: [String] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return roster.names }
        return roster.names.filter {
            $0.localizedCaseInsensitiveContains(query) || selected.contains($0)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Select who took part — Claude will label the transcript with their names instead of “Them”.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                TextField("Your name (for the mic track)", text: $roster.myName)
                    .textFieldStyle(.roundedBorder)
            }

            Divider()

            if roster.names.isEmpty {
                Text("No saved people yet — add the participants below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    TextField("Search", text: $search)
                        .textFieldStyle(.roundedBorder)
                    Text(selected.isEmpty ? "none selected"
                                          : "\(selected.count) selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let preselectedFrom {
                    Label("Ticked from “\(preselectedFrom)” in your calendar — check it.",
                          systemImage: "calendar")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if visible.isEmpty {
                            Text("Nobody matches “\(search)”.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(visible, id: \.self) { name in
                            Toggle(name, isOn: Binding(
                                get: { selected.contains(name) },
                                set: { on in
                                    if on { selected.insert(name) } else { selected.remove(name) }
                                }))
                        }
                    }
                }
                .frame(maxHeight: 180)
            }

            HStack {
                TextField("Add a name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addName)
                Button("Add", action: addName)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Spacer()
            if ParticipantsPrompt.shared.offersTemplate {
                templatePicker
            }
            Divider()
            HStack {
                Button("Skip") { onDone([], chosenTemplate, false) }
                Spacer()
                Button("Transcribe") {
                    let mine = roster.myName.trimmingCharacters(in: .whitespaces)
                    var all = Array(selected)
                    if !mine.isEmpty { all.insert(mine, at: 0) }
                    onDone(all, chosenTemplate, true)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(maxWidth: 440, maxHeight: 460)
        .onAppear {
            // Read once. The guess belongs to the question being asked, not to
            // every redraw — recomputing here would put back a tick the user had
            // just cleared.
            let prompt = ParticipantsPrompt.shared
            selected = Set(prompt.preselected)
            preselectedFrom = prompt.preselectedFrom
            templateID = prompt.pickedTemplate.id
            pickReason = prompt.pickReason
            templateChosen = false
        }
        .onChange(of: selected) { _, names in
            // Until the user picks a template, the pick follows who is ticked:
            // two people on the call is what makes it a 1-1.
            guard !templateChosen else { return }
            let pick = ParticipantsPrompt.shared.autoPick(names: Array(names))
            templateID = pick.template.id
            pickReason = pick.reason
        }
    }

    private var chosenTemplate: MeetingTemplate {
        templates.template(id: templateID) ?? ParticipantsPrompt.shared.pickedTemplate
    }

    private var templatePicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Notes template", selection: Binding(
                get: { templateID },
                set: { templateID = $0; templateChosen = true })) {
                ForEach(templates.templates) { t in
                    Text("\(t.emoji) \(t.name)").tag(t.id)
                }
            }
            if !templateChosen, let caption = ParticipantsPrompt.caption(for: pickReason) {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func addName() {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        roster.remember([trimmed])
        selected.insert(trimmed)
        newName = ""
    }
}
