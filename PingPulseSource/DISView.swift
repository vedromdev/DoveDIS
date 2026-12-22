import SwiftUI
import Charts

// Dove Internet Score — instrument-readout UI.
// Design language: charcoal #0B0C0E, steel-blue #8FA8C8, Fraunces for display
// numerals, Space Grotesk for headings, IBM Plex Sans for body, JetBrains Mono
// for data. No purple gradients, no rounded marketing cards, no emoji icons.

enum DoveColors {
    static let bg = Color(hex: "#0B0C0E")
    static let panel = Color(hex: "#101317")
    static let panelHi = Color(hex: "#151A20")
    static let line = Color(hex: "#232A33")
    static let lineHi = Color(hex: "#343E4A")
    static let accent = Color(hex: "#8FA8C8")
    static let text = Color(hex: "#E9EDF2")
    static let sub = Color(hex: "#9AA5B1")
    static let faint = Color(hex: "#626D79")
    static let green = Color(hex: "#6FA88A")     // only for bands >= 70
    static let amber = Color(hex: "#C9A24B")
    static let orange = Color(hex: "#D3803A")
    static let red = Color(hex: "#C94F4F")
    static let crimson = Color(hex: "#9E3D3D")
}

/// Colour encodes the verdict band. No green below 70.
func doveBandColor(_ score: Double) -> Color {
    if score >= 70 { return DoveColors.green }
    if score >= 60 { return DoveColors.accent }
    if score >= 50 { return DoveColors.amber }
    if score >= 40 { return DoveColors.orange }
    if score >= 30 { return Color(hex: "#C46A45") }
    if score >= 20 { return DoveColors.red }
    return DoveColors.crimson
}

enum DoveFont {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .custom("Fraunces", size: size).weight(weight)
    }
    static func heading(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .custom("Space Grotesk", size: size).weight(weight)
    }
    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("IBM Plex Sans", size: size).weight(weight)
    }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("JetBrains Mono", size: size).weight(weight)
    }
}

// MARK: - Explanations for sub-indices (plain language)

struct SubIndexInfo {
    let name: String
    let title: String
    let meaning: String
    let rawFields: [(String, String)]
}

enum DISExplanations {
    static let pillarMeaning: [String: String] = [
        "freedom": "Can you reach the open internet? Blocking, DNS integrity, protocol freedom and encrypted transport.",
        "performance": "How fast is the open internet you can reach? Sustained download, upload, routing and loaded latency.",
        "stability": "Does it hold up? Packet loss, jitter, reliability, consistency over time, outages and compatibility.",
        "gaming": "Realtime quality: game latency, loss bursts, jitter and NAT type.",
        "honesty": "Does your provider deliver what it advertises? Advertised vs delivered, speed-test tricks and throttling."
    ]

    static let all: [String: SubIndexInfo] = [
        "service_access": SubIndexInfo(name: "service_access", title: "Service access",
            meaning: "Share of international services that actually work, above normal internet noise.",
            rawFields: [("core_blocked_fraction", "Weighted blocked fraction across all categories"), ("worst_category_blocked_fraction", "Blocked fraction in the worst category"), ("control_failure_fraction", "Control failure rate (baseline noise)"), ("n_censorship_probes", "Censorship probes performed")]),
        "dns_integrity": SubIndexInfo(name: "dns_integrity", title: "DNS integrity",
            meaning: "Are DNS answers real? Poisoning, NXDOMAIN lies, hijacking and resolver consistency.",
            rawFields: [("dns_poisoned_fraction", "Answers that disagree with encrypted DNS"), ("dns_nxdomain_lie_fraction", "NXDOMAIN replies for real domains"), ("dns_hijack_fraction", "Blockpage / private addresses returned"), ("dns_success_rate", "DNS queries answered"), ("dns_resolver_consistency", "Repeated queries returning the same answer"), ("n_dns_probes", "DNS queries performed")]),
        "protocol_freedom": SubIndexInfo(name: "protocol_freedom", title: "Protocol freedom",
            meaning: "Can VPN and modern protocols complete a handshake? WireGuard, OpenVPN, IKEv2, QUIC and open ports.",
            rawFields: [("wireguard_success", "WireGuard handshake success"), ("openvpn_udp_success", "OpenVPN UDP success"), ("openvpn_tcp_success", "OpenVPN TCP success"), ("ikev2_success", "IKEv2 success"), ("quic_success", "QUIC handshake success"), ("udp_port_open_fraction", "UDP probes answered"), ("tcp_port_open_fraction", "TCP 443 connects succeeded")]),
        "encrypted_transport": SubIndexInfo(name: "encrypted_transport", title: "Encrypted transport",
            meaning: "Do DoH, DoT and QUIC work? Encrypted DNS and HTTP/3 keep your traffic private and hard to filter.",
            rawFields: [("doh_success_rate", "DNS-over-HTTPS success"), ("dot_success_rate", "DNS-over-TLS success"), ("quic_success", "QUIC handshake success")]),
        "censorship_severity": SubIndexInfo(name: "censorship_severity", title: "Censorship severity",
            meaning: "How aggressive is the filtering? SNI resets, IP blocks, block pages and throttled services.",
            rawFields: [("sni_rst_rate", "Targets reset during TLS SNI handshake"), ("ip_block_rate", "Targets blocked at the IP level"), ("blockpage_rate", "Targets returning a block page"), ("throttled_service_fraction", "Weighted share of throttled categories")]),
        "intl_download": SubIndexInfo(name: "intl_download", title: "International download",
            meaning: "Sustained download speed to neutral international servers. p10 and median, never the peak.",
            rawFields: [("dl_intl_p10_mbps", "10th percentile of sustained download samples"), ("dl_intl_median_mbps", "Median of sustained download samples")]),
        "upload": SubIndexInfo(name: "upload", title: "Upload",
            meaning: "Sustained upload speed p10 to neutral international servers.",
            rawFields: [("ul_intl_p10_mbps", "10th percentile of sustained upload samples")]),
        "domestic_download": SubIndexInfo(name: "domestic_download", title: "Domestic download",
            meaning: "Sustained download speed to a domestic or nearby server. Worth only 5% of performance.",
            rawFields: [("dl_domestic_p10_mbps", "10th percentile of sustained domestic download samples")]),
        "latency_route": SubIndexInfo(name: "latency_route", title: "Latency and routing",
            meaning: "Round-trip time near and far, compared with physics-optimal routing for that distance.",
            rawFields: [("rtt_near_p50_ms", "Near median RTT"), ("rtt_near_p95_ms", "Near p95 RTT"), ("rtt_far_p50_ms", "Far median RTT"), ("ideal_near_ms", "Physics-optimal near RTT"), ("ideal_far_ms", "Physics-optimal far RTT")]),
        "loaded_latency": SubIndexInfo(name: "loaded_latency", title: "Loaded latency",
            meaning: "How much latency grows when your line is busy (bufferbloat).",
            rawFields: [("loaded_rtt_p95_ms", "p95 RTT while downloading at full speed"), ("idle_rtt_p95_ms", "p95 RTT while idle")]),
        "single_flow": SubIndexInfo(name: "single_flow", title: "Single-flow download",
            meaning: "Speed one connection can get on its own. Streaming and downloads use one flow.",
            rawFields: [("single_flow_dl_mbps", "Median sustained single-flow download")]),
        "web_video": SubIndexInfo(name: "web_video", title: "Web and video",
            meaning: "Time to first byte, page load, video start-up and rebuffering on neutral endpoints.",
            rawFields: [("ttfb_p75_ms", "p75 time to first byte"), ("page_load_p75_s", "p75 page load time"), ("video_startup_s", "Video start-up time"), ("rebuffer_ratio", "Rebuffer time / play time")]),
        "dns_speed": SubIndexInfo(name: "dns_speed", title: "DNS speed",
            meaning: "How fast your resolver answers, median and p95.",
            rawFields: [("dns_rtt_p50_ms", "Median DNS RTT"), ("dns_rtt_p95_ms", "p95 DNS RTT")]),
        "loss_process": SubIndexInfo(name: "loss_process", title: "Loss process",
            meaning: "Packet loss after removing the local link's share, burst loss, retransmits and reordering.",
            rawFields: [("udp_loss_percent", "Measured UDP loss"), ("gateway_loss_percent", "Local link loss (attribution)"), ("burst_loss_conditional", "P(loss | previous packet lost)"), ("max_burst_length", "Longest consecutive loss burst"), ("tcp_retrans_percent", "TCP retransmissions"), ("reordering_percent", "Packets arriving out of order")]),
        "jitter_spikes": SubIndexInfo(name: "jitter_spikes", title: "Jitter and spikes",
            meaning: "Variation in latency, after removing local Wi-Fi noise, plus spike frequency and duration.",
            rawFields: [("jitter_p95_ms", "p95 RTT variation"), ("gateway_rtt_p95_ms", "Gateway RTT p95 (attribution)"), ("spike_rate_per_min", "Latency spikes per minute"), ("spike_mean_duration_s", "Mean spike duration"), ("rtt_near_p99_ms", "Near p99 RTT")]),
        "connection_reliability": SubIndexInfo(name: "connection_reliability", title: "Connection reliability",
            meaning: "TLS, HTTP and TCP success rates, plus resets and timeouts.",
            rawFields: [("tls_success_rate", "TLS success rate"), ("http_success_rate", "HTTP success rate"), ("tcp_connect_success_rate", "TCP connect success rate"), ("reset_rate_percent", "Connections reset"), ("timeout_rate_percent", "Connections timed out")]),
        "temporal_consistency": SubIndexInfo(name: "temporal_consistency", title: "Temporal consistency",
            meaning: "Peak-hour collapse and day-night variation. A line that dies every evening is not good.",
            rawFields: [("peak_dl_p10_mbps", "Peak-hour download p10"), ("offpeak_dl_p10_mbps", "Off-peak download p10"), ("diurnal_cv", "Coefficient of variation over 24 h"), ("worst_hour_factor", "Worst hour / median performance")]),
        "outage": SubIndexInfo(name: "outage", title: "Outages",
            meaning: "Minutes offline and disconnects per day.",
            rawFields: [("outage_minutes_per_day", "Outage minutes per day"), ("disconnects_per_day", "Disconnects per day")]),
        "compatibility": SubIndexInfo(name: "compatibility", title: "Compatibility",
            meaning: "IPv6 reachability and latency, MTU blackholes and fragmentation.",
            rawFields: [("ipv6_success_rate", "IPv6 connect success"), ("ipv6_latency_ratio", "IPv6 RTT / IPv4 RTT"), ("mtu_blackhole_rate", "Large packets dropped with DF"), ("fragmentation_success_rate", "Fragmented packets delivered")]),
        "game_latency": SubIndexInfo(name: "game_latency", title: "Game latency",
            meaning: "Median and p95 round-trip time for realtime UDP traffic.",
            rawFields: [("game_rtt_p50_ms", "Game-region median RTT"), ("game_rtt_p95_ms", "Game-region p95 RTT")]),
        "game_loss_burst": SubIndexInfo(name: "game_loss_burst", title: "Game loss and bursts",
            meaning: "Packet loss and burst loss for realtime traffic. The worst killer in online games.",
            rawFields: [("game_loss_percent", "Game traffic loss"), ("game_burst_conditional", "P(loss | previous packet lost)")]),
        "game_jitter": SubIndexInfo(name: "game_jitter", title: "Game jitter",
            meaning: "RTT variation for realtime traffic.",
            rawFields: [("game_jitter_ms", "Game jitter")]),
        "nat_ports": SubIndexInfo(name: "nat_ports", title: "NAT and inbound ports",
            meaning: "NAT type (open, moderate, strict, CGNAT, blocked) and whether inbound ports work.",
            rawFields: [("nat_type", "NAT type from STUN"), ("inbound_port_success_rate", "Inbound port test success")]),
        "advertised_delivery": SubIndexInfo(name: "advertised_delivery", title: "Advertised delivery",
            meaning: "What you get versus what your plan promises: domestic, international and upload.",
            rawFields: [("advertised_dl_mbps", "Advertised download speed"), ("advertised_ul_mbps", "Advertised upload speed"), ("dl_domestic_p10_mbps", "Domestic download p10"), ("dl_intl_median_mbps", "International download median"), ("ul_intl_p10_mbps", "Upload p10")]),
        "speedtest_inflation": SubIndexInfo(name: "speedtest_inflation", title: "Speed-test inflation",
            meaning: "Recognised speed-test endpoints versus neutral endpoints in the same region.",
            rawFields: [("speedtest_dl_mbps", "Download from a recognised speed-test endpoint"), ("neutral_dl_mbps", "Download from neutral endpoints")]),
        "discrimination": SubIndexInfo(name: "discrimination", title: "Discrimination / throttling",
            meaning: "Speed of the worst-performing service category compared with neutral traffic.",
            rawFields: [("worst_category_speed_ratio", "Throttled category speed / neutral speed")]),
        "burst_trick": SubIndexInfo(name: "burst_trick", title: "Burst trick",
            meaning: "Short bursts and multi-flow speed versus sustained single-flow speed.",
            rawFields: [("burst_dl_mbps", "Peak 1-second download burst"), ("dl_intl_p10_mbps", "Sustained download p10"), ("single_flow_dl_mbps", "Single-flow download"), ("multi_flow_dl_mbps", "Multi-flow download")])
    ]

