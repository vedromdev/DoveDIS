import Foundation
import SwiftUI

// Dove Internet Score — service layer.
// Runs probe packs, validates Raw, calls the pure DISCore algorithm, stores the
// session locally, and builds provider records. On-device by default.
// Probe packs are opt-in; scheduled runs are opt-in; aggregated uploads are opt-in.

@MainActor
final class DISService: ObservableObject {
    @Published var sessions: [DISSessionRecord] = []
    @Published var providerRecords: [DISProviderRecord] = []
    @Published var current: DISSessionRecord? = nil
    @Published var isRunning = false
    @Published var phase: String = "Ready"
    @Published var progress: Double = 0
    @Published var phaseLog: [String] = []
    @Published var errorMessage: String = ""
    @Published var lastRunNote: String = ""

    // Privacy / probe settings (persisted locally).
    @Published var optInProbePacks: Bool { didSet { defaults.set(optInProbePacks, forKey: Keys.optIn) } }
    @Published var optInScheduledRuns: Bool { didSet { defaults.set(optInScheduledRuns, forKey: Keys.scheduled); updateSchedule() } }
    @Published var optInAggregatedUpload: Bool { didSet { defaults.set(optInAggregatedUpload, forKey: Keys.upload) } }
    @Published var aggregatedUploadEndpoint: String { didSet { defaults.set(aggregatedUploadEndpoint, forKey: Keys.uploadEndpoint) } }
    @Published var advertisedDL: Double { didSet { defaults.set(advertisedDL, forKey: Keys.advertisedDL) } }
    @Published var advertisedUL: Double { didSet { defaults.set(advertisedUL, forKey: Keys.advertisedUL) } }
    @Published var domesticTestURL: String { didSet { defaults.set(domesticTestURL, forKey: Keys.domesticURL) } }
    @Published var selectedVersionFilter: String = DISVersion.algorithmVersion

    private let defaults = UserDefaults.standard
    private var scheduleTask: Task<Void, Never>?
    private var lastScheduledHour: String = ""
    private var uploadQueueURL: URL? = nil

    private enum Keys {
        static let optIn = "pp_dis_optin_probes"
        static let scheduled = "pp_dis_optin_scheduled"
        static let upload = "pp_dis_optin_upload"
        static let uploadEndpoint = "pp_dis_upload_endpoint"
        static let advertisedDL = "pp_dis_advertised_dl"
        static let advertisedUL = "pp_dis_advertised_ul"
        static let domesticURL = "pp_dis_domestic_url"
    }

    init() {
        optInProbePacks = defaults.bool(forKey: Keys.optIn)
        optInScheduledRuns = defaults.bool(forKey: Keys.scheduled)
        optInAggregatedUpload = defaults.bool(forKey: Keys.upload)
        aggregatedUploadEndpoint = defaults.string(forKey: Keys.uploadEndpoint) ?? ""
        advertisedDL = defaults.object(forKey: Keys.advertisedDL) as? Double ?? 100
        advertisedUL = defaults.object(forKey: Keys.advertisedUL) as? Double ?? 40
        domesticTestURL = defaults.string(forKey: Keys.domesticURL) ?? ""
        sessions = DISStore.loadSessions()
        refreshProviderRecords()
        current = sessions.last
        if optInScheduledRuns { updateSchedule() }
    }

    // MARK: - Derived data

    var history: [DISSessionRecord] {
        DISStore.filter(sessions: sessions, algorithmVersion: selectedVersionFilter).sorted { $0.timestamp < $1.timestamp }
    }

    var availableVersions: [String] {
        DISStore.availableVersions(sessions: sessions)
    }

    var latestFullRun: DISSessionRecord? {
        sessions.last(where: { !$0.isLightweight }) ?? sessions.last
    }

    var currentScoreSession: DISSessionRecord? {
        current ?? latestFullRun
    }

    var activeProviders: [DISProviderRecord] {
        providerRecords
    }

    func selectSession(_ id: UUID) {
        if let s = sessions.first(where: { $0.id == id }) { current = s }
    }

    func refreshProviderRecords() {
        providerRecords = DISStore.providerRecords(sessions: sessions, windowDays: 30)
    }

    // MARK: - Run control

