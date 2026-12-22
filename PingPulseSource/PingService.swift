import Foundation
import SwiftUI

func offload<T>(_ work: @escaping () -> T) async -> T {
    await withCheckedContinuation { (cont: CheckedContinuation<T, Never>) in
        DispatchQueue.global(qos: .userInitiated).async {
            cont.resume(returning: work())
        }
    }
}

extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        var out: [[Element]] = []
        var i = 0
        while i < count {
            let end = Swift.min(i + size, count)
            out.append(Array(self[i..<end]))
            i = end
        }
        return out
    }
}

// MARK: - Ping engine

enum PingEngine {
    private static let pingPath: String = Shell.which("ping") ?? "/sbin/ping"

    static func parsePingOutput(_ text: String) -> [Double] {
        var values: [Double] = []
        for line in text.split(separator: "\n") {
            if let range = line.range(of: "time=") {
                let rest = line[range.upperBound...]
                let num = rest.prefix { $0.isNumber || $0 == "." }
                if let v = Double(num) { values.append(v) }
            } else if let range = line.range(of: "time<") {
                let rest = line[range.upperBound...]
                let num = rest.prefix { $0.isNumber || $0 == "." }
                if let v = Double(num) { values.append(v / 2) }
            }
        }
        return values
    }

    /// Single ICMP or TCP ping. Returns latency in milliseconds, or nil on loss.
    static func pingOnce(host: String, timeoutMs: Int = 900, tcpPort: Int? = nil) async -> Double? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let port = tcpPort, let uPort = UInt16(exactly: port) {
            let ips = await offload { NetProbe.resolveIPv4(trimmed) }
            guard let ip = ips.first else { return nil }
            let res = await offload { NetProbe.tcpConnect(ip: ip, port: uPort, timeout: Double(timeoutMs) / 1000.0 + 1.0) }
            return res.ok ? res.ms : nil
        }
        let res = await Shell.run(pingPath, ["-c", "1", "-W", "\(timeoutMs)", "-n", trimmed], timeout: Double(timeoutMs) / 1000.0 + 3.0)
        return parsePingOutput(res.out).first
    }

    /// Multi-sample ping (each sample is a fresh single ping, so loss is tracked per sample).
    static func sample(host: String, count: Int, timeoutMs: Int = 900, tcpPort: Int? = nil, onSample: (@Sendable (Double?) -> Void)? = nil) async -> [Double?] {
        var out: [Double?] = []
        for i in 0..<count {
            if Task.isCancelled { break }
            let v = await pingOnce(host: host, timeoutMs: timeoutMs, tcpPort: tcpPort)
            out.append(v)
            onSample?(v)
            if i < count - 1 {
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
        }
        return out
    }
}

// MARK: - Ping Lab model

@MainActor
final class PingLabService: ObservableObject {
    @Published var hosts: [PingHost] {
        didSet { persistHosts() }
    }
    @Published var selectedHostID: UUID?
    @Published var liveSamples: [PingSample] = []
    @Published var liveStats = PingSummary()
    @Published var isLiveRunning = false
    @Published var batchResults: [UUID: [Double?]] = [:]
    @Published var batchTesting: Set<UUID> = []
    @Published var batchSummary: [UUID: PingSummary] = [:]
    @Published var interval: Double = 1.0
    @Published var historyLimit: Int = 120
    @Published var batchCount: Int = 4

    private var liveTask: Task<Void, Never>?
    private var batchTask: Task<Void, Never>?

    init() {
        if let data = UserDefaults.standard.data(forKey: "pp_ping_hosts"),
           let decoded = try? JSONDecoder().decode([PingHost].self, from: data),
           !decoded.isEmpty {
            hosts = decoded
        } else {
            hosts = PingHost.defaults
        }
        selectedHostID = hosts.first?.id
    }

    private func persistHosts() {
        if let data = try? JSONEncoder().encode(hosts) {
            UserDefaults.standard.set(data, forKey: "pp_ping_hosts")
        }
    }

