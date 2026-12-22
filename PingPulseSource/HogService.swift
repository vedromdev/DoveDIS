import Foundation
import SwiftUI
import Darwin

enum ProcessCategory: String, CaseIterable, Identifiable {
    case gameFocus = "Game Focus"
    case browser = "Browser"
    case downloader = "Downloader"
    case cloudSync = "Cloud Sync"
    case media = "Media / Stream"
    case vpnOrProxy = "VPN / Proxy"
    case system = "System"
    case other = "Other"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .gameFocus: return "gamecontroller.fill"
        case .browser: return "globe"
        case .downloader: return "arrow.down.circle.fill"
        case .cloudSync: return "arrow.triangle.2.circlepath.icloud.fill"
        case .media: return "play.circle.fill"
        case .vpnOrProxy: return "lock.shield.fill"
        case .system: return "gearshape.fill"
        case .other: return "app.fill"
        }
    }

    var color: Color {
        switch self {
        case .gameFocus: return Theme.yellow
        case .browser: return Theme.accent
        case .downloader: return Theme.orange
        case .cloudSync: return Theme.purple
        case .media: return Theme.pink
        case .vpnOrProxy: return Theme.green
        case .system: return Theme.faint
        case .other: return Theme.subtext
        }
    }
}

struct NetworkProcess: Identifiable, Hashable {
    var id: Int32 { pid }
    let pid: Int32
    let name: String
    var displayName: String { name }
    var category: ProcessCategory
    var downloadBytesPerSec: Double
    var uploadBytesPerSec: Double
    var totalBytesIn: UInt64
    var totalBytesOut: UInt64
    var isSuspended: Bool
    var isProtected: Bool
    var isWhitelisted: Bool
    var isGameFocus: Bool
    var totalRate: Double { downloadBytesPerSec + uploadBytesPerSec }
}

enum ProcessClassifier {
    static let gameKeywords: [String] = ["roblox", "league", "valorant", "cs2", "csgo", "dota", "fortnite", "epicgameslauncher", "battle.net", "wow", "worldofwarcraft", "overwatch", "minecraft", "riotclient", "genshin", "apex", "gta", "fivem", "pubg", "steam", "game"]
    static let browserKeywords: [String] = ["safari", "google chrome", "chrome", "firefox", "arc", "brave", "microsoft edge", "opera", "vivaldi", "webkit"]
    static let downloaderKeywords: [String] = ["transmission", "qbittorrent", "utorrent", "aria2", "download", "folx", "free download manager", "idm"]
    static let cloudKeywords: [String] = ["dropbox", "google drive", "googledrive", "onedrive", "icloud", "box", "backblaze", "megasync", "creative cloud", "adobesync"]
    static let mediaKeywords: [String] = ["spotify", "netflix", "youtube", "music", "vlc", "iina", "twitch", "podcast", "sonos", "plex", "steamwebhelper"]
    static let vpnKeywords: [String] = ["vpn", "wireguard", "openvpn", "tailscale", "clash", "surge", "shadowrocket", "v2ray", "xray", "sing-box", "warp", "tor", "proxy", "lantern", "streisand", "v2box", "hiddify"]
    static let systemKeywords: [String] = ["mDNSResponder", "apsd", "syslogd", "nsurlsessiond", "cloudd", "bird", "kernel_task", "launchd", "rapportd", "sharingd", "symptomsd", "wifianalyticsd", "netbiosd", "identityservicesd", "apsd", "controlcenter", "weather", "locationd", "trustd", "ocspd", "softwareupdated", "softwareupdate", "backupd", "timemachine", "spotlight", "mds", "mds_stores", "photoanalysisd", "photolibraryd", "parsec-fbf", "remotemanagementd", "authd", "wirelessproxd", "airportd", "bluetoothd", "findmydevice", "corespeechd", "siriactionsd", "assistantd", "callservicesd", "imagent", "soagent", "akd", "appstoreagent", "storeaccountd", "storedownloadd", "nmagent", "nehelper", "nesessionmanager", "com.apple.WebKit.Networking", "pingpulse"]
    static let protectedNames: [String] = ["Discord", "Zoom", "Spotify", "PingPulse"]

    static func classify(name: String, whitelist: Set<String>, gameFocus: String?) -> (ProcessCategory, Bool, Bool) {
        let lower = name.lowercased()
        let isWhitelisted = whitelist.contains(where: { $0.lowercased() == lower })
        let isGame = gameKeywords.contains(where: { lower.contains($0) })
        let isSystem = systemKeywords.contains(where: { lower.contains($0.lowercased()) })
        let isProtected = isWhitelisted || isSystem || lower == "pingpulse"
        if let focus = gameFocus?.lowercased(), !focus.isEmpty, lower == focus || lower.contains(focus) {
            return (.gameFocus, true, isProtected)
        }
        if isGame { return (.gameFocus, true, isProtected) }
        if browserKeywords.contains(where: { lower.contains($0) }) && !isSystem { return (.browser, false, isProtected) }
        if downloaderKeywords.contains(where: { lower.contains($0) }) { return (.downloader, false, isProtected) }
        if cloudKeywords.contains(where: { lower.contains($0) }) { return (.cloudSync, false, isProtected) }
        if mediaKeywords.contains(where: { lower.contains($0) }) { return (.media, false, isProtected) }
        if vpnKeywords.contains(where: { lower.contains($0) }) && !isSystem { return (.vpnOrProxy, false, isProtected) }
        if isSystem { return (.system, false, true) }
        return (.other, false, isProtected)
    }
}

