import SwiftUI
import Charts
import AppKit

struct SpeedtestView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var st: SpeedtestService

    @State private var serviceFilter: String = "All"
    @State private var showCustomForm = false
    @State private var customName = ""
    @State private var customLocation = ""
    @State private var customDownload = ""
    @State private var customUpload = ""
    @State private var customPing = ""

    private var filteredServers: [SpeedServer] {
        if serviceFilter == "All" { return st.servers }
        return st.servers.filter { $0.service == serviceFilter }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "Speedtest",
                    subtitle: "Sustained speed tests against several services and locations. Custom servers supported.",
                    icon: "speedometer",
                    tint: Theme.accent,
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            Pill(text: st.isRunning ? "RUNNING" : "READY", color: st.isRunning ? Theme.yellow : Theme.green, icon: "bolt.fill", compact: true)
                            Button {
                                Task { await st.runServiceComparison(seconds: min(st.duration, 6)) }
                            } label: {
                                Label("Compare Services", systemImage: "square.stack.3d.up.fill")
                            }
                            .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                            .disabled(st.isRunning)
                        }
                    )
                )

                HStack(alignment: .top, spacing: 14) {
                    serversPanel
                    controlsPanel
                }

                if let r = st.activeResult {
                    liveResultPanel(r)
                }

                if st.results.count > 1 {
                    historyPanel
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Servers

    private var serversPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(icon: "server.rack", title: "Services & locations", subtitle: "Pick a test server. Upload works where the service supports it.", tint: Theme.accent)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("All", count: st.servers.count)
                    ForEach(st.services, id: \.self) { svc in
                        chip(svc, count: st.servers.filter { $0.service == svc }.count)
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10)], spacing: 10) {
                ForEach(filteredServers) { server in
                    serverCard(server)
                }
            }
            if showCustomForm {
                customForm
            } else {
                Button {
                    showCustomForm = true
                } label: {
                    Label("Add Custom Server / Location", systemImage: "plus.circle")
                }
                .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(padding: 16, radius: 16)
    }

    private func chip(_ name: String, count: Int) -> some View {
        Button {
            serviceFilter = name
        } label: {
            HStack(spacing: 5) {
                Text(name).font(.system(size: 11, weight: .semibold, design: .rounded))
                Text("\(count)").font(.system(size: 9.5, weight: .bold)).opacity(0.7)
            }
            .foregroundStyle(serviceFilter == name ? Color(red: 0.02, green: 0.05, blue: 0.1) : Theme.subtext)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(serviceFilter == name ? Theme.accent : Color.white.opacity(0.05), in: Capsule())
            .overlay(Capsule().stroke(Theme.accent.opacity(serviceFilter == name ? 0 : 0.25), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func serverCard(_ server: SpeedServer) -> some View {
        let selected = st.selectedServerID == server.id
        let latest = st.results.first(where: { $0.serverID == server.id })
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: server.isCustom ? "wrench.and.screwdriver.fill" : "globe")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(selected ? Theme.accent : Theme.subtext)
                Text(server.name).font(.system(size: 12.5, weight: .bold, design: .rounded)).foregroundStyle(Theme.text).lineLimit(1)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(Theme.accent) }
            }
            Text("\(server.service) · \(server.location)").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext).lineLimit(2)
            HStack(spacing: 5) {
                Pill(text: server.supportsUpload ? "DOWN + UP" : "DOWNLOAD", color: server.supportsUpload ? Theme.green : Theme.orange, icon: "arrow.up.arrow.down", compact: true)
                if let latest, let down = latest.downloadMbps {
                    Text(String(format: "last %.1f Mbps", down)).font(.system(size: 9.5, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.faint)
                }
            }
            HStack(spacing: 6) {
                Button {
                    st.selectedServerID = server.id
                    Task { await st.runSelected() }
                } label: {
                    Label("Test", systemImage: "play.fill")
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                .disabled(st.isRunning)
                if server.isCustom {
                    Button {
                        st.removeCustomServer(id: server.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.red))
                    .help("Remove custom server")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Theme.accent.opacity(0.10) : Color.white.opacity(0.03))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(selected ? Theme.accent.opacity(0.45) : Color.white.opacity(0.06), lineWidth: 1))
        )
        .contentShape(Rectangle())
        .onTapGesture { st.selectedServerID = server.id }
    }

    private var customForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CUSTOM SERVER").font(.system(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(Theme.faint)
            HStack(spacing: 8) {
                field("Name", text: $customName, placeholder: "My speed server")
                field("Location", text: $customLocation, placeholder: "City / country")
            }
            field("Download URL (required)", text: $customDownload, placeholder: "https://example.com/100MB.bin")
            field("Upload URL (optional)", text: $customUpload, placeholder: "https://example.com/upload")
            field("Ping URL (optional, uses download URL if empty)", text: $customPing, placeholder: "https://example.com/ping")
            HStack(spacing: 8) {
                Button("Add Server") {
                    if let id = st.addCustomServer(name: customName, location: customLocation, downloadURL: customDownload, uploadURL: customUpload, pingURL: customPing) {
                        st.selectedServerID = id
                        customName = ""; customLocation = ""; customDownload = ""; customUpload = ""; customPing = ""
                        showCustomForm = false
                    }
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                Button("Cancel") { showCustomForm = false }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.subtext))
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(.system(size: 8.5, weight: .bold)).tracking(0.6).foregroundStyle(Theme.faint)
            TextField(placeholder, text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Theme.text)
                .padding(8)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    // MARK: Controls

    private var controlsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(icon: "slider.horizontal.3", title: "Test settings", subtitle: "Sustained transfers, first 2 s discarded.", tint: Theme.accent)
            HStack(spacing: 8) {
                Text("DURATION").font(.system(size: 9.5, weight: .bold)).tracking(0.7).foregroundStyle(Theme.faint)
                ForEach([6.0, 10.0, 15.0], id: \.self) { d in
                    Button {
                        st.duration = d
                    } label: {
                        Text("\(Int(d)) s")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(st.duration == d ? Color(red: 0.02, green: 0.05, blue: 0.1) : Theme.subtext)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(st.duration == d ? Theme.accent : Color.white.opacity(0.05), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            Toggle(isOn: $st.includeUpload) {
                Text("Test upload too (when supported)").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.text)
            }
            .toggleStyle(.switch)
            HStack(spacing: 8) {
                Button {
                    Task { await st.runSelected() }
                } label: {
                    HStack(spacing: 6) {
                        if st.isRunning { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.1)) }
                        else { Image(systemName: "play.fill").font(.system(size: 11, weight: .bold)) }
                        Text(st.isRunning ? "Testing…" : "Start Speedtest").font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                }
                .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                .disabled(st.isRunning)
            }
            if st.isRunning {
                ProgressView(value: st.progress).tint(Theme.accent)
            }
            Text(st.statusLine)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.subtext)
                .fixedSize(horizontal: false, vertical: true)
            Text("Data use: each test transfers up to 4 × 100 MB (about 10 s) or 4 × 16 MB upload, plus multi-flow/upload when selected. Duration \(Int(st.duration)) s per direction.")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 280, alignment: .leading)
        .panel(padding: 16, radius: 16)
    }

    // MARK: Result

    private func liveResultPanel(_ r: SpeedtestResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(icon: "chart.bar.xaxis", title: "Live result", subtitle: "\(r.serverName) · \(r.service) · \(r.location)", tint: Theme.green)
            HStack(spacing: 12) {
                StatCard(title: "PING", value: r.pingMs.map { String(format: "%.0f ms", $0) } ?? "—", subtitle: r.jitterMs.map { String(format: "jitter %.1f ms", $0) } ?? "no reply", icon: "timer", color: Theme.accent)
                StatCard(title: "DOWNLOAD", value: r.downloadMbps.map { String(format: "%.1f Mbps", $0) } ?? "—", subtitle: r.downloadP10Mbps.map { String(format: "p10 %.1f · peak %.1f", $0, r.downloadPeakMbps ?? 0) } ?? "not measured", icon: "arrow.down.circle.fill", color: Theme.green)
                StatCard(title: "UPLOAD", value: r.uploadMbps.map { String(format: "%.1f Mbps", $0) } ?? "—", subtitle: r.uploadP10Mbps.map { String(format: "p10 %.1f", $0) } ?? (r.caveat.isEmpty ? "not measured" : r.caveat), icon: "arrow.up.circle.fill", color: Theme.orange)
                StatCard(title: "DATA / TIME", value: String(format: "%.0f MB", r.bytesUsed / 1_048_576.0), subtitle: String(format: "%.0f s", r.seconds), icon: "internaldrive.fill", color: Theme.purple)
            }
            if !r.downloadSamples.isEmpty {
                Chart(Array(r.downloadSamples.enumerated()), id: \.offset) { idx, mbps in
                    BarMark(x: .value("Second", idx), y: .value("Mbps", mbps))
                        .foregroundStyle(idx < 2 ? Theme.faint.opacity(0.6) : Theme.accent)
                }
                .chartYAxis { AxisMarks { AxisGridLine().foregroundStyle(Color.white.opacity(0.06)); AxisValueLabel().foregroundStyle(Theme.faint) } }
                .chartXAxis { AxisMarks { AxisValueLabel().foregroundStyle(Theme.faint) } }
                .frame(height: 130)
                Text("Per-second download samples in Mbps. Dimmed bars are the 2 s warm-up (discarded). Speed test timestamps: \(r.timestamp.formatted(date: .abbreviated, time: .standard)).")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.faint)
            }
            if !r.error.isEmpty {
                Text(r.error).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let latest = st.results.first(where: { $0.serverID == r.serverID && $0.id != r.id }), let d = latest.downloadMbps, let cur = r.downloadMbps {
                Text(String(format: "Previous run on this server: %.1f Mbps (Δ %+.1f Mbps).", d, cur - d))
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.faint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(padding: 16, radius: 16)
    }

    private var historyPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionHeader(icon: "clock.arrow.circlepath", title: "History", subtitle: "\(st.results.count) saved results · last per service", tint: Theme.accent)
                Spacer()
                Button("Clear") { st.clearHistory() }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.red))
            }
            VStack(spacing: 4) {
                ForEach(st.results.prefix(15)) { r in
                    HStack(spacing: 10) {
                        Text(r.serverName).font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text).frame(width: 170, alignment: .leading)
                        Text("\(r.service) · \(r.location)").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.subtext).frame(maxWidth: .infinity, alignment: .leading)
                        Text(r.pingMs.map { String(format: "%.0f ms", $0) } ?? "—").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.accent).frame(width: 70, alignment: .trailing)
                        Text(r.downloadMbps.map { String(format: "↓ %.1f", $0) } ?? "—").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.green).frame(width: 80, alignment: .trailing)
                        Text(r.uploadMbps.map { String(format: "↑ %.1f", $0) } ?? "—").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(Theme.orange).frame(width: 80, alignment: .trailing)
                        Text(r.timestamp.formatted(date: .numeric, time: .shortened)).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Theme.faint).frame(width: 110, alignment: .trailing)
                    }
                    .padding(.vertical, 3)
                    Divider().overlay(Color.white.opacity(0.05))
                }
            }
        }
        .panel(padding: 16, radius: 16)
    }
}
