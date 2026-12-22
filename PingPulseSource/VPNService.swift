import Foundation
import SwiftUI

struct VPNProviderCatalog {
    static let all: [VPNProvider] = [
        VPNProvider(name: "Cloudflare WARP", website: "one.one.one.one", freeTier: "Free, unlimited", protocols: [.wireGuard], summary: "Cloudflare's free WireGuard tunnel with fast anycast routing.", note: "Uses WireGuard on UDP 2408/500/1701/4500. If WireGuard is blocked, WARP will not connect."),
        VPNProvider(name: "Proton VPN Free", website: "protonvpn.com", freeTier: "Free tier, unlimited data", protocols: [.wireGuard, .openVPNTCP, .stealthTCP], summary: "Swiss no-log VPN with free servers in several countries.", note: "Free servers support WireGuard and OpenVPN. Stealth mode is a paid feature."),
        VPNProvider(name: "Windscribe Free", website: "windscribe.com", freeTier: "Free 10 GB / month", protocols: [.wireGuard, .openVPNTCP, .stealthTCP], summary: "Free plan with WireGuard, OpenVPN and obfuscation options.", note: "Stealth (TLS 443) is available on Pro; free plan uses WireGuard/OpenVPN."),
        VPNProvider(name: "Mullvad", website: "mullvad.net", freeTier: "Paid, €5 / month", protocols: [.wireGuard, .stealthTCP], summary: "Privacy-focused Swedish provider with WireGuard and Shadowsocks bridge.", note: "Shadowsocks bridge works over TCP and helps when WireGuard UDP is blocked."),
        VPNProvider(name: "Riseup VPN", website: "riseup.net", freeTier: "Free for activists", protocols: [.openVPNTCP], summary: "Free community VPN designed for censorship circumvention.", note: "OpenVPN over TCP 443 is its most firewall-friendly mode."),
        VPNProvider(name: "Psiphon", website: "psiphon.ca", freeTier: "Free, unlimited", protocols: [.https, .stealthTCP], summary: "Free circumvention tool with multiple obfuscated connection modes.", note: "Works over HTTPS/SSH/obfuscated channels on TCP 443."),
        VPNProvider(name: "Lantern", website: "lantern.io", freeTier: "Free tier available", protocols: [.https, .stealthTCP], summary: "Circumvention app that routes through HTTPS-like channels.", note: "Uses TCP 443 and domain fronting to avoid blocks."),
        VPNProvider(name: "NordVPN", website: "nordvpn.com", freeTier: "Paid", protocols: [.wireGuard, .openVPNTCP, .stealthTCP], summary: "Large commercial network with NordLynx and obfuscated servers.", note: "Obfuscated servers use TLS over TCP 443."),
        VPNProvider(name: "ExpressVPN", website: "www.expressvpn.com", freeTier: "Paid", protocols: [.wireGuard, .stealthTCP], summary: "Commercial VPN with Lightway and automatic obfuscation.", note: "Lightway can run over TCP 443 when UDP is restricted."),
        VPNProvider(name: "Surfshark", website: "surfshark.com", freeTier: "Paid", protocols: [.wireGuard, .openVPNTCP, .stealthTCP], summary: "Commercial VPN with Camouflage mode for restrictive networks.", note: "Camouflage mode hides VPN traffic as regular TLS."),
        VPNProvider(name: "TunnelBear", website: "www.tunnelbear.com", freeTier: "Free 2 GB / month", protocols: [.wireGuard, .openVPNTCP, .stealthTCP], summary: "Simple VPN with GhostBear obfuscation switches.", note: "GhostBear helps on networks that block VPN protocols."),
        VPNProvider(name: "hide.me", website: "hide.me", freeTier: "Free 10 GB / month", protocols: [.wireGuard, .openVPNTCP, .stealthTCP], summary: "Free plan with Stealth Guard and multiple protocols.", note: "Supports SSTP/OpenVPN over TCP 443 in stealth mode."),
        VPNProvider(name: "Outline / Shadowsocks", website: "getoutline.org", freeTier: "Free, self-hosted or shared", protocols: [.stealthTCP], summary: "Shadowsocks-based proxy that looks like normal HTTPS traffic.", note: "Needs a server key from a provider or friend."),
        VPNProvider(name: "Xray / VLESS / Reality", website: "github.com/XTLS/Xray-core", freeTier: "Free, needs a server", protocols: [.stealthTCP, .https], summary: "Modern proxy protocols (VLESS, VMess, Trojan, Reality) over TLS 443.", note: "Use with v2RayTun, Streisand, Clash, Sing-box or Hiddify clients."),
        VPNProvider(name: "Tor with Bridges", website: "www.torproject.org", freeTier: "Free", protocols: [.https, .stealthTCP], summary: "Anonymity network. Use Snowflake or obfs4 bridges if Tor is blocked.", note: "Not a full VPN, but useful when direct VPN ports are blocked.")
    ]
}

