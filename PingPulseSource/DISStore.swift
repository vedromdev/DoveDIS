import Foundation

// Dove Internet Score — data and storage.
// On-device only. No account, no identifiers, no precise location, no browsing history.
// Uploads are opt-in, delayed, aggregated and coarse (city level at most).

// MARK: - Privacy manifest

public enum DISPrivacy {
    public static let manifest: [String] = [
        "On-device computation: every DIS score is calculated and stored on this Mac.",
        "No account and no sign-in. Dove never asks for an e-mail, phone number or user ID.",
        "Probe packs are opt-in. Censorship and throughput probes only run after you press Start or schedule them.",
        "Raw results are local by default. Nothing is sent to a server unless you turn on aggregated uploads.",
        "Uploads are delayed, aggregated and coarse: provider name, access type, city-level region at most, counts and scores.",
        "No precise location: region is cut to city level and never stored with coordinates.",
        "No identifiers: no device ID, no advertising ID, no MAC address, no cookies.",
        "No browsing history: probes hit a fixed public target list and never read your browsing data."
    ]

    /// Records that must never exist in a stored session or upload payload.
    public static let forbiddenKeys: [String] = [
        "deviceId", "advertisingId", "idfa", "macAddress", "latitude", "longitude",
        "webHistory", "history", "account", "email", "cookie", "ssid"
    ]
}

// MARK: - Probe detail models

public enum DISTargetClassification: String, Codable, CaseIterable {
    case ok = "OK"
    case dnsPoisoned = "DNS POISONED"
    case ipBlocked = "IP BLOCKED"
    case sniRst = "SNI RST"
    case blockpage = "BLOCKPAGE"
    case throttled = "THROTTLED"
    case timeout = "TIMEOUT"
    case inconclusive = "INCONCLUSIVE"

    public var isBlocked: Bool {
        switch self {
        case .dnsPoisoned, .ipBlocked, .sniRst, .blockpage: return true
        default: return false
        }
    }
}

public struct DISTargetResult: Codable, Identifiable, Equatable {
    public var id: UUID = UUID()
    public var category: String
    public var host: String
    public var isControl: Bool
    public var classification: DISTargetClassification
    public var detail: String
    public var attempts: Int
    public var confirmations: Int
    public var methods: String
    public var latencyMs: Double?
    public var timestamp: Date = Date()
}

public struct DISDNSComparison: Codable, Identifiable, Equatable {
    public var id: UUID = UUID()
    public var domain: String
    public var systemAnswers: [String]
    public var referenceAnswers: [String]
    public var resolver: String
    public var verdict: String
    public var detail: String
}

public struct DISEvidenceItem: Codable, Identifiable, Equatable {
    public var id: UUID = UUID()
    public var flag: String
    public var module: String
    public var probed: String
    public var answered: String
    public var when: Date = Date()
    public var confirmations: Int
    public var attempts: Int
    public var methods: String
}

public struct DISModuleStatus: Codable, Identifiable, Equatable {
    public var id: String { name }
    public var name: String
    public var status: String        // complete | partial | skipped
    public var note: String
    public var probes: Int
    public var confirmations: Int
}

// MARK: - Session record

public struct DISSessionRecord: Codable, Identifiable, Equatable {
    public var id: UUID = UUID()
    public var timestamp: Date = Date()
    public var algorithmVersion: String = DISVersion.algorithmVersion
    public var raw: DISRaw
    public var result: DISResult
    public var accessType: String            // wifi | mobile | wired
    public var providerName: String
    public var providerASN: String
    public var region: String                // city level at most
    public var localBottleneck: Bool
    public var partialModules: [String]
    public var modules: [DISModuleStatus]
    public var evidence: [DISEvidenceItem]
    public var targets: [DISTargetResult]
    public var dnsComparisons: [DISDNSComparison]
    public var bottleneckNote: String
    public var durationSeconds: Double
    public var dataUsedMB: Double
    public var batteryStart: Double?
    public var batteryEnd: Double?
    public var isLightweight: Bool
    public var isPeakHour: Bool
    public var notes: [String]
}

// MARK: - Provider record

