import SwiftUI

struct ContentView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var settings: SettingsStore

    private var pageKey: String {
        "\(vm.selectedTab.rawValue)|\(vm.selectedCustomTabID?.uuidString ?? "")"
    }

    var body: some View {
        ZStack(alignment: .top) {
            GlowBackground()
            HStack(spacing: 0) {
                SidebarView()
                    .frame(width: 244)
                VStack(spacing: 0) {
                    TopStatusBar()
                    Divider().overlay(Color.white.opacity(0.06))
                    ZStack {
                        tabContent
                            .id(pageKey)
                            .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .bottom)), removal: .opacity))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .clipped()
                }
            }
            if let toast = vm.toast {
                ToastView(message: toast)
                    .padding(.top, 18)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .background(Theme.bgDeep)
        .id(settings.appearanceKey)
        .task { await vm.warmUp() }
        .sheet(item: $settings.editorRequest) { req in
            CustomTabEditorSheet(tab: req.tab, isNew: req.isNew)
                .environmentObject(settings)
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        if let id = vm.selectedCustomTabID, settings.customTab(id) != nil {
            CustomTabView(tabID: id)
        } else {
            switch vm.selectedTab {
            case .dashboard: DashboardView()
            case .pingLab: PingLabView()
            case .dnsLab: DNSLabView()
            case .hogs: HogsView()
            case .speedtest: SpeedtestView().environmentObject(vm.speedtest)
            case .access: AccessView()
            case .vpn: VPNView()
            case .v2ray: V2RayView()
            case .dove: DoveView().environmentObject(vm.dis)
            case .gameLatency: GameLatencyView()
            case .reducers: ReducersView()
            case .tweaks: TweaksView()
            case .settings: SettingsView()
            }
        }
    }
}

