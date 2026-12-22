import SwiftUI
import AppKit
import Combine
import CoreText

@MainActor
final class AppViewModel: ObservableObject {
    @Published var selectedTab: AppTab = .dashboard {
        didSet {
            if selectedCustomTabID != nil { selectedCustomTabID = nil }
            settings.lastSelection = "tab:\(selectedTab.rawValue)"
        }
    }
    @Published var selectedCustomTabID: UUID? = nil {
        didSet {
            if let id = selectedCustomTabID { settings.lastSelection = "custom:\(id.uuidString)" }
        }
    }
    @Published var toast: String? = nil
    @Published var isUltraGameModeActive: Bool = false
    @Published var ultraBusy: Bool = false
    @Published var didInitialLoad: Bool = false

    let settings = SettingsStore.shared
    let env = EnvironmentStore()
    let ping = PingLabService()
    let dns = DNSLabService()
    let access = AccessService()
    let vpn = VPNService()
    let v2ray = V2RayService()
    let hogs = HogService()
    let optimizer = OptimizerService()
    let game = GameService()
    let speedtest = SpeedtestService()
    let dis = DISService()

    private var toastTask: Task<Void, Never>?
    private var childCancellables = Set<AnyCancellable>()

    init() {
        // Views observe only the root view model. Forward every child service and settings change to it,
        // so scan, benchmark, theme and sidebar changes always redraw the screen.
        let children: [ObservableObjectPublisher] = [
            ping.objectWillChange, dns.objectWillChange, access.objectWillChange,
            vpn.objectWillChange, v2ray.objectWillChange, hogs.objectWillChange,
            optimizer.objectWillChange, game.objectWillChange, env.objectWillChange,
            settings.objectWillChange, dis.objectWillChange, speedtest.objectWillChange
        ]
        for child in children {
            child.sink { [weak self] _ in
                guard let self else { return }
                if Thread.isMainThread {
                    self.objectWillChange.send()
                } else {
                    DispatchQueue.main.async { self.objectWillChange.send() }
                }
            }.store(in: &childCancellables)
        }
        // Settings that change how the scanners work are applied after the value is stored.
        settings.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.syncSettings() }
            }
            .store(in: &childCancellables)
        syncSettings()
        restoreLastSelection()
    }

    private func syncSettings() {
        ping.batchCount = settings.pingSamples
        access.concurrency = settings.accessConcurrency
        let pool = DNSLabService.domainPool
        let n = min(max(settings.dnsDomainCount, 1), pool.count)
        dns.benchmarkDomains = Array(pool.prefix(n))
    }

    private func restoreLastSelection() {
        guard settings.rememberLastTab else { return }
        let sel = settings.lastSelection
        if sel.hasPrefix("custom:"), let id = UUID(uuidString: String(sel.dropFirst(7))), settings.customTab(id) != nil {
            selectedCustomTabID = id
            return
        }
        if sel.hasPrefix("tab:"), let tab = AppTab(rawValue: String(sel.dropFirst(4))) {
            selectedTab = tab
        }
    }

    // MARK: - Selection

    func select(tab: AppTab) {
        selectedCustomTabID = nil
        selectedTab = tab
        settings.lastSelection = "tab:\(tab.rawValue)"
    }

    func select(customTab id: UUID) {
        guard settings.customTab(id) != nil else { return }
        if selectedTab != .dashboard { selectedTab = .dashboard }
        selectedCustomTabID = id
        settings.lastSelection = "custom:\(id.uuidString)"
    }

    var currentCustomTab: CustomTab? {
        guard let id = selectedCustomTabID else { return nil }
        return settings.customTab(id)
    }

    var currentPageTitle: String {
        if let c = currentCustomTab { return c.title }
        return selectedTab.title
    }

    var currentPageSubtitle: String {
        if let id = selectedCustomTabID, let c = settings.customTab(id) {
            let col = settings.collectionName(containing: .custom(c.id)) ?? "My Tabs"
            return "\(col.uppercased()) · CUSTOM TAB"
        }
        return settings.collectionName(for: selectedTab).uppercased()
    }

    // MARK: - Toast

    func showToast(_ message: String) {
        guard settings.toastEnabled else { return }
        toastTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { toast = message }
        let ns = UInt64(max(0.8, settings.toastSeconds) * 1_000_000_000)
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: ns)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) { self?.toast = nil }
            }
        }
    }

    // MARK: - App actions

    func warmUp() async {
        guard !didInitialLoad else { return }
        didInitialLoad = true
        syncSettings()
        async let e: Void = env.refresh(includeGeo: true)
        async let o: Void = optimizer.refresh()
        async let d: Void = dns.refreshCurrentDNS()
        async let v: Void = v2ray.refreshEngines()
        _ = await (e, o, d, v)
    }

    func refreshEnvironment() async {
        await env.refresh(includeGeo: true)
        await optimizer.refresh()
        await dns.refreshCurrentDNS()
        showToast("Connection info refreshed.")
    }

    func toggleUltraGameMode() async {
        guard !ultraBusy else { return }
        ultraBusy = true
        if isUltraGameModeActive {
            let resumed = hogs.resumeAll()
            await optimizer.restoreAll()
            isUltraGameModeActive = false
            showToast("Game Mode deactivated. Resumed \(resumed) apps and restored network tweaks.")
        } else {
            await optimizer.optimizeAll()
            await hogs.refresh()
            let frozen = hogs.freezeAllHogs()
            isUltraGameModeActive = true
            let freed = formatRate(hogs.bandwidthHogs.reduce(0) { $0 + $1.totalRate })
            showToast("Ultra Game Mode active. Froze \(frozen) background apps (~\(freed) reclaimed).")
        }
        ultraBusy = false
    }

    /// Runs the access scan and the VPN scan at the same time, so total time is the slower of the two.
    func runFullScan() async {
        let targets = ProbeTarget.all
        select(tab: .access)
        async let a: Void = access.scan(targets: targets)
        async let b: Void = vpn.scanAll()
        _ = await (a, b)
        showToast("Full access and VPN scan complete.")
    }
}

@main
struct PingPulseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var vm = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(vm)
                .environmentObject(vm.env)
                .environmentObject(vm.settings)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1160, minHeight: 760)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 880)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.registerBundledFonts()
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    /// Registers the Dove design fonts (Fraunces, Space Grotesk, IBM Plex Sans, JetBrains Mono)
    /// from the app bundle. If a font is missing, SwiftUI falls back to the system font.
    static func registerBundledFonts() {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("fonts", isDirectory: true),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where ["ttf", "otf"].contains(f.pathExtension.lowercased()) {
            CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
