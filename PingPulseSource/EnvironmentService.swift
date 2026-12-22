import Foundation
import SwiftUI

struct NetworkEnvironment {
    var interfaceName: String = "—"
    var gateway: String = "—"
    var dnsServers: [String] = []
    var serviceName: String = "Wi-Fi"
    var deviceName: String = "en0"
    var vpnInterfaces: [String] = []
    var connectedVPNs: [String] = []
    var allVPNProfiles: Int = 0
    var proxySummary: [String] = []
    var publicIP: String = "—"
    var isp: String = "—"
    var asn: String = "—"
    var country: String = "—"
    var city: String = "—"
    var publicIPLoaded: Bool = false
    var currentMTU: Int? = nil

    var isVPNActive: Bool {
        !vpnInterfaces.isEmpty || !connectedVPNs.isEmpty || !proxySummary.isEmpty
    }

    var dnsText: String {
        dnsServers.isEmpty ? "Automatic (DHCP)" : dnsServers.joined(separator: ", ")
    }

    var ispLine: String {
        var parts: [String] = []
        if asn != "—" && !asn.isEmpty { parts.append(asn) }
        if isp != "—" && !isp.isEmpty { parts.append(isp) }
        return parts.isEmpty ? "Unknown ISP" : parts.joined(separator: " · ")
    }

    var locationLine: String {
        if city == "—" && country == "—" { return "Unknown location" }
        if city == "—" { return country }
        if country == "—" { return city }
        return "\(city), \(country)"
    }
}

enum EnvironmentService {
    static func readEnvironment(includePublicIP: Bool, includeGeo: Bool = true) async -> NetworkEnvironment {
        async let routeInfo = readRoute()
        async let dnsInfo = readDNS()
        async let services = readServices()
        async let vpnInfo = readVPNState()
        async let proxyInfo = readProxy()
        var env = NetworkEnvironment()
        let route = await routeInfo
        env.interfaceName = route.interface
        env.gateway = route.gateway
        let dns = await dnsInfo
        env.dnsServers = dns.servers
        let svc = await services
        let routeIsTunnel = route.interface.hasPrefix("utun") || route.interface.hasPrefix("ppp") || route.interface.hasPrefix("ipsec")
        if !routeIsTunnel, let match = svc.deviceToService[route.interface] {
            env.serviceName = match
            env.deviceName = route.interface
        } else if let fallback = svc.preferredService {
            env.serviceName = fallback.service
            env.deviceName = fallback.device
        }
        let vpn = await vpnInfo
        env.vpnInterfaces = vpn.tunnelInterfaces
        env.connectedVPNs = vpn.connected
        env.allVPNProfiles = vpn.totalProfiles
        env.proxySummary = await proxyInfo
        if routeIsTunnel { env.vpnInterfaces = Array(Set(env.vpnInterfaces + [route.interface])).sorted() }
        if let mtu = await readMTU(device: env.deviceName) { env.currentMTU = mtu }
        if includePublicIP || includeGeo {
            if let geo = await fetchGeo() {
                env.publicIP = geo.ip
                env.isp = geo.isp
                env.asn = geo.asn
                env.country = geo.country
                env.city = geo.city
                env.publicIPLoaded = true
            }
        }
        return env
    }

