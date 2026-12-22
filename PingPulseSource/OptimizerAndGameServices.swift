import Foundation
import SwiftUI

@MainActor
final class OptimizerService: ObservableObject {
    @Published var isAWDLDisabled: Bool = false
    @Published var isDelayedAckDisabled: Bool = false
    @Published var delayedAckValue: Int = 3
    @Published var awdlAvailable: Bool = true
    @Published var currentMTU: Int? = nil
    @Published var optimalMTU: Int? = nil
    @Published var optimalPayload: Int? = nil
    @Published var isAnalyzingMTU: Bool = false
    @Published var isBusy: Bool = false
    @Published var statusMessage: String = ""
    @Published var mtuStatusMessage: String = ""
    @Published var lastOptimizedDate: Date? = nil
    @Published var activeInterface: String = "en0"
    @Published var gateway: String = "—"
    @Published var isApplyingAll: Bool = false

    private let delayedAckDefaultKey = "pp_delayed_ack_default"

    func refresh() async {
        let sysctl = await Shell.run("/usr/sbin/sysctl", ["-n", "net.inet.tcp.delayed_ack"], timeout: 4)
        if let v = Int(sysctl.out.trimmingCharacters(in: .whitespacesAndNewlines)) {
            delayedAckValue = v
            isDelayedAckDisabled = (v == 0)
            if v != 0 && UserDefaults.standard.object(forKey: delayedAckDefaultKey) == nil {
                UserDefaults.standard.set(v, forKey: delayedAckDefaultKey)
            }
        }
        let awdl = await Shell.run("/sbin/ifconfig", ["awdl0"], timeout: 4)
        if awdl.ok {
            awdlAvailable = true
            let firstLine = awdl.out.split(separator: "\n").first.map(String.init) ?? ""
            if let flagsRange = firstLine.range(of: "flags="), let lt = firstLine[flagsRange.upperBound...].firstIndex(of: "<"), let gt = firstLine[lt...].firstIndex(of: ">") {
                let flags = firstLine[firstLine.index(after: lt)..<gt]
                isAWDLDisabled = !flags.contains("UP")
            }
        } else {
            awdlAvailable = false
            isAWDLDisabled = false
        }
        let env = await EnvironmentService.readEnvironment(includePublicIP: false, includeGeo: false)
        activeInterface = env.deviceName
        gateway = env.gateway
        if let mtu = env.currentMTU { currentMTU = mtu }
    }

    func flushDNS() async -> (Bool, String) {
        isBusy = true
        defer { isBusy = false }
        let res = await Shell.runAdmin("dscacheutil -flushcache && killall -HUP mDNSResponder")
        if res.ok {
            statusMessage = "DNS resolver cache flushed. Stale routes dropped."
            return (true, statusMessage)
        }
        let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
        statusMessage = "Failed to flush DNS cache: \(msg.isEmpty ? "authorization cancelled" : msg)"
        return (false, statusMessage)
    }

    func toggleAWDL(disable: Bool) async -> (Bool, String) {
        guard awdlAvailable else {
            statusMessage = "awdl0 interface not found on this Mac."
            return (false, statusMessage)
        }
        isBusy = true
        defer { isBusy = false }
        let cmd = disable ? "ifconfig awdl0 down" : "ifconfig awdl0 up"
        let res = await Shell.runAdmin(cmd)
        if res.ok {
            isAWDLDisabled = disable
            statusMessage = disable ? "AWDL Wi-Fi scanning disabled. Periodic ping spikes should stop. AirDrop pauses until restored." : "AWDL restored. AirDrop and AirPlay are active again."
            return (true, statusMessage)
        }
        let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
        statusMessage = "Failed to toggle AWDL: \(msg.isEmpty ? "authorization cancelled" : msg)"
        return (false, statusMessage)
    }

    func toggleDelayedAck(disable: Bool) async -> (Bool, String) {
        isBusy = true
        defer { isBusy = false }
        let target: Int
        if disable {
            target = 0
        } else {
            target = UserDefaults.standard.integer(forKey: delayedAckDefaultKey) == 0 ? 3 : UserDefaults.standard.integer(forKey: delayedAckDefaultKey)
        }
        let res = await Shell.runAdmin("sysctl -w net.inet.tcp.delayed_ack=\(target)")
        if res.ok {
            delayedAckValue = target
            isDelayedAckDisabled = (target == 0)
            statusMessage = disable ? "Delayed ACK disabled. Small packets are sent without the 100 ms holding delay." : "Delayed ACK restored to macOS default (\(target))."
            return (true, statusMessage)
        }
        let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
        statusMessage = "Failed to configure TCP delayed ACK: \(msg.isEmpty ? "authorization cancelled" : msg)"
        return (false, statusMessage)
    }

