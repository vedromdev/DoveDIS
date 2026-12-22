import Foundation

// Dove Internet Score (DIS) v2.0 — pure algorithm module.
// No I/O, no UI, no platform calls. Raw measurements in, Result out.
// Nothing else in PingPulse computes a DIS score.
//
// Faithful port of the Dove reference implementation: same constants, weights,
// exponents, caps, order of operations and rounding.

public enum DISVersion {
    public static let algorithmVersion = "DIS v2.0"
}

public let DIS_EPS = 1e-4

public let DIS_PILLAR_WEIGHTS: [(String, Double)] = [
    ("freedom", 0.35), ("performance", 0.25), ("stability", 0.20),
    ("gaming", 0.10), ("honesty", 0.10)
]
public let DIS_PILLAR_ORDER = ["freedom", "performance", "stability", "gaming", "honesty"]

public func disClamp(_ x: Double, _ lo: Double = 0.0, _ hi: Double = 1.0) -> Double {
    return max(lo, min(hi, x))
}

/// Python-compatible rounding (banker's rounding) so results match the reference exactly.
public func disRound(_ x: Double, _ digits: Int) -> Double {
    let m = pow(10.0, Double(digits))
    return (x * m).rounded(.toNearestOrEven) / m
}

// MARK: - Robust statistics + evidence handling

public func disPercentile(_ data: [Double], _ q: Double) -> Double {
    let s = data.sorted()
    precondition(!s.isEmpty, "empty sample")
    let pos = q * Double(s.count - 1)
    let lo = Int(pos)
    let hi = min(s.count - 1, lo + 1)
    return s[lo] + (s[hi] - s[lo]) * (pos - Double(lo))
}

public func disCvarWorst(_ values: [Double], tail: Double = 0.25) -> Double {
    let s = values.sorted()
    let k = max(1, Int(ceil(tail * Double(s.count))))
    return s.prefix(k).reduce(0, +) / Double(k)
}

public func disPowerMean(_ pairs: [(Double, Double)], p: Double = -2.5) -> Double {
    let total = pairs.reduce(0.0) { $0 + $1.1 }
    let sum = pairs.reduce(0.0) { $0 + $1.1 * pow(max(DIS_EPS, disClamp($1.0)), p) }
    return pow(sum / total, 1.0 / p)
}

public func disShrunkRate(_ successes: Double, _ trials: Double, priorA: Double = 2.0, priorB: Double = 2.0) -> Double {
    return (successes + priorA) / (trials + priorA + priorB)
}

public func disWilsonLower(_ rate: Double, _ n: Double, z: Double = 1.64) -> Double {
    if n <= 0 { return 0.0 }
    let r = disClamp(rate)
    let denom = 1 + z * z / n
    let centre = (r + z * z / (2 * n)) / denom
    let margin = z * sqrt(r * (1 - r) / n + z * z / (4 * n * n)) / denom
    return disClamp(centre - margin)
}

public func disStrictRate(_ rate: Double, _ n: Double) -> Double {
    return disClamp(0.70 * disShrunkRate(rate * n, n) + 0.30 * disWilsonLower(rate, n))
}

// MARK: - Utility curves

public func uSpeed(_ mbps: Double, _ reference: Double, floor: Double = 1.0) -> Double {
    if mbps <= floor { return 0.0 }
    return pow(disClamp(log(mbps / floor) / log(reference / floor)), 1.25)
}

public func uLatency(_ rttMs: Double, ideal: Double = 25.0, worst: Double = 250.0) -> Double {
    if rttMs <= ideal { return 1.0 }
    if rttMs >= worst { return 0.0 }
    return pow(disClamp(log(worst / rttMs) / log(worst / ideal)), 1.3)
}

public func uRouteRatio(_ actualOverIdeal: Double) -> Double {
    return exp(-max(0.0, actualOverIdeal - 1.0) / 0.8)
}

public func uLoss(_ lossPercent: Double) -> Double {
    return exp(-pow(lossPercent / 0.4, 1.2))
}

public func uJitter(_ jitterMs: Double) -> Double {
    return exp(-jitterMs / 8.0)
}

public func uError(_ errorPercent: Double, scale: Double = 2.0) -> Double {
    return exp(-errorPercent / scale)
}

public func uBadFraction(_ frac: Double, _ exponent: Double) -> Double {
    return pow(disClamp(1.0 - frac), exponent)
}

public func uGoodRatio(_ ratio: Double, _ exponent: Double = 1.3) -> Double {
    return pow(disClamp(ratio), exponent)
}

public func disAgg(_ pairs: [(Double, Double)], p: Double = -1.0, cvarWeight: Double = 0.20) -> Double {
    return disClamp((1 - cvarWeight) * disPowerMean(pairs, p: p) + cvarWeight * disCvarWorst(pairs.map { $0.0 }))
}

// MARK: - Raw measurement vector