enum OpenVPNServerFinder {
    /// Fetches a live public OpenVPN TCP 443 server from the VPN Gate public list.
    static func firstLiveServer() async -> (ip: String, port: Int, name: String)? {
        if let data = await HTTPProbe.getJSON("https://www.vpngate.net/api/iphone/", timeout: 4) {
            let text = String(decoding: data, as: UTF8.self)
            for line in text.split(separator: "\n") where line.hasPrefix("public-vpn") {
                let parts = line.split(separator: ",", omittingEmptySubsequences: false)
                guard parts.count >= 3 else { continue }
                let name = String(parts[0])
                let ip = String(parts[1])
                if ip.contains(".") {
                    return (ip, 443, name)
                }
            }
        }
        // Fallback: resolve well-known public OpenVPN TCP 443 hosts directly.
        let fallbacks = ["public-vpn-183.opengw.net", "public-vpn-81.opengw.net", "public-vpn-159.opengw.net"]
        for host in fallbacks {
            let ips = await offload { NetProbe.resolveIPv4(host) }
            if let ip = ips.first {
                return (ip, 443, host)
            }
        }
        return nil
    }
}

@MainActor
final class VPNService: ObservableObject {
    @Published var probes: [VPNProbeRow] = VPNService.initialProbes()
    @Published var providerResults: [VPNProviderResult] = VPNProviderCatalog.all.map { VPNProviderResult(provider: $0) }
    @Published var isScanning = false
    @Published var progress: Double = 0
    @Published var scanNote: String = ""
    @Published var lastScanDate: Date? = nil

    // Custom endpoint tester
    @Published var customHost: String = ""
    @Published var customPort: String = "443"
    @Published var customMode: String = "TCP"
    @Published var customRunning = false
    @Published var customResult: CustomEndpointResult? = nil
    static let customModes = ["TCP", "TLS", "WireGuard (UDP 2408 WARP-compatible)"]

    static func initialProbes() -> [VPNProbeRow] {
        [
            VPNProbeRow(name: "WireGuard (UDP)", endpointDetail: "Cloudflare WARP handshake on UDP 2408 / 500 / 1701 / 4500", transport: "UDP", status: .pending, icon: "bolt.shield.fill"),
            VPNProbeRow(name: "OpenVPN TCP 443", endpointDetail: "Live public OpenVPN server on TCP 443", transport: "TCP", status: .pending, icon: "lock.rotation"),
            VPNProbeRow(name: "IKEv2 / IPsec (UDP 500/4500)", endpointDetail: "Derived from UDP 500/4500 reachability (WARP ports)", transport: "UDP", status: .pending, icon: "key.horizontal.fill"),
            VPNProbeRow(name: "HTTPS / Stealth VPN (TCP 443)", endpointDetail: "TLS tunnel over 443 (VLESS, Reality, SSTP, Shadowsocks)", transport: "TCP", status: .pending, icon: "eye.slash.fill"),
            VPNProbeRow(name: "DoH (HTTPS DNS)", endpointDetail: "Encrypted DNS to Cloudflare / Google over 443", transport: "TCP", status: .pending, icon: "network.badge.shield.half.filled"),
            VPNProbeRow(name: "DoT (TCP 853)", endpointDetail: "DNS over TLS to 1.1.1.1 and 9.9.9.9", transport: "TCP", status: .pending, icon: "lock.icloud.fill"),
            VPNProbeRow(name: "General UDP egress", endpointDetail: "DNS queries over UDP 53 to 1.1.1.1 and 8.8.8.8", transport: "UDP", status: .pending, icon: "dot.radiowaves.left.and.right")
        ]
    }

