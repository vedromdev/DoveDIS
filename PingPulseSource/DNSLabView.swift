import SwiftUI
import Charts

struct DNSLabView: View {
    @EnvironmentObject var vm: AppViewModel
    @State private var categoryFilter: String = "All"
    @State private var selectedPingProvider: DNSProvider = DNSProvider.all[0]
    @State private var resolveProvider: DNSProvider = DNSProvider.all[0]
    @State private var showAllProviders = false

    private var service: DNSLabService { vm.dns }

    private var categories: [String] {
        ["All"] + Array(Set(service.providers.map { $0.category })).sorted()
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "DNS Lab",
                    subtitle: "Benchmark 20 public resolvers with real UDP DNS packets, run DNS pings, resolve domains, and apply the fastest DNS with one click.",
                    icon: "network",
                    tint: Color(red: 0.42, green: 0.74, blue: 1.0),
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            Button { Task { await service.resetToDefault() } } label: { Label("Reset to DHCP", systemImage: "arrow.uturn.backward.circle") }
                                .buttonStyle(SecondaryButtonStyle(tint: Theme.orange))
                            Button { Task { await service.flushCache() } } label: { Label("Flush Cache", systemImage: "trash.fill") }
                                .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                        }
                    )
                )

                currentConnectionStrip
                toolRow
                providerTable
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
        .task {
            await service.refreshCurrentDNS()
            selectedPingProvider = service.providers.first ?? DNSProvider.all[0]
            resolveProvider = service.providers.first ?? DNSProvider.all[0]
        }
    }

    private var currentConnectionStrip: some View {
        HStack(spacing: 14) {
            MiniFact(icon: "network", label: "Interface", value: service.activeInterfaceName, color: Theme.accent)
            MiniFact(icon: "wifi", label: "Network Service", value: service.activeServiceName, color: Theme.green)
            MiniFact(icon: "server.rack", label: "Active DNS", value: service.currentDNSServers.isEmpty ? "Automatic (DHCP)" : service.currentDNSServers.joined(separator: ", "), color: Theme.yellow)
            MiniFact(icon: "checkmark.seal.fill", label: "Last Applied", value: service.lastAppliedProvider?.name ?? "System default", color: Theme.purple)
        }
        .panel(padding: 12, radius: 16)
        .overlay(alignment: .bottomLeading) {
            if !service.statusMessage.isEmpty {
                Text(service.statusMessage)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                    .padding(.leading, 18)
                    .offset(y: 20)
            }
        }
        .padding(.bottom, service.statusMessage.isEmpty ? 0 : 14)
    }

    // MARK: Tools

    private var toolRow: some View {
        HStack(alignment: .top, spacing: 16) {
            benchmarkPanel
            dnsPingPanel
            resolvePanel
        }
    }

    private var benchmarkPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(icon: "speedometer", title: "DNS Benchmark", subtitle: "Sends 4 real A-record queries to each resolver and measures RTT.", tint: Theme.green)
            HStack(spacing: 8) {
                Button {
                    Task { await service.benchmark() }
                } label: {
                    HStack(spacing: 6) {
                        if service.isBenchmarking { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10)) }
                        Image(systemName: "play.fill")
                        Text(service.isBenchmarking ? "Benchmarking \(Int(service.progress * 100))%" : "Start Benchmark")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.green))
                .disabled(service.isBenchmarking)
                if let fastest = service.fastestProvider, let avg = fastest.avgMs {
                    Pill(text: "Fastest: \(fastest.provider.name) · \(String(format: "%.0f ms", avg))", color: Theme.green, icon: "crown.fill")
                }
            }
            if service.isBenchmarking {
                ProgressBar(value: service.progress, color: Theme.green)
            }
            if let fastest = service.fastestProvider {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(fastest.provider.name) — \(fastest.provider.primaryIP)")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        Text("avg \(latencyLabel(fastest.avgMs)) · jitter \(latencyLabel(fastest.jitterMs)) · \(fastest.provider.badge)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.subtext)
                    }
                    Spacer()
                    Button("Apply Fastest") { Task { await service.applyDNS(fastest.provider) } }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                }
                .padding(10)
                .background(Theme.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
            } else {
                Text(service.isBenchmarking ? "Testing resolvers from your current network…" : "Run a benchmark to rank all resolvers by real response time.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.subtext)
            }
        }
        .panel(padding: 18, radius: 20, glow: Theme.green)
        .frame(maxWidth: .infinity)
    }

    private var dnsPingPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(icon: "waveform.path.ecg", title: "DNS Ping", subtitle: "Ping one resolver with repeated DNS lookups.", tint: Theme.accent)
            HStack(spacing: 8) {
                Menu {
                    ForEach(service.providers) { p in
                        Button("\(p.name) (\(p.primaryIP))") { selectedPingProvider = p }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "server.rack").font(.system(size: 10))
                        Text("\(selectedPingProvider.name) · \(selectedPingProvider.primaryIP)")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                TextField("Domain", text: Binding(get: { service.testDomain }, set: { service.testDomain = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: .monospaced))
                    .padding(7)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack(spacing: 8) {
                Picker("Count", selection: Binding(get: { service.pingCount }, set: { service.pingCount = $0 })) {
                    Text("4").tag(4)
                    Text("6").tag(6)
                    Text("10").tag(10)
                }
                .pickerStyle(.segmented)
                .frame(width: 120)
                .labelsHidden()
                Button {
                    if service.isPinging { service.stopDNSPing() } else { service.startDNSPing(provider: selectedPingProvider, domain: service.testDomain, count: service.pingCount) }
                } label: {
                    Label(service.isPinging ? "Stop" : "Ping DNS", systemImage: service.isPinging ? "stop.fill" : "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: service.isPinging ? Theme.red : Theme.accent))
                Spacer()
            }
            if !service.pingSamples.isEmpty {
                HStack(spacing: 6) {
                    Pill(text: "last \(latencyLabel(service.pingStats.lastMs))", color: latencyColor(service.pingStats.lastMs), compact: true)
                    Pill(text: "avg \(latencyLabel(service.pingStats.avgMs))", color: Theme.accent, compact: true)
                    Pill(text: "min \(latencyLabel(service.pingStats.minMs))", color: Theme.green, compact: true)
                    Pill(text: "jitter \(latencyLabel(service.pingStats.jitterMs))", color: Theme.purple, compact: true)
                    Pill(text: String(format: "%.0f%% loss", service.pingStats.lossPct), color: service.pingStats.lossPct > 0 ? Theme.red : Theme.faint, compact: true)
                }
                MiniSparkline(values: service.pingSamples.compactMap { $0.latency }, color: Theme.accent, lineWidth: 2)
                    .frame(height: 46)
            } else {
                Text(service.isPinging ? "Waiting for DNS replies…" : "Choose a resolver and press Ping DNS.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.subtext)
            }
        }
        .panel(padding: 18, radius: 20)
        .frame(maxWidth: .infinity)
    }

    private var resolvePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(icon: "magnifyingglass", title: "Resolve Test", subtitle: "Ask a provider for a domain and compare answers.", tint: Theme.purple)
            HStack(spacing: 8) {
                Menu {
                    ForEach(service.providers) { p in
                        Button("\(p.name) (\(p.primaryIP))") { resolveProvider = p }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "server.rack").font(.system(size: 10))
                        Text(resolveProvider.name).font(.system(size: 11.5, weight: .semibold, design: .rounded)).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                TextField("chatgpt.com", text: Binding(get: { service.resolvingDomain }, set: { service.resolvingDomain = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: .monospaced))
                    .padding(7)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                Button("Resolve") {
                    Task { await service.resolve(provider: resolveProvider, domain: service.resolvingDomain) }
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.purple))
            }
            if let ans = service.resolvingResult, let p = service.resolvingProvider {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Pill(text: ans.ok ? "NOERROR" : (ans.error.isEmpty ? "FAILED" : ans.error), color: ans.ok ? Theme.green : Theme.red, compact: true)
                        Pill(text: "\(p.primaryIP) · \(latencyLabel(ans.latencyMs))", color: Theme.accent, compact: true)
                        Spacer()
                    }
                    if ans.ips.isEmpty {
                        Text("No A records returned for \(service.resolvingDomain).")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.subtext)
                    } else {
                        Text(ans.ips.joined(separator: ", "))
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .textSelection(.enabled)
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 11))
            } else {
                Text("Example: compare how Cloudflare and Shecan resolve chatgpt.com or riotgames.com.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.subtext)
            }
        }
        .panel(padding: 18, radius: 20)
        .frame(maxWidth: .infinity)
    }

    // MARK: Provider table

    private var providerTable: some View {
        let sorted = service.sortedResults()
        let filtered = sorted.filter { categoryFilter == "All" || $0.provider.category == categoryFilter }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(icon: "list.number", title: "DNS Providers", subtitle: "\(service.providers.count) providers · ranked by real response time. Apply changes your macOS DNS for \(service.activeServiceName).", tint: Theme.green)
                Spacer()
                Menu {
                    ForEach(["All", "Global", "Security", "Privacy", "Family"] + Array(Set(service.providers.map { $0.category })).sorted(), id: \.self) { c in
                        Button(c) { categoryFilter = c }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("Filter: \(categoryFilter)").font(.system(size: 11.5, weight: .semibold))
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            VStack(spacing: 5) {
                ForEach(filtered) { r in
                    providerRow(r)
                }
            }
        }
        .panel(padding: 18, radius: 20)
    }

    private func providerRow(_ r: DNSBenchmarkResult) -> some View {
        let p = r.provider
        let maxMs = max(service.results.compactMap { $0.avgMs }.max() ?? 100, 10)
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 4).fill(p.color).frame(width: 4, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(p.name)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Pill(text: p.badge, color: p.color, compact: true)
                    if service.lastAppliedProvider?.id == p.id {
                        Pill(text: "APPLIED", color: Theme.green, icon: "checkmark", compact: true)
                    }
                }
                Text("\(p.primaryIP) · \(p.secondaryIP) · \(p.category)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.subtext)
            }
            .frame(width: 300, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                if r.isTesting && r.results.isEmpty {
                    Text("Testing…").font(.system(size: 11)).foregroundStyle(Theme.subtext)
                } else if let avg = r.avgMs {
                    HStack(spacing: 8) {
                        Text(latencyLabel(avg))
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(latencyColor(avg))
                            .frame(width: 70, alignment: .leading)
                        ProgressBar(value: avg / maxMs, color: latencyColor(avg), height: 6)
                            .frame(width: 130)
                        Text("min \(latencyLabel(r.minMs)) · jit \(latencyLabel(r.jitterMs))")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.subtext)
                    }
                } else if !r.results.isEmpty {
                    Text("No reply from this resolver").font(.system(size: 11)).foregroundStyle(Theme.red)
                } else {
                    Text("Not benchmarked").font(.system(size: 11)).foregroundStyle(Theme.faint)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !r.resolvedIPs.isEmpty {
                Text(r.resolvedIPs.prefix(2).joined(separator: ", "))
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.faint)
                    .lineLimit(1)
                    .frame(width: 128, alignment: .leading)
                    .help(r.resolvedIPs.joined(separator: "\n"))
            } else {
                Spacer().frame(width: 128)
            }
            TinyActionButton(icon: "waveform.path.ecg", label: "Ping", tint: Theme.accent, help: "DNS ping this provider") {
                selectedPingProvider = p
                service.startDNSPing(provider: p, domain: service.testDomain, count: service.pingCount)
            }
            TinyActionButton(icon: "checkmark.circle.fill", label: "Apply", tint: Theme.green, help: "Set this DNS for \(service.activeServiceName)") {
                Task { await service.applyDNS(p) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(service.lastAppliedProvider?.id == p.id ? Theme.green.opacity(0.08) : Color.white.opacity(0.028))
        )
    }
}
