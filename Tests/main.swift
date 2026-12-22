import Foundation

// Dove Internet Score v2.0 — test suite.
// Build & run: ./Tests/run_tests.sh
// Verifies the Swift algorithm port against the Python reference outputs
// (Tests/DISReference.json), plus all required invariants.

var failures = 0
var passes = 0
func check(_ cond: Bool, _ label: String) {
    if cond { passes += 1 } else { failures += 1; print("FAIL: \(label)") }
}
func approx(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol }
func fmt(_ v: Double) -> String { String(format: "%.4f", v) }

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let fixtureURL = root.appendingPathComponent("Tests/DISReference.json")
guard let fixtureData = try? Data(contentsOf: fixtureURL),
      let fixture = try? JSONSerialization.jsonObject(with: fixtureData) as? [String: Any] else {
    print("FAIL: cannot load Tests/DISReference.json (run from project root)")
    exit(1)
}

// MARK: 1. Calibration anchors + full reference comparison (6 scenarios)

let scenarios = fixture["scenarios"] as? [String: Any] ?? [:]
let anchorMap: [String: Double] = [
    "Ideal uncensored fibre": 92.13,
    "Good uncensored connection": 76.32,
    "Fast but heavily censored": 27.83,
    "Slow but free and stable": 62.89,
    "Unstable censored mobile": 12.75,
    "Fake-speed provider": 51.21
]
print("== Calibration anchors ==")
for entry in DISScenarios.anchors {
    let raw = entry.raw()
    let res = disDoveScore(raw)
    let ref = scenarios[entry.name] as? [String: Any] ?? [:]
    let refScore = ref["score"] as? Double ?? -1
    check(approx(res.score, entry.expected, 0.05), "\(entry.name): score \(res.score) vs anchor \(entry.expected)")
    check(approx(res.score, refScore, 0.011), "\(entry.name): score \(res.score) vs reference \(refScore)")
    let refPillars = ref["pillars"] as? [String: Double] ?? [:]
    for (k, rv) in refPillars {
        let sv = res.pillars[k] ?? -1
        check(approx(sv, rv, 0.002), "\(entry.name): pillar \(k) \(sv) vs \(rv)")
    }
    let refSubs = ref["subindices"] as? [String: Double] ?? [:]
    check(refSubs.count == 27, "\(entry.name): reference has 27 sub-indices")
    for (k, rv) in refSubs {
        let sv = res.subindices[k] ?? -1
        check(approx(sv, rv, 0.002), "\(entry.name): sub-index \(k) \(sv) vs \(rv)")
    }
    let refWater = ref["penalty_waterfall"] as? [String: Double] ?? [:]
    for (k, rv) in refWater {
        let sv = res.penalty_waterfall[k] ?? -1
        check(approx(sv, rv, 0.011), "\(entry.name): waterfall \(k) \(sv) vs \(rv)")
    }
    let refCaps = ref["applied_caps"] as? [[Any]] ?? []
    check(res.applied_caps.count == refCaps.count, "\(entry.name): cap count \(res.applied_caps.count) vs \(refCaps.count)")
    for (i, cap) in refCaps.enumerated() where i < res.applied_caps.count {
        let rc = cap.first as? Double ?? -1
        check(approx(res.applied_caps[i].cap, rc, 0.06), "\(entry.name): cap \(res.applied_caps[i].label) \(res.applied_caps[i].cap) vs \(rc)")
    }
    let refFlags = ref["flags"] as? [String] ?? []
    check(Set(res.flags) == Set(refFlags), "\(entry.name): flags \(res.flags) vs \(refFlags)")
    let refInterval = ref["interval"] as? [Double] ?? []
    if refInterval.count == 2 {
        check(approx(res.intervalLow, refInterval[0], 0.06) && approx(res.intervalHigh, refInterval[1], 0.06), "\(entry.name): interval \(res.interval) vs \(refInterval)")
    }
    if let refConf = ref["confidence"] as? Double { check(approx(res.confidence, refConf, 0.002), "\(entry.name): confidence") }
    if let refInter = ref["interaction_factor"] as? Double { check(approx(res.interaction_factor, refInter, 0.0002), "\(entry.name): interaction factor") }
    if let refCapPen = ref["cap_penalty_points"] as? Double { check(approx(res.cap_penalty_points, refCapPen, 0.02), "\(entry.name): cap penalty \(res.cap_penalty_points) vs \(refCapPen)") }
    print(String(format: "  %-28s DIS %6.2f  anchor %6.2f  verdict %@", (entry.name as NSString).utf8String!, res.score, entry.expected, res.verdict))
}
check(scenarios.count == 6, "fixture has 6 scenarios")

// MARK: 2. Randomised cross-check against the Python reference (300 vectors)