    /// Binary search for the largest ICMP payload that passes with the Don't Fragment flag.
    func analyzeMTU() async {
        guard !isAnalyzingMTU else { return }
        isAnalyzingMTU = true
        mtuStatusMessage = "Probing path MTU…"
        let target = "1.1.1.1"
        let pingPath = Shell.which("ping") ?? "/sbin/ping"
        func probePayload(_ size: Int) async -> Bool {
            let res = await Shell.run(pingPath, ["-D", "-c", "1", "-W", "500", "-s", "\(size)", "-n", target], timeout: 2.5)
            let out = res.out
            let ok = res.ok && out.contains("bytes from") && !out.contains("too large") && !out.contains("Message too long")
            return ok
        }
        // Make sure ICMP works at all
        let baseOK = await probePayload(1000)
        if !baseOK {
            mtuStatusMessage = "ICMP with DF is blocked by this network or VPN, so path MTU cannot be measured here."
            isAnalyzingMTU = false
            return
        }
        var low = 1000
        var high = 1472
        if await probePayload(high) {
            low = high
        } else {
            while high - low > 1 {
                let mid = (low + high) / 2
                if await probePayload(mid) { low = mid } else { high = mid }
            }
        }
        optimalPayload = low
        optimalMTU = low + 28
        let cur = currentMTU.map { "\($0)" } ?? "unknown"
        mtuStatusMessage = "Optimal MTU: \(low + 28) bytes (payload \(low) + 28 header). Current interface MTU: \(cur)."
        isAnalyzingMTU = false
    }

    func applyMTU(_ mtu: Int) async -> Bool {
        let device = activeInterface
        guard device.hasPrefix("en") || device.hasPrefix("utun") else { return false }
        let res = await Shell.runAdmin("ifconfig \(device) mtu \(mtu)")
        if res.ok {
            currentMTU = mtu
            mtuStatusMessage = "MTU \(mtu) applied to \(device)."
            return true
        }
        let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
        mtuStatusMessage = "Failed to apply MTU: \(msg.isEmpty ? "authorization cancelled" : msg)"
        return false
    }

    func optimizeAll() async {
        guard !isApplyingAll else { return }
        isApplyingAll = true
        if awdlAvailable && !isAWDLDisabled {
            _ = await toggleAWDL(disable: true)
        }
        if !isDelayedAckDisabled {
            _ = await toggleDelayedAck(disable: true)
        }
        _ = await flushDNS()
        lastOptimizedDate = Date()
        statusMessage = "All latency tweaks applied: AWDL off, delayed ACK disabled, DNS cache purged."
        isApplyingAll = false
    }

    func restoreAll() async {
        isApplyingAll = true
        if awdlAvailable && isAWDLDisabled {
            _ = await toggleAWDL(disable: false)
        }
        if isDelayedAckDisabled {
            _ = await toggleDelayedAck(disable: false)
        }
        _ = await flushDNS()
        statusMessage = "All tweaks restored to macOS defaults."
        isApplyingAll = false
    }
}

// MARK: - Game latency and ping reducers

@MainActor
final class GameService: ObservableObject {
    @Published var gameResults: [GameServerResult] = GameServer.catalog.map { GameServerResult(server: $0) }
    @Published var isBenchmarkingGames = false
    @Published var gameProgress: Double = 0
    @Published var lastBenchmark: Date? = nil

    @Published var reducerResults: [ReducerResult] = GameService.reducerCatalog.map { ReducerResult(option: $0) }
    @Published var isBenchmarkingReducers = false
    @Published var reducerProgress: Double = 0
    @Published var gameRecommendation: String = "Run a benchmark to see which game region is fastest from your location."
    @Published var reducerRecommendation: String = "Run a benchmark to see which route is fastest from your location."
    @Published var topReducerID: String? = nil

