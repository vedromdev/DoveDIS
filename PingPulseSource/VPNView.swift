import SwiftUI

struct VPNView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var envStore: EnvironmentStore

    private var service: VPNService { vm.vpn }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "VPN Compatibility Detector",
                    subtitle: "Sends real probe traffic to find which VPN protocols pass your ISP: WireGuard handshake, OpenVPN TCP, stealth TLS-over-443, DoH/DoT and UDP. Then recommends VPNs that will work.",
                    icon: "lock.shield.fill",
                    tint: Theme.purple,
                    trailing: AnyView(
                        Button {
                            Task { await service.scanAll() }
                        } label: {
                            HStack(spacing: 6) {
                                if service.isScanning { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10)) }
                                Image(systemName: "dot.radiowaves.left.and.right")
                                Text(service.isScanning ? "Testing… \(Int(service.progress * 100))%" : "Run VPN Scan")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.purple))
                        .disabled(service.isScanning)
                    )
                )

                if service.isScanning {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            ProgressView().controlSize(.small).tint(Theme.purple)
                            Text(service.scanNote).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
                            Spacer()
                            Text("\(Int(service.progress * 100))%").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(Theme.subtext)
                        }
                        ProgressBar(value: service.progress, color: Theme.purple, height: 8)
                    }
                    .panel(padding: 13, radius: 15, glow: Theme.purple)
                }

                activeConnectionPanel

                HStack(alignment: .top, spacing: 16) {
                    protocolPanel
                    summaryPanel
                }

                providersPanel
                customEndpointPanel
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
    }

    // MARK: Active connection

    private var activeConnectionPanel: some View {
        let env = envStore.env
        return HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill((env.isVPNActive ? Theme.purple : Theme.green).opacity(0.16))
                    .frame(width: 50, height: 50)
                Image(systemName: env.isVPNActive ? "lock.shield.fill" : "checkmark.shield.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(env.isVPNActive ? Theme.purple : Theme.green)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(env.isVPNActive ? "VPN / Proxy is ACTIVE on this Mac" : "No VPN or proxy detected")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    if env.isVPNActive { Pill(text: "TUNNEL ACTIVE", color: Theme.purple, icon: "lock.fill", compact: true) }
                }
                if env.isVPNActive {
                    Text("\(env.connectedVPNs.isEmpty ? "Tunnel" : env.connectedVPNs.joined(separator: ", ")) · interfaces: \(env.vpnInterfaces.isEmpty ? "—" : env.vpnInterfaces.joined(separator: ", "))\(env.proxySummary.isEmpty ? "" : " · proxy: \(env.proxySummary.joined(separator: ", "))")")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.subtext)
                    Text("Protocol tests below run INSIDE your active VPN. Disconnect it and rescan to measure your raw ISP.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.orange)
                } else {
                    Text("Public IP \(env.publicIP) · \(env.ispLine) · DNS \(env.dnsText)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(env.allVPNProfiles)")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("VPN PROFILES CONFIGURED")
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(Theme.faint)
            }
        }
        .panel(padding: 16, radius: 20)
    }

    // MARK: Protocols

    private var protocolPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(icon: "waveform.badge.magnifyingglass", title: "Protocol Probes", subtitle: "Real traffic probes from this connection. No fake or estimated results.", tint: Theme.purple)
            VStack(spacing: 6) {
                ForEach(service.probes) { row in
                    probeRow(row)
                }
            }
            if !service.scanNote.isEmpty && !service.isScanning {
                Text(service.scanNote)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.subtext)
            }
        }
        .panel(padding: 18, radius: 20, glow: Theme.purple)
        .frame(maxWidth: .infinity)
    }

    private func probeRow(_ row: VPNProbeRow) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: row.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(row.status == .allowed ? Theme.green : (row.status == .blocked ? Theme.red : Theme.subtext))
                .frame(width: 28, height: 28)
                .background((row.status == .allowed ? Theme.green : (row.status == .blocked ? Theme.red : Theme.subtext)).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(row.name)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Pill(text: row.transport, color: Theme.faint, compact: true)
                }
                Text(row.endpointDetail)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                if !row.note.isEmpty {
                    Text(row.note)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(row.status == .allowed ? Theme.subtext : Theme.orange.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1)
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 4) {
                if row.status == .testing {
                    ProgressView().controlSize(.mini)
                }
                if let ms = row.latencyMs, row.status == .allowed {
                    Text(latencyLabel(ms))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(latencyColor(ms))
                }
                Pill(text: row.status.label, color: row.status.color, icon: row.status.icon, compact: true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(row.status.color.opacity(row.status == .pending ? 0.025 : 0.07))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(row.status.color.opacity(row.status == .pending ? 0.05 : 0.18), lineWidth: 1))
        )
    }

    private var summaryPanel: some View {
        let allowed = service.probes.filter { $0.status == .allowed }
        let blocked = service.probes.filter { $0.status == .blocked }
        let inconclusive = service.probes.filter { $0.status == .inconclusive }
        let tested = service.probes.filter { $0.status != .pending && $0.status != .testing }
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(icon: "checklist", title: "What Works Here", subtitle: "Quick summary for your ISP.", tint: Theme.green)
            if tested.isEmpty {
                EmptyHint(icon: "lock.shield.fill", title: "Not scanned yet", message: "Press Run VPN Scan to test which protocols pass your network.")
                    .frame(height: 190)
            } else {
                HStack(spacing: 10) {
                    StatCard(title: "Allowed", value: "\(allowed.count)", subtitle: allowed.first?.name ?? "None", icon: "checkmark.shield.fill", color: Theme.green)
                    StatCard(title: "Blocked", value: "\(blocked.count)", subtitle: blocked.first?.name ?? "None", icon: "xmark.shield.fill", color: Theme.red)
                    StatCard(title: "Unclear", value: "\(inconclusive.count)", subtitle: "Needs manual check", icon: "questionmark.diamond.fill", color: Theme.yellow)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("BEST OPTIONS ON THIS NETWORK")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.faint)
                    if service.protocolStates[.wireGuard] == .allowed {
                        AdviceRow(icon: "bolt.shield.fill", color: Theme.green, text: "WireGuard works. Use WARP, Proton VPN Free, Windscribe or Mullvad.")
                    } else {
                        AdviceRow(icon: "bolt.slash.fill", color: Theme.red, text: "WireGuard handshake did not pass. Skip WireGuard-only apps (like WARP).")
                    }
                    if service.protocolStates[.openVPNTCP] == .allowed {
                        AdviceRow(icon: "lock.rotation", color: Theme.green, text: "OpenVPN TCP 443 works. Riseup VPN and OpenVPN apps on port 443 should connect.")
                    } else if service.protocolStates[.openVPNTCP] == .inconclusive {
                        AdviceRow(icon: "questionmark.circle.fill", color: Theme.yellow, text: "OpenVPN TCP 443 was not fully confirmed. Test a server in the custom tester below.")
                    }
                    if service.protocolStates[.stealthTCP] == .allowed {
                        AdviceRow(icon: "eye.slash.fill", color: Theme.green, text: "Stealth VPN over TCP 443 works. Use Xray/VLESS Reality, Shadowsocks, Outline or the stealth mode of your VPN app.")
                    } else {
                        AdviceRow(icon: "eye.slash.fill", color: Theme.red, text: "TLS over TCP 443 failed. Stealth VPNs will not work until HTTPS works.")
                    }
                    if service.probeState("DoH (HTTPS DNS)") == .allowed {
                        AdviceRow(icon: "network.badge.shield.half.filled", color: Theme.green, text: "DoH works. Switch DNS to Cloudflare DoH to bypass DNS-level blocks.")
                    }
                    if service.probeState("DoT (TCP 853)") == .blocked {
                        AdviceRow(icon: "lock.slash.fill", color: Theme.yellow, text: "DoT port 853 is blocked. Keep using DoH or plain DNS over UDP 53.")
                    }
                    if service.protocolStates[.ikev2] == .allowed {
                        AdviceRow(icon: "key.horizontal.fill", color: Theme.green, text: "UDP 500/4500 passed. IKEv2/IPsec VPNs have a good chance to work.")
                    }
                }
                .padding(12)
                .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .panel(padding: 18, radius: 20)
        .frame(width: 430)
    }

    // MARK: Providers

    private var providersPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(icon: "hand.thumbsup.fill", title: "VPNs That Should Work on Your Connection", subtitle: "Ranked by protocol support, provider site reachability and free-tier fit. Free tiers are marked.", tint: Theme.green)
                Spacer()
                if service.lastScanDate == nil {
                    Pill(text: "NOT TESTED", color: Theme.faint, compact: true)
                }
            }
            if service.lastScanDate == nil && !service.isScanning {
                EmptyHint(icon: "lock.shield.fill", title: "Run the VPN scan first", message: "It tests WireGuard, OpenVPN TCP 443, stealth TLS 443, DoH, DoT and general UDP, then scores each VPN provider for your network.")
                    .frame(height: 140)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(service.providerResults) { r in
                        providerCard(r)
                    }
                }
            }
        }
        .panel(padding: 18, radius: 20)
    }

    private func providerCard(_ r: VPNProviderResult) -> some View {
        let p = r.provider
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: r.level == .likelyWorks ? "checkmark.seal.fill" : (r.level == .maybeWorks ? "exclamationmark.triangle.fill" : "xmark.octagon.fill"))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(r.level.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.name)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text(p.freeTier)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.subtext)
                }
                Spacer()
                Pill(text: r.level.rawValue, color: r.level.color, compact: true)
            }
            HStack(spacing: 5) {
                ForEach(p.protocols, id: \.self) { proto in
                    let st = service.protocolStates[proto] ?? .pending
                    Pill(text: proto.rawValue, color: st == .allowed ? Theme.green : (st == .blocked ? Theme.red : Theme.subtext), icon: st == .allowed ? "checkmark" : (st == .blocked ? "xmark" : nil), compact: true)
                }
            }
            Text(p.summary)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.subtext)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(r.reasons, id: \.self) { reason in
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "arrow.right").font(.system(size: 8, weight: .bold)).foregroundStyle(r.level.color).padding(.top, 3)
                    Text(reason)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(p.note)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let site = r.siteReachable {
                    Pill(text: site ? "Website reachable" : "Website blocked", color: site ? Theme.green : Theme.red, icon: site ? "globe" : "globe.badge.chevron.backward", compact: true)
                }
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "gauge.with.needle.fill").font(.system(size: 9)).foregroundStyle(Theme.subtext)
                    ProgressBar(value: Double(r.score) / 100.0, color: r.level.color, height: 5).frame(width: 64)
                    Text("\(r.score)").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Theme.subtext)
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(LinearGradient(colors: [r.level.color.opacity(0.10), Theme.card.opacity(0.92)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(r.level.color.opacity(0.25), lineWidth: 1))
        )
    }

    // MARK: Custom endpoint

    private var customEndpointPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(icon: "server.rack", title: "Test a VPN Server Endpoint", subtitle: "Enter your VPN server host and port. Checks DNS, TCP, TLS, or sends a WireGuard handshake for WARP-compatible servers.", tint: Theme.accent)
            HStack(spacing: 8) {
                TextField("vpn.example.com or 1.2.3.4", text: Binding(get: { service.customHost }, set: { service.customHost = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(9)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                TextField("Port", text: Binding(get: { service.customPort }, set: { service.customPort = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 58)
                    .padding(9)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                Picker("", selection: Binding(get: { service.customMode }, set: { service.customMode = $0 })) {
                    ForEach(VPNService.customModes, id: \.self) { m in
                        Text(m).tag(m)
                    }
                }
                .labelsHidden()
                .frame(width: 270)
                Button {
                    Task { await service.testCustomEndpoint() }
                } label: {
                    HStack(spacing: 6) {
                        if service.customRunning { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10)) }
                        Image(systemName: "bolt.fill")
                        Text(service.customRunning ? "Testing…" : "Test Endpoint")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                .disabled(service.customRunning || service.customHost.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let r = service.customResult {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: r.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(r.ok ? Theme.green : Theme.red)
                        Text("\(r.host):\(r.port) · \(r.mode)")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        Spacer()
                        if let ips = r.ips.first {
                            Pill(text: ips, color: Theme.accent, compact: true)
                        }
                        if let ms = r.latencyMs {
                            Pill(text: latencyLabel(ms), color: latencyColor(ms), compact: true)
                        }
                    }
                    Text(r.summary)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.text)
                    if !r.tcpDetail.isEmpty {
                        Text(r.tcpDetail).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.subtext)
                    }
                    if !r.tlsDetail.isEmpty {
                        Text(r.tlsDetail).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.subtext)
                    }
                    if !r.udpDetail.isEmpty {
                        Text(r.udpDetail).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.subtext)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .panel(padding: 18, radius: 20)
    }
}

struct AdviceRow: View {
    let icon: String
    let color: Color
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 16)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.text.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

