import Foundation
import SwiftUI

// MARK: - Navigation

enum AppTab: String, CaseIterable, Identifiable {
    case dashboard
    case pingLab
    case dnsLab
    case hogs
    case speedtest
    case access
    case vpn
    case v2ray
    case dove
    case gameLatency
    case reducers
    case tweaks
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .pingLab: return "Ping Lab"
        case .dnsLab: return "DNS Lab"
        case .hogs: return "Bandwidth Hogs"
        case .speedtest: return "Speedtest"
        case .access: return "Censorship & Access"
        case .vpn: return "VPN Compatibility"
        case .v2ray: return "V2Ray Client"
        case .dove: return "Dove Score"
        case .gameLatency: return "Game Latency"
        case .reducers: return "Ping Reducers"
        case .tweaks: return "Latency Tweaks"
        case .settings: return "Settings"
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: return "Live view of your connection, DNS, censorship score and VPN status."
        case .pingLab: return "ICMP and TCP ping with live graphs, jitter, and packet loss."
        case .dnsLab: return "Benchmark DNS resolvers, run DNS pings, and switch DNS safely."
        case .hogs: return "See which apps use your bandwidth and freeze the noisy ones."
        case .speedtest: return "Sustained speed tests on several services and locations, plus custom servers."
        case .access: return "Detect ISP blocking of AI tools, websites, games, and apps."
        case .vpn: return "Test which VPN protocols work on your ISP and get recommendations."
        case .v2ray: return "Connect with VLESS, VMess, Trojan and Shadowsocks links using the Xray engine."
        case .dove: return "Dove Internet Score: a strict 0–100 score for the open internet."
        case .gameLatency: return "Measure live latency to game regions and find the best route."
        case .reducers: return "Compare free ping reducers, game DNS relays and relays."
        case .tweaks: return "Wi-Fi spike fixes, TCP tuning, DNS cache and MTU tests."
        case .settings: return "Themes, sidebar layout, custom tabs, scanner defaults and V2Ray options."
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "square.grid.2x2.fill"
        case .pingLab: return "waveform.path.ecg"
        case .dnsLab: return "network"
        case .hogs: return "flame.fill"
        case .speedtest: return "speedometer"
        case .access: return "shield.lefthalf.filled"
        case .vpn: return "lock.shield.fill"
        case .v2ray: return "paperplane.circle.fill"
        case .dove: return "bird.fill"
        case .gameLatency: return "gamecontroller.fill"
        case .reducers: return "bolt.horizontal.fill"
        case .tweaks: return "slider.horizontal.3"
        case .settings: return "gearshape.fill"
        }
    }

    var tint: Color {
        switch self {
        case .dashboard: return Theme.accent
        case .pingLab: return Theme.green
        case .dnsLab: return Color(red: 0.40, green: 0.72, blue: 1.0)
        case .hogs: return Theme.orange
        case .speedtest: return Color(red: 0.35, green: 0.80, blue: 0.95)
        case .access: return Theme.pink
        case .vpn: return Theme.purple
        case .v2ray: return Color(red: 0.30, green: 0.88, blue: 0.78)
        case .dove: return Color(red: 0.56, green: 0.66, blue: 0.78)
        case .gameLatency: return Theme.yellow
        case .reducers: return Color(red: 0.35, green: 0.85, blue: 0.90)
        case .tweaks: return Color(red: 0.70, green: 0.78, blue: 0.95)
        case .settings: return Color(red: 0.72, green: 0.76, blue: 0.86)
        }
    }

    var group: String {
        switch self {
        case .dashboard, .pingLab, .dnsLab, .hogs, .speedtest: return "MONITOR"
        case .access, .vpn, .v2ray, .dove: return "CENSORSHIP & VPN"
        case .gameLatency, .reducers, .tweaks: return "OPTIMIZE"
        case .settings: return "SYSTEM"
        }
    }
}

// MARK: - Ping