@MainActor
final class HogService: ObservableObject {
    @Published var processes: [NetworkProcess] = []
    @Published var frozenPids: Set<Int32> = []
    @Published var whitelist: Set<String> = ["Discord", "Spotify", "Zoom"]
    @Published var gameFocusName: String? = nil
    @Published var searchQuery: String = ""
    @Published var selectedCategory: ProcessCategory? = nil
    @Published var totalDownloadRate: Double = 0
    @Published var totalUploadRate: Double = 0
    @Published var isMonitoring: Bool = false
    @Published var statusMessage: String = ""
    @Published var lastRefresh: Date? = nil
    @Published var isRefreshing: Bool = false

    private var monitorTask: Task<Void, Never>?
    private var lastTotals: [Int32: (UInt64, UInt64)] = [:]
    private var lastSampleTime: Date? = nil

    init() {
        if let saved = UserDefaults.standard.stringArray(forKey: "pp_hog_whitelist") {
            whitelist = Set(saved)
        }
        if let focus = UserDefaults.standard.string(forKey: "pp_game_focus"), !focus.isEmpty {
            gameFocusName = focus
        }
    }

    func persistWhitelist() {
        UserDefaults.standard.set(Array(whitelist), forKey: "pp_hog_whitelist")
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        let raw = await Self.readNettop()
        applySnapshot(raw)
        isRefreshing = false
        lastRefresh = Date()
    }