public struct DISRaw: Codable, Equatable {
    // local link
    public var gateway_rtt_p95_ms: Double = 4.0
    public var gateway_loss_percent: Double = 0.0
    // DNS
    public var dns_success_rate: Double = 0.995
    public var dns_rtt_p50_ms: Double = 18.0
    public var dns_rtt_p95_ms: Double = 45.0
    public var dns_poisoned_fraction: Double = 0.0
    public var dns_nxdomain_lie_fraction: Double = 0.0
    public var dns_hijack_fraction: Double = 0.0
    public var dns_resolver_consistency: Double = 0.99
    public var doh_success_rate: Double = 0.98
    public var dot_success_rate: Double = 0.97
    // censorship probe pack
    public var core_blocked_fraction: Double = 0.01
    public var worst_category_blocked_fraction: Double = 0.03
    public var control_failure_fraction: Double = 0.01
    public var sni_rst_rate: Double = 0.005
    public var ip_block_rate: Double = 0.005
    public var blockpage_rate: Double = 0.0
    public var throttled_service_fraction: Double = 0.02
    public var tls_mitm_confirmed: Bool = false
    public var whitelist_mode: Bool = false
    // protocol freedom
    public var wireguard_success: Double = 0.98
    public var openvpn_udp_success: Double = 0.97
    public var openvpn_tcp_success: Double = 0.98
    public var ikev2_success: Double = 0.96
    public var quic_success: Double = 0.98
    public var udp_port_open_fraction: Double = 0.95
    public var tcp_port_open_fraction: Double = 0.98
    // throughput
    public var dl_intl_p10_mbps: Double = 85.0
    public var dl_intl_median_mbps: Double = 110.0
    public var dl_domestic_p10_mbps: Double = 160.0
    public var ul_intl_p10_mbps: Double = 35.0
    public var single_flow_dl_mbps: Double = 55.0
    public var multi_flow_dl_mbps: Double = 110.0
    public var burst_dl_mbps: Double = 140.0
    public var peak_dl_p10_mbps: Double = 70.0
    public var offpeak_dl_p10_mbps: Double = 90.0
    // latency / jitter / loss process
    public var rtt_near_p50_ms: Double = 38.0
    public var rtt_near_p95_ms: Double = 55.0
    public var rtt_near_p99_ms: Double = 80.0
    public var rtt_far_p50_ms: Double = 145.0
    public var ideal_near_ms: Double = 30.0
    public var ideal_far_ms: Double = 125.0
    public var loaded_rtt_p95_ms: Double = 95.0
    public var idle_rtt_p95_ms: Double = 55.0
    public var jitter_p95_ms: Double = 4.0
    public var spike_rate_per_min: Double = 0.4
    public var spike_mean_duration_s: Double = 0.8
    public var udp_loss_percent: Double = 0.08
    public var tcp_retrans_percent: Double = 0.4
    public var burst_loss_conditional: Double = 0.08
    public var max_burst_length: Double = 2.0
    public var reordering_percent: Double = 0.05
    // reliability
    public var tls_success_rate: Double = 0.995
    public var http_success_rate: Double = 0.99
    public var tcp_connect_success_rate: Double = 0.995
    public var reset_rate_percent: Double = 0.3
    public var timeout_rate_percent: Double = 0.4
    public var outage_minutes_per_day: Double = 2.0
    public var disconnects_per_day: Double = 0.2
    // gaming / realtime
    public var game_rtt_p50_ms: Double = 42.0
    public var game_rtt_p95_ms: Double = 60.0
    public var game_jitter_ms: Double = 3.5
    public var game_loss_percent: Double = 0.06
    public var game_burst_conditional: Double = 0.07
    public var nat_type: String = "moderate"
    public var inbound_port_success_rate: Double = 0.8
    // web / video experience
    public var ttfb_p75_ms: Double = 320.0
    public var page_load_p75_s: Double = 2.6
    public var video_startup_s: Double = 1.1
    public var rebuffer_ratio: Double = 0.004
    // compatibility
    public var ipv6_success_rate: Double = 0.95
    public var ipv6_latency_ratio: Double = 1.05
    public var mtu_blackhole_rate: Double = 0.0
    public var fragmentation_success_rate: Double = 0.98
    // honesty
    public var advertised_dl_mbps: Double = 100.0
    public var advertised_ul_mbps: Double = 40.0
    public var speedtest_dl_mbps: Double = 115.0
    public var neutral_dl_mbps: Double = 100.0
    public var worst_category_speed_ratio: Double = 0.9
    // temporal behaviour
    public var diurnal_cv: Double = 0.16
    public var worst_hour_factor: Double = 0.78
    // evidence volume
    public var n_censorship_probes: Double = 240.0
    public var n_dns_probes: Double = 300.0
    public var n_latency_samples: Double = 600.0
    public var n_sessions: Double = 14.0
    public var endpoint_diversity: Double = 0.85
    public var inconclusive_fraction: Double = 0.03

    public init() {}
}

// MARK: - Validation (clamp fractions/rates, reject negatives and impossible values)

public enum DISValidationError: Error, LocalizedError, Equatable {
    case nonFinite(String)
    case negative(String)
    case impossible(String)

    public var errorDescription: String? {
        switch self {
        case .nonFinite(let f): return "Field \(f) is not a finite number."
        case .negative(let f): return "Field \(f) cannot be negative."
        case .impossible(let f): return "Field \(f) has an impossible value."
        }
    }
}

extension DISRaw {
    /// Fraction / rate fields that the algorithm expects in 0..1. They are clamped on ingest.
    static let fractionFields: [String] = [
        "dns_success_rate", "dns_poisoned_fraction", "dns_nxdomain_lie_fraction", "dns_hijack_fraction",
        "dns_resolver_consistency", "doh_success_rate", "dot_success_rate",
        "core_blocked_fraction", "worst_category_blocked_fraction", "control_failure_fraction",
        "sni_rst_rate", "ip_block_rate", "blockpage_rate", "throttled_service_fraction",
        "wireguard_success", "openvpn_udp_success", "openvpn_tcp_success", "ikev2_success", "quic_success",
        "udp_port_open_fraction", "tcp_port_open_fraction",
        "burst_loss_conditional", "tls_success_rate", "http_success_rate", "tcp_connect_success_rate",
        "game_burst_conditional", "inbound_port_success_rate", "rebuffer_ratio",
        "ipv6_success_rate", "mtu_blackhole_rate", "fragmentation_success_rate",
        "worst_category_speed_ratio", "worst_hour_factor",
        "endpoint_diversity", "inconclusive_fraction"
    ]

    /// Percentage fields that must sit in 0...100. Clamped on ingest.
    static let percentFields: [String] = [
        "gateway_loss_percent", "udp_loss_percent", "tcp_retrans_percent", "reset_rate_percent",
        "timeout_rate_percent", "game_loss_percent", "reordering_percent"
    ]

    static let validNAT = ["open", "moderate", "strict", "cgnat", "blocked"]

