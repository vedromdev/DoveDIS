import Foundation
import SwiftUI

// MARK: - Speedtest servers (services + locations)

struct SpeedServer: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var service: String
    var location: String
    var pingURL: String
    var downloadURL: String
    var uploadURL: String?
    var isCustom: Bool = false

    var supportsUpload: Bool { uploadURL != nil && !(uploadURL ?? "").isEmpty }
    var flagText: String { location }
}

enum SpeedServerCatalog {
    static let presets: [SpeedServer] = [
        SpeedServer(id: "cloudflare-global", name: "Cloudflare Speed", service: "Cloudflare", location: "Global · anycast edge",
                    pingURL: "https://speed.cloudflare.com/__down?bytes=0",
                    downloadURL: "https://speed.cloudflare.com/__down?bytes=25000000",
                    uploadURL: "https://speed.cloudflare.com/__up"),
        SpeedServer(id: "ovh-fr", name: "OVH Proof", service: "OVH", location: "France · Roubaix",
                    pingURL: "https://proof.ovh.net/files/10Mb.dat",
                    downloadURL: "https://proof.ovh.net/files/100Mb.dat",
                    uploadURL: nil),
        SpeedServer(id: "ovh-ca", name: "OVH Proof Canada", service: "OVH", location: "Canada · Beauharnois",
                    pingURL: "https://proof.ovh.ca/files/10Mb.dat",
                    downloadURL: "https://proof.ovh.ca/files/100Mb.dat",
                    uploadURL: nil),
        SpeedServer(id: "cachefly-global", name: "CacheFly CDN", service: "CacheFly", location: "Global · CDN edge",
                    pingURL: "https://cachefly.cachefly.net/10mb.test",
                    downloadURL: "https://cachefly.cachefly.net/100mb.test",
                    uploadURL: nil),
        SpeedServer(id: "cloudflare-25mb", name: "Cloudflare · light", service: "Cloudflare", location: "Global · low data",
                    pingURL: "https://speed.cloudflare.com/__down?bytes=0",
                    downloadURL: "https://speed.cloudflare.com/__down?bytes=25000000",
                    uploadURL: "https://speed.cloudflare.com/__up"),
        SpeedServer(id: "hetzner-us", name: "Hetzner", service: "Hetzner", location: "USA · Ashburn",
                    pingURL: "https://ash-speed.hetzner.com/100MB.bin",
                    downloadURL: "https://ash-speed.hetzner.com/100MB.bin",
                    uploadURL: nil),
        SpeedServer(id: "thinkbroadband-uk", name: "ThinkBroadband", service: "ThinkBroadband", location: "United Kingdom · London",
                    pingURL: "https://ipv4.download.thinkbroadband.com/10MB.zip",
                    downloadURL: "https://ipv4.download.thinkbroadband.com/100MB.zip",
                    uploadURL: nil),
        SpeedServer(id: "tele2-nl", name: "Tele2", service: "Tele2", location: "Netherlands · Amsterdam",
                    pingURL: "https://speed.tele2.nl/10MB.bin",
                    downloadURL: "https://speed.tele2.nl/100MB.bin",
                    uploadURL: nil),
        SpeedServer(id: "leaseweb-nl", name: "Leaseweb", service: "Leaseweb", location: "Netherlands · Amsterdam",
                    pingURL: "https://speed.leaseweb.com/10mb.bin",
                    downloadURL: "https://speed.leaseweb.com/100mb.bin",
                    uploadURL: nil)
    ]
}

struct SpeedtestResult: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var serverID: String
    var serverName: String
    var service: String
    var location: String
    var pingMs: Double?
    var jitterMs: Double?
    var downloadMbps: Double?
    var downloadP10Mbps: Double?
    var downloadPeakMbps: Double?
    var uploadMbps: Double?
    var uploadP10Mbps: Double?
    var bytesUsed: Double
    var seconds: Double
    var caveat: String = ""
    var error: String = ""
    var downloadSamples: [Double] = []
    var uploadSamples: [Double] = []
}

struct SpeedtestConfig {
    var duration: Double = 10          // seconds per direction
    var warmupSeconds: Double = 2      // discarded per sustained-transfer rule
    var streams: Int = 4
    var includeUpload: Bool = true
    var uploadPayloadBytes: Int = 16 * 1024 * 1024
    var includeMultiFlow: Bool = true
}

