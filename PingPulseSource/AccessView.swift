import SwiftUI

struct AccessView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var envStore: EnvironmentStore
    @State private var scope: String = "All"
    @State private var expandedHost: String? = nil

    private var service: AccessService { vm.access }

    private var scopeTargets: [ProbeTarget] {
        if scope == "All" { return ProbeTarget.all }
        return ProbeTarget.all.filter { $0.category.rawValue == scope }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "Censorship & Access Detector",
                    subtitle: "Tests real DNS, TCP and TLS reachability of AI services, websites, game platforms, developer tools, VPN providers and news sites. Compares system DNS with public DoH to catch DNS tampering.",
                    icon: "shield.lefthalf.filled",
                    tint: Theme.pink,
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            Menu {
                                ForEach(["All"] + TargetCategory.allCases.map { $0.rawValue }, id: \.self) { item in
                                    Button(item) { scope = item }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(scope).font(.system(size: 11.5, weight: .semibold))
                                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                                }
                                .foregroundStyle(Theme.text)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                            Button {
                                Task { await service.scan(targets: scopeTargets) }
                            } label: {
                                HStack(spacing: 6) {
                                    if service.isScanning { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10)) }
                                    Image(systemName: "sparkle.magnifyingglass")
                                    Text(service.isScanning ? "Scanning \(service.completed)/\(service.total)…" : (service.testedCount > 0 ? "Rescan" : "Start Scan"))
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(tint: Theme.pink))
                            .disabled(service.isScanning)
                        }
                    )
                )

                if service.isScanning {
                    scanningStrip
                }

                verdictRow
                aiDetectorPanel
                customTesterPanel
                resultsSection
                environmentStrip
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
    }

    private var scanningStrip: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                ProgressView().controlSize(.small).tint(Theme.pink)
                Text(service.currentTargetName.isEmpty ? "Preparing probes…" : "Testing \(service.currentTargetName)…")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text("\(service.completed)/\(service.total)")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.subtext)
            }
            ProgressBar(value: service.progress, color: Theme.pink, height: 8)
        }
        .panel(padding: 13, radius: 15, glow: Theme.pink)
    }

    // MARK: Verdict

    private var verdictRow: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(icon: "checkmark.shield.fill", title: "Location Analysis & Verdict", subtitle: "What can your ISP see, block, or throttle on this connection?", tint: service.verdictColor)
                if service.testedCount == 0 {
                    EmptyHint(icon: "shield.lefthalf.filled", title: "Ready to scan", message: "\(ProbeTarget.all.count) targets across 6 categories. Typical scan takes under 20 seconds.")
                        .frame(height: 170)
                } else {
                    HStack(spacing: 20) {
                        ScoreRing(progress: service.opennessScore, valueText: "\(Int((service.opennessScore * 100).rounded()))%", caption: "Open", color: service.verdictColor, size: 138)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(service.verdictTitle)
                                .font(.system(size: 22, weight: .heavy, design: .rounded))
                                .foregroundStyle(service.verdictColor)
                            Text(service.filterTypeSummary)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.subtext)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 6) {
                                Pill(text: "\(service.accessibleCount) accessible", color: Theme.green, icon: "checkmark.circle.fill", compact: true)
                                Pill(text: "\(service.blockedCount) blocked", color: Theme.red, icon: "xmark.circle.fill", compact: true)
                                Pill(text: "\(service.timeoutCount) timeouts", color: Theme.orange, icon: "clock.badge.exclamationmark.fill", compact: true)
                            }
                            if let d = service.lastScanDate {
                                Text("Last scan: \(d.formatted(date: .omitted, time: .shortened)) · \(service.testedCount)/\(ProbeTarget.all.count) targets tested")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(Theme.faint)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    Text(noteForVerdict())
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .panel(padding: 18, radius: 20, glow: service.verdictColor)
            .frame(maxWidth: .infinity)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(TargetCategory.allCases) { cat in
                    categoryCard(cat)
                }
            }
            .frame(width: 400)
        }
    }

    private func noteForVerdict() -> String {
        switch service.verdictTitle {
        case "Open Internet":
            return "Your connection is open. No DNS, SNI or IP blocking was detected on the tested targets. AI tools and websites should work normally."
        case "Light Filtering":
            return "A few targets failed, mostly timeouts. This can be a CDN or firewall quirk, but check the failed rows below. If they matter to you, try DoH DNS or a TCP 443 VPN."
        case "Moderate Censorship":
            return "Blocking is measurable. Check the failed rows to see the filtering type. DNS-only blocks can be fixed with DoH / a different DNS. SNI/TLS blocks need a stealth VPN over TCP 443."
        default:
            return "Your network blocks many services. Use DNS Lab to unblock DNS-level filtering, and open VPN Compatibility to find a tunnel protocol that still works (WireGuard, OpenVPN or stealth TCP 443)."
        }
    }

    private func categoryCard(_ cat: TargetCategory) -> some View {
        let s = service.summary(for: cat)
        let ratio = s.tested > 0 ? Double(s.accessible) / Double(s.tested) : 0
        let selected = scope == cat.rawValue
        return Button {
            scope = selected ? "All" : cat.rawValue
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Image(systemName: cat.icon)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(cat.tint)
                        .frame(width: 24, height: 24)
                        .background(cat.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                    Text(cat.rawValue)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }
                if s.tested > 0 {
                    ProgressBar(value: ratio, color: ratio >= 0.9 ? Theme.green : (ratio >= 0.6 ? Theme.yellow : Theme.red), height: 5)
                    HStack {
                        Text("\(s.accessible)/\(s.tested) accessible")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.subtext)
                        Spacer()
                        if s.blocked > 0 {
                            Text("\(s.blocked) blocked").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Theme.red)
                        }
                    }
                } else {
                    Text("Not tested yet").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.faint)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selected ? cat.tint.opacity(0.15) : Theme.card.opacity(0.9))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(selected ? cat.tint.opacity(0.45) : Theme.stroke, lineWidth: 1))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: AI detector

    private var aiDetectorPanel: some View {
        let aiTargets = ProbeTarget.all.filter { $0.category == .ai }
        let summary = service.aiSummary
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(icon: "sparkles", title: "AI Services Detector", subtitle: "Checks if your ISP or country blocks AI assistants and APIs, and shows exactly how (DNS, TLS/SNI, or IP).", tint: Theme.purple)
                Spacer()
                if summary.tested > 0 {
                    Pill(text: summary.blockedNames.isEmpty ? "ALL AI ACCESSIBLE" : "\(summary.blockedNames.count) AI BLOCKED", color: summary.blockedNames.isEmpty ? Theme.green : Theme.red, icon: summary.blockedNames.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                }
            }
            if summary.tested == 0 {
                Text("Run a scan to test \(aiTargets.count) AI services: \(aiTargets.prefix(6).map { $0.name }.joined(separator: ", ")) and more.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.subtext)
            } else {
                HStack(spacing: 14) {
                    ScoreRing(progress: Double(summary.accessible) / Double(max(summary.tested, 1)), valueText: "\(summary.accessible)/\(summary.tested)", caption: "AI OK", color: summary.accessible == summary.tested ? Theme.green : (summary.accessible == 0 ? Theme.red : Theme.purple), size: 96)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(summary.accessible == summary.tested ? "All tested AI services work on your connection." : "\(summary.tested - summary.accessible) AI service(s) blocked or unreachable.")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        if !summary.blockedNames.isEmpty {
                            Text("Blocked: \(summary.blockedNames.joined(separator: ", "))")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Theme.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("Fix DNS-level AI blocks in DNS Lab. For SNI/IP blocks, use a TLS-over-443 VPN or Xray/VLESS Reality from VPN Compatibility.")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.subtext)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(aiTargets) { t in
                        let r = service.result(for: t)
                        HStack(spacing: 6) {
                            Image(systemName: r.status.icon)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(r.status.color)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.name)
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(1)
                                Text(r.status.label)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(r.status.color)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(r.status.color.opacity(r.status == .pending ? 0.03 : 0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(r.status.color.opacity(0.15), lineWidth: 1))
                    }
                }
            }
        }
        .panel(padding: 18, radius: 20, glow: Theme.purple)
    }

    // MARK: Custom tester

    private var customTesterPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(icon: "magnifyingglass.circle.fill", title: "Test Any Website or Service", subtitle: "Type a domain or URL. The detector checks system DNS, compares it with public DoH, opens TCP 443 and runs a real TLS/HTTP request.", tint: Theme.accent)
            HStack(spacing: 8) {
                Image(systemName: "globe")
                    .foregroundStyle(Theme.subtext)
                TextField("example.com or https://example.com", text: Binding(get: { service.customDomain }, set: { service.customDomain = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .padding(9)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    .onSubmit { Task { await service.testCustom() } }
                Button {
                    Task { await service.testCustom() }
                } label: {
                    HStack(spacing: 6) {
                        if service.isCustomTesting { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10)) }
                        Image(systemName: "bolt.fill")
                        Text(service.isCustomTesting ? "Testing…" : "Test")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                .disabled(service.isCustomTesting || service.customDomain.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let r = service.customResult {
                resultDetail(r, expanded: true)
            }
        }
        .panel(padding: 18, radius: 20)
    }

    // MARK: Results

    private var resultsSection: some View {
        let cats: [TargetCategory] = scope == "All" ? TargetCategory.allCases : (TargetCategory.allCases.filter { $0.rawValue == scope })
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(cats) { cat in
                let targets = ProbeTarget.all.filter { $0.category == cat }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionHeader(icon: cat.icon, title: cat.rawValue, subtitle: "\(targets.count) targets", tint: cat.tint)
                        let s = service.summary(for: cat)
                        if s.tested > 0 {
                            Spacer()
                            Pill(text: "\(s.accessible)/\(s.tested) OK", color: s.accessible == s.tested ? Theme.green : (s.accessible == 0 ? Theme.red : Theme.orange), compact: true)
                        }
                    }
                    VStack(spacing: 5) {
                        ForEach(targets) { t in
                            let r = service.result(for: t)
                            resultRow(r)
                        }
                    }
                }
                .panel(padding: 16, radius: 18)
            }
        }
    }

    private func resultRow(_ r: AccessResult) -> some View {
        let expanded = expandedHost == r.target.host
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    expandedHost = expanded ? nil : r.target.host
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: r.status.icon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(r.status.color)
                        .frame(width: 26, height: 26)
                        .background(r.status.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(r.target.name)
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.text)
                            if r.dnsTampered {
                                Pill(text: "DNS TAMPERED", color: Theme.red, icon: "exclamationmark.triangle.fill", compact: true)
                            }
                        }
                        Text(r.target.host)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.subtext)
                    }
                    Spacer(minLength: 8)
                    if r.status == .testing {
                        ProgressView().controlSize(.mini)
                    }
                    if let http = r.httpStatus, r.status == .accessible {
                        Text("HTTP \(http)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.faint)
                    }
                    if let ms = r.latencyMs {
                        Text(latencyLabel(ms))
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(latencyColor(ms))
                            .frame(width: 66, alignment: .trailing)
                    }
                    Pill(text: r.status.label, color: r.status.color, compact: true)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.faint)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded {
                resultDetail(r, expanded: false)
                    .padding(.horizontal, 46)
                    .padding(.bottom, 10)
                    .padding(.top, 2)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(expanded ? Color.white.opacity(0.055) : Color.white.opacity(0.028))
        )
    }

    @ViewBuilder
    private func resultDetail(_ r: AccessResult, expanded: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(r.detail.isEmpty ? r.status.label : r.detail)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(r.status.isFailed ? Theme.orange : Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SYSTEM DNS").font(.system(size: 8.5, weight: .bold)).tracking(0.7).foregroundStyle(Theme.faint)
                    Text(r.systemIPs.isEmpty ? "no answer" : r.systemIPs.joined(separator: ", "))
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .textSelection(.enabled)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("PUBLIC DoH TRUTH").font(.system(size: 8.5, weight: .bold)).tracking(0.7).foregroundStyle(Theme.faint)
                    Text(r.truthIPs.isEmpty ? "DoH unavailable" : r.truthIPs.joined(separator: ", "))
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .textSelection(.enabled)
                }
                if let ms = r.latencyMs {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TLS / HTTP").font(.system(size: 8.5, weight: .bold)).tracking(0.7).foregroundStyle(Theme.faint)
                        Text("\(r.httpStatus.map { "HTTP \($0)" } ?? "—") · \(latencyLabel(ms))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.text)
                    }
                }
            }
            if expanded {
                HStack(spacing: 6) {
                    Pill(text: r.status.label, color: r.status.color, compact: true)
                    if !r.target.note.isEmpty { Text(r.target.note).font(.system(size: 11)).foregroundStyle(Theme.subtext) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.black.opacity(expanded ? 0.10 : 0.18), in: RoundedRectangle(cornerRadius: 9))
    }

    private var environmentStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(icon: "info.circle.fill", title: "Network Environment", subtitle: "The path your probes travel through.", tint: Theme.accent)
            HStack(spacing: 10) {
                MiniFact(icon: "building.2.fill", label: "ISP", value: envStore.env.ispLine, color: Theme.accent)
                MiniFact(icon: "mappin.and.ellipse", label: "Location", value: envStore.env.locationLine, color: Theme.green)
                MiniFact(icon: "number", label: "Public IP", value: envStore.env.publicIP, color: Theme.yellow)
                MiniFact(icon: "network", label: "DNS Servers", value: envStore.env.dnsText, color: Theme.purple)
                MiniFact(icon: "lock.shield.fill", label: "VPN / Proxy", value: envStore.env.isVPNActive ? (envStore.env.connectedVPNs.first ?? "Active") : "None detected", color: envStore.env.isVPNActive ? Theme.pink : Theme.green)
            }
        }
        .panel(padding: 16, radius: 18)
    }
}