    var selectedHost: PingHost? {
        hosts.first(where: { $0.id == selectedHostID }) ?? hosts.first
    }

    func select(_ host: PingHost) {
        guard selectedHostID != host.id else { return }
        stopLive()
        selectedHostID = host.id
        liveSamples = []
        liveStats = PingSummary()
        if isLiveRunning { startLive() }
    }

    func addHost(name: String, host: String, tcpPort: Int?) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let newHost = PingHost(name: title.isEmpty ? trimmed : title, host: trimmed, tcpPort: tcpPort, icon: tcpPort == nil ? "dot.radiowaves.left.and.right" : "network")
        hosts.append(newHost)
        select(newHost)
    }

    func removeHost(_ host: PingHost) {
        guard hosts.count > 1 else { return }
        let wasSelected = host.id == selectedHostID
        hosts.removeAll { $0.id == host.id }
        batchResults[host.id] = nil
        batchSummary[host.id] = nil
        if wasSelected {
            stopLive()
            selectedHostID = hosts.first?.id
            liveSamples = []
            liveStats = PingSummary()
        }
    }

    func startLive() {
        guard let host = selectedHost else { return }
        liveTask?.cancel()
        isLiveRunning = true
        liveTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                let value = await PingEngine.pingOnce(host: host.host, timeoutMs: 900, tcpPort: host.tcpPort)
                if Task.isCancelled { break }
                await MainActor.run {
                    self.liveSamples.append(PingSample(time: Date(), latency: value))
                    if self.liveSamples.count > self.historyLimit {
                        self.liveSamples.removeFirst(self.liveSamples.count - self.historyLimit)
                    }
                    self.liveStats = PingSummary.from(samples: self.liveSamples)
                }
                let ns = UInt64(max(0.3, self.interval) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: ns)
            }
        }
    }

    func stopLive() {
        liveTask?.cancel()
        liveTask = nil
        isLiveRunning = false
    }

    func clearLive() {
        liveSamples = []
        liveStats = PingSummary()
    }

    func pingSelectedOnce() async {
        guard let host = selectedHost else { return }
        let v = await PingEngine.pingOnce(host: host.host, timeoutMs: 1500, tcpPort: host.tcpPort)
        liveSamples.append(PingSample(time: Date(), latency: v))
        if liveSamples.count > historyLimit { liveSamples.removeFirst(liveSamples.count - historyLimit) }
        liveStats = PingSummary.from(samples: liveSamples)
    }

    func runBatch(count: Int = 4) {
        batchTask?.cancel()
        let targets = hosts
        batchResults = [:]
        batchSummary = [:]
        batchTesting = Set(targets.map { $0.id })
        batchTask = Task { [weak self] in
            guard let self else { return }
            await withTaskGroup(of: (UUID, [Double?]).self) { group in
                for host in targets {
                    group.addTask {
                        let values = await PingEngine.sample(host: host.host, count: count, timeoutMs: 700, tcpPort: host.tcpPort)
                        return (host.id, values)
                    }
                }
                for await (id, values) in group {
                    if Task.isCancelled { continue }
                    self.batchResults[id] = values
                    self.batchTesting.remove(id)
                    let samples = values.map { PingSample(time: Date(), latency: $0) }
                    self.batchSummary[id] = PingSummary.from(samples: samples)
                }
            }
        }
    }
}

// MARK: - DNS Lab model

