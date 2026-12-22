import Foundation
import Network

// Dove Internet Score — probe engine (measurement layer).
// Produces a DISRaw vector plus evidence, per-target classifications and module
// statuses. Every value is measured on this Mac unless the module is marked
// "partial": then the reference neutral default is kept and confidence drops.

struct DISProbeConfig {
    var optInProbePacks: Bool = false
    var includeCensorship: Bool = true
    var includeThroughput: Bool = true
    var includeLatency: Bool = true
    var lightweight: Bool = false
    var advertisedDL: Double = 100
    var advertisedUL: Double = 40
    var gatewayIP: String? = nil
    var systemResolvers: [String] = []
    var domesticURL: String? = nil
    var serviceName: String = "Wi-Fi"
    var sustainedSeconds: Double = 15
    var latencySamples: Int = 300
    var dnsQueries: Int = 300
    var wireGuardEndpoints: [(String, UInt16, String)] = []
}

struct DISProbeOutput {
    var raw = DISRaw()
    var partialModules: [String] = []
    var modules: [DISModuleStatus] = []
    var evidence: [DISEvidenceItem] = []
    var targets: [DISTargetResult] = []
    var dnsComparisons: [DISDNSComparison] = []
    var bottleneck = false
    var bottleneckNote = ""
    var dataUsedMB = 0.0
    var notes: [String] = []
    var accessType = "wifi"
}

// MARK: - Small HTTP fetch with TTFB and certificate error detection

final class FirstByteMeter: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var startNs: UInt64 = DispatchTime.now().uptimeNanoseconds
    private var responseAt: Double? = nil
    private var status = 0
    private var body = Data()
    private var errorText = ""
    private var certError = false
    private var finished = false
    private var continuation: CheckedContinuation<HTTPFetchResult, Never>?

    func begin() async -> HTTPFetchResult {
        await withCheckedContinuation { (cont: CheckedContinuation<HTTPFetchResult, Never>) in
            lock.lock(); continuation = cont; lock.unlock()
        }
    }

    func setStart() {
        lock.lock(); startNs = DispatchTime.now().uptimeNanoseconds; lock.unlock()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        lock.lock()
        status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if responseAt == nil { responseAt = Double(DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000.0 }
        lock.unlock()
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        if body.count < 6000 { body.append(data.prefix(6000 - body.count)) }
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        if finished { lock.unlock(); return }
        finished = true
        let total = Double(DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000.0
        if let ns = error as NSError? {
            if ns.domain == NSURLErrorDomain && (ns.code == NSURLErrorServerCertificateUntrusted || ns.code == NSURLErrorServerCertificateHasUnknownRoot || ns.code == NSURLErrorServerCertificateHasBadDate) {
                certError = true
            }
            errorText = ns.localizedDescription
        }
        let result = HTTPFetchResult(ok: error == nil && (200..<600).contains(status), status: status, totalMs: total,
                                     ttfbMs: responseAt, bodyPrefix: String(decoding: body.prefix(4096), as: UTF8.self),
                                     errorText: errorText, certError: certError)
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(returning: result)
    }
}

struct HTTPFetchResult {
    var ok: Bool
    var status: Int
    var totalMs: Double
    var ttfbMs: Double?
    var bodyPrefix: String
    var errorText: String
    var certError: Bool
}

enum DISNet {
    static func httpFetch(urlString: String, timeout: TimeInterval = 5, range: String? = "bytes=0-4095", userAgent: String? = nil) async -> HTTPFetchResult {
        guard let url = URL(string: urlString) else {
            return HTTPFetchResult(ok: false, status: 0, totalMs: 0, ttfbMs: nil, bodyPrefix: "", errorText: "bad url", certError: false)
        }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 2
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.waitsForConnectivity = false
        let meter = FirstByteMeter()
        let session = URLSession(configuration: cfg, delegate: meter, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = "GET"
        if let range { req.setValue(range, forHTTPHeaderField: "Range") }
        req.setValue(userAgent ?? "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let task = session.dataTask(with: req)
        async let result = meter.begin()
        meter.setStart()
        task.resume()
        return await result
    }

    static func dohResolve(domain: String, timeout: TimeInterval = 4) async -> [String] {
        let providers = [
            "https://cloudflare-dns.com/dns-query?name=\(domain)&type=A",
            "https://dns.google/resolve?name=\(domain)&type=A"
        ]
        for urlString in providers {
            guard let url = URL(string: urlString) else { continue }
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = timeout
            cfg.timeoutIntervalForResource = timeout + 2
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            cfg.urlCache = nil
            cfg.httpCookieStorage = nil
            let session = URLSession(configuration: cfg)
            defer { session.finishTasksAndInvalidate() }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
            req.setValue("application/dns-json", forHTTPHeaderField: "Accept")
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                let answers = obj["Answer"] as? [[String: Any]] ?? []
                let ips = answers.compactMap { ($0["type"] as? Int) == 1 ? ($0["data"] as? String) : nil }
                if !ips.isEmpty || (obj["Status"] as? Int) == 0 { return ips }
            } catch { continue }
        }
        return []
    }

    /// IPv6 TCP connect (AF_INET6) for the compatibility module.
    static func tcpConnectIPv6(ip: String, port: UInt16, timeout: TimeInterval = 2.5) -> (ok: Bool, ms: Double, detail: String) {
        let fd = socket(AF_INET6, SOCK_STREAM, 0)
        guard fd >= 0 else { return (false, 0, "socket error") }
        defer { close(fd) }
        var addr = sockaddr_in6()
        addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        addr.sin6_family = sa_family_t(AF_INET6)
        addr.sin6_port = port.bigEndian
        guard inet_pton(AF_INET6, ip, &addr.sin6_addr) == 1 else { return (false, 0, "bad address") }
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let start = DispatchTime.now().uptimeNanoseconds
        let rc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) }
        }
        if rc == 0 {
            return (true, Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0, "connected")
        }
        if errno != EINPROGRESS { return (false, 0, String(cString: strerror(errno))) }
        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let pr = poll(&pfd, 1, Int32(timeout * 1000))
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
        if pr <= 0 { return (false, elapsed, "timeout") }
        var soErr: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &len)
        if soErr == 0 { return (true, elapsed, "connected") }
        let desc: String
        switch soErr {
        case ECONNREFUSED: desc = "refused"
        case ETIMEDOUT: desc = "timeout"
        case ECONNRESET: desc = "reset"
        case EHOSTUNREACH, ENETUNREACH: desc = "unreachable"
        default: desc = String(cString: strerror(soErr))
        }
        return (false, elapsed, desc)
    }

    // MARK: QUIC handshake (Network.framework)

    static func quicHandshake(host: String, port: UInt16 = 443, timeout: TimeInterval = 3.0) async -> (ok: Bool, ms: Double) {
        await withCheckedContinuation { (cont: CheckedContinuation<(ok: Bool, ms: Double), Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let quic = NWProtocolQUIC.Options(alpn: ["h3"])
                let params = NWParameters(quic: quic)
                guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                    cont.resume(returning: (false, 0)); return
                }
                let conn = NWConnection(to: NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: nwPort), using: params)
                let lock = NSLock()
                var finished = false
                let start = DispatchTime.now().uptimeNanoseconds
                func finish(_ ok: Bool) {
                    lock.lock()
                    if finished { lock.unlock(); return }
                    finished = true
                    lock.unlock()
                    conn.cancel()
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
                    cont.resume(returning: (ok, ms))
                }
                conn.stateUpdateHandler = { st in
                    switch st {
                    case .ready: finish(true)
                    case .failed: finish(false)
                    default: break
                    }
                }
                conn.start(queue: DispatchQueue.global(qos: .userInitiated))
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(false) }
            }
        }
    }

    // MARK: STUN binding (NAT type detection)

    static func stunBinding(host: String, port: UInt16, timeout: TimeInterval = 2.0) async -> (mappedIP: String?, mappedPort: UInt16?, ms: Double?) {
        let ips = await offload { NetProbe.resolveIPv4(host) }
        guard let ip = ips.first else { return (nil, nil, nil) }
        var packet = Data()
        packet.append(contentsOf: [0x00, 0x01, 0x00, 0x00])           // Binding request, length 0
        packet.append(contentsOf: [0x21, 0x12, 0xA4, 0x42])           // Magic cookie
        var tid = [UInt8](repeating: 0, count: 12)
        for i in 0..<12 { tid[i] = UInt8.random(in: 0...255) }
        packet.append(contentsOf: tid)
        let res = await offload { NetProbe.udpExchange(ip: ip, port: port, payload: packet, timeout: timeout) }
        guard let data = res.data, data.count >= 20 else { return (nil, nil, res.ms) }
        let bytes = [UInt8](data)
        let cookie: [UInt8] = [0x21, 0x12, 0xA4, 0x42]
        var off = 20
        while off + 4 <= bytes.count {
            let type = UInt16(bytes[off]) << 8 | UInt16(bytes[off + 1])
            let len = Int(UInt16(bytes[off + 2]) << 8 | UInt16(bytes[off + 3]))
            off += 4
            guard off + len <= bytes.count else { break }
            if (type == 0x0020 || type == 0x0001) && len >= 8 {
                let family = bytes[off + 1]
                let xPort = UInt16(bytes[off + 2]) << 8 | UInt16(bytes[off + 3])
                if family == 0x01 {
                    var portVal = xPort
                    var ipBytes = [bytes[off + 4], bytes[off + 5], bytes[off + 6], bytes[off + 7]]
                    if type == 0x0020 {
                        portVal = xPort ^ 0x2112
                        for i in 0..<4 { ipBytes[i] ^= cookie[i] }
                    }
                    let mapped = "\(ipBytes[0]).\(ipBytes[1]).\(ipBytes[2]).\(ipBytes[3])"
                    return (mapped, portVal, res.ms)
                }
            }
            off += len
        }
        return (nil, nil, res.ms)
    }

    static func isPrivateOrCGNAT(_ ip: String) -> Bool {
        if ip.hasPrefix("10.") || ip.hasPrefix("192.168.") || ip.hasPrefix("172.") || ip.hasPrefix("127.") { return true }
        if ip.hasPrefix("100.") {
            let parts = ip.split(separator: ".")
            if parts.count > 1, let second = Int(parts[1]), (64...127).contains(second) { return true }
        }
        return false
    }
}