// MARK: - Streaming transfer meter (real sustained throughput)

final class SpeedStreamMeter: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var startNs: UInt64 = DispatchTime.now().uptimeNanoseconds
    private var buckets: [Int: Int] = [:]
    private var total = 0
    private(set) var lastError: String = ""

    func reset() {
        lock.lock()
        startNs = DispatchTime.now().uptimeNanoseconds
        buckets = [:]
        total = 0
        lastError = ""
        lock.unlock()
    }

    private func record(_ bytes: Int, sent: Bool) {
        lock.lock()
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - startNs) / 1e9
        let sec = max(0, Int(elapsed))
        buckets[sec, default: 0] += bytes
        total += bytes
        lock.unlock()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        record(data.count, sent: false)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        record(Int(bytesSent), sent: true)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, (error as NSError).code != NSURLErrorCancelled {
            lock.lock(); lastError = error.localizedDescription; lock.unlock()
        }
    }

    func snapshot() -> (perSecondMbps: [Double], totalBytes: Int, seconds: Double) {
        lock.lock()
        defer { lock.unlock() }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - startNs) / 1e9
        let maxSec = max(0, Int(elapsed))
        var series: [Double] = []
        if maxSec == 0 {
            series = [Double(total) * 8 / 1e6 / max(elapsed, 0.05)]
        } else {
            for s in 0...maxSec {
                let b = buckets[s] ?? 0
                let fraction: Double = s == maxSec ? max(0.05, elapsed - Double(s)) : 1.0
                series.append(Double(b) * 8 / 1e6 / fraction)
            }
        }
        return (series, total, elapsed)
    }
}

