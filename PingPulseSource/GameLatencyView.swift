import SwiftUI

struct GameLatencyView: View {
    @EnvironmentObject var vm: AppViewModel
    @State private var sortByLatency = true

    private var service: GameService { vm.game }

    private var displayed: [GameServerResult] {
        if sortByLatency {
            return service.gameResults.sorted { a, b in
                switch (a.avg, b.avg) {
                case let (x?, y?): return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return false
                }
            }
        }
        return service.gameResults
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "Game Latency Matrix",
                    subtitle: "TCP handshake probes to real game platform endpoints and cloud regions. Measures average, min, max, jitter and packet loss.",
                    icon: "gamecontroller.fill",
                    tint: Theme.yellow,
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            Button {
                                sortByLatency.toggle()
                            } label: {
                                Label(sortByLatency ? "Sorted by latency" : "Catalog order", systemImage: "arrow.up.arrow.down")
                            }
                            .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                            Button {
                                Task { await service.benchmarkGames() }
                            } label: {
                                HStack(spacing: 6) {
                                    if service.isBenchmarkingGames { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10)) }
                                    Image(systemName: "bolt.fill")
                                    Text(service.isBenchmarkingGames ? "Benchmarking \(Int(service.gameProgress * 100))%" : "Benchmark All Servers")
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(tint: Theme.yellow))
                            .disabled(service.isBenchmarkingGames)
                        }
                    )
                )

                if service.isBenchmarkingGames {
                    ProgressBar(value: service.gameProgress, color: Theme.yellow, height: 8).panel(padding: 10, radius: 12)
                }

                recommendationBanner
                statRow

                VStack(spacing: 6) {
                    ForEach(displayed) { r in
                        serverRow(r)
                    }
                }
                .panel(padding: 14, radius: 20)
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
    }

    private var recommendationBanner: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.yellow.opacity(0.16))
                    .frame(width: 42, height: 42)
                Image(systemName: "location.north.circle.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.yellow)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("ROUTING RECOMMENDATION")
                    .font(.system(size: 9.5, weight: .bold)).tracking(0.8).foregroundStyle(Theme.subtext)
                Text(service.gameRecommendation)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let d = service.lastBenchmark {
                Text("Last run \(d.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.faint)
            }
        }
        .panel(padding: 15, radius: 18, glow: Theme.yellow)
    }

    private var statRow: some View {
        let best = service.gameResults.filter { $0.avg != nil }.min(by: { ($0.avg ?? 9999) < ($1.avg ?? 9999) })
        return HStack(spacing: 12) {
            StatCard(title: "Best Region", value: best?.server.regionName ?? "—", subtitle: best?.server.gameTitle ?? "Run benchmark", icon: "trophy.fill", color: Theme.yellow)
            StatCard(title: "Best Latency", value: latencyLabel(best?.avg), subtitle: best?.server.host ?? "", icon: "bolt.fill", color: latencyColor(best?.avg))
            StatCard(title: "Average Ping", value: latencyLabel(service.overallAveragePing), subtitle: "Across tested regions", icon: "chart.bar.fill", color: Theme.accent)
            StatCard(title: "Average Jitter", value: latencyLabel(service.overallJitter), subtitle: "Lower is more stable", icon: "waveform", color: Theme.purple)
        }
    }

    private func serverRow(_ r: GameServerResult) -> some View {
        HStack(spacing: 12) {
            Image(systemName: r.server.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.yellow)
                .frame(width: 34, height: 34)
                .background(Theme.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(r.server.gameTitle)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("\(r.server.regionName) · \(r.server.host):\(r.server.port)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.subtext)
                    .lineLimit(1)
            }
            .frame(width: 300, alignment: .leading)
            MiniSparkline(values: r.samples.compactMap { $0 }, color: latencyColor(r.avg))
                .frame(width: 90, height: 24)
            if r.isTesting {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Testing…").font(.system(size: 11)).foregroundStyle(Theme.subtext)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if r.avg != nil {
                HStack(spacing: 6) {
                    Pill(text: "min \(latencyLabel(r.minMs))", color: Theme.green, compact: true)
                    Pill(text: "max \(latencyLabel(r.maxMs))", color: Theme.orange, compact: true)
                    Pill(text: "jit \(latencyLabel(r.jitter))", color: Theme.accent, compact: true)
                    Pill(text: String(format: "%.0f%% loss", r.lossPct), color: r.lossPct > 0 ? Theme.red : Theme.faint, compact: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(latencyLabel(r.avg))
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(latencyColor(r.avg))
                    .frame(width: 84, alignment: .trailing)
            } else {
                Text("No reply").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("—").font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.faint).frame(width: 84, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(r.avg != nil && (r.avg ?? 999) < 60 ? Theme.green.opacity(0.06) : Color.white.opacity(0.028))
        )
    }
}

struct ReducersView: View {
    @EnvironmentObject var vm: AppViewModel

    private var service: GameService { vm.game }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "Ping Reducers & Game Relays",
                    subtitle: "Compare free DNS relays, WireGuard tunnels, multi-path relays and paid accelerators. Each option is pinged from your real connection.",
                    icon: "bolt.horizontal.fill",
                    tint: Color(red: 0.35, green: 0.85, blue: 0.90),
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            Button {
                                withAnimation { vm.selectedTab = .vpn }
                            } label: { Label("Check VPN Support", systemImage: "lock.shield.fill") }
                                .buttonStyle(SecondaryButtonStyle(tint: Theme.purple))
                            Button {
                                Task { await service.benchmarkReducers() }
                            } label: {
                                HStack(spacing: 6) {
                                    if service.isBenchmarkingReducers { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10)) }
                                    Image(systemName: "bolt.fill")
                                    Text(service.isBenchmarkingReducers ? "Benchmarking \(Int(service.reducerProgress * 100))%" : "Benchmark Reducers")
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                            .disabled(service.isBenchmarkingReducers)
                        }
                    )
                )

                recommendationBanner
                if service.isBenchmarkingReducers {
                    ProgressBar(value: service.reducerProgress, color: Theme.accent, height: 8).panel(padding: 10, radius: 12)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                    ForEach(service.sortedReducers()) { r in
                        reducerCard(r)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
    }

    private var recommendationBanner: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.green.opacity(0.16))
                    .frame(width: 42, height: 42)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.green)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("BEST OPTION FOR YOUR LOCATION")
                    .font(.system(size: 9.5, weight: .bold)).tracking(0.8).foregroundStyle(Theme.subtext)
                Text(service.reducerRecommendation)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .panel(padding: 15, radius: 18, glow: Theme.green)
    }

    private func reducerCard(_ r: ReducerResult) -> some View {
        let o = r.option
        let recommended = service.topReducerID == o.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: o.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(recommended ? Theme.green : Theme.accent)
                    .frame(width: 34, height: 34)
                    .background((recommended ? Theme.green : Theme.accent).opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 1) {
                    Text(o.name)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text("\(o.provider) · \(o.costType)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.subtext)
                }
                Spacer()
                if recommended { Pill(text: "RECOMMENDED", color: Theme.green, icon: "crown.fill", compact: true) }
            }
            HStack(spacing: 6) {
                Pill(text: o.protocolType, color: Theme.accent, compact: true)
                Pill(text: o.costType, color: o.costType.lowercased().contains("free") ? Theme.green : Theme.orange, compact: true)
                Spacer()
                if r.isTesting {
                    ProgressView().controlSize(.mini)
                } else if let avg = r.avg {
                    Text(latencyLabel(avg))
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(latencyColor(avg))
                } else {
                    Text("not tested").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.faint)
                }
            }
            Text(o.summary)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.subtext)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ADVANTAGES").font(.system(size: 8.5, weight: .bold)).tracking(0.7).foregroundStyle(Theme.green)
                    ForEach(o.advantages, id: \.self) { a in
                        HStack(alignment: .top, spacing: 4) {
                            Image(systemName: "plus").font(.system(size: 7, weight: .bold)).foregroundStyle(Theme.green).padding(.top, 3)
                            Text(a).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.text.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text("DOWNSIDES").font(.system(size: 8.5, weight: .bold)).tracking(0.7).foregroundStyle(Theme.orange)
                    ForEach(o.disadvantages, id: \.self) { d in
                        HStack(alignment: .top, spacing: 4) {
                            Image(systemName: "minus").font(.system(size: 7, weight: .bold)).foregroundStyle(Theme.orange).padding(.top, 3)
                            Text(d).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.text.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let avg = r.avg {
                HStack(spacing: 6) {
                    Pill(text: "avg \(latencyLabel(avg))", color: latencyColor(avg), compact: true)
                    Pill(text: "min \(latencyLabel(r.minMs))", color: Theme.green, compact: true)
                    Pill(text: "max \(latencyLabel(r.maxMs))", color: Theme.orange, compact: true)
                    Pill(text: "jit \(latencyLabel(r.jitter))", color: Theme.purple, compact: true)
                    Spacer()
                    Text("score \(o.baseScore)").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Theme.faint)
                }
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(LinearGradient(colors: [recommended ? Theme.green.opacity(0.12) : Theme.card.opacity(0.95), Theme.cardHi.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(recommended ? Theme.green.opacity(0.45) : Theme.stroke, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.25), radius: 12, y: 6)
        )
    }
}
