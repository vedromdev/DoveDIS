import Foundation

// MARK: - V2Ray protocols and engines

enum V2RayEngine: String {
    case xray
    case singbox
    case openvpn
    case amneziawg

    var label: String {
        switch self {
        case .xray: return "Xray-core"
        case .singbox: return "sing-box"
        case .openvpn: return "OpenVPN"
        case .amneziawg: return "AmneziaWG"
        }
    }

    /// True when the engine opens a local SOCKS/HTTP proxy instead of a system-wide tunnel.
    var isLocalProxy: Bool { self == .xray || self == .singbox }

    var binaryName: String {
        switch self {
        case .xray: return "xray"
        case .singbox: return "sing-box"
        case .openvpn: return "openvpn"
        case .amneziawg: return "awg-quick"
        }
    }
}

enum V2RayProtocol: String, Codable, CaseIterable {
    case vless = "VLESS"
    case vmess = "VMess"
    case trojan = "Trojan"
    case shadowsocks = "Shadowsocks"
    case wireguard = "WireGuard"
    case hysteria2 = "Hysteria2"
    case hysteria = "Hysteria"
    case tuic = "TUIC"
    case anytls = "AnyTLS"
    case openvpn = "OpenVPN"
    case amneziawg = "AmneziaWG"

    var engine: V2RayEngine {
        switch self {
        case .vless, .vmess, .trojan, .shadowsocks, .wireguard: return .xray
        case .hysteria2, .hysteria, .tuic, .anytls: return .singbox
        case .openvpn: return .openvpn
        case .amneziawg: return .amneziawg
        }
    }

    var xrayName: String {
        switch self {
        case .vless: return "vless"
        case .vmess: return "vmess"
        case .trojan: return "trojan"
        case .shadowsocks: return "shadowsocks"
        case .wireguard: return "wireguard"
        default: return rawValue.lowercased()
        }
    }

    var icon: String {
        switch self {
        case .vless: return "bolt.shield.fill"
        case .vmess: return "shippingbox.fill"
        case .trojan: return "horse.fill"
        case .shadowsocks: return "moon.fill"
        case .wireguard: return "link"
        case .hysteria2: return "hare.fill"
        case .hysteria: return "wind"
        case .tuic: return "arrow.left.arrow.right"
        case .anytls: return "lock.fill"
        case .openvpn: return "lock.rotation"
        case .amneziawg: return "eye.slash.fill"
        }
    }

    /// Protocols that can be fetched as share links into a subscription.
    static let linkProtocols: [V2RayProtocol] = [.vless, .vmess, .trojan, .shadowsocks, .wireguard, .hysteria2, .hysteria, .tuic, .anytls, .amneziawg]
}

// MARK: - Profile