struct PingHost: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var host: String
    var tcpPort: Int? = nil
    var icon: String = "globe"

    static let defaults: [PingHost] = [
        PingHost(name: "Cloudflare", host: "1.1.1.1", tcpPort: nil, icon: "cloud.fill"),
        PingHost(name: "Google DNS", host: "8.8.8.8", tcpPort: nil, icon: "magnifyingglass"),
        PingHost(name: "Quad9", host: "9.9.9.9", tcpPort: nil, icon: "shield.fill"),
        PingHost(name: "AWS Frankfurt", host: "ec2.eu-central-1.amazonaws.com", tcpPort: 443, icon: "server.rack"),
        PingHost(name: "Riot Games", host: "auth.riotgames.com", tcpPort: 443, icon: "gamecontroller.fill"),
        PingHost(name: "Battle.net EU", host: "eu.actual.battle.net", tcpPort: 443, icon: "gamecontroller.fill")
    ]
}

struct PingSample: Identifiable {
    let id = UUID()
    let time: Date
    let latency: Double?

    var success: Bool { latency != nil }
}

struct PingSummary {
    var sent: Int = 0
    var received: Int = 0
    var minMs: Double? = nil
    var avgMs: Double? = nil
    var maxMs: Double? = nil
    var jitterMs: Double? = nil
    var lastMs: Double? = nil

    var lossPct: Double {
        guard sent > 0 else { return 0 }
        return Double(sent - received) / Double(sent) * 100
    }

    static func from(samples: [PingSample]) -> PingSummary {
        var s = PingSummary()
        let values = samples.compactMap { $0.latency }
        s.sent = samples.count
        s.received = values.count
        s.lastMs = samples.last?.latency
        guard !values.isEmpty else { return s }
        s.minMs = values.min()
        s.maxMs = values.max()
        s.avgMs = values.reduce(0, +) / Double(values.count)
        if values.count > 1 {
            var diffs: [Double] = []
            for i in 1..<values.count { diffs.append(abs(values[i] - values[i - 1])) }
            s.jitterMs = diffs.reduce(0, +) / Double(diffs.count)
        } else {
            s.jitterMs = 0
        }
        return s
    }
}

// MARK: - DNS

struct DNSProvider: Identifiable, Codable, Hashable {
    var id: String { primaryIP }
    var name: String
    var company: String
    var primaryIP: String
    var secondaryIP: String
    var category: String
    var badge: String
    var descriptionText: String
    var colorHex: String

    var color: Color { Color(hex: colorHex) }