print("== Randomised cross-check vs Python reference ==")
let randomCases = fixture["random"] as? [[String: Any]] ?? []
var maxScoreDelta = 0.0
var maxSubDelta = 0.0
for (idx, item) in randomCases.enumerated() {
    guard let rawDict = item["raw"] as? [String: Any],
          let resDict = item["res"] as? [String: Any],
          let rawData = try? JSONSerialization.data(withJSONObject: rawDict),
          let raw = try? JSONDecoder().decode(DISRaw.self, from: rawData) else {
        check(false, "random[\(idx)]: decode raw")
        continue
    }
    let res = disDoveScore(raw)
    let refScore = resDict["score"] as? Double ?? -1
    maxScoreDelta = max(maxScoreDelta, abs(res.score - refScore))
    check(approx(res.score, refScore, 0.011), "random[\(idx)]: score \(res.score) vs \(refScore)")
    let refSubs = resDict["subindices"] as? [String: Double] ?? [:]
    for (k, rv) in refSubs {
        let d = abs((res.subindices[k] ?? -1) - rv)
        maxSubDelta = max(maxSubDelta, d)
        check(approx(res.subindices[k] ?? -1, rv, 0.002), "random[\(idx)]: sub \(k)")
    }
    let refPillars = resDict["pillars"] as? [String: Double] ?? [:]
    for (k, rv) in refPillars {
        check(approx(res.pillars[k] ?? -1, rv, 0.002), "random[\(idx)]: pillar \(k)")
    }
    // invariants on every random vector
    check(res.score >= 0 && res.score <= 100, "random[\(idx)]: score in 0..100")
    check(res.intervalLow <= res.score && res.score <= res.intervalHigh, "random[\(idx)]: interval contains score")
    for (_, v) in res.pillars { check(v >= 0 && v <= 1, "random[\(idx)]: pillar in 0..1") }
    for (_, v) in res.subindices { check(v >= 0 && v <= 1, "random[\(idx)]: sub in 0..1") }
}
print("  cases: \(randomCases.count), max score delta \(fmt(maxScoreDelta)), max sub-index delta \(fmt(maxSubDelta))")

// MARK: 3. Monotonicity (reference cases + full sweep)

print("== Monotonicity ==")
let base = DISScenarios.goodUncensored()
let baseScore = disDoveScore(base).score
check(approx(baseScore, 76.32, 0.05), "base Good uncensored = 76.32 (got \(baseScore))")

func varRaw(_ mutation: (inout DISRaw) -> Void) -> DISRaw {
    var r = DISScenarios.goodUncensored()
    mutation(&r)
    return r
}
let refMono: [(String, Double, (inout DISRaw) -> Void)] = [
    ("more blocking", 70.86, { $0.core_blocked_fraction = 0.3 }),
    ("2 percent loss", 25.92, { $0.udp_loss_percent = 2.0; $0.game_loss_percent = 2.0 }),
    ("slower download", 65.42, { $0.dl_intl_p10_mbps = 15 }),
    ("25 ms jitter", 46.04, { $0.jitter_p95_ms = 25; $0.game_jitter_ms = 25 }),
    ("25 percent DNS poisoning", 33.68, { $0.dns_poisoned_fraction = 0.25 }),
    ("fake speed", 48.52, { $0.speedtest_dl_mbps = 400 })
]
for (name, expected, mut) in refMono {
    let s = disDoveScore(varRaw(mut)).score
    check(approx(s, expected, 0.05), "monotonicity \(name): got \(s), expected \(expected)")
    check(s < baseScore, "monotonicity \(name): score must drop from \(baseScore)")
    print("  \(name): \(baseScore) -> \(s) (expected \(expected))")
}