struct ToastView: View {
    let message: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.green)
            Text(message)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color(red: 0.09, green: 0.12, blue: 0.19))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.45), radius: 18, y: 8)
        )
        .frame(maxWidth: 560)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var envStore: EnvironmentStore
    @EnvironmentObject var settings: SettingsStore

    @State private var renamingCollection: SidebarCollection? = nil
    @State private var renameText = ""
    @State private var showNewCollection = false
    @State private var newCollectionName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(settings.layout) { col in
                        collectionView(col)
                    }
                    if settings.layout.isEmpty {
                        Text("All collections are closed. Press + above → Restore Default Layout, or create a new collection.")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.faint)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                    }
                    addButtons
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }

            Spacer(minLength: 4)

            settingsRow
            bottomStatus
        }
        .background(Theme.sidebar.opacity(0.72))
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.white.opacity(0.055)).frame(width: 1)
        }
        .alert("Rename collection", isPresented: Binding(get: { renamingCollection != nil }, set: { if !$0 { renamingCollection = nil } })) {
            TextField("Collection name", text: $renameText)
            Button("Save") {
                if let c = renamingCollection { settings.renameCollection(c.id, to: renameText) }
                renamingCollection = nil
            }
            Button("Cancel", role: .cancel) { renamingCollection = nil }
        } message: {
            Text("Enter a new name for this tab collection.")
        }
        .alert("New collection", isPresented: $showNewCollection) {
            TextField("Collection name", text: $newCollectionName)
            Button("Create") {
                let clean = newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines)
                _ = settings.addCollection(name: clean.isEmpty ? "New Collection" : clean)
                newCollectionName = ""
            }
            Button("Cancel", role: .cancel) { newCollectionName = "" }
        } message: {
            Text("Create a custom collection. Then drag tabs into it or use a tab's right-click menu.")
        }
    }

    // MARK: Header

    private var brandHeader: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Theme.accentGradient)
                    .frame(width: 40, height: 40)
                    .shadow(color: Theme.accent.opacity(0.45), radius: 10, y: 4)
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Color(red: 0.02, green: 0.04, blue: 0.09))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("PingPulse")
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("NETWORK INTELLIGENCE")
                    .font(.system(size: 8, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.accent.opacity(0.85))
            }
            Spacer(minLength: 0)
            Menu {
                Button("New Collection…") { newCollectionName = ""; showNewCollection = true }
                Button("New Custom Tab…") { openNewCustomTab() }
                Divider()
                Button("Restore Default Layout") {
                    settings.restoreDefaultLayout()
                    vm.showToast("Default tab collections restored.")
                }
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Create a collection or custom tab, or restore the default layout")
        }
        .padding(.top, 42)
        .padding(.horizontal, 16)
        .padding(.bottom, 18)
    }

    private func openNewCustomTab() {
        let color = ["#3B82F6", "#14B8A6", "#8B5CF6", "#EC4899", "#F97316", "#22C55E"].randomElement() ?? "#3B82F6"
        settings.editorRequest = CustomTabEditorRequest(tab: CustomTab(title: "", icon: "globe", colorHex: color), isNew: true)
    }

    // MARK: Collections

    @ViewBuilder
    private func collectionView(_ col: SidebarCollection) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { settings.toggleCollapse(col.id) }
                } label: {
                    Image(systemName: col.isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Theme.faint)
                        .frame(width: 16, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(col.isCollapsed ? "Expand collection" : "Minimise collection")

                Text(col.name.uppercased())
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(col.isCollapsed ? Theme.faint : Theme.subtext)
                    .lineLimit(1)

                Text("\(col.items.count)")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Theme.faint)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.white.opacity(0.06), in: Capsule())

                Spacer(minLength: 0)

                Image(systemName: "ellipsis")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.faint.opacity(0.7))
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .contextMenu {
                Button("Rename…") { renamingCollection = col; renameText = col.name }
                Button("Move Collection Up") { settings.moveCollection(col.id, direction: -1) }
                Button("Move Collection Down") { settings.moveCollection(col.id, direction: 1) }
                Button(col.isCollapsed ? "Expand Collection" : "Minimise Collection") { settings.toggleCollapse(col.id) }
                Divider()
                Button(col.isDefault ? "Close Collection" : "Delete Collection", role: .destructive) {
                    closeCollection(col)
                }
            }

            if !col.isCollapsed {
                if col.items.isEmpty {
                    Text("Drag tabs here or right-click a tab → Move to…")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Theme.faint)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(col.items, id: \.self) { item in
                        sidebarRow(item, in: col)
                    }
                }
            }
        }
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.022))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.04), lineWidth: 1))
        )
        .dropDestination(for: String.self) { tokens, _ in
            var moved = false
            for t in tokens {
                if let ref = SidebarItemRef.fromToken(t), settings.moveItem(ref, toCollection: col.id) {
                    moved = true
                }
            }
            if moved { vm.showToast("Moved to \(col.name).") }
            return moved
        }
    }

    private func closeCollection(_ col: SidebarCollection) {
        withAnimation(.easeInOut(duration: 0.16)) { settings.closeCollection(col.id) }
        if let sel = vm.selectedCustomTabID, settings.customTab(sel) == nil {
            vm.select(tab: .dashboard)
        }
        vm.showToast(col.isDefault ? "Collection closed. Press + → Restore Default Layout to bring it back." : "Collection deleted. Its tabs are under Settings → Hidden tabs.")
    }

    @ViewBuilder
    private func sidebarRow(_ item: SidebarItemRef, in col: SidebarCollection) -> some View {
        switch item {
        case .tab(let raw):
            if let tab = AppTab(rawValue: raw), tab != .settings {
                SidebarItem(tab: tab, isSelected: vm.selectedTab == tab && vm.selectedCustomTabID == nil) {
                    vm.select(tab: tab)
                }
                .draggable(item.dragToken)
                .contextMenu {
                    Button("Move Up") { settings.moveItemWithinCollection(item, direction: -1) }
                    Button("Move Down") { settings.moveItemWithinCollection(item, direction: 1) }
                    Divider()
                    ForEach(settings.layout.filter { $0.id != col.id }) { target in
                        Button("Move to \(target.name)") {
                            if settings.moveItem(item, toCollection: target.id) {
                                vm.showToast("\(tab.title) moved to \(target.name).")
                            }
                        }
                    }
                    Button("Move to New Collection…") {
                        let id = settings.addCollection(name: "New Collection")
                        settings.moveItem(item, toCollection: id)
                    }
                    Divider()
                    Button("Hide Tab") {
                        settings.hideItem(item)
                        if vm.selectedTab == tab && vm.selectedCustomTabID == nil { vm.select(tab: .dashboard) }
                        vm.showToast("\(tab.title) hidden. Restore it in Settings → Sidebar & Tabs.")
                    }
                }
            }
        case .custom(let id):
            if let c = settings.customTab(id) {
                SidebarCustomRow(tab: c, isSelected: vm.selectedCustomTabID == c.id) {
                    vm.select(customTab: c.id)
                }
                .draggable(item.dragToken)
                .contextMenu {
                    Button("Open") { vm.select(customTab: c.id) }
                    Button("Edit Tab…") { settings.editorRequest = CustomTabEditorRequest(tab: c, isNew: false) }
                    Divider()
                    Button("Move Up") { settings.moveItemWithinCollection(item, direction: -1) }
                    Button("Move Down") { settings.moveItemWithinCollection(item, direction: 1) }
                    Divider()
                    ForEach(settings.layout.filter { $0.id != col.id }) { target in
                        Button("Move to \(target.name)") {
                            if settings.moveItem(item, toCollection: target.id) {
                                vm.showToast("\(c.title) moved to \(target.name).")
                            }
                        }
                    }
                    Button("Move to New Collection…") {
                        let id = settings.addCollection(name: "New Collection")
                        settings.moveItem(item, toCollection: id)
                    }
                    Divider()
                    Button("Hide Tab") {
                        settings.hideItem(item)
                        if vm.selectedCustomTabID == c.id { vm.select(tab: .dashboard) }
                        vm.showToast("\(c.title) hidden. Show it again in Settings → Custom Tabs.")
                    }
                    Button("Delete Tab", role: .destructive) {
                        if vm.selectedCustomTabID == c.id { vm.select(tab: .dashboard) }
                        settings.deleteCustomTab(c.id)
                        vm.showToast("Custom tab deleted.")
                    }
                }
            }
        }
    }

    private var addButtons: some View {
        HStack(spacing: 6) {
            SidebarMiniButton(icon: "folder.badge.plus", title: "Collection") {
                newCollectionName = ""
                showNewCollection = true
            }
            SidebarMiniButton(icon: "plus.square", title: "Custom Tab") {
                openNewCustomTab()
            }
        }
        .padding(.top, 2)
    }

    // MARK: Pinned Settings + bottom status

    private var settingsRow: some View {
        Button {
            vm.select(tab: .settings)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(vm.selectedTab == .settings && vm.selectedCustomTabID == nil ? Theme.accent : Theme.subtext)
                    .frame(width: 20)
                Text("Settings")
                    .font(.system(size: 12.5, weight: vm.selectedTab == .settings && vm.selectedCustomTabID == nil ? .bold : .medium, design: .rounded))
                    .foregroundStyle(vm.selectedTab == .settings && vm.selectedCustomTabID == nil ? Theme.text : Theme.secondaryText)
                Spacer(minLength: 0)
                if vm.selectedTab == .settings && vm.selectedCustomTabID == nil {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(vm.selectedTab == .settings && vm.selectedCustomTabID == nil ? Theme.accent.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
        }
        .buttonStyle(.plain)
    }

    private var bottomStatus: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(envStore.env.isVPNActive ? Theme.purple : Theme.green)
                    .frame(width: 7, height: 7)
                    .shadow(color: (envStore.env.isVPNActive ? Theme.purple : Theme.green).opacity(0.8), radius: 4)
                Text(envStore.env.isVPNActive ? "VPN / Proxy Active" : "Direct Connection")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 0)
            }
            Text(envStore.env.interfaceName == "—" ? "Reading connection…" : "\(envStore.env.interfaceName.uppercased()) · \(envStore.env.dnsServers.first ?? envStore.env.dnsText)")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.subtext)
                .lineLimit(1)
            Button {
                Task { await vm.toggleUltraGameMode() }
            } label: {
                HStack(spacing: 7) {
                    if vm.ultraBusy {
                        ProgressView().controlSize(.mini).tint(Theme.yellow)
                    } else {
                        Image(systemName: "bolt.fill").font(.system(size: 11, weight: .bold))
                    }
                    Text(vm.isUltraGameModeActive ? "ULTRA GAME MODE ON" : "ULTRA GAME MODE")
                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        .tracking(0.5)
                }
                .foregroundStyle(vm.isUltraGameModeActive ? Color(red: 0.05, green: 0.05, blue: 0.03) : Theme.yellow)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(vm.isUltraGameModeActive ? AnyShapeStyle(Theme.yellow) : AnyShapeStyle(Theme.yellow.opacity(0.12)))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.yellow.opacity(0.28), lineWidth: 1))
                )
            }
            .buttonStyle(.plain)
            .disabled(vm.ultraBusy)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.card.opacity(0.85))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }
}