    static let reducerCatalog: [PingReducerOption] = [
        PingReducerOption(name: "Direct Route (No Extra Hop)", provider: "Your ISP", costType: "Free", protocolType: "Direct ISP route", targetTestHost: "1.1.1.1", targetPort: 443, summary: "Skip extra tunnels and connect to game servers directly. Lowest overhead if your ISP route is already good.", advantages: ["Zero encryption overhead", "No extra hop", "Lowest possible ping when ISP routing is good"], disadvantages: ["No protection from ISP throttling", "Cannot bypass bad international routes"], icon: "point.topleft.down.to.point.bottomright.curvepath.fill", baseScore: 70),
        PingReducerOption(name: "Cloudflare WARP", provider: "Cloudflare", costType: "Free (Unlimited)", protocolType: "WireGuard / MASQUE", targetTestHost: "1.1.1.1", targetPort: 443, summary: "Routes traffic through Cloudflare's private backbone using a free WireGuard tunnel.", advantages: ["Free with no data caps", "Often reduces jitter on congested ISPs", "Low-overhead WireGuard"], disadvantages: ["Requires UDP 2408/500/4500", "Can add 3-10 ms if direct route is already optimal"], icon: "cloud.fill", baseScore: 85),
        PingReducerOption(name: "Cloudflare Gaming DNS", provider: "Cloudflare", costType: "Free (Unlimited)", protocolType: "Gaming DNS 1.1.1.1", targetTestHost: "1.1.1.1", targetPort: 53, summary: "Fast anycast DNS that speeds up game login, matchmaking and CDN lookups.", advantages: ["Zero installation", "Low TTFB for game APIs", "No VPN overhead"], disadvantages: ["Does not change the route to game servers", "May not bypass DNS-level censorship"], icon: "network", baseScore: 78),
        PingReducerOption(name: "Proton VPN Free Gaming Servers", provider: "Proton AG", costType: "Free Tier", protocolType: "WireGuard", targetTestHost: "protonvpn.com", targetPort: 443, summary: "Free WireGuard servers with routes optimized to European and North American game clusters.", advantages: ["Free with no data limits", "Swiss privacy laws", "Lightweight WireGuard protocol"], disadvantages: ["Free server load varies at peak times", "Limited free countries"], icon: "lock.shield.fill", baseScore: 74),
        PingReducerOption(name: "Shecan Game & Tech DNS", provider: "Shecan", costType: "Free (Built-in)", protocolType: "Smart DNS", targetTestHost: "178.22.122.100", targetPort: 53, summary: "Regional DNS proxy that unblocks game services and helps with routing to regional servers.", advantages: ["Works at DNS level only", "Bypasses DNS filtering on some ISPs", "No app needed"], disadvantages: ["Does not reduce physical latency", "Only works on some networks"], icon: "globe.badge.chevron.backward", baseScore: 66),
        PingReducerOption(name: "Electro / Radar Gaming DNS", provider: "Regional Gaming DNS", costType: "Free (Built-in)", protocolType: "Smart DNS", targetTestHost: "78.157.42.100", targetPort: 53, summary: "Regional gaming DNS often used to resolve blocked game endpoints on restrictive ISPs.", advantages: ["Free", "Often resolves region-blocked game CDNs", "Quick to apply"], disadvantages: ["Reliability varies by ISP", "Can be slower than global anycast DNS"], icon: "bolt.horizontal.fill", baseScore: 62),
        PingReducerOption(name: "Game Bypass Anycast Relay", provider: "ExitLag / Outplayed", costType: "Paid / Trial", protocolType: "Multi-path UDP relay", targetTestHost: "www.exitlag.com", targetPort: 443, summary: "Routes game packets through multiple optimized paths and picks the lowest-latency route in real time.", advantages: ["Best for fixing bad international routes", "Supports many games", "Automatic route selection"], disadvantages: ["Paid subscription", "Requires installing a client", "Small extra hop"], icon: "arrow.triangle.branch", baseScore: 80),
        PingReducerOption(name: "Mudfish Cloud VPN", provider: "Mudfish", costType: "Pay-as-you-go", protocolType: "UDP / TCP relay", targetTestHost: "mudfish.net", targetPort: 443, summary: "Low-cost pay-per-use game relay with optimized routes, useful when only one game is laggy.", advantages: ["Very cheap for light use", "Fine-grained per-game routing"], disadvantages: ["Configuration takes effort", "Not beginner friendly"], icon: "drop.fill", baseScore: 64),
        PingReducerOption(name: "WTFast Game Accelerator", provider: "WTFast", costType: "Paid / Free Trial", protocolType: "Private Network Relay", targetTestHost: "www.wtfast.com", targetPort: 443, summary: "Gamers Private Network with optimized routes to game servers.", advantages: ["Good routing for many games", "Real-time network stats"], disadvantages: ["Subscription cost", "May not help if you are near the server"], icon: "speedometer", baseScore: 72),
        PingReducerOption(name: "Self-hosted WireGuard / Xray VPS", provider: "Your VPS", costType: "VPS cost", protocolType: "WireGuard / VLESS / Reality", targetTestHost: "1.1.1.1", targetPort: 443, summary: "Run your own relay close to the game server or use Reality over TCP 443 to bypass blocking.", advantages: ["Full control and privacy", "Can use TCP 443 to avoid VPN blocks", "Often very low latency"], disadvantages: ["Needs a VPS and setup", "VPS cost"], icon: "server.rack", baseScore: 76)
    ]