// Sweep every field in the worsening direction.
struct Sweep { let name: String; let mutate: (inout DISRaw) -> Void }
let sweep: [Sweep] = [
    Sweep(name: "dns_success_rate") { $0.dns_success_rate = 0.5 },
    Sweep(name: "dns_rtt_p50_ms") { $0.dns_rtt_p50_ms = 300 },
    Sweep(name: "dns_rtt_p95_ms") { $0.dns_rtt_p95_ms = 700 },
    Sweep(name: "dns_poisoned_fraction") { $0.dns_poisoned_fraction = 0.3 },
    Sweep(name: "dns_nxdomain_lie_fraction") { $0.dns_nxdomain_lie_fraction = 0.3 },
    Sweep(name: "dns_hijack_fraction") { $0.dns_hijack_fraction = 0.3 },
    Sweep(name: "dns_resolver_consistency") { $0.dns_resolver_consistency = 0.3 },
    Sweep(name: "doh_success_rate") { $0.doh_success_rate = 0.1 },
    Sweep(name: "dot_success_rate") { $0.dot_success_rate = 0.1 },
    Sweep(name: "core_blocked_fraction") { $0.core_blocked_fraction = 0.4 },
    Sweep(name: "worst_category_blocked_fraction") { $0.worst_category_blocked_fraction = 0.8 },
    Sweep(name: "sni_rst_rate") { $0.sni_rst_rate = 0.4 },
    Sweep(name: "ip_block_rate") { $0.ip_block_rate = 0.4 },
    Sweep(name: "blockpage_rate") { $0.blockpage_rate = 0.4 },
    Sweep(name: "throttled_service_fraction") { $0.throttled_service_fraction = 0.5 },
    Sweep(name: "tls_mitm_confirmed") { $0.tls_mitm_confirmed = true },
    Sweep(name: "whitelist_mode") { $0.whitelist_mode = true },
    Sweep(name: "wireguard_success") { $0.wireguard_success = 0.1 },
    Sweep(name: "openvpn_udp_success") { $0.openvpn_udp_success = 0.1 },
    Sweep(name: "openvpn_tcp_success") { $0.openvpn_tcp_success = 0.1 },
    Sweep(name: "ikev2_success") { $0.ikev2_success = 0.1 },
    Sweep(name: "quic_success") { $0.quic_success = 0.1 },
    Sweep(name: "udp_port_open_fraction") { $0.udp_port_open_fraction = 0.2 },
    Sweep(name: "tcp_port_open_fraction") { $0.tcp_port_open_fraction = 0.2 },
    Sweep(name: "dl_intl_p10_mbps") { $0.dl_intl_p10_mbps = 8.5 },
    Sweep(name: "dl_intl_median_mbps") { $0.dl_intl_median_mbps = 11 },
    Sweep(name: "dl_domestic_p10_mbps") { $0.dl_domestic_p10_mbps = 16 },
    Sweep(name: "ul_intl_p10_mbps") { $0.ul_intl_p10_mbps = 3.5 },
    Sweep(name: "single_flow_dl_mbps") { $0.single_flow_dl_mbps = 5.5 },
    Sweep(name: "multi_flow_dl_mbps") { $0.multi_flow_dl_mbps = 260 },
    Sweep(name: "burst_dl_mbps") { $0.burst_dl_mbps = 280 },
    Sweep(name: "peak_dl_p10_mbps") { $0.peak_dl_p10_mbps = 7 },
    Sweep(name: "offpeak_dl_p10_mbps") { $0.offpeak_dl_p10_mbps = 150 },
    Sweep(name: "rtt_near_p50_ms") { $0.rtt_near_p50_ms = 250 },
    Sweep(name: "rtt_near_p95_ms") { $0.rtt_near_p95_ms = 400 },
    Sweep(name: "rtt_near_p99_ms") { $0.rtt_near_p99_ms = 500 },
    Sweep(name: "rtt_far_p50_ms") { $0.rtt_far_p50_ms = 500 },
    Sweep(name: "ideal_near_ms") { $0.ideal_near_ms = 10 },   // smaller ideal = worse route ratio
    Sweep(name: "ideal_far_ms") { $0.ideal_far_ms = 50 },
    Sweep(name: "loaded_rtt_p95_ms") { $0.loaded_rtt_p95_ms = 600 },
    Sweep(name: "idle_rtt_p95_ms") { $0.idle_rtt_p95_ms = 20 }, // lower idle = larger bufferbloat delta
    Sweep(name: "jitter_p95_ms") { $0.jitter_p95_ms = 30 },
    Sweep(name: "spike_rate_per_min") { $0.spike_rate_per_min = 5 },
    Sweep(name: "spike_mean_duration_s") { $0.spike_mean_duration_s = 5 },
    Sweep(name: "udp_loss_percent") { $0.udp_loss_percent = 5 },
    Sweep(name: "tcp_retrans_percent") { $0.tcp_retrans_percent = 5 },
    Sweep(name: "burst_loss_conditional") { $0.burst_loss_conditional = 0.6 },
    Sweep(name: "max_burst_length") { $0.max_burst_length = 10 },
    Sweep(name: "reordering_percent") { $0.reordering_percent = 3 },
    Sweep(name: "tls_success_rate") { $0.tls_success_rate = 0.7 },
    Sweep(name: "http_success_rate") { $0.http_success_rate = 0.7 },
    Sweep(name: "tcp_connect_success_rate") { $0.tcp_connect_success_rate = 0.7 },
    Sweep(name: "reset_rate_percent") { $0.reset_rate_percent = 5 },
    Sweep(name: "timeout_rate_percent") { $0.timeout_rate_percent = 5 },
    Sweep(name: "outage_minutes_per_day") { $0.outage_minutes_per_day = 60 },
    Sweep(name: "disconnects_per_day") { $0.disconnects_per_day = 8 },
    Sweep(name: "game_rtt_p50_ms") { $0.game_rtt_p50_ms = 220 },
    Sweep(name: "game_rtt_p95_ms") { $0.game_rtt_p95_ms = 320 },
    Sweep(name: "game_jitter_ms") { $0.game_jitter_ms = 25 },
    Sweep(name: "game_loss_percent") { $0.game_loss_percent = 2 },
    Sweep(name: "game_burst_conditional") { $0.game_burst_conditional = 0.6 },
    Sweep(name: "nat_type") { $0.nat_type = "cgnat" },
    Sweep(name: "inbound_port_success_rate") { $0.inbound_port_success_rate = 0.1 },
    Sweep(name: "ttfb_p75_ms") { $0.ttfb_p75_ms = 1500 },
    Sweep(name: "page_load_p75_s") { $0.page_load_p75_s = 8 },
    Sweep(name: "video_startup_s") { $0.video_startup_s = 6 },
    Sweep(name: "rebuffer_ratio") { $0.rebuffer_ratio = 0.05 },
    Sweep(name: "ipv6_success_rate") { $0.ipv6_success_rate = 0.3 },
    Sweep(name: "ipv6_latency_ratio") { $0.ipv6_latency_ratio = 2.5 },
    Sweep(name: "mtu_blackhole_rate") { $0.mtu_blackhole_rate = 0.3 },
    Sweep(name: "fragmentation_success_rate") { $0.fragmentation_success_rate = 0.5 },
    Sweep(name: "advertised_dl_mbps") { $0.advertised_dl_mbps = 400 },
    Sweep(name: "advertised_ul_mbps") { $0.advertised_ul_mbps = 120 },
    Sweep(name: "speedtest_dl_mbps") { $0.speedtest_dl_mbps = 400 },
    Sweep(name: "neutral_dl_mbps") { $0.neutral_dl_mbps = 30 },
    Sweep(name: "worst_category_speed_ratio") { $0.worst_category_speed_ratio = 0.2 },
    Sweep(name: "diurnal_cv") { $0.diurnal_cv = 0.8 },
    Sweep(name: "worst_hour_factor") { $0.worst_hour_factor = 0.3 },
    Sweep(name: "n_censorship_probes") { $0.n_censorship_probes = 30 },
    Sweep(name: "n_dns_probes") { $0.n_dns_probes = 30 },
    Sweep(name: "n_latency_samples") { $0.n_latency_samples = 50 },
    Sweep(name: "n_sessions") { $0.n_sessions = 1 },
    Sweep(name: "endpoint_diversity") { $0.endpoint_diversity = 0.2 },
    Sweep(name: "inconclusive_fraction") { $0.inconclusive_fraction = 0.4 }
]
var sweepFailed: [String] = []
for s in sweep {
    let score = disDoveScore(varRaw(s.mutate)).score
    if score > baseScore + 1e-9 { sweepFailed.append("\(s.name) -> \(score)") }
    check(score <= baseScore + 1e-9, "sweep \(s.name): \(score) must not exceed \(baseScore)")
}
print("  swept \(sweep.count) fields; failures: \(sweepFailed.isEmpty ? "none" : sweepFailed.joined(separator: ", "))")