struct SidebarItem: View {
    let tab: AppTab
    let isSelected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? tab.tint : Theme.subtext)
                    .frame(width: 20)
                Text(tab.title)
                    .font(.system(size: 12.5, weight: isSelected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Theme.text : Theme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isSelected {
                    Circle()
                        .fill(tab.tint)
                        .frame(width: 6, height: 6)
                        .shadow(color: tab.tint.opacity(0.8), radius: 4)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? tab.tint.opacity(0.16) : Color.white.opacity(hover ? 0.055 : 0.0))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(isSelected ? tab.tint.opacity(0.35) : Color.clear, lineWidth: 1))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in hover = h }
    }
}

struct SidebarCustomRow: View {
    let tab: CustomTab
    let isSelected: Bool
    let action: () -> Void
    @State private var hover = false

    private var tint: Color { Color(hex: tab.colorHex) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? tint : Theme.subtext)
                    .frame(width: 20)
                Text(tab.title)
                    .font(.system(size: 12.5, weight: isSelected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Theme.text : Theme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isSelected {
                    Circle()
                        .fill(tint)
                        .frame(width: 6, height: 6)
                        .shadow(color: tint.opacity(0.8), radius: 4)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? tint.opacity(0.16) : Color.white.opacity(hover ? 0.055 : 0.0))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(isSelected ? tint.opacity(0.35) : Color.clear, lineWidth: 1))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in hover = h }
    }
}

