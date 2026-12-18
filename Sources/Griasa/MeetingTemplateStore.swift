import Foundation

/// The user's meeting-template library. Shipped templates the user has not edited follow
/// the app (see `MeetingTemplate.merged`); edited and custom ones are kept as they are.
@MainActor
final class MeetingTemplateStore: ObservableObject {
    static let shared = MeetingTemplateStore()

    @Published var templates: [MeetingTemplate] { didSet { save() } }
    @Published private(set) var seriesMemory: [String: UUID] { didSet { saveSeries() } }

    private static let key = "meetingTemplates"
    private static let seriesKey = "meetingTemplateSeries"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([MeetingTemplate].self, from: $0) } ?? []
        templates = MeetingTemplate.merged(stored: stored, shipped: MeetingTemplate.shippedSet)
        seriesMemory = defaults.data(forKey: Self.seriesKey)
            .flatMap { try? JSONDecoder().decode([String: UUID].self, from: $0) } ?? [:]
    }

    private let defaults: UserDefaults

    func template(id: UUID?) -> MeetingTemplate? {
        guard let id else { return nil }
        return templates.first { $0.id == id }
    }

    func remember(_ id: UUID, forSeries key: String) {
        guard !key.isEmpty, seriesMemory[key] != id else { return }
        seriesMemory[key] = id
    }

    /// Puts a shipped template back to the wording that ships; does nothing for a custom one.
    func reset(_ id: UUID) {
        guard let shipped = MeetingTemplate.shippedSet.first(where: { $0.id == id }),
              let i = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[i] = shipped
    }

    /// Applies a change from the editor. A change that leaves the template as it was
    /// (opening a template, saving it unchanged) does not mark it edited.
    func edit(_ id: UUID, _ change: (inout MeetingTemplate) -> Void) {
        guard let i = templates.firstIndex(where: { $0.id == id }) else { return }
        var t = templates[i]
        change(&t)
        guard t != templates[i] else { return }
        t.edited = true
        templates[i] = t
    }

    func add() -> UUID {
        let t = MeetingTemplate(id: UUID(), name: "New template", emoji: "📝", titleWords: [],
                                minOthers: nil, maxOthers: nil, sinceLastTime: true,
                                blocks: [.init(heading: "Notes", instruction: "What was said. \(MeetingTemplate.noInvention)")],
                                shipped: false, edited: true)
        templates.append(t)
        return t.id
    }

    func duplicate(_ id: UUID) -> UUID? {
        guard let src = template(id: id) else { return nil }
        var copy = src
        copy.id = UUID()
        copy.name = "\(src.name) copy"
        copy.shipped = false
        copy.edited = true
        templates.append(copy)
        return copy.id
    }

    /// Only custom templates can be deleted: a shipped one (General included) would come
    /// back on the next launch, so it offers Reset instead.
    func delete(_ id: UUID) {
        guard id != MeetingTemplate.generalID,
              !MeetingTemplate.shippedSet.contains(where: { $0.id == id }),
              template(id: id)?.shipped != true else { return }
        templates.removeAll { $0.id == id }
        seriesMemory = seriesMemory.filter { $0.value != id }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(templates) { defaults.set(data, forKey: Self.key) }
    }

    private func saveSeries() {
        if let data = try? JSONEncoder().encode(seriesMemory) { defaults.set(data, forKey: Self.seriesKey) }
    }
}