// Documented attribution fields: worsening the LOCAL link must not blame the provider.
// They are tested separately: raising gateway RTT/loss must never LOWER DIS.
for (name, mut) in [
    ("gateway_rtt_p95_ms", { (r: inout DISRaw) in r.gateway_rtt_p95_ms = 200 }),
    ("gateway_loss_percent", { (r: inout DISRaw) in r.gateway_loss_percent = 20 }),
    ("control_failure_fraction (baseline noise)", { (r: inout DISRaw) in r.control_failure_fraction = 0.5 })
] as [(String, (inout DISRaw) -> Void)] {
    let res = disDoveScore(varRaw(mut))
    check(res.score >= baseScore - 1e-9, "attribution \(name): local/baseline blame must not lower provider DIS (\(res.score))")
}
let bottleneck = disDoveScore(varRaw { $0.gateway_rtt_p95_ms = 60; $0.gateway_loss_percent = 2 })
check(bottleneck.flags.contains("LOCAL BOTTLENECK"), "high gateway RTT/loss sets LOCAL BOTTLENECK flag")
check(bottleneck.score >= baseScore, "local bottleneck does not convict the provider")

// MARK: 4. Property tests

func setVal(_ r: inout DISRaw, _ k: String, _ v: Double) {
    switch k {
    case "dns_success_rate": r.dns_success_rate = v
    case "dns_resolver_consistency": r.dns_resolver_consistency = v
    case "doh_success_rate": r.doh_success_rate = v
    case "dot_success_rate": r.dot_success_rate = v
    case "wireguard_success": r.wireguard_success = v
    case "openvpn_udp_success": r.openvpn_udp_success = v
    case "openvpn_tcp_success": r.openvpn_tcp_success = v
    case "ikev2_success": r.ikev2_success = v
    case "quic_success": r.quic_success = v
    case "udp_port_open_fraction": r.udp_port_open_fraction = v
    case "tcp_port_open_fraction": r.tcp_port_open_fraction = v
    case "tls_success_rate": r.tls_success_rate = v
    case "http_success_rate": r.http_success_rate = v
    case "tcp_connect_success_rate": r.tcp_connect_success_rate = v
    case "inbound_port_success_rate": r.inbound_port_success_rate = v
    case "ipv6_success_rate": r.ipv6_success_rate = v
    case "fragmentation_success_rate": r.fragmentation_success_rate = v
    case "worst_category_speed_ratio": r.worst_category_speed_ratio = v
    case "worst_hour_factor": r.worst_hour_factor = v
    case "gateway_loss_percent": r.gateway_loss_percent = v
    case "udp_loss_percent": r.udp_loss_percent = v
    case "tcp_retrans_percent": r.tcp_retrans_percent = v
    case "reset_rate_percent": r.reset_rate_percent = v
    case "timeout_rate_percent": r.timeout_rate_percent = v
    case "game_loss_percent": r.game_loss_percent = v
    case "reordering_percent": r.reordering_percent = v
    case "dns_poisoned_fraction": r.dns_poisoned_fraction = v
    case "dns_nxdomain_lie_fraction": r.dns_nxdomain_lie_fraction = v
    case "dns_hijack_fraction": r.dns_hijack_fraction = v
    case "core_blocked_fraction": r.core_blocked_fraction = v
    case "worst_category_blocked_fraction": r.worst_category_blocked_fraction = v
    case "control_failure_fraction": r.control_failure_fraction = v
    case "sni_rst_rate": r.sni_rst_rate = v
    case "ip_block_rate": r.ip_block_rate = v
    case "blockpage_rate": r.blockpage_rate = v
    case "throttled_service_fraction": r.throttled_service_fraction = v
    case "burst_loss_conditional": r.burst_loss_conditional = v
    case "game_burst_conditional": r.game_burst_conditional = v
    case "mtu_blackhole_rate": r.mtu_blackhole_rate = v
    case "rebuffer_ratio": r.rebuffer_ratio = v
    case "inconclusive_fraction": r.inconclusive_fraction = v
    case "diurnal_cv": r.diurnal_cv = v
    case "spike_rate_per_min": r.spike_rate_per_min = v
    case "spike_mean_duration_s": r.spike_mean_duration_s = v
    case "outage_minutes_per_day": r.outage_minutes_per_day = v
    case "disconnects_per_day": r.disconnects_per_day = v
    case "max_burst_length": r.max_burst_length = v
    case "gateway_rtt_p95_ms": r.gateway_rtt_p95_ms = v
    case "dns_rtt_p50_ms": r.dns_rtt_p50_ms = v
    case "dns_rtt_p95_ms": r.dns_rtt_p95_ms = v
    case "rtt_near_p50_ms": r.rtt_near_p50_ms = v
    case "rtt_near_p95_ms": r.rtt_near_p95_ms = v
    case "rtt_near_p99_ms": r.rtt_near_p99_ms = v
    case "rtt_far_p50_ms": r.rtt_far_p50_ms = v
    case "loaded_rtt_p95_ms": r.loaded_rtt_p95_ms = v
    case "idle_rtt_p95_ms": r.idle_rtt_p95_ms = v
    case "jitter_p95_ms": r.jitter_p95_ms = v
    case "game_rtt_p50_ms": r.game_rtt_p50_ms = v
    case "game_rtt_p95_ms": r.game_rtt_p95_ms = v
    case "game_jitter_ms": r.game_jitter_ms = v
    case "ttfb_p75_ms": r.ttfb_p75_ms = v
    case "page_load_p75_s": r.page_load_p75_s = v
    case "video_startup_s": r.video_startup_s = v
    case "dl_intl_p10_mbps": r.dl_intl_p10_mbps = v
    case "dl_intl_median_mbps": r.dl_intl_median_mbps = v
    case "dl_domestic_p10_mbps": r.dl_domestic_p10_mbps = v
    case "ul_intl_p10_mbps": r.ul_intl_p10_mbps = v
    case "single_flow_dl_mbps": r.single_flow_dl_mbps = v
    case "multi_flow_dl_mbps": r.multi_flow_dl_mbps = v
    case "burst_dl_mbps": r.burst_dl_mbps = v
    case "peak_dl_p10_mbps": r.peak_dl_p10_mbps = v
    case "offpeak_dl_p10_mbps": r.offpeak_dl_p10_mbps = v
    case "speedtest_dl_mbps": r.speedtest_dl_mbps = v
    case "neutral_dl_mbps": r.neutral_dl_mbps = v
    default: break
    }
}