@MainActor
final class DNSLabService: ObservableObject {
    @Published var providers: [DNSProvider] = DNSProvider.all
    @Published var results: [DNSBenchmarkResult]
    @Published var isBenchmarking = false
    @Published var progress: Double = 0
    @Published var statusMessage = ""
    @Published var testDomain: String = "google.com"
    @Published var currentDNSServers: [String] = []
    @Published var activeInterfaceName: String = "—"
    @Published var activeServiceName: String = "Wi-Fi"
    @Published var lastAppliedProvider: DNSProvider? = nil
    static let domainPool: [String] = ["google.com", "cloudflare.com", "github.com", "wikipedia.org", "amazon.com", "reddit.com"]
    @Published var benchmarkDomains: [String] = Array(DNSLabService.domainPool.prefix(4))
    @Published var pingProviderID: String? = nil
    @Published var pingSamples: [PingSample] = []
    @Published var pingStats = PingSummary()
    @Published var isPinging = false
    @Published var pingCount: Int = 6
    @Published var resolvingProvider: DNSProvider? = nil
    @Published var resolvingResult: DNSAnswer? = nil
    @Published var resolvingDomain: String = "chatgpt.com"

    private var pingTask: Task<Void, Never>?

    init() {
        results = DNSProvider.all.map { DNSBenchmarkResult(provider: $0) }
        lastAppliedProvider = DNSProvider.all.first
    }

    func refreshCurrentDNS() async {
        let env = await EnvironmentService.readEnvironment(includePublicIP: false, includeGeo: false)
        currentDNSServers = env.dnsServers
        activeInterfaceName = env.interfaceName
        activeServiceName = env.serviceName
    }

    /// Queries every provider and every domain in parallel. Worst case is one timeout (~1.4 s), not 20 x 4.
    func benchmark() async {
        guard !isBenchmarking else { return }
        isBenchmarking = true
        defer { isBenchmarking = false }
        progress = 0
        statusMessage = "Benchmarking \(providers.count) resolvers in parallel…"
        results = providers.map { DNSBenchmarkResult(provider: $0, results: [], isTesting: true) }
        let domains = benchmarkDomains
        let started = Date()
        var done = 0
        await withTaskGroup(of: DNSBenchmarkResult.self) { group in
            for p in providers {
                group.addTask {
                    var r = DNSBenchmarkResult(provider: p)
                    let answers = await withTaskGroup(of: (Int, DNSAnswer).self) { inner in
                        for (i, domain) in domains.enumerated() {
                            inner.addTask {
                                let ans = await offload { DNSClient.syncQuery(server: p.primaryIP, domain: domain, timeout: 1.4) }
                                return (i, ans)
                            }
                        }
                        var collected: [(Int, DNSAnswer)] = []
                        for await item in inner { collected.append(item) }
                        return collected
                    }
                    r.results = answers.sorted { $0.0 < $1.0 }.map { $0.1 }
                    return r
                }
            }
            for await r in group {
                if let idx = results.firstIndex(where: { $0.provider.id == r.provider.id }) {
                    results[idx] = r
                }
                done += 1
                progress = Double(done) / Double(max(providers.count, 1))
            }
        }
        let elapsed = Date().timeIntervalSince(started)
        let okCount = results.filter { $0.avgMs != nil }.count
        statusMessage = String(format: "Benchmark complete in %.1f s. %d of %d resolvers replied.", elapsed, okCount, providers.count)
    }