    /// Validates Raw on ingest. Rejects negative / non-finite values, clamps fractions and rates.
    public func validated() throws -> DISRaw {
        let numeric: [(String, Double)] = [
            ("gateway_rtt_p95_ms", gateway_rtt_p95_ms), ("gateway_loss_percent", gateway_loss_percent),
            ("dns_success_rate", dns_success_rate), ("dns_rtt_p50_ms", dns_rtt_p50_ms), ("dns_rtt_p95_ms", dns_rtt_p95_ms),
            ("dns_poisoned_fraction", dns_poisoned_fraction), ("dns_nxdomain_lie_fraction", dns_nxdomain_lie_fraction),
            ("dns_hijack_fraction", dns_hijack_fraction), ("dns_resolver_consistency", dns_resolver_consistency),
            ("doh_success_rate", doh_success_rate), ("dot_success_rate", dot_success_rate),
            ("core_blocked_fraction", core_blocked_fraction), ("worst_category_blocked_fraction", worst_category_blocked_fraction),
            ("control_failure_fraction", control_failure_fraction), ("sni_rst_rate", sni_rst_rate), ("ip_block_rate", ip_block_rate),
            ("blockpage_rate", blockpage_rate), ("throttled_service_fraction", throttled_service_fraction),
            ("wireguard_success", wireguard_success), ("openvpn_udp_success", openvpn_udp_success), ("openvpn_tcp_success", openvpn_tcp_success),
            ("ikev2_success", ikev2_success), ("quic_success", quic_success), ("udp_port_open_fraction", udp_port_open_fraction),
            ("tcp_port_open_fraction", tcp_port_open_fraction), ("dl_intl_p10_mbps", dl_intl_p10_mbps), ("dl_intl_median_mbps", dl_intl_median_mbps),
            ("dl_domestic_p10_mbps", dl_domestic_p10_mbps), ("ul_intl_p10_mbps", ul_intl_p10_mbps), ("single_flow_dl_mbps", single_flow_dl_mbps),
            ("multi_flow_dl_mbps", multi_flow_dl_mbps), ("burst_dl_mbps", burst_dl_mbps), ("peak_dl_p10_mbps", peak_dl_p10_mbps),
            ("offpeak_dl_p10_mbps", offpeak_dl_p10_mbps), ("rtt_near_p50_ms", rtt_near_p50_ms), ("rtt_near_p95_ms", rtt_near_p95_ms),
            ("rtt_near_p99_ms", rtt_near_p99_ms), ("rtt_far_p50_ms", rtt_far_p50_ms), ("ideal_near_ms", ideal_near_ms),
            ("ideal_far_ms", ideal_far_ms), ("loaded_rtt_p95_ms", loaded_rtt_p95_ms), ("idle_rtt_p95_ms", idle_rtt_p95_ms),
            ("jitter_p95_ms", jitter_p95_ms), ("spike_rate_per_min", spike_rate_per_min), ("spike_mean_duration_s", spike_mean_duration_s),
            ("udp_loss_percent", udp_loss_percent), ("tcp_retrans_percent", tcp_retrans_percent), ("burst_loss_conditional", burst_loss_conditional),
            ("max_burst_length", max_burst_length), ("reordering_percent", reordering_percent), ("tls_success_rate", tls_success_rate),
            ("http_success_rate", http_success_rate), ("tcp_connect_success_rate", tcp_connect_success_rate), ("reset_rate_percent", reset_rate_percent),
            ("timeout_rate_percent", timeout_rate_percent), ("outage_minutes_per_day", outage_minutes_per_day), ("disconnects_per_day", disconnects_per_day),
            ("game_rtt_p50_ms", game_rtt_p50_ms), ("game_rtt_p95_ms", game_rtt_p95_ms), ("game_jitter_ms", game_jitter_ms),
            ("game_loss_percent", game_loss_percent), ("game_burst_conditional", game_burst_conditional), ("inbound_port_success_rate", inbound_port_success_rate),
            ("ttfb_p75_ms", ttfb_p75_ms), ("page_load_p75_s", page_load_p75_s), ("video_startup_s", video_startup_s), ("rebuffer_ratio", rebuffer_ratio),
            ("ipv6_success_rate", ipv6_success_rate), ("ipv6_latency_ratio", ipv6_latency_ratio), ("mtu_blackhole_rate", mtu_blackhole_rate),
            ("fragmentation_success_rate", fragmentation_success_rate), ("advertised_dl_mbps", advertised_dl_mbps), ("advertised_ul_mbps", advertised_ul_mbps),
            ("speedtest_dl_mbps", speedtest_dl_mbps), ("neutral_dl_mbps", neutral_dl_mbps), ("worst_category_speed_ratio", worst_category_speed_ratio),
            ("diurnal_cv", diurnal_cv), ("worst_hour_factor", worst_hour_factor), ("n_censorship_probes", n_censorship_probes),
            ("n_dns_probes", n_dns_probes), ("n_latency_samples", n_latency_samples), ("n_sessions", n_sessions),
            ("endpoint_diversity", endpoint_diversity), ("inconclusive_fraction", inconclusive_fraction), ("rtt_ideal", ideal_near_ms)
        ]
        for (name, v) in numeric {
            if !v.isFinite { throw DISValidationError.nonFinite(name) }
            if v < 0 { throw DISValidationError.negative(name) }
        }
        if !DISRaw.validNAT.contains(nat_type) { throw DISValidationError.impossible("nat_type") }
        if ideal_near_ms <= 0 { throw DISValidationError.impossible("ideal_near_ms") }
        if ideal_far_ms <= 0 { throw DISValidationError.impossible("ideal_far_ms") }
        if advertised_dl_mbps <= 0 { throw DISValidationError.impossible("advertised_dl_mbps") }
        if advertised_ul_mbps <= 0 { throw DISValidationError.impossible("advertised_ul_mbps") }

        var out = self
        // Clamp fractions / rates to 0..1 and percentages to 0..100 through reflection-free setters.
        let frac = Dictionary(uniqueKeysWithValues: Self.fractionFields.map { ($0, value(for: $0, in: self)) })
        let pct = Dictionary(uniqueKeysWithValues: Self.percentFields.map { ($0, value(for: $0, in: self)) })
        for (k, v) in frac { out.set(k, disClamp(v)) }
        for (k, v) in pct { out.set(k, max(0, min(100, v))) }
        return out
    }

    private func value(for key: String, in r: DISRaw) -> Double {
        switch key {
        case "dns_success_rate": return r.dns_success_rate
        case "dns_poisoned_fraction": return r.dns_poisoned_fraction
        case "dns_nxdomain_lie_fraction": return r.dns_nxdomain_lie_fraction
        case "dns_hijack_fraction": return r.dns_hijack_fraction
        case "dns_resolver_consistency": return r.dns_resolver_consistency
        case "doh_success_rate": return r.doh_success_rate
        case "dot_success_rate": return r.dot_success_rate
        case "core_blocked_fraction": return r.core_blocked_fraction
        case "worst_category_blocked_fraction": return r.worst_category_blocked_fraction
        case "control_failure_fraction": return r.control_failure_fraction
        case "sni_rst_rate": return r.sni_rst_rate
        case "ip_block_rate": return r.ip_block_rate
        case "blockpage_rate": return r.blockpage_rate
        case "throttled_service_fraction": return r.throttled_service_fraction
        case "wireguard_success": return r.wireguard_success
        case "openvpn_udp_success": return r.openvpn_udp_success
        case "openvpn_tcp_success": return r.openvpn_tcp_success
        case "ikev2_success": return r.ikev2_success
        case "quic_success": return r.quic_success
        case "udp_port_open_fraction": return r.udp_port_open_fraction
        case "tcp_port_open_fraction": return r.tcp_port_open_fraction
        case "burst_loss_conditional": return r.burst_loss_conditional
        case "tls_success_rate": return r.tls_success_rate
        case "http_success_rate": return r.http_success_rate
        case "tcp_connect_success_rate": return r.tcp_connect_success_rate
        case "game_burst_conditional": return r.game_burst_conditional
        case "inbound_port_success_rate": return r.inbound_port_success_rate
        case "rebuffer_ratio": return r.rebuffer_ratio
        case "ipv6_success_rate": return r.ipv6_success_rate
        case "mtu_blackhole_rate": return r.mtu_blackhole_rate
        case "fragmentation_success_rate": return r.fragmentation_success_rate
        case "worst_category_speed_ratio": return r.worst_category_speed_ratio
        case "worst_hour_factor": return r.worst_hour_factor
        case "endpoint_diversity": return r.endpoint_diversity
        case "inconclusive_fraction": return r.inconclusive_fraction
        case "gateway_loss_percent": return r.gateway_loss_percent
        case "udp_loss_percent": return r.udp_loss_percent
        case "tcp_retrans_percent": return r.tcp_retrans_percent
        case "reset_rate_percent": return r.reset_rate_percent
        case "timeout_rate_percent": return r.timeout_rate_percent
        case "game_loss_percent": return r.game_loss_percent
        case "reordering_percent": return r.reordering_percent
        default: return 0
        }
    }