    static let all: [DNSProvider] = [
        DNSProvider(name: "Cloudflare", company: "Cloudflare", primaryIP: "1.1.1.1", secondaryIP: "1.0.0.1", category: "Global", badge: "Fastest Anycast", descriptionText: "Global anycast edge with low latency, zero logs and DNSSEC.", colorHex: "#F6821F"),
        DNSProvider(name: "Cloudflare Security", company: "Cloudflare", primaryIP: "1.1.1.2", secondaryIP: "1.0.0.2", category: "Security", badge: "Malware Block", descriptionText: "Cloudflare speed with malware blocking on the DNS level.", colorHex: "#F6821F"),
        DNSProvider(name: "Cloudflare Family", company: "Cloudflare", primaryIP: "1.1.1.3", secondaryIP: "1.0.0.3", category: "Family", badge: "Family Safe", descriptionText: "Blocks malware and adult content for family networks.", colorHex: "#F6821F"),
        DNSProvider(name: "Google Public DNS", company: "Google", primaryIP: "8.8.8.8", secondaryIP: "8.8.4.4", category: "Global", badge: "High Reliability", descriptionText: "Massive global infrastructure, robust anycast, very reliable.", colorHex: "#4285F4"),
        DNSProvider(name: "Quad9", company: "Quad9 Foundation", primaryIP: "9.9.9.9", secondaryIP: "149.112.112.112", category: "Security", badge: "Threat Intel", descriptionText: "Swiss non-profit that blocks malicious domains using 18+ threat feeds.", colorHex: "#2F6BFF"),
        DNSProvider(name: "OpenDNS", company: "Cisco", primaryIP: "208.67.222.222", secondaryIP: "208.67.220.220", category: "Security", badge: "Cisco Talos", descriptionText: "Enterprise filtering with smart caching for common domains.", colorHex: "#00BCEB"),
        DNSProvider(name: "AdGuard DNS", company: "AdGuard", primaryIP: "94.140.14.14", secondaryIP: "94.140.15.15", category: "Privacy", badge: "Ad Block", descriptionText: "Blocks ads and trackers at DNS level with fast anycast.", colorHex: "#68BC71"),
        DNSProvider(name: "NextDNS", company: "NextDNS", primaryIP: "45.90.28.0", secondaryIP: "45.90.30.0", category: "Privacy", badge: "Zero Logs", descriptionText: "Modern high-speed anycast network with configurable filters.", colorHex: "#00B4B4"),
        DNSProvider(name: "Control D", company: "Control D", primaryIP: "76.76.2.0", secondaryIP: "76.76.10.0", category: "Privacy", badge: "Custom Filters", descriptionText: "Free anycast resolver with malware, ad and social filters.", colorHex: "#8A5CFF"),
        DNSProvider(name: "Mullvad DNS", company: "Mullvad", primaryIP: "194.242.2.2", secondaryIP: "194.242.2.3", category: "Privacy", badge: "No Logs", descriptionText: "Privacy-first resolver that blocks ads, trackers and malware.", colorHex: "#E0004D"),
        DNSProvider(name: "DNS.SB", company: "xTom", primaryIP: "185.222.222.222", secondaryIP: "45.11.45.11", category: "Global", badge: "Anycast", descriptionText: "Fast public resolver with global anycast points of presence.", colorHex: "#2DD4BF"),
        DNSProvider(name: "dns0.eu", company: "dns0.eu", primaryIP: "193.110.81.0", secondaryIP: "185.253.5.0", category: "Privacy", badge: "EU Privacy", descriptionText: "European non-profit resolver with strong privacy rules.", colorHex: "#4F8CFF"),
        DNSProvider(name: "Comodo Secure DNS", company: "Xcitium", primaryIP: "8.26.56.26", secondaryIP: "8.20.247.20", category: "Security", badge: "Web Filter", descriptionText: "Blocks phishing and malware while keeping lookups fast.", colorHex: "#F2545B"),
        DNSProvider(name: "CleanBrowsing", company: "CleanBrowsing", primaryIP: "185.228.168.9", secondaryIP: "185.228.169.9", category: "Family", badge: "Family Filter", descriptionText: "Filters adult content, proxies and mixed-content sites.", colorHex: "#6B7CFF"),
        DNSProvider(name: "Shecan", company: "Shecan", primaryIP: "178.22.122.100", secondaryIP: "185.51.200.2", category: "Gaming / Regional", badge: "Unblocks Sanctioned Sites", descriptionText: "Popular regional DNS for players in Iran. Resolves many filtered domains.", colorHex: "#33C3A6"),
        DNSProvider(name: "Electro", company: "Electro", primaryIP: "78.157.42.100", secondaryIP: "78.157.42.101", category: "Gaming / Regional", badge: "Gaming & Unblock", descriptionText: "Regional gaming DNS often used for blocked game services.", colorHex: "#F59E0B"),
        DNSProvider(name: "Radar", company: "Radar", primaryIP: "10.202.10.10", secondaryIP: "10.202.10.11", category: "Gaming / Regional", badge: "Gaming & Unblock", descriptionText: "Regional gaming DNS. Works only on networks that route this private range.", colorHex: "#38BDF8"),
        DNSProvider(name: "Begzar", company: "Begzar", primaryIP: "185.55.226.26", secondaryIP: "185.55.225.25", category: "Gaming / Regional", badge: "Unblock", descriptionText: "Regional DNS that resolves blocked services for some ISPs.", colorHex: "#A78BFA"),
        DNSProvider(name: "403.online", company: "403.online", primaryIP: "10.202.10.202", secondaryIP: "10.202.10.102", category: "Gaming / Regional", badge: "Unblock", descriptionText: "Regional unblock DNS. Works only on ISPs that route its private range.", colorHex: "#FB7185"),
        DNSProvider(name: "Yandex DNS", company: "Yandex", primaryIP: "77.88.8.8", secondaryIP: "77.88.8.1", category: "Global", badge: "Regional Anycast", descriptionText: "Fast resolver with points of presence in Europe and Asia.", colorHex: "#FFCC00")
    ]
}