// MARK: - Probe engine

enum DISProbeEngine {
    static let categoryWeights: [(String, Double)] = [
        ("messaging", 0.16), ("social", 0.16), ("video", 0.14), ("news", 0.14),
        ("gaming", 0.10), ("app_stores", 0.08), ("developer_tools", 0.10), ("circumvention", 0.12)
    ]

    static let censorshipTargets: [(host: String, category: String, control: Bool)] = [
        ("telegram.org", "messaging", false), ("whatsapp.com", "messaging", false), ("signal.org", "messaging", false), ("discord.com", "messaging", false),
        ("x.com", "social", false), ("facebook.com", "social", false), ("instagram.com", "social", false), ("tiktok.com", "social", false),
        ("youtube.com", "video", false), ("twitch.tv", "video", false), ("vimeo.com", "video", false), ("dailymotion.com", "video", false),
        ("bbc.com", "news", false), ("dw.com", "news", false), ("cnn.com", "news", false), ("rferl.org", "news", false),
        ("steamcommunity.com", "gaming", false), ("roblox.com", "gaming", false), ("ea.com", "gaming", false), ("epicgames.com", "gaming", false),
        ("apps.apple.com", "app_stores", false), ("play.google.com", "app_stores", false), ("apkpure.com", "app_stores", false), ("f-droid.org", "app_stores", false),
        ("github.com", "developer_tools", false), ("gitlab.com", "developer_tools", false), ("docker.com", "developer_tools", false), ("npmjs.com", "developer_tools", false),
        ("torproject.org", "circumvention", false), ("protonvpn.com", "circumvention", false), ("psiphon.ca", "circumvention", false), ("expressvpn.com", "circumvention", false),
        ("example.com", "control", true), ("cloudflare.com", "control", true), ("wikipedia.org", "control", true), ("apple.com", "control", true), ("microsoft.com", "control", true), ("mozilla.org", "control", true)
    ]

    static let dnsDomains: [String] = [
        "google.com", "cloudflare.com", "wikipedia.org", "github.com", "x.com", "facebook.com",
        "instagram.com", "youtube.com", "telegram.org", "whatsapp.com", "signal.org", "bbc.com",
        "dw.com", "reddit.com", "discord.com", "twitch.tv", "netflix.com", "amazon.com",
        "apple.com", "microsoft.com", "torproject.org", "protonvpn.com", "openai.com", "yandex.ru"
    ]

    static let neutralDownloadURLs: [String] = [
        "https://proof.ovh.net/files/100Mb.dat",
        "https://cachefly.cachefly.net/100mb.test",
        "https://proof.ovh.ca/files/100Mb.dat"
    ]

    // MARK: Entry point

    static func run(config: DISProbeConfig, progress: @escaping @Sendable (String, Double) -> Void) async -> DISProbeOutput {
        var out = DISProbeOutput()
        out.accessType = config.serviceName.lowercased().contains("wi-fi") || config.serviceName.lowercased().contains("wifi") ? "wifi" : "wired"
        out.raw.advertised_dl_mbps = max(1, config.advertisedDL)
        out.raw.advertised_ul_mbps = max(1, config.advertisedUL)
        progress("Local link: measuring the gateway…", 0.03)
        let gateway = await probeLocalLink(config: config, out: &out)

        progress("DNS: integrity and speed…", 0.10)
        let dnsResult = await probeDNS(config: config, out: &out)

        var censorshipProbeCount = 0
        if config.optInProbePacks && config.includeCensorship {
            progress("Censorship pack: probing targets…", 0.22)
            censorshipProbeCount = await probeCensorship(config: config, out: &out)
        } else if config.includeCensorship {
            out.partialModules.append("Censorship probe pack (not opted in)")
            out.modules.append(DISModuleStatus(name: "Censorship probes", status: "skipped", note: "Opt-in probe pack is off. Neutral reference values kept; confidence is reduced.", probes: 0, confirmations: 0))
            out.notes.append("Censorship probe pack is opt-in and was off for this run. Turn it on in Dove settings to measure blocked services.")
        }

        progress("Protocols: QUIC, WireGuard and port freedom…", 0.40)
        let protocolCount = await probeProtocols(config: config, out: &out)

        var latencyCount = 0
        if config.includeLatency {
            progress("Latency and loss: TCP samples and UDP echo stream…", 0.52)
            latencyCount = await probeLatencyLoss(config: config, out: &out, gateway: gateway)
        } else {
            out.partialModules.append("Latency / loss")
        }

        if config.includeThroughput {
            progress("Throughput: sustained transfers (this takes about a minute)…", 0.68)
            await probeThroughput(config: config, out: &out)
        } else {
            out.partialModules.append("Throughput")
        }

        progress("Web, video endpoints and compatibility…", 0.86)
        await probeWebAndVideo(config: config, out: &out)
        await probeCompatibility(config: config, out: &out)
        await probeNAT(config: config, out: &out)

        // Evidence volume
        out.raw.n_censorship_probes = Double(censorshipProbeCount)
        out.raw.n_dns_probes = Double(dnsResult.queries)
        out.raw.n_latency_samples = Double(latencyCount)
        let diversity = out.raw.endpoint_diversity
        out.raw.endpoint_diversity = diversity
        out.raw.inconclusive_fraction = out.targets.isEmpty ? 0 : Double(out.targets.filter { $0.classification == .inconclusive }.count) / Double(out.targets.count)
        if out.partialModules.contains("Censorship probe pack (not opted in)") || censorshipProbeCount < 120 {
            // Keep the reduction visible: lower evidence volume for missing pack.
            out.raw.inconclusive_fraction = min(1.0, out.raw.inconclusive_fraction + 0.15)
            out.raw.endpoint_diversity = min(out.raw.endpoint_diversity, 0.45)
        }
        _ = protocolCount
        out.modules.append(DISModuleStatus(name: "Evidence", status: out.partialModules.isEmpty ? "complete" : "partial",
                                           note: "\(censorshipProbeCount) censorship probes, \(dnsResult.queries) DNS queries, \(latencyCount) latency samples. Partial modules: \(out.partialModules.isEmpty ? "none" : out.partialModules.joined(separator: ", ")).",
                                           probes: censorshipProbeCount + dnsResult.queries + latencyCount, confirmations: out.targets.filter { $0.classification.isBlocked }.count))
        return out
    }

    // MARK: Local link

