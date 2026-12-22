import SwiftUI

struct HogsView: View {
    @EnvironmentObject var vm: AppViewModel
    @State private var newWhitelistName = ""

    private var service: HogService { vm.hogs }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "Bandwidth Hogs",
                    subtitle: "Live per-process upload and download rates from nettop. Freeze background apps with SIGSTOP, whitelist voice apps, and set your game focus.",
                    icon: "flame.fill",
                    tint: Theme.orange,
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            HStack(spacing: 5) {
                                Circle().fill(service.isMonitoring ? Theme.green : Theme.faint).frame(width: 6, height: 6)
                                Text(service.isMonitoring ? "MONITORING" : "PAUSED")
                                    .font(.system(size: 9.5, weight: .bold)).tracking(0.7)
                                    .foregroundStyle(service.isMonitoring ? Theme.green : Theme.faint)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Color.white.opacity(0.05), in: Capsule())
                            Button { Task { await service.refresh() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                                .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                        }
                    )
                )

                statRow
                controlStrip

                HStack(alignment: .top, spacing: 16) {
                    processPanel
                    sidePanel
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
        .onAppear {
            service.startMonitoring()
        }
        .onDisappear {
            service.stopMonitoring()
        }
    }

    private var statRow: some View {
        HStack(spacing: 12) {
            StatCard(title: "Total Download", value: formatRate(service.totalDownloadRate), subtitle: "All processes combined", icon: "arrow.down.circle.fill", color: Theme.accent)
            StatCard(title: "Total Upload", value: formatRate(service.totalUploadRate), subtitle: "All processes combined", icon: "arrow.up.circle.fill", color: Theme.purple)
            StatCard(title: "Frozen Apps", value: "\(service.frozenCount)", subtitle: "Paused with SIGSTOP", icon: "snowflake", color: Theme.accent)
            StatCard(title: "Reclaimable", value: String(format: "%.0f KB/s", service.savedBandwidthKbps), subtitle: "\(service.bandwidthHogs.count) background hogs detected", icon: "bolt.fill", color: Theme.orange)
        }
    }

    private var controlStrip: some View {
        HStack(spacing: 10) {
            Button {
                let n = service.freezeAllHogs()
                vm.showToast(n > 0 ? "Froze \(n) background apps. Traffic paused until resumed." : "No background hogs to freeze right now.")
            } label: {
                Label("Freeze Hogs", systemImage: "snowflake")
            }
            .buttonStyle(PrimaryButtonStyle(tint: Theme.orange))
            Button {
                let n = service.resumeAll()
                vm.showToast("Resumed \(n) apps.")
            } label: {
                Label("Resume All", systemImage: "play.circle.fill")
            }
            .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
            .disabled(service.frozenCount == 0)
            Text(service.statusMessage.isEmpty ? "Frozen apps stay paused until you resume them. System and whitelisted apps are never frozen." : service.statusMessage)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.subtext)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .panel(padding: 13, radius: 15)
    }

    private var processPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.subtext)
                    TextField("Search process name or PID…", text: Binding(get: { service.searchQuery }, set: { service.searchQuery = $0 }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.text)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
                .frame(maxWidth: 300)
                Spacer()
                if let last = service.lastRefresh {
                    Text("Updated \(last.formatted(date: .omitted, time: .standard))")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.faint)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    FilterChip(title: "All", isSelected: service.selectedCategory == nil, tint: Theme.orange, count: service.processes.count) { service.selectedCategory = nil }
                    ForEach(ProcessCategory.allCases) { cat in
                        let count = service.processes.filter { $0.category == cat }.count
                        FilterChip(title: cat.rawValue, isSelected: service.selectedCategory == cat, tint: cat.color, count: count) {
                            service.selectedCategory = (service.selectedCategory == cat ? nil : cat)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Text("PROCESS").frame(maxWidth: .infinity, alignment: .leading)
                Text("CATEGORY").frame(width: 110, alignment: .leading)
                Text("DOWNLOAD").frame(width: 86, alignment: .trailing)
                Text("UPLOAD").frame(width: 86, alignment: .trailing)
                Text("ACTIONS").frame(width: 122, alignment: .trailing)
            }
            .font(.system(size: 9, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(Theme.faint)
            .padding(.horizontal, 10)

            if service.filteredProcesses.isEmpty {
                EmptyHint(icon: "flame.fill", title: "No matching network processes", message: service.processes.isEmpty ? "Waiting for the first nettop sample…" : "Change the search or category filter. Idle processes with zero traffic are hidden.")
                    .frame(height: 180)
            } else {
                LazyVStack(spacing: 4) {
                    ForEach(service.filteredProcesses) { p in
                        processRow(p)
                    }
                }
            }
        }
        .panel(padding: 16, radius: 20, glow: Theme.orange)
        .frame(maxWidth: .infinity)
    }

    private func processRow(_ p: NetworkProcess) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: p.category.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(p.category.color)
                    .frame(width: 25, height: 25)
                    .background(p.category.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(p.name)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        if p.isGameFocus { Pill(text: "GAME", color: Theme.yellow, compact: true) }
                        if p.isWhitelisted && !p.isGameFocus { Pill(text: "PROTECTED", color: Theme.green, compact: true) }
                        if p.isSuspended { Pill(text: "FROZEN", color: Theme.accent, icon: "snowflake", compact: true) }
                    }
                    Text("PID \(p.pid) · total ↓ \(formatBytes(Double(p.totalBytesIn))) ↑ \(formatBytes(Double(p.totalBytesOut)))")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.faint)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(p.category.rawValue)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(p.category.color)
                .frame(width: 110, alignment: .leading)
                .lineLimit(1)
            Text(formatRate(p.downloadBytesPerSec))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(p.downloadBytesPerSec > 1024 ? Theme.accent : Theme.subtext)
                .frame(width: 86, alignment: .trailing)
            Text(formatRate(p.uploadBytesPerSec))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(p.uploadBytesPerSec > 1024 ? Theme.purple : Theme.subtext)
                .frame(width: 86, alignment: .trailing)
            HStack(spacing: 4) {
                if p.isSuspended {
                    TinyActionButton(icon: "play.fill", tint: Theme.green, help: "Resume process") { service.resume(pid: p.pid) }
                } else {
                    TinyActionButton(icon: "snowflake", tint: p.isProtected ? Theme.faint : Theme.accent, help: p.isProtected ? "Protected app (whitelist / system)" : "Freeze with SIGSTOP") {
                        if !p.isProtected { service.freeze(pid: p.pid) }
                    }
                    .disabled(p.isProtected)
                }
                TinyActionButton(icon: p.isWhitelisted ? "shield.fill" : "shield", tint: p.isWhitelisted ? Theme.green : Theme.subtext, help: p.isWhitelisted ? "Remove from whitelist" : "Add to whitelist (never freeze)") {
                    service.toggleWhitelist(name: p.name)
                }
                TinyActionButton(icon: "gamecontroller.fill", tint: p.isGameFocus ? Theme.yellow : Theme.subtext, help: "Set as active game focus") {
                    service.setGameFocus(p.name)
                    vm.showToast("\(p.name) is now the active game focus.")
                }
                TinyActionButton(icon: "xmark.octagon.fill", tint: Theme.red.opacity(0.85), help: "Quit process (SIGTERM)") {
                    if service.terminate(pid: p.pid) { vm.showToast("Sent quit signal to \(p.name).") }
                }
            }
            .frame(width: 122, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(p.isSuspended ? Theme.accent.opacity(0.08) : (p.isGameFocus ? Theme.yellow.opacity(0.06) : Color.white.opacity(0.028)))
        )
    }

    private var sidePanel: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(icon: "gamecontroller.fill", title: "Game Focus", subtitle: "Launch your game. PingPulse detects it and protects it from freezing.", tint: Theme.yellow)
                if let focus = service.gameFocusName, !focus.isEmpty {
                    HStack(spacing: 7) {
                        Image(systemName: "scope").foregroundStyle(Theme.yellow)
                        Text(focus).font(.system(size: 12.5, weight: .bold, design: .rounded)).foregroundStyle(Theme.text)
                        Spacer()
                        TinyActionButton(icon: "xmark", tint: Theme.subtext) { service.setGameFocus(nil) }
                    }
                    .padding(9)
                    .background(Theme.yellow.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                }
                if service.detectedGames.isEmpty {
                    Text("No game process using network right now.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.subtext)
                } else {
                    ForEach(service.detectedGames.prefix(4)) { g in
                        HStack(spacing: 8) {
                            Image(systemName: "gamecontroller.fill").font(.system(size: 11)).foregroundStyle(Theme.yellow)
                            Text(g.name).font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text).lineLimit(1)
                            Spacer()
                            Text(formatRate(g.totalRate)).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.subtext)
                            Button("Focus") { service.setGameFocus(g.name) }
                                .buttonStyle(SecondaryButtonStyle(tint: Theme.yellow))
                        }
                    }
                }
            }
            .panel(padding: 15, radius: 18)

            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(icon: "checkmark.shield.fill", title: "Whitelist", subtitle: "These apps are never frozen, so voice chat and music keep running.", tint: Theme.green)
                if service.whitelist.isEmpty {
                    Text("Whitelist is empty.").font(.system(size: 11.5)).foregroundStyle(Theme.subtext)
                } else {
                    FlowChips(names: Array(service.whitelist).sorted()) { name in
                        service.toggleWhitelist(name: name)
                    }
                }
                HStack(spacing: 6) {
                    TextField("Add app name…", text: $newWhitelistName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .padding(7)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        .onSubmit { addWhitelist() }
                    Button("Add") { addWhitelist() }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                        .disabled(newWhitelistName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .panel(padding: 15, radius: 18)

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(icon: "exclamationmark.triangle.fill", title: "Background Hogs", subtitle: "Apps above 30 KB/s that are not protected.", tint: Theme.orange)
                if service.bandwidthHogs.isEmpty {
                    Text("No major background hogs detected. Connection is clean!").font(.system(size: 11.5)).foregroundStyle(Theme.green)
                } else {
                    ForEach(service.bandwidthHogs.prefix(5)) { h in
                        HStack(spacing: 8) {
                            Text(h.name).font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.text).lineLimit(1)
                            Spacer()
                            Text(formatRate(h.totalRate)).font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(Theme.orange)
                            TinyActionButton(icon: "snowflake", tint: Theme.accent, help: "Freeze") { service.freeze(pid: h.pid) }
                        }
                    }
                }
            }
            .panel(padding: 15, radius: 18)
        }
        .frame(width: 330)
    }

    private func addWhitelist() {
        let name = newWhitelistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if !service.whitelist.contains(name) {
            service.whitelist.insert(name)
            service.persistWhitelist()
        }
        newWhitelistName = ""
    }
}

struct FlowChips: View {
    let names: [String]
    let onRemove: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(names, id: \.self) { name in
                HStack(spacing: 4) {
                    Text(name).font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(Theme.green).lineLimit(1)
                    Spacer(minLength: 0)
                    Button { onRemove(name) } label: {
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.green.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(Theme.green.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.green.opacity(0.22), lineWidth: 0.8))
            }
        }
    }
}