struct DNSBenchmarkResult: Identifiable {
    var id: String { provider.id }
    let provider: DNSProvider
    var results: [DNSAnswer] = []
    var isTesting: Bool = false

    var validLatencies: [Double] { results.compactMap { $0.ok ? $0.latencyMs : nil } }
    var avgMs: Double? {
        guard !validLatencies.isEmpty else { return nil }
        return validLatencies.reduce(0, +) / Double(validLatencies.count)
    }
    var minMs: Double? { validLatencies.min() }
    var maxMs: Double? { validLatencies.max() }
    var jitterMs: Double? {
        let l = validLatencies
        guard l.count > 1 else { return l.isEmpty ? nil : 0 }
        var sum = 0.0
        for i in 1..<l.count { sum += abs(l[i] - l[i - 1]) }
        return sum / Double(l.count - 1)
    }
    var successRate: Double {
        guard !results.isEmpty else { return 0 }
        return Double(results.filter { $0.ok }.count) / Double(results.count)
    }
    var resolvedIPs: [String] {
        results.flatMap { $0.ips }.reduce(into: [String]()) { acc, ip in if !acc.contains(ip) { acc.append(ip) } }
    }
    var completed: Bool { !results.isEmpty && !isTesting }
}

// MARK: - Censorship / access targets

enum TargetCategory: String, CaseIterable, Identifiable {
    case ai = "AI Services"
    case web = "Websites & Social"
    case gaming = "Gaming"
    case dev = "Developer & Cloud"
    case vpn = "VPN & Privacy"
    case news = "News & Media"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .ai: return "sparkles"
        case .web: return "globe"
        case .gaming: return "gamecontroller.fill"
        case .dev: return "chevron.left.forwardslash.chevron.right"
        case .vpn: return "lock.shield.fill"
        case .news: return "newspaper.fill"
        }
    }

    var tint: Color {
        switch self {
        case .ai: return Theme.purple
        case .web: return Theme.accent
        case .gaming: return Theme.yellow
        case .dev: return Theme.green
        case .vpn: return Theme.pink
        case .news: return Theme.orange
        }
    }
}

struct ProbeTarget: Identifiable, Hashable {
    var id: String { host }
    let name: String
    let host: String
    let category: TargetCategory
    let note: String

