import Foundation
import HQKit
import Observation

/// What the user sets and HQ remembers for them: the page's toggles, folds, filters and order, the zoom, the projects, the
/// tab Settings opens on. One Prefs value (`settings`), written at each change; each field is observed on its own.
@Observable final class Settings {
    /// Tasks' Backlog toggle: backlog tasks show, in place (2026-11-16, T-471); off by default.
    var showBacklog = false { didSet { save(\.showBacklog) } }
    /// Tasks' Done toggle: done tasks show, in place; off by default.
    var showDone = false { didSet { save(\.showDone) } }
    /// Sections folded to their header; the Backlog has its own.
    var folded: Set<PageSection> = [] { didSet { save(\.folded) } }
    /// The page's sections top to bottom (T-924, Settings › Appearance): the section bar, Tab and View's Show and Hide follow it.
    var sectionOrder = PageSection.allCases { didSet { save(\.sectionOrder) } }
    /// A note's card as wide as the sheet (T-523); off by default.
    var wideNotes = false { didSet { save(\.wideNotes) } }
    /// View › Zoom: every size scales with it. One of `Zoom.steps`.
    var zoom: CGFloat = 1 { didSet { save(\.zoom) } }
    /// What the Pull Requests' inbox lists (T-868).
    var prFilter = PRFilter.active { didSet { save(\.prFilter) } }
    /// Draft PRs in Reviews and Needs You: hidden by default (T-457).
    var reviewDrafts = false { didSet { save(\.reviewDrafts) } }
    /// How far back GitHub events notify, in days: what HQ catches up on after being off. Settings › GitHub.
    var githubLookback = AppModel.defaultLookback { didSet { save(\.githubLookback) } }
    /// Files and Artifacts shows pinned items only.
    var pinnedOnly = false { didSet { save(\.pinnedOnly) } }
    /// Tasks whose subtasks are hidden or shown by the user's choice, by key; a task not in it shows them.
    var fold: [Int: FoldMode] = [:] { didSet { save(\.fold) } }
    /// Stories whose filter is on: their tree shows only its Blocked and doing tasks, with the tasks above them (2026-11-12).
    var storyFilter: Set<Int> = [] { didSet { save(\.storyFilter) } }
    /// Colors the user picked, by "tag:name" or "project:name" (lowercased); the others follow their name.
    var labelColors: [String: String] = [:] { didSet { save(\.labelColors) } }
    /// Each project's folder and repositories, by its key.
    var projectLinks: [String: StoredProject] = [:] { didSet { save(\.projectLinks) } }
    /// Which projects the page shows (DESIGN.md §3, T-863): the toolbar's Projects menu, View › Projects, `hq project`.
    var projectFilter = ProjectFilter.all { didSet { save(\.projectFilter) } }
    /// Default's name in the Projects menu and Settings: what matches no project. Renaming it writes no note.
    var defaultProjectName = "Default" { didSet { save(\.defaultProjectName) } }
    /// The tab Settings reopens on.
    var settingsTab = SettingsTab.general { didSet { save(\.settingsTab) } }

    /// The model's part in a change (its menus, the zoom's fonts, the caches that read it), after it is saved.
    @ObservationIgnored var changed: ((PartialKeyPath<Settings>) -> Void)?
    /// Set once loaded: decoding a value writes nothing.
    @ObservationIgnored private var saves = false

    init() {}

    /// What was saved; the first launch of v22 reads the keys each setting had before (`init(legacy:)`) and saves them as one.
    static func load() -> Settings {
        let settings: Settings
        if let saved = Prefs.settings.value {
            settings = saved
        } else {
            settings = Settings(legacy: ())
            Prefs.settings.value = settings
        }
        settings.saves = true
        return settings
    }

    private func save(_ field: PartialKeyPath<Settings>) {
        guard saves else { return }
        Prefs.settings.value = self
        changed?(field)
    }

