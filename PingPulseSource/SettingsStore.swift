import Foundation
import SwiftUI

// MARK: - Sidebar layout models

enum SidebarItemRef: Codable, Hashable {
    case tab(String)          // AppTab rawValue
    case custom(UUID)         // CustomTab id

    var dragToken: String {
        switch self {
        case .tab(let id): return "tab:\(id)"
        case .custom(let id): return "custom:\(id.uuidString)"
        }
    }

    static func fromToken(_ token: String) -> SidebarItemRef? {
        if token.hasPrefix("tab:") { return .tab(String(token.dropFirst(4))) }
        if token.hasPrefix("custom:"), let id = UUID(uuidString: String(token.dropFirst(7))) { return .custom(id) }
        return nil
    }
}

struct SidebarCollection: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var isCollapsed: Bool = false
    var isDefault: Bool = false
    var items: [SidebarItemRef] = []
}

enum CustomTabKind: String, Codable, CaseIterable, Identifiable {
    case website = "Website"
    case notes = "Notes"
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .website: return "globe"
        case .notes: return "note.text"
        }
    }
}

struct CustomTab: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var icon: String = "globe"
    var colorHex: String = "#3B82F6"
    var kind: CustomTabKind = .website
    var urlString: String = ""
    var note: String = ""
}

struct CustomTabEditorRequest: Identifiable {
    let id = UUID()
    var tab: CustomTab
    var isNew: Bool
}

