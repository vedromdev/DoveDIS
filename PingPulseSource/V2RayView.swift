import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct V2RayView: View {
    @EnvironmentObject var vm: AppViewModel

    private var service: V2RayService { vm.v2ray }
    private let tint = Color(red: 0.30, green: 0.88, blue: 0.78)

    @State private var search = ""
    @State private var filter = "All"
    @State private var sortByPing = false
    @State private var editingProfile: V2RayProfile? = nil

    private var selected: V2RayProfile? { service.selectedProfile }

    private var pingable: [String] {
        let present = V2RayProtocol.allCases.filter { proto in service.profiles.contains { $0.proto == proto } }
        return ["All"] + present.map { $0.rawValue }
    }

    private var displayed: [V2RayProfile] {
        var list = service.profiles
        if filter != "All" {
            list = list.filter { $0.proto.rawValue == filter }
        }
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !q.isEmpty {
            list = list.filter { $0.name.lowercased().contains(q) || $0.address.lowercased().contains(q) || $0.proto.rawValue.lowercased().contains(q) }
        }
        if sortByPing {
            list.sort { a, b in
                let ra = service.pingResults[a.id]
                let rb = service.pingResults[b.id]
                let oka = ra?.ok ?? false
                let okb = rb?.ok ?? false
                if oka != okb { return oka }
                if oka && okb { return (ra?.ms ?? 99999) < (rb?.ms ?? 99999) }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
        return list
    }

    private var fastestID: UUID? {
        service.profiles.compactMap { p -> (UUID, Double)? in
            guard let r = service.pingResults[p.id], r.ok, let ms = r.ms else { return nil }
            return (p.id, ms)
        }.min { $0.1 < $1.1 }?.0
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                heroPanel
                statsStrip
                configsPanel
                HStack(alignment: .top, spacing: 16) {
                    addPanel
                    enginesPanel
                }
                if !service.logs.isEmpty {
                    logPanel
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .task {
            await service.refreshEngines()
            service.checkProcessAlive()
        }
        .sheet(item: $editingProfile) { p in
            ProfileEditSheet(profile: p, tint: tint) { updated in
                service.updateProfile(updated)
                vm.showToast("Profile saved.")
            }
        }
    }

    // MARK: Header

    private var header: some View {
        TabHeader(
            title: "V2Ray Client",
            subtitle: "One client for VLESS, VMess, Trojan, Shadowsocks, WireGuard, Hysteria2, Hysteria, TUIC, AnyTLS, OpenVPN and AmneziaWG. Ping every config with the real engine before you connect.",
            icon: "paperplane.circle.fill",
            tint: tint,
            trailing: AnyView(
                HStack(spacing: 8) {
                    Pill(text: service.engineVersion, color: (service.xrayPath == nil || service.singBoxPath == nil) ? Theme.orange : tint, icon: "cpu", compact: true)
                    Pill(text: service.state.label, color: service.state.color, icon: service.state.icon, compact: true)
                }
            )
        )
    }

    // MARK: Hero connection panel

    private var heroPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                stateBlock
                Spacer(minLength: 12)
                connectControls
            }

            if !service.connectError.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.red).font(.system(size: 12))
                    Text(service.connectError)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.92))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(Theme.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.red.opacity(0.25), lineWidth: 1))
            }

            if let info = service.exitInfo {
                exitInfoBlock(info)
            }

            Divider().overlay(Color.white.opacity(0.06))

            tunnelFooter

            if !service.statusMessage.isEmpty {
                Text(service.statusMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .panel(padding: 18, radius: 20, glow: service.state == .connected ? Theme.green : tint)
        .frame(maxWidth: .infinity)
    }

    private var activeProfile: V2RayProfile? {
        if let c = service.connectedProfile { return c }
        return selected
    }

    private var stateBlock: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(service.state.color.opacity(0.14)).frame(width: 62, height: 62)
                Circle().stroke(service.state.color.opacity(0.35), lineWidth: 2).frame(width: 62, height: 62)
                Image(systemName: service.state.icon)
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(service.state.color)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(service.state.label.uppercased())
                    .font(.system(size: 9.5, weight: .heavy))
                    .tracking(1.4)
                    .foregroundStyle(service.state.color)
                if let p = activeProfile {
                    Text(p.name)
                        .font(.system(size: 21, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Pill(text: p.proto.rawValue, color: protoColor(p.proto), icon: p.proto.icon, compact: true)
                        Pill(text: p.engine.label, color: Theme.subtext, icon: "cpu", compact: true)
                        Pill(text: p.transportLabel, color: Theme.accent, compact: true)
                        if p.usesSystemTunnel {
                            Pill(text: "SYSTEM TUNNEL", color: Theme.orange, icon: "lock.shield.fill", compact: true)
                        } else {
                            Pill(text: p.securityLabel, color: p.security.lowercased() == "reality" ? Theme.purple : (p.security.lowercased() == "tls" ? Theme.green : Theme.faint), compact: true)
                        }
                    }
                    HStack(spacing: 8) {
                        Text(p.endpointText)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.subtext)
                            .textSelection(.enabled)
                        pingBadge(for: p)
                    }
                } else {
                    Text("No server selected")
                        .font(.system(size: 21, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text("Import a config or add a share link in the Add Server panel below.")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                }
            }
        }
    }

    private var connectControls: some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack(spacing: 8) {
                if service.state == .connected {
                    Button {
                        Task { await service.disconnect() }
                    } label: {
                        Label("Disconnect", systemImage: "stop.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.red))
                } else {
                    Button {
                        guard let p = activeProfile else {
                            vm.showToast("Add a config first.")
                            return
                        }
                        Task { await service.connect(p) }
                    } label: {
                        HStack(spacing: 6) {
                            if service.state == .connecting {
                                ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10))
                            }
                            Image(systemName: "bolt.fill")
                            Text(service.state == .connecting ? "Connecting…" : "Connect")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: tint))
                    .disabled(service.state == .connecting || activeProfile == nil)
                }

                if let p = activeProfile {
                    Button {
                        service.pingProfile(p)
                    } label: {
                        HStack(spacing: 5) {
                            if service.pingingIDs.contains(p.id) {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "waveform.path.ecg")
                            }
                            Text(service.pingingIDs.contains(p.id) ? "Pinging…" : "Ping Config")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                    .disabled(service.pingingIDs.contains(p.id) || service.state == .connecting)
                    .help("Test this config end to end: starts the real engine and loads a test page through the server")
                }

                Button {
                    Task { await service.testThroughProxy() }
                } label: {
                    HStack(spacing: 6) {
                        if service.isTestingProxy { ProgressView().controlSize(.mini) }
                        Image(systemName: "checkmark.shield.fill")
                        Text(service.isTestingProxy ? "Testing…" : "Test Tunnel")
                    }
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                .disabled(service.state != .connected || service.isTestingProxy)
            }
            Toggle(isOn: Binding(get: { service.setSystemProxyOnConnect }, set: { service.setSystemProxyOnConnect = $0 })) {
                Text("Set macOS system proxy on connect")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.subtext)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
    }

    private func exitInfoBlock(_ info: ProxyExitInfo) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: info.ok ? "checkmark.seal.fill" : "xmark.octagon.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(info.ok ? Theme.green : Theme.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(info.ok ? "Tunnel test passed" : "Tunnel test failed")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(info.ok ? Theme.green : Theme.orange)
                if info.ok {
                    Text("Exit IP \(info.ip) · \(info.isp.isEmpty ? "Unknown ISP" : info.isp)\(info.country.isEmpty ? "" : " · \(info.country)\(info.city.isEmpty ? "" : ", \(info.city)")")")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("The request through the tunnel took \(latencyLabel(info.latencyMs)).")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                } else {
                    Text(info.error)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("The local proxy answered, but the exit server did not complete the request. Check the config or try another server.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .background((info.ok ? Theme.green : Theme.orange).opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var tunnelFooter: some View {
        if let p = activeProfile, p.usesSystemTunnel {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.proto == .openvpn ? "OpenVPN system tunnel" : "AmneziaWG system tunnel")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text(p.proto == .openvpn
                         ? "OpenVPN creates its own virtual network adapter. All Mac traffic uses it while connected, so there is no local SOCKS/HTTP port. Press Disconnect to stop it."
                         : "AmneziaWG creates its own WireGuard-style adapter with obfuscation. All Mac traffic uses it while connected, so there is no local SOCKS/HTTP port. Press Disconnect to stop it.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    proxyField(label: "SOCKS5", value: "127.0.0.1:\(service.socksPort)", icon: "network")
                    proxyField(label: "HTTP", value: "127.0.0.1:\(service.httpPort)", icon: "globe")
                }
                HStack(spacing: 10) {
                    Pill(text: service.systemProxyEnabled ? "SYSTEM PROXY ON" : "SYSTEM PROXY OFF", color: service.systemProxyEnabled ? Theme.green : Theme.faint, icon: service.systemProxyEnabled ? "checkmark.circle.fill" : "circle.dotted", compact: true)
                    Text("Keep your own browser on the proxy, or turn on the macOS system proxy for Wi-Fi / Ethernet. It stays on after you quit, so clear it when you stop. Needs your admin password.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Turn On") {
                        Task { _ = await service.applySystemProxy(enable: true) }
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                    .disabled(service.state != .connected || service.systemProxyEnabled)
                    Button("Clear") {
                        Task { _ = await service.applySystemProxy(enable: false) }
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.orange))
                    .disabled(!service.systemProxyEnabled)
                }
            }
        }
    }

    private func proxyField(label: String, value: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text("LOCAL \(label) PROXY")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(Theme.faint)
                Text(value)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
            TinyActionButton(icon: "doc.on.doc", label: nil, tint: Theme.subtext, help: "Copy \(label) proxy address") {
                copyToPasteboard(value)
                vm.showToast("Copied \(label) proxy address \(value).")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: Stats strip

    private var statsStrip: some View {
        let working = service.profiles.filter { service.pingResults[$0.id]?.ok == true }
        let fastestMs = working.compactMap { service.pingResults[$0.id]?.ms }.min()
        let fastestName = fastestID.flatMap { id in service.profiles.first(where: { $0.id == id })?.name } ?? "—"
        return HStack(spacing: 12) {
            StatCard(title: "SAVED CONFIGS", value: "\(service.profiles.count)", subtitle: "\(V2RayProtocol.allCases.filter { pr in service.profiles.contains { $0.proto == pr } }.count) protocols", icon: "square.stack.3d.up.fill", color: tint)
            StatCard(title: "WORKING CONFIGS", value: "\(working.count)", subtitle: service.profiles.isEmpty ? "No pings yet" : "of \(service.profiles.count) pinged", icon: "checkmark.seal.fill", color: Theme.green)
            StatCard(title: "FASTEST PING", value: fastestMs.map { String(format: "%.0f ms", $0) } ?? "—", subtitle: fastestName, icon: "hare.fill", color: Theme.yellow)
            StatCard(title: "ENGINES READY", value: "\([service.xrayPath, service.singBoxPath, service.openVPNPath, service.amneziaWGPath].filter { $0 != nil }.count)/4", subtitle: "Xray · sing-box · OpenVPN · AWG", icon: "cpu", color: Theme.purple)
        }
    }

    // MARK: Configs panel

    private var configsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                SectionHeader(icon: "list.bullet.rectangle.portrait.fill", title: "Configs", subtitle: "Ping starts the real engine for each config and loads a test page through the server (URL test). For OpenVPN and AmneziaWG it tests the endpoint.", tint: tint)
                Spacer(minLength: 10)
                HStack(spacing: 8) {
                    Button {
                        Task { await service.pingAllProfiles() }
                    } label: {
                        HStack(spacing: 6) {
                            if service.isPingingAll { ProgressView().controlSize(.mini) }
                            Image(systemName: "waveform.path.ecg")
                            Text(service.isPingingAll ? String(format: "Pinging… %.0f%%", service.pingAllProgress * 100) : "Ping All Configs")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                    .disabled(service.isPingingAll || service.profiles.isEmpty)
                    .help("Test every saved config at the same time and pick the fastest")

                    Button {
                        sortByPing.toggle()
                    } label: {
                        Label(sortByPing ? "Sorted by Ping" : "Sort by Ping", systemImage: sortByPing ? "arrow.up.arrow.down.circle.fill" : "arrow.up.arrow.down.circle")
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: sortByPing ? tint : Theme.subtext))
                }
            }

            if service.isPingingAll {
                ProgressBar(value: service.pingAllProgress, color: tint, height: 6)
            }

            if !service.profiles.isEmpty {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.faint)
                        TextField("Search name, server or protocol", text: $search)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, design: .rounded))
                            .foregroundStyle(Theme.text)
                        if !search.isEmpty {
                            Button { search = "" } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(Theme.faint)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .frame(maxWidth: 260)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(pingable, id: \.self) { name in
                                let proto = V2RayProtocol(rawValue: name)
                                FilterChip(title: name, isSelected: filter == name, tint: proto.map { protoColor($0) } ?? tint, count: name == "All" ? service.profiles.count : service.profiles.filter { $0.proto.rawValue == name }.count) {
                                    filter = name
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }

            if service.profiles.isEmpty {
                EmptyHint(icon: "tray.and.arrow.down.fill", title: "No configs yet", message: "Add a share link (vless://, vmess://, trojan://, ss://, hy2://, tuic://, anytls://, wireguard://, amneziawg://), import a .conf or .ovpn file, or load a subscription below.")
                    .frame(height: 170)
            } else if displayed.isEmpty {
                EmptyHint(icon: "magnifyingglass", title: "No configs match", message: "Clear the search or pick another protocol filter.")
                    .frame(height: 120)
            } else {
                VStack(spacing: 6) {
                    ForEach(displayed) { p in
                        configRow(p)
                    }
                }
            }
        }
        .panel(padding: 18, radius: 20)
        .frame(maxWidth: .infinity)
    }

    private func configRow(_ p: V2RayProfile) -> some View {
        let isSelected = service.selectedProfileID == p.id
        let isConnected = service.connectedProfileID == p.id && service.state == .connected
        let isPinging = service.pingingIDs.contains(p.id)
        let isBusy = service.state == .connecting
        let color = protoColor(p.proto)
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3)
                .fill(isConnected ? Theme.green : (isSelected ? tint : Color.white.opacity(0.08)))
                .frame(width: 4, height: 46)
            Image(systemName: p.proto.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(p.name)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Pill(text: p.proto.rawValue, color: color, compact: true)
                    if isConnected {
                        Pill(text: "CONNECTED", color: Theme.green, icon: "checkmark", compact: true)
                    }
                    if fastestID == p.id && !isConnected {
                        Pill(text: "FASTEST", color: Theme.yellow, icon: "hare.fill", compact: true)
                    }
                    if p.usesSystemTunnel && p.rawConfig.isEmpty {
                        Pill(text: "NO CONFIG TEXT", color: Theme.orange, compact: true)
                    }
                }
                Text("\(p.endpointText) · \(p.transportLabel) · \(p.securityLabel)\(p.flow.isEmpty ? "" : " · \(p.flow)")")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.subtext)
                    .lineLimit(1)
                pingDetail(p)
            }
            Spacer(minLength: 6)
            pingBadge(for: p)
            TinyActionButton(icon: "waveform.path.ecg", label: "Ping", tint: Theme.accent, help: "Ping this config end to end with the real engine") {
                service.pingProfile(p)
            }
            .disabled(isPinging)
            TinyActionButton(icon: isConnected ? "stop.fill" : "play.fill", label: isConnected ? "Stop" : "Connect", tint: isConnected ? Theme.red : tint, help: isConnected ? "Disconnect" : "Connect with this config") {
                if isConnected {
                    Task { await service.disconnect() }
                } else {
                    service.select(p)
                    Task { await service.connect(p) }
                }
            }
            .disabled(isBusy)
            TinyActionButton(icon: "slider.horizontal.3", label: nil, tint: Theme.subtext, help: "Edit name, login or config") {
                editingProfile = p
            }
            TinyActionButton(icon: "trash", label: nil, tint: Theme.faint, help: "Delete config") {
                service.removeProfile(p)
                vm.showToast("Config deleted.")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isConnected ? Theme.green.opacity(0.09) : (isSelected ? tint.opacity(0.07) : Color.white.opacity(0.028)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(isSelected ? tint.opacity(0.35) : Color.clear, lineWidth: 1))
        )
        .contentShape(Rectangle())
        .onTapGesture { service.select(p) }
    }

    @ViewBuilder
    private func pingDetail(_ p: V2RayProfile) -> some View {
        if service.pingingIDs.contains(p.id) {
            Text("Pinging with \(p.engine.label)…")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.subtext)
        } else if let r = service.pingResults[p.id] {
            if r.ok {
                Text("Ping OK via \(r.method)" + (r.endpointMs.map { String(format: " · endpoint TCP %.0f ms", $0) } ?? "") + (r.samples.count > 1 ? " · best of \(r.samples.count), saved after restart" : " · saved after restart"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.green)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(r.error.isEmpty ? "Ping failed." : r.error)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.orange)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        } else {
            Text("Not pinged yet. Press Ping or Ping All Configs.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.faint)
        }
    }

    @ViewBuilder
    private func pingBadge(for p: V2RayProfile) -> some View {
        if service.pingingIDs.contains(p.id) {
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text("Pinging…").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext)
            }
        } else if let r = service.pingResults[p.id] {
            VStack(alignment: .trailing, spacing: 1) {
                Text(r.ok ? latencyLabel(r.ms) : "Failed")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(r.ok ? latencyColor(r.ms) : Theme.red)
                Text(r.ok ? r.method.uppercased() : "NO REPLY")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.4)
                    .foregroundStyle(Theme.faint)
            }
            .frame(width: 64, alignment: .trailing)
        }
    }

    // MARK: Add server panel

    private var addPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(icon: "plus.circle.fill", title: "Add Server", subtitle: "Paste a share link, a full .conf or .ovpn text, or import files and subscriptions", tint: tint)

            VStack(alignment: .leading, spacing: 5) {
                Text("SHARE LINK OR CONFIG TEXT")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(Theme.faint)
                TextField("vless://… · vmess://… · trojan://… · ss://… · hy2://… · tuic://… · anytls://… · wireguard://… · amneziawg://… · [Interface] … · client / remote …", text: Binding(get: { service.linkInput }, set: { service.linkInput = $0 }), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: .monospaced))
                    .lineLimit(3...7)
                    .padding(9)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
            }

            HStack(spacing: 8) {
                TextField("Name (optional)", text: Binding(get: { service.nameInput }, set: { service.nameInput = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: .rounded))
                    .padding(8)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Button {
                    service.addProfilesFromInput()
                } label: {
                    Label("Add Config", systemImage: "plus")
                }
                .buttonStyle(PrimaryButtonStyle(tint: tint))
                .disabled(service.linkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Button {
                pickConfigFiles()
            } label: {
                Label("Import Config Files (.ovpn, .conf, .txt)…", systemImage: "doc.badge.plus")
            }
            .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
            .help("Import one or more OpenVPN .ovpn files, WireGuard / AmneziaWG .conf files or share-link text files")

            Divider().overlay(Color.white.opacity(0.06))

            VStack(alignment: .leading, spacing: 5) {
                Text("SUBSCRIPTION URL")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(Theme.faint)
                HStack(spacing: 8) {
                    TextField("https://provider.example/sub/abc123", text: Binding(get: { service.subscriptionURL }, set: { service.subscriptionURL = $0 }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, design: .monospaced))
                        .padding(8)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    Button {
                        Task { await service.importSubscription() }
                    } label: {
                        HStack(spacing: 6) {
                            if service.isWorking { ProgressView().controlSize(.mini) }
                            Image(systemName: "arrow.down.circle.fill")
                            Text("Import")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                    .disabled(service.isWorking || service.subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Text("SUPPORTED PROTOCOLS")
                .font(.system(size: 9, weight: .bold)).tracking(0.7).foregroundStyle(Theme.faint)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(V2RayProtocol.allCases, id: \.self) { proto in
                    HStack(spacing: 4) {
                        Image(systemName: proto.icon).font(.system(size: 8.5, weight: .bold))
                        Text(proto.rawValue).font(.system(size: 9.5, weight: .bold, design: .rounded)).lineLimit(1)
                    }
                    .foregroundStyle(protoColor(proto))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(protoColor(proto).opacity(0.10), in: Capsule())
                }
            }
            Text("Xray-core runs VLESS, VMess, Trojan, Shadowsocks and WireGuard. sing-box runs Hysteria, Hysteria2, TUIC and AnyTLS. OpenVPN and AmneziaWG use their own system tunnel. Credentials stay on this Mac.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.subtext)
                .fixedSize(horizontal: false, vertical: true)
        }
        .panel(padding: 18, radius: 20)
        .frame(maxWidth: .infinity)
    }

    private func pickConfigFiles() {
        let panel = NSOpenPanel()
        panel.title = "Import VPN configs"
        panel.message = "Choose .ovpn, .conf or .txt files (share links also work)"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        var types: [UTType] = [.plainText, .data]
        if let ovpn = UTType(filenameExtension: "ovpn") { types.append(ovpn) }
        if let conf = UTType(filenameExtension: "conf") { types.append(conf) }
        panel.allowedContentTypes = types
        if panel.runModal() == .OK {
            let urls = panel.urls
            let before = service.profiles.count
            for url in urls {
                service.importFile(url: url)
            }
            let added = service.profiles.count - before
            if added > 0 {
                vm.showToast("Imported \(added) config\(added == 1 ? "" : "s"). Press Ping to test.")
            }
        }
    }

    // MARK: Engines panel

    private var enginesPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(icon: "cpu", title: "Engines", subtitle: "Bundled proxy cores and optional system tunnel engines", tint: Theme.purple)
            engineRow(name: "Xray-core", role: "VLESS · VMess · Trojan · Shadowsocks · WireGuard", version: service.xrayVersion, path: service.xrayPath, tint: Theme.accent)
            engineRow(name: "sing-box", role: "Hysteria · Hysteria2 · TUIC · AnyTLS", version: service.singBoxVersion, path: service.singBoxPath, tint: Theme.purple)
            engineRow(name: "OpenVPN", role: "OpenVPN (.ovpn) system tunnel", version: service.openVPNVersion, path: service.openVPNPath, tint: Theme.orange)
            engineRow(name: "AmneziaWG", role: "AmneziaWG (.conf) system tunnel via awg-quick", version: service.amneziaWGPath == nil ? "Not found" : service.amneziaVersion, path: service.amneziaWGPath, tint: Theme.pink)

            HStack(spacing: 8) {
                Button {
                    Task { await service.installEngine() }
                } label: {
                    HStack(spacing: 6) {
                        if service.isInstallingEngine { ProgressView().controlSize(.mini) }
                        Image(systemName: "arrow.down.circle.fill")
                        Text(service.isInstallingEngine ? "Installing…" : "Download / Update Xray + sing-box")
                    }
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.purple))
                .disabled(service.isInstallingEngine || service.state == .connecting)
            }
            HStack(spacing: 8) {
                Button {
                    Task { await service.installOpenVPNEngine() }
                } label: {
                    Label(service.openVPNPath == nil ? "Install OpenVPN (Homebrew)" : "Reinstall / Update OpenVPN", systemImage: "lock.rotation")
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.orange))
                .disabled(service.isInstallingEngine || service.state == .connecting)

                Button {
                    Task {
                        await service.refreshEngines()
                        vm.showToast("Engine check complete: \(service.engineVersion)")
                    }
                } label: {
                    Label("Recheck", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.subtext))
                .disabled(service.isInstallingEngine || service.state == .connecting)
            }
            if !service.installMessage.isEmpty {
                Text(service.installMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Text("AmneziaWG needs awg-quick and amneziawg-go from the AmneziaWG project. If awg-quick is installed in a custom folder, set its path in Settings → V2Ray & Tunnel Client. Configs can be imported and pinged even without the engine.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .panel(padding: 18, radius: 20)
        .frame(width: 420)
    }

    private func engineRow(name: String, role: String, version: String, path: String?, tint: Color) -> some View {
        let ok = path != nil
        return HStack(spacing: 9) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(ok ? Theme.green : Theme.orange)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(name).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Theme.text)
                    Text(version)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(role)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if ok {
                Pill(text: "READY", color: Theme.green, compact: true)
            } else {
                Pill(text: "NOT FOUND", color: Theme.orange, compact: true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: Logs

    private var logPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(icon: "terminal.fill", title: "Engine Log", subtitle: "Last lines from the active engine", tint: Theme.subtext)
                Spacer()
                Button("Clear") { service.logs = [] }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.subtext))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(service.logs.suffix(40).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Theme.subtext)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(maxHeight: 120)
        }
        .panel(padding: 16, radius: 18)
    }

    // MARK: Helpers

    private func protoColor(_ proto: V2RayProtocol) -> Color {
        switch proto {
        case .vless: return Theme.accent
        case .vmess: return Theme.purple
        case .trojan: return Theme.orange
        case .shadowsocks: return Theme.pink
        case .wireguard: return Theme.green
        case .hysteria2: return Color(red: 0.98, green: 0.45, blue: 0.65)
        case .hysteria: return Color(red: 0.55, green: 0.65, blue: 1.0)
        case .tuic: return Color(red: 0.35, green: 0.80, blue: 1.0)
        case .anytls: return Color(red: 0.72, green: 0.55, blue: 1.0)
        case .openvpn: return Color(red: 1.0, green: 0.62, blue: 0.30)
        case .amneziawg: return Color(red: 0.95, green: 0.85, blue: 0.35)
        }
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - Profile edit sheet

struct ProfileEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var p: V2RayProfile
    let tint: Color
    let onSave: (V2RayProfile) -> Void

    init(profile: V2RayProfile, tint: Color, onSave: @escaping (V2RayProfile) -> Void) {
        _p = State(initialValue: profile)
        self.tint = tint
        self.onSave = onSave
    }

    private var isFileBased: Bool { p.proto == .openvpn || p.proto == .amneziawg || p.proto == .wireguard }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: p.proto.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Edit Config")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text("\(p.proto.rawValue) · engine \(p.engine.label)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(Theme.faint)
                }
                .buttonStyle(.plain)
            }

            field("Name") {
                inputField("My server", text: $p.name, mono: false)
            }
            HStack(spacing: 10) {
                field("Server address") { inputField("example.com", text: $p.address, mono: true) }
                field("Port") { inputField("443", text: Binding(get: { String(p.port) }, set: { p.port = Int($0.filter { $0.isNumber }) ?? p.port }), mono: true) }
                    .frame(width: 90)
            }

            if p.proto == .openvpn {
                HStack(spacing: 10) {
                    field("Username (if needed)") { inputField("username", text: $p.username, mono: false) }
                    field("Password (if needed)") { secureField("password", text: $p.password) }
                }
            }

            if isFileBased && p.engine.isLocalProxy == false {
                field("Config text (.conf / .ovpn)") {
                    TextEditor(text: $p.rawConfig)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(Theme.bgDeep.opacity(0.6), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        .frame(height: 150)
                }
            }

            if p.proto == .wireguard {
                HStack(spacing: 10) {
                    field("Private key") { secureField("base64 key", text: $p.privateKey) }
                    field("Peer public key") { inputField("base64 key", text: $p.peerPublicKey, mono: true) }
                }
            }

            Text("You can edit the name, server, port and login here. To change transport, SNI, REALITY keys and other protocol options, add the config again with a new link; PingPulse merges it with the same endpoint.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.subtext))
                Button("Save") {
                    var out = p
                    out.name = out.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if out.name.isEmpty { out.name = "\(out.proto.rawValue) \(out.address)" }
                    onSave(out)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle(tint: tint))
                .disabled(p.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || p.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 520)
        .background(Theme.bg)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold)).tracking(0.7).foregroundStyle(Theme.faint)
            content()
        }
    }

    private func inputField(_ placeholder: String, text: Binding<String>, mono: Bool) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .medium, design: mono ? .monospaced : .rounded))
            .foregroundStyle(Theme.text)
            .padding(8)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func secureField(_ placeholder: String, text: Binding<String>) -> some View {
        SecureField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(Theme.text)
            .padding(8)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}