print("== Properties ==")
var perfect = DISRaw()
perfect.nat_type = "open"
perfect.endpoint_diversity = 1.0
perfect.n_censorship_probes = 10000; perfect.n_dns_probes = 10000; perfect.n_latency_samples = 10000; perfect.n_sessions = 10000
// good rates -> 1
for k in ["dns_success_rate", "dns_resolver_consistency", "doh_success_rate", "dot_success_rate", "wireguard_success", "openvpn_udp_success", "openvpn_tcp_success", "ikev2_success", "quic_success", "udp_port_open_fraction", "tcp_port_open_fraction", "tls_success_rate", "http_success_rate", "tcp_connect_success_rate", "inbound_port_success_rate", "ipv6_success_rate", "fragmentation_success_rate", "worst_category_speed_ratio", "worst_hour_factor"] {
    setVal(&perfect, k, 1.0)
}
for k in ["gateway_loss_percent", "udp_loss_percent", "tcp_retrans_percent", "reset_rate_percent", "timeout_rate_percent", "game_loss_percent", "reordering_percent", "dns_poisoned_fraction", "dns_nxdomain_lie_fraction", "dns_hijack_fraction", "core_blocked_fraction", "worst_category_blocked_fraction", "control_failure_fraction", "sni_rst_rate", "ip_block_rate", "blockpage_rate", "throttled_service_fraction", "burst_loss_conditional", "game_burst_conditional", "mtu_blackhole_rate", "rebuffer_ratio", "inconclusive_fraction", "diurnal_cv", "spike_rate_per_min", "spike_mean_duration_s", "outage_minutes_per_day", "disconnects_per_day", "max_burst_length"] {
    setVal(&perfect, k, 0.0)
}
for k in ["gateway_rtt_p95_ms", "dns_rtt_p50_ms", "dns_rtt_p95_ms", "rtt_near_p50_ms", "rtt_near_p95_ms", "rtt_near_p99_ms", "rtt_far_p50_ms", "loaded_rtt_p95_ms", "idle_rtt_p95_ms", "jitter_p95_ms", "game_rtt_p50_ms", "game_rtt_p95_ms", "game_jitter_ms", "ttfb_p75_ms", "page_load_p75_s", "video_startup_s"] {
    setVal(&perfect, k, k == "page_load_p75_s" ? 0.05 : 0.5)
}
for k in ["dl_intl_p10_mbps", "dl_intl_median_mbps", "dl_domestic_p10_mbps", "ul_intl_p10_mbps", "single_flow_dl_mbps", "multi_flow_dl_mbps", "burst_dl_mbps", "peak_dl_p10_mbps", "offpeak_dl_p10_mbps", "speedtest_dl_mbps", "neutral_dl_mbps"] {
    setVal(&perfect, k, 10000.0)
}
perfect.advertised_dl_mbps = 0.01; perfect.advertised_ul_mbps = 0.01
perfect.ideal_near_ms = 0.5; perfect.ideal_far_ms = 0.5
perfect.ipv6_latency_ratio = 1.0
let perfectRes = disDoveScore(perfect)
print("  all-perfect DIS = \(perfectRes.score) (\(perfectRes.verdict))")
check(perfectRes.score > 90 && perfectRes.score < 100, "all-perfect input scores in (90, 100), got \(perfectRes.score)")
check(perfectRes.intervalLow <= perfectRes.score && perfectRes.score <= perfectRes.intervalHigh, "interval contains score")
check(perfectRes.confidence > 0.99, "perfect confidence ~1")