enum SpeedMeter {
    private static func makeSession(_ meter: SpeedStreamMeter) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 600
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: cfg, delegate: meter, delegateQueue: nil)
    }

    private static func cacheBusted(_ url: URL) -> URL {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = comps.queryItems ?? []
        items.append(URLQueryItem(name: "pp", value: UUID().uuidString.prefix(8).lowercased()))
        comps.queryItems = items
        return comps.url ?? url
    }

    /// Sustained download for `duration` seconds. Returns per-second Mbps samples and bytes.
    static func download(url: URL, duration: Double, progress: (@Sendable (Double) -> Void)? = nil) async -> (perSecondMbps: [Double], bytes: Int, seconds: Double, error: String) {
        let meter = SpeedStreamMeter()
        meter.reset()
        let session = makeSession(meter)
        defer { session.invalidateAndCancel() }
        let deadline = Date().addingTimeInterval(duration)
        while Date() < deadline {
            if Task.isCancelled { break }
            var req = URLRequest(url: cacheBusted(url), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
            req.httpMethod = "GET"
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) PingPulse", forHTTPHeaderField: "User-Agent")
            let task = session.dataTask(with: req)
            task.resume()
            // Single flow: wait for this request to finish or for the deadline.
            while Date() < deadline && task.state != .completed && task.state != .canceling {
                try? await Task.sleep(nanoseconds: 80_000_000)
                progress?(max(0, 1 - max(0, deadline.timeIntervalSinceNow) / duration))
            }
            if task.state != .completed { task.cancel(); break }
        }
        let snap = meter.snapshot()
        return (snap.perSecondMbps, snap.totalBytes, snap.seconds, meter.lastError)
    }

    /// Sustained upload for `duration` seconds using POST bodies (Cloudflare __up or custom).
    static func upload(url: URL, payloadBytes: Int, duration: Double, progress: (@Sendable (Double) -> Void)? = nil) async -> (perSecondMbps: [Double], bytes: Int, seconds: Double, error: String) {
        let meter = SpeedStreamMeter()
        meter.reset()
        let session = makeSession(meter)
        defer { session.invalidateAndCancel() }
        let payload = Data(count: max(64 * 1024, payloadBytes))
        let deadline = Date().addingTimeInterval(duration)
        while Date() < deadline {
            if Task.isCancelled { break }
            var req = URLRequest(url: cacheBusted(url), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
            req.httpMethod = "POST"
            req.httpBody = payload
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let task = session.uploadTask(with: req, from: payload)
            task.resume()
            while Date() < deadline && task.state != .completed && task.state != .canceling {
                try? await Task.sleep(nanoseconds: 80_000_000)
                progress?(max(0, 1 - max(0, deadline.timeIntervalSinceNow) / duration))
            }
            if task.state != .completed { task.cancel(); break }
        }
        let snap = meter.snapshot()
        return (snap.perSecondMbps, snap.totalBytes, snap.seconds, meter.lastError)
    }

    /// Multi-flow download: `streams` parallel transfers; per-second totals combined.
    static func multiFlowDownload(url: URL, streams: Int, duration: Double) async -> (perSecondMbps: [Double], bytes: Int, seconds: Double) {
        let n = max(1, streams)
        let results = await withTaskGroup(of: (perSecondMbps: [Double], bytes: Int, seconds: Double, error: String).self) { group in
            for _ in 0..<n {
                group.addTask { await download(url: url, duration: duration) }
            }
            var all: [(perSecondMbps: [Double], bytes: Int, seconds: Double, error: String)] = []
            for await r in group { all.append(r) }
            return all
        }
        let maxLen = results.map { $0.perSecondMbps.count }.max() ?? 0
        var combined = [Double](repeating: 0, count: maxLen)
        for r in results {
            for (i, v) in r.perSecondMbps.enumerated() where i < maxLen { combined[i] += v }
        }
        let bytes = results.reduce(0) { $0 + $1.bytes }
        let seconds = results.map { $0.seconds }.max() ?? duration
        return (combined, bytes, seconds)
    }

    /// Latency samples: small GET requests (TTFB) to the ping URL.
    static func latencySamples(url: URL, count: Int, timeout: TimeInterval = 5) async -> (samples: [Double], failures: Int) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 2
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }
        var samples: [Double] = []
        var failures = 0
        for _ in 0..<max(1, count) {
            if Task.isCancelled { break }
            var req = URLRequest(url: cacheBusted(url), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
            req.httpMethod = "GET"
            req.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) PingPulse", forHTTPHeaderField: "User-Agent")
            let t0 = DispatchTime.now().uptimeNanoseconds
            do {
                let (_, resp) = try await session.data(for: req)
                let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
                if let http = resp as? HTTPURLResponse, (200..<400).contains(http.statusCode) {
                    samples.append(ms)
                } else { failures += 1 }
            } catch { failures += 1 }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
        return (samples, failures)
    }

    /// Averages per-second samples after discarding warm-up seconds.
    static func summarize(_ perSecond: [Double], warmup: Double) -> (median: Double, p10: Double, peak: Double) {
        let drop = Int(max(0, warmup))
        let kept = perSecond.dropFirst(min(drop, max(0, perSecond.count - 1))).filter { $0.isFinite && $0 >= 0 }
        guard !kept.isEmpty else { return (0, 0, 0) }
        let arr = Array(kept)
        let sorted = arr.sorted()
        let median = disPercentile(sorted, 0.5)
        let p10 = disPercentile(sorted, 0.1)
        return (median, p10, sorted.last ?? median)
    }
}

// MARK: - Speedtest runner

enum SpeedtestEngine {
    struct Outcome {
        var result: SpeedtestResult
        var downloadSamples: [Double] = []
        var uploadSamples: [Double] = []
    }

