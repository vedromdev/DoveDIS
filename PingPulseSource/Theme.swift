import SwiftUI

// MARK: - Themes

enum BgStyle: String, Codable {
    case aurora
    case mesh
    case grid
    case solid
}

struct ThemePalette: Identifiable, Hashable {
    let id: String
    let name: String
    let tagline: String
    let category: String   // "Unique", "Simple Color", "Simple"
    let bgDeepHex: String
    let bgHex: String
    let sidebarHex: String
    let cardHex: String
    let cardHiHex: String
    let textHex: String
    let subtextHex: String
    let faintHex: String
    let accentHex: String
    let purpleHex: String
    let pinkHex: String
    let greenHex: String
    let yellowHex: String
    let orangeHex: String
    let redHex: String
    let glowAHex: String
    let glowBHex: String
    let style: BgStyle
}

enum ThemeCatalog {
    // Neutral bases used by the simple themes.
    private static let neutral = (deep: "#08090C", bg: "#0C0E13", side: "#11141A", card: "#161A22", cardHi: "#1D222C", text: "#F1F3F7", sub: "#A3ABBA", faint: "#687083")

    static let all: [ThemePalette] = [
        // ---------- Unique themes ----------
        ThemePalette(id: "neon-night", name: "Neon Night", tagline: "The original cyan and violet glow.", category: "Unique",
                     bgDeepHex: "#05060C", bgHex: "#080A12", sidebarHex: "#0C0F19", cardHex: "#111623", cardHiHex: "#171D2D",
                     textHex: "#ECF2FF", subtextHex: "#919FBF", faintHex: "#616F8B",
                     accentHex: "#40C7FF", purpleHex: "#9D79FF", pinkHex: "#FF61A3", greenHex: "#40DE8F", yellowHex: "#FFC947", orangeHex: "#FF9142", redHex: "#FF5C6B",
                     glowAHex: "#40C7FF", glowBHex: "#9D79FF", style: .aurora),
        ThemePalette(id: "midnight-aurora", name: "Midnight Aurora", tagline: "Polar green light over a cold sea.", category: "Unique",
                     bgDeepHex: "#020D0B", bgHex: "#041512", sidebarHex: "#06201C", cardHex: "#0A2923", cardHiHex: "#0E352D",
                     textHex: "#E8FFF8", subtextHex: "#8DC2B4", faintHex: "#5B857A",
                     accentHex: "#2DE2B5", purpleHex: "#7C6CFF", pinkHex: "#FF5D9E", greenHex: "#52F29B", yellowHex: "#F5E36B", orangeHex: "#FF9D5C", redHex: "#FF5C6C",
                     glowAHex: "#2DE2B5", glowBHex: "#3C7DFF", style: .aurora),
        ThemePalette(id: "cyber-sunset", name: "Cyber Sunset", tagline: "Hot pink and electric teal after dark.", category: "Unique",
                     bgDeepHex: "#0A0414", bgHex: "#100722", sidebarHex: "#160B2E", cardHex: "#1E103D", cardHiHex: "#27154D",
                     textHex: "#FFF0FB", subtextHex: "#C79BD8", faintHex: "#8B6B9E",
                     accentHex: "#FF3EA5", purpleHex: "#9D5CFF", pinkHex: "#FF3EA5", greenHex: "#3DF5C0", yellowHex: "#FFE04B", orangeHex: "#FF8A3D", redHex: "#FF3355",
                     glowAHex: "#FF3EA5", glowBHex: "#00E5FF", style: .mesh),
        ThemePalette(id: "royal-gold", name: "Royal Gold", tagline: "Black velvet with warm gold trim.", category: "Unique",
                     bgDeepHex: "#080603", bgHex: "#0F0C07", sidebarHex: "#16110A", cardHex: "#1D170D", cardHiHex: "#261E12",
                     textHex: "#FFF8E7", subtextHex: "#C4B185", faintHex: "#8A7A57",
                     accentHex: "#F2C14E", purpleHex: "#B08CFF", pinkHex: "#FF7A9E", greenHex: "#8FD98A", yellowHex: "#F2C14E", orangeHex: "#E48A3A", redHex: "#FF6B6B",
                     glowAHex: "#F2C14E", glowBHex: "#6B4EFF", style: .aurora),
        ThemePalette(id: "ember-forge", name: "Ember Forge", tagline: "Molten orange on smoked oak.", category: "Unique",
                     bgDeepHex: "#0D0605", bgHex: "#150B08", sidebarHex: "#1D100C", cardHex: "#261611", cardHiHex: "#301D16",
                     textHex: "#FFEFE5", subtextHex: "#D4A28C", faintHex: "#966E5D",
                     accentHex: "#FF7A3D", purpleHex: "#C77DFF", pinkHex: "#FF5C8A", greenHex: "#9BD65C", yellowHex: "#FFC857", orangeHex: "#FF7A3D", redHex: "#FF4D4D",
                     glowAHex: "#FF6A2B", glowBHex: "#FF2E63", style: .mesh),
        ThemePalette(id: "sakura-dusk", name: "Sakura Dusk", tagline: "Soft blossom light on plum night.", category: "Unique",
                     bgDeepHex: "#0E070E", bgHex: "#170D17", sidebarHex: "#201320", cardHex: "#2A1A2A", cardHiHex: "#352035",
                     textHex: "#FFEFF8", subtextHex: "#CFA3C6", faintHex: "#94708D",
                     accentHex: "#FF8FC7", purpleHex: "#B58CFF", pinkHex: "#FF8FC7", greenHex: "#7FE0B0", yellowHex: "#FFD98A", orangeHex: "#FFA36B", redHex: "#FF6B8A",
                     glowAHex: "#FF8FC7", glowBHex: "#8F7CFF", style: .aurora),
        ThemePalette(id: "ocean-deep", name: "Ocean Deep", tagline: "Clear blue water far below the surface.", category: "Unique",
                     bgDeepHex: "#020C16", bgHex: "#041524", sidebarHex: "#072033", cardHex: "#0A2B45", cardHiHex: "#0E3655",
                     textHex: "#E6F6FF", subtextHex: "#8FB8D4", faintHex: "#5C819C",
                     accentHex: "#35C5FF", purpleHex: "#7C8CFF", pinkHex: "#FF6FAE", greenHex: "#3EE6B0", yellowHex: "#FFD166", orangeHex: "#FF9F5A", redHex: "#FF5C7A",
                     glowAHex: "#35C5FF", glowBHex: "#1B6BFF", style: .mesh),
        ThemePalette(id: "terminal", name: "Green Terminal", tagline: "Phosphor green on pitch black.", category: "Unique",
                     bgDeepHex: "#010502", bgHex: "#030B06", sidebarHex: "#05130B", cardHex: "#081C11", cardHiHex: "#0B2617",
                     textHex: "#D8FFE6", subtextHex: "#77C795", faintHex: "#4B8A63",
                     accentHex: "#39FF88", purpleHex: "#22D3A6", pinkHex: "#6BFFB8", greenHex: "#39FF88", yellowHex: "#C6FF6B", orangeHex: "#FFD24A", redHex: "#FF6B6B",
                     glowAHex: "#39FF88", glowBHex: "#0A7A45", style: .grid),
        ThemePalette(id: "nordic-frost", name: "Nordic Frost", tagline: "Quiet Scandinavian blues and snow.", category: "Unique",
                     bgDeepHex: "#080D12", bgHex: "#0D141C", sidebarHex: "#121B26", cardHex: "#18232F", cardHiHex: "#1F2C3B",
                     textHex: "#ECEFF4", subtextHex: "#9DAEBF", faintHex: "#6C7D8F",
                     accentHex: "#88C0D0", purpleHex: "#B48EAD", pinkHex: "#D0879E", greenHex: "#A3BE8C", yellowHex: "#EBCB8B", orangeHex: "#D08770", redHex: "#BF616A",
                     glowAHex: "#88C0D0", glowBHex: "#5E81AC", style: .solid),
        ThemePalette(id: "deep-space", name: "Deep Space", tagline: "Violet nebula and distant starlight.", category: "Unique",
                     bgDeepHex: "#04030A", bgHex: "#080615", sidebarHex: "#0D0A21", cardHex: "#130E2C", cardHiHex: "#1A133A",
                     textHex: "#F1EDFF", subtextHex: "#ABA0D4", faintHex: "#756A9E",
                     accentHex: "#8B7CFF", purpleHex: "#B16CFF", pinkHex: "#FF6FD8", greenHex: "#4FE3C1", yellowHex: "#FFE066", orangeHex: "#FFA45C", redHex: "#FF5C7A",
                     glowAHex: "#8B7CFF", glowBHex: "#FF6FD8", style: .mesh),

        // ---------- Simple color themes ----------
        ThemePalette(id: "simple-blue", name: "Simple Blue", tagline: "Clean dark grey with one blue accent.", category: "Simple Color",
                     bgDeepHex: neutral.deep, bgHex: neutral.bg, sidebarHex: neutral.side, cardHex: neutral.card, cardHiHex: neutral.cardHi,
                     textHex: neutral.text, subtextHex: neutral.sub, faintHex: neutral.faint,
                     accentHex: "#3B82F6", purpleHex: "#6366F1", pinkHex: "#60A5FA", greenHex: "#38BDF8", yellowHex: "#93C5FD", orangeHex: "#F59E0B", redHex: "#EF4444",
                     glowAHex: "#3B82F6", glowBHex: "#1D4ED8", style: .solid),
        ThemePalette(id: "simple-teal", name: "Simple Teal", tagline: "Clean dark grey with one teal accent.", category: "Simple Color",
                     bgDeepHex: neutral.deep, bgHex: neutral.bg, sidebarHex: neutral.side, cardHex: neutral.card, cardHiHex: neutral.cardHi,
                     textHex: neutral.text, subtextHex: neutral.sub, faintHex: neutral.faint,
                     accentHex: "#14B8A6", purpleHex: "#0EA5E9", pinkHex: "#2DD4BF", greenHex: "#34D399", yellowHex: "#5EEAD4", orangeHex: "#F59E0B", redHex: "#EF4444",
                     glowAHex: "#14B8A6", glowBHex: "#0F766E", style: .solid),
        ThemePalette(id: "simple-purple", name: "Simple Purple", tagline: "Clean dark grey with one violet accent.", category: "Simple Color",
                     bgDeepHex: neutral.deep, bgHex: neutral.bg, sidebarHex: neutral.side, cardHex: neutral.card, cardHiHex: neutral.cardHi,
                     textHex: neutral.text, subtextHex: neutral.sub, faintHex: neutral.faint,
                     accentHex: "#8B5CF6", purpleHex: "#A855F7", pinkHex: "#C084FC", greenHex: "#34D399", yellowHex: "#FBBF24", orangeHex: "#FB923C", redHex: "#EF4444",
                     glowAHex: "#8B5CF6", glowBHex: "#6D28D9", style: .solid),
        ThemePalette(id: "simple-green", name: "Simple Green", tagline: "Clean dark grey with one leaf-green accent.", category: "Simple Color",
                     bgDeepHex: neutral.deep, bgHex: neutral.bg, sidebarHex: neutral.side, cardHex: neutral.card, cardHiHex: neutral.cardHi,
                     textHex: neutral.text, subtextHex: neutral.sub, faintHex: neutral.faint,
                     accentHex: "#22C55E", purpleHex: "#10B981", pinkHex: "#4ADE80", greenHex: "#22C55E", yellowHex: "#A3E635", orangeHex: "#F59E0B", redHex: "#EF4444",
                     glowAHex: "#22C55E", glowBHex: "#15803D", style: .solid),
        ThemePalette(id: "simple-orange", name: "Simple Orange", tagline: "Clean dark grey with one amber accent.", category: "Simple Color",
                     bgDeepHex: neutral.deep, bgHex: neutral.bg, sidebarHex: neutral.side, cardHex: neutral.card, cardHiHex: neutral.cardHi,
                     textHex: neutral.text, subtextHex: neutral.sub, faintHex: neutral.faint,
                     accentHex: "#F97316", purpleHex: "#FB923C", pinkHex: "#FDA4AF", greenHex: "#A3E635", yellowHex: "#FBBF24", orangeHex: "#F97316", redHex: "#EF4444",
                     glowAHex: "#F97316", glowBHex: "#C2410C", style: .solid),
        ThemePalette(id: "simple-pink", name: "Simple Pink", tagline: "Clean dark grey with one rose accent.", category: "Simple Color",
                     bgDeepHex: neutral.deep, bgHex: neutral.bg, sidebarHex: neutral.side, cardHex: neutral.card, cardHiHex: neutral.cardHi,
                     textHex: neutral.text, subtextHex: neutral.sub, faintHex: neutral.faint,
                     accentHex: "#EC4899", purpleHex: "#D946EF", pinkHex: "#F472B6", greenHex: "#34D399", yellowHex: "#FBBF24", orangeHex: "#FB923C", redHex: "#EF4444",
                     glowAHex: "#EC4899", glowBHex: "#BE185D", style: .solid),
        ThemePalette(id: "simple-red", name: "Simple Red", tagline: "Clean dark grey with one crimson accent.", category: "Simple Color",
                     bgDeepHex: neutral.deep, bgHex: neutral.bg, sidebarHex: neutral.side, cardHex: neutral.card, cardHiHex: neutral.cardHi,
                     textHex: neutral.text, subtextHex: neutral.sub, faintHex: neutral.faint,
                     accentHex: "#EF4444", purpleHex: "#F43F5E", pinkHex: "#FB7185", greenHex: "#34D399", yellowHex: "#FBBF24", orangeHex: "#FB923C", redHex: "#EF4444",
                     glowAHex: "#EF4444", glowBHex: "#991B1B", style: .solid),

        // ---------- Simple themes ----------
        ThemePalette(id: "simple-graphite", name: "Graphite", tagline: "Pure greyscale. No colour noise.", category: "Simple",
                     bgDeepHex: "#070708", bgHex: "#0B0B0D", sidebarHex: "#101013", cardHex: "#151518", cardHiHex: "#1C1C21",
                     textHex: "#F4F4F5", subtextHex: "#A1A1AA", faintHex: "#6B6B75",
                     accentHex: "#E4E4E7", purpleHex: "#C4C4CC", pinkHex: "#D4D4D8", greenHex: "#D4D4D8", yellowHex: "#E4E4E7", orangeHex: "#BDBDC7", redHex: "#FF6B6B",
                     glowAHex: "#9CA3AF", glowBHex: "#52525B", style: .solid),
        ThemePalette(id: "simple-charcoal", name: "Soft Charcoal", tagline: "Low-contrast charcoal for long sessions.", category: "Simple",
                     bgDeepHex: "#121417", bgHex: "#17191D", sidebarHex: "#1B1E23", cardHex: "#20242A", cardHiHex: "#282D34",
                     textHex: "#E8EAED", subtextHex: "#A6ADB8", faintHex: "#737B87",
                     accentHex: "#D5DAE1", purpleHex: "#AEB6C2", pinkHex: "#C9B8C4", greenHex: "#B9C9BD", yellowHex: "#D8CFB0", orangeHex: "#CFB8A6", redHex: "#E8868A",
                     glowAHex: "#8A94A6", glowBHex: "#4B5563", style: .solid),
        ThemePalette(id: "simple-slate", name: "Quiet Slate", tagline: "Blue-grey slate with soft sky accents.", category: "Simple",
                     bgDeepHex: "#0E1217", bgHex: "#141A21", sidebarHex: "#19212A", cardHex: "#1E2833", cardHiHex: "#25313E",
                     textHex: "#E9EEF5", subtextHex: "#9FB0C3", faintHex: "#6E7F92",
                     accentHex: "#7FB3E8", purpleHex: "#9AA7E8", pinkHex: "#D6A6C4", greenHex: "#8FC7B0", yellowHex: "#E0CF9A", orangeHex: "#E0AE8A", redHex: "#E58A92",
                     glowAHex: "#7FB3E8", glowBHex: "#3E5C7A", style: .solid)
    ]