    static let all: [ProbeTarget] = [
        // AI services
        ProbeTarget(name: "ChatGPT", host: "chatgpt.com", category: .ai, note: "OpenAI chatbot"),
        ProbeTarget(name: "OpenAI API", host: "api.openai.com", category: .ai, note: "OpenAI developer API"),
        ProbeTarget(name: "Claude", host: "claude.ai", category: .ai, note: "Anthropic assistant"),
        ProbeTarget(name: "Gemini", host: "gemini.google.com", category: .ai, note: "Google AI assistant"),
        ProbeTarget(name: "Perplexity", host: "perplexity.ai", category: .ai, note: "AI answer engine"),
        ProbeTarget(name: "Microsoft Copilot", host: "copilot.microsoft.com", category: .ai, note: "Microsoft AI assistant"),
        ProbeTarget(name: "Grok", host: "grok.com", category: .ai, note: "xAI assistant"),
        ProbeTarget(name: "DeepSeek", host: "chat.deepseek.com", category: .ai, note: "DeepSeek chat"),
        ProbeTarget(name: "Mistral Le Chat", host: "chat.mistral.ai", category: .ai, note: "Mistral AI chat"),
        ProbeTarget(name: "Hugging Face", host: "huggingface.co", category: .ai, note: "Open AI models"),
        ProbeTarget(name: "Midjourney", host: "www.midjourney.com", category: .ai, note: "AI image generator"),
        ProbeTarget(name: "Character.AI", host: "character.ai", category: .ai, note: "AI characters"),
        ProbeTarget(name: "OpenRouter", host: "openrouter.ai", category: .ai, note: "AI model gateway"),
        ProbeTarget(name: "Poe", host: "poe.com", category: .ai, note: "Quora AI chat"),
        ProbeTarget(name: "Cursor", host: "cursor.com", category: .ai, note: "AI code editor"),
        // Websites and social
        ProbeTarget(name: "Google", host: "www.google.com", category: .web, note: "Search engine"),
        ProbeTarget(name: "YouTube", host: "www.youtube.com", category: .web, note: "Video platform"),
        ProbeTarget(name: "X (Twitter)", host: "x.com", category: .web, note: "Social network"),
        ProbeTarget(name: "Instagram", host: "www.instagram.com", category: .web, note: "Photo social network"),
        ProbeTarget(name: "Facebook", host: "www.facebook.com", category: .web, note: "Social network"),
        ProbeTarget(name: "WhatsApp Web", host: "web.whatsapp.com", category: .web, note: "Messaging"),
        ProbeTarget(name: "Telegram Web", host: "web.telegram.org", category: .web, note: "Messaging"),
        ProbeTarget(name: "Reddit", host: "www.reddit.com", category: .web, note: "Forums"),
        ProbeTarget(name: "Wikipedia", host: "www.wikipedia.org", category: .web, note: "Encyclopedia"),
        ProbeTarget(name: "TikTok", host: "www.tiktok.com", category: .web, note: "Short video"),
        ProbeTarget(name: "LinkedIn", host: "www.linkedin.com", category: .web, note: "Professional network"),
        ProbeTarget(name: "Discord", host: "discord.com", category: .web, note: "Chat and voice"),
        ProbeTarget(name: "Netflix", host: "www.netflix.com", category: .web, note: "Streaming"),
        ProbeTarget(name: "Twitch", host: "www.twitch.tv", category: .web, note: "Live streaming"),
        ProbeTarget(name: "Amazon", host: "www.amazon.com", category: .web, note: "Shopping"),
        ProbeTarget(name: "Spotify", host: "open.spotify.com", category: .web, note: "Music streaming"),
        ProbeTarget(name: "SoundCloud", host: "soundcloud.com", category: .web, note: "Music sharing"),
        ProbeTarget(name: "Pinterest", host: "www.pinterest.com", category: .web, note: "Image sharing"),
        ProbeTarget(name: "Tumblr", host: "www.tumblr.com", category: .web, note: "Blogging"),
        // Gaming
        ProbeTarget(name: "Steam", host: "store.steampowered.com", category: .gaming, note: "Valve store"),
        ProbeTarget(name: "Epic Games", host: "store.epicgames.com", category: .gaming, note: "Epic store"),
        ProbeTarget(name: "Riot Games", host: "www.riotgames.com", category: .gaming, note: "Valorant / LoL"),
        ProbeTarget(name: "Battle.net", host: "www.battle.net", category: .gaming, note: "Blizzard games"),
        ProbeTarget(name: "Roblox", host: "www.roblox.com", category: .gaming, note: "Roblox platform"),
        ProbeTarget(name: "EA", host: "www.ea.com", category: .gaming, note: "EA games"),
        ProbeTarget(name: "Ubisoft", host: "www.ubisoft.com", category: .gaming, note: "Ubisoft games"),
        ProbeTarget(name: "Minecraft", host: "www.minecraft.net", category: .gaming, note: "Minecraft"),
        ProbeTarget(name: "Xbox", host: "www.xbox.com", category: .gaming, note: "Xbox network"),
        ProbeTarget(name: "PlayStation", host: "www.playstation.com", category: .gaming, note: "PlayStation network"),
        ProbeTarget(name: "Nintendo", host: "www.nintendo.com", category: .gaming, note: "Nintendo network"),
        ProbeTarget(name: "GOG", host: "www.gog.com", category: .gaming, note: "GOG store"),
        // Developer and cloud
        ProbeTarget(name: "GitHub", host: "github.com", category: .dev, note: "Code hosting"),
        ProbeTarget(name: "GitLab", host: "gitlab.com", category: .dev, note: "Code hosting"),
        ProbeTarget(name: "Docker Hub", host: "hub.docker.com", category: .dev, note: "Container registry"),
        ProbeTarget(name: "npm", host: "registry.npmjs.org", category: .dev, note: "Node packages"),
        ProbeTarget(name: "PyPI", host: "pypi.org", category: .dev, note: "Python packages"),
        ProbeTarget(name: "Stack Overflow", host: "stackoverflow.com", category: .dev, note: "Developer Q&A"),
        ProbeTarget(name: "AWS", host: "aws.amazon.com", category: .dev, note: "Amazon cloud"),
        ProbeTarget(name: "Azure", host: "azure.microsoft.com", category: .dev, note: "Microsoft cloud"),
        ProbeTarget(name: "Google Cloud", host: "cloud.google.com", category: .dev, note: "Google cloud"),
        ProbeTarget(name: "Cloudflare", host: "www.cloudflare.com", category: .dev, note: "CDN and network"),
        ProbeTarget(name: "Vercel", host: "vercel.com", category: .dev, note: "Web hosting"),
        ProbeTarget(name: "CodePen", host: "codepen.io", category: .dev, note: "Frontend playground"),
        // VPN and privacy
        ProbeTarget(name: "Proton VPN", host: "protonvpn.com", category: .vpn, note: "VPN provider"),
        ProbeTarget(name: "NordVPN", host: "nordvpn.com", category: .vpn, note: "VPN provider"),
        ProbeTarget(name: "ExpressVPN", host: "www.expressvpn.com", category: .vpn, note: "VPN provider"),
        ProbeTarget(name: "Mullvad", host: "mullvad.net", category: .vpn, note: "VPN provider"),
        ProbeTarget(name: "Surfshark", host: "surfshark.com", category: .vpn, note: "VPN provider"),
        ProbeTarget(name: "Windscribe", host: "windscribe.com", category: .vpn, note: "VPN provider"),
        ProbeTarget(name: "Cloudflare WARP", host: "one.one.one.one", category: .vpn, note: "Free WARP VPN"),
        ProbeTarget(name: "Tor Project", host: "www.torproject.org", category: .vpn, note: "Anonymity network"),
        ProbeTarget(name: "Psiphon", host: "psiphon.ca", category: .vpn, note: "Circumvention tool"),
        ProbeTarget(name: "Riseup", host: "riseup.net", category: .vpn, note: "Activist VPN"),
        ProbeTarget(name: "Lantern", host: "lantern.io", category: .vpn, note: "Circumvention tool"),
        ProbeTarget(name: "TunnelBear", host: "www.tunnelbear.com", category: .vpn, note: "VPN provider"),
        // News and media
        ProbeTarget(name: "BBC", host: "www.bbc.com", category: .news, note: "UK news"),
        ProbeTarget(name: "CNN", host: "edition.cnn.com", category: .news, note: "US news"),
        ProbeTarget(name: "Reuters", host: "www.reuters.com", category: .news, note: "World news"),
        ProbeTarget(name: "Deutsche Welle", host: "www.dw.com", category: .news, note: "German news"),
        ProbeTarget(name: "VOA", host: "www.voanews.com", category: .news, note: "US news"),
        ProbeTarget(name: "The Guardian", host: "www.theguardian.com", category: .news, note: "UK news"),
        ProbeTarget(name: "Al Jazeera", host: "www.aljazeera.com", category: .news, note: "World news"),
        ProbeTarget(name: "New York Times", host: "www.nytimes.com", category: .news, note: "US news")
    ]
}