    private mutating func set(_ key: String, _ v: Double) {
        switch key {
        case "dns_success_rate": dns_success_rate = v
        case "dns_poisoned_fraction": dns_poisoned_fraction = v
        case "dns_nxdomain_lie_fraction": dns_nxdomain_lie_fraction = v
        case "dns_hijack_fraction": dns_hijack_fraction = v
        case "dns_resolver_consistency": dns_resolver_consistency = v
        case "doh_success_rate": doh_success_rate = v
        case "dot_success_rate": dot_success_rate = v
        case "core_blocked_fraction": core_blocked_fraction = v
        case "worst_category_blocked_fraction": worst_category_blocked_fraction = v
        case "control_failure_fraction": control_failure_fraction = v
        case "sni_rst_rate": sni_rst_rate = v
        case "ip_block_rate": ip_block_rate = v
        case "blockpage_rate": blockpage_rate = v
        case "throttled_service_fraction": throttled_service_fraction = v
        case "wireguard_success": wireguard_success = v
        case "openvpn_udp_success": openvpn_udp_success = v
        case "openvpn_tcp_success": openvpn_tcp_success = v
        case "ikev2_success": ikev2_success = v
        case "quic_success": quic_success = v
        case "udp_port_open_fraction": udp_port_open_fraction = v
        case "tcp_port_open_fraction": tcp_port_open_fraction = v
        case "burst_loss_conditional": burst_loss_conditional = v
        case "tls_success_rate": tls_success_rate = v
        case "http_success_rate": http_success_rate = v
        case "tcp_connect_success_rate": tcp_connect_success_rate = v
        case "game_burst_conditional": game_burst_conditional = v
        case "inbound_port_success_rate": inbound_port_success_rate = v
        case "rebuffer_ratio": rebuffer_ratio = v
        case "ipv6_success_rate": ipv6_success_rate = v
        case "mtu_blackhole_rate": mtu_blackhole_rate = v
        case "fragmentation_success_rate": fragmentation_success_rate = v
        case "worst_category_speed_ratio": worst_category_speed_ratio = v
        case "worst_hour_factor": worst_hour_factor = v
        case "endpoint_diversity": endpoint_diversity = v
        case "inconclusive_fraction": inconclusive_fraction = v
        case "gateway_loss_percent": gateway_loss_percent = v
        case "udp_loss_percent": udp_loss_percent = v
        case "tcp_retrans_percent": tcp_retrans_percent = v
        case "reset_rate_percent": reset_rate_percent = v
        case "timeout_rate_percent": timeout_rate_percent = v
        case "game_loss_percent": game_loss_percent = v
        case "reordering_percent": reordering_percent = v
        default: break
        }
    }
}

// MARK: - Sub-indices, pillars, interactions, caps, result

public let DIS_NAT_SCORE: [String: Double] = [
    "open": 1.0, "moderate": 0.75, "strict": 0.4, "cgnat": 0.25, "blocked": 0.05
]

public func disConfidence(_ r: DISRaw) -> Double {
    let parts: [Double] = [
        1 - exp(-r.n_censorship_probes / 120),
        1 - exp(-r.n_dns_probes / 150),
        1 - exp(-r.n_latency_samples / 300),
        1 - exp(-r.n_sessions / 8),
        disClamp(r.endpoint_diversity),
        disClamp(1 - r.inconclusive_fraction * 2)
    ]
    return disClamp(disPowerMean(parts.map { ($0, 1.0) }, p: -1.5))
}