    static func run(server: SpeedServer, config: SpeedtestConfig, progress: (@Sendable (String, Double) -> Void)? = nil) async -> Outcome {
        var res = SpeedtestResult(serverID: server.id, serverName: server.name, service: server.service, location: server.location, bytesUsed: 0, seconds: 0)
        let started = Date()
        var errors: [String] = []
        guard let pingURL = URL(string: server.pingURL) else {
            res.error = "Invalid server URL."
            return Outcome(result: res)
        }
        progress?("Measuring latency…", 0.02)
        let ping = await SpeedMeter.latencySamples(url: pingURL, count: 8, timeout: 6)
        if let first = ping.samples.first {
            res.pingMs = disRound(disPercentile(ping.samples, 0.5), 1)
            let diffs = zip(ping.samples.dropFirst(), ping.samples).map { abs($0 - $1) }
            res.jitterMs = diffs.isEmpty ? 0 : disRound(diffs.reduce(0, +) / Double(diffs.count), 1)
        } else if ping.failures > 0 {
            errors.append("Latency test failed (server unreachable).")
        }

        // Download
        if let dlURL = URL(string: server.downloadURL) {
            progress?("Measuring download for \(Int(config.duration)) s…", 0.08)
            let dl = await SpeedMeter.download(url: dlURL, duration: config.duration) { p in
                progress?("Measuring download…", 0.08 + p * 0.45)
            }
            res.bytesUsed += Double(dl.bytes)
            res.downloadSamples = dl.perSecondMbps
            let sum = SpeedMeter.summarize(dl.perSecondMbps, warmup: config.warmupSeconds)
            if sum.median > 0 {
                res.downloadMbps = disRound(sum.median, 2)
                res.downloadP10Mbps = disRound(sum.p10, 2)
                res.downloadPeakMbps = disRound(sum.peak, 2)
            } else {
                errors.append("Download failed\(dl.error.isEmpty ? "" : ": \(dl.error)")")
            }
        } else {
            errors.append("No download URL for this server.")
        }

        // Upload
        if config.includeUpload, let upURL = URL(string: server.uploadURL ?? "") {
            progress?("Measuring upload for \(Int(config.duration)) s…", 0.55)
            let up = await SpeedMeter.upload(url: upURL, payloadBytes: config.uploadPayloadBytes, duration: config.duration) { p in
                progress?("Measuring upload…", 0.55 + p * 0.42)
            }
            res.bytesUsed += Double(up.bytes)
            res.uploadSamples = up.perSecondMbps
            let sum = SpeedMeter.summarize(up.perSecondMbps, warmup: config.warmupSeconds)
            if sum.median > 0 {
                res.uploadMbps = disRound(sum.median, 2)
                res.uploadP10Mbps = disRound(sum.p10, 2)
            } else {
                errors.append("Upload failed\(up.error.isEmpty ? "" : ": \(up.error)")")
            }
        } else if config.includeUpload {
            res.caveat = "Upload is not supported by this server."
        }
        res.seconds = Date().timeIntervalSince(started)
        res.error = errors.joined(separator: " ")
        if res.downloadMbps == nil && res.pingMs == nil { res.error = res.error.isEmpty ? "Server did not answer." : res.error }
        progress?("Done", 1.0)
        return Outcome(result: res)
    }
}

// MARK: - Speedtest service (UI state)

struct CustomSpeedServer: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var location: String
    var downloadURL: String
    var uploadURL: String
    var pingURL: String
}

@MainActor
final class SpeedtestService: ObservableObject {
    @Published var servers: [SpeedServer] = SpeedServerCatalog.presets
    @Published var results: [SpeedtestResult] = []
    @Published var selectedServerID: String = SpeedServerCatalog.presets.first?.id ?? ""
    @Published var isRunning = false
    @Published var progress: Double = 0
    @Published var statusLine: String = "Pick a server and press Start Speedtest."
    @Published var activeResult: SpeedtestResult? = nil
    @Published var duration: Double = 10
    @Published var includeUpload: Bool = true
    @Published var compareAll = false

    private let defaults = UserDefaults.standard
    private let historyKey = "pp_speedtest_history"
    private let customKey = "pp_speedtest_custom_servers"
    private var custom: [CustomSpeedServer] = []

    init() {
        if let data = defaults.data(forKey: historyKey),
           let decoded = try? JSONDecoder().decode([SpeedtestResult].self, from: data) {
            results = decoded
        }
        if let data = defaults.data(forKey: customKey),
           let decoded = try? JSONDecoder().decode([CustomSpeedServer].self, from: data) {
            custom = decoded
        }
        rebuildServers()
        activeResult = results.first
        if let sel = servers.first(where: { $0.id == selectedServerID }) {
            statusLine = "Ready · \(sel.service) · \(sel.location)"
        }
    }

    private func rebuildServers() {
        let extra = custom.map {
            SpeedServer(id: "custom-\($0.id)", name: $0.name, service: "Custom", location: $0.location.isEmpty ? "Custom location" : $0.location,
                        pingURL: $0.pingURL.isEmpty ? $0.downloadURL : $0.pingURL, downloadURL: $0.downloadURL,
                        uploadURL: $0.uploadURL.isEmpty ? nil : $0.uploadURL, isCustom: true)
        }
        servers = SpeedServerCatalog.presets + extra
        if !servers.contains(where: { $0.id == selectedServerID }) { selectedServerID = servers.first?.id ?? "" }
    }