struct V2RayProfile: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var proto: V2RayProtocol
    var address: String
    var port: Int
    var uuid: String = ""            // VLESS/VMess/TUIC id; password for Trojan, Shadowsocks, AnyTLS
    var alterId: Int = 0             // VMess
    var cipher: String = "auto"      // VMess security / OpenVPN cipher
    var flow: String = ""            // VLESS flow e.g. xtls-rprx-vision
    var network: String = "tcp"      // tcp, ws, grpc, h2, httpupgrade, xhttp, kcp; udp/tcp for VPNs
    var headerType: String = "none"
    var host: String = ""
    var path: String = ""
    var sni: String = ""
    var security: String = "none"    // none, tls, reality
    var alpn: String = ""
    var fingerprint: String = "chrome"
    var publicKey: String = ""       // REALITY pbk
    var shortId: String = ""         // REALITY sid
    var spiderX: String = "/"
    var allowInsecure: Bool = false
    var method: String = ""          // Shadowsocks cipher / OpenVPN auth

    // Extended fields for newer protocols
    var password: String = ""        // TUIC password, Hysteria2 password, OpenVPN login password
    var username: String = ""        // OpenVPN username
    var authStr: String = ""         // Hysteria v1 auth
    var obfsType: String = ""        // Hysteria / Hysteria2 obfuscation
    var obfsPassword: String = ""
    var upMbps: Int = 100
    var downMbps: Int = 100
    var congestionControl: String = "bbr"
    var udpRelayMode: String = "native"
    var privateKey: String = ""      // WireGuard / AmneziaWG
    var peerPublicKey: String = ""
    var presharedKey: String = ""
    var localAddresses: [String] = []
    var reserved: [Int] = []
    var mtu: Int = 1420
    var portHopping: String = ""
    var rawConfig: String = ""       // .conf / .ovpn text used by system VPN engines
    var rawLink: String = ""

    enum CodingKeys: String, CodingKey {
        case id, name, proto, address, port, uuid, alterId, cipher, flow, network, headerType, host, path, sni, security, alpn, fingerprint, publicKey, shortId, spiderX, allowInsecure, method
        case password, username, authStr, obfsType, obfsPassword, upMbps, downMbps, congestionControl, udpRelayMode, privateKey, peerPublicKey, presharedKey, localAddresses, reserved, mtu, portHopping, rawConfig, rawLink
    }

    init(name: String, proto: V2RayProtocol, address: String, port: Int) {
        self.name = name
        self.proto = proto
        self.address = address
        self.port = port
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        proto = try c.decodeIfPresent(V2RayProtocol.self, forKey: .proto) ?? .vless
        address = try c.decodeIfPresent(String.self, forKey: .address) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 443
        uuid = try c.decodeIfPresent(String.self, forKey: .uuid) ?? ""
        alterId = try c.decodeIfPresent(Int.self, forKey: .alterId) ?? 0
        cipher = try c.decodeIfPresent(String.self, forKey: .cipher) ?? "auto"
        flow = try c.decodeIfPresent(String.self, forKey: .flow) ?? ""
        network = try c.decodeIfPresent(String.self, forKey: .network) ?? "tcp"
        headerType = try c.decodeIfPresent(String.self, forKey: .headerType) ?? "none"
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        sni = try c.decodeIfPresent(String.self, forKey: .sni) ?? ""
        security = try c.decodeIfPresent(String.self, forKey: .security) ?? "none"
        alpn = try c.decodeIfPresent(String.self, forKey: .alpn) ?? ""
        fingerprint = try c.decodeIfPresent(String.self, forKey: .fingerprint) ?? "chrome"
        publicKey = try c.decodeIfPresent(String.self, forKey: .publicKey) ?? ""
        shortId = try c.decodeIfPresent(String.self, forKey: .shortId) ?? ""
        spiderX = try c.decodeIfPresent(String.self, forKey: .spiderX) ?? "/"
        allowInsecure = try c.decodeIfPresent(Bool.self, forKey: .allowInsecure) ?? false
        method = try c.decodeIfPresent(String.self, forKey: .method) ?? ""
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        authStr = try c.decodeIfPresent(String.self, forKey: .authStr) ?? ""
        obfsType = try c.decodeIfPresent(String.self, forKey: .obfsType) ?? ""
        obfsPassword = try c.decodeIfPresent(String.self, forKey: .obfsPassword) ?? ""
        upMbps = try c.decodeIfPresent(Int.self, forKey: .upMbps) ?? 100
        downMbps = try c.decodeIfPresent(Int.self, forKey: .downMbps) ?? 100
        congestionControl = try c.decodeIfPresent(String.self, forKey: .congestionControl) ?? "bbr"
        udpRelayMode = try c.decodeIfPresent(String.self, forKey: .udpRelayMode) ?? "native"
        privateKey = try c.decodeIfPresent(String.self, forKey: .privateKey) ?? ""
        peerPublicKey = try c.decodeIfPresent(String.self, forKey: .peerPublicKey) ?? ""
        presharedKey = try c.decodeIfPresent(String.self, forKey: .presharedKey) ?? ""
        localAddresses = try c.decodeIfPresent([String].self, forKey: .localAddresses) ?? []
        reserved = try c.decodeIfPresent([Int].self, forKey: .reserved) ?? []
        mtu = try c.decodeIfPresent(Int.self, forKey: .mtu) ?? 1420
        portHopping = try c.decodeIfPresent(String.self, forKey: .portHopping) ?? ""
        rawConfig = try c.decodeIfPresent(String.self, forKey: .rawConfig) ?? ""
        rawLink = try c.decodeIfPresent(String.self, forKey: .rawLink) ?? ""
    }

    var endpointText: String { "\(address):\(port)" }
    var engine: V2RayEngine { proto.engine }
    var usesSystemTunnel: Bool { !engine.isLocalProxy }

    var securityLabel: String {
        switch security.lowercased() {
        case "reality": return "REALITY"
        case "tls": return "TLS"
        default: return proto == .wireguard || proto == .amneziawg ? "UDP" : "None"
        }
    }

    var transportLabel: String {
        switch proto {
        case .wireguard, .amneziawg: return "UDP"
        case .openvpn: return (network.lowercased() == "tcp" ? "TCP" : "UDP")
        default: break
        }
        let n = network.lowercased()
        if n == "tcp" && headerType == "http" { return "TCP+HTTP" }
        return n.uppercased()
    }
}

struct V2RayTestResult {
    var tcpOk: Bool = false
    var tcpMs: Double? = nil
    var tlsOk: Bool? = nil
    var tlsMs: Double? = nil
    var detail: String = ""
    var testedAt: Date = Date()
}

struct ConfigPingResult: Codable {
    var ok: Bool
    var ms: Double?
    var method: String
    var error: String
    var testedAt: Date = Date()
    /// Direct TCP connect time to the server endpoint (the baseline other ping apps show).
    var endpointMs: Double? = nil
    /// Measured URL-test samples after warm-up (fastest is reported).
    var samples: [Double] = []

    init(ok: Bool, ms: Double?, method: String, error: String, testedAt: Date = Date(), endpointMs: Double? = nil, samples: [Double] = []) {
        self.ok = ok
        self.ms = ms
        self.method = method
        self.error = error
        self.testedAt = testedAt
        self.endpointMs = endpointMs
        self.samples = samples
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? false
        ms = try c.decodeIfPresent(Double.self, forKey: .ms)
        method = try c.decodeIfPresent(String.self, forKey: .method) ?? "URL test"
        error = try c.decodeIfPresent(String.self, forKey: .error) ?? ""
        testedAt = try c.decodeIfPresent(Date.self, forKey: .testedAt) ?? Date()
        endpointMs = try c.decodeIfPresent(Double.self, forKey: .endpointMs)
        samples = try c.decodeIfPresent([Double].self, forKey: .samples) ?? []
    }
}

// MARK: - Base64 helpers