var catastrophic = DISRaw()
catastrophic.core_blocked_fraction = 1.0; catastrophic.worst_category_blocked_fraction = 1.0
catastrophic.control_failure_fraction = 0.0
catastrophic.dns_poisoned_fraction = 1.0; catastrophic.dns_nxdomain_lie_fraction = 1.0; catastrophic.dns_hijack_fraction = 1.0
catastrophic.sni_rst_rate = 1.0; catastrophic.ip_block_rate = 1.0; catastrophic.blockpage_rate = 1.0; catastrophic.throttled_service_fraction = 1.0
catastrophic.tls_mitm_confirmed = true; catastrophic.whitelist_mode = true
catastrophic.wireguard_success = 0; catastrophic.openvpn_udp_success = 0; catastrophic.openvpn_tcp_success = 0
catastrophic.ikev2_success = 0; catastrophic.quic_success = 0; catastrophic.udp_port_open_fraction = 0; catastrophic.tcp_port_open_fraction = 0
catastrophic.doh_success_rate = 0; catastrophic.dot_success_rate = 0; catastrophic.dns_success_rate = 0; catastrophic.dns_resolver_consistency = 0
catastrophic.nat_type = "blocked"; catastrophic.loaded_rtt_p95_ms = 2000; catastrophic.idle_rtt_p95_ms = 10
catastrophic.udp_loss_percent = 20; catastrophic.game_loss_percent = 20; catastrophic.game_jitter_ms = 200; catastrophic.ipv6_success_rate = 0
catastrophic.tls_success_rate = 0; catastrophic.http_success_rate = 0; catastrophic.tcp_connect_success_rate = 0
let catRes = disDoveScore(catastrophic)
print("  catastrophic DIS = \(catRes.score) (\(catRes.verdict)); caps \(catRes.applied_caps.map { $0.label })")
check(catRes.score >= 0 && catRes.score < 10, "catastrophic input scores below 10, got \(catRes.score)")