    func runFull() async {
        await run(lightweight: false)
    }

    func runLightweight() async {
        await run(lightweight: true)
    }

    private func log(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        phaseLog.append("\(f.string(from: Date()))  \(line)")
        if phaseLog.count > 200 { phaseLog.removeFirst(phaseLog.count - 200) }
    }

    private func batteryPercent() async -> Double? {
        let r = await Shell.run("/usr/bin/pmset", ["-g", "batt"], timeout: 3)
        guard let range = r.out.range(of: #"(\d{1,3})%"#, options: .regularExpression) else { return nil }
        let digits = r.out[range].replacingOccurrences(of: "%", with: "")
        return Double(digits)
    }

    private func batteryCharging() async -> Bool {
        let r = await Shell.run("/usr/bin/pmset", ["-g", "batt"], timeout: 3)
        return r.out.contains("AC Power") || r.out.contains("charging") || r.out.contains("charged")
    }

    private func run(lightweight: Bool) async {
        guard !isRunning else { return }
        if !lightweight && !optInProbePacks {
            errorMessage = "Turn on the probe pack switch first. The censorship pack reads public target lists and sends probe traffic from this Mac."
            return
        }
        if lightweight && optInScheduledRuns {
            if ProcessInfo.processInfo.isLowPowerModeEnabled {
                lastRunNote = "Scheduled run skipped: Low Power Mode is on."
                return
            }
            if let batt = await batteryPercent(), batt < 20, !(await batteryCharging()) {
                lastRunNote = "Scheduled run skipped: battery is \(Int(batt))% and not charging."
                return
            }
        }
        isRunning = true
        errorMessage = ""
        phaseLog = []
        progress = 0
        let start = Date()
        let batteryStart = await batteryPercent()
        defer { isRunning = false }

        let env = await EnvironmentService.readEnvironment(includePublicIP: true, includeGeo: true)
        var cfg = DISProbeConfig()
        cfg.optInProbePacks = optInProbePacks
        cfg.includeCensorship = true
        cfg.includeThroughput = true
        cfg.includeLatency = true
        cfg.lightweight = lightweight
        cfg.advertisedDL = advertisedDL
        cfg.advertisedUL = advertisedUL
        cfg.domesticURL = domesticTestURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : domesticTestURL.trimmingCharacters(in: .whitespacesAndNewlines)
        cfg.systemResolvers = env.dnsServers
        cfg.serviceName = env.serviceName
        cfg.sustainedSeconds = lightweight ? 6 : 15
        cfg.latencySamples = lightweight ? 60 : 300
        cfg.dnsQueries = lightweight ? 120 : 300

        let resolvedGateway = await resolveGatewayOverride()
        cfg.gatewayIP = resolvedGateway
        // If the default route is a VPN tunnel, probe the physical gateway explicitly.
        if cfg.gatewayIP == nil { cfg.gatewayIP = await physicalGateway() }

        phase = "Starting probe run…"
        log(lightweight ? "Lightweight scheduled probe started (low data, \(optInProbePacks ? "censorship pack on" : "pack off"))." : "Full probe run started.")
        let output = await DISProbeEngine.run(config: cfg) { [weak self] message, p in
            Task { @MainActor in
                guard let self else { return }
                self.phase = message
                self.progress = min(0.98, max(self.progress, p))
                self.log(message)
            }
        }
        phase = "Computing DIS score…"
        progress = 0.99

        var raw = output.raw
        var partial = output.partialModules
        var evidence = output.evidence
        var notes = output.notes

        // Evidence volume: sessions in the window + this one.
        raw.n_sessions = Double(sessions.filter { Date().timeIntervalSince($0.timestamp) < 30 * 86_400 }.count + 1)

        // Temporal behaviour from stored history (only when enough distinct hours exist).
        let temporal = applyTemporalHistory(to: &raw)
        if temporal.applied {
            partial.removeAll { $0.hasPrefix("Temporal behaviour") }
            notes.append("Temporal behaviour computed from \(temporal.hours) hourly samples: diurnal CV \(String(format: "%.2f", raw.diurnal_cv)), worst hour factor \(String(format: "%.2f", raw.worst_hour_factor)).")
        }

        // Window capture (opt-in packs only): if the user is on a VPN, censorship results reflect the tunnel exit,
        // not the local ISP. Record that context clearly instead of hiding it.
        if env.isVPNActive {
            notes.append("A VPN/proxy was active during this run (\(env.connectedVPNs.first ?? env.interfaceName)). Censorship and throughput results describe the tunnel exit, not your ISP directly.")
        }
        if !env.city.isEmpty && env.city != "—" {
            notes.append("Coarse region: \(DISStore.coarseRegion(env.city)). This is stored at city level only.")
        }

        // Validate Raw on ingest: clamp fractions/rates, reject bad values.
        let validated: DISRaw
        do {
            validated = try raw.validated()
        } catch {
            errorMessage = "Probe output failed validation: \(error.localizedDescription)"
            phase = "Failed"
            log(errorMessage)
            return
        }
        raw = validated
        let result = disDoveScore(raw)

        let credits = !raw.gateway_loss_percent.isNaN && !partial.contains { $0.hasPrefix("Local link") }
            && (raw.gateway_loss_percent > 0.5 || raw.gateway_rtt_p95_ms > 25)
        let bottleneck = output.bottleneck || credits
        let duration = Date().timeIntervalSince(start)
        let batteryEnd = await batteryPercent()

        let region = DISStore.coarseRegion(env.city.isEmpty ? env.country : env.city)
        let hour = Calendar.current.component(.hour, from: Date())
        let isPeak = hour >= 19 && hour <= 23

        let record = DISSessionRecord(
            timestamp: Date(),
            algorithmVersion: DISVersion.algorithmVersion,
            raw: raw,
            result: result,
            accessType: output.accessType,
            providerName: env.isp == "—" || env.isp.isEmpty ? "Unknown provider" : env.isp,
            providerASN: env.asn == "—" ? "" : env.asn,
            region: region,
            localBottleneck: bottleneck,
            partialModules: partial,
            modules: output.modules,
            evidence: evidence,
            targets: output.targets,
            dnsComparisons: output.dnsComparisons,
            bottleneckNote: output.bottleneckNote,
            durationSeconds: disRound(duration, 1),
            dataUsedMB: disRound(output.dataUsedMB, 1),
            batteryStart: batteryStart,
            batteryEnd: batteryEnd,
            isLightweight: lightweight,
            isPeakHour: isPeak,
            notes: notes)

        sessions = DISStore.appendSession(record)
        current = record
        refreshProviderRecords()
        progress = 1
        phase = "Done"
        let batteryText: String
        if let b0 = batteryStart, let b1 = batteryEnd { batteryText = "\(Int(b0))% → \(Int(b1))%" } else { batteryText = "not available" }
        lastRunNote = String(format: "Run finished in %.0f s, used %.1f MB of data, battery %@. DIS %.2f · %@.", duration, output.dataUsedMB, batteryText, result.score, result.verdict)
        log(lastRunNote)
        if optInAggregatedUpload {
            let url = DISStore.writeAggregatedUploadQueue(records: providerRecords)
            uploadQueueURL = url
            log("Aggregated coarse upload payload written locally (delayed, city level, no identifiers).")
            await aggregatedUploadIfConfigured()
        }
    }

    // MARK: - Gateway helpers

    private func resolveGatewayOverride() async -> String? {
        nil
    }

    /// Physical gateway when the default route is a VPN tunnel.
    private func physicalGateway() async -> String? {
        let route = await Shell.run("/sbin/route", ["-n", "get", "default"], timeout: 4)
        var iface = ""
        var gw = ""
        for line in route.out.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("interface:") { iface = t.replacingOccurrences(of: "interface:", with: "").trimmingCharacters(in: .whitespaces) }
            if t.hasPrefix("gateway:") { gw = t.replacingOccurrences(of: "gateway:", with: "").trimmingCharacters(in: .whitespaces) }
        }
        if !iface.hasPrefix("utun") && !iface.hasPrefix("ppp") && !gw.isEmpty { return gw }
        for dev in ["en0", "en1", "en2"] {
            let r = await Shell.run("/usr/sbin/ipconfig", ["getoption", dev, "router"], timeout: 3)
            let g = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
            if r.ok, !g.isEmpty { return g }
        }
        return nil
    }