enum V2RayCodec {
    static func decodeBase64(_ input: String) -> Data? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: s, options: [.ignoreUnknownCharacters])
    }

    static func decodeBase64String(_ input: String) -> String? {
        guard let d = decodeBase64(input) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    /// Xray and sing-box expect standard base64 keys. Links often use URL-safe base64.
    static func normalizeBase64Key(_ input: String) -> String {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        var s = t.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        return s
    }
}

// MARK: - Share link / config parser

enum V2RayLinkParser {
    static let supportedText = "VLESS, VMess, Trojan, Shadowsocks, WireGuard, Hysteria2, Hysteria, TUIC, AnyTLS, OpenVPN (.ovpn) and AmneziaWG (.conf)"

    static func parse(_ raw: String) -> V2RayProfile? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()

        // Full config files (multi-line)
        if lower.contains("[interface]") { return parseWireGuardConf(text) }
        if isOpenVPNConfig(lower) { return parseOpenVPNConf(text) }

        if lower.hasPrefix("vless://") { return parseURLStyle(text, proto: .vless) }
        if lower.hasPrefix("trojan://") { return parseURLStyle(text, proto: .trojan) }
        if lower.hasPrefix("ss://") { return parseShadowsocks(text) }
        if lower.hasPrefix("vmess://") { return parseVMess(text) }
        if lower.hasPrefix("hysteria2://") || lower.hasPrefix("hy2://") { return parseHysteria2(text) }
        if lower.hasPrefix("hysteria://") { return parseHysteria(text) }
        if lower.hasPrefix("tuic://") { return parseTUIC(text) }
        if lower.hasPrefix("anytls://") { return parseAnyTLS(text) }
        if lower.hasPrefix("wireguard://") || lower.hasPrefix("wg://") { return parseWireGuardLink(text, proto: .wireguard) }
        if lower.hasPrefix("amneziawg://") || lower.hasPrefix("awg://") { return parseWireGuardLink(text, proto: .amneziawg) }
        return nil
    }

    private static func isOpenVPNConfig(_ lower: String) -> Bool {
        let hasRemote = lower.contains("\nremote ") || lower.hasPrefix("remote ")
        let hasMarker = lower.contains("<ca>") || lower.contains("<cert>") || lower.contains("client") || lower.contains("dev tun") || lower.contains("remote-cert-tls")
        return hasRemote && hasMarker
    }

    /// Parses a list of links, a single link, a config file, or a base64 subscription body.
    static func parseMany(_ raw: String) -> [V2RayProfile] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lower = trimmed.lowercased()
        if lower.contains("[interface]") || isOpenVPNConfig(lower) {
            return parse(trimmed).map { [$0] } ?? []
        }
        var text = trimmed
        if !text.contains("://"), let decoded = V2RayCodec.decodeBase64String(text), decoded.contains("://") {
            text = decoded
        }
        var out: [V2RayProfile] = []
        for line in text.components(separatedBy: .whitespacesAndNewlines) {
            let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !l.isEmpty else { continue }
            if let p = parse(l) {
                out.append(p)
            } else if !l.contains("://"), let decoded = V2RayCodec.decodeBase64String(l), decoded.contains("://") {
                for sub in decoded.components(separatedBy: .newlines) {
                    if let p = parse(sub.trimmingCharacters(in: .whitespacesAndNewlines)) { out.append(p) }
                }
            }
        }
        var seen: Set<String> = []
        var unique: [V2RayProfile] = []
        for p in out {
            let key = "\(p.proto.rawValue)|\(p.address)|\(p.port)|\(p.uuid)|\(p.password)|\(p.network)|\(p.security)"
            if seen.insert(key).inserted { unique.append(p) }
        }
        return unique
    }

    private static func queryMap(_ items: [URLQueryItem]) -> [String: String] {
        var map: [String: String] = [:]
        for item in items {
            guard let v = item.value else { continue }
            map[item.name.lowercased()] = v
        }
        return map
    }

    private static func decodeFragment(_ frag: String?) -> String {
        guard let frag, !frag.isEmpty else { return "" }
        return frag.removingPercentEncoding ?? frag
    }

    private static func decodeUser(_ s: String?) -> String {
        guard let s else { return "" }
        return s.removingPercentEncoding ?? s
    }

    private static func splitHostPort(_ raw: String, defaultPort: Int) -> (String, Int) {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var port = defaultPort
        if host.hasPrefix("[") {
            if let close = host.firstIndex(of: "]") {
                let rest = host[host.index(after: close)...]
                host = String(host[host.index(after: host.startIndex)..<close])
                if rest.hasPrefix(":"), let p = Int(rest.dropFirst()) { port = p }
            }
        } else if let colon = host.lastIndex(of: ":"), host.filter({ $0 == ":" }).count == 1 {
            if let p = Int(host[host.index(after: colon)...]) {
                port = p
                host = String(host[..<colon])
            }
        }
        return (host, port)
    }

    // VLESS / Trojan
    private static func parseURLStyle(_ text: String, proto: V2RayProtocol) -> V2RayProfile? {
        guard let comps = URLComponents(string: text), let host = comps.host, !host.isEmpty else { return nil }
        let user = decodeUser(comps.user)
        let pass = decodeUser(comps.password)
        let credential: String
        if proto == .trojan {
            credential = pass.isEmpty ? user : "\(user):\(pass)"
        } else {
            credential = user
        }
        guard !credential.isEmpty else { return nil }
        let port = comps.port ?? 443
        let q = queryMap(comps.queryItems ?? [])
        let netRaw = (q["type"] ?? "tcp").lowercased()
        let network = normalizeNetwork(netRaw)
        var security = (q["security"] ?? (proto == .trojan ? "tls" : "none")).lowercased()
        if security == "xtls" { security = "tls" }
        let hostHeader = q["host"] ?? ""
        let path = q["path"] ?? q["servicename"] ?? ""
        var sni = q["sni"] ?? q["peer"] ?? ""
        if sni.isEmpty && security != "none" { sni = hostHeader.isEmpty ? host : hostHeader }
        let name = decodeFragment(comps.fragment)
        let fallbackName = "\(proto.rawValue) \(host):\(port)"
        let allowInsecure = ["1", "true", "yes"].contains((q["allowinsecure"] ?? q["insecure"] ?? "0").lowercased())
        var profile = V2RayProfile(name: name.isEmpty ? fallbackName : name, proto: proto, address: host, port: port)
        profile.uuid = credential
        profile.flow = q["flow"] ?? ""
        profile.network = network
        profile.headerType = q["headertype"] ?? "none"
        profile.host = hostHeader
        profile.path = path
        profile.sni = sni
        profile.security = security
        profile.alpn = q["alpn"] ?? ""
        profile.fingerprint = q["fp"] ?? "chrome"
        profile.publicKey = q["pbk"] ?? ""
        profile.shortId = q["sid"] ?? ""
        profile.spiderX = q["spx"] ?? "/"
        profile.allowInsecure = allowInsecure
        profile.rawLink = text
        return profile
    }

    private static func normalizeNetwork(_ raw: String) -> String {
        switch raw.lowercased() {
        case "raw", "tcp": return "tcp"
        case "ws", "websocket": return "ws"
        case "grpc", "gun": return "grpc"
        case "h2", "http": return "h2"
        case "httpupgrade": return "httpupgrade"
        case "xhttp", "splithttp": return "xhttp"
        case "kcp", "mkcp": return "kcp"
        case "quic": return "quic"
        default: return raw.lowercased()
        }
    }

    // Shadowsocks (SIP002 and legacy)
    private static func parseShadowsocks(_ text: String) -> V2RayProfile? {
        var body = String(text.dropFirst("ss://".count))
        var name = ""
        if let hash = body.firstIndex(of: "#") {
            name = decodeFragment(String(body[body.index(after: hash)...]))
            body = String(body[..<hash])
        }
        var query = ""
        if let qm = body.firstIndex(of: "?") {
            query = String(body[body.index(after: qm)...])
            body = String(body[..<qm])
        }
        body = body.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var method = ""
        var password = ""
        var host = ""
        var port = 443
        if let at = body.lastIndex(of: "@") {
            let userPart = String(body[..<at])
            let hostPart = String(body[body.index(after: at)...])
            let decodedUser = V2RayCodec.decodeBase64String(userPart) ?? userPart
            let credParts = decodedUser.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard credParts.count == 2 else { return nil }
            method = String(credParts[0])
            password = String(credParts[1])
            let (h, p) = splitHostPort(hostPart, defaultPort: 443)
            guard !h.isEmpty, p > 0 else { return nil }
            host = h
            port = p
        } else if let decoded = V2RayCodec.decodeBase64String(body) {
            guard let at = decoded.lastIndex(of: "@") else { return nil }
            let cred = String(decoded[..<at])
            let credParts = cred.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard credParts.count == 2 else { return nil }
            method = String(credParts[0])
            password = String(credParts[1])
            let (h, p) = splitHostPort(String(decoded[decoded.index(after: at)...]), defaultPort: 443)
            guard !h.isEmpty, p > 0 else { return nil }
            host = h
            port = p
        } else {
            return nil
        }
        var pathField = ""
        if !query.isEmpty, let qItems = URLComponents(string: "ss://x?\(query)")?.queryItems {
            let q = queryMap(qItems)
            if let plugin = q["plugin"], !plugin.isEmpty { pathField = plugin }
        }
        var profile = V2RayProfile(name: name.isEmpty ? "Shadowsocks \(host):\(port)" : name, proto: .shadowsocks, address: host, port: port)
        profile.uuid = password
        profile.method = method
        profile.path = pathField
        profile.network = "tcp"
        profile.rawLink = text
        return profile
    }

    // VMess
    private static func parseVMess(_ text: String) -> V2RayProfile? {
        let body = String(text.dropFirst("vmess://".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        let base = body.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? body
        guard let data = V2RayCodec.decodeBase64(base),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func str(_ key: String) -> String {
            guard let v = obj[key] else { return "" }
            if let s = v as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let n = v as? NSNumber { return n.stringValue }
            return ""
        }
        let address = str("add")
        guard !address.isEmpty else { return nil }
        let port = Int(str("port")) ?? 443
        let uuid = str("id")
        guard !uuid.isEmpty else { return nil }
        let netRaw = normalizeNetwork(str("net").isEmpty ? "tcp" : str("net"))
        let securityRaw = str("tls").lowercased()
        let security = securityRaw == "tls" ? "tls" : "none"
        let headerType = str("type").isEmpty ? "none" : str("type")
        let hostHeader = str("host")
        let path = str("path")
        var sni = str("sni")
        if sni.isEmpty && security == "tls" { sni = hostHeader.isEmpty ? address : hostHeader }
        let ps = str("ps")
        var profile = V2RayProfile(name: ps.isEmpty ? "VMess \(address):\(port)" : ps, proto: .vmess, address: address, port: port)
        profile.uuid = uuid
        profile.alterId = Int(str("aid")) ?? 0
        profile.cipher = str("scy").isEmpty ? "auto" : str("scy")
        profile.network = netRaw
        profile.headerType = headerType
        profile.host = hostHeader
        profile.path = path
        profile.sni = sni
        profile.security = security
        profile.alpn = str("alpn")
        profile.fingerprint = str("fp").isEmpty ? "chrome" : str("fp")
        profile.allowInsecure = ["1", "true"].contains(str("allowInsecure").lowercased())
        profile.rawLink = text
        return profile
    }

    // Hysteria2 (hysteria2:// and hy2://)
    private static func parseHysteria2(_ text: String) -> V2RayProfile? {
        let lower = text.lowercased()
        let normalized: String
        if lower.hasPrefix("hy2://") {
            normalized = "hysteria2://" + String(text.dropFirst("hy2://".count))
        } else {
            normalized = text
        }
        guard let comps = URLComponents(string: normalized), let host = comps.host, !host.isEmpty else { return nil }
        let q = queryMap(comps.queryItems ?? [])
        let pass = !decodeUser(comps.password).isEmpty ? decodeUser(comps.password) : decodeUser(comps.user)
        guard !pass.isEmpty else { return nil }
        let port = comps.port ?? 443
        let name = decodeFragment(comps.fragment)
        var profile = V2RayProfile(name: name.isEmpty ? "Hysteria2 \(host):\(port)" : name, proto: .hysteria2, address: host, port: port)
        profile.password = pass
        profile.sni = q["sni"] ?? q["peer"] ?? host
        profile.security = "tls"
        profile.alpn = q["alpn"] ?? ""
        profile.allowInsecure = ["1", "true", "yes"].contains((q["insecure"] ?? q["allowinsecure"] ?? "0").lowercased())
        profile.obfsType = q["obfs"] ?? ""
        profile.obfsPassword = q["obfs-password"] ?? q["obfspassword"] ?? q["obfs_password"] ?? ""
        profile.portHopping = q["mport"] ?? ""
        profile.rawLink = text
        return profile
    }

    // Hysteria v1
    private static func parseHysteria(_ text: String) -> V2RayProfile? {
        guard let comps = URLComponents(string: text), let host = comps.host, !host.isEmpty else { return nil }
        let q = queryMap(comps.queryItems ?? [])
        let port = comps.port ?? 443
        let name = decodeFragment(comps.fragment)
        var profile = V2RayProfile(name: name.isEmpty ? "Hysteria \(host):\(port)" : name, proto: .hysteria, address: host, port: port)
        profile.authStr = q["auth"] ?? q["auth_str"] ?? q["authstr"] ?? q["auth-str"] ?? ""
        profile.password = profile.authStr
        profile.sni = q["peer"] ?? q["sni"] ?? host
        profile.security = "tls"
        profile.allowInsecure = ["1", "true", "yes"].contains((q["insecure"] ?? q["allowinsecure"] ?? "0").lowercased())
        profile.alpn = q["alpn"] ?? ""
        profile.upMbps = Int(q["upmbps"] ?? q["up"] ?? "") ?? 100
        profile.downMbps = Int(q["downmbps"] ?? q["down"] ?? "") ?? 100
        profile.obfsType = q["obfs"] ?? q["obfsparam"] ?? ""
        profile.obfsPassword = q["obfs-password"] ?? ""
        profile.headerType = q["protocol"] ?? "udp"
        profile.portHopping = q["mport"] ?? ""
        profile.rawLink = text
        return profile
    }

    // TUIC v5
    private static func parseTUIC(_ text: String) -> V2RayProfile? {
        guard let comps = URLComponents(string: text), let host = comps.host, !host.isEmpty else { return nil }
        let q = queryMap(comps.queryItems ?? [])
        let uuid = decodeUser(comps.user)
        let pass = decodeUser(comps.password)
        guard !uuid.isEmpty else { return nil }
        let port = comps.port ?? 443
        let name = decodeFragment(comps.fragment)
        var profile = V2RayProfile(name: name.isEmpty ? "TUIC \(host):\(port)" : name, proto: .tuic, address: host, port: port)
        profile.uuid = uuid
        profile.password = pass
        profile.sni = q["sni"] ?? host
        profile.security = "tls"
        profile.alpn = q["alpn"] ?? "h3"
        profile.congestionControl = q["congestion_control"] ?? q["congestion-control"] ?? "bbr"
        profile.udpRelayMode = q["udp_relay_mode"] ?? q["udp-relay-mode"] ?? "native"
        profile.allowInsecure = ["1", "true", "yes"].contains((q["allow_insecure"] ?? q["insecure"] ?? q["allowinsecure"] ?? "0").lowercased())
        profile.rawLink = text
        return profile
    }

    // AnyTLS
    private static func parseAnyTLS(_ text: String) -> V2RayProfile? {
        guard let comps = URLComponents(string: text), let host = comps.host, !host.isEmpty else { return nil }
        let q = queryMap(comps.queryItems ?? [])
        let pass = !decodeUser(comps.password).isEmpty ? decodeUser(comps.password) : decodeUser(comps.user)
        guard !pass.isEmpty else { return nil }
        let port = comps.port ?? 443
        let name = decodeFragment(comps.fragment)
        var profile = V2RayProfile(name: name.isEmpty ? "AnyTLS \(host):\(port)" : name, proto: .anytls, address: host, port: port)
        profile.uuid = pass
        profile.password = pass
        profile.sni = q["sni"] ?? q["peer"] ?? host
        profile.security = "tls"
        profile.alpn = q["alpn"] ?? ""
        profile.fingerprint = q["fp"] ?? "chrome"
        profile.allowInsecure = ["1", "true", "yes"].contains((q["insecure"] ?? q["allowinsecure"] ?? q["allow_insecure"] ?? "0").lowercased())
        profile.rawLink = text
        return profile
    }

    // WireGuard / AmneziaWG .conf text
    static func parseWireGuardConf(_ text: String) -> V2RayProfile? {
        var iface: [String: String] = [:]
        var peer: [String: String] = [:]
        var section = ""
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            let low = line.lowercased()
            if low == "[interface]" { section = "iface"; continue }
            if low == "[peer]" { section = "peer"; continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if section == "iface" { iface[key] = val } else if section == "peer" { peer[key] = val }
        }
        guard let endpoint = peer["endpoint"], let priv = iface["privatekey"], let pub = peer["publickey"], !priv.isEmpty, !pub.isEmpty else { return nil }
        let (host, port) = splitHostPort(endpoint, defaultPort: 51820)
        guard !host.isEmpty else { return nil }
        let addrs = (iface["address"] ?? "10.0.0.2/32").components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let awgKeys = ["jc", "jmin", "jmax", "s1", "s2", "h1", "h2", "h3", "h4"]
        let isAmnezia = awgKeys.contains { iface[$0] != nil }
        let proto: V2RayProtocol = isAmnezia ? .amneziawg : .wireguard
        var profile = V2RayProfile(name: "\(proto.rawValue) \(host):\(port)", proto: proto, address: host, port: port)
        profile.privateKey = V2RayCodec.normalizeBase64Key(priv)
        profile.peerPublicKey = V2RayCodec.normalizeBase64Key(pub)
        profile.presharedKey = V2RayCodec.normalizeBase64Key(peer["presharedkey"] ?? "")
        profile.localAddresses = addrs
        profile.mtu = Int(iface["mtu"] ?? "") ?? 1420
        profile.sni = host
        profile.network = "udp"
        profile.rawConfig = text
        return profile
    }

    // wireguard:// and amneziawg:// links
    private static func parseWireGuardLink(_ text: String, proto: V2RayProtocol) -> V2RayProfile? {
        guard let comps = URLComponents(string: text), let host = comps.host, !host.isEmpty else { return nil }
        let q = queryMap(comps.queryItems ?? [])
        let priv = decodeUser(comps.user)
        let pub = q["publickey"] ?? q["public_key"] ?? q["pbk"] ?? ""
        guard !priv.isEmpty, !pub.isEmpty else { return nil }
        let port = comps.port ?? 51820
        let name = decodeFragment(comps.fragment)
        var profile = V2RayProfile(name: name.isEmpty ? "\(proto.rawValue) \(host):\(port)" : name, proto: proto, address: host, port: port)
        profile.privateKey = V2RayCodec.normalizeBase64Key(priv)
        profile.peerPublicKey = V2RayCodec.normalizeBase64Key(pub)
        profile.presharedKey = V2RayCodec.normalizeBase64Key(q["presharedkey"] ?? q["preshared_key"] ?? q["psk"] ?? "")
        let addrs = (q["address"] ?? q["addresses"] ?? q["ip"] ?? "10.0.0.2/32").components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        profile.localAddresses = addrs
        profile.mtu = Int(q["mtu"] ?? "") ?? 1420
        profile.sni = host
        profile.network = "udp"
        profile.rawLink = text
        if proto == .amneziawg {
            var lines = ["[Interface]", "PrivateKey = \(profile.privateKey)", "Address = \(addrs.joined(separator: ", "))"]
            for key in ["jc", "jmin", "jmax", "s1", "s2", "h1", "h2", "h3", "h4"] {
                if let v = q[key], !v.isEmpty { lines.append("\(key.capitalized) = \(v)") }
            }
            lines.append("")
            lines.append("[Peer]")
            lines.append("PublicKey = \(profile.peerPublicKey)")
            if !profile.presharedKey.isEmpty { lines.append("PresharedKey = \(profile.presharedKey)") }
            lines.append("Endpoint = \(host):\(port)")
            lines.append("AllowedIPs = 0.0.0.0/0, ::/0")
            profile.rawConfig = lines.joined(separator: "\n") + "\n"
        }
        return profile
    }

    // OpenVPN .ovpn text
    static func parseOpenVPNConf(_ text: String) -> V2RayProfile? {
        var remoteHost = ""
        var remotePort = 1194
        var proto = "udp"
        var cipher = ""
        var auth = ""
        var insecure = false
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard let first = parts.first?.lowercased() else { continue }
            if first == "remote", parts.count >= 2 {
                if remoteHost.isEmpty {
                    remoteHost = parts[1]
                    if parts.count >= 3, let p = Int(parts[2]) { remotePort = p }
                    if parts.count >= 4 { proto = parts[3].lowercased() }
                }
            } else if first == "proto", parts.count >= 2 {
                proto = parts[1].lowercased()
            } else if first == "cipher", parts.count >= 2 {
                cipher = parts[1]
            } else if first == "auth", parts.count >= 2 {
                auth = parts[1]
            } else if line.lowercased().contains("verify-x509-name none") || line.lowercased().contains("insecure") {
                insecure = true
            }
        }
        guard !remoteHost.isEmpty else { return nil }
        let usesTCP = proto.contains("tcp")
        var profile = V2RayProfile(name: "OpenVPN \(remoteHost)", proto: .openvpn, address: remoteHost, port: remotePort)
        profile.network = usesTCP ? "tcp" : "udp"
        profile.security = usesTCP ? "tls" : "none"
        profile.sni = remoteHost
        profile.cipher = cipher.isEmpty ? "auto" : cipher
        profile.method = auth
        profile.allowInsecure = insecure
        profile.rawConfig = text
        return profile
    }
}