    static func readRoute() async -> (interface: String, gateway: String) {
        let res = await Shell.run(Shell.which("route") ?? "/sbin/route", ["-n", "get", "default"], timeout: 5)
        var iface = "—"
        var gw = "—"
        for line in res.out.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("interface:") {
                iface = t.replacingOccurrences(of: "interface:", with: "").trimmingCharacters(in: .whitespaces)
            } else if t.hasPrefix("gateway:") {
                gw = t.replacingOccurrences(of: "gateway:", with: "").trimmingCharacters(in: .whitespaces)
            }
        }
        return (iface, gw)
    }

    static func readDNS() async -> (servers: [String], viaVPN: Bool) {
        let res = await Shell.run("/usr/sbin/scutil", ["--dns"], timeout: 5)
        var servers: [String] = []
        for line in res.out.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("nameserver[") {
                if let colon = t.firstIndex(of: ":") {
                    let ip = t[t.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    if !servers.contains(ip) { servers.append(ip) }
                }
            }
        }
        return (Array(servers.prefix(6)), false)
    }

    static func readServices() async -> (deviceToService: [String: String], preferredService: (service: String, device: String)?) {
        let res = await Shell.run("/usr/sbin/networksetup", ["-listnetworkserviceorder"], timeout: 6)
        var map: [String: String] = [:]
        var currentName: String? = nil
        for raw in res.out.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("("), let close = line.firstIndex(of: ")") {
                let after = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
                if !after.hasPrefix("Hardware Port:") && !after.isEmpty {
                    currentName = after
                }
            } else if line.hasPrefix("(Hardware Port:"), let name = currentName, let r = line.range(of: "Device: ") {
                let dev = line[r.upperBound...].replacingOccurrences(of: ")", with: "").trimmingCharacters(in: .whitespaces)
                if !dev.isEmpty { map[dev] = name }
            }
        }
        var preferred: (String, String)? = nil
        if let wifi = map.first(where: { $0.value == "Wi-Fi" }) { preferred = (wifi.value, wifi.key) }
        else if let en0 = map["en0"] { preferred = (en0, "en0") }
        else if let any = map.first(where: { $0.key.hasPrefix("en") }) { preferred = (any.value, any.key) }
        return (map, preferred)
    }

    static func readVPNState() async -> (connected: [String], tunnelInterfaces: [String], totalProfiles: Int) {
        async let ncRes = Shell.run("/usr/sbin/scutil", ["--nc", "list"], timeout: 5)
        async let netRes = Shell.run("/usr/sbin/netstat", ["-rn", "-f", "inet"], timeout: 5)
        var connected: [String] = []
        var total = 0
        let nc = await ncRes.out
        for line in nc.split(separator: "\n") {
            let t = String(line)
            if t.contains("VPN") || t.contains("[PPP") {
                total += 1
                if t.contains("(Connected)") {
                    // Extract quoted display name
                    if let first = t.firstIndex(of: "\""), let last = t.lastIndex(of: "\"") , first < last {
                        let name = String(t[t.index(after: first)..<last])
                        if !connected.contains(name) { connected.append(name) }
                    }
                }
            }
        }
        var tunnels: [String] = []
        let net = await netRes.out
        for line in net.split(separator: "\n") where line.hasPrefix("default") {
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            if let iface = parts.last {
                let name = String(iface)
                if name.hasPrefix("utun") || name.hasPrefix("ppp") || name.hasPrefix("ipsec") {
                    if !tunnels.contains(name) { tunnels.append(name) }
                }
            }
        }
        return (connected, tunnels, total)
    }

    static func readProxy() async -> [String] {
        let res = await Shell.run("/usr/sbin/scutil", ["--proxy"], timeout: 5)
        var active: [String] = []
        let out = res.out
        if out.range(of: "HTTPEnable : 1") != nil { active.append("HTTP proxy") }
        if out.range(of: "HTTPSEnable : 1") != nil { active.append("HTTPS proxy") }
        if out.range(of: "SOCKSEnable : 1") != nil { active.append("SOCKS proxy") }
        if out.range(of: "ProxyAutoConfigEnable : 1") != nil { active.append("PAC") }
        return active
    }

    static func readMTU(device: String) async -> Int? {
        guard device.hasPrefix("en") || device.hasPrefix("utun") else { return nil }
        let res = await Shell.run("/sbin/ifconfig", [device], timeout: 4)
        for line in res.out.split(separator: "\n") where line.contains("mtu ") {
            let parts = line.split(separator: " ")
            if let idx = parts.firstIndex(of: "mtu"), idx + 1 < parts.count, let v = Int(parts[idx + 1]) {
                return v
            }
        }
        return nil
    }

    struct GeoInfo {
        var ip: String
        var isp: String
        var asn: String
        var country: String
        var city: String
    }

    static func fetchGeo() async -> GeoInfo? {
        var result: GeoInfo? = nil
        if let data = await HTTPProbe.getJSON("https://ipinfo.io/json", timeout: 6),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let ip = obj["ip"] as? String ?? "—"
            let org = obj["org"] as? String ?? ""
            var asn = "—"
            var isp = org
            if org.hasPrefix("AS") {
                if let space = org.firstIndex(of: " ") {
                    asn = String(org[..<space])
                    isp = String(org[org.index(after: space)...])
                }
            }
            if ip != "—" {
                result = GeoInfo(ip: ip, isp: isp.isEmpty ? "Unknown ISP" : isp, asn: asn, country: obj["country"] as? String ?? "—", city: obj["city"] as? String ?? "—")
            }
        }
        if result == nil, let data = await HTTPProbe.getJSON("https://ipapi.co/json/", timeout: 6),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let ip = obj["ip"] as? String ?? "—"
            result = GeoInfo(ip: ip, isp: obj["org"] as? String ?? "Unknown ISP", asn: obj["asn"] as? String ?? "—", country: obj["country_code"] as? String ?? "—", city: obj["city"] as? String ?? "—")
        }
        return result
    }

    static func resolveViaDoH(domain: String, timeout: TimeInterval = 5) async -> [String] {
        let encoded = domain.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? domain
        let urls = [
            "https://cloudflare-dns.com/dns-query?name=\(encoded)&type=A",
            "https://dns.google/resolve?name=\(encoded)&type=A"
        ]
        for url in urls {
            guard let urlObj = URL(string: url) else { continue }
            var req = URLRequest(url: urlObj, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
            req.setValue("application/dns-json", forHTTPHeaderField: "accept")
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = timeout
            cfg.timeoutIntervalForResource = timeout + 1
            let session = URLSession(configuration: cfg)
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { continue }
                guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                guard let answers = obj["Answer"] as? [[String: Any]] else { continue }
                var ips: [String] = []
                for a in answers {
                    if let type = a["type"] as? Int, type == 1, let d = a["data"] as? String, !ips.contains(d) {
                        ips.append(d)
                    }
                }
                if !ips.isEmpty { return ips }
            } catch { continue }
        }
        return []
    }
}

@MainActor
final class EnvironmentStore: ObservableObject {
    @Published var env = NetworkEnvironment()
    @Published var isLoading = false

    func refresh(includeGeo: Bool = true) async {
        if isLoading { return }
        isLoading = true
        env = await EnvironmentService.readEnvironment(includePublicIP: true, includeGeo: includeGeo)
        isLoading = false
    }
}