    // MARK: - Temporal behaviour from history

    private func applyTemporalHistory(to raw: inout DISRaw) -> (applied: Bool, hours: Int) {
        let history = sessions.filter { $0.timestamp > Date().addingTimeInterval(-14 * 86_400) && !$0.localBottleneck }
        guard !history.isEmpty else { return (false, 0) }
        let cal = Calendar.current
        var byHour: [Int: [Double]] = [:]
        for s in history {
            let h = cal.component(.hour, from: s.timestamp)
            let speed = s.raw.dl_intl_median_mbps
            if speed > 0.2 { byHour[h, default: []].append(speed) }
        }
        let hourlyMedians = byHour.mapValues { disPercentile($0.sorted(), 0.5) }
        let hours = hourlyMedians.count
        guard hours >= 6 else { return (false, hours) }
        let values = Array(hourlyMedians.values)
        let mean = values.reduce(0, +) / Double(values.count)
        if mean > 0 {
            let variance = values.reduce(0.0) { $0 + pow($1 - mean, 2) } / Double(values.count)
            raw.diurnal_cv = disClamp(sqrt(variance) / mean, 0, 3)
            let worst = values.min() ?? mean
            raw.worst_hour_factor = disClamp(worst / mean)
        }
        // Peak vs off-peak p10 for the last 7 days where a session exists in each window.
        var peakSpeeds: [Double] = [], offSpeeds: [Double] = []
        for s in history where s.timestamp > Date().addingTimeInterval(-7 * 86_400) {
            let h = cal.component(.hour, from: s.timestamp)
            if h >= 19 && h <= 23 {
                if s.raw.dl_intl_p10_mbps > 0.2 { peakSpeeds.append(s.raw.dl_intl_p10_mbps) }
            } else {
                if s.raw.dl_intl_p10_mbps > 0.2 { offSpeeds.append(s.raw.dl_intl_p10_mbps) }
            }
        }
        if !peakSpeeds.isEmpty && !offSpeeds.isEmpty {
            raw.peak_dl_p10_mbps = disRound(disPercentile(peakSpeeds.sorted(), 0.1), 2)
            raw.offpeak_dl_p10_mbps = disRound(disPercentile(offSpeeds.sorted(), 0.5), 2)
        }
        return (true, hours)
    }

