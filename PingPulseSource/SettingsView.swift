import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var settings: SettingsStore

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                appearancePanel
                sidebarPanel
                customTabsPanel
                scannerPanel
                v2rayPanel
                resetPanel
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
    }

    // MARK: Header

    private var header: some View {
        TabHeader(
            title: "Settings",
            subtitle: "Themes, sidebar collections and custom tabs, scanner defaults, V2Ray options and data controls. Everything saves automatically.",
            icon: "gearshape.fill",
            tint: Theme.accent,
            trailing: AnyView(
                HStack(spacing: 8) {
                    Button {
                        settings.resetAppearance()
                        vm.showToast("Appearance reset to Neon Night.")
                    } label: {
                        Label("Reset Appearance", systemImage: "paintbrush")
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                }
            )
        )
    }

    // MARK: Appearance / themes

    private var appearancePanel: some View {
        settingCard(icon: "paintpalette.fill", title: "Appearance & Themes", subtitle: "\(ThemeCatalog.all.count) themes: unique designs, simple colour themes and clean simple themes. Click one to apply it to the whole app.", tint: Theme.purple) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("CURRENT THEME")
                            .font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(Theme.faint)
                        Text(settings.palette.name)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        Text(settings.palette.tagline)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.subtext)
                    }
                    Spacer(minLength: 10)
                    themePreviewStrip
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ACCENT COLOUR OVERRIDE")
                            .font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(Theme.faint)
                        Text(settings.accentOverrideHex.isEmpty ? "Using the theme accent" : "Custom accent \(settings.accentOverrideHex)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.subtext)
                    }
                    Spacer(minLength: 10)
                    accentSwatches
                }

                Toggle(isOn: Binding(get: { settings.glowEnabled }, set: { settings.glowEnabled = $0 })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Background glow effects")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        Text("Ambient colour light behind the panels. Turn off for a flatter, calmer look.")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.subtext)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)

                ForEach(ThemeCatalog.categories(), id: \.self) { category in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text(category.uppercased())
                                .font(.system(size: 9.5, weight: .bold))
                                .tracking(1.0)
                                .foregroundStyle(Theme.subtext)
                            Text("\(ThemeCatalog.themes(in: category).count)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Theme.faint)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.white.opacity(0.06), in: Capsule())
                            Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 172), spacing: 10)], spacing: 10) {
                            ForEach(ThemeCatalog.themes(in: category)) { p in
                                themeCard(p)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
        }
    }

    private var themePreviewStrip: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.sidebar).frame(width: 26, height: 44)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LinearGradient(colors: [Theme.card, Theme.cardHi], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 74, height: 44)
                .overlay(alignment: .leading) {
                    HStack(spacing: 4) {
                        Circle().fill(Theme.accent).frame(width: 8, height: 8)
                        Circle().fill(Theme.purple).frame(width: 8, height: 8)
                        Circle().fill(Theme.pink).frame(width: 8, height: 8)
                        Circle().fill(Theme.green).frame(width: 8, height: 8)
                    }
                    .padding(.leading, 8)
                }
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Theme.strokeHi, lineWidth: 1))
        }
    }

    private var accentSwatches: some View {
        let p = settings.palette
        let options: [(String, String?)] = [("Auto", nil), ("Accent", p.accentHex), ("Violet", p.purpleHex), ("Pink", p.pinkHex), ("Green", p.greenHex), ("Yellow", p.yellowHex), ("Orange", p.orangeHex), ("Red", p.redHex)]
        return HStack(spacing: 7) {
            ForEach(options, id: \.0) { name, hex in
                let selected = hex == nil ? settings.accentOverrideHex.isEmpty : settings.accentOverrideHex.lowercased() == (hex ?? "").lowercased()
                Button {
                    settings.accentOverrideHex = hex ?? ""
                } label: {
                    ZStack {
                        if let hex {
                            Circle().fill(Color(hex: hex)).frame(width: 22, height: 22)
                        } else {
                            Circle().fill(AngularGradient(colors: [Color(hex: p.accentHex), Color(hex: p.purpleHex), Color(hex: p.pinkHex), Color(hex: p.accentHex)], center: .center)).frame(width: 22, height: 22)
                            Image(systemName: "arrow.uturn.backward").font(.system(size: 8, weight: .heavy)).foregroundStyle(Color.black.opacity(0.65))
                        }
                    }
                    .padding(3)
                    .overlay(Circle().stroke(selected ? Theme.text : Color.clear, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .help(name)
            }
        }
    }

    private func themeCard(_ p: ThemePalette) -> some View {
        let selected = settings.themeID == p.id
        let bg = Color(hex: p.bgHex)
        let side = Color(hex: p.sidebarHex)
        let card = Color(hex: p.cardHex)
        let cardHi = Color(hex: p.cardHiHex)
        let text = Color(hex: p.textHex)
        let sub = Color(hex: p.subtextHex)
        let accent = Color(hex: p.accentHex)
        return Button {
            settings.themeID = p.id
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(LinearGradient(colors: [bg, cardHi], startPoint: .topLeading, endPoint: .bottomTrailing))
                    HStack(spacing: 0) {
                        Rectangle().fill(side).frame(width: 24)
                        VStack(alignment: .leading, spacing: 4) {
                            RoundedRectangle(cornerRadius: 3).fill(card).frame(width: 58, height: 9)
                            HStack(spacing: 3) {
                                Capsule().fill(accent).frame(width: 26, height: 6)
                                Capsule().fill(Color(hex: p.purpleHex)).frame(width: 12, height: 6)
                                Capsule().fill(Color(hex: p.pinkHex)).frame(width: 8, height: 6)
                            }
                            HStack(spacing: 3) {
                                Circle().fill(Color(hex: p.greenHex)).frame(width: 5, height: 5)
                                Circle().fill(Color(hex: p.yellowHex)).frame(width: 5, height: 5)
                                Circle().fill(Color(hex: p.orangeHex)).frame(width: 5, height: 5)
                                Circle().fill(Color(hex: p.redHex)).frame(width: 5, height: 5)
                            }
                        }
                        .padding(.leading, 8)
                        Spacer(minLength: 0)
                        if selected {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(accent).padding(.trailing, 7)
                        }
                    }
                }
                .frame(height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))

                VStack(alignment: .leading, spacing: 1) {
                    Text(p.name)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(p.tagline)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(selected ? accent.opacity(0.10) : Theme.cardHi.opacity(0.35))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(selected ? accent.opacity(0.7) : Color.white.opacity(0.07), lineWidth: selected ? 1.5 : 1))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Sidebar & collections

    private var sidebarPanel: some View {
        settingCard(icon: "sidebar.left", title: "Sidebar & Tab Collections", subtitle: "Minimise a collection with its arrow, close it from the right-click menu, drag tabs between collections, or create your own.", tint: Theme.accent) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(settings.layout) { col in
                    HStack(spacing: 8) {
                        Button {
                            settings.toggleCollapse(col.id)
                        } label: {
                            Image(systemName: col.isCollapsed ? "chevron.right" : "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Theme.subtext)
                                .frame(width: 22, height: 22)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(col.isCollapsed ? "Expand" : "Minimise")

                        TextField("Collection name", text: Binding(
                            get: { col.name },
                            set: { settings.renameCollection(col.id, to: $0) }
                        ))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(maxWidth: 230)

                        Pill(text: col.isDefault ? "DEFAULT" : "CUSTOM", color: col.isDefault ? Theme.subtext : Theme.accent, compact: true)
                        Text("\(col.items.count) tab\(col.items.count == 1 ? "" : "s")\(col.isCollapsed ? " · minimised" : "")")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.subtext)
                        Spacer(minLength: 6)
                        TinyActionButton(icon: "arrow.up", tint: Theme.subtext, help: "Move collection up") { settings.moveCollection(col.id, direction: -1) }
                        TinyActionButton(icon: "arrow.down", tint: Theme.subtext, help: "Move collection down") { settings.moveCollection(col.id, direction: 1) }
                        TinyActionButton(icon: col.isCollapsed ? "chevron.down.circle" : "chevron.up.circle", label: col.isCollapsed ? "Expand" : "Minimise", tint: Theme.accent) { settings.toggleCollapse(col.id) }
                        TinyActionButton(icon: "xmark.circle", label: "Close", tint: Theme.red, help: "Remove this collection from the sidebar") {
                            settings.closeCollection(col.id)
                            if let sel = vm.selectedCustomTabID, settings.customTab(sel) == nil { vm.select(tab: .dashboard) }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }

                HStack(spacing: 8) {
                    Button {
                        _ = settings.addCollection(name: "New Collection")
                    } label: {
                        Label("New Collection", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                    Button {
                        settings.restoreDefaultLayout()
                        vm.showToast("Default tab collections restored.")
                    } label: {
                        Label("Restore Default Layout", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                    Spacer()
                }

                Divider().overlay(Color.white.opacity(0.06))

                Text("BUILT-IN TABS (click to show or hide)")
                    .font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(Theme.faint)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 7)], alignment: .leading, spacing: 7) {
                    ForEach(AppTab.allCases.filter { $0 != .settings }, id: \.self) { tab in
                        let visible = settings.isVisible(.tab(tab.rawValue))
                        FilterChip(title: tab.title, isSelected: visible, tint: tab.tint, count: nil) {
                            if visible {
                                settings.hideItem(.tab(tab.rawValue))
                                if vm.selectedTab == tab && vm.selectedCustomTabID == nil { vm.select(tab: .dashboard) }
                            } else {
                                settings.restoreBuiltinTab(tab)
                            }
                        }
                    }
                }

                if !settings.hiddenBuiltinTabs.isEmpty || !settings.hiddenCustomTabs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("HIDDEN TABS (click to restore)")
                            .font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(Theme.faint)
                        HStack(spacing: 7) {
                            ForEach(settings.hiddenBuiltinTabs, id: \.self) { tab in
                                Button {
                                    settings.restoreBuiltinTab(tab)
                                } label: {
                                    Label(tab.title, systemImage: "plus.circle.fill")
                                }
                                .buttonStyle(SecondaryButtonStyle(tint: tab.tint))
                            }
                            ForEach(settings.hiddenCustomTabs) { c in
                                Button {
                                    settings.restoreCustomTab(c.id)
                                } label: {
                                    Label(c.title, systemImage: "plus.circle.fill")
                                }
                                .buttonStyle(SecondaryButtonStyle(tint: Color(hex: c.colorHex)))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Custom tabs

    private var customTabsPanel: some View {
        settingCard(icon: "plus.square.on.square", title: "Custom Tabs", subtitle: "Your own tabs: an embedded website or a saved notes page. They live in the sidebar like built-in tabs and can be moved between collections.", tint: Theme.green) {
            VStack(alignment: .leading, spacing: 8) {
                if settings.customTabs.isEmpty {
                    EmptyHint(icon: "square.dashed", title: "No custom tabs yet", message: "Create a tab for a website you use often, or a notes page for server details and test results.")
                        .frame(height: 110)
                } else {
                    ForEach(settings.customTabs) { c in
                        let visible = settings.isVisible(.custom(c.id))
                        HStack(spacing: 10) {
                            Image(systemName: c.icon)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(hex: c.colorHex))
                                .frame(width: 32, height: 32)
                                .background(Color(hex: c.colorHex).opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(c.title)
                                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(Theme.text)
                                    Pill(text: c.kind.rawValue.uppercased(), color: Color(hex: c.colorHex), compact: true)
                                    if visible {
                                        Pill(text: "IN SIDEBAR", color: Theme.green, compact: true)
                                    } else {
                                        Pill(text: "HIDDEN", color: Theme.faint, compact: true)
                                    }
                                }
                                Text(c.kind == .website ? (c.urlString.isEmpty ? "No address" : c.urlString) : (c.note.isEmpty ? "Empty notes page" : String(c.note.prefix(80)).replacingOccurrences(of: "\n", with: " ")))
                                    .font(.system(size: 10.5, weight: .medium, design: c.kind == .website ? .monospaced : .default))
                                    .foregroundStyle(Theme.subtext)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            if !visible {
                                TinyActionButton(icon: "eye", label: "Show", tint: Theme.green) { settings.restoreCustomTab(c.id) }
                            }
                            TinyActionButton(icon: "slider.horizontal.3", label: "Edit", tint: Theme.accent) {
                                settings.editorRequest = CustomTabEditorRequest(tab: c, isNew: false)
                            }
                            TinyActionButton(icon: "trash", label: nil, tint: Theme.faint, help: "Delete this custom tab") {
                                if vm.selectedCustomTabID == c.id { vm.select(tab: .dashboard) }
                                settings.deleteCustomTab(c.id)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
                Button {
                    let color = ["#3B82F6", "#14B8A6", "#8B5CF6", "#EC4899", "#F97316", "#22C55E"].randomElement() ?? "#3B82F6"
                    settings.editorRequest = CustomTabEditorRequest(tab: CustomTab(title: "", icon: "globe", colorHex: color), isNew: true)
                } label: {
                    Label("New Custom Tab", systemImage: "plus.square.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.green))
            }
        }
    }

    // MARK: Scanners

    private var scannerPanel: some View {
        settingCard(icon: "speedometer", title: "Scanners & Benchmarks", subtitle: "Defaults for the ping, DNS, access and VPN scanners. Changes apply to the next run.", tint: Theme.green) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], alignment: .leading, spacing: 12) {
                settingToggle("Ping Lab samples", "Probes per host in Benchmark All Targets.", isOn: Binding(get: { settings.pingSamples }, set: { settings.pingSamples = $0 }), options: [2, 4, 6], suffix: "")
                settingToggle("DNS benchmark domains", "Domains queried per resolver during the DNS benchmark.", isOn: Binding(get: { settings.dnsDomainCount }, set: { settings.dnsDomainCount = $0 }), options: [2, 4, 6], suffix: "")
                settingToggle("Access scan workers", "Parallel checks in Censorship & Access. Higher is faster but heavier on the network.", isOn: Binding(get: { settings.accessConcurrency }, set: { settings.accessConcurrency = $0 }), options: [12, 16, 24, 32], suffix: "")
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Toast duration")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
                        Text("How long small confirmation messages stay on screen.")
                            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext)
                    }
                    Spacer(minLength: 8)
                    Picker("", selection: Binding(get: { settings.toastSeconds }, set: { settings.toastSeconds = $0 })) {
                        Text("2 s").tag(2.0)
                        Text("3 s").tag(3.4)
                        Text("5 s").tag(5.0)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 150)
                }
                settingBool("Show toast messages", "Small confirmation messages at the top of the window.", isOn: Binding(get: { settings.toastEnabled }, set: { settings.toastEnabled = $0 }))
                settingBool("Remember last tab", "Reopen PingPulse on the same tab or custom tab you used last.", isOn: Binding(get: { settings.rememberLastTab }, set: { settings.rememberLastTab = $0 }))
            }
        }
    }

    private func settingToggle(_ title: String, _ detail: String, isOn: Binding<Int>, options: [Int], suffix: String) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
                Text(detail)
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Picker("", selection: isOn) {
                ForEach(options, id: \.self) { v in
                    Text("\(v)").tag(v)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: CGFloat(options.count) * 42)
        }
    }

    private func settingBool(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
                Text(detail)
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
    }

    // MARK: V2Ray options

    private var v2rayPanel: some View {
        settingCard(icon: "paperplane.circle.fill", title: "V2Ray & Tunnel Client", subtitle: "Local proxy ports, tunnel tests and engine paths. Shared by every protocol in the V2Ray Client.", tint: Theme.accent) {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Local SOCKS5 port")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
                            Text("127.0.0.1 · 1024–65535")
                                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext)
                        }
                        Spacer()
                        TextField("10808", text: portBinding(get: { settings.v2raySocksPort }, set: { settings.v2raySocksPort = $0 }))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .multilineTextAlignment(.center)
                            .frame(width: 78)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Local HTTP port")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
                            Text("127.0.0.1 · must differ from SOCKS")
                                .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext)
                        }
                        Spacer()
                        TextField("10809", text: portBinding(get: { settings.v2rayHTTPPort }, set: { settings.v2rayHTTPPort = $0 }))
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .multilineTextAlignment(.center)
                            .frame(width: 78)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    settingBool("Test tunnel after connect", "Fetch your exit IP through the tunnel right after it connects.", isOn: Binding(get: { settings.v2rayAutoTest }, set: { settings.v2rayAutoTest = $0 }))
                    settingBool("Bypass private IPs", "Send local network addresses (127.x, 10.x, 192.168.x) directly, not through the tunnel.", isOn: Binding(get: { settings.v2rayBypassPrivate }, set: { settings.v2rayBypassPrivate = $0 }))
                    settingBool("Auto-select fastest config", "After “Ping All Configs”, select the fastest working server automatically.", isOn: Binding(get: { settings.v2rayAutoSelectFastest }, set: { settings.v2rayAutoSelectFastest = $0 }))
                }
                if settings.v2raySocksPort == settings.v2rayHTTPPort {
                    Text("SOCKS and HTTP ports are the same. The tunnel cannot start until they differ.")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.orange)
                }

                Divider().overlay(Color.white.opacity(0.06))

                Text("ENGINES")
                    .font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(Theme.faint)
                engineInfoRow(name: "Xray-core", detail: "\(vm.v2ray.xrayVersion) · VLESS, VMess, Trojan, Shadowsocks, WireGuard", ok: vm.v2ray.xrayPath != nil, tint: Theme.accent)
                engineInfoRow(name: "sing-box", detail: "\(vm.v2ray.singBoxVersion) · Hysteria, Hysteria2, TUIC, AnyTLS", ok: vm.v2ray.singBoxPath != nil, tint: Theme.purple)
                engineInfoRow(name: "OpenVPN", detail: vm.v2ray.openVPNPath == nil ? "Not installed · install from the V2Ray screen or set the path below" : "\(vm.v2ray.openVPNVersion) · \(vm.v2ray.openVPNPath ?? "")", ok: vm.v2ray.openVPNPath != nil, tint: Theme.orange)
                engineInfoRow(name: "AmneziaWG", detail: vm.v2ray.amneziaWGPath == nil ? "awg-quick not found · configs can still be imported and pinged" : "\(vm.v2ray.amneziaWGPath ?? "")", ok: vm.v2ray.amneziaWGPath != nil, tint: Theme.pink)

                HStack(spacing: 10) {
                    TextField("Custom OpenVPN binary path (optional)", text: Binding(get: { settings.openVPNPathOverride }, set: { settings.openVPNPathOverride = $0 }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(8)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    TextField("Custom awg-quick path (optional)", text: Binding(get: { settings.amneziaPathOverride }, set: { settings.amneziaPathOverride = $0 }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 11, design: .monospaced))
                        .padding(8)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Button {
                        Task {
                            await vm.v2ray.refreshEngines()
                            vm.showToast("Engine check complete: \(vm.v2ray.engineVersion)")
                        }
                    } label: {
                        Label("Recheck Engines", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                }
            }
        }
    }

    private func engineInfoRow(name: String, detail: String, ok: Bool, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(ok ? Theme.green : Theme.orange)
            Text(name)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
                .frame(width: 84, alignment: .leading)
            Text(detail)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.subtext)
                .lineLimit(2)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func portBinding(get: @escaping () -> Int, set: @escaping (Int) -> Void) -> Binding<String> {
        Binding(get: { String(get()) }, set: { newValue in
            let digits = newValue.filter { $0.isNumber }
            if let v = Int(digits), v >= 1024, v <= 65535 { set(v) }
        })
    }

    // MARK: Data & reset

    private var resetPanel: some View {
        settingCard(icon: "externaldrive.badge.xmark", title: "Data & Reset", subtitle: "Reset one part of PingPulse or start from clean defaults. Reset never touches your network or VPN settings.", tint: Theme.orange) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button {
                        settings.resetAppearance()
                        vm.showToast("Appearance reset.")
                    } label: { Label("Reset Appearance", systemImage: "paintbrush") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.purple))
                    Button {
                        settings.restoreDefaultLayout()
                        vm.showToast("Sidebar layout restored.")
                    } label: { Label("Restore Default Layout", systemImage: "sidebar.left") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                    Button {
                        settings.resetBehavior()
                        vm.showToast("Scanner and V2Ray options reset.")
                    } label: { Label("Reset Options", systemImage: "slider.horizontal.3") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                }
                HStack(spacing: 8) {
                    Button {
                        Task { await vm.v2ray.disconnect() }
                        vm.v2ray.profiles = []
                        vm.v2ray.pingResults = [:]
                        vm.v2ray.testResults = [:]
                        vm.v2ray.selectedProfileID = nil
                        vm.v2ray.statusMessage = "All V2Ray profiles removed."
                        vm.showToast("V2Ray profiles cleared.")
                    } label: { Label("Clear V2Ray Profiles", systemImage: "trash") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.red))
                    Button {
                        vm.ping.hosts = PingHost.defaults
                        vm.ping.selectedHostID = PingHost.defaults.first?.id
                        vm.showToast("Ping hosts reset to defaults.")
                    } label: { Label("Reset Ping Hosts", systemImage: "waveform.path.ecg") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                    Button {
                        vm.dns.results = vm.dns.providers.map { DNSBenchmarkResult(provider: $0) }
                        vm.dns.statusMessage = "DNS results cleared."
                        vm.showToast("DNS results cleared.")
                    } label: { Label("Clear DNS Results", systemImage: "network") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                }
                Divider().overlay(Color.white.opacity(0.06))
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reset everything")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
                        Text("Theme, sidebar layout, custom tabs and all options return to defaults. Saved V2Ray profiles, ping hosts and whitelist stay.")
                            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext)
                    }
                    Spacer()
                    Button {
                        settings.resetEverything()
                        vm.showToast("PingPulse settings reset to defaults.")
                    } label: { Label("Reset Everything", systemImage: "arrow.counterclockwise.circle.fill") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.orange))
                }

                Divider().overlay(Color.white.opacity(0.06))
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("About PingPulse")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text)
                        Text("Version 2.2.0 · Native SwiftUI for macOS 14+ · Engines: Xray-core, sing-box, optional OpenVPN and AmneziaWG · Data folder: \(V2RayService.appSupportDir.path)")
                            .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button {
                        NSWorkspace.shared.open(V2RayService.appSupportDir)
                    } label: { Label("Open Data Folder", systemImage: "folder") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.subtext))
                }
            }
        }
    }

    // MARK: Layout helpers

    private func settingCard<Content: View>(icon: String, title: String, subtitle: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(icon: icon, title: title, subtitle: subtitle, tint: tint)
            content()
        }
        .panel(padding: 18, radius: 20)
    }
}