    func probeState(_ name: String) -> ProbeState {
        probes.first(where: { $0.name == name })?.status ?? .pending
    }

    func updateProbe(_ name: String, status: ProbeState, latency: Double? = nil, note: String) {
        if let idx = probes.firstIndex(where: { $0.name == name }) {
            probes[idx].status = status
            probes[idx].latencyMs = latency
            probes[idx].note = note
        }
    }

    var protocolStates: [VPNProtocolKind: ProbeState] {
        func state(_ name: String) -> ProbeState {
            probes.first(where: { $0.name == name })?.status ?? .pending
        }
        return [
            .wireGuard: state("WireGuard (UDP)"),
            .openVPNTCP: state("OpenVPN TCP 443"),
            .ikev2: state("IKEv2 / IPsec (UDP 500/4500)"),
            .stealthTCP: state("HTTPS / Stealth VPN (TCP 443)"),
            .https: state("HTTPS / Stealth VPN (TCP 443)"),
            .openVPNServerUDP: state("WireGuard (UDP)")
        ]
    }

    private struct WGProbeSummary {
        var best: (port: UInt16, ms: Double)?
        var answered500: Double?
        var answered4500: Double?
        var errors: [String] = []
    }

    private func runUDPProbe() async -> (ok: Bool, latency: Double?, detail: String) {
        async let a = offload { DNSClient.syncQuery(server: "1.1.1.1", domain: "example.com", timeout: 1.8) }
        async let b = offload { DNSClient.syncQuery(server: "8.8.8.8", domain: "example.com", timeout: 1.8) }
        let udp1 = await a
        let udp2 = await b
        let ok = udp1.ok || udp2.ok
        let latency = [udp1.latencyMs, udp2.latencyMs].compactMap { $0 }.min()
        if ok {
            return (true, latency, "UDP 53 works (Cloudflare \(udp1.ok ? "OK" : "fail"), Google \(udp2.ok ? "OK" : "fail")).")
        }
        return (false, nil, "No UDP reply from public resolvers. UDP is blocked on this network.")
    }

    private func runDoTProbe() async -> (ok: Bool, latency: Double?) {
        async let d1 = offload { NetProbe.tcpConnect(ip: "1.1.1.1", port: 853, timeout: 2.5) }
        async let d2 = offload { NetProbe.tcpConnect(ip: "9.9.9.9", port: 853, timeout: 2.5) }
        let a = await d1
        let b = await d2
        if a.ok || b.ok {
            return (true, min(a.ok ? a.ms : 9999, b.ok ? b.ms : 9999))
        }
        return (false, nil)
    }

    /// Sends all five WireGuard handshake probes at once and keeps the fastest reply.
    private func runWireGuardProbes() async -> WGProbeSummary {
        let endpoints: [(String, UInt16)] = [("162.159.192.1", 2408), ("162.159.193.5", 2408), ("162.159.192.1", 500), ("162.159.192.1", 1701), ("162.159.192.1", 4500)]
        var summary = WGProbeSummary()
        await withTaskGroup(of: (UInt16, Bool, Double?, String).self) { group in
            for (ip, port) in endpoints {
                group.addTask {
                    let res = await offload { WireGuardProbe.probe(ip: ip, port: port, timeout: 1.5) }
                    return (port, res.ok, res.ms, res.detail)
                }
            }
            for await (port, ok, ms, detail) in group {
                if ok {
                    if summary.best == nil || (ms ?? 9999) < (summary.best?.ms ?? 9999) {
                        summary.best = (port, ms ?? 0)
                    }
                    if port == 500 { summary.answered500 = ms }
                    if port == 4500 { summary.answered4500 = ms }
                } else {
                    summary.errors.append("\(port): \(detail)")
                }
            }
        }
        return summary
    }