    // MARK: - Opt-in scheduled lightweight runs (24-hour temporal sampling)

    private func updateSchedule() {
        scheduleTask?.cancel()
        scheduleTask = nil
        guard optInScheduledRuns else {
            lastRunNote = "Scheduled runs are off."
            return
        }
        lastRunNote = "Scheduled lightweight runs are on: one small run per hour, skipped on Low Power Mode or low battery."
        scheduleTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard let self, self.optInScheduledRuns, !self.isRunning else { continue }
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour], from: Date())
                let key = "\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)-\(comps.hour ?? 0)"
                if key != self.lastScheduledHour {
                    self.lastScheduledHour = key
                    await self.run(lightweight: true)
                }
            }
        }
    }

    // MARK: - Delayed, aggregated, coarse uploads (opt-in only)

    /// Sends only the aggregated coarse provider payload and only when the user
    /// opted in and configured an endpoint. No session data, no identifiers.
    func aggregatedUploadIfConfigured() async {
        guard optInAggregatedUpload else { return }
        let endpoint = aggregatedUploadEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: endpoint), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            log("Aggregated upload is on but no valid endpoint is set. Payload stays local.")
            return
        }
        let payloads = DISStore.aggregatedUploadPayloads(records: providerRecords)
        guard !payloads.isEmpty, let data = try? JSONEncoder().encode(payloads) else { return }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = data
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        let session = URLSession(configuration: cfg)
        do {
            let (_, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            log("Aggregated coarse upload returned HTTP \(code).")
        } catch {
            log("Aggregated upload failed (payload kept local): \(error.localizedDescription)")
        }
    }

    func clearHistory() {
        DISStore.deleteAll()
        sessions = []
        current = nil
        providerRecords = []
    }

    func deleteSession(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        try? DISStore.saveSessions(sessions)
        if current?.id == id { current = sessions.last }
        refreshProviderRecords()
    }
}
