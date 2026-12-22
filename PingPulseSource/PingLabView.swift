import SwiftUI
import Charts

struct PingLabView: View {
    @EnvironmentObject var vm: AppViewModel
    @State private var showAddForm = false
    @State private var newName = ""
    @State private var newHost = ""
    @State private var newPort = ""

    private var service: PingLabService { vm.ping }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "Ping Lab",
                    subtitle: "ICMP ping plus TCP handshake ping for hosts that ignore ICMP. Live graph, jitter, packet loss, and multi-host benchmark.",
                    icon: "waveform.path.ecg",
                    tint: Theme.green,
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            Pill(text: "ICMP + TCP", color: Theme.green, icon: "bolt.fill")
                            Pill(text: "\(service.hosts.count) HOSTS", color: Theme.accent, icon: "server.rack")
                        }
                    )
                )
                HStack(alignment: .top, spacing: 16) {
                    hostListPanel
                    VStack(spacing: 16) {
                        liveMonitorPanel
                        batchPanel
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
        .onDisappear {
            service.stopLive()
        }
    }

    // MARK: Host list

    private var hostListPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(icon: "list.bullet", title: "Targets", subtitle: "Pick a host to monitor live.", tint: Theme.green)
                Spacer(minLength: 0)
                TinyActionButton(icon: showAddForm ? "xmark" : "plus", tint: Theme.green, help: "Add custom host") {
                    withAnimation(.easeOut(duration: 0.18)) { showAddForm.toggle() }
                }
            }
            if showAddForm {
                VStack(alignment: .leading, spacing: 7) {
                    TextField("Name (e.g. My Server)", text: $newName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .padding(7)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    TextField("Host or IP", text: $newHost)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, design: .monospaced))
                        .padding(7)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    TextField("TCP port (optional, empty = ICMP)", text: $newPort)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .padding(7)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    Button("Add Target") {
                        let port = Int(newPort.trimmingCharacters(in: .whitespaces))
                        service.addHost(name: newName, host: newHost, tcpPort: port)
                        newName = ""; newHost = ""; newPort = ""
                        withAnimation { showAddForm = false }
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.green, fullWidth: true))
                    .disabled(newHost.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(10)
                .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            }
            ScrollView(showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(service.hosts) { host in
                        hostRow(host)
                    }
                }
            }
            .frame(maxHeight: 520)
        }
        .panel(padding: 16, radius: 20)
        .frame(width: 280)
    }

    private func hostRow(_ host: PingHost) -> some View {
        let selected = service.selectedHost?.id == host.id
        let summary = service.batchSummary[host.id]
        return Button {
            service.select(host)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: host.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selected ? Theme.green : Theme.subtext)
                    .frame(width: 22, height: 22)
                    .background((selected ? Theme.green : Theme.subtext).opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 1) {
                    Text(host.name)
                        .font(.system(size: 12, weight: selected ? .bold : .semibold, design: .rounded))
                        .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
                        .lineLimit(1)
                    Text(host.host + (host.tcpPort.map { ":\($0)" } ?? ""))
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.faint)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 2)
                if let summary, summary.sent > 0, !service.batchTesting.contains(host.id) {
                    Text(summary.avgMs.map { String(format: "%.0f", $0) } ?? "—")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(latencyColor(summary.avgMs))
                } else if service.batchTesting.contains(host.id) {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Theme.green.opacity(0.13) : Color.white.opacity(0.03))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(selected ? Theme.green.opacity(0.3) : Color.clear, lineWidth: 1))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Remove", role: .destructive) { service.removeHost(host) }
            Button("Ping Now") { Task { await service.pingSelectedOnce() } }
        }
    }

    // MARK: Live monitor

    private var liveMonitorPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let host = service.selectedHost {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text(host.name)
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.text)
                            Pill(text: host.tcpPort == nil ? "ICMP" : "TCP \(host.tcpPort!)", color: host.tcpPort == nil ? Theme.green : Theme.accent, compact: true)
                        }
                        Text(host.host)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.subtext)
                    }
                    Spacer()
                    HStack(spacing: 7) {
                        Picker("", selection: Binding(get: { service.interval }, set: { service.interval = $0 })) {
                            Text("0.5s").tag(0.5)
                            Text("1s").tag(1.0)
                            Text("2s").tag(2.0)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 128)
                        .labelsHidden()
                        Button {
                            Task { await service.pingSelectedOnce() }
                        } label: {
                            Label("Ping Once", systemImage: "arrow.right.circle.fill")
                        }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                        Button {
                            if service.isLiveRunning { service.stopLive() } else { service.startLive() }
                        } label: {
                            Label(service.isLiveRunning ? "Stop" : "Start Live", systemImage: service.isLiveRunning ? "stop.fill" : "play.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle(tint: service.isLiveRunning ? Theme.red : Theme.green))
                        TinyActionButton(icon: "trash", tint: Theme.subtext, help: "Clear graph") { service.clearLive() }
                    }
                }

                HStack(spacing: 12) {
                    StatCard(title: "Last", value: latencyLabel(service.liveStats.lastMs), subtitle: service.isLiveRunning ? "Live sampling every \(service.interval == 0.5 ? "0.5" : String(format: "%.0f", service.interval))s" : "Not streaming", icon: "bolt.fill", color: latencyColor(service.liveStats.lastMs))
                    StatCard(title: "Average", value: latencyLabel(service.liveStats.avgMs), subtitle: "Min \(latencyLabel(service.liveStats.minMs)) · Max \(latencyLabel(service.liveStats.maxMs))", icon: "chart.line.uptrend.xyaxis", color: Theme.accent)
                    StatCard(title: "Jitter", value: latencyLabel(service.liveStats.jitterMs), subtitle: "Mean difference between samples", icon: "waveform", color: Theme.purple)
                    StatCard(title: "Packet Loss", value: String(format: "%.1f%%", service.liveStats.lossPct), subtitle: "\(service.liveStats.received)/\(service.liveStats.sent) replies", icon: "arrow.down.right.circle.fill", color: service.liveStats.lossPct > 0 ? Theme.red : Theme.green)
                }

                liveChart
            } else {
                EmptyHint(icon: "waveform.path.ecg", title: "No target selected", message: "Add a host to start.")
            }
        }
        .panel(padding: 18, radius: 20, glow: Theme.green)
    }

    private var liveChart: some View {
        let samples = service.liveSamples
        let values = samples.compactMap { $0.latency }
        let maxV = max(values.max() ?? 50, 10)
        let yMax = ceil(maxV * 1.25 / 10) * 10
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("LATENCY HISTORY")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(Theme.subtext)
                Spacer()
                if service.liveSamples.contains(where: { $0.latency == nil }) {
                    Label("Timeouts are counted in loss", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.orange)
                }
            }
            if samples.isEmpty {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.025))
                    Text("Start live monitoring or press Ping Once")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.faint)
                }
                .frame(height: 190)
            } else {
                Chart {
                    if let avg = service.liveStats.avgMs {
                        RuleMark(y: .value("Average", avg))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(Theme.accent.opacity(0.65))
                            .annotation(position: .topTrailing) {
                                Text("avg \(latencyLabel(avg))")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(Theme.accent)
                            }
                    }
                    ForEach(Array(samples.enumerated()), id: \.element.id) { index, sample in
                        if let v = sample.latency {
                            AreaMark(x: .value("Sample", index), y: .value("ms", v))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(LinearGradient(colors: [Theme.green.opacity(0.34), Theme.green.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Sample", index), y: .value("ms", v))
                                .interpolationMethod(.catmullRom)
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                .foregroundStyle(latencyColor(v))
                            PointMark(x: .value("Sample", index), y: .value("ms", v))
                                .symbolSize(18)
                                .foregroundStyle(latencyColor(v))
                        }
                    }
                }
                .chartYScale(domain: 0...yMax)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.05))
                        AxisValueLabel().foregroundStyle(Theme.faint)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel {
                            if let v = value.as(Double.self) {
                                Text("\(Int(v)) ms").font(.system(size: 9.5, weight: .medium)).foregroundStyle(Theme.faint)
                            }
                        }
                    }
                }
                .frame(height: 200)
                .padding(.horizontal, 4)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.05), lineWidth: 1))
    }

    // MARK: Batch

    private var batchPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(icon: "square.stack.3d.up.fill", title: "Benchmark All Targets", subtitle: "Runs \(service.batchCount) sequential probes per host and computes min / avg / max / jitter / loss.", tint: Theme.accent)
                Spacer(minLength: 8)
                Picker("Samples", selection: Binding(get: { service.batchCount }, set: { service.batchCount = $0 })) {
                    Text("2 samples").tag(2)
                    Text("4 samples").tag(4)
                    Text("6 samples").tag(6)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
                .labelsHidden()
                Button {
                    service.runBatch(count: service.batchCount)
                } label: {
                    HStack(spacing: 6) {
                        if !service.batchTesting.isEmpty { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10)) }
                        Image(systemName: "bolt.fill")
                        Text(service.batchTesting.isEmpty ? "Ping All" : "Testing…")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                .disabled(!service.batchTesting.isEmpty)
            }
            VStack(spacing: 6) {
                ForEach(service.hosts) { host in
                    let summary = service.batchSummary[host.id]
                    HStack(spacing: 10) {
                        Text(host.name)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                            .frame(width: 130, alignment: .leading)
                            .lineLimit(1)
                        MiniSparkline(values: (service.batchResults[host.id] ?? []).compactMap { $0 }, color: latencyColor(summary?.avgMs))
                            .frame(width: 90, height: 22)
                        if service.batchTesting.contains(host.id) {
                            ProgressView().controlSize(.mini)
                            Text("Testing…").font(.system(size: 11)).foregroundStyle(Theme.subtext)
                            Spacer()
                        } else if let s = summary, s.sent > 0 {
                            Text(latencyLabel(s.avgMs))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(latencyColor(s.avgMs))
                                .frame(width: 74, alignment: .trailing)
                            Pill(text: "min \(latencyLabel(s.minMs))", color: Theme.green, compact: true)
                            Pill(text: "max \(latencyLabel(s.maxMs))", color: Theme.orange, compact: true)
                            Pill(text: "jit \(latencyLabel(s.jitterMs))", color: Theme.accent, compact: true)
                            Pill(text: String(format: "%.0f%% loss", s.lossPct), color: s.lossPct > 0 ? Theme.red : Theme.faint, compact: true)
                            Spacer(minLength: 0)
                        } else {
                            Text("Not tested").font(.system(size: 11)).foregroundStyle(Theme.faint)
                            Spacer()
                            Button("Test") {
                                Task {
                                    service.batchTesting.insert(host.id)
                                    let values = await PingEngine.sample(host: host.host, count: service.batchCount, timeoutMs: 700, tcpPort: host.tcpPort)
                                    service.batchResults[host.id] = values
                                    let samples = values.map { PingSample(time: Date(), latency: $0) }
                                    service.batchSummary[host.id] = PingSummary.from(samples: samples)
                                    service.batchTesting.remove(host.id)
                                }
                            }
                            .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .panel(padding: 18, radius: 20)
    }
}
