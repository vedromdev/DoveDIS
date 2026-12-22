import SwiftUI

struct TweaksView: View {
    @EnvironmentObject var vm: AppViewModel

    private var service: OptimizerService { vm.optimizer }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                TabHeader(
                    title: "Latency Tweaks",
                    subtitle: "Kernel and Wi-Fi tuning for lower ping and stable jitter: AWDL spike fix, TCP delayed ACK, DNS cache purge and MTU analysis.",
                    icon: "slider.horizontal.3",
                    tint: Color(red: 0.70, green: 0.78, blue: 0.95),
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            Button {
                                Task {
                                    await service.restoreAll()
                                    if vm.isUltraGameModeActive { vm.isUltraGameModeActive = false }
                                    vm.showToast(service.statusMessage)
                                }
                            } label: { Label("Restore Defaults", systemImage: "arrow.uturn.backward.circle") }
                                .buttonStyle(SecondaryButtonStyle(tint: Theme.orange))
                                .disabled(service.isApplyingAll)
                            Button {
                                Task {
                                    await service.optimizeAll()
                                    vm.showToast(service.statusMessage)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if service.isApplyingAll { ProgressView().controlSize(.mini).tint(Color(red: 0.02, green: 0.05, blue: 0.10)) }
                                    Image(systemName: "bolt.fill")
                                    Text("Optimize All")
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(tint: Theme.yellow))
                            .disabled(service.isApplyingAll)
                        }
                    )
                )

                if !service.statusMessage.isEmpty {
                    HStack(spacing: 9) {
                        Image(systemName: "info.circle.fill").foregroundStyle(Theme.accent)
                        Text(service.statusMessage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                    .panel(padding: 13, radius: 15)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                    awdlCard
                    delayedAckCard
                    dnsFlushCard
                    mtuCard
                }

                ultraInfoPanel
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 26)
        }
        .task {
            await service.refresh()
        }
    }

    // MARK: AWDL

    private var awdlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(icon: "wifi.exclamationmark", title: "Fix Wi-Fi Ping Spikes", subtitle: "Disable AWDL Wi-Fi background scanning (AirDrop / AirPlay discovery).", tint: Theme.orange)
                Spacer()
                Pill(text: service.isAWDLDisabled ? "AWDL OFF" : "AWDL ACTIVE", color: service.isAWDLDisabled ? Theme.green : Theme.orange, icon: service.isAWDLDisabled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            }
            Text("macOS periodically switches Wi-Fi radio channels to scan for nearby Apple devices. This causes sharp 100–300 ms ping spikes every few seconds in games. Turning awdl0 off stops the spikes while normal Wi-Fi keeps working. AirDrop and AirPlay pause until you restore it.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.subtext)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if service.isAWDLDisabled {
                    Button { Task { let r = await service.toggleAWDL(disable: false); vm.showToast(r.1) } } label: { Label("Restore AirDrop (AWDL Up)", systemImage: "arrow.uturn.up.circle.fill") }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.green))
                } else {
                    Button { Task { let r = await service.toggleAWDL(disable: true); vm.showToast(r.1) } } label: { Label("Disable AWDL (Eliminate Spikes)", systemImage: "bolt.slash.fill") }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.orange))
                }
                Spacer()
                Pill(text: service.awdlAvailable ? "Requires admin password" : "awdl0 not found", color: Theme.faint, compact: true)
            }
            .disabled(service.isBusy || !service.awdlAvailable)
        }
        .panel(padding: 18, radius: 20, glow: service.isAWDLDisabled ? Theme.green.opacity(0.7) : .clear)
    }

    // MARK: Delayed ACK

    private var delayedAckCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(icon: "timer", title: "TCP Delayed ACK Tuning", subtitle: "Send game packets immediately instead of waiting for the 100 ms ACK timer.", tint: Theme.accent)
                Spacer()
                Pill(text: service.isDelayedAckDisabled ? "0 ms HOLDING" : "VALUE \(service.delayedAckValue)", color: service.isDelayedAckDisabled ? Theme.green : Theme.accent, icon: service.isDelayedAckDisabled ? "checkmark.circle.fill" : "clock.fill")
            }
            Text("By default macOS holds small TCP acknowledgements for about 100 ms (delayed ACK) to batch packets. Interactive games and voice chat feel this as extra latency. Setting net.inet.tcp.delayed_ack=0 removes the holding delay. You can restore the macOS default at any time.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.subtext)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if service.isDelayedAckDisabled {
                    Button { Task { let r = await service.toggleDelayedAck(disable: false); vm.showToast(r.1) } } label: { Label("Restore Default Delayed ACK", systemImage: "arrow.uturn.backward.circle.fill") }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.green))
                } else {
                    Button { Task { let r = await service.toggleDelayedAck(disable: true); vm.showToast(r.1) } } label: { Label("Disable Delayed ACK (0 ms)", systemImage: "bolt.fill") }
                        .buttonStyle(PrimaryButtonStyle(tint: Theme.accent))
                }
                Spacer()
                Pill(text: "Requires admin password", color: Theme.faint, compact: true)
            }
            .disabled(service.isBusy)
        }
        .panel(padding: 18, radius: 20, glow: service.isDelayedAckDisabled ? Theme.green.opacity(0.7) : .clear)
    }

    // MARK: DNS flush

    private var dnsFlushCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(icon: "trash.fill", title: "DNS Resolver Cache Purge", subtitle: "Flush mDNSResponder and dscacheutil to drop stale routes.", tint: Theme.purple)
                Spacer()
                Pill(text: "SAFE · REPEATABLE", color: Theme.green, compact: true)
            }
            Text("Old cached DNS answers and stale routes can send game traffic to a slow CDN edge or dead server. This purge clears both macOS resolver caches and restarts mDNSResponder so the next lookup takes a fresh route to game servers.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.subtext)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button { Task { let r = await service.flushDNS(); vm.showToast(r.1) } } label: { Label("Purge DNS Cache Now", systemImage: "trash.fill") }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.purple))
                    .disabled(service.isBusy)
                Spacer()
                Pill(text: "Requires admin password", color: Theme.faint, compact: true)
            }
        }
        .panel(padding: 18, radius: 20)
    }

    // MARK: MTU

    private var mtuCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(icon: "arrow.left.and.right", title: "Optimal MTU Analyzer", subtitle: "Binary search with ping -D to find the largest packet your line carries without fragmentation.", tint: Theme.yellow)
                Spacer()
                if let m = service.currentMTU {
                    Pill(text: "CURRENT \(m)", color: Theme.accent, compact: true)
                }
            }
            Text("Oversized packets get fragmented or dropped, which causes stutter and rubber-banding in games. The analyzer tests packet sizes with the Don't Fragment flag to find the best MTU for your current path (including VPN overhead).")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.subtext)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let opt = service.optimalMTU {
                    StatCard(title: "Optimal MTU", value: "\(opt)", subtitle: "Payload \(service.optimalPayload ?? 0) + 28 bytes header", icon: "checkmark.seal.fill", color: Theme.green)
                } else {
                    StatCard(title: "Optimal MTU", value: service.isAnalyzingMTU ? "…" : "—", subtitle: service.isAnalyzingMTU ? "Testing packet sizes…" : "Not analyzed yet", icon: "ruler.fill", color: Theme.yellow)
                }
            }
            if service.isAnalyzingMTU { ProgressBar(value: 0.6, color: Theme.yellow) }
            if !service.mtuStatusMessage.isEmpty {
                Text(service.mtuStatusMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button { Task { await service.analyzeMTU() } } label: { Label(service.isAnalyzingMTU ? "Analyzing…" : "Test Optimal MTU", systemImage: "ruler.fill") }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.yellow))
                    .disabled(service.isAnalyzingMTU)
                if let opt = service.optimalMTU {
                    Button {
                        Task {
                            let ok = await service.applyMTU(opt)
                            vm.showToast(ok ? "MTU \(opt) applied to \(service.activeInterface)." : service.mtuStatusMessage)
                        }
                    } label: { Label("Apply MTU to \(service.activeInterface)", systemImage: "checkmark.circle.fill") }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                }
                Spacer()
            }
        }
        .panel(padding: 18, radius: 20)
    }

    private var ultraInfoPanel: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "bolt.shield.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.yellow)
                .frame(width: 46, height: 46)
                .background(Theme.yellow.opacity(0.14), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 5) {
                Text("Ultra Game Mode — One Click")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("Ultra Game Mode applies the AWDL spike fix, disables TCP delayed ACK, purges DNS caches and freezes background bandwidth hogs (except whitelisted and system apps). Turn it off to restore everything. You can toggle it from the sidebar at any time.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                if let d = service.lastOptimizedDate {
                    Text("Last optimized: \(d.formatted(date: .abbreviated, time: .shortened))")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.faint)
                }
            }
            Spacer()
            Button {
                Task { await vm.toggleUltraGameMode() }
            } label: {
                Label(vm.isUltraGameModeActive ? "Turn Off Game Mode" : "Activate Ultra Game Mode", systemImage: "bolt.fill")
            }
            .buttonStyle(PrimaryButtonStyle(tint: vm.isUltraGameModeActive ? Theme.red : Theme.yellow))
            .disabled(vm.ultraBusy)
        }
        .panel(padding: 18, radius: 20, glow: Theme.yellow.opacity(vm.isUltraGameModeActive ? 0.8 : 0))
    }
}