    static func palette(id: String) -> ThemePalette {
        all.first(where: { $0.id == id }) ?? all[0]
    }

    static func categories() -> [String] {
        var out: [String] = []
        for p in all where !out.contains(p.category) { out.append(p.category) }
        return out
    }

    static func themes(in category: String) -> [ThemePalette] {
        all.filter { $0.category == category }
    }
}

// MARK: - Active theme (read by every view through Theme.xxx)

enum Theme {
    static var current: ThemePalette = ThemeCatalog.all[0]
    static var accentOverrideHex: String = ""
    static var glowEnabled: Bool = true

    static func apply(_ palette: ThemePalette, accentHex: String, glow: Bool) {
        current = palette
        accentOverrideHex = accentHex
        glowEnabled = glow
    }

    static var bg: Color { Color(hex: current.bgHex) }
    static var bgDeep: Color { Color(hex: current.bgDeepHex) }
    static var sidebar: Color { Color(hex: current.sidebarHex) }
    static var card: Color { Color(hex: current.cardHex) }
    static var cardHi: Color { Color(hex: current.cardHiHex) }
    static var stroke: Color { Color.white.opacity(0.075) }
    static var strokeHi: Color { Color.white.opacity(0.14) }
    static var text: Color { Color(hex: current.textHex) }
    static var secondaryText: Color { Color(hex: current.textHex).opacity(0.82) }
    static var subtext: Color { Color(hex: current.subtextHex) }
    static var faint: Color { Color(hex: current.faintHex) }