public func disSubindices(_ r: DISRaw) -> [String: Double] {
    // Attribution: strip the local link's share before judging the provider.
    let providerJitter = sqrt(max(0.0, r.jitter_p95_ms * r.jitter_p95_ms - pow(0.5 * r.gateway_rtt_p95_ms, 2)))
    let providerLoss = 100 * disClamp(1 - (1 - r.udp_loss_percent / 100) / max(DIS_EPS, 1 - r.gateway_loss_percent / 100))
    // Excess censorship above baseline internet noise.
    let excessBlocked = disClamp((r.core_blocked_fraction - r.control_failure_fraction) / max(DIS_EPS, 1 - r.control_failure_fraction))
    let excessWorstCat = disClamp((r.worst_category_blocked_fraction - r.control_failure_fraction) / max(DIS_EPS, 1 - r.control_failure_fraction))
    let n = r.n_censorship_probes
    let protocolRates = [r.wireguard_success, r.openvpn_udp_success, r.openvpn_tcp_success, r.ikev2_success, r.quic_success]
    let protocolBlocked = 1 - protocolRates.reduce(0, +) / Double(protocolRates.count)

    var s: [String: Double] = [:]
    // FREEDOM
    s["service_access"] = disAgg([
        (uBadFraction(excessBlocked, 2.2), 0.62),
        (uBadFraction(excessWorstCat, 1.3), 0.18),
        (disStrictRate(1 - r.core_blocked_fraction, n), 0.20)])
    s["dns_integrity"] = disAgg([
        (uBadFraction(r.dns_poisoned_fraction, 3.0), 0.34),
        (uBadFraction(r.dns_nxdomain_lie_fraction, 2.0), 0.16),
        (uBadFraction(r.dns_hijack_fraction, 3.0), 0.20),
        (pow(disStrictRate(r.dns_success_rate, r.n_dns_probes), 1.5), 0.15),
        (pow(r.dns_resolver_consistency, 2), 0.15)])
    s["protocol_freedom"] = disAgg(
        protocolRates.map { (pow(disStrictRate($0, 60), 1.2), 1.0) }
        + [(pow(r.udp_port_open_fraction, 1.3), 0.7),
           (pow(r.tcp_port_open_fraction, 1.3), 0.5)])
    s["encrypted_transport"] = disAgg([
        (pow(disStrictRate(r.doh_success_rate, 80), 1.4), 0.4),
        (pow(disStrictRate(r.dot_success_rate, 80), 1.4), 0.3),
        (pow(disStrictRate(r.quic_success, 80), 1.2), 0.3)])
    s["censorship_severity"] = disAgg([
        (uBadFraction(r.sni_rst_rate, 1.8), 0.3),
        (uBadFraction(r.ip_block_rate, 1.8), 0.3),
        (uBadFraction(r.blockpage_rate, 2.5), 0.2),
        (uBadFraction(r.throttled_service_fraction, 1.5), 0.2)])
    // PERFORMANCE
    s["intl_download"] = disAgg([
        (uSpeed(r.dl_intl_p10_mbps, 300), 0.65),
        (uSpeed(r.dl_intl_median_mbps, 350), 0.35)])
    s["upload"] = uSpeed(r.ul_intl_p10_mbps, 150)
    s["domestic_download"] = uSpeed(r.dl_domestic_p10_mbps, 500)
    s["latency_route"] = disAgg([
        (uLatency(r.rtt_near_p50_ms), 0.3),
        (uLatency(r.rtt_near_p95_ms, ideal: 35, worst: 320), 0.25),
        (uRouteRatio(r.rtt_near_p50_ms / r.ideal_near_ms), 0.25),
        (uRouteRatio(r.rtt_far_p50_ms / r.ideal_far_ms), 0.2)])
    s["loaded_latency"] = disAgg([
        (exp(-max(0.0, r.loaded_rtt_p95_ms - r.idle_rtt_p95_ms) / 100), 0.65),
        (uLatency(r.loaded_rtt_p95_ms, ideal: 45, worst: 450), 0.35)])
    s["single_flow"] = uSpeed(r.single_flow_dl_mbps, 200)
    s["web_video"] = disAgg([
        (uLatency(r.ttfb_p75_ms, ideal: 120, worst: 2500), 0.3),
        (uLatency(r.page_load_p75_s * 1000, ideal: 1500, worst: 15000), 0.3),
        (exp(-r.video_startup_s / 2), 0.2),
        (exp(-r.rebuffer_ratio / 0.02), 0.2)])
    s["dns_speed"] = disAgg([
        (uLatency(r.dns_rtt_p50_ms, ideal: 8, worst: 200), 0.55),
        (uLatency(r.dns_rtt_p95_ms, ideal: 20, worst: 500), 0.45)])
    // STABILITY
    s["loss_process"] = disAgg([
        (uLoss(providerLoss), 0.45),
        (exp(-r.burst_loss_conditional / 0.25), 0.25),
        (exp(-max(0.0, r.max_burst_length - 1) / 4), 0.15),
        (uError(r.tcp_retrans_percent, scale: 1.5), 0.1),
        (uError(r.reordering_percent, scale: 0.5), 0.05)])
    s["jitter_spikes"] = disAgg([
        (uJitter(providerJitter), 0.45),
        (exp(-r.spike_rate_per_min / 2), 0.3),
        (exp(-r.spike_mean_duration_s / 2), 0.15),
        (uLatency(r.rtt_near_p99_ms, ideal: 50, worst: 600), 0.1)])
    let success = min(r.tls_success_rate, r.http_success_rate, r.tcp_connect_success_rate)
    s["connection_reliability"] = disAgg([
        (pow(disStrictRate(success, 400), 2), 0.45),
        (uError(r.reset_rate_percent, scale: 1.5), 0.3),
        (uError(r.timeout_rate_percent, scale: 1.5), 0.25)])
    s["temporal_consistency"] = disAgg([
        (uGoodRatio(r.peak_dl_p10_mbps / max(DIS_EPS, r.offpeak_dl_p10_mbps), 1.4), 0.4),
        (exp(-r.diurnal_cv / 0.35), 0.3),
        (uGoodRatio(r.worst_hour_factor, 1.3), 0.3)])
    s["outage"] = disAgg([
        (exp(-r.outage_minutes_per_day / 30), 0.6),
        (exp(-r.disconnects_per_day / 3), 0.4)])
    s["compatibility"] = disAgg([
        (pow(disStrictRate(r.ipv6_success_rate, 100), 1.2), 0.35),
        (uRouteRatio(r.ipv6_latency_ratio), 0.2),
        (uBadFraction(r.mtu_blackhole_rate, 2.0), 0.25),
        (pow(r.fragmentation_success_rate, 1.5), 0.2)])
    // GAMING
    s["game_latency"] = disAgg([
        (uLatency(r.game_rtt_p50_ms, ideal: 20, worst: 220), 0.55),
        (uLatency(r.game_rtt_p95_ms, ideal: 30, worst: 320), 0.45)])
    s["game_loss_burst"] = disAgg([
        (uLoss(r.game_loss_percent), 0.55),
        (exp(-r.game_burst_conditional / 0.22), 0.45)])
    s["game_jitter"] = uJitter(r.game_jitter_ms)
    s["nat_ports"] = disAgg([
        (DIS_NAT_SCORE[r.nat_type] ?? 0.4, 0.6),
        (pow(r.inbound_port_success_rate, 1.3), 0.4)])
    // HONESTY
    s["advertised_delivery"] = disAgg([
        (uGoodRatio(r.dl_domestic_p10_mbps / max(DIS_EPS, r.advertised_dl_mbps), 1.3), 0.45),
        (uGoodRatio(r.dl_intl_median_mbps / max(DIS_EPS, r.advertised_dl_mbps), 1.3), 0.35),
        (uGoodRatio(r.ul_intl_p10_mbps / max(DIS_EPS, r.advertised_ul_mbps), 1.3), 0.20)])
    s["speedtest_inflation"] = uGoodRatio(r.neutral_dl_mbps / max(DIS_EPS, r.speedtest_dl_mbps), 1.5)
    s["discrimination"] = uGoodRatio(r.worst_category_speed_ratio, 0.8)
    s["burst_trick"] = disAgg([
        (uGoodRatio(r.dl_intl_p10_mbps / max(DIS_EPS, r.burst_dl_mbps), 1.2), 0.55),
        (uGoodRatio(r.single_flow_dl_mbps / max(DIS_EPS, r.multi_flow_dl_mbps), 0.9), 0.45)])
    s["_protocol_blocked"] = protocolBlocked
    s["_excess_blocked"] = excessBlocked
    s["_provider_loss"] = providerLoss
    s["_success"] = success
    return s
}