    private func runOpenVPNProbe() async -> (ok: Bool, note: String, latency: Double?)? {
        guard let server = await OpenVPNServerFinder.firstLiveServer() else { return nil }
        let res = await offload { NetProbe.tcpConnect(ip: server.ip, port: UInt16(server.port), timeout: 2.5) }
        if res.ok {
            return (true, "Connected to live OpenVPN server \(server.name) (\(server.ip):443) in \(latencyLabel(res.ms)).", res.ms)
        }
        return (false, "TCP 443 to OpenVPN server \(server.ip) failed: \(res.detail).", nil)
    }

    private func runProviderSiteProbes() async -> [String: (site: Bool, latency: Double?)] {
        let providers = VPNProviderCatalog.all
        let gate = AsyncGate(16)
        var out: [String: (site: Bool, latency: Double?)] = [:]
        await withTaskGroup(of: (String, Bool, Double?).self) { group in
            for p in providers {
                group.addTask {
                    await gate.acquire()
                    let sysIPs = await offload { NetProbe.resolveIPv4(p.website) }
                    var ok = false
                    var ms: Double? = nil
                    if !sysIPs.isEmpty {
                        let r = await HTTPProbe.fetch(urlString: "https://\(p.website)/", timeout: 4.0)
                        ok = r.reachable
                        ms = r.latencyMs
                    }
                    await gate.release()
                    return (p.name, ok, ms)
                }
            }
            for await (name, ok, ms) in group { out[name] = (ok, ms) }
        }
        return out
    }

    /// Runs every protocol probe and every provider check at the same time.
    func scanAll() async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        progress = 0
        probes = VPNService.initialProbes()
        for i in probes.indices {
            probes[i].status = .testing
            probes[i].note = ""
        }
        providerResults = VPNProviderCatalog.all.map { VPNProviderResult(provider: $0, level: .pending) }
        scanNote = "Running all protocol probes in parallel…"

        // Start all independent work now; they overlap.
        async let udpTask: (ok: Bool, latency: Double?, detail: String) = runUDPProbe()
        async let httpsTask: TLSHTTPResult = HTTPProbe.fetch(urlString: "https://www.cloudflare.com/cdn-cgi/trace", timeout: 4.5)
        async let dohTask: [String] = EnvironmentService.resolveViaDoH(domain: "example.com", timeout: 4.0)
        async let dotTask: (ok: Bool, latency: Double?) = runDoTProbe()
        async let wgTask: WGProbeSummary = runWireGuardProbes()
        async let ovpnTask: (ok: Bool, note: String, latency: Double?)? = runOpenVPNProbe()
        async let sitesTask: [String: (site: Bool, latency: Double?)] = runProviderSiteProbes()

        // 1. General UDP via DNS
        let udp = await udpTask
        if udp.ok {
            updateProbe("General UDP egress", status: .allowed, latency: udp.latency, note: udp.detail)
        } else {
            updateProbe("General UDP egress", status: .blocked, latency: nil, note: udp.detail)
        }
        progress = 0.12

        // 2. HTTPS / TLS 443
        let https = await httpsTask
        if https.reachable {
            updateProbe("HTTPS / Stealth VPN (TCP 443)", status: .allowed, latency: https.latencyMs, note: "TLS over TCP 443 works. Stealth VPNs (VLESS/Reality, Shadowsocks, SSTP, OpenVPN TCP) should work.")
        } else {
            let tcp443 = await offload { NetProbe.tcpConnect(ip: "1.1.1.1", port: 443, timeout: 2.0) }
            if tcp443.ok {
                updateProbe("HTTPS / Stealth VPN (TCP 443)", status: .inconclusive, latency: tcp443.ms, note: "TCP 443 connects but TLS test failed: \(https.errorText)")
            } else {
                updateProbe("HTTPS / Stealth VPN (TCP 443)", status: .blocked, latency: nil, note: "HTTPS/TCP 443 failed: \(https.errorText)")
            }
        }
        progress = 0.26

        // 3. DoH
        let dohIPs = await dohTask
        if !dohIPs.isEmpty {
            updateProbe("DoH (HTTPS DNS)", status: .allowed, latency: https.latencyMs, note: "DoH resolves correctly (example.com → \(dohIPs.first ?? "")).")
        } else {
            updateProbe("DoH (HTTPS DNS)", status: .blocked, latency: nil, note: "DoH endpoints did not answer. Encrypted DNS may be blocked.")
        }
        progress = 0.38