struct SidebarMiniButton: View {
    let icon: String
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                Text(title).font(.system(size: 10.5, weight: .semibold, design: .rounded)).lineLimit(1)
            }
            .foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(Color.white.opacity(hover ? 0.09 : 0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in hover = h }
    }
}

// MARK: - Top bar

struct TopStatusBar: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var envStore: EnvironmentStore

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(vm.currentPageTitle)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(vm.currentPageSubtitle)
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.0)
                    .foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 8)
            if envStore.isLoading {
                ProgressView().controlSize(.mini).tint(Theme.accent)
            }
            InfoPill(icon: "network", text: envStore.env.interfaceName == "—" ? "…" : envStore.env.interfaceName, tint: Theme.accent)
            if envStore.env.isVPNActive {
                InfoPill(icon: "lock.shield.fill", text: envStore.env.connectedVPNs.first ?? "VPN / Proxy", tint: Theme.purple)
            } else {
                InfoPill(icon: "checkmark.shield.fill", text: "No VPN", tint: Theme.green)
            }
            if envStore.env.publicIPLoaded {
                InfoPill(icon: "location.fill", text: envStore.env.country == "—" ? envStore.env.publicIP : "\(envStore.env.country) · \(envStore.env.publicIP)", tint: Theme.subtext)
            }
            Button {
                Task { await vm.refreshEnvironment() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.subtext)
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Refresh connection info")

            Button {
                Task { await vm.runFullScan() }
            } label: {
                HStack(spacing: 6) {
                    if vm.access.isScanning || vm.vpn.isScanning {
                        ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10))
                    } else {
                        Image(systemName: "sparkle.magnifyingglass").font(.system(size: 11, weight: .bold))
                    }
                    Text(vm.access.isScanning || vm.vpn.isScanning ? "Scanning…" : "Full Scan")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Color(red: 0.02, green: 0.05, blue: 0.10))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .shadow(color: Theme.accent.opacity(0.3), radius: 7, y: 3)
            }
            .buttonStyle(.plain)
            .disabled(vm.access.isScanning || vm.vpn.isScanning)
            .help("Run the full censorship, AI services and VPN compatibility scan")
        }
        .padding(.leading, 22)
        .padding(.trailing, 18)
        .padding(.top, 30)
        .padding(.bottom, 12)
    }
}

struct InfoPill: View {
    let icon: String
    let text: String
    var tint: Color = Theme.subtext

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 9.5, weight: .bold))
            Text(text)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(tint.opacity(0.10), in: Capsule())
        .overlay(Capsule().stroke(tint.opacity(0.20), lineWidth: 0.8))
    }
}