// MARK: - Settings store

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    // Appearance
    @Published var themeID: String { didSet { defaults.set(themeID, forKey: Keys.theme); applyTheme() } }
    @Published var accentOverrideHex: String { didSet { defaults.set(accentOverrideHex, forKey: Keys.accent); applyTheme() } }
    @Published var glowEnabled: Bool { didSet { defaults.set(glowEnabled, forKey: Keys.glow); applyTheme() } }

    // Behavior
    @Published var rememberLastTab: Bool { didSet { defaults.set(rememberLastTab, forKey: Keys.rememberTab) } }
    @Published var lastSelection: String { didSet { defaults.set(lastSelection, forKey: Keys.lastSelection) } }
    @Published var toastEnabled: Bool { didSet { defaults.set(toastEnabled, forKey: Keys.toastEnabled) } }
    @Published var toastSeconds: Double { didSet { defaults.set(toastSeconds, forKey: Keys.toastSeconds) } }

    // Scanners
    @Published var pingSamples: Int { didSet { defaults.set(pingSamples, forKey: Keys.pingSamples) } }
    @Published var accessConcurrency: Int { didSet { defaults.set(accessConcurrency, forKey: Keys.accessConcurrency) } }
    @Published var dnsDomainCount: Int { didSet { defaults.set(dnsDomainCount, forKey: Keys.dnsDomainCount) } }

    // V2Ray client
    @Published var v2raySocksPort: Int { didSet { defaults.set(v2raySocksPort, forKey: Keys.socksPort) } }
    @Published var v2rayHTTPPort: Int { didSet { defaults.set(v2rayHTTPPort, forKey: Keys.httpPort) } }
    @Published var v2rayAutoTest: Bool { didSet { defaults.set(v2rayAutoTest, forKey: Keys.autoTest) } }
    @Published var v2rayBypassPrivate: Bool { didSet { defaults.set(v2rayBypassPrivate, forKey: Keys.bypassPrivate) } }
    @Published var v2rayAutoSelectFastest: Bool { didSet { defaults.set(v2rayAutoSelectFastest, forKey: Keys.autoFastest) } }
    @Published var openVPNPathOverride: String { didSet { defaults.set(openVPNPathOverride, forKey: Keys.openVPNPath) } }
    @Published var amneziaPathOverride: String { didSet { defaults.set(amneziaPathOverride, forKey: Keys.amneziaPath) } }

    // Sidebar layout
    @Published var layout: [SidebarCollection] { didSet { persistLayout() } }
    @Published var customTabs: [CustomTab] { didSet { persistCustomTabs() } }
    @Published var editorRequest: CustomTabEditorRequest? = nil

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let theme = "pp_set_theme"
        static let accent = "pp_set_accent"
        static let glow = "pp_set_glow"
        static let rememberTab = "pp_set_remember_tab"
        static let lastSelection = "pp_set_last_selection"
        static let toastEnabled = "pp_set_toast_enabled"
        static let toastSeconds = "pp_set_toast_seconds"
        static let pingSamples = "pp_set_ping_samples"
        static let accessConcurrency = "pp_set_access_concurrency"
        static let dnsDomainCount = "pp_set_dns_domain_count"
        static let socksPort = "pp_set_socks_port"
        static let httpPort = "pp_set_http_port"
        static let autoTest = "pp_set_v2_autotest"
        static let bypassPrivate = "pp_set_v2_bypass_private"
        static let autoFastest = "pp_set_v2_auto_fastest"
        static let openVPNPath = "pp_set_openvpn_path"
        static let amneziaPath = "pp_set_amnezia_path"
        static let layout = "pp_set_sidebar_layout"
        static let customTabs = "pp_set_custom_tabs"
        static let layoutVersion = "pp_set_layout_version"
    }

    init() {
        themeID = defaults.string(forKey: Keys.theme) ?? "neon-night"
        accentOverrideHex = defaults.string(forKey: Keys.accent) ?? ""
        glowEnabled = defaults.object(forKey: Keys.glow) as? Bool ?? true
        rememberLastTab = defaults.object(forKey: Keys.rememberTab) as? Bool ?? true
        lastSelection = defaults.string(forKey: Keys.lastSelection) ?? "tab:dashboard"
        toastEnabled = defaults.object(forKey: Keys.toastEnabled) as? Bool ?? true
        toastSeconds = defaults.object(forKey: Keys.toastSeconds) as? Double ?? 3.4
        pingSamples = defaults.object(forKey: Keys.pingSamples) as? Int ?? 4
        accessConcurrency = defaults.object(forKey: Keys.accessConcurrency) as? Int ?? 24
        dnsDomainCount = defaults.object(forKey: Keys.dnsDomainCount) as? Int ?? 4
        v2raySocksPort = defaults.object(forKey: Keys.socksPort) as? Int ?? 10808
        v2rayHTTPPort = defaults.object(forKey: Keys.httpPort) as? Int ?? 10809
        v2rayAutoTest = defaults.object(forKey: Keys.autoTest) as? Bool ?? true
        v2rayBypassPrivate = defaults.object(forKey: Keys.bypassPrivate) as? Bool ?? true
        v2rayAutoSelectFastest = defaults.object(forKey: Keys.autoFastest) as? Bool ?? true
        openVPNPathOverride = defaults.string(forKey: Keys.openVPNPath) ?? ""
        amneziaPathOverride = defaults.string(forKey: Keys.amneziaPath) ?? ""

        if let data = defaults.data(forKey: Keys.customTabs),
           let decoded = try? JSONDecoder().decode([CustomTab].self, from: data) {
            customTabs = decoded
        } else {
            customTabs = []
        }
        if let data = defaults.data(forKey: Keys.layout),
           let decoded = try? JSONDecoder().decode([SidebarCollection].self, from: data),
           !decoded.isEmpty {
            layout = decoded
            if defaults.integer(forKey: Keys.layoutVersion) < 2 {
                migrateNewTabsIntoLayout()
                defaults.set(2, forKey: Keys.layoutVersion)
            }
        } else {
            layout = SettingsStore.defaultLayout()
            defaults.set(2, forKey: Keys.layoutVersion)
        }
        applyTheme()
    }

    // MARK: Theme

    func applyTheme() {
        let palette = ThemeCatalog.palette(id: themeID)
        Theme.apply(palette, accentHex: accentOverrideHex, glow: glowEnabled)
    }

    var palette: ThemePalette { ThemeCatalog.palette(id: themeID) }

    /// Changes whenever anything visual about the theme changes. Used to rebuild the UI tree.
    var appearanceKey: String {
        "\(themeID)|\(accentOverrideHex)|\(glowEnabled ? "1" : "0")"
    }

    // MARK: Default layout

    static func defaultLayout() -> [SidebarCollection] {
        var order: [String] = []
        var map: [String: [SidebarItemRef]] = [:]
        for tab in AppTab.allCases where tab != .settings {
            if map[tab.group] == nil {
                order.append(tab.group)
                map[tab.group] = []
            }
            map[tab.group]?.append(.tab(tab.rawValue))
        }
        return order.enumerated().map { idx, name in
            SidebarCollection(id: "default-\(idx)-\(name.lowercased().replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: "&", with: "and"))",
                              name: name, isCollapsed: false, isDefault: true, items: map[name] ?? [])
        }
    }

    /// Adds newly shipped tabs (Speedtest, Dove Score) to a saved layout once, without
    /// touching the user's collections, custom tabs or collapsed state.
    private func migrateNewTabsIntoLayout() {
        for tab in [AppTab.speedtest, .dove] {
            let item = SidebarItemRef.tab(tab.rawValue)
            if layout.contains(where: { $0.items.contains(item) }) { continue }
            if let idx = layout.firstIndex(where: { $0.name.uppercased() == tab.group.uppercased() }) {
                layout[idx].items.append(item)
            } else {
                layout.append(SidebarCollection(id: "default-new-\(tab.rawValue)", name: tab.group, isCollapsed: false, isDefault: true, items: [item]))
            }
        }
    }

    private func persistLayout() {
        if let data = try? JSONEncoder().encode(layout) {
            defaults.set(data, forKey: Keys.layout)
        }
    }

    private func persistCustomTabs() {
        if let data = try? JSONEncoder().encode(customTabs) {
            defaults.set(data, forKey: Keys.customTabs)
        }
    }

    // MARK: Lookups

    func builtinTitle(_ raw: String) -> String {
        AppTab(rawValue: raw)?.title ?? raw
    }

    func customTab(_ id: UUID) -> CustomTab? {
        customTabs.first(where: { $0.id == id })
    }

    func collectionID(containing item: SidebarItemRef) -> String? {
        layout.first(where: { $0.items.contains(item) })?.id
    }

    func collectionName(containing item: SidebarItemRef) -> String? {
        layout.first(where: { $0.items.contains(item) })?.name
    }

    func collectionName(for tab: AppTab) -> String {
        collectionName(containing: .tab(tab.rawValue)) ?? tab.group
    }

    var hiddenBuiltinTabs: [AppTab] {
        let visible = Set(layout.flatMap { $0.items })
        return AppTab.allCases.filter { $0 != .settings && !visible.contains(.tab($0.rawValue)) }
    }

    var hiddenCustomTabs: [CustomTab] {
        let visible = Set(layout.flatMap { $0.items })
        return customTabs.filter { !visible.contains(.custom($0.id)) }
    }

    func isVisible(_ item: SidebarItemRef) -> Bool {
        collectionID(containing: item) != nil
    }

    // MARK: Collection actions

    func toggleCollapse(_ collectionID: String) {
        guard let idx = layout.firstIndex(where: { $0.id == collectionID }) else { return }
        layout[idx].isCollapsed.toggle()
    }

    func addCollection(name: String) -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = clean.isEmpty ? "New Collection" : clean
        let id = "custom-col-\(UUID().uuidString.prefix(8))"
        layout.append(SidebarCollection(id: id, name: title, isCollapsed: false, isDefault: false, items: []))
        return id
    }

    func renameCollection(_ collectionID: String, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let idx = layout.firstIndex(where: { $0.id == collectionID }) else { return }
        layout[idx].name = clean
    }

    func closeCollection(_ collectionID: String) {
        layout.removeAll { $0.id == collectionID }
    }

    func moveCollection(_ collectionID: String, direction: Int) {
        guard let idx = layout.firstIndex(where: { $0.id == collectionID }) else { return }
        let target = idx + direction
        guard target >= 0 && target < layout.count else { return }
        layout.swapAt(idx, target)
    }

    // MARK: Item actions

    /// Moves a tab (built-in or custom) into another collection. Creates the item there if it was hidden.
    @discardableResult
    func moveItem(_ item: SidebarItemRef, toCollection targetID: String) -> Bool {
        guard let targetIdx = layout.firstIndex(where: { $0.id == targetID }) else { return false }
        if let fromIdx = layout.firstIndex(where: { $0.items.contains(item) }) {
            if layout[fromIdx].id == targetID { return false }
            layout[fromIdx].items.removeAll { $0 == item }
        }
        layout[targetIdx].items.append(item)
        layout[targetIdx].isCollapsed = false
        return true
    }

    func moveItemWithinCollection(_ item: SidebarItemRef, direction: Int) {
        guard let cIdx = layout.firstIndex(where: { $0.items.contains(item) }),
              let iIdx = layout[cIdx].items.firstIndex(of: item) else { return }
        let target = iIdx + direction
        guard target >= 0 && target < layout[cIdx].items.count else { return }
        layout[cIdx].items.swapAt(iIdx, target)
    }

    /// Hides a tab from the sidebar. Built-in tabs stay in the catalog; custom tabs stay saved.
    func hideItem(_ item: SidebarItemRef) {
        for i in layout.indices {
            layout[i].items.removeAll { $0 == item }
        }
    }

    func restoreBuiltinTab(_ tab: AppTab) {
        let item = SidebarItemRef.tab(tab.rawValue)
        guard !isVisible(item) else { return }
        if let idx = layout.firstIndex(where: { $0.isDefault }) {
            layout[idx].items.append(item)
        } else {
            layout.append(SidebarCollection(id: "default-\(tab.rawValue)", name: tab.group, isCollapsed: false, isDefault: true, items: [item]))
        }
    }

    func restoreCustomTab(_ id: UUID) {
        let item = SidebarItemRef.custom(id)
        guard !isVisible(item) else { return }
        if let last = layout.indices.last {
            layout[last].items.append(item)
            layout[last].isCollapsed = false
        } else {
            layout.append(SidebarCollection(id: "custom-col-mine", name: "My Tabs", isCollapsed: false, isDefault: false, items: [item]))
        }
    }

    // MARK: Custom tabs

    func addCustomTab(_ tab: CustomTab, toCollection targetID: String? = nil) {
        var newTab = tab
        if customTabs.contains(where: { $0.id == newTab.id }) {
            updateCustomTab(newTab)
            return
        }
        customTabs.append(newTab)
        let item = SidebarItemRef.custom(newTab.id)
        if let targetID, layout.contains(where: { $0.id == targetID }) {
            moveItem(item, toCollection: targetID)
        } else if let last = layout.indices.last {
            layout[last].items.append(item)
            layout[last].isCollapsed = false
        } else {
            let id = addCollection(name: "My Tabs")
            moveItem(item, toCollection: id)
        }
        newTab = tab
    }

    func updateCustomTab(_ tab: CustomTab) {
        guard let idx = customTabs.firstIndex(where: { $0.id == tab.id }) else { return }
        customTabs[idx] = tab
    }

    func deleteCustomTab(_ id: UUID) {
        hideItem(.custom(id))
        customTabs.removeAll { $0.id == id }
    }

    func updateNote(for id: UUID, note: String) {
        guard let idx = customTabs.firstIndex(where: { $0.id == id }) else { return }
        customTabs[idx].note = note
    }

    // MARK: Reset

    func restoreDefaultLayout() {
        layout = SettingsStore.defaultLayout()
    }

    func resetAppearance() {
        themeID = "neon-night"
        accentOverrideHex = ""
        glowEnabled = true
    }

    func resetBehavior() {
        rememberLastTab = true
        toastEnabled = true
        toastSeconds = 3.4
        pingSamples = 4
        accessConcurrency = 24
        dnsDomainCount = 4
        v2raySocksPort = 10808
        v2rayHTTPPort = 10809
        v2rayAutoTest = true
        v2rayBypassPrivate = true
        v2rayAutoSelectFastest = true
        openVPNPathOverride = ""
        amneziaPathOverride = ""
    }

    func resetEverything() {
        resetAppearance()
        resetBehavior()
        restoreDefaultLayout()
    }
}