enum AccessStatus: String {
    case pending
    case testing
    case accessible
    case dnsBlocked
    case tlsBlocked
    case connectionBlocked
    case timeout
    case unreachable
    case error

    var label: String {
        switch self {
        case .pending: return "Pending"
        case .testing: return "Testing…"
        case .accessible: return "Accessible"
        case .dnsBlocked: return "DNS Block"
        case .tlsBlocked: return "TLS / SNI Block"
        case .connectionBlocked: return "Connection Blocked"
        case .timeout: return "Timeout"
        case .unreachable: return "Unreachable"
        case .error: return "Error"
        }
    }

    var color: Color {
        switch self {
        case .pending, .testing: return Theme.faint
        case .accessible: return Theme.green
        case .dnsBlocked, .tlsBlocked, .connectionBlocked: return Theme.red
        case .timeout, .unreachable: return Theme.orange
        case .error: return Theme.yellow
        }
    }

    var icon: String {
        switch self {
        case .pending: return "circle.dotted"
        case .testing: return "arrow.triangle.2.circlepath"
        case .accessible: return "checkmark.circle.fill"
        case .dnsBlocked: return "xmark.circle.fill"
        case .tlsBlocked: return "lock.slash.fill"
        case .connectionBlocked: return "nosign"
        case .timeout: return "clock.badge.exclamationmark.fill"
        case .unreachable: return "wifi.exclamationmark"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    var isBlocked: Bool {
        switch self {
        case .dnsBlocked, .tlsBlocked, .connectionBlocked: return true
        default: return false
        }
    }

    var isFailed: Bool {
        switch self {
        case .dnsBlocked, .tlsBlocked, .connectionBlocked, .timeout, .unreachable, .error: return true
        default: return false
        }
    }
}

struct AccessResult: Identifiable {
    var id: String { target.host }
    let target: ProbeTarget
    var status: AccessStatus
    var systemIPs: [String] = []
    var truthIPs: [String] = []
    var httpStatus: Int? = nil
    var latencyMs: Double? = nil
    var detail: String = ""
    var dnsTampered: Bool = false
    var checkedAt: Date? = nil
}

// MARK: - VPN

struct VPNProvider: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let website: String
    let freeTier: String
    let protocols: [VPNProtocolKind]
    let summary: String
    let note: String
}

enum VPNProtocolKind: String, Hashable {
    case wireGuard = "WireGuard"
    case openVPNTCP = "OpenVPN TCP"
    case openVPNServerUDP = "OpenVPN UDP"
    case ikev2 = "IKEv2 / IPsec"
    case stealthTCP = "Stealth over TCP 443"
    case https = "HTTPS Tunnel"
}

struct VPNProbeRow: Identifiable {
    var id: String { name }
    let name: String
    let endpointDetail: String
    let transport: String
    var status: ProbeState
    var latencyMs: Double? = nil
    var note: String = ""
    let icon: String
}

enum ProbeState: String {
    case pending, testing, allowed, blocked, inconclusive