    private static func readNettop() async -> [Int32: (String, UInt64, UInt64)] {
        let path = Shell.which("nettop") ?? "/usr/bin/nettop"
        let res = await Shell.run(path, ["-P", "-L", "2", "-s", "1", "-J", "bytes_in,bytes_out", "-n", "-x"], timeout: 8)
        let out = res.out
        var snapshots: [[Int32: (String, UInt64, UInt64)]] = []
        var current: [Int32: (String, UInt64, UInt64)] = [:]
        var hasHeader = false
        for rawLine in out.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.contains("bytes_in") && line.contains("bytes_out") {
                if hasHeader && !current.isEmpty {
                    snapshots.append(current)
                    current = [:]
                }
                hasHeader = true
                continue
            }
            let parts = line.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count >= 3 else { continue }
            let proc = String(parts[0])
            guard let dot = proc.lastIndex(of: "."), let pid = Int32(proc[proc.index(after: dot)...]) else { continue }
            let name = String(proc[..<dot])
            let inBytes = UInt64(parts[1]) ?? 0
            let outBytes = UInt64(parts[2]) ?? 0
            current[pid] = (name, inBytes, outBytes)
        }
        if !current.isEmpty { snapshots.append(current) }
        guard snapshots.count >= 2 else { return snapshots.last ?? [:] }
        let prev = snapshots[snapshots.count - 2]
        let last = snapshots[snapshots.count - 1]
        // Return tuples as (name, delta_in, delta_out) mapped into cumulative-like fields; caller applies rates.
        var outMap: [Int32: (String, UInt64, UInt64)] = [:]
        for (pid, cur) in last {
            let old = prev[pid]
            let dIn = cur.1 >= (old?.1 ?? 0) ? cur.1 - (old?.1 ?? 0) : cur.1
            let dOut = cur.2 >= (old?.2 ?? 0) ? cur.2 - (old?.2 ?? 0) : cur.2
            outMap[pid] = (cur.0, dIn, dOut)
        }
        return outMap
    }

    private func applySnapshot(_ snap: [Int32: (String, UInt64, UInt64)]) {
        let now = Date()
        let elapsed = max(0.4, now.timeIntervalSince(lastSampleTime ?? now.addingTimeInterval(-1.0)))
        lastSampleTime = now
        // Refresh frozen state from kill(pid, 0)? Keep tracked set, prune dead processes.
        var live: Set<Int32> = []
        var newProcesses: [NetworkProcess] = []
        for (pid, value) in snap {
            let (name, dIn, dOut) = value
            if pid <= 0 { continue }
            // Skip root kernel helper noise unless it has traffic
            if dIn == 0 && dOut == 0 && !frozenPids.contains(pid) { continue }
            live.insert(pid)
            let cls = ProcessClassifier.classify(name: name, whitelist: whitelist, gameFocus: gameFocusName)
            let prev = lastTotals[pid]
            let cumIn = (prev?.0 ?? 0) &+ dIn
            let cumOut = (prev?.1 ?? 0) &+ dOut
            lastTotals[pid] = (cumIn, cumOut)
            let p = NetworkProcess(
                pid: pid,
                name: name,
                category: cls.0,
                downloadBytesPerSec: Double(dIn) / elapsed,
                uploadBytesPerSec: Double(dOut) / elapsed,
                totalBytesIn: cumIn,
                totalBytesOut: cumOut,
                isSuspended: frozenPids.contains(pid),
                isProtected: cls.2,
                isWhitelisted: cls.2 || whitelist.contains(where: { $0.lowercased() == name.lowercased() }),
                isGameFocus: cls.1
            )
            newProcesses.append(p)
        }
        frozenPids = frozenPids.filter { live.contains($0) || kill($0, 0) == 0 }
        newProcesses.sort { $0.totalRate > $1.totalRate }
        processes = newProcesses
        totalDownloadRate = newProcesses.reduce(0) { $0 + $1.downloadBytesPerSec }
        totalUploadRate = newProcesses.reduce(0) { $0 + $1.uploadBytesPerSec }
    }

    var filteredProcesses: [NetworkProcess] {
        processes.filter { p in
            let q = searchQuery.trimmingCharacters(in: .whitespaces).lowercased()
            let matchesQuery = q.isEmpty || p.name.lowercased().contains(q) || String(p.pid).contains(q)
            let matchesCategory = selectedCategory == nil || p.category == selectedCategory
            return matchesQuery && matchesCategory
        }
    }

    var detectedGames: [NetworkProcess] {
        processes.filter { $0.isGameFocus && $0.totalRate > 0 }
    }

    var bandwidthHogs: [NetworkProcess] {
        processes.filter { !$0.isProtected && !$0.isGameFocus && !$0.isSuspended && $0.totalRate >= 30_000 }
            .sorted { $0.totalRate > $1.totalRate }
    }

    func startMonitoring() {
        guard monitorTask == nil else { return }
        isMonitoring = true
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
        isMonitoring = false
    }

    @discardableResult
    func freeze(pid: Int32) -> Bool {
        if kill(pid, SIGSTOP) == 0 {
            frozenPids.insert(pid)
            if let idx = processes.firstIndex(where: { $0.pid == pid }) {
                let p = processes[idx]
                processes[idx] = NetworkProcess(pid: p.pid, name: p.name, category: p.category, downloadBytesPerSec: p.downloadBytesPerSec, uploadBytesPerSec: p.uploadBytesPerSec, totalBytesIn: p.totalBytesIn, totalBytesOut: p.totalBytesOut, isSuspended: true, isProtected: p.isProtected, isWhitelisted: p.isWhitelisted, isGameFocus: p.isGameFocus)
            }
            statusMessage = "Frozen \(processes.first(where: { $0.pid == pid })?.name ?? "process") (PID \(pid))."
            return true
        }
        statusMessage = "Could not freeze PID \(pid): \(String(cString: strerror(errno))). System processes need root."
        return false
    }

    @discardableResult
    func resume(pid: Int32) -> Bool {
        if kill(pid, SIGCONT) == 0 {
            frozenPids.remove(pid)
            if let idx = processes.firstIndex(where: { $0.pid == pid }) {
                let p = processes[idx]
                processes[idx] = NetworkProcess(pid: p.pid, name: p.name, category: p.category, downloadBytesPerSec: p.downloadBytesPerSec, uploadBytesPerSec: p.uploadBytesPerSec, totalBytesIn: p.totalBytesIn, totalBytesOut: p.totalBytesOut, isSuspended: false, isProtected: p.isProtected, isWhitelisted: p.isWhitelisted, isGameFocus: p.isGameFocus)
            }
            statusMessage = "Resumed PID \(pid)."
            return true
        }
        statusMessage = "Could not resume PID \(pid): \(String(cString: strerror(errno)))."
        return false
    }

    func freezeAllHogs() -> Int {
        var count = 0
        for p in bandwidthHogs {
            if freeze(pid: p.pid) { count += 1 }
        }
        return count
    }

    func resumeAll() -> Int {
        var count = 0
        for pid in frozenPids {
            if resume(pid: pid) { count += 1 }
        }
        return count
    }

    func terminate(pid: Int32) -> Bool {
        if kill(pid, SIGTERM) == 0 {
            frozenPids.remove(pid)
            statusMessage = "Sent SIGTERM to PID \(pid)."
            return true
        }
        statusMessage = "Could not terminate PID \(pid): \(String(cString: strerror(errno)))."
        return false
    }

    func toggleWhitelist(name: String) {
        if whitelist.contains(name) {
            whitelist.remove(name)
        } else {
            whitelist.insert(name)
        }
        persistWhitelist()
    }

    func setGameFocus(_ name: String?) {
        gameFocusName = name
        UserDefaults.standard.set(name ?? "", forKey: "pp_game_focus")
    }

    var frozenCount: Int { frozenPids.count }
    var savedBandwidthKbps: Double { (totalDownloadRate + totalUploadRate) / 1024.0 }
}