    static let pillarSubindices: [(String, [String])] = DIS_PILLAR_MAP.map { ($0.0, $0.1.map { $0.0 }) }

    static let allRawLabels: [(String, String, (DISRaw) -> String)] = [
        ("Local link", "gateway_rtt_p95_ms", { String(format: "%.1f ms", $0.gateway_rtt_p95_ms) }),
        ("Local link", "gateway_loss_percent", { String(format: "%.2f %%", $0.gateway_loss_percent) }),
        ("DNS", "dns_success_rate", { String(format: "%.3f", $0.dns_success_rate) }),
        ("DNS", "dns_rtt_p50_ms", { String(format: "%.1f ms", $0.dns_rtt_p50_ms) }),
        ("DNS", "dns_rtt_p95_ms", { String(format: "%.1f ms", $0.dns_rtt_p95_ms) }),
        ("DNS", "dns_poisoned_fraction", { String(format: "%.3f", $0.dns_poisoned_fraction) }),
        ("DNS", "dns_nxdomain_lie_fraction", { String(format: "%.3f", $0.dns_nxdomain_lie_fraction) }),
        ("DNS", "dns_hijack_fraction", { String(format: "%.3f", $0.dns_hijack_fraction) }),
        ("DNS", "dns_resolver_consistency", { String(format: "%.3f", $0.dns_resolver_consistency) }),
        ("DNS", "doh_success_rate", { String(format: "%.3f", $0.doh_success_rate) }),
        ("DNS", "dot_success_rate", { String(format: "%.3f", $0.dot_success_rate) }),
        ("Censorship", "core_blocked_fraction", { String(format: "%.3f", $0.core_blocked_fraction) }),
        ("Censorship", "worst_category_blocked_fraction", { String(format: "%.3f", $0.worst_category_blocked_fraction) }),
        ("Censorship", "control_failure_fraction", { String(format: "%.3f", $0.control_failure_fraction) }),
        ("Censorship", "sni_rst_rate", { String(format: "%.3f", $0.sni_rst_rate) }),
        ("Censorship", "ip_block_rate", { String(format: "%.3f", $0.ip_block_rate) }),
        ("Censorship", "blockpage_rate", { String(format: "%.3f", $0.blockpage_rate) }),
        ("Censorship", "throttled_service_fraction", { String(format: "%.3f", $0.throttled_service_fraction) }),
        ("Censorship", "tls_mitm_confirmed", { $0.tls_mitm_confirmed ? "true" : "false" }),
        ("Censorship", "whitelist_mode", { $0.whitelist_mode ? "true" : "false" }),
        ("Protocols", "wireguard_success", { String(format: "%.3f", $0.wireguard_success) }),
        ("Protocols", "openvpn_udp_success", { String(format: "%.3f", $0.openvpn_udp_success) }),
        ("Protocols", "openvpn_tcp_success", { String(format: "%.3f", $0.openvpn_tcp_success) }),
        ("Protocols", "ikev2_success", { String(format: "%.3f", $0.ikev2_success) }),
        ("Protocols", "quic_success", { String(format: "%.3f", $0.quic_success) }),
        ("Protocols", "udp_port_open_fraction", { String(format: "%.3f", $0.udp_port_open_fraction) }),
        ("Protocols", "tcp_port_open_fraction", { String(format: "%.3f", $0.tcp_port_open_fraction) }),
        ("Throughput", "dl_intl_p10_mbps", { String(format: "%.2f Mbps", $0.dl_intl_p10_mbps) }),
        ("Throughput", "dl_intl_median_mbps", { String(format: "%.2f Mbps", $0.dl_intl_median_mbps) }),
        ("Throughput", "dl_domestic_p10_mbps", { String(format: "%.2f Mbps", $0.dl_domestic_p10_mbps) }),
        ("Throughput", "ul_intl_p10_mbps", { String(format: "%.2f Mbps", $0.ul_intl_p10_mbps) }),
        ("Throughput", "single_flow_dl_mbps", { String(format: "%.2f Mbps", $0.single_flow_dl_mbps) }),
        ("Throughput", "multi_flow_dl_mbps", { String(format: "%.2f Mbps", $0.multi_flow_dl_mbps) }),
        ("Throughput", "burst_dl_mbps", { String(format: "%.2f Mbps", $0.burst_dl_mbps) }),
        ("Throughput", "peak_dl_p10_mbps", { String(format: "%.2f Mbps", $0.peak_dl_p10_mbps) }),
        ("Throughput", "offpeak_dl_p10_mbps", { String(format: "%.2f Mbps", $0.offpeak_dl_p10_mbps) }),
        ("Latency", "rtt_near_p50_ms", { String(format: "%.1f ms", $0.rtt_near_p50_ms) }),
        ("Latency", "rtt_near_p95_ms", { String(format: "%.1f ms", $0.rtt_near_p95_ms) }),
        ("Latency", "rtt_near_p99_ms", { String(format: "%.1f ms", $0.rtt_near_p99_ms) }),
        ("Latency", "rtt_far_p50_ms", { String(format: "%.1f ms", $0.rtt_far_p50_ms) }),
        ("Latency", "ideal_near_ms", { String(format: "%.1f ms", $0.ideal_near_ms) }),
        ("Latency", "ideal_far_ms", { String(format: "%.1f ms", $0.ideal_far_ms) }),
        ("Latency", "loaded_rtt_p95_ms", { String(format: "%.1f ms", $0.loaded_rtt_p95_ms) }),
        ("Latency", "idle_rtt_p95_ms", { String(format: "%.1f ms", $0.idle_rtt_p95_ms) }),
        ("Latency", "jitter_p95_ms", { String(format: "%.2f ms", $0.jitter_p95_ms) }),
        ("Latency", "spike_rate_per_min", { String(format: "%.2f /min", $0.spike_rate_per_min) }),
        ("Latency", "spike_mean_duration_s", { String(format: "%.2f s", $0.spike_mean_duration_s) }),
        ("Loss", "udp_loss_percent", { String(format: "%.3f %%", $0.udp_loss_percent) }),
        ("Loss", "tcp_retrans_percent", { String(format: "%.2f %%", $0.tcp_retrans_percent) }),
        ("Loss", "burst_loss_conditional", { String(format: "%.3f", $0.burst_loss_conditional) }),
        ("Loss", "max_burst_length", { String(format: "%.1f", $0.max_burst_length) }),
        ("Loss", "reordering_percent", { String(format: "%.2f %%", $0.reordering_percent) }),
        ("Reliability", "tls_success_rate", { String(format: "%.3f", $0.tls_success_rate) }),
        ("Reliability", "http_success_rate", { String(format: "%.3f", $0.http_success_rate) }),
        ("Reliability", "tcp_connect_success_rate", { String(format: "%.3f", $0.tcp_connect_success_rate) }),
        ("Reliability", "reset_rate_percent", { String(format: "%.2f %%", $0.reset_rate_percent) }),
        ("Reliability", "timeout_rate_percent", { String(format: "%.2f %%", $0.timeout_rate_percent) }),
        ("Reliability", "outage_minutes_per_day", { String(format: "%.1f min/day", $0.outage_minutes_per_day) }),
        ("Reliability", "disconnects_per_day", { String(format: "%.1f /day", $0.disconnects_per_day) }),
        ("Gaming", "game_rtt_p50_ms", { String(format: "%.1f ms", $0.game_rtt_p50_ms) }),
        ("Gaming", "game_rtt_p95_ms", { String(format: "%.1f ms", $0.game_rtt_p95_ms) }),
        ("Gaming", "game_jitter_ms", { String(format: "%.2f ms", $0.game_jitter_ms) }),
        ("Gaming", "game_loss_percent", { String(format: "%.3f %%", $0.game_loss_percent) }),
        ("Gaming", "game_burst_conditional", { String(format: "%.3f", $0.game_burst_conditional) }),
        ("Gaming", "nat_type", { $0.nat_type }),
        ("Gaming", "inbound_port_success_rate", { String(format: "%.3f", $0.inbound_port_success_rate) }),
        ("Web / video", "ttfb_p75_ms", { String(format: "%.1f ms", $0.ttfb_p75_ms) }),
        ("Web / video", "page_load_p75_s", { String(format: "%.2f s", $0.page_load_p75_s) }),
        ("Web / video", "video_startup_s", { String(format: "%.2f s", $0.video_startup_s) }),
        ("Web / video", "rebuffer_ratio", { String(format: "%.4f", $0.rebuffer_ratio) }),
        ("Compatibility", "ipv6_success_rate", { String(format: "%.3f", $0.ipv6_success_rate) }),
        ("Compatibility", "ipv6_latency_ratio", { String(format: "%.2f ×", $0.ipv6_latency_ratio) }),
        ("Compatibility", "mtu_blackhole_rate", { String(format: "%.3f", $0.mtu_blackhole_rate) }),
        ("Compatibility", "fragmentation_success_rate", { String(format: "%.3f", $0.fragmentation_success_rate) }),
        ("Honesty", "advertised_dl_mbps", { String(format: "%.1f Mbps", $0.advertised_dl_mbps) }),
        ("Honesty", "advertised_ul_mbps", { String(format: "%.1f Mbps", $0.advertised_ul_mbps) }),
        ("Honesty", "speedtest_dl_mbps", { String(format: "%.2f Mbps", $0.speedtest_dl_mbps) }),
        ("Honesty", "neutral_dl_mbps", { String(format: "%.2f Mbps", $0.neutral_dl_mbps) }),
        ("Honesty", "worst_category_speed_ratio", { String(format: "%.3f", $0.worst_category_speed_ratio) }),
        ("Temporal", "diurnal_cv", { String(format: "%.3f", $0.diurnal_cv) }),
        ("Temporal", "worst_hour_factor", { String(format: "%.3f", $0.worst_hour_factor) }),
        ("Evidence", "n_censorship_probes", { String(format: "%.0f", $0.n_censorship_probes) }),
        ("Evidence", "n_dns_probes", { String(format: "%.0f", $0.n_dns_probes) }),
        ("Evidence", "n_latency_samples", { String(format: "%.0f", $0.n_latency_samples) }),
        ("Evidence", "n_sessions", { String(format: "%.0f", $0.n_sessions) }),
        ("Evidence", "endpoint_diversity", { String(format: "%.3f", $0.endpoint_diversity) }),
        ("Evidence", "inconclusive_fraction", { String(format: "%.3f", $0.inconclusive_fraction) })
    ]
}