    static var accent: Color { accentOverrideHex.isEmpty ? Color(hex: current.accentHex) : Color(hex: accentOverrideHex) }
    static var purple: Color { Color(hex: current.purpleHex) }
    static var pink: Color { Color(hex: current.pinkHex) }
    static var green: Color { Color(hex: current.greenHex) }
    static var yellow: Color { Color(hex: current.yellowHex) }
    static var orange: Color { Color(hex: current.orangeHex) }
    static var red: Color { Color(hex: current.redHex) }

    static var glowA: Color { Color(hex: current.glowAHex) }
    static var glowB: Color { Color(hex: current.glowBHex) }

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, purple], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var purpleGradient: LinearGradient {
        LinearGradient(colors: [purple, pink], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var greenGradient: LinearGradient {
        LinearGradient(colors: [green, accent], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var warmGradient: LinearGradient {
        LinearGradient(colors: [orange, red], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

func latencyColor(_ ms: Double?) -> Color {
    guard let ms else { return Theme.faint }
    switch ms {
    case ..<25: return Theme.green
    case ..<60: return Color(red: 0.55, green: 0.90, blue: 0.42)
    case ..<100: return Theme.yellow
    case ..<180: return Theme.orange
    default: return Theme.red
    }
}

func latencyLabel(_ ms: Double?) -> String {
    guard let ms else { return "—" }
    if ms < 1 { return String(format: "%.2f ms", ms) }
    return String(format: "%.1f ms", ms)
}

struct PanelModifier: ViewModifier {
    var padding: CGFloat = 18
    var radius: CGFloat = 18
    var glow: Color = .clear

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.card.opacity(0.96), Theme.cardHi.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .stroke(LinearGradient(colors: [Theme.strokeHi, Theme.stroke], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    )
                    .shadow(color: glow.opacity(glow == .clear ? 0 : 0.28), radius: 18, x: 0, y: 8)
                    .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 8)
            )
    }
}

extension View {
    func panel(padding: CGFloat = 18, radius: CGFloat = 18, glow: Color = .clear) -> some View {
        modifier(PanelModifier(padding: padding, radius: radius, glow: glow))
    }
}

struct SectionHeader: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var tint: Color = Theme.accent

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct StatCard: View {
    let title: String
    let value: String
    var subtitle: String = ""
    let icon: String
    var color: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title.uppercased())
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(Theme.subtext)
                Spacer(minLength: 4)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 26, height: 26)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            Text(value)
                .font(.system(size: 23, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [color.opacity(0.13), Theme.card.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(color.opacity(0.20), lineWidth: 1))
        )
    }
}

struct Pill: View {
    let text: String
    var color: Color = Theme.accent
    var icon: String? = nil
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: compact ? 9 : 10, weight: .bold))
            }
            Text(text)
                .font(.system(size: compact ? 10 : 11, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, compact ? 3 : 4)
        .background(color.opacity(0.14), in: Capsule())
        .overlay(Capsule().stroke(color.opacity(0.28), lineWidth: 0.8))
    }
}

