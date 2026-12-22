import Foundation
import SwiftUI
import Network
import Security
import Darwin
import UniformTypeIdentifiers

enum V2RayConnectionState: String {
    case disconnected
    case connecting
    case connected
    case failed

    var label: String {
        switch self {
        case .disconnected: return "Disconnected"
        case .connecting: return "Connecting…"
        case .connected: return "Connected"
        case .failed: return "Failed"
        }
    }

    var color: Color {
        switch self {
        case .disconnected: return Theme.faint
        case .connecting: return Theme.yellow
        case .connected: return Theme.green
        case .failed: return Theme.red
        }
    }

    var icon: String {
        switch self {
        case .disconnected: return "circle.dotted"
        case .connecting: return "arrow.triangle.2.circlepath"
        case .connected: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }
}

struct ProxyExitInfo {
    var ip: String
    var isp: String
    var country: String
    var city: String
    var latencyMs: Double
    var ok: Bool
    var error: String = ""
}

final class PingLogBox: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""
    func append(_ s: String) {
        lock.lock()
        buffer += s
        if buffer.count > 12_000 { buffer = String(buffer.suffix(9_000)) }
        lock.unlock()
    }
    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return buffer
    }
}

@MainActor
final class V2RayService: ObservableObject {
    // Profiles and input
    @Published var profiles: [V2RayProfile] = [] { didSet { persistProfiles() } }
    @Published var selectedProfileID: UUID? = nil {
        didSet { UserDefaults.standard.set(selectedProfileID?.uuidString ?? "", forKey: "pp_v2ray_selected") }
    }
    @Published var linkInput: String = ""
    @Published var nameInput: String = ""
    @Published var subscriptionURL: String = ""
    @Published var statusMessage: String = ""
    @Published var isWorking = false

    // Endpoint tests
    @Published var testResults: [UUID: V2RayTestResult] = [:]
    @Published var testingIDs: Set<UUID> = []

    // Real config pings (URL tests through the real engine). Persisted so counts survive restarts.
    @Published var pingResults: [UUID: ConfigPingResult] = [:] { didSet { persistPings() } }
    @Published var pingingIDs: Set<UUID> = []
    @Published var isPingingAll = false
    @Published var pingAllProgress: Double = 0

    // Engines
    @Published var xrayPath: String? = nil
    @Published var singBoxPath: String? = nil
    @Published var openVPNPath: String? = nil
    @Published var amneziaWGPath: String? = nil
    @Published var xrayVersion: String = "—"
    @Published var singBoxVersion: String = "—"
    @Published var openVPNVersion: String = "Not found"
    @Published var amneziaVersion: String = "Not found"
    @Published var engineVersion: String = "Checking engines…"
    @Published var isInstallingEngine = false
    @Published var installMessage: String = ""

    // Connection
    @Published var state: V2RayConnectionState = .disconnected
    @Published var connectedProfileID: UUID? = nil
    @Published var connectError: String = ""
    @Published var logs: [String] = []
    @Published var exitInfo: ProxyExitInfo? = nil
    @Published var isTestingProxy = false
    @Published var systemProxyEnabled = false
    @Published var setSystemProxyOnConnect = false

    private var process: Process?
    private var logPipe: Pipe?
    private var openVPNPidFile: URL?
    private var amneziaConfURL: URL?