// MARK: - Root Dove view

enum DoveScreen: String, CaseIterable, Identifiable {
    case score = "Score"
    case evidence = "Evidence"
    case subindices = "Sub-indices"
    case censorship = "Censorship"
    case dns = "DNS"
    case gaming = "Gaming"
    case honesty = "Honesty"
    case history = "History"
    case provider = "Provider"
    case debug = "Debug"
    var id: String { rawValue }
}

struct RawDetailSheet: Identifiable {
    let id = UUID()
    let title: String
    let rows: [(String, String)]
}

struct DoveView: View {
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var dis: DISService
    @State private var screen: DoveScreen = .score
    @State private var rawDetail: RawDetailSheet? = nil
    @State private var showSettings = false
    @State private var selectedEvidence: DISEvidenceItem? = nil

    var body: some View {
        VStack(spacing: 0) {
            header
            navBar
            Divider().overlay(DoveColors.line)
            ScrollView {
                Group {
                    switch screen {
                    case .score: scoreScreen
                    case .evidence: evidenceScreen
                    case .subindices: subindicesScreen
                    case .censorship: censorshipScreen
                    case .dns: dnsScreen
                    case .gaming: gamingScreen
                    case .honesty: honestyScreen
                    case .history: historyScreen
                    case .provider: providerScreen
                    case .debug: debugScreen
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: 1180, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(DoveColors.bg)
        }
        .background(DoveColors.bg)
        .sheet(item: $rawDetail) { detail in
            rawDetailSheet(detail)
        }
        .sheet(isPresented: $showSettings) {
            doveSettingsSheet
        }
    }

    private var session: DISSessionRecord? { dis.currentScoreSession }

    // MARK: Header + nav

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("DOVE INTERNET SCORE")
                        .font(DoveFont.heading(20, .bold))
                        .tracking(1.6)
                        .foregroundStyle(DoveColors.text)
                    Text("CENSORSHIP DETECTOR · OPEN-INTERNET BENCHMARK · \(DISVersion.algorithmVersion)")
                        .font(DoveFont.mono(9.5, .medium))
                        .tracking(0.8)
                        .foregroundStyle(DoveColors.accent)
                }
                Spacer()
                if dis.isRunning {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(DoveColors.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(dis.phase)
                                .font(DoveFont.body(11, .medium))
                                .foregroundStyle(DoveColors.text)
                                .lineLimit(1)
                            ProgressView(value: dis.progress).progressViewStyle(.linear).tint(DoveColors.accent).frame(width: 160)
                        }
                    }
                }
                Button {
                    showSettings = true
                } label: {
                    Label("Probe settings", systemImage: "slider.horizontal.3")
                        .font(DoveFont.heading(11, .semibold))
                        .foregroundStyle(DoveColors.sub)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(DoveColors.panel, in: Rectangle())
                        .overlay(Rectangle().stroke(DoveColors.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                Button {
                    Task { await dis.runFull() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                        Text(dis.isRunning ? "RUNNING…" : "RUN FULL TEST")
                    }
                    .font(DoveFont.heading(11, .bold))
                    .tracking(0.6)
                    .foregroundStyle(Color.black.opacity(0.85))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(DoveColors.accent, in: Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(dis.isRunning)
                .help("Full probe run: about 2–4 minutes and 100–400 MB of data. Needs the probe pack switch on.")
            }
            if !dis.errorMessage.isEmpty {
                Text(dis.errorMessage)
                    .font(DoveFont.body(11.5, .medium))
                    .foregroundStyle(DoveColors.amber)
            }
            if !dis.lastRunNote.isEmpty && !dis.isRunning {
                Text(dis.lastRunNote)
                    .font(DoveFont.mono(10))
                    .foregroundStyle(DoveColors.faint)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background(DoveColors.panel)
    }

    private var navBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(DoveScreen.allCases) { s in
                    Button {
                        screen = s
                    } label: {
                        Text(s.rawValue.uppercased())
                            .font(DoveFont.heading(10.5, .bold))
                            .tracking(1.0)
                            .foregroundStyle(screen == s ? DoveColors.text : DoveColors.faint)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(screen == s ? DoveColors.bg : DoveColors.panel)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(screen == s ? DoveColors.accent : Color.clear).frame(height: 2)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .background(DoveColors.panel)
    }

    // MARK: Panel helpers

    private func panel<Content: View>(_ title: String, _ subtitle: String? = nil, accent: Color = DoveColors.accent, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Rectangle().fill(accent).frame(width: 3, height: 12)
                Text(title.uppercased())
                    .font(DoveFont.heading(11, .bold))
                    .tracking(1.2)
                    .foregroundStyle(DoveColors.text)
                if let subtitle {
                    Text(subtitle)
                        .font(DoveFont.body(11))
                        .foregroundStyle(DoveColors.faint)
                }
                Spacer()
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DoveColors.panel)
        .overlay(Rectangle().stroke(DoveColors.line, lineWidth: 1))
    }

    private func emptyState(_ title: String, _ message: String) -> some View {
        panel("No data yet", accent: DoveColors.amber) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(DoveFont.heading(15, .bold))
                    .foregroundStyle(DoveColors.text)
                Text(message)
                    .font(DoveFont.body(12.5))
                    .foregroundStyle(DoveColors.sub)
                    .fixedSize(horizontal: false, vertical: true)
                Text("The censorship probe pack and throughput tests are opt-in. Open Probe settings to turn them on. Everything is computed and stored on this Mac.")
                    .font(DoveFont.body(11.5))
                    .foregroundStyle(DoveColors.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: SCORE SCREEN

    private var scoreScreen: some View {
        Group {
            if let s = session {
                let r = s.result
                VStack(alignment: .leading, spacing: 14) {
                    scoreHero(s, r)
                    HStack(alignment: .top, spacing: 14) {
                        pillarsPanel(s, r)
                        waterfallPanel(s, r)
                    }
                    HStack(alignment: .top, spacing: 14) {
                        capsAndFlagsPanel(s, r)
                        contextPanel(s, r)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    emptyState("Your first DIS score is one run away.",
                               "The Dove Internet Score (DIS) is a strict 0–100 number for the open internet. Speed can never buy forgiveness for censorship, packet loss, instability or provider manipulation. A fast cage is still a cage.")
                    privacyPanel
                }
            }
        }
    }

    private func scoreHero(_ s: DISSessionRecord, _ r: DISResult) -> some View {
        let color = doveBandColor(r.score)
        let conf = r.confidence
        let thin = conf < 0.65 || s.partialModules.count >= 4
        let grade: String = conf >= 0.85 ? "A" : conf >= 0.70 ? "B" : conf >= 0.55 ? "C" : conf >= 0.40 ? "D" : "F"
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 18) {
                Button {
                    rawDetail = RawDetailSheet(title: "DIS score inputs", rows: allRawRows(s.raw))
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(String(format: "%.1f", r.score))
                            .font(DoveFont.display(118, .bold))
                            .foregroundStyle(color)
                            .monospacedDigit()
                        Text("/ 100")
                            .font(DoveFont.mono(13, .medium))
                            .foregroundStyle(DoveColors.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Tap to see every raw input behind this score")

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("VERDICT")
                            .font(DoveFont.mono(9, .bold)).tracking(1.1).foregroundStyle(DoveColors.faint)
                        if thin {
                            stamp("PROVISIONAL", tint: DoveColors.amber)
                        }
                    }
                    Text(r.verdict)
                        .font(DoveFont.heading(22, .bold))
                        .foregroundStyle(color)
                    Text("DIS · \(s.algorithmVersion) · band \(Int(ceil(r.score / 10)) * 10 - 10)–\(Int(ceil(r.score / 10)) * 10 > 100 ? 100 : Int(ceil(r.score / 10)) * 10)")
                        .font(DoveFont.mono(10))
                        .foregroundStyle(DoveColors.faint)
                    // Interval range bar
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("CONFIDENCE INTERVAL \(String(format: "%.1f", r.intervalLow)) – \(String(format: "%.1f", r.intervalHigh))")
                                .font(DoveFont.mono(9.5, .bold)).tracking(0.8).foregroundStyle(DoveColors.sub)
                            Spacer()
                            Text("CONFIDENCE \(String(format: "%.0f", conf * 100))% · GRADE \(grade)")
                                .font(DoveFont.mono(9.5, .bold)).tracking(0.8).foregroundStyle(conf < 0.55 ? DoveColors.amber : DoveColors.sub)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(DoveColors.line).frame(height: 8)
                                Rectangle().fill(color.opacity(0.35))
                                    .frame(width: max(2, geo.size.width * (r.intervalHigh - r.intervalLow) / 100), height: 8)
                                    .offset(x: geo.size.width * r.intervalLow / 100)
                                Rectangle().fill(color).frame(width: 3, height: 16)
                                    .offset(x: max(0, min(geo.size.width - 3, geo.size.width * r.score / 100 - 1.5)), y: -4)
                            }
                        }
                        .frame(height: 10)
                        HStack {
                            Text("0 · shutdown").font(DoveFont.mono(8)).foregroundStyle(DoveColors.faint)
                            Spacer()
                            Text("50 · compromised").font(DoveFont.mono(8)).foregroundStyle(DoveColors.faint)
                            Spacer()
                            Text("70 · good").font(DoveFont.mono(8)).foregroundStyle(DoveColors.faint)
                            Spacer()
                            Text("100").font(DoveFont.mono(8)).foregroundStyle(DoveColors.faint)
                        }
                    }
                    .frame(maxWidth: 430)
                    if thin {
                        Text("Provisional: evidence is thin (\(s.partialModules.count) partial module(s), confidence \(String(format: "%.0f", conf * 100))%). The score is pulled down and the interval is wider.")
                            .font(DoveFont.body(11))
                            .foregroundStyle(DoveColors.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DoveColors.panel)
        .overlay(Rectangle().stroke(color.opacity(0.45), lineWidth: 1))
    }

    private func stamp(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(DoveFont.mono(9, .bold))
            .tracking(1.0)
            .foregroundStyle(tint)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .overlay(Rectangle().stroke(tint.opacity(0.8), lineWidth: 1.2))
    }

    private func pillarsPanel(_ s: DISSessionRecord, _ r: DISResult) -> some View {
        let weakest = r.pillars.min { $0.value < $1.value }?.key ?? ""
        return panel("Five pillars", "power mean + worst-quartile CVaR") {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(DIS_PILLAR_ORDER, id: \.self) { key in
                    let v = r.pillars[key] ?? 0
                    Button {
                        rawDetail = RawDetailSheet(title: "\(key.capitalized) pillar · \(String(format: "%.3f", v))", rows: rawRowsForPillar(key, s.raw))
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(key.uppercased())
                                    .font(DoveFont.heading(11, .bold)).tracking(0.8)
                                    .foregroundStyle(key == weakest ? DoveColors.amber : DoveColors.text)
                                    .frame(width: 110, alignment: .leading)
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Rectangle().fill(DoveColors.line).frame(height: 9)
                                        Rectangle().fill(key == weakest ? DoveColors.amber : DoveColors.accent)
                                            .frame(width: max(2, geo.size.width * v), height: 9)
                                    }
                                }
                                .frame(height: 9)
                                Text(String(format: "%.3f", v))
                                    .font(DoveFont.mono(11, .semibold)).foregroundStyle(DoveColors.text)
                                    .frame(width: 52, alignment: .trailing)
                                Text("\(Int(DIS_PILLAR_WEIGHTS.first { $0.0 == key }?.1 ?? 0 * 100))%")
                                    .font(DoveFont.mono(9)).foregroundStyle(DoveColors.faint).frame(width: 30, alignment: .trailing)
                            }
                            if key == weakest {
                                Text("WEAKEST LINK — \((DISExplanations.pillarMeaning[key] ?? ""))")
                                    .font(DoveFont.body(10.5, .medium))
                                    .foregroundStyle(DoveColors.amber)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Text(String(format: "Weakest-link factor: 0.92 + 0.08 × %.3f", r.pillars[weakest] ?? 0))
                    .font(DoveFont.mono(9.5)).foregroundStyle(DoveColors.faint)
            }
        }
    }

    private func waterfallPanel(_ s: DISSessionRecord, _ r: DISResult) -> some View {
        let sorted = r.penalty_waterfall.sorted { $0.value > $1.value }
        let total = sorted.reduce(0.0) { $0 + $1.value }
        return panel("Penalty waterfall", "DIS points lost to each pillar, pre-cap") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(sorted.enumerated()), id: \.offset) { _, item in
                    let key = item.key
                    let pts = item.value
                    Button {
                        rawDetail = RawDetailSheet(title: "\(key.capitalized) costs \(String(format: "%.1f", pts)) points", rows: rawRowsForPillar(key, s.raw))
                    } label: {
                        HStack(spacing: 8) {
                            Text("\(key.capitalized) costs you")
                                .font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                                .frame(width: 138, alignment: .leading)
                            Text(String(format: "%.1f", pts))
                                .font(DoveFont.heading(17, .bold)).foregroundStyle(pts >= 5 ? DoveColors.amber : DoveColors.accent)
                                .frame(width: 48, alignment: .leading)
                            Text("points")
                                .font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(DoveColors.line).frame(height: 6)
                                    Rectangle().fill(pts >= 5 ? DoveColors.amber : DoveColors.accent).frame(width: max(1, geo.size.width * min(1, pts / 30)), height: 6)
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Divider().overlay(DoveColors.line)
                HStack {
                    Text("Total pillar drag").font(DoveFont.body(11)).foregroundStyle(DoveColors.faint)
                    Spacer()
                    Text(String(format: "%.1f points", total)).font(DoveFont.mono(11, .semibold)).foregroundStyle(DoveColors.text)
                }
                Text("Interactions factor × \(String(format: "%.4f", r.interaction_factor)) · caps −\(String(format: "%.1f", r.cap_penalty_points)) pts · uncertainty −\(String(format: "%.1f", 2.5 * (1 - r.confidence))) pts")
                    .font(DoveFont.mono(9.5)).foregroundStyle(DoveColors.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func capsAndFlagsPanel(_ s: DISSessionRecord, _ r: DISResult) -> some View {
        panel("Caps and flags", "evidence-weighted caps · stamped findings") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("CAP PENALTY").font(DoveFont.mono(9, .bold)).tracking(0.8).foregroundStyle(DoveColors.faint)
                    Text(String(format: "−%.1f points", r.cap_penalty_points)).font(DoveFont.mono(11, .semibold)).foregroundStyle(r.cap_penalty_points > 0.05 ? DoveColors.amber : DoveColors.sub)
                }
                if r.applied_caps.isEmpty {
                    Text("No hard caps active. Score is driven by pillars, interactions and uncertainty.")
                        .font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                } else {
                    ForEach(r.applied_caps, id: \.label) { cap in
                        HStack(spacing: 8) {
                            Text(cap.label).font(DoveFont.body(11.5, .medium)).foregroundStyle(DoveColors.text)
                            Spacer()
                            Text("ceiling \(String(format: "%.1f", cap.cap))").font(DoveFont.mono(10.5, .semibold)).foregroundStyle(DoveColors.amber)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            rawDetail = RawDetailSheet(title: "Cap · \(cap.label)", rows: rawRowsForCap(cap.label, s.raw))
                        }
                    }
                }
                Divider().overlay(DoveColors.line)
                HStack(spacing: 6) {
                    Text("FLAGS").font(DoveFont.mono(9, .bold)).tracking(0.8).foregroundStyle(DoveColors.faint)
                    Spacer()
                }
                if r.flags.isEmpty {
                    Text("No flags raised.").font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                } else {
                    FlowWrap(spacing: 6) {
                        ForEach(r.flags, id: \.self) { flag in
                            Button {
                                if let ev = s.evidence.first(where: { $0.flag.contains(flag) || flag.contains($0.flag) }) {
                                    screen = .evidence
                                    _ = ev
                                } else {
                                    screen = .evidence
                                }
                            } label: {
                                stamp(flag, tint: flag == "LOCAL BOTTLENECK" ? DoveColors.accent : DoveColors.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if s.localBottleneck {
                    Divider().overlay(DoveColors.line)
                    Text("LOCAL BOTTLENECK")
                        .font(DoveFont.mono(9, .bold)).tracking(0.8).foregroundStyle(DoveColors.accent)
                    Text(s.bottleneckNote.isEmpty ? "The local link is the bottleneck. This run is flagged and excluded from provider records so the provider is not blamed." : s.bottleneckNote)
                        .font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Local bottleneck is kept separate from provider blame. It is not counted as censorship or dishonesty.")
                        .font(DoveFont.body(10.5)).foregroundStyle(DoveColors.faint)
                }
            }
        }
    }

    private func contextPanel(_ s: DISSessionRecord, _ r: DISResult) -> some View {
        panel("Run context", "access type · provider · time") {
            VStack(alignment: .leading, spacing: 7) {
                contextRow("Algorithm", "\(s.algorithmVersion) (stored with this record)")
                contextRow("Access type", s.accessType)
                contextRow("Provider", "\(s.providerName)\(s.providerASN.isEmpty ? "" : " · \(s.providerASN)")")
                contextRow("Coarse region", s.region)
                contextRow("Time", s.timestamp.formatted(date: .abbreviated, time: .shortened))
                contextRow("Run type", s.isLightweight ? "Lightweight scheduled run" : "Full run")
                contextRow("Duration", String(format: "%.0f s", s.durationSeconds))
                contextRow("Data used", String(format: "%.1f MB", s.dataUsedMB))
                contextRow("Battery", batteryText(s))
                contextRow("Partial modules", s.partialModules.isEmpty ? "none" : "\(s.partialModules.count)")
                if !s.partialModules.isEmpty {
                    Text(s.partialModules.joined(separator: " · "))
                        .font(DoveFont.mono(9.5)).foregroundStyle(DoveColors.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !s.notes.isEmpty {
                    Divider().overlay(DoveColors.line)
                    ForEach(s.notes, id: \.self) { note in
                        Text("• \(note)").font(DoveFont.body(11)).foregroundStyle(DoveColors.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func batteryText(_ s: DISSessionRecord) -> String {
        if let a = s.batteryStart, let b = s.batteryEnd { return "\(Int(a))% → \(Int(b))%" }
        return "not available"
    }

    private func contextRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k.uppercased()).font(DoveFont.mono(9, .bold)).tracking(0.6).foregroundStyle(DoveColors.faint).frame(width: 112, alignment: .leading)
            Text(v).font(DoveFont.body(11.5)).foregroundStyle(DoveColors.text)
            Spacer(minLength: 0)
        }
    }

    private var privacyPanel: some View {
        panel("Privacy", "on-device by default") {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(DISPrivacy.manifest, id: \.self) { line in
                    HStack(alignment: .top, spacing: 6) {
                        Text("—").font(DoveFont.mono(10)).foregroundStyle(DoveColors.accent)
                        Text(line).font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: EVIDENCE SCREEN

    private var evidenceScreen: some View {
        Group {
            if let s = session {
                VStack(alignment: .leading, spacing: 14) {
                    panel("Flag evidence", "what was probed, what answered, when, how many confirmations", accent: DoveColors.amber) {
                        if s.evidence.isEmpty {
                            Text("No findings raised in this run, so there is no flag evidence to show.")
                                .font(DoveFont.body(12)).foregroundStyle(DoveColors.sub)
                        } else {
                            VStack(spacing: 8) {
                                ForEach(s.evidence) { item in
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            stamp(item.flag, tint: item.flag == "LOCAL BOTTLENECK" ? DoveColors.accent : DoveColors.amber)
                                            Text(item.module.uppercased()).font(DoveFont.mono(9, .bold)).tracking(0.8).foregroundStyle(DoveColors.faint)
                                            Spacer()
                                            Text("\(item.confirmations) confirmed / \(item.attempts) attempts")
                                                .font(DoveFont.mono(10, .semibold)).foregroundStyle(DoveColors.text)
                                        }
                                        evidenceLine("Probed", item.probed)
                                        evidenceLine("Answered", item.answered)
                                        evidenceLine("Methods", item.methods)
                                        evidenceLine("When", item.when.formatted(date: .abbreviated, time: .standard))
                                    }
                                    .padding(10)
                                    .background(DoveColors.panelHi)
                                    .overlay(Rectangle().stroke(DoveColors.line, lineWidth: 1))
                                }
                            }
                        }
                    }
                    panel("Module status", "how complete this run is") {
                        VStack(spacing: 6) {
                            ForEach(s.modules) { m in
                                HStack(alignment: .top, spacing: 8) {
                                    stamp(m.status.uppercased(), tint: m.status == "complete" ? DoveColors.accent : (m.status == "partial" ? DoveColors.amber : DoveColors.faint))
                                        .frame(width: 74, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(m.name).font(DoveFont.heading(11.5, .semibold)).foregroundStyle(DoveColors.text)
                                        Text(m.note).font(DoveFont.body(11)).foregroundStyle(DoveColors.sub)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer()
                                    Text("\(m.probes) probes").font(DoveFont.mono(9.5)).foregroundStyle(DoveColors.faint)
                                }
                                Divider().overlay(DoveColors.line)
                            }
                        }
                    }
                }
            } else {
                emptyState("No evidence yet.", "Run a DIS test to collect per-flag evidence.")
            }
        }
    }

    private func evidenceLine(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(k.uppercased()).font(DoveFont.mono(8.5, .bold)).tracking(0.6).foregroundStyle(DoveColors.faint).frame(width: 64, alignment: .leading)
            Text(v).font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: SUB-INDICES SCREEN

    private var subindicesScreen: some View {
        Group {
            if let s = session {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(DISExplanations.pillarSubindices, id: \.0) { pillar, names in
                        panel("\(pillar) sub-indices", "\(names.count) of 27", accent: doveBandColor((s.result.pillars[pillar] ?? 0) * 100)) {
                            VStack(spacing: 6) {
                                ForEach(names, id: \.self) { name in
                                    let value = s.result.subindices[name] ?? 0
                                    let info = DISExplanations.all[name]
                                    Button {
                                        rawDetail = RawDetailSheet(title: "\(info?.title ?? name) · \(String(format: "%.3f", value))", rows: rawRowsForSubindex(name, s.raw))
                                    } label: {
                                        HStack(alignment: .top, spacing: 10) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(info?.title ?? name).font(DoveFont.heading(12, .semibold)).foregroundStyle(DoveColors.text)
                                                Text(info?.meaning ?? "").font(DoveFont.body(11)).foregroundStyle(DoveColors.sub)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            Spacer()
                                            Text(String(format: "%.3f", value))
                                                .font(DoveFont.mono(12.5, .semibold)).foregroundStyle(value < 0.4 ? DoveColors.amber : DoveColors.text)
                                            GeometryReader { geo in
                                                ZStack(alignment: .leading) {
                                                    Rectangle().fill(DoveColors.line).frame(height: 6)
                                                    Rectangle().fill(value < 0.4 ? DoveColors.amber : DoveColors.accent).frame(width: max(1, geo.size.width * value), height: 6)
                                                }
                                            }
                                            .frame(width: 90, height: 6)
                                            Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(DoveColors.faint)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.vertical, 4)
                                    if name != names.last { Divider().overlay(DoveColors.line) }
                                }
                            }
                        }
                    }
                }
            } else {
                emptyState("No sub-index values yet.", "Run a DIS test to compute the 27 sub-indices grouped by pillar.")
            }
        }
    }

    // MARK: CENSORSHIP SCREEN

    private var censorshipScreen: some View {
        Group {
            if let s = session {
                VStack(alignment: .leading, spacing: 14) {
                    if s.targets.isEmpty {
                        panel("Censorship probes", "not run", accent: DoveColors.amber) {
                            Text("The censorship probe pack was not opted in for this run. Raw fields keep neutral reference values and confidence is reduced. Turn on the probe pack in Probe settings, then press Run full test.")
                                .font(DoveFont.body(12)).foregroundStyle(DoveColors.sub)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        let cats = Array(Set(s.targets.map { $0.category })).sorted()
                        let nonControl = s.targets.filter { !$0.isControl }
                        panel("Censorship by category", "\(nonControl.count) targets · \(s.targets.count - nonControl.count) controls") {
                            HStack(spacing: 14) {
                                metric("Weighted blocked", String(format: "%.1f%%", s.raw.core_blocked_fraction * 100), s.raw.core_blocked_fraction > 0.3 ? DoveColors.red : DoveColors.accent)
                                metric("Worst category", String(format: "%.1f%%", s.raw.worst_category_blocked_fraction * 100), s.raw.worst_category_blocked_fraction > 0.5 ? DoveColors.red : DoveColors.accent)
                                metric("Controls failed", String(format: "%.1f%%", s.raw.control_failure_fraction * 100), DoveColors.accent)
                                metric("SNI reset rate", String(format: "%.1f%%", s.raw.sni_rst_rate * 100), DoveColors.accent)
                                metric("Block pages", String(format: "%.1f%%", s.raw.blockpage_rate * 100), DoveColors.accent)
                            }
                        }
                        ForEach(cats, id: \.self) { cat in
                            let list = s.targets.filter { $0.category == cat }
                            let blocked = list.filter { $0.classification.isBlocked }.count
                            panel(cat.replacingOccurrences(of: "_", with: " "), "\(blocked)/\(list.count) blocked", accent: blocked > 0 ? DoveColors.amber : DoveColors.accent) {
                                VStack(spacing: 5) {
                                    ForEach(list) { t in
                                        HStack(alignment: .top, spacing: 8) {
                                            Text(t.host).font(DoveFont.mono(11, .medium)).foregroundStyle(DoveColors.text).frame(width: 170, alignment: .leading)
                                            stamp(t.classification.rawValue, tint: classificationColor(t.classification))
                                            Text(t.detail).font(DoveFont.body(11)).foregroundStyle(DoveColors.sub)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Spacer(minLength: 0)
                                            Text("\(t.confirmations)/\(t.attempts)").font(DoveFont.mono(9.5)).foregroundStyle(DoveColors.faint)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            } else {
                emptyState("No censorship results yet.", "Run a DIS test with the probe pack switched on to see per-target classifications.")
            }
        }
    }

    private func classificationColor(_ c: DISTargetClassification) -> Color {
        switch c {
        case .ok: return DoveColors.accent
        case .inconclusive: return DoveColors.faint
        case .throttled: return DoveColors.amber
        default: return DoveColors.red
        }
    }

    // MARK: DNS SCREEN

    private var dnsScreen: some View {
        Group {
            if let s = session {
                VStack(alignment: .leading, spacing: 14) {
                    panel("DNS integrity", "system resolver versus encrypted reference") {
                        HStack(spacing: 14) {
                            metric("Success", String(format: "%.1f%%", s.raw.dns_success_rate * 100), DoveColors.accent)
                            metric("RTT p50 / p95", String(format: "%.0f / %.0f ms", s.raw.dns_rtt_p50_ms, s.raw.dns_rtt_p95_ms), DoveColors.accent)
                            metric("Consistency", String(format: "%.1f%%", s.raw.dns_resolver_consistency * 100), DoveColors.accent)
                            metric("DoH / DoT", String(format: "%.0f%% / %.0f%%", s.raw.doh_success_rate * 100, s.raw.dot_success_rate * 100), DoveColors.accent)
                            metric("Poisoned", String(format: "%.1f%%", s.raw.dns_poisoned_fraction * 100), s.raw.dns_poisoned_fraction > 0.02 ? DoveColors.red : DoveColors.accent)
                            metric("NXDOMAIN lies", String(format: "%.1f%%", s.raw.dns_nxdomain_lie_fraction * 100), s.raw.dns_nxdomain_lie_fraction > 0.02 ? DoveColors.red : DoveColors.accent)
                            metric("Hijacked", String(format: "%.1f%%", s.raw.dns_hijack_fraction * 100), s.raw.dns_hijack_fraction > 0.02 ? DoveColors.red : DoveColors.accent)
                        }
                    }
                    panel("Answers: resolver vs reference", "\(s.dnsComparisons.count) domains compared") {
                        if s.dnsComparisons.isEmpty {
                            Text("No DNS comparison data in this session.").font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                        } else {
                            VStack(spacing: 5) {
                                HStack {
                                    Text("DOMAIN").font(DoveFont.mono(8.5, .bold)).foregroundStyle(DoveColors.faint).frame(width: 150, alignment: .leading)
                                    Text("SYSTEM RESOLVER").font(DoveFont.mono(8.5, .bold)).foregroundStyle(DoveColors.faint).frame(maxWidth: .infinity, alignment: .leading)
                                    Text("ENCRYPTED REFERENCE").font(DoveFont.mono(8.5, .bold)).foregroundStyle(DoveColors.faint).frame(maxWidth: .infinity, alignment: .leading)
                                    Text("VERDICT").font(DoveFont.mono(8.5, .bold)).foregroundStyle(DoveColors.faint).frame(width: 100, alignment: .leading)
                                }
                                Divider().overlay(DoveColors.line)
                                ForEach(s.dnsComparisons) { c in
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(alignment: .top) {
                                            Text(c.domain).font(DoveFont.mono(10.5, .medium)).foregroundStyle(DoveColors.text).frame(width: 150, alignment: .leading)
                                            Text(c.systemAnswers.isEmpty ? "—" : c.systemAnswers.prefix(2).joined(separator: ", ")).font(DoveFont.mono(10)).foregroundStyle(DoveColors.sub).frame(maxWidth: .infinity, alignment: .leading)
                                            Text(c.referenceAnswers.isEmpty ? "—" : c.referenceAnswers.prefix(2).joined(separator: ", ")).font(DoveFont.mono(10)).foregroundStyle(DoveColors.sub).frame(maxWidth: .infinity, alignment: .leading)
                                            Text(c.verdict).font(DoveFont.mono(9.5, .bold)).foregroundStyle(c.verdict == "OK" ? DoveColors.accent : ((c.verdict == "INCONCLUSIVE" || c.verdict == "DIFFERENT (GEO-DNS)" || c.verdict == "NO ANSWER") ? DoveColors.faint : DoveColors.red)).frame(width: 140, alignment: .leading)
                                        }
                                        if c.verdict != "OK" {
                                            Text(c.detail).font(DoveFont.body(10.5)).foregroundStyle(DoveColors.faint)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    Divider().overlay(DoveColors.line)
                                }
                            }
                        }
                    }
                }
            } else {
                emptyState("No DNS results yet.", "Run a DIS test to compare resolver answers with encrypted-DNS reference answers.")
            }
        }
    }

    // MARK: GAMING SCREEN

    private var gamingScreen: some View {
        Group {
            if let s = session {
                let raw = s.raw
                VStack(alignment: .leading, spacing: 14) {
                    panel("Gaming / realtime", "UDP echo stream at 20 packets per second") {
                        HStack(spacing: 14) {
                            metric("RTT p50", String(format: "%.1f ms", raw.game_rtt_p50_ms), DoveColors.accent)
                            metric("RTT p95", String(format: "%.1f ms", raw.game_rtt_p95_ms), DoveColors.accent)
                            metric("Jitter", String(format: "%.2f ms", raw.game_jitter_ms), raw.game_jitter_ms > 10 ? DoveColors.amber : DoveColors.accent)
                            metric("Loss", String(format: "%.2f%%", raw.game_loss_percent), raw.game_loss_percent > 1 ? DoveColors.red : DoveColors.accent)
                            metric("Burst loss P(loss | prev)", String(format: "%.2f", raw.game_burst_conditional), DoveColors.accent)
                        }
                    }
                    panel("NAT type", "STUN detection") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(raw.nat_type.uppercased()).font(DoveFont.heading(20, .bold)).foregroundStyle(raw.nat_type == "open" ? DoveColors.accent : DoveColors.amber)
                            Text(natDescription(raw.nat_type)).font(DoveFont.body(12.5)).foregroundStyle(DoveColors.text)
                            Text("Inbound port success: \(String(format: "%.2f", raw.inbound_port_success_rate)) (neutral fallback if UPnP/NAT-PMP discovery is unavailable on this Mac).")
                                .font(DoveFont.body(11)).foregroundStyle(DoveColors.faint)
                            Text("Max loss burst: \(String(format: "%.0f", raw.max_burst_length)) packets · UDP loss: \(String(format: "%.3f", raw.udp_loss_percent))% · reordering: \(String(format: "%.2f", raw.reordering_percent))%")
                                .font(DoveFont.mono(10)).foregroundStyle(DoveColors.sub)
                        }
                    }
                    panel("Gaming sub-indices", "4 of 27") {
                        VStack(spacing: 6) {
                            ForEach(DISExplanations.pillarSubindices.first(where: { $0.0 == "gaming" })?.1 ?? [], id: \.self) { name in
                                let value = s.result.subindices[name] ?? 0
                                Button {
                                    rawDetail = RawDetailSheet(title: "\(DISExplanations.all[name]?.title ?? name) · \(String(format: "%.3f", value))", rows: rawRowsForSubindex(name, raw))
                                } label: {
                                    HStack {
                                        Text(DISExplanations.all[name]?.title ?? name).font(DoveFont.heading(11.5, .semibold)).foregroundStyle(DoveColors.text)
                                        Text(DISExplanations.all[name]?.meaning ?? "").font(DoveFont.body(10.5)).foregroundStyle(DoveColors.sub).lineLimit(1)
                                        Spacer()
                                        Text(String(format: "%.3f", value)).font(DoveFont.mono(12, .semibold)).foregroundStyle(DoveColors.text)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            } else {
                emptyState("No gaming results yet.", "Run a DIS test to measure realtime RTT, jitter, loss bursts and NAT type.")
            }
        }
    }

    private func natDescription(_ type: String) -> String {
        switch type {
        case "open": return "Open — your device can accept incoming connections directly."
        case "moderate": return "Moderate — some incoming connections work; NAT is in between."
        case "strict": return "Strict — most incoming connections are blocked by NAT."
        case "cgnat": return "CGNAT — your provider shares one public IP with many users. Port forwarding is not possible."
        case "blocked": return "Blocked — UDP appears blocked; realtime games may fail."
        default: return type
        }
    }

    // MARK: HONESTY SCREEN

    private var honestyScreen: some View {
        Group {
            if let s = session {
                let raw = s.raw
                let advRatio = raw.advertised_dl_mbps > 0 ? raw.dl_domestic_p10_mbps / raw.advertised_dl_mbps : 0
                let intlRatio = raw.advertised_dl_mbps > 0 ? raw.dl_intl_median_mbps / raw.advertised_dl_mbps : 0
                let stRatio = raw.neutral_dl_mbps > 0 ? raw.speedtest_dl_mbps / raw.neutral_dl_mbps : 0
                let noDomestic = s.partialModules.contains { $0.hasPrefix("Domestic throughput") }
                VStack(alignment: .leading, spacing: 14) {
                    panel("Advertised versus delivered", "your plan versus real sustained speed", accent: DoveColors.amber) {
                        VStack(alignment: .leading, spacing: 8) {
                            honestyRow("Advertised download", String(format: "%.0f Mbps", raw.advertised_dl_mbps), "Plan value stored with this run")
                            honestyRow("Domestic sustained p10", noDomestic ? "not measured" : String(format: "%.1f Mbps", raw.dl_domestic_p10_mbps), noDomestic ? "Reference value kept (no domestic test URL set)" : String(format: "%.0f%% of plan", advRatio * 100))
                            honestyRow("International median", String(format: "%.1f Mbps", raw.dl_intl_median_mbps), String(format: "%.0f%% of plan", intlRatio * 100))
                            honestyRow("Advertised upload", String(format: "%.0f Mbps", raw.advertised_ul_mbps), "Plan value stored with this run")
                            honestyRow("Upload sustained p10", String(format: "%.1f Mbps", raw.ul_intl_p10_mbps), String(format: "%.0f%% of plan", raw.advertised_ul_mbps > 0 ? raw.ul_intl_p10_mbps / raw.advertised_ul_mbps * 100 : 0))
                            Divider().overlay(DoveColors.line)
                            honestyRow("Recognised speed-test endpoint", String(format: "%.1f Mbps", raw.speedtest_dl_mbps), "Cloudflare speed endpoint")
                            honestyRow("Neutral endpoints", String(format: "%.1f Mbps", raw.neutral_dl_mbps), "Same machine, same moment")
                            honestyRow("Speed-test / neutral contrast", String(format: "%.2f ×", stRatio), stRatio > 1.8 ? "Speed-test prioritisation (FAKE SPEED)" : "No large inflation")
                            Divider().overlay(DoveColors.line)
                            honestyRow("Domestic vs international", noDomestic ? String(format: "not measured vs %.0f%% of plan", intlRatio * 100) : String(format: "%.0f%% vs %.0f%% of plan", advRatio * 100, intlRatio * 100), "The gap is discrimination or censorship, scored in Freedom")
                            honestyRow("Worst category vs neutral", String(format: "%.2f ×", raw.worst_category_speed_ratio), "Second neutral CDN compared with main neutral endpoint")
                        }
                    }
                    panel("Honesty sub-indices", "4 of 27") {
                        VStack(spacing: 6) {
                            ForEach(DISExplanations.pillarSubindices.first(where: { $0.0 == "honesty" })?.1 ?? [], id: \.self) { name in
                                let value = s.result.subindices[name] ?? 0
                                Button {
                                    rawDetail = RawDetailSheet(title: "\(DISExplanations.all[name]?.title ?? name) · \(String(format: "%.3f", value))", rows: rawRowsForSubindex(name, raw))
                                } label: {
                                    HStack {
                                        Text(DISExplanations.all[name]?.title ?? name).font(DoveFont.heading(11.5, .semibold)).foregroundStyle(DoveColors.text)
                                        Text(DISExplanations.all[name]?.meaning ?? "").font(DoveFont.body(10.5)).foregroundStyle(DoveColors.sub).lineLimit(1)
                                        Spacer()
                                        Text(String(format: "%.3f", value)).font(DoveFont.mono(12, .semibold)).foregroundStyle(value < 0.4 ? DoveColors.amber : DoveColors.text)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            } else {
                emptyState("No honesty results yet.", "Run a DIS test to compare advertised speeds with what is delivered.")
            }
        }
    }

    private func honestyRow(_ k: String, _ v: String, _ note: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(k).font(DoveFont.body(12, .medium)).foregroundStyle(DoveColors.text).frame(width: 250, alignment: .leading)
            Text(v).font(DoveFont.mono(12, .semibold)).foregroundStyle(DoveColors.text).frame(width: 160, alignment: .leading)
            Text(note).font(DoveFont.body(11)).foregroundStyle(DoveColors.faint)
            Spacer(minLength: 0)
        }
    }

    // MARK: HISTORY SCREEN

    private var historyScreen: some View {
        let list = dis.history
        return VStack(alignment: .leading, spacing: 14) {
            panel("Session history", "DIS over time · \(dis.selectedVersionFilter)", accent: DoveColors.accent) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text("ALGORITHM VERSION").font(DoveFont.mono(9, .bold)).tracking(0.8).foregroundStyle(DoveColors.faint)
                        Picker("", selection: $dis.selectedVersionFilter) {
                            ForEach(dis.availableVersions.isEmpty ? [DISVersion.algorithmVersion] : dis.availableVersions, id: \.self) { v in
                                Text(v).tag(v)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                        Text("Historical scores are never recomputed under another version.").font(DoveFont.body(10.5)).foregroundStyle(DoveColors.faint)
                        Spacer()
                    }
                    if list.isEmpty {
                        Text("No sessions stored yet.").font(DoveFont.body(12)).foregroundStyle(DoveColors.sub)
                    } else {
                        Chart(list) { s in
                            let color = doveBandColor(s.result.score)
                            PointMark(x: .value("Time", s.timestamp), y: .value("DIS", s.result.score))
                                .foregroundStyle(color)
                                .symbolSize(s.isLightweight ? 14 : 34)
                            LineMark(x: .value("Time", s.timestamp), y: .value("DIS", s.result.score))
                                .foregroundStyle(DoveColors.accent.opacity(0.5))
                                .lineStyle(StrokeStyle(lineWidth: 1))
                        }
                        .chartYScale(domain: 0...100)
                        .chartYAxis { AxisMarks(position: .leading) { AxisGridLine().foregroundStyle(DoveColors.line); AxisValueLabel().foregroundStyle(DoveColors.faint) } }
                        .chartXAxis { AxisMarks { AxisGridLine().foregroundStyle(DoveColors.line); AxisValueLabel().foregroundStyle(DoveColors.faint) } }
                        .frame(height: 230)
                        Text("Collapses below 10 are blackout or whitelist days. Small points are lightweight scheduled runs.")
                            .font(DoveFont.body(10.5)).foregroundStyle(DoveColors.faint)
                    }
                }
            }
            panel("Sessions", "newest first · tap to load") {
                if list.isEmpty {
                    Text("Nothing stored.").font(DoveFont.body(12)).foregroundStyle(DoveColors.sub)
                } else {
                    VStack(spacing: 4) {
                        ForEach(list.reversed()) { s in
                            HStack(spacing: 10) {
                                Rectangle().fill(doveBandColor(s.result.score)).frame(width: 4, height: 26)
                                Text(String(format: "%.2f", s.result.score)).font(DoveFont.heading(14, .bold)).foregroundStyle(doveBandColor(s.result.score)).frame(width: 56, alignment: .leading)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(s.timestamp.formatted(date: .abbreviated, time: .shortened)).font(DoveFont.body(11.5, .medium)).foregroundStyle(DoveColors.text)
                                    Text("\(s.algorithmVersion) · \(s.isLightweight ? "lightweight" : "full") · \(s.localBottleneck ? "LOCAL BOTTLENECK" : "provider") · \(s.providerName)").font(DoveFont.mono(9.5)).foregroundStyle(DoveColors.faint)
                                }
                                Spacer()
                                Text(s.result.verdict).font(DoveFont.body(11)).foregroundStyle(DoveColors.sub)
                                Button {
                                    dis.selectSession(s.id)
                                    screen = .score
                                } label: {
                                    Text("OPEN").font(DoveFont.mono(9, .bold)).foregroundStyle(DoveColors.accent)
                                }
                                .buttonStyle(.plain)
                                Button {
                                    dis.deleteSession(s.id)
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(DoveColors.faint)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 3)
                            Divider().overlay(DoveColors.line)
                        }
                    }
                }
            }
        }
    }

    // MARK: PROVIDER SCREEN

    private var providerScreen: some View {
        let records = dis.activeProviders
        return VStack(alignment: .leading, spacing: 14) {
            panel("Provider truth · 30 days", "always split by access type and region · local-bottleneck runs excluded", accent: DoveColors.amber) {
                if records.isEmpty {
                    Text("No provider records yet. Provider DIS needs stored sessions with a clean local link, and it never mixes wired and mobile or different regions into one number.")
                        .font(DoveFont.body(12)).foregroundStyle(DoveColors.sub)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 10) {
                        ForEach(records) { rec in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .center, spacing: 10) {
                                    Text(String(format: "%.1f", rec.providerDis)).font(DoveFont.display(38, .bold)).foregroundStyle(rec.localBottleneckOnly ? DoveColors.sub : doveBandColor(rec.providerDis))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(rec.providerName)\(rec.providerASN.isEmpty ? "" : " · \(rec.providerASN)")").font(DoveFont.heading(14, .bold)).foregroundStyle(DoveColors.text)
                                        Text(rec.localBottleneckOnly
                                             ? "\(rec.accessType.uppercased()) · \(rec.region.uppercased()) · \(rec.windowDays)-day window · \(rec.sessionCount) sessions · ALL flagged LOCAL BOTTLENECK — reference only, excluded from provider blame and from uploads"
                                             : "\(rec.accessType.uppercased()) · \(rec.region.uppercased()) · \(rec.windowDays)-day window · \(rec.sessionCount) sessions\(rec.excludedLocalBottleneck > 0 ? " · \(rec.excludedLocalBottleneck) local-bottleneck runs excluded" : "")")
                                            .font(DoveFont.mono(9.5)).foregroundStyle(DoveColors.faint)
                                    }
                                    Spacer()
                                    stamp(rec.localBottleneckOnly ? "LOCAL LINK — REFERENCE ONLY" : disVerdict(rec.providerDis).uppercased(), tint: rec.localBottleneckOnly ? DoveColors.amber : doveBandColor(rec.providerDis))
                                }
                                HStack(spacing: 14) {
                                    metric("Median session", String(format: "%.1f", rec.medianSessionDIS), DoveColors.accent)
                                    metric("p20", String(format: "%.1f", rec.p20), DoveColors.accent)
                                    metric("Worst-20% average", String(format: "%.1f", rec.expectedShortfall20), rec.expectedShortfall20 < 10 ? DoveColors.red : DoveColors.accent)
                                    metric("Peak-hour median", String(format: "%.1f", rec.peakHourMedian), DoveColors.accent)
                                    metric("Trend", String(format: "%+.1f pts", rec.trend), rec.trend < -2 ? DoveColors.amber : DoveColors.accent)
                                    metric("Evidence", String(format: "%.0f%%", rec.evidence * 100), DoveColors.accent)
                                    metric("Shutdown-day share", String(format: "%.0f%%", rec.shutdownDayShare * 100), rec.shutdownDayShare > 0 ? DoveColors.red : DoveColors.accent)
                                }
                                if rec.shutdownDayShare > 0 {
                                    Text("\(Int(rec.shutdownDayShare * 100))% of days scored below 10 (blackout / whitelist). The 30-day provider score weights the worst fifth, so shutdown days pull it down hard.")
                                        .font(DoveFont.body(11)).foregroundStyle(DoveColors.sub)
                                }
                            }
                            .padding(12)
                            .background(DoveColors.panelHi)
                            .overlay(Rectangle().stroke(DoveColors.line, lineWidth: 1))
                        }
                    }
                }
            }
            panel("Why the period score is lower than the median day", "expected shortfall and evidence shrinkage") {
                Text("Provider DIS is not an average. It blends the median session (40%), p20 (25%), the worst-20% average (20%) and the peak-hour median (15%), then applies evidence shrinkage toward scepticism and a small trend term. One month with 22 normal days near 22.89 and 8 blackout days near 3.91 scores about 9.4 — far below its median day.")
                    .font(DoveFont.body(12)).foregroundStyle(DoveColors.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: DEBUG SCREEN

    private var debugScreen: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let s = session {
                panel("Raw vector", "complete DISRaw behind the current score", accent: DoveColors.amber) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], alignment: .leading, spacing: 3) {
                        ForEach(DISExplanations.allRawLabels, id: \.1) { group, key, fn in
                            HStack(spacing: 6) {
                                Text(key).font(DoveFont.mono(9.5)).foregroundStyle(DoveColors.faint).lineLimit(1)
                                Spacer(minLength: 2)
                                Text(fn(s.raw)).font(DoveFont.mono(10, .semibold)).foregroundStyle(DoveColors.text)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { rawDetail = RawDetailSheet(title: key, rows: [("Value", fn(s.raw)), ("Group", group)]) }
                        }
                    }
                }
                panel("Classifications", "\(s.targets.count) targets") {
                    if s.targets.isEmpty {
                        Text("No targets probed (pack opt-in was off).").font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                    } else {
                        VStack(spacing: 3) {
                            ForEach(s.targets) { t in
                                HStack(spacing: 8) {
                                    Text(t.category).font(DoveFont.mono(9)).foregroundStyle(DoveColors.faint).frame(width: 110, alignment: .leading)
                                    Text(t.host).font(DoveFont.mono(10)).foregroundStyle(DoveColors.text).frame(width: 150, alignment: .leading)
                                    Text(t.classification.rawValue).font(DoveFont.mono(9.5, .bold)).foregroundStyle(classificationColor(t.classification)).frame(width: 110, alignment: .leading)
                                    Text(t.detail).font(DoveFont.body(10.5)).foregroundStyle(DoveColors.sub).lineLimit(1)
                                    Spacer(minLength: 0)
                                    Text("\(t.confirmations)/\(t.attempts)").font(DoveFont.mono(9)).foregroundStyle(DoveColors.faint)
                                }
                            }
                        }
                    }
                }
                panel("Partial modules and evidence counts", "what this run could not measure") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 14) {
                            metric("Censorship probes", String(format: "%.0f", s.raw.n_censorship_probes), DoveColors.accent)
                            metric("DNS probes", String(format: "%.0f", s.raw.n_dns_probes), DoveColors.accent)
                            metric("Latency samples", String(format: "%.0f", s.raw.n_latency_samples), DoveColors.accent)
                            metric("Sessions (30 d)", String(format: "%.0f", s.raw.n_sessions), DoveColors.accent)
                            metric("Endpoint diversity", String(format: "%.2f", s.raw.endpoint_diversity), DoveColors.accent)
                            metric("Inconclusive", String(format: "%.0f%%", s.raw.inconclusive_fraction * 100), s.raw.inconclusive_fraction > 0.1 ? DoveColors.amber : DoveColors.accent)
                        }
                        if s.partialModules.isEmpty {
                            Text("No partial modules in this run.").font(DoveFont.body(11.5)).foregroundStyle(DoveColors.sub)
                        } else {
                            ForEach(s.partialModules, id: \.self) { m in
                                Text("PARTIAL · \(m)").font(DoveFont.mono(10)).foregroundStyle(DoveColors.amber)
                            }
                        }
                    }
                }
            } else {
                emptyState("No debug data yet.", "Run a DIS test to inspect the raw vector, classifications, partial modules and evidence counts.")
            }
            panel("Probe log", "live phases") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(dis.phaseLog.enumerated()), id: \.offset) { _, line in
                            Text(line).font(DoveFont.mono(9.5)).foregroundStyle(DoveColors.sub)
                        }
                    }
                }
                .frame(maxHeight: 160)
            }
        }
    }

    // MARK: Shared metric cell

    private func metric(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(DoveFont.mono(8.5, .bold)).tracking(0.6).foregroundStyle(DoveColors.faint)
            Text(value).font(DoveFont.mono(12.5, .semibold)).foregroundStyle(color)
        }
    }

    // MARK: Raw detail sheets

    private func rawDetailSheet(_ detail: RawDetailSheet) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(detail.title.uppercased()).font(DoveFont.heading(14, .bold)).tracking(1.0).foregroundStyle(DoveColors.text)
                Spacer()
                Button("CLOSE") { rawDetail = nil }
                    .font(DoveFont.mono(10, .bold)).foregroundStyle(DoveColors.accent)
                    .buttonStyle(.plain)
            }
            Divider().overlay(DoveColors.line)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(detail.rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .top, spacing: 10) {
                            Text(row.0).font(DoveFont.mono(10.5)).foregroundStyle(DoveColors.sub).frame(width: 250, alignment: .leading)
                            Text(row.1).font(DoveFont.mono(11, .semibold)).foregroundStyle(DoveColors.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        Divider().overlay(DoveColors.line)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 620, height: 440, alignment: .topLeading)
        .background(DoveColors.bg)
    }

    private func allRawRows(_ r: DISRaw) -> [(String, String)] {
        DISExplanations.allRawLabels.map { "\($0.0) · \($0.1)" == "" ? ($0.1, $0.2(r)) : ("\($0.0) · \($0.1)", $0.2(r)) }
    }

    private func rawRows(for keys: [String], _ r: DISRaw) -> [(String, String)] {
        let map = Dictionary(uniqueKeysWithValues: DISExplanations.allRawLabels.map { ($0.1, $0.2) })
        return keys.map { key in
            if let fn = map[key] { return (key, fn(r)) }
            switch key {
            case "nat_type": return (key, r.nat_type)
            case "tls_mitm_confirmed": return (key, r.tls_mitm_confirmed ? "true" : "false")
            case "whitelist_mode": return (key, r.whitelist_mode ? "true" : "false")
            default: return (key, "—")
            }
        }
    }

    private func rawRowsForPillar(_ pillar: String, _ r: DISRaw) -> [(String, String)] {
        var keys: [String] = []
        for (p, members) in DISExplanations.pillarSubindices where p == pillar {
            for name in members {
                for (key, _) in DISExplanations.all[name]?.rawFields ?? [] where !keys.contains(key) { keys.append(key) }
            }
        }
        return rawRows(for: keys, r)
    }

    private func rawRowsForSubindex(_ name: String, _ r: DISRaw) -> [(String, String)] {
        let keys = (DISExplanations.all[name]?.rawFields ?? []).map { $0.0 }
        return rawRows(for: keys, r)
    }

    private func rawRowsForCap(_ label: String, _ r: DISRaw) -> [(String, String)] {
        let key: String
        switch label {
        case "Whitelist mode": key = "whitelist_mode"
        case "TLS interception confirmed": key = "tls_mitm_confirmed"
        case "DNS poisoning": key = "dns_poisoned_fraction"
        case "Core-service blocking": key = "core_blocked_fraction"
        case "VPN/protocol blocking": key = "wireguard_success"
        case "Packet loss": key = "udp_loss_percent"
        case "Connections fail constantly": key = "tcp_connect_success_rate"
        case "Speed-test prioritisation": key = "speedtest_dl_mbps"
        case "Extreme bufferbloat": key = "loaded_rtt_p95_ms"
        default: key = "core_blocked_fraction"
        }
        var rows = rawRows(for: [key], r)
        rows.append(("confidence (evidence weight)", String(format: "%.3f", disConfidence(r))))
        return rows
    }

    // MARK: Dove probe settings sheet

    private var doveSettingsSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("DOVE PROBE SETTINGS").font(DoveFont.heading(15, .bold)).tracking(1.2).foregroundStyle(DoveColors.text)
                    Spacer()
                    Button("CLOSE") { showSettings = false }.font(DoveFont.mono(10, .bold)).foregroundStyle(DoveColors.accent).buttonStyle(.plain)
                }
                Divider().overlay(DoveColors.line)
                Toggle(isOn: $dis.optInProbePacks) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Opt in to probe packs").font(DoveFont.heading(12, .semibold)).foregroundStyle(DoveColors.text)
                        Text("Sends probe traffic from this Mac to a fixed public list: DNS checks, TCP/TLS/HTTPS requests to 42 targets, QUIC and port probes. No browsing history is read. Off by default.")
                            .font(DoveFont.body(11)).foregroundStyle(DoveColors.sub).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                Toggle(isOn: $dis.optInScheduledRuns) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Opt in to hourly lightweight runs (24 h temporal profile)").font(DoveFont.heading(12, .semibold)).foregroundStyle(DoveColors.text)
                        Text("One small run per hour at most. Skipped in Low Power Mode and when battery is below 20% and not charging. Off by default.")
                            .font(DoveFont.body(11)).foregroundStyle(DoveColors.sub).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                HStack(spacing: 10) {
                    fieldLabel("PLAN DOWNLOAD (MBPS)")
                    TextField("100", value: $dis.advertisedDL, format: .number)
                        .textFieldStyle(.plain).font(DoveFont.mono(12)).foregroundStyle(DoveColors.text)
                        .padding(7).background(DoveColors.panelHi).overlay(Rectangle().stroke(DoveColors.line, lineWidth: 1))
                        .frame(width: 100)
                    fieldLabel("PLAN UPLOAD (MBPS)")
                    TextField("40", value: $dis.advertisedUL, format: .number)
                        .textFieldStyle(.plain).font(DoveFont.mono(12)).foregroundStyle(DoveColors.text)
                        .padding(7).background(DoveColors.panelHi).overlay(Rectangle().stroke(DoveColors.line, lineWidth: 1))
                        .frame(width: 100)
                }
                VStack(alignment: .leading, spacing: 4) {
                    fieldLabel("DOMESTIC TEST URL (OPTIONAL)")
                    TextField("https://your-provider-speedtest.example/file.bin", text: $dis.domesticTestURL)
                        .textFieldStyle(.plain).font(DoveFont.mono(11)).foregroundStyle(DoveColors.text)
                        .padding(7).background(DoveColors.panelHi).overlay(Rectangle().stroke(DoveColors.line, lineWidth: 1))
                    Text("Used for the domestic download measurement. If empty, that field keeps its neutral reference value and is marked partial.")
                        .font(DoveFont.body(10.5)).foregroundStyle(DoveColors.faint)
                }
                Divider().overlay(DoveColors.line)
                Toggle(isOn: $dis.optInAggregatedUpload) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Opt in to aggregated, coarse uploads").font(DoveFont.heading(12, .semibold)).foregroundStyle(DoveColors.text)
                        Text("Only the 30-day provider record (provider name, access type, city-level region, counts, scores) is sent, once per day, to the endpoint below. No sessions, no targets, no identifiers, no precise location. Off by default; the payload stays local without an endpoint.")
                            .font(DoveFont.body(11)).foregroundStyle(DoveColors.sub).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                VStack(alignment: .leading, spacing: 4) {
                    fieldLabel("AGGREGATED UPLOAD ENDPOINT (HTTPS)")
                    TextField("https://example.org/dove/aggregate", text: $dis.aggregatedUploadEndpoint)
                        .textFieldStyle(.plain).font(DoveFont.mono(11)).foregroundStyle(DoveColors.text)
                        .padding(7).background(DoveColors.panelHi).overlay(Rectangle().stroke(DoveColors.line, lineWidth: 1))
                        .disabled(!dis.optInAggregatedUpload)
                }
                Divider().overlay(DoveColors.line)
                Text("PRIVACY").font(DoveFont.mono(9, .bold)).tracking(0.8).foregroundStyle(DoveColors.faint)
                ForEach(DISPrivacy.manifest, id: \.self) { line in
                    Text("— \(line)").font(DoveFont.body(11)).foregroundStyle(DoveColors.sub).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("RUN LIGHTWEIGHT RUN NOW") { Task { await dis.runLightweight() } }
                        .font(DoveFont.mono(10, .bold)).foregroundStyle(DoveColors.accent).buttonStyle(.plain).disabled(dis.isRunning)
                    Spacer()
                    Button {
                        dis.clearHistory()
                        showSettings = false
                    } label: {
                        Text("DELETE ALL DIS DATA").font(DoveFont.mono(10, .bold)).foregroundStyle(DoveColors.red)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .frame(width: 660, height: 620, alignment: .topLeading)
        .background(DoveColors.bg)
    }

    private func fieldLabel(_ t: String) -> some View {
        Text(t).font(DoveFont.mono(9, .bold)).tracking(0.7).foregroundStyle(DoveColors.faint)
    }
}

// MARK: - Simple flow layout for flag stamps

struct FlowWrap<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            HStack(spacing: spacing) { content() }
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