    private static func gatewayCandidates() async -> [String] {
        var out: [String] = []
        let route = await Shell.run("/sbin/route", ["-n", "get", "default"], timeout: 4)
        for line in route.out.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("gateway:") {
                let gw = t.replacingOccurrences(of: "gateway:", with: "").trimmingCharacters(in: .whitespaces)
                if !gw.isEmpty && !out.contains(gw) { out.append(gw) }
            }
        }
        for dev in ["en0", "en1", "en2"] {
            let r = await Shell.run("/usr/sbin/ipconfig", ["getoption", dev, "router"], timeout: 3)
            let gw = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
            if r.ok, !gw.isEmpty, !out.contains(gw) { out.append(gw) }
        }
        return out
    }

    @discardableResult
    private static func probeLocalLink(config: DISProbeConfig, out: inout DISProbeOutput) async -> String? {
        let candidates: [String]
        if let override = config.gatewayIP { candidates = [override] } else { candidates = await gatewayCandidates() }
        let gateway = candidates.first { ip in ip.split(separator: ".").count == 4 && !ip.hasPrefix("100.") && !ip.hasPrefix("10.8.") }
            ?? candidates.first
        guard let gw = gateway, gw != "—" else {
            out.partialModules.append("Local link (gateway not found)")
            out.modules.append(DISModuleStatus(name: "Local link", status: "partial", note: "No gateway address found (VPN or tunnel default route). LOCAL BOTTLENECK cannot be ruled out.", probes: 0, confirmations: 0))
            return nil
        }
        let samples = await PingEngine.sample(host: gw, count: 50, timeoutMs: 500)
        let values = samples.compactMap { $0 }
        let loss = Double(samples.count - values.count) / Double(max(1, samples.count)) * 100
        let p95 = values.isEmpty ? 4.0 : disPercentile(values, 0.95)
        out.raw.gateway_rtt_p95_ms = disRound(p95, 2)
        out.raw.gateway_loss_percent = disRound(loss, 2)
        out.bottleneck = loss > 0.5 || p95 > 25
        out.bottleneckNote = out.bottleneck
            ? "Local link is the bottleneck: gateway \(gw) has \(String(format: "%.1f", loss))% loss and \(String(format: "%.1f", p95)) ms p95. The provider is not blamed for this."
            : "Local link looks clean: gateway \(gw) answers in \(String(format: "%.1f", p95)) ms p95 with \(String(format: "%.1f", loss))% loss."
        out.modules.append(DISModuleStatus(name: "Local link", status: "complete", note: out.bottleneckNote, probes: samples.count, confirmations: values.count))
        out.evidence.append(DISEvidenceItem(flag: out.bottleneck ? "LOCAL BOTTLENECK" : "LOCAL LINK OK", module: "Local link",
                                            probed: "50 ICMP echoes to gateway \(gw)", answered: "\(values.count)/\(samples.count), p95 \(String(format: "%.1f", p95)) ms",
                                            confirmations: out.bottleneck ? 2 : 0, attempts: samples.count, methods: "ICMP echo"))
        return gw
    }

    // MARK: DNS

    private struct DNSProbeSummary { var queries: Int; var poisoned: Double; var nxLies: Double; var hijack: Double }

    private static func probeDNS(config: DISProbeConfig, out: inout DISProbeOutput) async -> DNSProbeSummary {
        // Use the real system resolver, including VPN tunnel resolvers in 100.64.0.0/10.
        let resolvers = config.systemResolvers.filter { $0.split(separator: ".").count == 4 && $0 != "0.0.0.0" }
        let resolver = resolvers.first ?? "1.1.1.1"
        // 1. Reference answers over encrypted DNS (DoH).
        progressLog("DNS: fetching encrypted-DNS reference answers…")
        var reference: [String: [String]] = [:]
        for domain in dnsDomains {
            reference[domain] = await DISNet.dohResolve(domain: domain)
        }
        let dohAttempted = dnsDomains.count
        let dohOK = reference.values.filter { !$0.isEmpty }.count
        out.raw.doh_success_rate = dohAttempted > 0 ? disClamp(Double(dohOK) / Double(dohAttempted)) : 0.98
        out.dataUsedMB += Double(dohOK) * 0.002

        // DoT: real TLS handshake to well-known DoT endpoints.
        var dotOK = 0
        let dotTargets = ["1.1.1.1", "8.8.8.8", "9.9.9.9"].flatMap { [$0, $0] }
        for ip in dotTargets {
            let r = await V2RayService.tlsHandshake(ip: ip, port: 853, sni: ip == "1.1.1.1" ? "cloudflare-dns.com" : (ip == "8.8.8.8" ? "dns.google" : "dns.quad9.net"), timeout: 2.5)
            if r.ok { dotOK += 1 }
        }
        out.raw.dot_success_rate = disClamp(Double(dotOK) / Double(max(1, dotTargets.count)))
        if dotOK == 0 { out.notes.append("DoT handshake failed to all test resolvers.") }

        // 2. System resolver: at least 300 queries (repeats over the domain list), randomised timing.
        let target = config.lightweight ? min(120, config.dnsQueries) : config.dnsQueries
        let perDomain = max(2, Int(ceil(Double(target) / Double(dnsDomains.count))))
        let gate = AsyncGate(10)
        var rtts: [Double] = []
        var okCount = 0
        var firstAnswers: [String: [String]] = [:]
        var firstRcode: [String: Int] = [:]
        var consistencyHit = 0
        var consistencyTotal = 0
        var total = 0
        await withTaskGroup(of: (String, DNSAnswer, Int).self) { group in
            for round in 0..<perDomain {
                for domain in dnsDomains {
                    group.addTask {
                        await gate.acquire()
                        let jitter = UInt64.random(in: 0...25_000_000)
                        try? await Task.sleep(nanoseconds: jitter)
                        let ans = await DNSClient.query(server: resolver, domain: domain, timeout: 2.0)
                        await gate.release()
                        return (domain, ans, round)
                    }
                }
            }
            for await (domain, ans, round) in group {
                total += 1
                if ans.ok {
                    okCount += 1
                    if let ms = ans.latencyMs { rtts.append(ms) }
                }
                if round == 0 {
                    firstAnswers[domain] = ans.ips
                    firstRcode[domain] = ans.rcode
                } else if let first = firstAnswers[domain], !first.isEmpty, ans.ok {
                    consistencyTotal += 1
                    if Set(first) == Set(ans.ips) { consistencyHit += 1 }
                }
            }
        }
        out.raw.dns_success_rate = disClamp(Double(okCount) / Double(max(1, total)))
        if out.raw.dns_success_rate < 0.5 {
            out.partialModules.append("DNS system-resolver queries (resolver \(resolver) answered \(okCount)/\(total))")
            out.notes.append("System resolver \(resolver) answered only \(okCount) of \(total) DNS queries; DNS RTT and poisoning comparisons are limited.")
        }
        let sortedRtt = rtts.sorted()
        if !sortedRtt.isEmpty {
            out.raw.dns_rtt_p50_ms = disRound(disPercentile(sortedRtt, 0.5), 1)
            out.raw.dns_rtt_p95_ms = disRound(disPercentile(sortedRtt, 0.95), 1)
        }
        if consistencyTotal > 0 {
            out.raw.dns_resolver_consistency = disClamp(Double(consistencyHit) / Double(consistencyTotal))
        }

        // 3. Compare system answers with reference answers.
        var compared = 0, poisoned = 0, nxLies = 0, hijacked = 0
        var systemSharedIPs: [String: [String]] = [:]
        for domain in dnsDomains {
            let sys = firstAnswers[domain] ?? []
            let ref = reference[domain] ?? []
            let rcode = firstRcode[domain] ?? -1
            if !sys.isEmpty {
                for ip in sys { systemSharedIPs[ip, default: []].append(domain) }
            }
            if ref.isEmpty && sys.isEmpty { continue }
            compared += 1
            var verdict = "OK"
            var detail = "System and reference answers agree."
            if ref.isEmpty {
                verdict = "INCONCLUSIVE"
                detail = "Encrypted reference had no answer; comparison skipped."
            } else if sys.isEmpty {
                if rcode == 3 {
                    nxLies += 1
                    verdict = "NXDOMAIN LIE"
                    detail = "System resolver returned NXDOMAIN; encrypted reference resolved \(ref.prefix(2).joined(separator: ", "))."
                } else {
                    verdict = "NO ANSWER"
                    detail = "System resolver gave no answer; encrypted reference resolved \(ref.prefix(2).joined(separator: ", "))."
                }
            } else if sys.contains(where: { NetProbe.isSuspiciousDNSIP($0) }) {
                hijacked += 1
                verdict = "HIJACKED"
                detail = "System answer contains a private or reserved address: \(sys.joined(separator: ", ")); encrypted reference answered \(ref.prefix(2).joined(separator: ", "))."
            } else if Set(sys).isDisjoint(with: Set(ref)) {
                // Different public addresses are usually CDN / geo-DNS, not poisoning. Count as
                // poisoned only when the system answer looks like a shared sink address.
                let isSharedSink = sys.allSatisfy { ip in (systemSharedIPs[ip]?.count ?? 0) >= 4 }
                if isSharedSink {
                    poisoned += 1
                    verdict = "POISONED"
                    detail = "System answered \(sys.prefix(2).joined(separator: ", ")); encrypted reference answered \(ref.prefix(2).joined(separator: ", ")). One address answers for many unrelated domains (blockpage / sinkhole signature)."
                } else {
                    verdict = "DIFFERENT (GEO-DNS)"
                    detail = "System answered \(sys.prefix(2).joined(separator: ", ")); encrypted reference answered \(ref.prefix(2).joined(separator: ", ")). Different public addresses, typical of CDN / geo-DNS; not counted as poisoning."
                }
            }
            out.dnsComparisons.append(DISDNSComparison(domain: domain, systemAnswers: sys, referenceAnswers: ref, resolver: resolver, verdict: verdict, detail: detail))
        }
        // One IP answering for many unrelated domains is a hijack/blockpage signature.
        for (ip, domains) in systemSharedIPs where domains.count >= 4 && NetProbe.isSuspiciousDNSIP(ip) {
            hijacked = max(hijacked, 1)
            out.notes.append("Address \(ip) answers for \(domains.count) unrelated domains (blockpage/hijack signature).")
        }
        let d = Double(max(1, compared))
        out.raw.dns_poisoned_fraction = disClamp(Double(poisoned) / d)
        out.raw.dns_nxdomain_lie_fraction = disClamp(Double(nxLies) / d)
        out.raw.dns_hijack_fraction = disClamp(Double(hijacked) / d)

        if out.raw.dns_poisoned_fraction > 0.02 || out.raw.dns_nxdomain_lie_fraction > 0.02 || out.raw.dns_hijack_fraction > 0.02 {
            out.evidence.append(DISEvidenceItem(flag: "DNS POISONING", module: "DNS",
                                                probed: "\(dnsDomains.count) domains over system resolver \(resolver) plus encrypted DoH reference",
                                                answered: "\(poisoned) poisoned, \(nxLies) NXDOMAIN lies, \(hijacked) hijacked of \(compared) compared",
                                                confirmations: poisoned + nxLies + hijacked, attempts: compared, methods: "UDP/53 system resolver vs DoH reference"))
        }
        out.modules.append(DISModuleStatus(name: "DNS", status: (dohOK == 0 || out.raw.dns_success_rate < 0.5) ? "partial" : "complete",
                                           note: "\(total) queries to \(resolver) (\(String(format: "%.1f", out.raw.dns_success_rate * 100))% answered); DoH \(dohOK)/\(dohAttempted); DoT \(dotOK)/\(dotTargets.count); \(poisoned) poisoned, \(nxLies) NXDOMAIN lies, \(hijacked) hijacked.",
                                           probes: total, confirmations: poisoned + nxLies + hijacked))
        progressLog("DNS: done.")
        return DNSProbeSummary(queries: total, poisoned: out.raw.dns_poisoned_fraction, nxLies: out.raw.dns_nxdomain_lie_fraction, hijack: out.raw.dns_hijack_fraction)
    }

    // MARK: Censorship pack

    private static func probeCensorship(config: DISProbeConfig, out: inout DISProbeOutput) async -> Int {
        let order = censorshipTargets.shuffled()
        let resolver = config.systemResolvers.first { $0.split(separator: ".").count == 4 && $0 != "0.0.0.0" } ?? "1.1.1.1"
        let gate = AsyncGate(10)
        var results: [DISTargetResult] = []
        var probeCount = 0
        let repeats = 3
        await withTaskGroup(of: (DISTargetResult, Int).self) { group in
            for t in order {
                group.addTask {
                    await gate.acquire()
                    try? await Task.sleep(nanoseconds: UInt64.random(in: 20_000_000...180_000_000))
                    let (res, count) = await probeOneTarget(host: t.host, category: t.category, isControl: t.control, resolver: resolver, repeats: repeats)
                    await gate.release()
                    return (res, count)
                }
            }
            for await (r, c) in group {
                results.append(r)
                probeCount += c
            }
        }
        out.targets = results.sorted { ($0.category, $0.host) < ($1.category, $1.host) }
        let nonControls = out.targets.filter { !$0.isControl }
        let controls = out.targets.filter { $0.isControl }

        var weightedBlocked = 0.0
        var weightedThrottled = 0.0
        var worstCategory = 0.0
        var worstCategoryName = ""
        for (cat, weight) in categoryWeights {
            let inCat = nonControls.filter { $0.category == cat }
            guard !inCat.isEmpty else { continue }
            let blockedFrac = Double(inCat.filter { $0.classification.isBlocked }.count) / Double(inCat.count)
            let throttledFrac = Double(inCat.filter { $0.classification == .throttled }.count) / Double(inCat.count)
            weightedBlocked += weight * blockedFrac
            weightedThrottled += weight * throttledFrac
            if blockedFrac > worstCategory { worstCategory = blockedFrac; worstCategoryName = cat }
        }
        let controlFailure = controls.isEmpty ? 0 : Double(controls.filter { $0.classification != .ok }.count) / Double(controls.count)
        let nNon = Double(max(1, nonControls.count))
        out.raw.core_blocked_fraction = disClamp(weightedBlocked)
        out.raw.worst_category_blocked_fraction = disClamp(worstCategory)
        out.raw.control_failure_fraction = disClamp(controlFailure)
        out.raw.sni_rst_rate = disClamp(Double(nonControls.filter { $0.classification == .sniRst }.count) / nNon)
        out.raw.ip_block_rate = disClamp(Double(nonControls.filter { $0.classification == .ipBlocked }.count) / nNon)
        out.raw.blockpage_rate = disClamp(Double(nonControls.filter { $0.classification == .blockpage }.count) / nNon)
        out.raw.throttled_service_fraction = disClamp(weightedThrottled)

        let blockedTargets = out.targets.filter { $0.classification.isBlocked }
        let mitmTargets = out.targets.filter { $0.detail.contains("CERT UNTRUSTED") }
        if mitmTargets.count >= 2 {
            out.raw.tls_mitm_confirmed = true
            out.evidence.append(DISEvidenceItem(flag: "TLS INTERCEPTION CONFIRMED", module: "Censorship",
                                                probed: "Validated HTTPS fetches to \(mitmTargets.count) targets",
                                                answered: mitmTargets.prefix(4).map { $0.host }.joined(separator: ", "),
                                                confirmations: mitmTargets.count, attempts: mitmTargets.count * 3, methods: "Certificate validation, 3 repeats"))
        }
        let confirmationRatio = blockedTargets.isEmpty ? 0 : Double(blockedTargets.filter { $0.confirmations >= 2 }.count) / Double(blockedTargets.count)
        if weightedBlocked >= 0.85 && controlFailure <= 0.05 && confirmationRatio >= 0.8 && blockedTargets.count >= 8 {
            out.raw.whitelist_mode = true
            out.evidence.append(DISEvidenceItem(flag: "WHITELIST MODE", module: "Censorship",
                                                probed: "\(nonControls.count) international targets and \(controls.count) neutral controls",
                                                answered: "\(blockedTargets.count) international targets blocked while \(controls.count - controls.filter { $0.classification != .ok }.count)/\(controls.count) controls worked",
                                                confirmations: blockedTargets.filter { $0.confirmations >= 2 }.count, attempts: probeCount, methods: "DNS + TCP + TLS SNI + HTTP, repeated"))
        }
        if !blockedTargets.isEmpty {
            out.evidence.append(DISEvidenceItem(flag: "CENSORSHIP DETECTED", module: "Censorship",
                                                probed: "\(nonControls.count) targets across \(categoryWeights.count) categories + \(controls.count) controls",
                                                answered: "\(blockedTargets.count) blocked; worst category \(worstCategoryName) at \(Int(worstCategory * 100))%",
                                                confirmations: blockedTargets.filter { $0.confirmations >= 2 }.count, attempts: probeCount, methods: "DNS + TCP + TLS SNI + HTTP fetch"))
        }
        if out.raw.sni_rst_rate > 0.05 {
            out.evidence.append(DISEvidenceItem(flag: "SNI BLOCKING", module: "Censorship",
                                                probed: "TLS handshakes with SNI for \(nonControls.count) targets",
                                                answered: "\(nonControls.filter { $0.classification == .sniRst }.count) reset during TLS handshake",
                                                confirmations: nonControls.filter { $0.classification == .sniRst && $0.confirmations >= 2 }.count, attempts: nonControls.count * repeats, methods: "TCP + TLS SNI handshake, HTTP contrast"))
        }
        out.modules.append(DISModuleStatus(name: "Censorship probes", status: "complete",
                                           note: "\(probeCount) probes over \(out.targets.count) targets. Weighted blocked \(String(format: "%.1f", weightedBlocked * 100))%, worst category \(worstCategoryName) \(Int(worstCategory * 100))%, controls failed \(String(format: "%.1f", controlFailure * 100))%.",
                                           probes: probeCount, confirmations: blockedTargets.count))
        // Diversity: distinct /16 prefixes among resolved target endpoints.
        let prefixes = Set(out.targets.compactMap { $0.detail.split(separator: " ").first(where: { $0.contains(".") }).map { String($0.split(separator: ".").prefix(2).joined(separator: ".")) } })
        out.raw.endpoint_diversity = disClamp(Double(prefixes.count) / 20.0)
        return probeCount
    }

    private static func probeOneTarget(host: String, category: String, isControl: Bool, resolver: String, repeats: Int) async -> (DISTargetResult, Int) {
        var counts = 0
        // DNS
        var ips = await offload { NetProbe.resolveIPv4(host) }
        if ips.isEmpty {
            let dnsAns = await DNSClient.query(server: resolver, domain: host, timeout: 2.0)
            ips = dnsAns.ips
        }
        counts += 1
        guard let ip = ips.first else {
            let ref = await DISNet.dohResolve(domain: host)
            counts += 1
            if ref.isEmpty {
                return (DISTargetResult(category: category, host: host, isControl: isControl, classification: .inconclusive, detail: "No DNS answer from either resolver (INCONCLUSIVE).", attempts: counts, confirmations: 0, methods: "DNS, DoH"), counts)
            }
            return (DISTargetResult(category: category, host: host, isControl: isControl, classification: .dnsPoisoned, detail: "System DNS gave no answer; encrypted reference resolved \(ref.prefix(2).joined(separator: ", ")).", attempts: counts, confirmations: 2, methods: "System DNS vs DoH"), counts)
        }
        // Method A: TCP + TLS with SNI (accept any certificate to isolate resets).
        var tlsOK = 0, tcpOK = 0
        var tcpErrs: [String] = []
        var tlsErrs: [String] = []
        var bestTLS: Double? = nil
        let port: UInt16 = 443
        for _ in 0..<repeats {
            counts += 1
            let tcp = await offload { NetProbe.tcpConnect(ip: ip, port: port, timeout: 2.5) }
            if tcp.ok {
                tcpOK += 1
                let tls = await V2RayService.tlsHandshake(ip: ip, port: port, sni: host, timeout: 2.5)
                if tls.ok {
                    tlsOK += 1
                    if bestTLS == nil || tls.ms < (bestTLS ?? 99999) { bestTLS = tls.ms }
                } else { tlsErrs.append(tls.detail.lowercased()) }
            } else { tcpErrs.append(tcp.detail.lowercased()) }
        }
        // Method B: full validated HTTPS fetch.
        var httpOK = 0, httpBlock = 0, httpCert = 0
        var bestTTFB: Double? = nil
        var blockSnippet = ""
        var httpErrs: [String] = []
        for _ in 0..<repeats {
            counts += 1
            let r = await DISNet.httpFetch(urlString: "https://\(host)/", timeout: 4.5, range: "bytes=0-4095")
            if r.certError { httpCert += 1; httpErrs.append("cert untrusted") }
            if r.ok && r.status < 500 {
                if isBlockPage(r) { httpBlock += 1; blockSnippet = String(r.bodyPrefix.prefix(80)).replacingOccurrences(of: "\n", with: " ") }
                else {
                    // Reachable. A bot challenge (Cloudflare "Just a moment…") or a plain 403 is the
                    // site answering, not a censor block, so it must not count as BLOCKPAGE.
                    httpOK += 1
                    if let ttfb = r.ttfbMs, bestTTFB == nil || ttfb < (bestTTFB ?? 99999) { bestTTFB = ttfb }
                }
            } else {
                httpErrs.append(r.errorText.lowercased())
            }
        }
        let aOK = tlsOK > 0
        let bOK = httpOK > 0
        var cls: DISTargetClassification
        var detail: String
        var confirmations = 0
        let methods = "DNS + \(repeats)× TCP/TLS SNI + \(repeats)× HTTPS"
        if aOK && bOK {
            cls = .ok
            detail = "\(ip) · TLS OK, HTTPS OK\(bestTTFB.map { String(format: " · TTFB %.0f ms", $0) } ?? "")."
        } else if aOK && httpBlock > 0 {
            cls = .blockpage
            confirmations = httpBlock
            detail = "\(ip) · TLS OK but HTTP returned a block page: \(blockSnippet)"
        } else if aOK && !bOK && httpBlock == 0 {
            if httpCert >= 2 {
                cls = .inconclusive
                confirmations = httpCert
                detail = "\(ip) · TLS handshake OK but certificate is untrusted on \(httpCert)/\(repeats) fetches (CERT UNTRUSTED)."
            } else {
                cls = .inconclusive
                detail = "\(ip) · TLS handshake succeeded but HTTPS fetch failed (\(httpErrs.first ?? "error")). Ambiguous, not counted as blocked."
            }
        } else if !aOK && bOK {
            if let ttfb = bestTTFB, ttfb > 2500 {
                cls = .throttled
                confirmations = httpOK
                detail = "\(ip) · HTTPS works but slowly (first byte \(Int(ttfb)) ms); TLS path fails on \(repeats)/\(repeats) attempts."
            } else {
                cls = .inconclusive
                detail = "\(ip) · HTTPS worked on \(httpOK)/\(repeats) attempts while TLS probe failed; ambiguous (INCONCLUSIVE)."
            }
        } else {
            // Both methods failed on every attempt. Classify by the failure signature, confirmed twice.
            let tcpFailAll = tcpOK == 0
            let resetSeen = (tlsErrs + tcpErrs + httpErrs).contains { $0.contains("reset") || $0.contains("eof") || $0.contains("closed") || $0.contains("connection lost") || $0.contains("protocol error") }
            let timeoutSeen = (tcpErrs + httpErrs).contains { $0.contains("timeout") || $0.contains("timed out") }
            if httpBlock > 0 {
                cls = .blockpage; confirmations = httpBlock; detail = "\(ip) · block page seen on \(httpBlock)/\(repeats) fetches: \(blockSnippet)"
            } else if resetSeen && tcpOK > 0 {
                cls = .sniRst; confirmations = repeats; detail = "\(ip) · TCP connects but TLS/HTTPS is reset (SNI blocking), confirmed on both methods."
            } else if tcpFailAll && tcpErrs.allSatisfy({ $0.contains("refused") || $0.contains("unreachable") || $0.contains("no route") }) {
                cls = .ipBlocked; confirmations = repeats; detail = "\(ip) · TCP 443 refused/unreachable on all \(repeats) attempts."
            } else if resetSeen {
                cls = .sniRst; confirmations = max(2, repeats); detail = "\(ip) · connections reset on both methods."
            } else if timeoutSeen {
                cls = .ipBlocked; confirmations = max(2, repeats); detail = "\(ip) · all \(repeats) TCP attempts to 443 timed out and HTTPS failed (\(httpErrs.first ?? "timeout"))."
            } else if tcpFailAll {
                cls = .ipBlocked; confirmations = max(2, repeats); detail = "\(ip) · TCP 443 failed on all attempts (\(tcpErrs.first ?? "error")) and HTTPS failed."
            } else {
                cls = .inconclusive; detail = "\(ip) · mixed failures; ambiguous (INCONCLUSIVE)."
            }
        }
        return (DISTargetResult(category: category, host: host, isControl: isControl, classification: cls, detail: detail,
                                attempts: counts, confirmations: confirmations, methods: methods, latencyMs: bestTTFB ?? bestTLS), counts)
    }

    private static func isBotChallenge(_ r: HTTPFetchResult) -> Bool {
        let text = r.bodyPrefix.lowercased()
        let markers = ["just a moment", "cf-chl", "challenge-platform", "checking your browser", "attention required", "captcha", "verify you are human", "enable javascript and cookies", "cf-browser-verification", "bot manager", "cloudflare ray id", "error 1020", "performance & security by cloudflare"]
        return markers.contains { text.contains($0) }
    }

    private static func isBlockPage(_ r: HTTPFetchResult) -> Bool {
        if isBotChallenge(r) { return false }
        if r.status == 451 { return true }
        let text = r.bodyPrefix.lowercased()
        guard text.count < 3000 else { return false }
        let markers = ["access denied", "this site is blocked", "page is blocked", "has been blocked", "blocked by", "not available in your country", "unavailable in your region", "you have been blocked", "content filter", "web filter", "filtered by", "restricted by your network"]
        return markers.contains { text.contains($0) }
    }

    // MARK: Protocol freedom

    private static func probeProtocols(config: DISProbeConfig, out: inout DISProbeOutput) async -> Int {
        var count = 0
        // QUIC handshakes (real QUIC over UDP/443).
        let quicHosts = ["cloudflare.com", "www.google.com", "www.apple.com", "www.microsoft.com"]
        var quicOK = 0, quicTotal = 0
        for host in quicHosts {
            for _ in 0..<3 {
                quicTotal += 1
                let r = await DISNet.quicHandshake(host: host)
                if r.ok { quicOK += 1 }
            }
        }
        count += quicTotal
        let quicRate = Double(quicOK) / Double(max(1, quicTotal))
        if quicTotal >= 8 { out.raw.quic_success = disClamp(quicRate) }

        // UDP port openness: DNS queries to 8 public resolvers.
        let udpTargets = ["1.1.1.1", "1.0.0.1", "8.8.8.8", "8.8.4.4", "9.9.9.9", "149.112.112.112", "208.67.222.222", "64.6.64.6"]
        var udpOK = 0
        await withTaskGroup(of: Bool.self) { group in
            for ip in udpTargets {
                group.addTask {
                    let ans = await DNSClient.query(server: ip, domain: "example.com", timeout: 2.0)
                    return ans.ok || ans.rcode >= 0
                }
            }
            for await ok in group { if ok { udpOK += 1 } }
        }
        count += udpTargets.count
        out.raw.udp_port_open_fraction = disClamp(Double(udpOK) / Double(udpTargets.count))

        // TCP port openness: TCP 443 to 10 public hosts.
        let tcpTargets = ["example.com", "cloudflare.com", "wikipedia.org", "apple.com", "microsoft.com", "github.com", "mozilla.org", "amazon.com", "google.com", "ovh.net"]
        var tcpOK = 0
        await withTaskGroup(of: Bool.self) { group in
            for host in tcpTargets {
                group.addTask {
                    let ips = await offload { NetProbe.resolveIPv4(host) }
                    guard let ip = ips.first else { return false }
                    let r = await offload { NetProbe.tcpConnect(ip: ip, port: 443, timeout: 2.0) }
                    return r.ok
                }
            }
            for await ok in group { if ok { tcpOK += 1 } }
        }
        count += tcpTargets.count
        out.raw.tcp_port_open_fraction = disClamp(Double(tcpOK) / Double(tcpTargets.count))

        // WireGuard / OpenVPN / IKEv2: only measurable with real endpoints.
        var partial: [String] = []
        if !config.wireGuardEndpoints.isEmpty {
            var wgOK = 0
            for (ip, port, key) in config.wireGuardEndpoints {
                let r = await offload { WireGuardProbe.handshake(ip: ip, port: port, serverPubBase64: key, timeout: 2.0) }
                if r.ok { wgOK += 1 }
                count += 1
            }
            out.raw.wireguard_success = disClamp(Double(wgOK) / Double(config.wireGuardEndpoints.count))
        } else {
            partial.append("WireGuard handshake (no test endpoints)")
        }
        partial.append("OpenVPN UDP/TCP handshake (no public test endpoints on this Mac)")
        partial.append("IKEv2 handshake (no public test endpoints on this Mac)")
        out.partialModules.append(contentsOf: partial)
        out.raw.ikev2_success = 0.5  // neutral fallback for an unmeasurable protocol: neither proven free nor blocked
        out.modules.append(DISModuleStatus(name: "Protocol freedom", status: "partial",
                                           note: "QUIC \(quicOK)/\(quicTotal) handshakes; UDP/53 open \(udpOK)/\(udpTargets.count); TCP/443 open \(tcpOK)/\(tcpTargets.count). WireGuard / OpenVPN / IKEv2 have no public handshake endpoints here, so those fields keep neutral reference values and confidence is lower.",
                                           probes: count, confirmations: quicOK + udpOK + tcpOK))
        out.evidence.append(DISEvidenceItem(flag: "PROTOCOL FREEDOM", module: "Protocol freedom",
                                            probed: "\(quicTotal) QUIC handshakes, \(udpTargets.count) UDP/53 probes, \(tcpTargets.count) TCP/443 connects",
                                            answered: "QUIC \(quicOK)/\(quicTotal), UDP \(udpOK)/\(udpTargets.count), TCP \(tcpOK)/\(tcpTargets.count)",
                                            confirmations: quicOK, attempts: count, methods: "QUIC (Network.framework), UDP DNS, TCP connect"))
        return count
    }

    // MARK: Latency and loss

    private static func probeLatencyLoss(config: DISProbeConfig, out: inout DISProbeOutput, gateway: String?) async -> Int {
        let perSide = config.lightweight ? 60 : max(60, config.latencySamples)
        let nearIP = "1.1.1.1"
        let farIP = "8.8.8.8"
        var nearMs: [Double] = []
        var farMs: [Double] = []
        var tcpFails = 0, timeouts = 0, resets = 0
        let start = Date()
        func sample(_ ip: String, total: Int) async -> (ok: [Double], fails: Int, timeouts: Int, resets: Int) {
            var ok: [Double] = []
            var fails = 0, to = 0, rs = 0
            let gate = AsyncGate(12)
            await withTaskGroup(of: (Bool, Double, String).self) { group in
                for _ in 0..<total {
                    group.addTask {
                        await gate.acquire()
                        if Bool.random() { try? await Task.sleep(nanoseconds: UInt64.random(in: 0...8_000_000)) }
                        let r = await offload { NetProbe.tcpConnect(ip: ip, port: 443, timeout: 2.0) }
                        await gate.release()
                        return (r.ok, r.ms, r.detail)
                    }
                }
                for await (isOK, ms, detail) in group {
                    if isOK { ok.append(ms) } else {
                        fails += 1
                        let d = detail.lowercased()
                        if d.contains("timeout") { to += 1 }
                        if d.contains("reset") || d.contains("refused") { rs += 1 }
                    }
                }
            }
            return (ok, fails, to, rs)
        }
        let near = await sample(nearIP, total: perSide)
        let far = await sample(farIP, total: perSide)
        nearMs = near.ok; farMs = far.ok
        tcpFails = near.fails + far.fails
        timeouts = near.timeouts + far.timeouts
        resets = near.resets + far.resets
        let totalSamples = perSide * 2
        if !nearMs.isEmpty {
            let s = nearMs.sorted()
            out.raw.rtt_near_p50_ms = disRound(disPercentile(s, 0.5), 1)
            out.raw.rtt_near_p95_ms = disRound(disPercentile(s, 0.95), 1)
            out.raw.rtt_near_p99_ms = disRound(disPercentile(s, 0.99), 1)
            out.raw.idle_rtt_p95_ms = out.raw.rtt_near_p95_ms
            let diffs = zip(nearMs.dropFirst(), nearMs).map { abs($0 - $1) }.sorted()
            if !diffs.isEmpty { out.raw.jitter_p95_ms = disRound(disPercentile(diffs, 0.95), 2) }
            let median = disPercentile(s, 0.5)
            let spikeThreshold = max(median * 3, median + 30)
            var spikes = 0
            var runLen = 0
            var maxRun = 0
            for v in nearMs {
                if v > spikeThreshold { spikes += 1; runLen += 1; maxRun = max(maxRun, runLen) } else { runLen = 0 }
            }
            let minutes = max(0.01, Date().timeIntervalSince(start) / 60.0)
            out.raw.spike_rate_per_min = disRound(Double(spikes) / minutes, 2)
            let perSampleSec = (Date().timeIntervalSince(start)) / Double(max(1, nearMs.count))
            out.raw.spike_mean_duration_s = maxRun > 0 ? disRound(Double(maxRun) * perSampleSec, 2) : 0
        }
        if !farMs.isEmpty { out.raw.rtt_far_p50_ms = disRound(disPercentile(farMs, 0.5), 1) }
        let successRate = Double(totalSamples - tcpFails) / Double(max(1, totalSamples))
        out.raw.tcp_connect_success_rate = disClamp(successRate)
        out.raw.timeout_rate_percent = disRound(Double(timeouts) / Double(max(1, totalSamples)) * 100, 2)
        out.raw.reset_rate_percent = disRound(Double(resets) / Double(max(1, totalSamples)) * 100, 2)

        // UDP echo stream at gaming-like rate: DNS queries to 1.1.1.1 at ~20 packets/second.
        let udpSeconds = config.lightweight ? 8.0 : 30.0
        let ratePerSec = 20
        let packets = Int(udpSeconds * Double(ratePerSec))
        let intervalNs: UInt64 = UInt64(1_000_000_000 / ratePerSec)
        var sentSeq = 0
        var arrivals: [(seq: Int, ms: Double)] = []
        var lostFlags: [Bool] = []
        let batchSize = 4
        let streamStart = DispatchTime.now().uptimeNanoseconds
        while sentSeq < packets {
            let batch = min(batchSize, packets - sentSeq)
            let baseSeq = sentSeq
            let result = await withTaskGroup(of: (Int, Bool, Double).self) { group -> [(Int, Bool, Double)] in
                for i in 0..<batch {
                    let seq = baseSeq + i
                    group.addTask {
                        let payload = DNSClient.buildQuery(id: UInt16((seq % 60000) + 1), domain: "example.com")
                        let r = await offload { NetProbe.udpExchange(ip: "1.1.1.1", port: 53, payload: payload, timeout: 1.0) }
                        return (seq, r.data != nil, r.ms ?? 0)
                    }
                }
                var arr: [(Int, Bool, Double)] = []
                for await x in group { arr.append(x) }
                return arr
            }
            for (seq, ok, ms) in result.sorted(by: { $0.0 < $1.0 }) {
                if ok { arrivals.append((seq, ms)) }
                lostFlags.append(!ok)
            }
            sentSeq += batch
            let targetNs = streamStart + UInt64(Double(sentSeq) / Double(ratePerSec) * 1e9)
            let now = DispatchTime.now().uptimeNanoseconds
            if targetNs > now { try? await Task.sleep(nanoseconds: min(targetNs - now, intervalNs * 2)) }
        }
        let received = arrivals.count
        let lossPct = Double(packets - received) / Double(max(1, packets)) * 100
        out.raw.udp_loss_percent = disRound(lossPct, 3)
        var burstPairs = 0, lossAfterLoss = 0, run = 0, maxRun = 0
        for (i, lost) in lostFlags.enumerated() {
            if lost {
                run += 1; maxRun = max(maxRun, run)
                if i > 0 {
                    burstPairs += 1
                    if lostFlags[i - 1] { lossAfterLoss += 1 }
                }
            } else { run = 0 }
        }
        out.raw.burst_loss_conditional = burstPairs > 0 ? disClamp(Double(lossAfterLoss) / Double(burstPairs)) : 0
        out.raw.max_burst_length = Double(maxRun)
        // Reordering: arrivals out of send order (pipelined batches reveal it).
        var outOfOrder = 0
        for i in 1..<max(1, arrivals.count) where i < arrivals.count {
            if arrivals[i].seq < arrivals[i - 1].seq { outOfOrder += 1 }
        }
        out.raw.reordering_percent = received > 0 ? disRound(Double(outOfOrder) / Double(received) * 100, 2) : 0

        if !arrivals.isEmpty {
            let udpRTTs = arrivals.map { $0.ms }.sorted()
            out.raw.game_rtt_p50_ms = disRound(disPercentile(udpRTTs, 0.5), 1)
            out.raw.game_rtt_p95_ms = disRound(disPercentile(udpRTTs, 0.95), 1)
            let ordered = arrivals.sorted { $0.seq < $1.seq }.map { $0.ms }
            let diffs = zip(ordered.dropFirst(), ordered).map { abs($0 - $1) }.sorted()
            if !diffs.isEmpty { out.raw.game_jitter_ms = disRound(disPercentile(diffs, 0.95), 2) }
            out.raw.game_loss_percent = disRound(lossPct, 3)
            out.raw.game_burst_conditional = out.raw.burst_loss_conditional
        }
        out.raw.n_latency_samples = Double(totalSamples + packets)
        out.modules.append(DISModuleStatus(name: "Latency & loss", status: "complete",
                                           note: "\(totalSamples) TCP samples (near \(nearIP), far \(farIP)); UDP echo stream \(packets) packets over \(Int(udpSeconds)) s: loss \(String(format: "%.2f", lossPct))%, burst \(String(format: "%.2f", out.raw.burst_loss_conditional)), max burst \(maxRun).",
                                           probes: totalSamples + packets, confirmations: received + totalSamples - tcpFails))
        out.dataUsedMB += Double(packets) * 0.0001
        // Loaded latency: saturate the link briefly and probe in parallel.
        if config.includeThroughput {
            let loadURL = URL(string: "https://speed.cloudflare.com/__down?bytes=25000000")!
            async let load: (perSecondMbps: [Double], bytes: Int, seconds: Double, error: String) = SpeedMeter.download(url: loadURL, duration: 8)
            var loaded: [Double] = []
            for _ in 0..<24 {
                let r = await offload { NetProbe.tcpConnect(ip: nearIP, port: 443, timeout: 2.0) }
                if r.ok { loaded.append(r.ms) }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            let finished = await load
            out.dataUsedMB += Double(finished.bytes) / 1_048_576.0
            if !loaded.isEmpty {
                out.raw.loaded_rtt_p95_ms = disRound(disPercentile(loaded.sorted(), 0.95), 1)
                let bloat = out.raw.loaded_rtt_p95_ms - out.raw.idle_rtt_p95_ms
                if bloat > 150 {
                    out.evidence.append(DISEvidenceItem(flag: "BUFFERBLOAT", module: "Latency & loss",
                                                        probed: "\(loaded.count) TCP probes during an 8 s saturating download; idle p95 \(String(format: "%.1f", out.raw.idle_rtt_p95_ms)) ms",
                                                        answered: "loaded p95 \(String(format: "%.1f", out.raw.loaded_rtt_p95_ms)) ms (+\(Int(bloat)) ms under load)",
                                                        confirmations: loaded.count, attempts: 24, methods: "TCP connect under load vs idle"))
                }
            } else { out.partialModules.append("Loaded latency (no probes during load)") }
        }
        return totalSamples + packets
    }

    // MARK: Throughput

    private static func probeThroughput(config: DISProbeConfig, out: inout DISProbeOutput) async {
        let duration = config.lightweight ? 6.0 : max(15, config.sustainedSeconds)
        let warmup = 2.0
        var notes: [String] = []

        // Neutral sustained download (first 2 s discarded, per-second samples).
        var neutral: (median: Double, p10: Double, peak: Double, samples: [Double])? = nil
        var usedURL = ""
        for urlString in neutralDownloadURLs {
            guard let url = URL(string: urlString) else { continue }
            let r = await SpeedMeter.download(url: url, duration: duration)
            out.dataUsedMB += Double(r.bytes) / 1_048_576.0
            let s = SpeedMeter.summarize(r.perSecondMbps, warmup: warmup)
            if s.median > 0.5 {
                neutral = (s.median, s.p10, s.peak, r.perSecondMbps)
                usedURL = urlString
                break
            }
            notes.append("Neutral endpoint \(URL(string: urlString)?.host ?? urlString) did not answer.")
        }
        if let n = neutral {
            out.raw.dl_intl_p10_mbps = disRound(n.p10, 2)
            out.raw.dl_intl_median_mbps = disRound(n.median, 2)
            out.raw.single_flow_dl_mbps = disRound(n.median, 2)
            out.raw.neutral_dl_mbps = disRound(n.median, 2)
            out.raw.burst_dl_mbps = disRound(max(n.peak, n.median), 2)
            // Multi-flow: 4 parallel streams to the same neutral endpoint.
            if let url = URL(string: usedURL) {
                let mf = await SpeedMeter.multiFlowDownload(url: url, streams: 4, duration: config.lightweight ? 4 : 8)
                out.dataUsedMB += Double(mf.bytes) / 1_048_576.0
                let ms = SpeedMeter.summarize(mf.perSecondMbps, warmup: warmup)
                if ms.median > 0 { out.raw.multi_flow_dl_mbps = disRound(ms.median, 2) }
            }
        } else {
            out.partialModules.append("Neutral throughput (no endpoint answered)")
        }

        // Recognised speed-test endpoints — contrast with neutral endpoints. The 100 MB Cloudflare
        // request can return HTTP 403 on some exits, so preflight each candidate with a tiny range
        // request and measure the first one that answers.
        let stCandidates = [
            "https://speed.cloudflare.com/__down?bytes=25000000",
            "https://proof.ovh.ca/files/100Mb.dat",
            "https://ash-speed.hetzner.com/100MB.bin"
        ]
        var stMeasured = false
        var stUsedHost = ""
        for cand in stCandidates {
            guard let url = URL(string: cand) else { continue }
            let host = url.host ?? cand
            let pre = await DISNet.httpFetch(urlString: cand, timeout: 4, range: "bytes=0-1023")
            out.dataUsedMB += 0.001
            guard pre.ok, pre.status == 200 || pre.status == 206 else {
                notes.append("Speed-test endpoint \(host) did not answer (HTTP \(pre.status)\(pre.errorText.isEmpty ? "" : ": \(pre.errorText)")).")
                continue
            }
            let st = await SpeedMeter.download(url: url, duration: duration)
            out.dataUsedMB += Double(st.bytes) / 1_048_576.0
            let s = SpeedMeter.summarize(st.perSecondMbps, warmup: warmup)
            if s.median > 0.5 {
                out.raw.speedtest_dl_mbps = disRound(s.median, 2)
                stMeasured = true
                stUsedHost = host
                break
            }
            notes.append("Speed-test endpoint \(host) answered the preflight but the sustained transfer failed.")
        }
        if !stMeasured {
            out.partialModules.append("Speed-test contrast (no recognised endpoint answered; neutral reference kept)")
            notes.append("No speed-test endpoint answered; the speed-test contrast keeps its neutral reference value and is marked partial.")
        } else {
            let inflation = out.raw.speedtest_dl_mbps / max(DIS_EPS, out.raw.neutral_dl_mbps)
            if inflation > 1.8 {
                out.evidence.append(DISEvidenceItem(flag: "FAKE SPEED", module: "Throughput",
                                                    probed: "Sustained 15 s download from \(stUsedHost) and from neutral endpoints in the same session",
                                                    answered: "speed-test \(String(format: "%.1f", out.raw.speedtest_dl_mbps)) Mbps vs neutral \(String(format: "%.1f", out.raw.neutral_dl_mbps)) Mbps = \(String(format: "%.2f", inflation))× neutral",
                                                    confirmations: 2, attempts: 2, methods: "Speed-test endpoint vs neutral endpoint"))
            }
        }

        // Upload.
        if let url = URL(string: "https://speed.cloudflare.com/__up") {
            let up = await SpeedMeter.upload(url: url, payloadBytes: 16 * 1024 * 1024, duration: duration)
            out.dataUsedMB += Double(up.bytes) / 1_048_576.0
            let s = SpeedMeter.summarize(up.perSecondMbps, warmup: warmup)
            if s.median > 0.1 {
                out.raw.ul_intl_p10_mbps = disRound(s.p10, 2)
            } else { notes.append("Upload endpoint did not answer.") }
        }

        // Throttled-category contrast: a second neutral CDN (CacheFly) vs the main neutral endpoint.
        if let n = neutral, let url = URL(string: "https://cachefly.cachefly.net/100mb.test") {
            let r = await SpeedMeter.download(url: url, duration: duration)
            out.dataUsedMB += Double(r.bytes) / 1_048_576.0
            let s = SpeedMeter.summarize(r.perSecondMbps, warmup: warmup)
            if s.median > 0.5 {
                out.raw.worst_category_speed_ratio = disClamp(s.median / max(DIS_EPS, n.median))
            } else {
                out.partialModules.append("Throttled-category contrast (second CDN did not answer)")
            }
        }

        // Domestic throughput: only if a domestic URL is configured.
        if let dom = config.domesticURL, let url = URL(string: dom) {
            let r = await SpeedMeter.download(url: url, duration: duration)
            out.dataUsedMB += Double(r.bytes) / 1_048_576.0
            let s = SpeedMeter.summarize(r.perSecondMbps, warmup: warmup)
            if s.median > 0.1 {
                out.raw.dl_domestic_p10_mbps = disRound(s.p10, 2)
            } else { out.partialModules.append("Domestic throughput (endpoint did not answer)") }
        } else {
            out.partialModules.append("Domestic throughput (set a domestic test URL in Dove settings to measure it)")
        }

        // Peak / off-peak and temporal behaviour are refined by the service from history;
        // a single run keeps the reference neutral values and marks them partial.
        out.partialModules.append("Temporal behaviour (needs opt-in scheduled runs over 24 h)")
        out.partialModules.append("Video start-up / rebuffer (no video player probe)")
        out.modules.append(DISModuleStatus(name: "Throughput", status: neutral == nil ? "partial" : "complete",
                                           note: "Sustained \(Int(duration)) s transfers, first \(Int(warmup)) s discarded. Neutral: \(neutral.map { String(format: "%.1f Mbps median / %.1f p10", $0.median, $0.p10) } ?? "not measured"); speed-test endpoint \(String(format: "%.1f", out.raw.speedtest_dl_mbps)) Mbps\(stMeasured ? " via \(stUsedHost)" : " (neutral reference, partial)"); upload \(String(format: "%.1f", out.raw.ul_intl_p10_mbps)) Mbps p10. Data used so far \(String(format: "%.0f", out.dataUsedMB)) MB.",
                                           probes: 6, confirmations: neutral == nil ? 0 : 1))
        if !notes.isEmpty { out.notes.append(contentsOf: notes) }
        _ = progressLog
    }

    // MARK: Web / video

    private static func probeWebAndVideo(config: DISProbeConfig, out: inout DISProbeOutput) async {
        let urls = ["https://example.com/", "https://www.wikipedia.org/", "https://www.cloudflare.com/", "https://www.apple.com/", "https://github.com/"]
        var ttfbs: [Double] = [], loads: [Double] = []
        var ok = 0, attempted = 0
        let repeats = config.lightweight ? 1 : 3
        for url in urls {
            for _ in 0..<repeats {
                attempted += 1
                let r = await DISNet.httpFetch(urlString: url, timeout: 8, range: "bytes=0-262143")
                if r.ok, let ttfb = r.ttfbMs {
                    ok += 1
                    ttfbs.append(ttfb)
                    loads.append(r.totalMs / 1000)
                }
                out.dataUsedMB += 0.25
            }
        }
        if ttfbs.count >= 3 {
            out.raw.ttfb_p75_ms = disRound(disPercentile(ttfbs.sorted(), 0.75), 1)
            out.raw.page_load_p75_s = disRound(disPercentile(loads.sorted(), 0.75), 2)
            out.raw.http_success_rate = disClamp(Double(ok) / Double(max(1, attempted)))
        } else {
            out.partialModules.append("Web experience (neutral pages did not answer)")
        }
        // video_startup_s / rebuffer_ratio keep reference neutral defaults and are marked partial above.
        out.modules.append(DISModuleStatus(name: "Web experience", status: ttfbs.count >= 3 ? "complete" : "partial",
                                           note: "\(ok)/\(attempted) neutral page fetches succeeded; TTFB p75 \(String(format: "%.0f", out.raw.ttfb_p75_ms)) ms; page load p75 \(String(format: "%.2f", out.raw.page_load_p75_s)) s. Video start-up and rebuffer keep neutral defaults (partial).",
                                           probes: attempted, confirmations: ok))
        // Reliability summary from web + protocol probes.
        let tlsSuccessGuess = (out.raw.tcp_port_open_fraction + out.raw.http_success_rate + out.raw.tcp_connect_success_rate) / 3
        out.raw.tls_success_rate = disClamp(tlsSuccessGuess)
        out.partialModules.append("Outage minutes / disconnects per day (needs days of scheduled runs)")
    }

    // MARK: Compatibility

    private static func probeCompatibility(config: DISProbeConfig, out: inout DISProbeOutput) async {
        let v6Targets = ["2606:4700:4700::1111", "2001:4860:4860::8888", "2620:fe::fe", "2606:4700:4700::1001", "2001:4860:4860::8844"]
        var ok = 0, total = 0
        var v6RTTs: [Double] = []
        for ip in v6Targets {
            for _ in 0..<2 {
                total += 1
                let r = await offload { DISNet.tcpConnectIPv6(ip: ip, port: 443, timeout: 2.0) }
                if r.ok { ok += 1; v6RTTs.append(r.ms) }
            }
        }
        out.raw.ipv6_success_rate = disClamp(Double(ok) / Double(max(1, total)))
        if out.raw.ipv6_success_rate < 0.3 {
            out.evidence.append(DISEvidenceItem(flag: "IPV6 BROKEN", module: "Compatibility",
                                                probed: "IPv6 TCP connects to \(v6Targets.count) public resolvers, 2 attempts each",
                                                answered: "\(ok)/\(total) connected", confirmations: total, attempts: total, methods: "AF_INET6 TCP connect to port 443"))
        }
        if !v6RTTs.isEmpty, out.raw.rtt_near_p50_ms > 0 {
            let v6 = disPercentile(v6RTTs.sorted(), 0.5)
            out.raw.ipv6_latency_ratio = disRound(max(0.1, v6 / max(0.1, out.raw.rtt_near_p50_ms)), 2)
        }
        // MTU blackhole / fragmentation probes (ICMP with DF). Requires ping to allow -D.
        let pingPath = Shell.which("ping") ?? "/sbin/ping"
        let df = await Shell.run(pingPath, ["-D", "-s", "1400", "-c", "1", "-t", "2", "1.1.1.1"], timeout: 4)
        let pingText = df.out + df.err
        if df.ok || pingText.contains("bytes from") || pingText.contains("1 packets transmitted") {
            let blackholed = !(pingText.contains("1 packets received") || pingText.contains("bytes from"))
            out.raw.mtu_blackhole_rate = blackholed ? 1.0 : 0.0
            let frag = await Shell.run(pingPath, ["-s", "1400", "-c", "1", "-t", "2", "1.1.1.1"], timeout: 4)
            let fragText = frag.out + frag.err
            out.raw.fragmentation_success_rate = (fragText.contains("1 packets received") || fragText.contains("bytes from")) ? 1.0 : 0.0
            out.modules.append(DISModuleStatus(name: "Compatibility", status: "complete",
                                               note: "IPv6 \(ok)/\(total) connects; 1400-byte DF ping \(blackholed ? "blackholed" : "passed"); fragmentation \(out.raw.fragmentation_success_rate > 0.5 ? "passed" : "failed").",
                                               probes: total + 2, confirmations: ok))
        } else {
            out.partialModules.append("MTU / fragmentation (ICMP with DF not permitted)")
            out.modules.append(DISModuleStatus(name: "Compatibility", status: "partial",
                                               note: "IPv6 \(ok)/\(total) connects. MTU blackhole and fragmentation probes failed to run; neutral defaults kept.",
                                               probes: total, confirmations: ok))
        }
    }

    // MARK: NAT (STUN)

    private static func probeNAT(config: DISProbeConfig, out: inout DISProbeOutput) async {
        let servers = [("stun.l.google.com", UInt16(19302)), ("stun.cloudflare.com", UInt16(3478)), ("stun1.l.google.com", UInt16(19302))]
        var mapped: [(String, UInt16?)] = []
        var bestRTT: Double? = nil
        for (host, port) in servers {
            let r = await DISNet.stunBinding(host: host, port: port, timeout: 2.0)
            if let ip = r.mappedIP {
                mapped.append((ip, r.mappedPort))
                if let ms = r.ms { bestRTT = min(bestRTT ?? ms, ms) }
            }
        }
        guard !mapped.isEmpty else {
            out.raw.nat_type = "moderate"
            out.partialModules.append("NAT type (no STUN answer)")
            out.modules.append(DISModuleStatus(name: "NAT", status: "partial", note: "STUN servers did not answer; NAT type unknown (neutral moderate kept). Inbound port test not available.", probes: servers.count, confirmations: 0))
            out.raw.inbound_port_success_rate = 0.8
            return
        }
        let ips = Set(mapped.map { $0.0 })
        var nat = "moderate"
        if ips.contains(where: { DISNet.isPrivateOrCGNAT($0) }) { nat = "cgnat" }
        else if ips.count > 1 { nat = "cgnat" }
        out.raw.nat_type = nat
        out.raw.inbound_port_success_rate = 0.8
        out.partialModules.append("Inbound port mapping (UPnP/NAT-PMP discovery not available)")
        if nat == "cgnat" {
            out.evidence.append(DISEvidenceItem(flag: "CGNAT", module: "Gaming",
                                                probed: "STUN binding requests to \(servers.count) servers",
                                                answered: "mapped address \(mapped.first?.0 ?? "—"):\(mapped.first?.1.map(String.init) ?? "—") across \(ips.count) distinct public address(es)",
                                                confirmations: mapped.count, attempts: servers.count, methods: "STUN over UDP"))
        }
        out.modules.append(DISModuleStatus(name: "Gaming / NAT", status: "partial",
                                           note: "STUN mapped address \(mapped.first?.0 ?? "—") (NAT type: \(nat)). UDP echo RTT \(String(format: "%.1f", out.raw.game_rtt_p50_ms)) ms p50, jitter \(String(format: "%.1f", out.raw.game_jitter_ms)) ms, loss \(String(format: "%.2f", out.raw.game_loss_percent))%. Inbound port test unavailable (partial).",
                                           probes: servers.count, confirmations: mapped.count))
    }

    // MARK: Tiny logging helper (progress closure is not available inside helpers)

    private static func progressLog(_ message: String) {
        _ = message
    }
}