struct ScoreRing: View {
    let progress: Double
    let valueText: String
    var caption: String = ""
    var color: Color = Theme.accent
    var size: CGFloat = 132

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.14), lineWidth: 11)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(AngularGradient(colors: [color.opacity(0.55), color, color.opacity(0.85)], center: .center), style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.45), radius: 8)
            VStack(spacing: 2) {
                Text(valueText)
                    .font(.system(size: size * 0.25, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                if !caption.isEmpty {
                    Text(caption.uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.subtext)
                }
            }
            .padding(size * 0.14)
        }
        .frame(width: size, height: size)
    }
}

struct MiniSparkline: View {
    let values: [Double]
    var color: Color = Theme.accent
    var lineWidth: CGFloat = 2

    var body: some View {
        GeometryReader { geo in
            let vals = values.suffix(80)
            let maxV = max(vals.max() ?? 1, 1)
            let minV = min(vals.min() ?? 0, maxV * 0.5)
            let span = max(maxV - minV, 1)
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                if vals.count > 1 {
                    let pts = vals.enumerated().map { i, v in
                        CGPoint(x: w * CGFloat(i) / CGFloat(max(vals.count - 1, 1)), y: h - h * CGFloat((v - minV) / span) * 0.86 - h * 0.07)
                    }
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: h))
                        for pt in pts { p.addLine(to: pt) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: h))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.34), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    Path { p in
                        p.move(to: pts[0])
                        for pt in pts.dropFirst() { p.addLine(to: pt) }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
}