public struct DISProviderRecord: Codable, Identifiable, Equatable {
    public var id: String { "\(providerName)|\(accessType)|\(region)" }
    public var providerName: String
    public var providerASN: String
    public var accessType: String
    public var region: String
    public var windowDays: Int
    public var sessionCount: Int
    public var excludedLocalBottleneck: Int
    public var medianSessionDIS: Double
    public var p20: Double
    public var expectedShortfall20: Double
    public var peakHourMedian: Double
    public var providerDis: Double
    public var trend: Double
    public var evidence: Double
    public var shutdownDayShare: Double
    public var localBottleneckOnly: Bool
    public var lastUpdated: Date
}

// MARK: - Coarse aggregated upload payload (opt-in only)

public struct DISAggregatedUploadPayload: Codable {
    public var schema: String = "dove-dis-aggregate-v1"
    public var algorithmVersion: String = DISVersion.algorithmVersion
    public var generatedAtDay: String           // day granularity only (delayed)
    public var provider: String
    public var providerASN: String
    public var accessType: String
    public var region: String                   // city level at most
    public var windowDays: Int
    public var sessionCount: Int
    public var providerDis: Double
    public var medianSessionDIS: Double
    public var p20: Double
    public var expectedShortfall20: Double
    public var peakHourMedian: Double
    public var trend: Double
    public var evidence: Double
    public var shutdownDayShare: Double
}

// MARK: - Store

public enum DISStore {
    public static let sessionsKey = "pp_dis_sessions_v2"
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    /// Default on-disk location. Tests can pass another directory.
    public static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("PingPulse", isDirectory: true).appendingPathComponent("dis", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func sessionsURL(directory: URL = defaultDirectory()) -> URL {
        directory.appendingPathComponent("sessions.json")
    }

    public static func loadSessions(directory: URL = defaultDirectory()) -> [DISSessionRecord] {
        guard let data = try? Data(contentsOf: sessionsURL(directory: directory)) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([DISSessionRecord].self, from: data)) ?? []
    }