    /// From the keys before v22, each its own Prefs value. They stay for a return to v21, and go with this in v23.
    private init(legacy: Void) {
        showBacklog = Prefs.showBacklog.value
        showDone = Prefs.showDone.value
        folded = Prefs.folded.value
        sectionOrder = Prefs.sectionOrder.value
        wideNotes = Prefs.wideNotes.value
        zoom = Self.step(Prefs.zoom.value)
        prFilter = Prefs.prFilter.value
        reviewDrafts = Prefs.reviewDrafts.value
        githubLookback = Prefs.githubLookback.value
        pinnedOnly = Prefs.pinnedOnly.value
        fold = Prefs.fold.value
        storyFilter = Prefs.storyFilter.value
        labelColors = Prefs.labelColors.value
        projectLinks = Prefs.projectLinks.value
        projectFilter = Prefs.projectFilter.value
        defaultProjectName = Prefs.defaultProjectName.value
        settingsTab = Prefs.settingsTab.value
    }

    /// A zoom HQ offers, else 1.
    private static func step(_ stored: Double) -> CGFloat { Zoom.steps.contains(CGFloat(stored)) ? CGFloat(stored) : 1 }
}

/// Stored as plain values (raw values, sorted arrays), each read with its default when missing or unknown: a setting added
/// later, or one an older HQ never wrote, reads as its default.
extension Settings: Codable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case showBacklog, showDone, folded, sectionOrder, wideNotes, zoom, prFilter, reviewDrafts, githubLookback, pinnedOnly, fold
        case storyFilter, labelColors, projectLinks, projectFilter, defaultProjectName, settingsTab
    }

    convenience init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ type: Value.Type = Value.self) -> Value? { try? values.decodeIfPresent(type, forKey: key) }
        showBacklog = read(.showBacklog) ?? showBacklog
        showDone = read(.showDone) ?? showDone
        folded = Set((read(.folded, [String].self) ?? []).compactMap(PageSection.init(rawValue:)))
        sectionOrder = PageSection.ordered(read(.sectionOrder))
        wideNotes = read(.wideNotes) ?? wideNotes
        zoom = Self.step(read(.zoom) ?? 1)
        prFilter = read(.prFilter, String.self).flatMap(PRFilter.init(rawValue:)) ?? prFilter
        reviewDrafts = read(.reviewDrafts) ?? reviewDrafts
        githubLookback = read(.githubLookback) ?? githubLookback
        pinnedOnly = read(.pinnedOnly) ?? pinnedOnly
        fold = Dictionary(uniqueKeysWithValues: (read(.fold, [String: String].self) ?? [:]).compactMap { key, value in
            Int(key).flatMap { id in FoldMode(rawValue: value).map { (id, $0) } }
        })
        storyFilter = Set(read(.storyFilter, [Int].self) ?? [])
        labelColors = read(.labelColors) ?? labelColors
        projectLinks = read(.projectLinks) ?? projectLinks
        projectFilter = read(.projectFilter) ?? projectFilter
        defaultProjectName = read(.defaultProjectName) ?? defaultProjectName
        settingsTab = read(.settingsTab, String.self).flatMap(SettingsTab.init(rawValue:)) ?? settingsTab
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(showBacklog, forKey: .showBacklog)
        try values.encode(showDone, forKey: .showDone)
        try values.encode(folded.map(\.rawValue).sorted(), forKey: .folded)
        try values.encode(sectionOrder.map(\.rawValue), forKey: .sectionOrder)
        try values.encode(wideNotes, forKey: .wideNotes)
        try values.encode(Double(zoom), forKey: .zoom)
        try values.encode(prFilter.rawValue, forKey: .prFilter)
        try values.encode(reviewDrafts, forKey: .reviewDrafts)
        try values.encode(githubLookback, forKey: .githubLookback)
        try values.encode(pinnedOnly, forKey: .pinnedOnly)
        try values.encode(Dictionary(uniqueKeysWithValues: fold.map { (String($0.key), $0.value.rawValue) }), forKey: .fold)
        try values.encode(storyFilter.sorted(), forKey: .storyFilter)
        try values.encode(labelColors, forKey: .labelColors)
        try values.encode(projectLinks, forKey: .projectLinks)
        try values.encode(projectFilter, forKey: .projectFilter)
        try values.encode(defaultProjectName, forKey: .defaultProjectName)
        try values.encode(settingsTab.rawValue, forKey: .settingsTab)
    }
}
