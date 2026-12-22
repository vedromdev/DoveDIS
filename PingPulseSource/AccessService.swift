import Foundation
import SwiftUI

enum AccessProbe {
    static func probe(target: ProbeTarget) async -> AccessResult {
        var result = AccessResult(target: target, status: .testing, checkedAt: Date())

        async let truthTask = EnvironmentService.resolveViaDoH(domain: target.host, timeout: 3.2)
        let sysIPs = await offload { NetProbe.resolveIPv4(target.host) }
        let truthIPs = await truthTask
        result.systemIPs = sysIPs
        result.truthIPs = truthIPs

        let suspicious = sysIPs.filter { NetProbe.isSuspiciousDNSIP($0) }
        var usableIPs = sysIPs.filter { !NetProbe.isSuspiciousDNSIP($0) }
        let dohAvailable = !truthIPs.isEmpty

        // DNS layer checks
        if !truthIPs.isEmpty && !sysIPs.isEmpty && usableIPs.isEmpty && !suspicious.isEmpty {
            result.status = .dnsBlocked
            result.dnsTampered = true
            result.detail = "System DNS returned a sinkhole address (\(suspicious[0])) while public DoH resolved \(truthIPs[0])."
            return result
        }
        if sysIPs.isEmpty {
            if dohAvailable {
                result.status = .dnsBlocked
                result.dnsTampered = true
                result.detail = "System DNS did not resolve this domain, but public DoH resolved \(truthIPs[0])."
            } else {
                result.status = .unreachable
                result.detail = "DNS resolution failed on both system DNS and public DoH."
            }
            return result
        }
        if usableIPs.isEmpty { usableIPs = sysIPs }
        if dohAvailable && !suspicious.isEmpty {
            result.dnsTampered = true
        }

        // TCP layer
        let ip = usableIPs[0]
        let tcp = await offload { NetProbe.tcpConnect(ip: ip, port: 443, timeout: 2.5) }
        if !tcp.ok {
            if tcp.detail == "timeout" {
                result.status = .timeout
                result.detail = "DNS resolved to \(ip) but TCP 443 got no response (IP blocked or blackholed)."
            } else {
                result.status = .connectionBlocked
                result.detail = "TCP 443 to \(ip) failed: \(tcp.detail)."
            }
            return result
        }

        // TLS + HTTP layer
        let http = await HTTPProbe.fetch(urlString: "https://\(target.host)/", timeout: 4.8)
        result.latencyMs = http.latencyMs
        if http.reachable {
            result.status = .accessible
            result.httpStatus = http.httpStatus
            if let st = http.httpStatus {
                result.detail = "HTTP \(st) in \(latencyLabel(http.latencyMs))."
            } else {
                result.detail = "TLS handshake and HTTP response succeeded."
            }
            if result.dnsTampered { result.detail += " DNS answer differs from public DoH." }
            return result
        }
        let code = http.errorCode ?? 0
        switch code {
        case NSURLErrorTimedOut:
            result.status = .timeout
            result.detail = "TCP 443 opened but TLS/HTTP timed out (possible SNI throttling or reset)."
        case NSURLErrorCannotFindHost:
            result.status = .dnsBlocked
            result.detail = "TLS request could not find host."
        case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet:
            result.status = .connectionBlocked
            result.detail = "TCP 443 opened but the connection was dropped during TLS/HTTP: \(http.errorText)"
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateNotYetValid, NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorClientCertificateRejected, NSURLErrorClientCertificateRequired:
            result.status = .tlsBlocked
            result.detail = "TCP 443 works, but the TLS handshake failed. This is typical of SNI-based filtering: \(http.errorText)"
        default:
            result.status = .error
            result.detail = "TCP 443 works, request failed: \(http.errorText) (code \(code))."
        }
        return result
    }
}

@MainActor
final class AccessService: ObservableObject {
    @Published var results: [String: AccessResult] = [:]
    @Published var isScanning = false
    @Published var progress: Double = 0
    @Published var completed: Int = 0
    @Published var total: Int = 0
    @Published var lastScanDate: Date? = nil
    @Published var currentTargetName: String = ""
    @Published var customDomain: String = ""
    @Published var customResult: AccessResult? = nil
    @Published var isCustomTesting = false
    @Published var concurrency: Int = 24
    @Published var scanScope: String = "All"

    var orderedResults: [AccessResult] {
        ProbeTarget.all.compactMap { results[$0.host] }
    }

    func result(for target: ProbeTarget) -> AccessResult {
        results[target.host] ?? AccessResult(target: target, status: .pending)
    }

    func scan(targets: [ProbeTarget] = ProbeTarget.all) async {
        guard !isScanning else { return }
        isScanning = true
        progress = 0
        completed = 0
        total = targets.count
        currentTargetName = ""
        for t in targets {
            results[t.host] = AccessResult(target: t, status: .pending)
        }
        // Worker pool: every target starts at once, but at most `concurrency` probes run together.
        // A slow target never blocks a whole chunk, so the scan ends as soon as the last probe does.
        let gate = AsyncGate(max(1, concurrency))
        await withTaskGroup(of: AccessResult.self) { group in
            for t in targets {
                group.addTask {
                    await gate.acquire()
                    let r = await AccessProbe.probe(target: t)
                    await gate.release()
                    return r
                }
            }
            for await r in group {
                results[r.target.host] = r
                completed += 1
                progress = total > 0 ? Double(completed) / Double(total) : 0
                currentTargetName = r.target.name
            }
        }
        isScanning = false
        lastScanDate = Date()
    }

