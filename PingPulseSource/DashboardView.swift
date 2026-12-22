import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var envStore: EnvironmentStore
    @State private var cfSamples: [Double] = []
    @State private var googleSamples: [Double] = []
    @State private var lastCF: Double? = nil
    @State private var lastGoogle: Double? = nil
    @State private var pulseTask: Task<Void, Never>? = nil
    @State private var appeared = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "Network Command Center",
                    subtitle: "Live latency, ISP identity, censorship openness, AI access and VPN status on one screen.",
                    icon: "square.grid.2x2.fill",
                    tint: Theme.accent,
                    trailing: AnyView(
                        Pill(text: envStore.env.isVPNActive ? "TRAFFIC IN VPN TUNNEL" : "DIRECT ISP PATH", color: envStore.env.isVPNActive ? Theme.purple : Theme.green, icon: envStore.env.isVPNActive ? "lock.shield.fill" : "bolt.fill")
                    )
                )

                heroRow
                opennessRow
                quickActionsRow
                previewsRow
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
        .onAppear {
            if !appeared {
                appeared = true
                startPulse()
            }
        }
        .onDisappear {
            pulseTask?.cancel()
            pulseTask = nil
            appeared = false
        }
    }

    private func startPulse() {
        pulseTask?.cancel()
        pulseTask = Task {
            while !Task.isCancelled {
                async let a = PingEngine.pingOnce(host: "1.1.1.1", timeoutMs: 900)
                async let b = PingEngine.pingOnce(host: "8.8.8.8", timeoutMs: 900)
                let (va, vb) = await (a, b)
                await MainActor.run {
                    lastCF = va
                    lastGoogle = vb
                    if let va { cfSamples.append(va); if cfSamples.count > 70 { cfSamples.removeFirst() } }
                    if let vb { googleSamples.append(vb); if googleSamples.count > 70 { googleSamples.removeFirst() } }
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private var pingColor: Color {
        if lastCF == nil { return Theme.orange }
        return latencyColor(lastCF)
    }

    // MARK: Hero

    private var heroRow: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    SectionHeader(icon: "wifi", title: "Your Connection", subtitle: "\(envStore.env.ispLine) · \(envStore.env.locationLine)", tint: Theme.accent)
                    Spacer(minLength: 8)
                    HStack(spacing: 5) {
                        Circle().fill(Theme.green).frame(width: 6, height: 6)
                        Text("LIVE PULSE").font(.system(size: 9.5, weight: .bold)).tracking(0.8).foregroundStyle(Theme.green)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.green.opacity(0.12), in: Capsule())
                }

                HStack(alignment: .center, spacing: 20) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("LATENCY TO 1.1.1.1")
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.9)
                            .foregroundStyle(Theme.subtext)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(lastCF.map { String(format: "%.0f", $0) } ?? "—")
                                .font(.system(size: 46, weight: .heavy, design: .rounded))
                                .foregroundStyle(pingColor)
                                .contentTransition(.numericText())
                            Text("ms")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.subtext)
                        }
                        HStack(spacing: 6) {
                            Pill(text: jitterText(cfSamples), color: Theme.accent, icon: "waveform", compact: true)
                            Pill(text: "Google \(lastGoogle.map { String(format: "%.0f ms", $0) } ?? "—")", color: latencyColor(lastGoogle), compact: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        MiniSparkline(values: cfSamples.isEmpty ? [10, 10] : cfSamples, color: Theme.accent, lineWidth: 2.2)
                            .frame(height: 74)
                        Text("\(cfSamples.count) live samples")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Theme.faint)
                    }
                    .frame(maxWidth: .infinity)
                }

                HStack(spacing: 8) {
                    MiniFact(icon: "network", label: "Interface", value: envStore.env.interfaceName, color: Theme.accent)
                    MiniFact(icon: "server.rack", label: "DNS", value: envStore.env.dnsServers.first ?? "DHCP", color: Theme.green)
                    MiniFact(icon: envStore.env.isVPNActive ? "lock.shield.fill" : "checkmark.shield.fill", label: "VPN / Proxy", value: vpnValue, color: envStore.env.isVPNActive ? Theme.purple : Theme.green)
                    MiniFact(icon: "mappin.and.ellipse", label: "Public IP", value: envStore.env.publicIP, color: Theme.yellow)
                }
            }
            .panel(padding: 18, radius: 20, glow: Theme.accent)
            .frame(maxWidth: .infinity)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                StatCard(
                    title: "Internet Openness",
                    value: vm.access.testedCount > 0 ? "\(Int((vm.access.opennessScore * 100).rounded()))%" : "—",
                    subtitle: vm.access.testedCount > 0 ? "\(vm.access.accessibleCount)/\(vm.access.testedCount) targets reachable" : "Run the access scan",
                    icon: "shield.lefthalf.filled",
                    color: vm.access.testedCount > 0 ? vm.access.verdictColor : Theme.pink
                )
                let ai = vm.access.aiSummary
                StatCard(
                    title: "AI Services",
                    value: ai.tested > 0 ? "\(ai.accessible)/\(ai.tested)" : "—",
                    subtitle: ai.tested > 0 ? (ai.blockedNames.isEmpty ? "All tested AI tools work" : "Blocked: \(ai.blockedNames.prefix(2).joined(separator: ", "))") : "AI detector not run yet",
                    icon: "sparkles",
                    color: Theme.purple
                )
                let allowedProtocols = vm.vpn.probes.filter { $0.status == .allowed }.count
                StatCard(
                    title: "VPN Protocols",
                    value: vm.vpn.lastScanDate == nil ? "—" : "\(allowedProtocols)/\(vm.vpn.probes.count)",
                    subtitle: vm.vpn.lastScanDate == nil ? "Run VPN compatibility scan" : vpnProtocolHint,
                    icon: "lock.shield.fill",
                    color: Theme.purple
                )
                StatCard(
                    title: "Fastest DNS",
                    value: vm.dns.fastestProvider?.avgMs.map { String(format: "%.0f ms", $0) } ?? "—",
                    subtitle: vm.dns.fastestProvider.map { "\($0.provider.name) · \($0.provider.primaryIP)" } ?? "Benchmark DNS in DNS Lab",
                    icon: "network",
                    color: Color(red: 0.42, green: 0.74, blue: 1.0)
                )
            }
            .frame(width: 398)
        }
    }

    private var vpnValue: String {
        if !envStore.env.connectedVPNs.isEmpty { return envStore.env.connectedVPNs.joined(separator: ", ") }
        if !envStore.env.proxySummary.isEmpty { return envStore.env.proxySummary.first ?? "Proxy" }
        if !envStore.env.vpnInterfaces.isEmpty { return envStore.env.vpnInterfaces.joined(separator: ", ") }
        return "None"
    }

    private var vpnProtocolHint: String {
        let allowed = vm.vpn.probes.filter { $0.status == .allowed }.map { $0.name }
        if allowed.isEmpty { return "No probe finished" }
        return "Works: \(allowed.prefix(2).joined(separator: ", "))"
    }

    private func jitterText(_ samples: [Double]) -> String {
        guard samples.count > 1 else { return "Jitter —" }
        var sum = 0.0
        for i in 1..<samples.count { sum += abs(samples[i] - samples[i - 1]) }
        return String(format: "Jitter %.1f ms", sum / Double(samples.count - 1))
    }

    // MARK: Openness row

    private var opennessRow: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(icon: "shield.lefthalf.filled", title: "Censorship & Access", subtitle: "Checks DNS blocking, SNI/TLS filtering and IP-level blocks against public DoH truth.", tint: Theme.pink)
                if vm.access.testedCount == 0 {
                    EmptyHint(icon: "sparkle.magnifyingglass", title: "No access scan yet", message: "Scan \(ProbeTarget.all.count) websites, AI services, game platforms and VPN sites to see what your ISP allows.")
                        .frame(height: 150)
                } else {
                    HStack(spacing: 20) {
                        ScoreRing(progress: vm.access.opennessScore, valueText: "\(Int((vm.access.opennessScore * 100).rounded()))%", caption: "Open", color: vm.access.verdictColor, size: 124)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(vm.access.verdictTitle)
                                .font(.system(size: 19, weight: .bold, design: .rounded))
                                .foregroundStyle(vm.access.verdictColor)
                            Text(vm.access.filterTypeSummary)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Theme.subtext)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 6) {
                                Pill(text: "\(vm.access.accessibleCount) OK", color: Theme.green, compact: true)
                                Pill(text: "\(vm.access.blockedCount) blocked", color: Theme.red, compact: true)
                                Pill(text: "\(vm.access.timeoutCount) timeouts", color: Theme.orange, compact: true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 10) {
                        ForEach(vm.access.categoryScores, id: \.0) { item in
                            VStack(spacing: 5) {
                                Text(item.0.rawValue.components(separatedBy: " ").first ?? "")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(Theme.subtext)
                                    .lineLimit(1)
                                ProgressBar(value: item.2 > 0 ? Double(item.1) / Double(item.2) : 0, color: item.0.tint, height: 5)
                                Text("\(item.1)/\(item.2)")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(item.2 > 0 ? Theme.text : Theme.faint)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                Button {
                    withAnimation { vm.selectedTab = .access }
                    Task { if vm.access.testedCount == 0 { await vm.access.scan() } }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "shield.lefthalf.filled")
                        Text(vm.access.isScanning ? "Scanning \(vm.access.completed)/\(vm.access.total)…" : "Open Censorship & Access")
                    }
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.pink))
            }
            .panel(padding: 18, radius: 20)
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(icon: "sparkles", title: "AI Services Detector", subtitle: "Are ChatGPT, Claude, Gemini and other AI tools reachable?", tint: Theme.purple)
                let ai = vm.access.aiSummary
                if ai.tested == 0 {
                    EmptyHint(icon: "sparkles", title: "Not tested yet", message: "Run the access scan. \(ProbeTarget.all.filter { $0.category == .ai }.count) AI services are tested with real DNS, TCP and TLS requests.")
                        .frame(height: 96)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(ai.accessible)")
                            .font(.system(size: 34, weight: .heavy, design: .rounded))
                            .foregroundStyle(ai.accessible == ai.tested ? Theme.green : (ai.accessible == 0 ? Theme.red : Theme.orange))
                        Text("of \(ai.tested) AI services accessible")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.subtext)
                        Spacer()
                    }
                    ProgressBar(value: Double(ai.accessible) / Double(max(ai.tested, 1)), color: ai.accessible == ai.tested ? Theme.green : Theme.purple, height: 8)
                    if ai.blockedNames.isEmpty {
                        Text("All tested AI services are reachable on this connection.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.subtext)
                    } else {
                        Text("Blocked or unreachable: \(ai.blockedNames.joined(separator: ", "))")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Tip: test DNS providers in DNS Lab (DoH / Shecan / Electro) and check VPN Compatibility for TCP 443 stealth tunnels.")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.subtext)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .panel(padding: 18, radius: 20)
            .frame(width: 360)
        }
    }

    // MARK: Quick actions

    private var quickActionsRow: some View {
        HStack(spacing: 12) {
            QuickAction(icon: "shield.lefthalf.filled", title: "Run Access Scan", subtitle: "Censorship + AI detector", color: Theme.pink) {
                withAnimation { vm.selectedTab = .access }
                Task { await vm.access.scan() }
            }
            QuickAction(icon: "lock.shield.fill", title: "Test VPN Support", subtitle: "Which VPNs work on your ISP", color: Theme.purple) {
                withAnimation { vm.selectedTab = .vpn }
                Task { await vm.vpn.scanAll() }
            }
            QuickAction(icon: "network", title: "Benchmark DNS", subtitle: "Find the fastest resolver", color: Theme.accent) {
                withAnimation { vm.selectedTab = .dnsLab }
                Task { await vm.dns.benchmark() }
            }
            QuickAction(icon: "waveform.path.ecg", title: "Ping All Hosts", subtitle: "ICMP & TCP latency lab", color: Theme.green) {
                withAnimation { vm.selectedTab = .pingLab }
                vm.ping.runBatch()
            }
            QuickAction(icon: "flame.fill", title: "Freeze Bandwidth Hogs", subtitle: "Reclaim background traffic", color: Theme.orange) {
                withAnimation { vm.selectedTab = .hogs }
            }
            QuickAction(icon: "slider.horizontal.3", title: "Optimize Latency", subtitle: "AWDL, TCP ACK, DNS cache", color: Theme.yellow) {
                withAnimation { vm.selectedTab = .tweaks }
            }
        }
    }

    // MARK: Previews

    private var previewsRow: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeader(icon: "gamecontroller.fill", title: "Game Region Latency", subtitle: "Quick look at the regions in the Game Latency matrix.", tint: Theme.yellow)
                    Spacer()
                    Button("Benchmark") {
                        withAnimation { vm.selectedTab = .gameLatency }
                        Task { await vm.game.benchmarkGames() }
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.yellow))
                }
                ForEach(vm.game.gameResults.prefix(5)) { r in
                    HStack(spacing: 10) {
                        Image(systemName: r.server.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.yellow)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.server.gameTitle).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text).lineLimit(1)
                            Text(r.server.regionName).font(.system(size: 10.5)).foregroundStyle(Theme.subtext).lineLimit(1)
                        }
                        Spacer()
                        if r.isTesting {
                            ProgressView().controlSize(.mini)
                        } else {
                            Text(latencyLabel(r.avg))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(latencyColor(r.avg))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .panel(padding: 18, radius: 20)
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionHeader(icon: "sparkles", title: "AI Service Snapshot", subtitle: "Live reachability from the access scan.", tint: Theme.purple)
                    Spacer()
                    Button("Open Access") {
                        withAnimation { vm.selectedTab = .access }
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.purple))
                }
                let aiTargets = ProbeTarget.all.filter { $0.category == .ai }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(aiTargets.prefix(10)) { t in
                        let r = vm.access.result(for: t)
                        HStack(spacing: 6) {
                            Image(systemName: r.status.icon)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(r.status.color)
                            Text(t.name)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if r.status == .testing {
                                ProgressView().controlSize(.mini)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
            .panel(padding: 18, radius: 20)
            .frame(maxWidth: .infinity)
        }
    }
}

struct MiniFact: View {
    let icon: String
    let label: String
    let value: String
    var color: Color = Theme.accent

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 22, height: 22)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(label.uppercased())
                    .font(.system(size: 8.5, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(Theme.faint)
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct QuickAction: View {
    let icon: String
    let title: String
    let subtitle: String
    var color: Color = Theme.accent
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 32, height: 32)
                    .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text(title)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(hover ? 0.19 : 0.11), Theme.card.opacity(0.92)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(color.opacity(hover ? 0.4 : 0.2), lineWidth: 1))
            )
            .scaleEffect(hover ? 1.015 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}