// whitelist: approved/domestic targets work, almost all international targets fail, confirmed
var whitelist = DISRaw()
whitelist.whitelist_mode = true
whitelist.core_blocked_fraction = 0.92; whitelist.worst_category_blocked_fraction = 0.98
whitelist.dns_poisoned_fraction = 0.5; whitelist.dns_nxdomain_lie_fraction = 0.4; whitelist.dns_hijack_fraction = 0.3
whitelist.sni_rst_rate = 0.8; whitelist.ip_block_rate = 0.7; whitelist.blockpage_rate = 0.5; whitelist.throttled_service_fraction = 0.6
whitelist.doh_success_rate = 0.05; whitelist.dot_success_rate = 0.05; whitelist.dns_resolver_consistency = 0.2
whitelist.wireguard_success = 0; whitelist.openvpn_udp_success = 0; whitelist.openvpn_tcp_success = 0; whitelist.ikev2_success = 0; whitelist.quic_success = 0
whitelist.udp_port_open_fraction = 0; whitelist.tcp_port_open_fraction = 0
whitelist.dl_intl_p10_mbps = 1.2; whitelist.dl_intl_median_mbps = 1.5; whitelist.ul_intl_p10_mbps = 1; whitelist.single_flow_dl_mbps = 1
whitelist.multi_flow_dl_mbps = 1.5; whitelist.burst_dl_mbps = 1.5; whitelist.peak_dl_p10_mbps = 1; whitelist.offpeak_dl_p10_mbps = 1.5
whitelist.speedtest_dl_mbps = 55; whitelist.neutral_dl_mbps = 1.5; whitelist.worst_category_speed_ratio = 0.05
whitelist.nat_type = "cgnat"; whitelist.loaded_rtt_p95_ms = 800; whitelist.udp_loss_percent = 6
whitelist.tls_success_rate = 0.3; whitelist.http_success_rate = 0.25; whitelist.tcp_connect_success_rate = 0.3
whitelist.ipv6_success_rate = 0; whitelist.game_rtt_p50_ms = 150; whitelist.game_rtt_p95_ms = 250; whitelist.game_jitter_ms = 30; whitelist.game_loss_percent = 3
let wlRes = disDoveScore(whitelist)
print("  whitelist DIS = \(wlRes.score) (\(wlRes.verdict)); flags \(wlRes.flags)")
check(wlRes.score >= 0 && wlRes.score < 10, "whitelist input scores below 10, got \(wlRes.score)")
check(wlRes.flags.contains("WHITELIST MODE"), "whitelist flag present")

// blackout: everything fails
var blackout = catastrophic
blackout.whitelist_mode = false
blackout.tls_mitm_confirmed = false
blackout.dl_intl_p10_mbps = 0; blackout.dl_intl_median_mbps = 0; blackout.dl_domestic_p10_mbps = 0; blackout.ul_intl_p10_mbps = 0
blackout.single_flow_dl_mbps = 0; blackout.multi_flow_dl_mbps = 0; blackout.burst_dl_mbps = 0; blackout.peak_dl_p10_mbps = 0; blackout.offpeak_dl_p10_mbps = 0
blackout.speedtest_dl_mbps = 0.01; blackout.neutral_dl_mbps = 0.01
blackout.game_loss_percent = 100; blackout.loaded_rtt_p95_ms = 5000; blackout.ttfb_p75_ms = 10000; blackout.page_load_p75_s = 60
blackout.outage_minutes_per_day = 1440; blackout.disconnects_per_day = 50
let blackoutRes = disDoveScore(blackout)
print("  blackout DIS = \(blackoutRes.score) (\(blackoutRes.verdict))")
check(blackoutRes.score >= 0 && blackoutRes.score < 10, "blackout input scores below 10, got \(blackoutRes.score)")

// Thin evidence: no higher than full evidence, wider interval.
var thin = DISScenarios.goodUncensored()
thin.n_censorship_probes = 20; thin.n_dns_probes = 20; thin.n_latency_samples = 40; thin.n_sessions = 1
thin.endpoint_diversity = 0.2; thin.inconclusive_fraction = 0.3
let thinRes = disDoveScore(thin)
let fullRes = disDoveScore(base)
let thinWidth = thinRes.intervalHigh - thinRes.intervalLow
let fullWidth = fullRes.intervalHigh - fullRes.intervalLow
print("  thin evidence DIS \(thinRes.score) width \(thinWidth) vs full DIS \(fullRes.score) width \(fullWidth), confidence \(thinRes.confidence) vs \(fullRes.confidence)")
check(thinRes.score <= fullRes.score, "thin evidence scores no higher than full evidence")
check(thinWidth > fullWidth, "thin evidence produces a wider interval")
check(thinRes.confidence < fullRes.confidence, "thin evidence lowers confidence")

// Score bands: no green below 70 (verdict labels checked).
let expectedBands: [(Double, String)] = [
    (95, "Free & excellent — rare"), (85, "Excellent"), (75, "Good"), (65, "Usable, with real flaws"),
    (55, "Compromised"), (45, "Bad"), (35, "Heavily restricted or unstable"), (25, "Near-broken"),
    (15, "Caged network"), (5, "Shutdown / hostile network")
]
for (score, label) in expectedBands { check(disVerdict(score) == label, "verdict band for \(score): \(disVerdict(score))") }

// MARK: 5. Provider score & aggregation

print("== Provider / aggregation ==")
let refMonthDays: [Double] = [24.75, 24.08, 23.76, 24.08, 23.7, 21.64, 22.62, 23.68, 22.48, 3.14, 3.71, 3.59, 3.68, 23.48, 22.71, 21.96, 21.65, 22.62, 22.71, 22.7, 23.06, 24.29, 21.34, 22.16, 4.12, 3.98, 3.41, 3.9, 23.41, 24.33]
let refMonthPeaks: [Double] = [22.56, 21.57, 23.15, 20.85, 23.46, 19.4, 20.46, 20.85, 20.69, 3.07, 3.28, 3.35, 3.37, 21.02, 19.75, 20.96, 19.75, 20.82, 21.36, 19.66, 22.43, 23.89, 18.95, 21.55, 3.93, 3.56, 3.04, 3.36, 21.35, 22.33]
let month = disProviderScore(sessionScores: refMonthDays, peakHourScores: refMonthPeaks, daysObserved: 30)
print("  seeded month (22 normal days ~22.89, 8 blackout days ~3.91): \(month)")
check(approx(month["provider_dis"] ?? -1, 9.42, 0.05), "seeded month provider DIS near 9.42, got \(month["provider_dis"] ?? -1)")
check((month["median"] ?? 100) > 20, "seeded month median day stays near 22.9")
check((month["provider_dis"] ?? 100) < (month["median"] ?? 0) * 0.5, "period score far below median day")
let refProvider = disProviderScore(sessionScores: [40, 60, 75, 60] + Array(repeating: [40, 60, 75, 60], count: 24).flatMap { $0 }, peakHourScores: Array(repeating: 45.0, count: 10), daysObserved: 30)
check(approx(refProvider["provider_dis"] ?? -1, 47.16, 0.011), "reference provider month 47.16, got \(refProvider["provider_dis"] ?? -1)")