    func testCustom() async {
        let raw = customDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        var host = raw
        if let url = URL(string: raw), let h = url.host { host = h }
        host = host.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        if let slash = host.firstIndex(of: "/") { host = String(host[..<slash]) }
        guard !host.isEmpty else { return }
        isCustomTesting = true
        let target = ProbeTarget(name: host, host: host, category: .web, note: "Custom target")
        customResult = AccessResult(target: target, status: .testing)
        let r = await AccessProbe.probe(target: target)
        customResult = r
        isCustomTesting = false
    }

    // MARK: Aggregates

    func summary(for category: TargetCategory? = nil) -> (total: Int, accessible: Int, blocked: Int, timeouts: Int, tested: Int) {
        let targets = ProbeTarget.all.filter { category == nil || $0.category == category }
        var total = 0, accessible = 0, blocked = 0, timeouts = 0, tested = 0
        for t in targets {
            guard let r = results[t.host], r.status != .pending, r.status != .testing else { continue }
            tested += 1
            total += 1
            if r.status == .accessible { accessible += 1 }
            else if r.status.isBlocked { blocked += 1 }
            else { timeouts += 1 }
        }
        return (total, accessible, blocked, timeouts, tested)
    }

    var testedCount: Int { summary().tested }
    var allTested: Bool { testedCount >= ProbeTarget.all.count }

    var opennessScore: Double {
        let s = summary()
        guard s.tested > 0 else { return 0 }
        return Double(s.accessible) / Double(s.tested)
    }

    var blockedCount: Int { summary().blocked }
    var timeoutCount: Int { summary().timeouts }
    var accessibleCount: Int { summary().accessible }

    var verdictTitle: String {
        let s = summary()
        guard s.tested > 0 else { return "Not scanned" }
        let failRatio = Double(s.tested - s.accessible) / Double(s.tested)
        let blockRatio = Double(s.blocked) / Double(s.tested)
        if s.blocked == 0 && s.timeouts <= 1 && failRatio < 0.03 { return "Open Internet" }
        if blockRatio < 0.05 && failRatio < 0.12 { return "Light Filtering" }
        if blockRatio < 0.20 && failRatio < 0.35 { return "Moderate Censorship" }
        return "Heavy Censorship"
    }

    var verdictColor: Color {
        let s = summary()
        guard s.tested > 0 else { return Theme.faint }
        let failRatio = Double(s.tested - s.accessible) / Double(s.tested)
        let blockRatio = Double(s.blocked) / Double(s.tested)
        if s.blocked == 0 && s.timeouts <= 1 && failRatio < 0.03 { return Theme.green }
        if blockRatio < 0.05 && failRatio < 0.12 { return Color(red: 0.55, green: 0.90, blue: 0.42) }
        if blockRatio < 0.20 && failRatio < 0.35 { return Theme.orange }
        return Theme.red
    }

    var filterTypeSummary: String {
        let vals = results.values.filter { $0.checkedAt != nil && $0.status != .pending && $0.status != .testing }
        var dns = 0, tls = 0, conn = 0, timeout = 0
        for r in vals {
            switch r.status {
            case .dnsBlocked: dns += 1
            case .tlsBlocked: tls += 1
            case .connectionBlocked: conn += 1
            case .timeout: timeout += 1
            default: break
            }
        }
        var parts: [String] = []
        if dns > 0 { parts.append("DNS filtering (\(dns))") }
        if tls > 0 { parts.append("SNI/TLS filtering (\(tls))") }
        if conn > 0 { parts.append("IP blocking (\(conn))") }
        if timeout > 0 { parts.append("Timeouts / throttling (\(timeout))") }
        return parts.isEmpty ? "No filtering signatures found" : parts.joined(separator: " · ")
    }

    var aiSummary: (total: Int, accessible: Int, tested: Int, blockedNames: [String]) {
        let targets = ProbeTarget.all.filter { $0.category == .ai }
        var acc = 0, tested = 0
        var blocked: [String] = []
        for t in targets {
            guard let r = results[t.host], let _ = r.checkedAt else { continue }
            tested += 1
            if r.status == .accessible { acc += 1 } else { blocked.append(t.name) }
        }
        return (targets.count, acc, tested, blocked)
    }

    var categoryScores: [(TargetCategory, Int, Int)] {
        TargetCategory.allCases.map { cat in
            let s = summary(for: cat)
            return (cat, s.accessible, s.tested)
        }
    }
}

/// Bounds how many async jobs run at the same time.
actor AsyncGate {
    private var available: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(_ limit: Int) { available = max(1, limit) }

    func acquire() async {
        if available > 0 {
            available -= 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if let next = waiters.first {
            waiters.removeFirst()
            next.resume()
        } else {
            available += 1
        }
    }
}

extension HTTPProbe {
    /// GET with a small Range so servers return quickly. Falls back cleanly for HEAD-hostile servers.
    static func fetch(urlString: String, timeout: TimeInterval = 6) async -> TLSHTTPResult {
        guard let url = URL(string: urlString) else {
            return TLSHTTPResult(reachable: false, httpStatus: nil, latencyMs: nil, errorCode: nil, errorText: "bad url")
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = "GET"
        req.setValue("bytes=0-2047", forHTTPHeaderField: "Range")
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let start = DispatchTime.now().uptimeNanoseconds
        do {
            let (_, response) = try await session.data(for: req)
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            let status = (response as? HTTPURLResponse)?.statusCode
            return TLSHTTPResult(reachable: true, httpStatus: status, latencyMs: ms, errorCode: nil, errorText: "")
        } catch {
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            let ns = error as NSError
            return TLSHTTPResult(reachable: false, httpStatus: nil, latencyMs: ms, errorCode: ns.domain == NSURLErrorDomain ? ns.code : nil, errorText: ns.localizedDescription)
        }
    }
}