// MARK: - Xray config builder (VLESS, VMess, Trojan, Shadowsocks, WireGuard)

enum V2RayConfigBuilder {
    static func makeConfig(profile p: V2RayProfile, socksPort: Int, httpPort: Int, bypassPrivate: Bool = true) -> [String: Any] {
        let inbounds: [[String: Any]] = [
            [
                "tag": "socks-in",
                "listen": "127.0.0.1",
                "port": socksPort,
                "protocol": "socks",
                "settings": ["auth": "noauth", "udp": true],
                "sniffing": ["enabled": true, "destOverride": ["http", "tls", "quic"], "routeOnly": false]
            ],
            [
                "tag": "http-in",
                "listen": "127.0.0.1",
                "port": httpPort,
                "protocol": "http",
                "settings": [:],
                "sniffing": ["enabled": true, "destOverride": ["http", "tls", "quic"], "routeOnly": false]
            ]
        ]

        var outbound: [String: Any] = ["tag": "proxy", "protocol": p.proto.xrayName]

        if p.proto == .wireguard {
            var peer: [String: Any] = [
                "publicKey": p.peerPublicKey,
                "endpoint": "\(p.address):\(p.port)",
                "allowedIPs": ["0.0.0.0/0", "::/0"],
                "keepAlive": 25
            ]
            if !p.presharedKey.isEmpty { peer["presharedKey"] = p.presharedKey }
            var wg: [String: Any] = [
                "secretKey": p.privateKey,
                "address": p.localAddresses.isEmpty ? ["10.0.0.2/32"] : p.localAddresses,
                "mtu": p.mtu,
                "peers": [peer]
            ]
            if !p.reserved.isEmpty { wg["reserved"] = p.reserved }
            outbound["settings"] = wg
        } else {
            var stream: [String: Any] = [:]
            let net = normalizeTransport(p.network)
            stream["network"] = net

            switch net {
            case "ws":
                var ws: [String: Any] = ["path": p.path.isEmpty ? "/" : p.path]
                let hostVal = p.host.isEmpty ? p.sni : p.host
                if !hostVal.isEmpty { ws["headers"] = ["Host": hostVal] }
                stream["wsSettings"] = ws
            case "grpc":
                stream["grpcSettings"] = ["serviceName": p.path, "multiMode": false]
            case "h2":
                var h2: [String: Any] = ["path": p.path.isEmpty ? "/" : p.path]
                if !p.host.isEmpty { h2["host"] = p.host.components(separatedBy: ",") }
                stream["httpSettings"] = h2
            case "httpupgrade":
                var hu: [String: Any] = ["path": p.path.isEmpty ? "/" : p.path]
                if !p.host.isEmpty { hu["host"] = p.host }
                stream["httpupgradeSettings"] = hu
            case "xhttp":
                var xh: [String: Any] = ["path": p.path.isEmpty ? "/" : p.path, "mode": "auto"]
                if !p.host.isEmpty { xh["host"] = p.host }
                stream["xhttpSettings"] = xh
            case "kcp":
                stream["kcpSettings"] = ["header": ["type": p.headerType.isEmpty ? "none" : p.headerType], "seed": p.path]
            case "quic":
                stream["quicSettings"] = ["security": p.host.isEmpty ? "none" : p.host, "key": p.path, "header": ["type": p.headerType.isEmpty ? "none" : p.headerType]]
            default:
                if p.headerType.lowercased() == "http" {
                    stream["tcpSettings"] = [
                        "header": [
                            "type": "http",
                            "request": [
                                "path": [p.path.isEmpty ? "/" : p.path],
                                "headers": ["Host": [(p.host.isEmpty ? p.address : p.host)]]
                            ]
                        ]
                    ]
                }
            }

            let sec = p.security.lowercased()
            if sec == "reality" {
                let serverName = p.sni.isEmpty ? (p.host.isEmpty ? p.address : p.host) : p.sni
                stream["security"] = "reality"
                stream["realitySettings"] = [
                    "serverName": serverName,
                    "fingerprint": p.fingerprint.isEmpty ? "chrome" : p.fingerprint,
                    "publicKey": p.publicKey,
                    "shortId": p.shortId,
                    "spiderX": p.spiderX.isEmpty ? "/" : p.spiderX
                ]
            } else if sec == "tls" {
                let serverName = p.sni.isEmpty ? (p.host.isEmpty ? p.address : p.host) : p.sni
                var tls: [String: Any] = [
                    "serverName": serverName,
                    "fingerprint": p.fingerprint.isEmpty ? "chrome" : p.fingerprint
                ]
                if p.allowInsecure { tls["allowInsecure"] = true }
                if !p.alpn.isEmpty { tls["alpn"] = p.alpn.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
                stream["security"] = "tls"
                stream["tlsSettings"] = tls
            } else {
                stream["security"] = "none"
            }
            outbound["streamSettings"] = stream

            switch p.proto {
            case .vless:
                var user: [String: Any] = ["id": p.uuid, "encryption": "none", "level": 0]
                if !p.flow.isEmpty { user["flow"] = p.flow }
                outbound["settings"] = ["vnext": [["address": p.address, "port": p.port, "users": [user]]]]
            case .vmess:
                let cipher = p.cipher.isEmpty ? "auto" : p.cipher
                let user: [String: Any] = ["id": p.uuid, "alterId": p.alterId, "security": cipher, "level": 0]
                outbound["settings"] = ["vnext": [["address": p.address, "port": p.port, "users": [user]]]]
            case .trojan:
                outbound["settings"] = ["servers": [["address": p.address, "port": p.port, "password": p.uuid]]]
            case .shadowsocks:
                outbound["settings"] = ["servers": [["address": p.address, "port": p.port, "method": p.method, "password": p.uuid]]]
            default:
                break
            }
        }

        let direct: [String: Any] = ["tag": "direct", "protocol": "freedom", "settings": [:]]
        var config: [String: Any] = [
            "log": ["loglevel": "warning"],
            "inbounds": inbounds,
            "outbounds": [outbound, direct]
        ]
        if bypassPrivate {
            let privateCIDRs = ["127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "169.254.0.0/16", "::1/128", "fc00::/7", "fe80::/10"]
            config["routing"] = [
                "domainStrategy": "AsIs",
                "rules": [["type": "field", "ip": privateCIDRs, "outboundTag": "direct"]]
            ]
        }
        return config
    }

    private static func normalizeTransport(_ raw: String) -> String {
        switch raw.lowercased() {
        case "raw", "tcp": return "tcp"
        case "ws", "websocket": return "ws"
        case "grpc", "gun": return "grpc"
        case "h2", "http": return "h2"
        case "httpupgrade": return "httpupgrade"
        case "xhttp", "splithttp": return "xhttp"
        case "kcp", "mkcp": return "kcp"
        case "quic": return "quic"
        default: return "tcp"
        }
    }
}

// MARK: - sing-box config builder (Hysteria, Hysteria2, TUIC, AnyTLS)

enum SingBoxConfigBuilder {
    static func makeConfig(profile p: V2RayProfile, socksPort: Int, httpPort: Int, bypassPrivate: Bool = true) -> [String: Any] {
        let inbounds: [[String: Any]] = [
            ["type": "socks", "tag": "socks-in", "listen": "127.0.0.1", "listen_port": socksPort],
            ["type": "http", "tag": "http-in", "listen": "127.0.0.1", "listen_port": httpPort]
        ]

        var tls: [String: Any] = [
            "enabled": true,
            "server_name": p.sni.isEmpty ? p.address : p.sni
        ]
        if p.allowInsecure { tls["insecure"] = true }
        let alpnList = p.alpn.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !alpnList.isEmpty { tls["alpn"] = alpnList }

        var outbound: [String: Any] = [
            "tag": "proxy",
            "server": p.address,
            "server_port": p.port
        ]

        switch p.proto {
        case .hysteria2:
            outbound["type"] = "hysteria2"
            outbound["password"] = p.password.isEmpty ? p.uuid : p.password
            if !p.obfsType.isEmpty {
                var obfs: [String: Any] = ["type": p.obfsType]
                if !p.obfsPassword.isEmpty { obfs["password"] = p.obfsPassword }
                outbound["obfs"] = obfs
            }
            if !p.portHopping.isEmpty { outbound["server_ports"] = hoppingList(p.portHopping) }
            outbound["tls"] = tls
        case .hysteria:
            outbound["type"] = "hysteria"
            outbound["up_mbps"] = max(1, p.upMbps)
            outbound["down_mbps"] = max(1, p.downMbps)
            let auth = p.authStr.isEmpty ? p.password : p.authStr
            if !auth.isEmpty { outbound["auth_str"] = auth }
            if !p.obfsType.isEmpty { outbound["obfs"] = p.obfsType }
            if !p.portHopping.isEmpty { outbound["server_ports"] = hoppingList(p.portHopping) }
            outbound["tls"] = tls
        case .tuic:
            outbound["type"] = "tuic"
            outbound["uuid"] = p.uuid
            outbound["password"] = p.password
            outbound["congestion_control"] = p.congestionControl.isEmpty ? "bbr" : p.congestionControl
            outbound["udp_relay_mode"] = p.udpRelayMode.isEmpty ? "native" : p.udpRelayMode
            if alpnList.isEmpty { tls["alpn"] = ["h3"] }
            outbound["tls"] = tls
        case .anytls:
            outbound["type"] = "anytls"
            outbound["password"] = p.uuid.isEmpty ? p.password : p.uuid
            outbound["tls"] = tls
        default:
            break
        }

        var route: [String: Any] = ["final": "proxy"]
        if bypassPrivate {
            route["rules"] = [["ip_is_private": true, "outbound": "direct"]]
        }
        return [
            "log": ["level": "warn", "timestamp": true],
            "inbounds": inbounds,
            "outbounds": [outbound, ["type": "direct", "tag": "direct"]],
            "route": route
        ]
    }

    private static func hoppingList(_ raw: String) -> [String] {
        raw.replacingOccurrences(of: "-", with: ":")
            .replacingOccurrences(of: ",", with: " ")
            .split(separator: " ")
            .map(String.init)
    }
}