        // 4. DoT
        let dot = await dotTask
        if dot.ok {
            updateProbe("DoT (TCP 853)", status: .allowed, latency: dot.latency, note: "DoT port 853 is reachable.")
        } else {
            updateProbe("DoT (TCP 853)", status: .blocked, latency: nil, note: "TCP 853 blocked on 1.1.1.1 and 9.9.9.9.")
        }
        progress = 0.50

        // 5. WireGuard real handshake on WARP ports
        let wg = await wgTask
        let wgAllowed = wg.best != nil
        if let best = wg.best {
            updateProbe("WireGuard (UDP)", status: .allowed, latency: best.ms, note: "Real WireGuard handshake succeeded on UDP \(best.port). WireGuard VPNs will connect.")
        } else if !udp.ok {
            updateProbe("WireGuard (UDP)", status: .blocked, latency: nil, note: "UDP is blocked, so WireGuard cannot work.")
        } else {
            updateProbe("WireGuard (UDP)", status: .blocked, latency: nil, note: "No WireGuard handshake reply from Cloudflare WARP on ports 2408/500/1701/4500. WireGuard is likely blocked (or WARP is unreachable from this network).")
        }
        progress = 0.68

        // 6. IKEv2 derived from UDP 500/4500
        if wg.answered500 != nil || wg.answered4500 != nil {
            updateProbe("IKEv2 / IPsec (UDP 500/4500)", status: .allowed, latency: wg.answered500 ?? wg.answered4500, note: "UDP 500/4500 passed traffic in the WireGuard probe. IKEv2/IPsec has a good chance to work.")
        } else if wgAllowed {
            updateProbe("IKEv2 / IPsec (UDP 500/4500)", status: .inconclusive, latency: nil, note: "IKEv2 not directly tested. UDP works and WireGuard works, so IKEv2 will probably work.")
        } else if !udp.ok {
            updateProbe("IKEv2 / IPsec (UDP 500/4500)", status: .blocked, latency: nil, note: "UDP is blocked. IKEv2/IPsec needs UDP 500 and 4500.")
        } else {
            updateProbe("IKEv2 / IPsec (UDP 500/4500)", status: .inconclusive, latency: nil, note: "UDP works, but UDP 500/4500 did not answer the probe. IKEv2 may be filtered. Try a TCP 443 VPN if it fails.")
        }
        progress = 0.76

        // 7. OpenVPN TCP 443
        if let ovpn = await ovpnTask {
            if ovpn.ok {
                updateProbe("OpenVPN TCP 443", status: .allowed, latency: ovpn.latency, note: ovpn.note)
            } else {
                updateProbe("OpenVPN TCP 443", status: .blocked, latency: nil, note: ovpn.note)
            }
        } else if https.reachable {
            updateProbe("OpenVPN TCP 443", status: .inconclusive, latency: nil, note: "Could not fetch a live OpenVPN test server. HTTPS over TCP 443 works, so OpenVPN TCP 443 will likely work.")
        } else {
            updateProbe("OpenVPN TCP 443", status: .inconclusive, latency: nil, note: "Could not fetch a live OpenVPN test server and HTTPS failed.")
        }
        progress = 0.86