struct ProgressBar: View {
    let value: Double
    var color: Color = Theme.accent
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, min(1, value)) * geo.size.width)
                    .animation(.easeInOut(duration: 0.25), value: value)
            }
        }
        .frame(height: height)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent
    var fullWidth: Bool = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
            .foregroundStyle(enabled ? Color(red: 0.02, green: 0.05, blue: 0.10) : Theme.faint)
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(enabled ? AnyShapeStyle(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.72)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color.white.opacity(0.07)))
                    .shadow(color: enabled ? tint.opacity(0.3) : .clear, radius: 8, y: 3)
            )
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
            .foregroundStyle(enabled ? Theme.text : Theme.faint)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.13 : 0.065))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
            )
            .opacity(enabled ? 1 : 0.65)
    }
}

struct TinyActionButton: View {
    let icon: String
    var label: String? = nil
    var tint: Color = Theme.subtext
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                if let label {
                    Text(label).font(.system(size: 11.5, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(tint.opacity(0.22), lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    var tint: Color = Theme.accent
    var count: Int? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 11.5, weight: .semibold, design: .rounded))
                if let count {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background((isSelected ? Color.black.opacity(0.18) : Color.white.opacity(0.08)), in: Capsule())
                }
            }
            .foregroundStyle(isSelected ? Color(red: 0.02, green: 0.05, blue: 0.10) : Theme.subtext)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(isSelected ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.055)), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(isSelected ? 0 : 0.09), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct EmptyHint: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Theme.faint)
            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(Theme.subtext)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .padding(.horizontal, 20)
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    var valueColor: Color = Theme.text
    var mono: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.subtext)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: mono ? .monospaced : .rounded))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
                .lineLimit(2)
        }
    }
}