public let DIS_PILLAR_MAP: [(String, [(String, Double)])] = [
    ("freedom", [("service_access", 0.34), ("dns_integrity", 0.18), ("protocol_freedom", 0.18), ("encrypted_transport", 0.12), ("censorship_severity", 0.18)]),
    ("performance", [("intl_download", 0.24), ("upload", 0.13), ("latency_route", 0.17), ("loaded_latency", 0.11), ("single_flow", 0.09), ("domestic_download", 0.05), ("web_video", 0.13), ("dns_speed", 0.08)]),
    ("stability", [("loss_process", 0.22), ("jitter_spikes", 0.16), ("connection_reliability", 0.22), ("temporal_consistency", 0.16), ("outage", 0.12), ("compatibility", 0.12)]),
    ("gaming", [("game_latency", 0.28), ("game_loss_burst", 0.32), ("game_jitter", 0.24), ("nat_ports", 0.16)]),
    ("honesty", [("advertised_delivery", 0.34), ("speedtest_inflation", 0.30), ("discrimination", 0.22), ("burst_trick", 0.14)])
]

public func disInteractions(_ r: DISRaw, _ s: [String: Double]) -> [(String, Double)] {
    var out: [(String, Double)] = []
    out.append(("censorship × DNS poisoning",
                1 - 0.10 * sqrt((s["_excess_blocked"] ?? 0) * min(1.0, r.dns_poisoned_fraction * 4))))
    out.append(("loss × jitter (realtime death)",
                1 - 0.08 * (1 - (s["game_loss_burst"] ?? 0)) * (1 - (s["game_jitter"] ?? 0))))
    out.append(("bufferbloat × weak upload",
                1 - 0.06 * (1 - (s["loaded_latency"] ?? 0)) * (1 - (s["upload"] ?? 0))))
    out.append(("peak collapse × advertised gap",
                1 - 0.07 * (1 - (s["temporal_consistency"] ?? 0)) * (1 - (s["advertised_delivery"] ?? 0))))
    out.append(("throttling × blocking",
                1 - 0.07 * r.throttled_service_fraction * min(1.0, (s["_excess_blocked"] ?? 0) * 2)))
    out.append(("bad routing × loss",
                1 - 0.06 * (1 - (s["latency_route"] ?? 0)) * (1 - (s["loss_process"] ?? 0))))
    return out
}

public struct DISCaps: Codable, Equatable, Hashable {
    public var cap: Double
    public var label: String
}

public func disCaps(_ r: DISRaw, _ s: [String: Double], _ conf: Double) -> [DISCaps] {
    let ev = 0.35 + 0.65 * conf
    var rawCaps: [(Double, String)] = []
    func ramp(_ x: Double, _ lo: Double, _ hi: Double, _ capLo: Double, _ capHi: Double, _ label: String) {
        if x > lo {
            let t = disClamp((x - lo) / (hi - lo))
            rawCaps.append((capLo + t * (capHi - capLo), label))
        }
    }
    if r.whitelist_mode { rawCaps.append((19, "Whitelist mode")) }
    if r.tls_mitm_confirmed { rawCaps.append((24, "TLS interception confirmed")) }
    ramp(r.dns_poisoned_fraction, 0.10, 0.30, 39, 24, "DNS poisoning")
    ramp(s["_excess_blocked"] ?? 0, 0.30, 0.60, 44, 29, "Core-service blocking")
    ramp(s["_protocol_blocked"] ?? 0, 0.55, 0.85, 44, 30, "VPN/protocol blocking")
    ramp(s["_provider_loss"] ?? 0, 3, 5, 39, 29, "Packet loss")
    if (s["_success"] ?? 1) < 0.80 { rawCaps.append((39, "Connections fail constantly")) }
    ramp(r.speedtest_dl_mbps / max(DIS_EPS, r.neutral_dl_mbps), 2.5, 4, 54, 44, "Speed-test prioritisation")
    ramp(r.loaded_rtt_p95_ms - r.idle_rtt_p95_ms, 300, 600, 49, 39, "Extreme bufferbloat")
    return rawCaps.map { DISCaps(cap: 100 - (100 - $0.0) * ev, label: $0.1) }
}

public struct DISResult: Codable, Equatable {
    public var score: Double
    public var interval: [Double]          // [low, high]
    public var confidence: Double
    public var pillars: [String: Double]
    public var subindices: [String: Double]
    public var interaction_factor: Double
    public var applied_caps: [DISCaps]
    public var penalty_waterfall: [String: Double]
    public var cap_penalty_points: Double
    public var verdict: String
    public var flags: [String]

    public var intervalLow: Double { interval.first ?? 0 }
    public var intervalHigh: Double { interval.count > 1 ? interval[1] : 100 }
}

public func disVerdict(_ score: Double) -> String {
    let bands: [(Double, String)] = [
        (90, "Free & excellent — rare"), (80, "Excellent"), (70, "Good"),
        (60, "Usable, with real flaws"), (50, "Compromised"), (40, "Bad"),
        (30, "Heavily restricted or unstable"), (20, "Near-broken"),
        (10, "Caged network"), (0, "Shutdown / hostile network")
    ]
    return bands.first(where: { score >= $0.0 })?.1 ?? "Shutdown / hostile network"
}