        // 8. Provider evaluation (site reachability + protocol support)
        scanNote = "Checking VPN provider websites…"
        let providerResultsLocal = await sitesTask
        let states = protocolStates
        for i in providerResults.indices {
            let p = providerResults[i].provider
            var res = providerResults[i]
            let site = providerResultsLocal[p.name]?.site
            res.siteReachable = site
            var allowed: [VPNProtocolKind] = []
            for proto in p.protocols {
                if states[proto] == .allowed { allowed.append(proto) }
            }
            var reasons: [String] = []
            let siteBlocked = (site == false)
            if !allowed.isEmpty {
                res.level = .likelyWorks
                let names = allowed.map { $0.rawValue }.joined(separator: ", ")
                reasons.append("Works with: \(names)")
                if siteBlocked { reasons.append("Provider website is blocked on this network. Use the app's mirror or direct server config.") }
            } else if siteBlocked {
                res.level = .likelyBlocked
                reasons.append("Required protocol is blocked and provider website is blocked.")
            } else if states[.stealthTCP] == .allowed {
                res.level = .maybeWorks
                reasons.append("Built-in protocol is blocked. Try obfuscation/stealth mode over TCP 443 if the app offers it.")
            } else {
                res.level = .likelyBlocked
                reasons.append("Required protocol is blocked on this network.")
            }
            var score = 0
            if res.level == .likelyWorks { score = 80 } else if res.level == .maybeWorks { score = 45 } else { score = 10 }
            score += allowed.count * 5
            if site == true { score += 8 } else { score -= 12 }
            res.score = max(0, min(100, score))
            res.reasons = reasons
            providerResults[i] = res
        }
        providerResults.sort { ($0.score, $0.provider.name) > ($1.score, $1.provider.name) }
        progress = 1.0
        scanNote = "Scan complete. Results show what works from your current connection."
        lastScanDate = Date()
    }

    func testCustomEndpoint() async {
        let raw = customHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        var host = raw
        if let url = URL(string: raw), let h = url.host { host = h }
        host = host.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        if let slash = host.firstIndex(of: "/") { host = String(host[..<slash]) }
        if let colon = host.lastIndex(of: ":"), host.filter({ $0 == ":" }).count == 1 {
            let portPart = host[host.index(after: colon)...]
            if Int(portPart) != nil {
                customPort = String(portPart)
                host = String(host[..<colon])
            }
        }
        let portInt = min(65535, max(1, Int(customPort) ?? 443))
        customRunning = true
        var result = CustomEndpointResult(host: host, port: portInt, mode: customMode)
        let ips = await offload { NetProbe.resolveIPv4(host) }
        result.ips = ips
        guard let ip = ips.first else {
            result.summary = "DNS resolution failed for \(host)."
            result.ok = false
            customResult = result
            customRunning = false
            return
        }
        if customMode == "WireGuard (UDP 2408 WARP-compatible)" {
            let wg = await offload { WireGuardProbe.probe(ip: ip, port: UInt16(portInt), timeout: 2.5) }
            result.udpDetail = "WireGuard handshake: \(wg.ok ? "response received" : wg.detail)"
            result.ok = wg.ok
            result.latencyMs = wg.ms
            result.summary = wg.ok ? "Endpoint answered the WireGuard handshake." : "No WireGuard handshake response (blocked, wrong key, or not a WARP endpoint)."
            customResult = result
            customRunning = false
            return
        }
        let tcp = await offload { NetProbe.tcpConnect(ip: ip, port: UInt16(portInt), timeout: 4.0) }
        result.tcpDetail = tcp.ok ? "TCP connect OK (\(formatMs(tcp.ms)))" : "TCP connect failed: \(tcp.detail)"
        result.latencyMs = tcp.ms
        result.tcpOk = tcp.ok
        if tcp.ok && customMode == "TLS" {
            let https = await HTTPProbe.fetch(urlString: "https://\(host):\(portInt)/", timeout: 6)
            result.tlsOk = https.reachable
            result.tlsDetail = https.reachable ? "TLS + HTTP response OK (status \(https.httpStatus ?? 0))" : "TLS failed: \(https.errorText)"
            result.ok = https.reachable
            result.summary = https.reachable ? "Server is reachable over TLS. Stealth VPN over TCP \(portInt) is possible." : "TCP works but TLS failed."
        } else {
            result.ok = tcp.ok
            result.summary = tcp.ok ? "TCP port \(portInt) is open. A VPN server on this port should connect." : "TCP port \(portInt) is blocked or closed."
        }
        customResult = result
        customRunning = false
    }
}

struct CustomEndpointResult {
    let host: String
    let port: Int
    let mode: String
    var ips: [String] = []
    var ok: Bool = false
    var tcpOk: Bool = false
    var tlsOk: Bool = false
    var latencyMs: Double? = nil
    var tcpDetail: String = ""
    var tlsDetail: String = ""
    var udpDetail: String = ""
    var summary: String = ""
}