    var label: String {
        switch self {
        case .pending: return "Pending"
        case .testing: return "Testing…"
        case .allowed: return "Allowed"
        case .blocked: return "Blocked"
        case .inconclusive: return "Inconclusive"
        }
    }

    var color: Color {
        switch self {
        case .pending, .testing: return Theme.faint
        case .allowed: return Theme.green
        case .blocked: return Theme.red
        case .inconclusive: return Theme.yellow
        }
    }

    var icon: String {
        switch self {
        case .pending: return "circle.dotted"
        case .testing: return "arrow.triangle.2.circlepath"
        case .allowed: return "checkmark.circle.fill"
        case .blocked: return "xmark.circle.fill"
        case .inconclusive: return "questionmark.circle.fill"
        }
    }
}

enum VPNCompatLevel: String {
    case likelyWorks = "Likely Works"
    case maybeWorks = "May Work"
    case likelyBlocked = "Likely Blocked"
    case testing = "Testing…"
    case pending = "Pending"

    var color: Color {
        switch self {
        case .likelyWorks: return Theme.green
        case .maybeWorks: return Theme.yellow
        case .likelyBlocked: return Theme.red
        case .testing, .pending: return Theme.faint
        }
    }

    var icon: String {
        switch self {
        case .likelyWorks: return "checkmark.seal.fill"
        case .maybeWorks: return "exclamationmark.triangle.fill"
        case .likelyBlocked: return "xmark.octagon.fill"
        case .testing, .pending: return "circle.dotted"
        }
    }
}

struct VPNProviderResult: Identifiable {
    var id: String { provider.name }
    let provider: VPNProvider
    var level: VPNCompatLevel = .pending
    var siteReachable: Bool? = nil
    var reasons: [String] = []
    var score: Int = 0
}

// MARK: - Game servers & reducers

struct GameServer: Identifiable, Hashable {
    var id: String { host + gameTitle }
    let gameTitle: String
    let regionName: String
    let host: String
    let port: Int
    let icon: String