private func disScoreInternal(_ r: DISRaw, pillarOverride: [String: Double]? = nil, applyCaps: Bool = true) -> DISResult {
    let s = disSubindices(r)
    var pillars: [String: Double] = [:]
    for (name, members) in DIS_PILLAR_MAP {
        pillars[name] = disAgg(members.map { (s[$0.0] ?? 0, $0.1) })
    }
    if let pillarOverride {
        for (k, v) in pillarOverride { pillars[k] = v }
    }
    let conf = disConfidence(r)
    let inter = disInteractions(r, s)
    let interFactor = max(0.85, inter.reduce(1.0) { $0 * $1.1 })
    // Soft floor before the harmonic mean.
    let effective = pillars.mapValues { 0.05 + 0.95 * $0 }
    let base = disPowerMean(DIS_PILLAR_WEIGHTS.map { (effective[$0.0] ?? 0, $0.1) }, p: -1.0)
    let weakest = pillars.values.min() ?? 0
    let preCap = 100 * base * (0.92 + 0.08 * weakest) * interFactor
    let applied = disCaps(r, s, conf)
    let capped = applyCaps ? min(preCap, applied.map { $0.cap }.min() ?? preCap) : preCap
    // Uncertainty: thin evidence costs points and widens the interval.
    let halfWidth = 1.5 + 11 * (1 - conf) + 6 * r.inconclusive_fraction
    let score = disClamp(capped - 2.5 * (1 - conf), 0, 100)
    var flags: [String] = []
    if r.dns_poisoned_fraction > 0.02 { flags.append("DNS POISONING") }
    if r.sni_rst_rate > 0.05 { flags.append("SNI BLOCKING") }
    if (s["_protocol_blocked"] ?? 0) > 0.4 { flags.append("VPN PROTOCOLS BLOCKED") }
    if r.speedtest_dl_mbps / max(DIS_EPS, r.neutral_dl_mbps) > 1.8 { flags.append("FAKE SPEED") }
    if r.loaded_rtt_p95_ms - r.idle_rtt_p95_ms > 150 { flags.append("BUFFERBLOAT") }
    if r.peak_dl_p10_mbps / max(DIS_EPS, r.offpeak_dl_p10_mbps) < 0.55 { flags.append("PEAK-HOUR COLLAPSE") }
    if r.nat_type == "cgnat" { flags.append("CGNAT") }
    if r.ipv6_success_rate < 0.3 { flags.append("IPV6 BROKEN") }
    if r.whitelist_mode { flags.append("WHITELIST MODE") }
    if r.gateway_loss_percent > 0.5 || r.gateway_rtt_p95_ms > 25 { flags.append("LOCAL BOTTLENECK") }

    var roundedPillars: [String: Double] = [:]
    for (k, v) in pillars { roundedPillars[k] = disRound(v, 3) }
    var roundedSubs: [String: Double] = [:]
    for (k, v) in s where !k.hasPrefix("_") { roundedSubs[k] = disRound(v, 3) }
    return DISResult(
        score: disRound(score, 2),
        interval: [disRound(max(0, score - halfWidth), 1), disRound(min(100, score + halfWidth), 1)],
        confidence: disRound(conf, 3),
        pillars: roundedPillars,
        subindices: roundedSubs,
        interaction_factor: disRound(interFactor, 4),
        applied_caps: applied.map { DISCaps(cap: disRound($0.cap, 1), label: $0.label) },
        penalty_waterfall: [:],
        cap_penalty_points: disRound(max(0.0, preCap - capped), 2),
        verdict: disVerdict(score),
        flags: flags)
}

/// Computes the full Dove Internet Score: score, interval, pillars, sub-indices,
/// interactions, caps, flags and the penalty waterfall.
public func disDoveScore(_ r: DISRaw) -> DISResult {
    var result = disScoreInternal(r)
    // Penalty waterfall on the pre-cap score (caps reported separately):
    // DIS points recovered if that pillar were perfect.
    let uncapped = disScoreInternal(r, applyCaps: false)
    var waterfall: [String: Double] = [:]
    for (name, _) in DIS_PILLAR_WEIGHTS {
        let perfect = disScoreInternal(r, pillarOverride: [name: 1.0], applyCaps: false)
        waterfall[name] = disRound(max(0.0, perfect.score - uncapped.score), 2)
    }
    result.penalty_waterfall = waterfall
    return result
}

// MARK: - Provider score (30-day truth)

public func disProviderScore(sessionScores: [Double], peakHourScores: [Double], daysObserved: Double) -> [String: Double] {
    let median = disPercentile(sessionScores, 0.5)
    let p20 = disPercentile(sessionScores, 0.2)
    let es20 = disCvarWorst(sessionScores, tail: 0.2)
    let peak = peakHourScores.isEmpty ? median : disPercentile(peakHourScores, 0.5)
    let n = sessionScores.count
    let first = Array(sessionScores.prefix(n / 2))
    let second = Array(sessionScores.suffix(from: n / 2))
    let firstHalf = first.isEmpty ? sessionScores : first
    let secondHalf = second.isEmpty ? sessionScores : second
    let trend = disPercentile(secondHalf, 0.5) - disPercentile(firstHalf, 0.5)
    let lMedian: Double = 0.40 * log(max(1, median))
    let lP20: Double = 0.25 * log(max(1, p20))
    let lES20: Double = 0.20 * log(max(1, es20))
    let lPeak: Double = 0.15 * log(max(1, peak))
    let raw = exp(lMedian + lP20 + lES20 + lPeak)
    let evidence = disClamp(1 - exp(-Double(n) / 60)) * disClamp(daysObserved / 30)
    let score = raw * (0.92 + 0.08 * evidence) + disClamp(trend, -5, 5) * 0.15
    return [
        "provider_dis": disRound(disClamp(score, 0, 100), 2),
        "median": disRound(median, 1),
        "p20": disRound(p20, 1),
        "expected_shortfall_20": disRound(es20, 1),
        "peak_median": disRound(peak, 1),
        "trend_points": disRound(trend, 1),
        "evidence": disRound(evidence, 3)
    ]
}

// MARK: - Calibration scenarios (shared by app and tests)

public enum DISScenarios {
    public static func idealFibre() -> DISRaw {
        var r = DISRaw()
        r.dl_intl_p10_mbps = 420; r.dl_intl_median_mbps = 480; r.dl_domestic_p10_mbps = 700
        r.ul_intl_p10_mbps = 380; r.single_flow_dl_mbps = 350; r.multi_flow_dl_mbps = 480
        r.burst_dl_mbps = 460; r.peak_dl_p10_mbps = 400; r.offpeak_dl_p10_mbps = 440
        r.advertised_dl_mbps = 450; r.advertised_ul_mbps = 400
        r.speedtest_dl_mbps = 460; r.neutral_dl_mbps = 455
        r.rtt_near_p50_ms = 12; r.rtt_near_p95_ms = 16; r.rtt_near_p99_ms = 24
        r.ideal_near_ms = 10; r.rtt_far_p50_ms = 78; r.ideal_far_ms = 70
        r.loaded_rtt_p95_ms = 26; r.idle_rtt_p95_ms = 16; r.jitter_p95_ms = 0.8
        r.spike_rate_per_min = 0.05; r.udp_loss_percent = 0.005
        r.burst_loss_conditional = 0.02; r.game_rtt_p50_ms = 14; r.game_rtt_p95_ms = 19
        r.game_jitter_ms = 0.7; r.game_loss_percent = 0.004; r.nat_type = "open"
        r.inbound_port_success_rate = 0.98; r.ttfb_p75_ms = 90; r.page_load_p75_s = 0.9
        r.video_startup_s = 0.3; r.rebuffer_ratio = 0.0005; r.dns_rtt_p50_ms = 6
        r.dns_rtt_p95_ms = 14; r.diurnal_cv = 0.05; r.worst_hour_factor = 0.93
        r.outage_minutes_per_day = 0.2; r.disconnects_per_day = 0.0
        r.core_blocked_fraction = 0.0; r.worst_category_blocked_fraction = 0.0
        r.control_failure_fraction = 0.002; r.throttled_service_fraction = 0.0
        return r
    }