    nonisolated static let appSupportDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("PingPulse", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    var socksPort: Int { SettingsStore.shared.v2raySocksPort }
    var httpPort: Int { SettingsStore.shared.v2rayHTTPPort }

    init() {
        if let data = UserDefaults.standard.data(forKey: "pp_v2ray_profiles"),
           let decoded = try? JSONDecoder().decode([V2RayProfile].self, from: data) {
            profiles = decoded
        }
        if let saved = UserDefaults.standard.string(forKey: "pp_v2ray_selected"), let id = UUID(uuidString: saved) {
            selectedProfileID = id
        } else {
            selectedProfileID = profiles.first?.id
        }
        // Restore the last ping results (working-config counts must not reset to zero on restart).
        if let data = UserDefaults.standard.data(forKey: "pp_v2ray_pings"),
           let decoded = try? JSONDecoder().decode([UUID: ConfigPingResult].self, from: data) {
            let validIDs = Set(profiles.map { $0.id })
            pingResults = decoded.filter { validIDs.contains($0.key) }
        }
        xrayPath = V2RayService.locateEngine(named: "xray")
        singBoxPath = V2RayService.locateEngine(named: "sing-box")
        openVPNPath = V2RayService.locateOpenVPN()
        amneziaWGPath = V2RayService.locateAmnezia()
    }

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: "pp_v2ray_profiles")
        }
    }

    private func persistPings() {
        if let data = try? JSONEncoder().encode(pingResults) {
            UserDefaults.standard.set(data, forKey: "pp_v2ray_pings")
        }
    }

    // MARK: - Engine discovery

    nonisolated static func locateEngine(named name: String) -> String? {
        if let res = Bundle.main.resourceURL?.appendingPathComponent("bin/\(name)").path,
           FileManager.default.isExecutableFile(atPath: res) {
            return res
        }
        let local = appSupportDir.appendingPathComponent("bin/\(name)").path
        if FileManager.default.isExecutableFile(atPath: local) { return local }
        return nil
    }

    nonisolated static func locateOpenVPN() -> String? {
        let override = UserDefaults.standard.string(forKey: "pp_set_openvpn_path")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var candidates: [String] = []
        if !override.isEmpty { candidates.append(override) }
        candidates += ["/opt/homebrew/sbin/openvpn", "/opt/homebrew/bin/openvpn", "/usr/local/sbin/openvpn", "/usr/local/bin/openvpn", "/opt/local/sbin/openvpn", "/usr/sbin/openvpn", "/usr/bin/openvpn"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    nonisolated static func locateAmnezia() -> String? {
        let override = UserDefaults.standard.string(forKey: "pp_set_amnezia_path")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var candidates: [String] = []
        if !override.isEmpty { candidates.append(override) }
        candidates += ["/opt/homebrew/bin/awg-quick", "/opt/homebrew/sbin/awg-quick", "/usr/local/bin/awg-quick", "/usr/local/sbin/awg-quick"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func firstLine(_ text: String) -> String {
        text.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    func refreshEngines() async {
        xrayPath = V2RayService.locateEngine(named: "xray")
        singBoxPath = V2RayService.locateEngine(named: "sing-box")
        openVPNPath = V2RayService.locateOpenVPN()
        amneziaWGPath = V2RayService.locateAmnezia()

        if let x = xrayPath {
            let res = await Shell.run(x, ["version"], timeout: 5)
            xrayVersion = res.ok ? firstLine(res.out).replacingOccurrences(of: " (Xray, Penetrates Everything.)", with: "") : "Error"
        } else { xrayVersion = "Not installed" }
        if let s = singBoxPath {
            let res = await Shell.run(s, ["version"], timeout: 5)
            singBoxVersion = res.ok ? firstLine(res.out) : "Error"
        } else { singBoxVersion = "Not installed" }
        if let o = openVPNPath {
            let res = await Shell.run(o, ["--version"], timeout: 6)
            let text = (res.out + "\n" + res.err)
            let line = text.split(separator: "\n").first(where: { $0.lowercased().contains("openvpn") }).map(String.init) ?? "Installed"
            openVPNVersion = line.trimmingCharacters(in: .whitespacesAndNewlines)
        } else { openVPNVersion = "Not found" }
        amneziaVersion = amneziaWGPath == nil ? "Not found" : "awg-quick ready"

        var parts: [String] = []
        parts.append("Xray \(xrayVersion == "Not installed" || xrayVersion == "Error" ? "missing" : xrayVersion)")
        parts.append("sing-box \(singBoxVersion == "Not installed" || singBoxVersion == "Error" ? "missing" : singBoxVersion)")
        engineVersion = parts.joined(separator: " · ")
    }

    // MARK: - Engine installation

    private func httpDownload(_ url: URL) async throws -> Data {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 240
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: cfg)
        let (blob, resp) = try await session.data(from: url)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "PingPulse", code: 1, userInfo: [NSLocalizedDescriptionKey: "HTTP error while downloading"])
        }
        return blob
    }

    private func findFile(named name: String, in dir: URL) -> URL? {
        guard let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in en {
            if url.lastPathComponent == name && !url.hasDirectoryPath { return url }
        }
        return nil
    }

    private func installBinary(from source: URL, name: String) async -> String? {
        let binDir = V2RayService.appSupportDir.appendingPathComponent("bin", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
            let dest = binDir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.removeItem(at: dest) }
            try FileManager.default.copyItem(at: source, to: dest)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            _ = await Shell.run("/usr/bin/codesign", ["--force", "--sign", "-", dest.path], timeout: 30)
            return dest.path
        } catch {
            return nil
        }
    }

    private func installXray() async -> Bool {
        let repo = "https://api.github.com/repos/XTLS/Xray-core/releases/latest"
        guard let info = await HTTPProbe.getJSON(repo, timeout: 12),
              let obj = try? JSONSerialization.jsonObject(with: info) as? [String: Any],
              let assets = obj["assets"] as? [[String: Any]] else {
            installMessage = "Could not reach GitHub for Xray-core."
            return false
        }
        #if arch(arm64)
        let wanted = "macos-arm64"
        #else
        let wanted = "macos-64"
        #endif
        guard let asset = assets.first(where: { (($0["name"] as? String) ?? "").lowercased().contains(wanted) }),
              let urlStr = asset["browser_download_url"] as? String, let url = URL(string: urlStr) else {
            installMessage = "No Xray-core file found for this Mac."
            return false
        }
        let sizeMB = Double((asset["size"] as? Int) ?? 0) / 1_048_576.0
        installMessage = String(format: "Downloading Xray-core (%.1f MB)…", sizeMB)
        do {
            let blob = try await httpDownload(url)
            let zipURL = V2RayService.appSupportDir.appendingPathComponent("xray-download.zip")
            let tmpDir = V2RayService.appSupportDir.appendingPathComponent("xray-extract-\(UUID().uuidString)")
            try blob.write(to: zipURL)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer {
                try? FileManager.default.removeItem(at: zipURL)
                try? FileManager.default.removeItem(at: tmpDir)
            }
            let unzip = await Shell.run("/usr/bin/ditto", ["-x", "-k", zipURL.path, tmpDir.path], timeout: 60)
            guard unzip.ok, let extracted = findFile(named: "xray", in: tmpDir) else {
                installMessage = "Could not extract Xray-core."
                return false
            }
            let ok = await installBinary(from: extracted, name: "xray") != nil
            if !ok { installMessage = "Could not install Xray-core." }
            return ok
        } catch {
            installMessage = "Xray-core download failed: \(error.localizedDescription)"
            return false
        }
    }

    private func installSingBox() async -> Bool {
        let repo = "https://api.github.com/repos/SagerNet/sing-box/releases/latest"
        guard let info = await HTTPProbe.getJSON(repo, timeout: 12),
              let obj = try? JSONSerialization.jsonObject(with: info) as? [String: Any],
              let assets = obj["assets"] as? [[String: Any]] else {
            installMessage = "Could not reach GitHub for sing-box."
            return false
        }
        #if arch(arm64)
        let wanted = "darwin-arm64"
        #else
        let wanted = "darwin-amd64"
        #endif
        guard let asset = assets.first(where: {
            let n = (($0["name"] as? String) ?? "").lowercased()
            return n.contains(wanted) && n.hasSuffix(".tar.gz") && !n.contains("legacy")
        }),
              let urlStr = asset["browser_download_url"] as? String, let url = URL(string: urlStr) else {
            installMessage = "No sing-box file found for this Mac."
            return false
        }
        let sizeMB = Double((asset["size"] as? Int) ?? 0) / 1_048_576.0
        installMessage = String(format: "Downloading sing-box (%.1f MB)…", sizeMB)
        do {
            let blob = try await httpDownload(url)
            let tarURL = V2RayService.appSupportDir.appendingPathComponent("singbox-download.tar.gz")
            let tmpDir = V2RayService.appSupportDir.appendingPathComponent("singbox-extract-\(UUID().uuidString)")
            try blob.write(to: tarURL)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer {
                try? FileManager.default.removeItem(at: tarURL)
                try? FileManager.default.removeItem(at: tmpDir)
            }
            let untar = await Shell.run("/usr/bin/tar", ["-xzf", tarURL.path, "-C", tmpDir.path], timeout: 60)
            guard untar.ok, let extracted = findFile(named: "sing-box", in: tmpDir) else {
                installMessage = "Could not extract sing-box."
                return false
            }
            let ok = await installBinary(from: extracted, name: "sing-box") != nil
            if !ok { installMessage = "Could not install sing-box." }
            return ok
        } catch {
            installMessage = "sing-box download failed: \(error.localizedDescription)"
            return false
        }
    }

    /// Installs or updates both proxy engines (Xray-core and sing-box) from official GitHub releases.
    func installEngine() async {
        guard !isInstallingEngine else { return }
        isInstallingEngine = true
        defer { isInstallingEngine = false }
        installMessage = "Checking the latest engine releases…"
        let okX = await installXray()
        let okS = await installSingBox()
        await refreshEngines()
        if okX || okS {
            installMessage = "Engines ready: \(engineVersion)"
        } else if installMessage.isEmpty {
            installMessage = "Engine installation failed."
        }
        statusMessage = installMessage
    }

    /// Installs OpenVPN through Homebrew (if Homebrew is present) and finds the binary.
    func installOpenVPNEngine() async {
        guard !isInstallingEngine else { return }
        isInstallingEngine = true
        defer { isInstallingEngine = false }
        guard let brew = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            installMessage = "Homebrew is not installed. Install OpenVPN from openvpn.net or Homebrew, then set its path in Settings."
            return
        }
        installMessage = "Installing OpenVPN with Homebrew. This can take 1–3 minutes…"
        let res = await Shell.run(brew, ["install", "openvpn"], timeout: 420)
        await refreshEngines()
        if openVPNPath != nil {
            installMessage = "OpenVPN installed: \(openVPNVersion)"
        } else {
            let tail = (res.err + res.out).split(separator: "\n").suffix(2).joined(separator: " ")
            installMessage = "OpenVPN install failed: \(tail)"
        }
        statusMessage = installMessage
    }

    // MARK: - Profiles

    var selectedProfile: V2RayProfile? {
        if let id = connectedProfileID, let p = profiles.first(where: { $0.id == id }) { return p }
        if let id = selectedProfileID, let p = profiles.first(where: { $0.id == id }) { return p }
        return profiles.first
    }

    var connectedProfile: V2RayProfile? {
        guard let id = connectedProfileID else { return nil }
        return profiles.first(where: { $0.id == id })
    }

    func select(_ profile: V2RayProfile) {
        selectedProfileID = profile.id
    }

    func addProfilesFromInput() {
        let raw = linkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            statusMessage = "Paste a share link or a .conf / .ovpn config first."
            return
        }
        var parsed = V2RayLinkParser.parseMany(raw)
        guard !parsed.isEmpty else {
            statusMessage = "No valid config found. Supported: \(V2RayLinkParser.supportedText)."
            return
        }
        let customName = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !customName.isEmpty {
            if parsed.count == 1 {
                parsed[0].name = customName
            } else {
                for i in parsed.indices { parsed[i].name = "\(customName) \(i + 1)" }
            }
        }
        addProfiles(parsed)
        linkInput = ""
        nameInput = ""
    }

    func addProfilesFromText(_ raw: String, fallbackName: String? = nil) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            statusMessage = "The file is empty."
            return
        }
        var parsed = V2RayLinkParser.parseMany(trimmed)
        guard !parsed.isEmpty else {
            statusMessage = "Unsupported file. Use a share-link list or .conf / .ovpn config."
            return
        }
        if parsed.count == 1, let fallbackName, !fallbackName.isEmpty, parsed[0].name.isEmpty || parsed[0].name.hasPrefix(parsed[0].proto.rawValue) {
            parsed[0].name = fallbackName
        }
        addProfiles(parsed)
    }

    func importFile(url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let stem = url.deletingPathExtension().lastPathComponent
            addProfilesFromText(text, fallbackName: stem)
        } catch {
            statusMessage = "Could not read the file: \(error.localizedDescription)"
        }
    }

    private func addProfiles(_ newProfiles: [V2RayProfile]) {
        var added = 0
        var updated = 0
        for p in newProfiles {
            if let idx = profiles.firstIndex(where: { $0.address == p.address && $0.port == p.port && $0.uuid == p.uuid && $0.password == p.password && $0.proto == p.proto }) {
                var merged = p
                merged.id = profiles[idx].id
                profiles[idx] = merged
                updated += 1
            } else {
                profiles.append(p)
                added += 1
            }
        }
        if selectedProfileID == nil || !profiles.contains(where: { $0.id == selectedProfileID }) {
            selectedProfileID = newProfiles.first?.id
        }
        let kinds = Set(newProfiles.map { $0.proto.rawValue }).sorted().joined(separator: ", ")
        statusMessage = "Added \(added) profile(s)" + (updated > 0 ? ", updated \(updated)" : "") + (kinds.isEmpty ? "." : " · \(kinds).")
    }

    func removeProfile(_ profile: V2RayProfile) {
        if connectedProfileID == profile.id {
            Task { await disconnect() }
        }
        profiles.removeAll { $0.id == profile.id }
        testResults[profile.id] = nil
        pingResults[profile.id] = nil
        if selectedProfileID == profile.id { selectedProfileID = profiles.first?.id }
    }

    func updateProfile(_ profile: V2RayProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[idx] = profile
    }

    func importSubscription() async {
        let raw = subscriptionURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            statusMessage = "Enter a subscription URL first."
            return
        }
        var urlStr = raw
        if !urlStr.contains("://") { urlStr = "https://" + urlStr }
        guard let url = URL(string: urlStr) else {
            statusMessage = "Invalid subscription URL."
            return
        }
        isWorking = true
        defer { isWorking = false }
        statusMessage = "Fetching subscription…"
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("v2rayN/6.0", forHTTPHeaderField: "User-Agent")
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 25
        let session = URLSession(configuration: cfg)
        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<400).contains(http.statusCode) else {
                statusMessage = "Subscription server returned an error."
                return
            }
            let text = String(decoding: data, as: UTF8.self)
            let parsed = V2RayLinkParser.parseMany(text)
            guard !parsed.isEmpty else {
                statusMessage = "No supported links in this subscription. Supported: \(V2RayLinkParser.supportedText)."
                return
            }
            addProfiles(parsed)
            statusMessage = "Imported \(parsed.count) profile(s) from subscription."
        } catch {
            statusMessage = "Subscription download failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Endpoint test (fast TCP / TLS reachability)

    func testProfile(_ profile: V2RayProfile) {
        guard !testingIDs.contains(profile.id) else { return }
        testingIDs.insert(profile.id)
        Task {
            let r = await Self.runProfileTest(profile)
            testResults[profile.id] = r
            testingIDs.remove(profile.id)
        }
    }

    nonisolated static func runProfileTest(_ p: V2RayProfile) async -> V2RayTestResult {
        var result = V2RayTestResult()
        let ips = await offload { NetProbe.resolveIPv4(p.address) }
        guard let ip = ips.first else {
            result.detail = "DNS resolution failed for \(p.address)."
            return result
        }
        switch p.proto {
        case .openvpn:
            if p.network != "tcp" {
                let ms = await PingEngine.pingOnce(host: p.address, timeoutMs: 900)
                result.tcpOk = ms != nil
                result.tcpMs = ms
                result.detail = ms != nil ? "UDP endpoint answered ICMP in \(latencyLabel(ms)). Press Ping for a full test." : "Endpoint did not answer ICMP. UDP may still work; press Ping."
                return result
            }
        case .amneziawg:
            let ms = await PingEngine.pingOnce(host: p.address, timeoutMs: 900)
            result.tcpOk = ms != nil
            result.tcpMs = ms
            result.detail = ms != nil ? "Endpoint answered ICMP in \(latencyLabel(ms)). Press Ping for the config test." : "Endpoint did not answer ICMP. AmneziaWG is UDP; press Ping."
            return result
        case .wireguard:
            let wg = await offload { WireGuardProbe.handshake(ip: ip, port: UInt16(clamping: p.port), serverPubBase64: p.peerPublicKey, timeout: 2.0) }
            result.tcpOk = wg.ok
            result.tcpMs = wg.ms
            result.detail = wg.ok ? "WireGuard handshake OK in \(latencyLabel(wg.ms)). The server is reachable and the key is valid." : "WireGuard handshake failed: \(wg.detail)."
            return result
        default:
            break
        }
        let port = UInt16(clamping: p.port)
        let tcp = await offload { NetProbe.tcpConnect(ip: ip, port: port, timeout: 3.0) }
        result.tcpOk = tcp.ok
        result.tcpMs = tcp.ms
        if !tcp.ok {
            result.detail = "TCP \(p.address):\(p.port) failed: \(tcp.detail)."
            return result
        }
        if p.security.lowercased() != "none" {
            let sni = p.sni.isEmpty ? (p.host.isEmpty ? p.address : p.host) : p.sni
            let tls = await tlsHandshake(ip: ip, port: port, sni: sni, timeout: 3.0)
            result.tlsOk = tls.ok
            result.tlsMs = tls.ms
            result.detail = tls.ok ? "TCP + TLS OK (SNI: \(sni))." : "TCP open, TLS failed: \(tls.detail)"
        } else {
            result.detail = "TCP connect OK."
        }
        return result
    }

    nonisolated static func tlsHandshake(ip: String, port: UInt16, sni: String, timeout: TimeInterval = 3.0) async -> (ok: Bool, ms: Double, detail: String) {
        await withCheckedContinuation { (cont: CheckedContinuation<(ok: Bool, ms: Double, detail: String), Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let tls = NWProtocolTLS.Options()
                let sec = tls.securityProtocolOptions
                sec_protocol_options_set_tls_server_name(sec, sni)
                sec_protocol_options_set_verify_block(sec, { _, _, complete in complete(true) }, DispatchQueue.global())
                let params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
                params.prohibitedInterfaceTypes = [.loopback]
                guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                    cont.resume(returning: (false, 0, "bad port"))
                    return
                }
                let conn = NWConnection(to: NWEndpoint.hostPort(host: NWEndpoint.Host(ip), port: nwPort), using: params)
                let lock = NSLock()
                var finished = false
                let start = DispatchTime.now().uptimeNanoseconds
                func finish(_ ok: Bool, _ detail: String) {
                    lock.lock()
                    if finished { lock.unlock(); return }
                    finished = true
                    lock.unlock()
                    conn.cancel()
                    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
                    cont.resume(returning: (ok, ms, detail))
                }
                conn.stateUpdateHandler = { st in
                    switch st {
                    case .ready: finish(true, "TLS handshake OK")
                    case .failed(let e): finish(false, e.localizedDescription)
                    case .waiting(let e): finish(false, e.localizedDescription)
                    default: break
                    }
                }
                conn.start(queue: DispatchQueue.global(qos: .userInitiated))
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(false, "timeout") }
            }
        }
    }

    // MARK: - Real config ping (URL test through the actual engine)

    nonisolated static func freePort() -> Int? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let rc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard rc == 0 else { return nil }
        var out = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let rc2 = withUnsafeMutablePointer(to: &out) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
        }
        guard rc2 == 0 else { return nil }
        return Int(UInt16(bigEndian: out.sin_port))
    }

    func pingProfile(_ profile: V2RayProfile) {
        guard !pingingIDs.contains(profile.id) else { return }
        pingingIDs.insert(profile.id)
        Task {
            let r = await Self.runConfigPing(profile)
            pingResults[profile.id] = r
            pingingIDs.remove(profile.id)
        }
    }

    /// Pings every saved config at the same time (3 engines run in parallel).
    func pingAllProfiles() async {
        guard !isPingingAll else { return }
        let list = profiles
        guard !list.isEmpty else {
            statusMessage = "No profiles to ping. Add a server first."
            return
        }
        isPingingAll = true
        defer { isPingingAll = false }
        pingAllProgress = 0
        statusMessage = "Pinging \(list.count) configs with the real engine. This tests each server end to end…"
        let gate = AsyncGate(4)
        var done = 0
        await withTaskGroup(of: (UUID, ConfigPingResult).self) { group in
            for p in list {
                group.addTask {
                    await gate.acquire()
                    let r = await V2RayService.runConfigPing(p)
                    await gate.release()
                    return (p.id, r)
                }
            }
            for await (id, r) in group {
                pingResults[id] = r
                done += 1
                pingAllProgress = Double(done) / Double(max(list.count, 1))
            }
        }
        let working = list.compactMap { p -> (V2RayProfile, ConfigPingResult)? in
            guard let r = pingResults[p.id], r.ok else { return nil }
            return (p, r)
        }.sorted { ($0.1.ms ?? 9999) < ($1.1.ms ?? 9999) }
        if let best = working.first {
            if SettingsStore.shared.v2rayAutoSelectFastest {
                selectedProfileID = best.0.id
            }
            var msg = "Ping done: \(working.count)/\(list.count) work. Fastest: \(best.0.name) · \(latencyLabel(best.1.ms)) (\(best.1.method))."
            if SettingsStore.shared.v2rayAutoSelectFastest { msg += " Selected automatically." }
            statusMessage = msg
        } else {
            statusMessage = "Ping done: 0/\(list.count) configs answered. Check the servers or your network."
        }
    }

    nonisolated static func runConfigPing(_ p: V2RayProfile) async -> ConfigPingResult {
        switch p.engine {
        case .xray, .singbox:
            return await urlTest(p)
        case .openvpn:
            let ips = await offload { NetProbe.resolveIPv4(p.address) }
            guard let ip = ips.first else { return ConfigPingResult(ok: false, ms: nil, method: "TCP endpoint", error: "DNS resolution failed for \(p.address).") }
            if p.network == "tcp" {
                let tcp = await offload { NetProbe.tcpConnect(ip: ip, port: UInt16(clamping: p.port), timeout: 3.0) }
                return tcp.ok
                    ? ConfigPingResult(ok: true, ms: tcp.ms, method: "TCP endpoint", error: "")
                    : ConfigPingResult(ok: false, ms: nil, method: "TCP endpoint", error: "TCP \(p.address):\(p.port) failed: \(tcp.detail).")
            }
            let ms = await PingEngine.pingOnce(host: p.address, timeoutMs: 1000)
            return ms != nil
                ? ConfigPingResult(ok: true, ms: ms, method: "ICMP endpoint", error: "")
                : ConfigPingResult(ok: false, ms: nil, method: "ICMP endpoint", error: "UDP endpoint did not answer ICMP. OpenVPN UDP may still work.")
        case .amneziawg:
            let ms = await PingEngine.pingOnce(host: p.address, timeoutMs: 1000)
            return ms != nil
                ? ConfigPingResult(ok: true, ms: ms, method: "ICMP endpoint", error: "")
                : ConfigPingResult(ok: false, ms: nil, method: "ICMP endpoint", error: "Endpoint did not answer ICMP. AmneziaWG needs its engine to test fully.")
        }
    }

    /// Direct TCP connect time to the server endpoint. Other ping tools show this number,
    /// so it is measured alongside the end-to-end URL test to make the difference clear.
    nonisolated private static func endpointConnectMs(_ p: V2RayProfile) async -> Double? {
        let ips = await offload { NetProbe.resolveIPv4(p.address) }
        guard let ip = ips.first, let port = UInt16(exactly: p.port) else { return nil }
        let r = await offload { NetProbe.tcpConnect(ip: ip, port: port, timeout: 2.0) }
        return r.ok ? r.ms : nil
    }

    nonisolated private static func urlTest(_ p: V2RayProfile) async -> ConfigPingResult {
        let engine = p.engine
        let environment = await MainActor.run { () -> (String?, Bool) in
            let exe = engine == .xray ? locateEngine(named: "xray") : locateEngine(named: "sing-box")
            return (exe, SettingsStore.shared.v2rayBypassPrivate)
        }
        let tcpBaseline = await endpointConnectMs(p)
        guard let exe = environment.0 else {
            return ConfigPingResult(ok: false, ms: nil, method: "URL test", error: "\(engine.label) engine is not installed.", endpointMs: tcpBaseline)
        }
        guard let socks = freePort(), let http = freePort() else {
            return ConfigPingResult(ok: false, ms: nil, method: "URL test", error: "No free local port.")
        }
        let cfgObj = engine == .xray
            ? V2RayConfigBuilder.makeConfig(profile: p, socksPort: socks, httpPort: http, bypassPrivate: environment.1)
            : SingBoxConfigBuilder.makeConfig(profile: p, socksPort: socks, httpPort: http, bypassPrivate: environment.1)
        guard let data = try? JSONSerialization.data(withJSONObject: cfgObj, options: [.prettyPrinted, .sortedKeys]) else {
            return ConfigPingResult(ok: false, ms: nil, method: "URL test", error: "Could not build the config.")
        }
        let dir = appSupportDir.appendingPathComponent("ping", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cfgURL = dir.appendingPathComponent("ping-\(p.id.uuidString.prefix(8))-\(Int.random(in: 1000...9999)).json")
        do { try data.write(to: cfgURL, options: .atomic) } catch {
            return ConfigPingResult(ok: false, ms: nil, method: "URL test", error: "Could not write the config file.")
        }
        defer { try? FileManager.default.removeItem(at: cfgURL) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: exe)
        proc.arguments = ["run", "-c", cfgURL.path]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        let logBox = PingLogBox()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let d = handle.availableData
            if !d.isEmpty, let s = String(data: d, encoding: .utf8) { logBox.append(s) }
        }
        do { try proc.run() } catch {
            return ConfigPingResult(ok: false, ms: nil, method: "URL test", error: "Could not start \(engine.label): \(error.localizedDescription)")
        }
        defer {
            pipe.fileHandleForReading.readabilityHandler = nil
            if proc.isRunning { proc.terminate() }
        }

        let httpU = UInt16(http)
        var ready = false
        for _ in 0..<35 {
            if !proc.isRunning { break }
            let tcp = await offload { NetProbe.tcpConnect(ip: "127.0.0.1", port: httpU, timeout: 0.3) }
            if tcp.ok { ready = true; break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if !ready {
            let raw = logBox.text
            let msg = cleanXrayError(raw.isEmpty ? "The engine stopped before the local proxy opened." : raw)
            return ConfigPingResult(ok: false, ms: nil, method: "URL test", error: msg)
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 8
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.waitsForConnectivity = false
        cfg.connectionProxyDictionary = [
            "HTTPEnable": 1,
            "HTTPProxy": "127.0.0.1",
            "HTTPPort": http,
            "HTTPSEnable": 1,
            "HTTPSProxy": "127.0.0.1",
            "HTTPSPort": http,
            "ExcludeSimpleHostnames": 1
        ]
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }
        let url = URL(string: "https://cp.cloudflare.com/generate_204")!
        var samples: [Double] = []
        var lastError = ""
        func requestOnce() async -> Double? {
            let t0 = DispatchTime.now().uptimeNanoseconds
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
            req.httpMethod = "GET"
            do {
                let (_, resp) = try await session.data(for: req)
                let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
                if let httpResp = resp as? HTTPURLResponse, (200..<400).contains(httpResp.statusCode) {
                    return ms
                }
                lastError = "The server answered with HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)."
            } catch {
                lastError = shortError(error)
            }
            return nil
        }
        // Warm-up request opens the tunnel path and is not counted.
        // It also catches dead configs fast.
        if await requestOnce() == nil {
            if proc.isRunning { _ = await requestOnce() }
        } else {
            // Three measured requests; the fastest is reported (the same idea as ping -c 3 taking the best RTT).
            for _ in 0..<3 {
                if !proc.isRunning { break }
                try? await Task.sleep(nanoseconds: 80_000_000)
                if let ms = await requestOnce() { samples.append(ms) } else { break }
            }
        }
        if let best = samples.min() {
            // Round to one decimal; these are real end-to-end request times through the tunnel.
            let rounded = disRound(best, 1)
            return ConfigPingResult(ok: true, ms: rounded, method: "URL test", error: "", endpointMs: tcpBaseline, samples: samples.map { disRound($0, 1) })
        }
        let raw = logBox.text
        let engineNote = cleanXrayError(raw)
        if lastError.isEmpty {
            return ConfigPingResult(ok: false, ms: nil, method: "URL test", error: engineNote, endpointMs: tcpBaseline)
        }
        return ConfigPingResult(ok: false, ms: nil, method: "URL test", error: "\(lastError) (\(engineNote))", endpointMs: tcpBaseline)
    }

    nonisolated static func shortError(_ error: Error) -> String {
        let ns = error as NSError
        switch ns.code {
        case NSURLErrorTimedOut: return "Timed out while waiting for the test page."
        case NSURLErrorCannotConnectToHost: return "The local proxy refused the test request."
        case NSURLErrorNetworkConnectionLost: return "The tunnel closed the connection."
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted: return "TLS to the test page failed."
        case 310: return "The tunnel could not reach the test page."
        default:
            if ns.localizedDescription.contains("CFNetwork error") { return "The tunnel could not reach the test page." }
            return ns.localizedDescription
        }
    }

    // MARK: - Logs

    func appendLogs(_ lines: [String]) {
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            logs.append(t)
        }
        if logs.count > 160 { logs.removeFirst(logs.count - 160) }
    }

    // MARK: - Connection lifecycle

    private func stopProcess() {
        logPipe?.fileHandleForReading.readabilityHandler = nil
        if let p = process {
            if p.isRunning { p.terminate() }
            process = nil
        }
        logPipe = nil
    }

    private func stopOpenVPN() async {
        guard let pidFile = openVPNPidFile else { return }
        _ = await Shell.runAdmin("if [ -f \"\(pidFile.path)\" ]; then kill $(cat \"\(pidFile.path)\") 2>/dev/null; rm -f \"\(pidFile.path)\"; fi", timeout: 30)
        openVPNPidFile = nil
    }

    private func stopAmnezia() async {
        guard let awg = amneziaWGPath, let conf = amneziaConfURL else { return }
        _ = await Shell.runAdmin("PATH=/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/local/sbin:$PATH \"\(awg)\" down \"\(conf.path)\"", timeout: 30)
        amneziaConfURL = nil
    }

    private func stopActiveSession() async {
        stopProcess()
        await stopOpenVPN()
        await stopAmnezia()
    }

    func connect(_ profile: V2RayProfile) async {
        guard state != .connecting else { return }
        await stopActiveSession()
        selectedProfileID = profile.id
        connectedProfileID = nil
        exitInfo = nil
        connectError = ""
        logs = []
        state = .connecting
        switch profile.engine {
        case .xray, .singbox:
            await connectProxyEngine(profile)
        case .openvpn:
            await connectOpenVPN(profile)
        case .amneziawg:
            await connectAmnezia(profile)
        }
    }

    private func connectProxyEngine(_ profile: V2RayProfile) async {
        let engine = profile.engine
        if (engine == .xray && xrayPath == nil) || (engine == .singbox && singBoxPath == nil) {
            refreshEnginesSync()
        }
        if (engine == .xray && xrayPath == nil) || (engine == .singbox && singBoxPath == nil) {
            installMessage = "Downloading the \(engine.label) engine (first run)…"
            await installEngine()
        }
        let exe = engine == .xray ? xrayPath : singBoxPath
        guard let exe else {
            state = .failed
            connectError = "\(engine.label) engine is not installed. Press Download / Update Engines."
            return
        }
        let sPort = socksPort
        let hPort = httpPort
        guard sPort >= 1024, hPort >= 1024, sPort <= 65535, hPort <= 65535 else {
            state = .failed
            connectError = "Local proxy ports must be between 1024 and 65535. Change them in Settings."
            return
        }
        guard sPort != hPort else {
            state = .failed
            connectError = "Local SOCKS and HTTP ports must be different. Change them in Settings."
            return
        }
        statusMessage = "Starting \(engine.label) with \(profile.proto.rawValue) → \(profile.endpointText)…"
        let bypass = SettingsStore.shared.v2rayBypassPrivate
        let config = engine == .xray
            ? V2RayConfigBuilder.makeConfig(profile: profile, socksPort: sPort, httpPort: hPort, bypassPrivate: bypass)
            : SingBoxConfigBuilder.makeConfig(profile: profile, socksPort: sPort, httpPort: hPort, bypassPrivate: bypass)
        let cfgURL = V2RayService.appSupportDir.appendingPathComponent("config.json")
        do {
            let data = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: cfgURL, options: .atomic)
        } catch {
            state = .failed
            connectError = "Could not write config: \(error.localizedDescription)"
            return
        }

        // Validate with the engine before starting it, for clear error messages.
        let checkArgs = engine == .xray ? ["run", "-test", "-c", cfgURL.path] : ["check", "-c", cfgURL.path]
        let test = await Shell.run(exe, checkArgs, timeout: 8)
        let testOut = (test.out + "\n" + test.err).trimmingCharacters(in: .whitespacesAndNewlines)
        if !test.ok {
            appendLogs(testOut.components(separatedBy: .newlines))
            state = .failed
            connectError = V2RayService.cleanXrayError(testOut)
            return
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["run", "-c", cfgURL.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let d = handle.availableData
            guard !d.isEmpty, let s = String(data: d, encoding: .utf8) else { return }
            let lines = s.components(separatedBy: .newlines)
            Task { @MainActor in self?.appendLogs(lines) }
        }
        do {
            try p.run()
        } catch {
            state = .failed
            connectError = "Could not launch \(engine.label): \(error.localizedDescription)"
            return
        }
        process = p
        logPipe = pipe

        var ready = false
        let localPort = UInt16(hPort)
        for _ in 0..<40 {
            if !p.isRunning { break }
            let tcp = await offload { NetProbe.tcpConnect(ip: "127.0.0.1", port: localPort, timeout: 0.35) }
            if tcp.ok { ready = true; break }
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        let stillRunning = p.isRunning
        if !ready || !stillRunning {
            let tail = logs.suffix(3).joined(separator: " ")
            stopProcess()
            state = .failed
            connectError = tail.isEmpty ? "\(engine.label) did not open the local proxy port." : V2RayService.cleanXrayError(tail)
            return
        }
        state = .connected
        connectedProfileID = profile.id
        statusMessage = "Connected. Local SOCKS5 127.0.0.1:\(sPort) and HTTP 127.0.0.1:\(hPort) are ready."
        if setSystemProxyOnConnect {
            _ = await applySystemProxy(enable: true)
        }
        if SettingsStore.shared.v2rayAutoTest {
            await testThroughProxy()
        }
    }

    /// Synchronous engine lookup (no version commands) used right before connecting.
    private func refreshEnginesSync() {
        xrayPath = V2RayService.locateEngine(named: "xray")
        singBoxPath = V2RayService.locateEngine(named: "sing-box")
        openVPNPath = V2RayService.locateOpenVPN()
        amneziaWGPath = V2RayService.locateAmnezia()
    }

    private func connectOpenVPN(_ profile: V2RayProfile) async {
        refreshEnginesSync()
        guard let bin = openVPNPath else {
            state = .failed
            connectError = "OpenVPN engine not found. Press “Install OpenVPN” on this screen (it uses Homebrew), or set the OpenVPN binary path in Settings."
            return
        }
        guard !profile.rawConfig.isEmpty else {
            state = .failed
            connectError = "This OpenVPN profile has no .ovpn config text. Delete it and import the .ovpn file again."
            return
        }
        let dir = V2RayService.appSupportDir.appendingPathComponent("openvpn", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tag = String(profile.id.uuidString.prefix(8))
        let cfg = dir.appendingPathComponent("profile-\(tag).ovpn")
        let log = dir.appendingPathComponent("openvpn-\(tag).log")
        let pidFile = dir.appendingPathComponent("openvpn-\(tag).pid")
        do {
            try profile.rawConfig.write(to: cfg, atomically: true, encoding: .utf8)
        } catch {
            state = .failed
            connectError = "Could not write the OpenVPN config file."
            return
        }
        var extra = ""
        if !profile.username.isEmpty {
            let cred = dir.appendingPathComponent("creds-\(tag).txt")
            try? "\(profile.username)\n\(profile.password)\n".write(to: cred, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cred.path)
            extra += " --auth-user-pass \"\(cred.path)\""
        }
        try? FileManager.default.removeItem(at: pidFile)
        try? FileManager.default.removeItem(at: log)
        statusMessage = "Starting OpenVPN to \(profile.endpointText). Enter your admin password if asked…"
        let cmd = "\"\(bin)\" --cd \"\(dir.path)\" --config \"\(cfg.path)\" --daemon pp-openvpn --writepid \"\(pidFile.path)\" --log \"\(log.path)\" --verb 3\(extra)"
        let res = await Shell.runAdmin(cmd, timeout: 60)
        if !res.ok {
            let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
            state = .failed
            connectError = "OpenVPN could not start: \(msg.isEmpty ? "authorization cancelled" : msg). If the profile needs a username and password, edit the profile first."
            return
        }
        openVPNPidFile = pidFile
        var up = false
        var failedText = ""
        for _ in 0..<60 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            if text.contains("Initialization Sequence Completed") { up = true; break }
            if text.contains("Exiting due to fatal error") || text.contains("Options error") || text.contains("AUTH_FAILED") {
                failedText = text
                break
            }
        }
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? failedText
        appendLogs(text.components(separatedBy: .newlines).suffix(30).map { $0 })
        if up {
            state = .connected
            connectedProfileID = profile.id
            statusMessage = "OpenVPN connected. All system traffic now routes through the tunnel."
            if SettingsStore.shared.v2rayAutoTest { await testThroughProxy() }
        } else {
            let msg = V2RayService.cleanXrayError(text)
            await stopOpenVPN()
            state = .failed
            connectError = "OpenVPN did not connect: \(msg)"
        }
    }

    private func connectAmnezia(_ profile: V2RayProfile) async {
        refreshEnginesSync()
        guard let awg = amneziaWGPath else {
            state = .failed
            connectError = "AmneziaWG engine (awg-quick) not found on this Mac. Install AmneziaWG (awg-quick + amneziawg-go), or set the awg-quick path in Settings. You can still import AmneziaWG configs and ping their endpoints."
            return
        }
        var conf = profile.rawConfig
        if !conf.contains("[Interface]") {
            var lines = ["[Interface]", "PrivateKey = \(profile.privateKey)", "Address = \(profile.localAddresses.isEmpty ? "10.0.0.2/32" : profile.localAddresses.joined(separator: ", "))", "MTU = \(profile.mtu)", "", "[Peer]", "PublicKey = \(profile.peerPublicKey)"]
            if !profile.presharedKey.isEmpty { lines.append("PresharedKey = \(profile.presharedKey)") }
            lines.append("Endpoint = \(profile.address):\(profile.port)")
            lines.append("AllowedIPs = 0.0.0.0/0, ::/0")
            conf = lines.joined(separator: "\n") + "\n"
        }
        let dir = V2RayService.appSupportDir.appendingPathComponent("amnezia", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let confURL = dir.appendingPathComponent("awg-pp-\(profile.id.uuidString.prefix(8)).conf")
        do {
            try conf.write(to: confURL, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: confURL.path)
        } catch {
            state = .failed
            connectError = "Could not write the AmneziaWG config file."
            return
        }
        statusMessage = "Starting AmneziaWG tunnel to \(profile.endpointText). Enter your admin password if asked…"
        let cmd = "PATH=/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/local/sbin:$PATH \"\(awg)\" up \"\(confURL.path)\""
        let res = await Shell.runAdmin(cmd, timeout: 60)
        if res.ok {
            amneziaConfURL = confURL
            state = .connected
            connectedProfileID = profile.id
            statusMessage = "AmneziaWG connected. All system traffic now routes through the tunnel."
            if SettingsStore.shared.v2rayAutoTest { await testThroughProxy() }
        } else {
            let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
            appendLogs(msg.components(separatedBy: .newlines))
            state = .failed
            connectError = "AmneziaWG could not start: \(msg.isEmpty ? "authorization cancelled" : V2RayService.cleanXrayError(msg))"
        }
    }

    func disconnect() async {
        await stopActiveSession()
        connectedProfileID = nil
        state = .disconnected
        exitInfo = nil
        connectError = ""
        isTestingProxy = false
        if systemProxyEnabled {
            _ = await applySystemProxy(enable: false)
        }
        statusMessage = "Disconnected. Local proxy and tunnels stopped."
    }

    nonisolated static func cleanXrayError(_ raw: String) -> String {
        let lines = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let useful = lines.filter { !$0.lowercased().contains("deprecated") }
        let interesting = useful.filter { l in
            let lower = l.lowercased()
            if lower.contains("[warning]") { return false }
            return lower.contains("failed") || lower.contains("error") || lower.contains("invalid") || lower.contains("unknown") || lower.contains("missing") || lower.contains("dial") || lower.contains("fatal") || lower.contains("rejected") || lower.contains("timeout")
        }
        if let first = interesting.last ?? useful.last { return first }
        return "The engine could not start with this config."
    }

    func checkProcessAlive() {
        guard state == .connected, let p = connectedProfile, p.engine.isLocalProxy else { return }
        if let proc = process, !proc.isRunning {
            state = .failed
            connectError = logs.suffix(2).joined(separator: " ")
            connectedProfileID = nil
        }
    }

    // MARK: - Exit test

    func testThroughProxy() async {
        guard state == .connected else { return }
        isTestingProxy = true
        defer { isTestingProxy = false }
        let systemTunnel = connectedProfile?.usesSystemTunnel ?? false
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 9
        cfg.timeoutIntervalForResource = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.waitsForConnectivity = false
        if !systemTunnel {
            let hPort = httpPort
            cfg.connectionProxyDictionary = [
                "HTTPEnable": 1,
                "HTTPProxy": "127.0.0.1",
                "HTTPPort": hPort,
                "HTTPSEnable": 1,
                "HTTPSProxy": "127.0.0.1",
                "HTTPSPort": hPort,
                "ExcludeSimpleHostnames": 1
            ]
        }
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }
        let url = URL(string: "https://ipinfo.io/json")!
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 9)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let start = DispatchTime.now().uptimeNanoseconds
        do {
            let (data, resp) = try await session.data(for: req)
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                exitInfo = ProxyExitInfo(ip: "—", isp: "", country: "", city: "", latencyMs: ms, ok: false, error: "The tunnel answered with an error.")
                return
            }
            let ip = obj["ip"] as? String ?? "—"
            let org = obj["org"] as? String ?? ""
            exitInfo = ProxyExitInfo(ip: ip, isp: org, country: obj["country"] as? String ?? "", city: obj["city"] as? String ?? "", latencyMs: ms, ok: true)
            statusMessage = "Tunnel works. Exit IP: \(ip) \(org.isEmpty ? "" : "· \(org)")"
        } catch {
            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
            let msg = error.localizedDescription
            exitInfo = ProxyExitInfo(ip: "—", isp: "", country: "", city: "", latencyMs: ms, ok: false, error: msg)
            statusMessage = "Tunnel test failed: \(msg)"
        }
    }

    // MARK: - System proxy

    func applySystemProxy(enable: Bool) async -> Bool {
        let env = await EnvironmentService.readEnvironment(includePublicIP: false, includeGeo: false)
        let svc = env.serviceName
        let sPort = socksPort
        let hPort = httpPort
        let cmd: String
        if enable {
            cmd = "networksetup -setwebproxy \"\(svc)\" 127.0.0.1 \(hPort) && networksetup -setsecurewebproxy \"\(svc)\" 127.0.0.1 \(hPort) && networksetup -setsocksfirewallproxy \"\(svc)\" 127.0.0.1 \(sPort) && networksetup -setwebproxystate \"\(svc)\" on && networksetup -setsecurewebproxystate \"\(svc)\" on && networksetup -setsocksfirewallproxystate \"\(svc)\" on"
        } else {
            cmd = "networksetup -setwebproxystate \"\(svc)\" off && networksetup -setsecurewebproxystate \"\(svc)\" off && networksetup -setsocksfirewallproxystate \"\(svc)\" off"
        }
        let res = await Shell.runAdmin(cmd)
        if res.ok {
            systemProxyEnabled = enable
            statusMessage = enable ? "macOS system proxy on \(svc) now points to 127.0.0.1:\(hPort) (HTTP/HTTPS) and :\(sPort) (SOCKS5)." : "macOS system proxy cleared on \(svc). Traffic is direct again."
            return true
        }
        let msg = (res.err + res.out).trimmingCharacters(in: .whitespacesAndNewlines)
        statusMessage = "System proxy change failed: \(msg.isEmpty ? "authorization cancelled" : msg)"
        return false
    }
}