    public static func saveSessions(_ sessions: [DISSessionRecord], directory: URL = defaultDirectory()) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(sessions)
        try data.write(to: sessionsURL(directory: directory), options: .atomic)
    }

    @discardableResult
    public static func appendSession(_ record: DISSessionRecord, directory: URL = defaultDirectory()) -> [DISSessionRecord] {
        var all = loadSessions(directory: directory)
        var rec = record
        rec.algorithmVersion = DISVersion.algorithmVersion
        all.append(rec)
        // Keep the latest 400 sessions (roughly a year of daily runs).
        if all.count > 400 { all.removeFirst(all.count - 400) }
        try? saveSessions(all, directory: directory)
        return all
    }

    public static func deleteAll(directory: URL = defaultDirectory()) {
        try? FileManager.default.removeItem(at: sessionsURL(directory: directory))
    }

    /// Sessions always carry their algorithm version. Filtering by version is explicit.
    public static func filter(sessions: [DISSessionRecord], algorithmVersion: String? = nil) -> [DISSessionRecord] {
        guard let algorithmVersion else { return sessions }
        return sessions.filter { $0.algorithmVersion == algorithmVersion }
    }

    public static func availableVersions(sessions: [DISSessionRecord]) -> [String] {
        Array(Set(sessions.map { $0.algorithmVersion })).sorted()
    }

    /// City-level coarse region only. Removes anything finer and strips coordinates.
    public static func coarseRegion(_ raw: String) -> String {
        let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = parts.first, !first.isEmpty, first != "—" else { return "Unknown" }
        return String(first.prefix(48))
    }

    /// Computes 30-day provider records. Results are always split by provider,
    /// access type and region. Local-bottleneck sessions are excluded from the numbers
    /// when clean sessions exist; a group made only of them is marked localBottleneckOnly.
    public static func providerRecords(sessions: [DISSessionRecord], windowDays: Int = 30, now: Date = Date(), algorithmVersion: String? = nil) -> [DISProviderRecord] {
        let cutoff = now.addingTimeInterval(-Double(windowDays) * 86_400)
        let windowed = filter(sessions: sessions, algorithmVersion: algorithmVersion)
            .filter { $0.timestamp >= cutoff && $0.timestamp <= now.addingTimeInterval(3600) }
        var groups: [String: [DISSessionRecord]] = [:]
        for s in windowed {
            let key = "\(s.providerName)|\(s.accessType)|\(coarseRegion(s.region))"
            groups[key, default: []].append(s)
        }
        var out: [DISProviderRecord] = []
        for (_, list) in groups {
            let sorted = list.sorted { $0.timestamp < $1.timestamp }
            let excluded = sorted.filter { $0.localBottleneck }
            let usable = sorted.filter { !$0.localBottleneck }
            // Strictly exclude local-bottleneck runs from provider blame. If every run in the
            // group was flagged, keep the record as a clearly labelled reference only.
            let localOnly = usable.isEmpty
            let effective = localOnly ? sorted : usable
            guard let first = effective.first else { continue }
            let scores = effective.map { $0.result.score }
            let peaks = effective.filter { $0.isPeakHour }.map { $0.result.score }
            // Evidence is measured against how long this provider has actually been observed:
            // distinct calendar days with sessions, or the span from the oldest session to now.
            let distinctDays = Double(Set(effective.map { dayFormatter.string(from: $0.timestamp) }).count)
            let spanDays = effective.reduce(0.0) { max($0, now.timeIntervalSince($1.timestamp) / 86_400) } + 1.0
            let observedDays = max(1.0, min(Double(windowDays), max(distinctDays, spanDays)))
            let stats = disProviderScore(sessionScores: scores, peakHourScores: peaks, daysObserved: observedDays)
            let evidence = Double(stats["evidence"] ?? 0)
            let shutdownShare = Double(effective.filter { $0.result.score < 10 }.count) / Double(max(1, effective.count))
            out.append(DISProviderRecord(
                providerName: first.providerName,
                providerASN: first.providerASN,
                accessType: first.accessType,
                region: coarseRegion(first.region),
                windowDays: windowDays,
                sessionCount: effective.count,
                excludedLocalBottleneck: excluded.count,
                medianSessionDIS: stats["median"] ?? 0,
                p20: stats["p20"] ?? 0,
                expectedShortfall20: stats["expected_shortfall_20"] ?? 0,
                peakHourMedian: stats["peak_median"] ?? 0,
                providerDis: stats["provider_dis"] ?? 0,
                trend: stats["trend_points"] ?? 0,
                evidence: evidence,
                shutdownDayShare: disRound(shutdownShare, 3),
                localBottleneckOnly: localOnly,
                lastUpdated: now))
        }
        return out.sorted { $0.providerDis < $1.providerDis }
    }

    /// Builds coarse, aggregated, delayed payloads. These contain no session timestamps,
    /// no targets, no browsing data, no identifiers and no precise location.
    public static func aggregatedUploadPayloads(records: [DISProviderRecord]) -> [DISAggregatedUploadPayload] {
        let day = dayFormatter.string(from: Date())
        // Reference-only records (all runs flagged LOCAL BOTTLENECK) never leave this Mac.
        return records.filter { !$0.localBottleneckOnly }.map { r in
            DISAggregatedUploadPayload(
                generatedAtDay: day,
                provider: r.providerName,
                providerASN: r.providerASN,
                accessType: r.accessType,
                region: coarseRegion(r.region),
                windowDays: r.windowDays,
                sessionCount: r.sessionCount,
                providerDis: r.providerDis,
                medianSessionDIS: r.medianSessionDIS,
                p20: r.p20,
                expectedShortfall20: r.expectedShortfall20,
                peakHourMedian: r.peakHourMedian,
                trend: r.trend,
                evidence: r.evidence,
                shutdownDayShare: r.shutdownDayShare)
        }
    }

    /// Local-only upload queue. Nothing leaves the Mac unless an aggregated endpoint is
    /// configured and the user turns uploads on. The payload is coarse and delayed.
    public static func writeAggregatedUploadQueue(records: [DISProviderRecord], directory: URL = defaultDirectory()) -> URL? {
        let payloads = aggregatedUploadPayloads(records: records)
        guard !payloads.isEmpty else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payloads) else { return nil }
        let url = directory.appendingPathComponent("aggregated-upload.json")
        try? data.write(to: url, options: .atomic)
        return url
    }
}