    /// Benchmarks every game endpoint at the same time.
    func benchmarkGames() async {
        guard !isBenchmarkingGames else { return }
        isBenchmarkingGames = true
        defer { isBenchmarkingGames = false }
        gameProgress = 0
        gameResults = GameServer.catalog.map { GameServerResult(server: $0, samples: [], isTesting: true) }
        var done = 0
        await withTaskGroup(of: (String, [Double?]).self) { group in
            for s in GameServer.catalog {
                group.addTask {
                    let values = await PingEngine.sample(host: s.host, count: 3, timeoutMs: 700, tcpPort: s.port)
                    return (s.id, values)
                }
            }
            for await (id, values) in group {
                if let idx = gameResults.firstIndex(where: { $0.server.id == id }) {
                    gameResults[idx].samples = values
                    gameResults[idx].isTesting = false
                }
                done += 1
                gameProgress = Double(done) / Double(max(GameServer.catalog.count, 1))
            }
        }
        lastBenchmark = Date()
        updateGameRecommendation()
    }

    func updateGameRecommendation() {
        let withResults = gameResults.filter { $0.avg != nil }.sorted { ($0.avg ?? 9999) < ($1.avg ?? 9999) }
        if let best = withResults.first, let avg = best.avg {
            gameRecommendation = "Fastest game region: \(best.server.gameTitle) — \(best.server.regionName) at \(latencyLabel(avg))."
        } else {
            gameRecommendation = "No game servers replied. Try again or check your connection."
        }
    }

    var overallAveragePing: Double? {
        let values = gameResults.compactMap { $0.avg }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    var overallJitter: Double? {
        let values = gameResults.compactMap { $0.jitter }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    /// Benchmarks every reducer endpoint at the same time.
    func benchmarkReducers() async {
        guard !isBenchmarkingReducers else { return }
        isBenchmarkingReducers = true
        defer { isBenchmarkingReducers = false }
        reducerProgress = 0
        reducerResults = GameService.reducerCatalog.map { ReducerResult(option: $0, samples: [], isTesting: true) }
        var done = 0
        await withTaskGroup(of: (String, [Double?]).self) { group in
            for opt in GameService.reducerCatalog {
                group.addTask {
                    let values = await PingEngine.sample(host: opt.targetTestHost, count: 3, timeoutMs: 800, tcpPort: opt.targetPort)
                    return (opt.id, values)
                }
            }
            for await (id, values) in group {
                if let idx = reducerResults.firstIndex(where: { $0.option.id == id }) {
                    reducerResults[idx].samples = values
                    reducerResults[idx].isTesting = false
                }
                done += 1
                reducerProgress = Double(done) / Double(max(GameService.reducerCatalog.count, 1))
            }
        }
        updateReducerRecommendation()
    }

    func updateReducerRecommendation() {
        let valid = reducerResults.filter { $0.avg != nil }
        guard !valid.isEmpty else {
            topReducerID = nil
            reducerRecommendation = "No reducer endpoints replied. Try Direct Route or check your connection."
            return
        }
        let bestLatency = valid.compactMap { $0.avg }.min() ?? 100
        let scored = valid.map { r -> (ReducerResult, Double) in
            let avg = r.avg ?? 9999
            let latencyPenalty = max(0, avg - bestLatency) * 1.5
            let score = Double(r.option.baseScore) - latencyPenalty - (r.jitter ?? 0) * 0.8
            return (r, score)
        }.sorted { $0.1 > $1.1 }
        if let best = scored.first {
            topReducerID = best.0.option.id
            reducerRecommendation = "Recommended for your location: \(best.0.option.name) — \(latencyLabel(best.0.avg)) via \(best.0.option.protocolType)."
        }
    }

    func sortedReducers() -> [ReducerResult] {
        reducerResults.sorted { a, b in
            switch (a.avg, b.avg) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.option.baseScore > b.option.baseScore
            }
        }
    }
}