    public static func goodUncensored() -> DISRaw { DISRaw() }

    public static func fastButCensored() -> DISRaw {
        var r = DISRaw()
        r.core_blocked_fraction = 0.46; r.worst_category_blocked_fraction = 0.85
        r.sni_rst_rate = 0.38; r.ip_block_rate = 0.30; r.blockpage_rate = 0.22
        r.throttled_service_fraction = 0.35; r.dns_poisoned_fraction = 0.16
        r.dns_nxdomain_lie_fraction = 0.12; r.dns_hijack_fraction = 0.10
        r.dns_resolver_consistency = 0.62; r.doh_success_rate = 0.25
        r.dot_success_rate = 0.15; r.wireguard_success = 0.08
        r.openvpn_udp_success = 0.12; r.openvpn_tcp_success = 0.30
        r.ikev2_success = 0.05; r.quic_success = 0.35
        r.udp_port_open_fraction = 0.35; r.tcp_port_open_fraction = 0.7
        r.dl_intl_p10_mbps = 150; r.dl_intl_median_mbps = 190
        r.dl_domestic_p10_mbps = 320; r.ul_intl_p10_mbps = 60
        r.single_flow_dl_mbps = 90; r.multi_flow_dl_mbps = 190; r.burst_dl_mbps = 240
        r.peak_dl_p10_mbps = 95; r.offpeak_dl_p10_mbps = 170
        r.advertised_dl_mbps = 200; r.advertised_ul_mbps = 80
        r.speedtest_dl_mbps = 210; r.neutral_dl_mbps = 155
        r.worst_category_speed_ratio = 0.25; r.nat_type = "cgnat"
        r.inbound_port_success_rate = 0.1; r.ipv6_success_rate = 0.15
        return r
    }

    public static func slowButFree() -> DISRaw {
        var r = DISRaw()
        r.dl_intl_p10_mbps = 14; r.dl_intl_median_mbps = 18; r.dl_domestic_p10_mbps = 22
        r.ul_intl_p10_mbps = 5; r.single_flow_dl_mbps = 12; r.multi_flow_dl_mbps = 18
        r.burst_dl_mbps = 24; r.peak_dl_p10_mbps = 12; r.offpeak_dl_p10_mbps = 15
        r.advertised_dl_mbps = 16; r.advertised_ul_mbps = 6
        r.speedtest_dl_mbps = 17; r.neutral_dl_mbps = 16
        r.rtt_near_p50_ms = 55; r.rtt_near_p95_ms = 72; r.ideal_near_ms = 42
        r.game_rtt_p50_ms = 58; r.game_rtt_p95_ms = 80
        return r
    }

    public static func unstableCensoredMobile() -> DISRaw {
        var r = DISRaw()
        r.core_blocked_fraction = 0.38; r.worst_category_blocked_fraction = 0.8
        r.sni_rst_rate = 0.3; r.dns_poisoned_fraction = 0.12
        r.doh_success_rate = 0.3; r.wireguard_success = 0.15
        r.openvpn_udp_success = 0.2; r.ikev2_success = 0.1; r.quic_success = 0.4
        r.dl_intl_p10_mbps = 9; r.dl_intl_median_mbps = 28; r.dl_domestic_p10_mbps = 45
        r.ul_intl_p10_mbps = 4; r.single_flow_dl_mbps = 7; r.multi_flow_dl_mbps = 28
        r.burst_dl_mbps = 65; r.peak_dl_p10_mbps = 5; r.offpeak_dl_p10_mbps = 16
        r.advertised_dl_mbps = 100; r.advertised_ul_mbps = 30
        r.speedtest_dl_mbps = 58; r.neutral_dl_mbps = 24
        r.worst_category_speed_ratio = 0.3; r.jitter_p95_ms = 18
        r.spike_rate_per_min = 3.5; r.spike_mean_duration_s = 2.5
        r.udp_loss_percent = 1.4; r.burst_loss_conditional = 0.45
        r.max_burst_length = 7; r.tcp_retrans_percent = 3.2
        r.game_rtt_p50_ms = 95; r.game_rtt_p95_ms = 180; r.game_jitter_ms = 16
        r.game_loss_percent = 1.6; r.game_burst_conditional = 0.5
        r.nat_type = "cgnat"; r.inbound_port_success_rate = 0.05
        r.loaded_rtt_p95_ms = 420; r.idle_rtt_p95_ms = 110
        r.outage_minutes_per_day = 25; r.disconnects_per_day = 4
        r.diurnal_cv = 0.55; r.worst_hour_factor = 0.35; r.ipv6_success_rate = 0.2
        return r
    }

    public static func fakeSpeedProvider() -> DISRaw {
        var r = DISRaw()
        r.dl_intl_p10_mbps = 38; r.dl_intl_median_mbps = 55; r.dl_domestic_p10_mbps = 260
        r.ul_intl_p10_mbps = 12; r.single_flow_dl_mbps = 18; r.multi_flow_dl_mbps = 70
        r.burst_dl_mbps = 190; r.peak_dl_p10_mbps = 30; r.offpeak_dl_p10_mbps = 48
        r.advertised_dl_mbps = 200; r.advertised_ul_mbps = 50
        r.speedtest_dl_mbps = 185; r.neutral_dl_mbps = 52
        r.worst_category_speed_ratio = 0.45
        return r
    }

    public static let anchors: [(name: String, expected: Double, raw: () -> DISRaw)] = [
        ("Ideal uncensored fibre", 92.13, idealFibre),
        ("Good uncensored connection", 76.32, goodUncensored),
        ("Fast but heavily censored", 27.83, fastButCensored),
        ("Slow but free and stable", 62.89, slowButFree),
        ("Unstable censored mobile", 12.75, unstableCensoredMobile),
        ("Fake-speed provider", 51.21, fakeSpeedProvider)
    ]
}