    func sortedResults() -> [DNSBenchmarkResult] {
        results.sorted { a, b in
            switch (a.avgMs, b.avgMs) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.provider.name < b.provider.name
            }
        }
    }

    var fastestProvider: DNSBenchmarkResult? {
        results.filter { $0.avgMs != nil && $0.successRate >= 0.5 }.min(by: { ($0.avgMs ?? 9999) < ($1.avgMs ?? 9999) })
    }

    func startDNSPing(provider: DNSProvider, domain: String, count: Int) {
        pingTask?.cancel()
        pingProviderID = provider.id
        pingSamples = []
        pingStats = PingSummary()
        isPinging = true
        let host = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetDomain = host.isEmpty ? "google.com" : host
        pingTask = Task { [weak self] in
            guard let self else { return }
            for i in 0..<count {
                if Task.isCancelled { break }
                let ans = await offload { DNSClient.syncQuery(server: provider.primaryIP, domain: targetDomain, timeout: 1.6) }
                let latency = ans.latencyMs
                if Task.isCancelled { break }
                self.pingSamples.append(PingSample(time: Date(), latency: ans.ok ? latency : nil))
                self.pingStats = PingSummary.from(samples: self.pingSamples)
                if i < count - 1 { try? await Task.sleep(nanoseconds: 50_000_000) }
            }
            if !Task.isCancelled { self.isPinging = false }
        }
    }

    func stopDNSPing() {
        pingTask?.cancel()
        isPinging = false
    }

    func resolve(provider: DNSProvider, domain: String) async {
        let host = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        resolvingProvider = provider
        resolvingDomain = host
        resolvingResult = nil
        let ans = await offload { DNSClient.syncQuery(server: provider.primaryIP, domain: host, timeout: 2.5) }
        resolvingResult = ans
    }

    func applyDNS(_ provider: DNSProvider) async {
        statusMessage = "Applying \(provider.name)…"
        let env = await EnvironmentService.readEnvironment(includePublicIP: false, includeGeo: false)
        activeServiceName = env.serviceName
        let service = env.serviceName
        let cmd = "networksetup -setdnsservers \"\(service)\" \(provider.primaryIP) \(provider.secondaryIP) && dscacheutil -flushcache && killall -HUP mDNSResponder"
        let res = await Shell.runAdmin(cmd)
        if res.ok {
            lastAppliedProvider = provider
            statusMessage = "DNS applied successfully: \(provider.name) on \(service)."
            await refreshCurrentDNS()
        } else {
            let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
            statusMessage = "Failed to apply DNS: \(msg.isEmpty ? "authorization cancelled" : msg)"
        }
    }

    func resetToDefault() async {
        statusMessage = "Resetting DNS to DHCP…"
        let env = await EnvironmentService.readEnvironment(includePublicIP: false, includeGeo: false)
        activeServiceName = env.serviceName
        let cmd = "networksetup -setdnsservers \"\(env.serviceName)\" Empty && dscacheutil -flushcache && killall -HUP mDNSResponder"
        let res = await Shell.runAdmin(cmd)
        if res.ok {
            lastAppliedProvider = nil
            statusMessage = "DNS reset to automatic (DHCP)."
            await refreshCurrentDNS()
        } else {
            let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
            statusMessage = "Failed to reset DNS: \(msg.isEmpty ? "authorization cancelled" : msg)"
        }
    }

    func flushCache() async {
        let res = await Shell.runAdmin("dscacheutil -flushcache && killall -HUP mDNSResponder")
        if res.ok {
            statusMessage = "DNS cache flushed."
        } else {
            let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
            statusMessage = "Failed to flush DNS cache: \(msg.isEmpty ? "authorization cancelled" : msg)"
        }
    }
}

extension DNSClient {
    /// Synchronous convenience wrapper for use on background queues.
    static func syncQuery(server: String, domain: String, timeout: TimeInterval = 2.2) -> DNSAnswer {
        let payload = buildQuery(id: UInt16.random(in: 1...65000), domain: domain)
        let res = NetProbe.udpExchange(ip: server, port: 53, payload: payload, timeout: timeout)
        guard let data = res.data else {
            return DNSAnswer(ok: false, rcode: -1, ips: [], latencyMs: res.ms, error: res.error ?? "no response")
        }
        if data.count >= 2 && payload[0...1] != data[0...1] {
            return DNSAnswer(ok: false, rcode: -1, ips: [], latencyMs: res.ms, error: "mismatched reply")
        }
        let parsed = parse(data)
        if parsed.rcode == 0 {
            return DNSAnswer(ok: true, rcode: 0, ips: parsed.ips, latencyMs: res.ms, error: "")
        } else if parsed.rcode == 3 {
            return DNSAnswer(ok: false, rcode: 3, ips: [], latencyMs: res.ms, error: "NXDOMAIN")
        }
        return DNSAnswer(ok: false, rcode: parsed.rcode, ips: parsed.ips, latencyMs: res.ms, error: "DNS error \(parsed.rcode)")
    }
}