    var selectedServer: SpeedServer? {
        servers.first(where: { $0.id == selectedServerID }) ?? servers.first
    }

    var services: [String] {
        var seen: [String] = []
        for s in servers where !seen.contains(s.service) { seen.append(s.service) }
        return seen
    }

    func addCustomServer(name: String, location: String, downloadURL: String, uploadURL: String, pingURL: String) -> String? {
        let dl = downloadURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: dl), let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https", u.host != nil else {
            statusLine = "Enter a valid http(s) download URL for the custom server."
            return nil
        }
        let cs = CustomSpeedServer(name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? u.host ?? "Custom server" : name.trimmingCharacters(in: .whitespacesAndNewlines),
                                   location: location.trimmingCharacters(in: .whitespacesAndNewlines),
                                   downloadURL: dl,
                                   uploadURL: uploadURL.trimmingCharacters(in: .whitespacesAndNewlines),
                                   pingURL: pingURL.trimmingCharacters(in: .whitespacesAndNewlines))
        custom.append(cs)
        persistCustom()
        rebuildServers()
        selectedServerID = "custom-\(cs.id)"
        return cs.id
    }

    func removeCustomServer(id: String) {
        guard let uuid = servers.first(where: { $0.id == id })?.id.replacingOccurrences(of: "custom-", with: "") else { return }
        custom.removeAll { $0.id == uuid }
        persistCustom()
        rebuildServers()
    }

    private func persistCustom() {
        if let data = try? JSONEncoder().encode(custom) { defaults.set(data, forKey: customKey) }
    }

    private func persistHistory() {
        if results.count > 60 { results.removeFirst(results.count - 60) }
        if let data = try? JSONEncoder().encode(results) { defaults.set(data, forKey: historyKey) }
    }

    func runSelected() async {
        guard let server = selectedServer else { return }
        await run(server: server)
    }

    func run(server: SpeedServer) async {
        guard !isRunning else { return }
        isRunning = true
        progress = 0
        statusLine = "Testing \(server.name)…"
        let cfg = SpeedtestConfig(duration: max(4, duration), warmupSeconds: 2, streams: 4, includeUpload: includeUpload, uploadPayloadBytes: 16 * 1024 * 1024)
        let outcome = await SpeedtestEngine.run(server: server, config: cfg) { [weak self] line, p in
            Task { @MainActor in
                self?.statusLine = line
                self?.progress = p
            }
        }
        var r = outcome.result
        r.timestamp = Date()
        r.uploadSamples = outcome.uploadSamples
        activeResult = r
        results.insert(r, at: 0)
        persistHistory()
        progress = 1
        isRunning = false
        if r.downloadMbps != nil || r.pingMs != nil {
            let ping = r.pingMs.map { String(format: "%.0f ms", $0) } ?? "—"
            let down = r.downloadMbps.map { String(format: "%.1f Mbps", $0) } ?? "—"
            let up = r.uploadMbps.map { String(format: "%.1f Mbps", $0) } ?? "—"
            statusLine = "Done · ping \(ping) · down \(down) · up \(up)\(r.error.isEmpty ? "" : " · \(r.error)")"
        } else {
            statusLine = "Failed · \(r.error.isEmpty ? "server did not answer" : r.error)"
        }
    }

    /// Tests every service's best preset back to back, short duration, for comparison.
    func runServiceComparison(seconds: Double = 6) async {
        guard !isRunning else { return }
        isRunning = true
        var seen: Set<String> = []
        let targets = servers.filter { !$0.isCustom && seen.insert($0.service).inserted }
        for (i, server) in targets.enumerated() {
            statusLine = "Comparing \(server.service) (\(i + 1)/\(targets.count))…"
            progress = Double(i) / Double(max(1, targets.count))
            let cfg = SpeedtestConfig(duration: seconds, warmupSeconds: 2, streams: 2, includeUpload: includeUpload, uploadPayloadBytes: 16 * 1024 * 1024)
            let outcome = await SpeedtestEngine.run(server: server, config: cfg, progress: nil)
            var r = outcome.result
            r.timestamp = Date()
            activeResult = r
            results.insert(r, at: 0)
            persistHistory()
        }
        progress = 1
        isRunning = false
        statusLine = "Service comparison finished."
    }

    func clearHistory() {
        results = []
        activeResult = nil
        defaults.removeObject(forKey: historyKey)
    }
}