    static let catalog: [GameServer] = [
        GameServer(gameTitle: "Valve CS2 / Steam", regionName: "Europe Central (Frankfurt)", host: "ec2.eu-central-1.amazonaws.com", port: 443, icon: "gamecontroller.fill"),
        GameServer(gameTitle: "Valve CS2 / Steam", regionName: "US East (N. Virginia)", host: "ec2.us-east-1.amazonaws.com", port: 443, icon: "gamecontroller.fill"),
        GameServer(gameTitle: "Valve CS2 / Steam", regionName: "Asia Pacific (Tokyo)", host: "ec2.ap-northeast-1.amazonaws.com", port: 443, icon: "gamecontroller.fill"),
        GameServer(gameTitle: "Valve CS2 / Steam", regionName: "Middle East (Bahrain)", host: "ec2.me-south-1.amazonaws.com", port: 443, icon: "gamecontroller.fill"),
        GameServer(gameTitle: "Riot Games (Valorant / LoL)", regionName: "Global Auth Edge", host: "auth.riotgames.com", port: 443, icon: "shield.lefthalf.filled"),
        GameServer(gameTitle: "Blizzard Battle.net", regionName: "Europe", host: "eu.actual.battle.net", port: 443, icon: "snowflake"),
        GameServer(gameTitle: "Epic Games / Fortnite", regionName: "Cloud Edge", host: "www.epicgames.com", port: 443, icon: "bolt.fill"),
        GameServer(gameTitle: "Roblox", regionName: "Global Edge", host: "www.roblox.com", port: 443, icon: "cube.fill"),
        GameServer(gameTitle: "Discord", regionName: "Web / API Edge", host: "discord.com", port: 443, icon: "bubble.left.and.bubble.right.fill"),
        GameServer(gameTitle: "Cloudflare Edge", regionName: "Anycast (Global)", host: "1.1.1.1", port: 443, icon: "cloud.fill")
    ]
}

struct GameServerResult: Identifiable {
    var id: String { server.id }
    let server: GameServer
    var samples: [Double?] = []
    var isTesting: Bool = false

    var avg: Double? {
        let v = samples.compactMap { $0 }
        guard !v.isEmpty else { return nil }
        return v.reduce(0, +) / Double(v.count)
    }
    var minMs: Double? { samples.compactMap { $0 }.min() }
    var maxMs: Double? { samples.compactMap { $0 }.max() }
    var jitter: Double? {
        let v = samples.compactMap { $0 }
        guard v.count > 1 else { return v.isEmpty ? nil : 0 }
        var sum = 0.0
        for i in 1..<v.count { sum += abs(v[i] - v[i - 1]) }
        return sum / Double(v.count - 1)
    }
    var lossPct: Double {
        guard !samples.isEmpty else { return 0 }
        return Double(samples.count - samples.compactMap { $0 }.count) / Double(samples.count) * 100
    }
}

struct PingReducerOption: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let provider: String
    let costType: String
    let protocolType: String
    let targetTestHost: String
    let targetPort: Int
    let summary: String
    let advantages: [String]
    let disadvantages: [String]
    let icon: String
    let baseScore: Int
}

struct ReducerResult: Identifiable {
    var id: String { option.id }
    let option: PingReducerOption
    var samples: [Double?] = []
    var siteReachable: Bool? = nil
    var isTesting: Bool = false

    var avg: Double? {
        let v = samples.compactMap { $0 }
        guard !v.isEmpty else { return nil }
        return v.reduce(0, +) / Double(v.count)
    }
    var minMs: Double? { samples.compactMap { $0 }.min() }
    var maxMs: Double? { samples.compactMap { $0 }.max() }
    var jitter: Double? {
        let v = samples.compactMap { $0 }
        guard v.count > 1 else { return v.isEmpty ? nil : 0 }
        var sum = 0.0
        for i in 1..<v.count { sum += abs(v[i] - v[i - 1]) }
        return sum / Double(v.count - 1)
    }
}

// MARK: - Color hex

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        let r, g, b: Double
        if s.count == 6 {
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
        } else {
            r = 1; g = 1; b = 1
        }
        self.init(red: r, green: g, blue: b)
    }
}