struct TabHeader: View {
    let title: String
    let subtitle: String
    let icon: String
    var tint: Color = Theme.accent
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 46, height: 46)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(tint.opacity(0.35), lineWidth: 1))
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(subtitle)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            if let trailing { trailing }
        }
    }
}

struct GlowBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.bgDeep, Theme.bg, Theme.bgDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
            if Theme.glowEnabled {
                switch Theme.current.style {
                case .aurora:
                    RadialGradient(colors: [Theme.glowA.opacity(0.16), .clear], center: .topTrailing, startRadius: 10, endRadius: 620)
                    RadialGradient(colors: [Theme.glowB.opacity(0.15), .clear], center: .bottomLeading, startRadius: 10, endRadius: 660)
                case .mesh:
                    RadialGradient(colors: [Theme.glowA.opacity(0.20), .clear], center: .topTrailing, startRadius: 10, endRadius: 560)
                    RadialGradient(colors: [Theme.glowB.opacity(0.17), .clear], center: .bottomLeading, startRadius: 10, endRadius: 600)
                    RadialGradient(colors: [Theme.accent.opacity(0.08), .clear], center: .center, startRadius: 10, endRadius: 520)
                case .grid:
                    RadialGradient(colors: [Theme.glowA.opacity(0.13), .clear], center: .top, startRadius: 10, endRadius: 640)
                    Canvas { ctx, size in
                        let step: CGFloat = 46
                        var path = Path()
                        var x: CGFloat = 0
                        while x <= size.width { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)); x += step }
                        var y: CGFloat = 0
                        while y <= size.height { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)); y += step }
                        ctx.stroke(path, with: .color(Theme.glowA.opacity(0.055)), lineWidth: 1)
                    }
                case .solid:
                    RadialGradient(colors: [Theme.glowA.opacity(0.08), .clear], center: .topTrailing, startRadius: 10, endRadius: 620)
                }
            }
        }
        .ignoresSafeArea()
    }
}