// Adding a blackout day never raises provider DIS.
var aggOK = true
for extra in [0.5, 2.0, 3.0, 3.5, 3.91] {
    let before = disProviderScore(sessionScores: refMonthDays, peakHourScores: refMonthPeaks, daysObserved: 30)["provider_dis"] ?? 0
    let after = disProviderScore(sessionScores: refMonthDays + [extra], peakHourScores: refMonthPeaks, daysObserved: 30)["provider_dis"] ?? 0
    if after > before + 1e-9 { aggOK = false; print("  blackout regressed: \(before) -> \(after) with \(extra)") }
}
check(aggOK, "adding a blackout day never raises provider DIS")

// MARK: 6. Validation

print("== Raw validation ==")
var dirty = DISRaw()
dirty.dns_success_rate = 1.7; dirty.sni_rst_rate = -0.0; dirty.core_blocked_fraction = 3; dirty.gateway_loss_percent = 150
let cleaned = try? dirty.validated()
check(cleaned != nil && cleaned!.dns_success_rate == 1.0 && cleaned!.core_blocked_fraction == 1.0 && cleaned!.gateway_loss_percent == 100, "clamps fractions/rates to 0..1 and percents to 0..100")
var negative = DISRaw(); negative.dns_rtt_p50_ms = -5
do { _ = try negative.validated(); check(false, "negative value must be rejected") } catch { check(true, "negative value rejected") }
var badNAT = DISRaw(); badNAT.nat_type = "quantum"
do { _ = try badNAT.validated(); check(false, "unknown nat_type must be rejected") } catch { check(true, "unknown nat_type rejected") }
var nanRaw = DISRaw(); nanRaw.dl_intl_p10_mbps = .nan
do { _ = try nanRaw.validated(); check(false, "NaN must be rejected") } catch { check(true, "NaN rejected") }
var zeroAdv = DISRaw(); zeroAdv.advertised_dl_mbps = 0
do { _ = try zeroAdv.validated(); check(false, "zero advertised speed must be rejected") } catch { check(true, "zero advertised speed rejected") }

// MARK: 7. Privacy / purity audit (static checks)

print("== Privacy and purity audit ==")
let srcDir = root.appendingPathComponent("PingPulseSource")
func readSource(_ name: String) -> String {
    (try? String(contentsOf: srcDir.appendingPathComponent(name), encoding: .utf8)) ?? ""
}
let coreSrc = readSource("DISCore.swift")
let forbiddenCore = ["URLSession", "FileManager", "Process(", "NWConnection", "import AppKit", "import SwiftUI", "import Network", "UserDefaults"]
for token in forbiddenCore { check(!coreSrc.contains(token), "DISCore is pure: no \(token)") }
let importsCore = coreSrc.components(separatedBy: .newlines).filter { $0.hasPrefix("import ") }
check(importsCore == ["import Foundation"], "DISCore imports only Foundation (found \(importsCore))")
let storeSrc = readSource("DISStore.swift")
let probeSrc = readSource("DISProbe.swift")
let serviceSrc = readSource("DISService.swift")
let disAll = coreSrc + storeSrc + probeSrc + serviceSrc
for token in ["CLLocation", "ASIdentifierManager", "identifierForVendor", "advertisingIdentifier", "UIDevice", "MACAddress", "browsingHistory", "WKWebView", "HTTPCookieStorage", "IDFA"] {
    check(!disAll.contains(token), "privacy: no \(token) anywhere in DIS code")
}
check(coreSrc.contains("DIS v2.0") && storeSrc.contains("algorithmVersion"), "algorithm version is DIS v2.0 and stored with records")
check(storeSrc.contains("optInProbePacks") || serviceSrc.contains("optInProbePacks"), "probe packs are opt-in")
check(disAll.contains("No account") || disAll.contains("no account"), "privacy statement: no account")
check(disAll.contains("coarse") || disAll.contains("city"), "uploads coarse only (city level at most)")
check(!serviceSrc.contains("automaticUpload") || serviceSrc.contains("aggregatedUpload"), "uploads are delayed/aggregated/coarse only")

// Summary
print("\nRESULT: \(passes) passed, \(failures) failed")
if failures > 0 { exit(1) }
