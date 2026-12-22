import SwiftUI
import WebKit
import AppKit

// MARK: - Custom tab page (embedded website or notes)

struct CustomTabView: View {
    let tabID: UUID
    @EnvironmentObject var vm: AppViewModel
    @EnvironmentObject var settings: SettingsStore
    @State private var reloadToken = 0

    private var tab: CustomTab? { settings.customTab(tabID) }

    var body: some View {
        Group {
            if let tab {
                VStack(alignment: .leading, spacing: 14) {
                    header(tab)
                    switch tab.kind {
                    case .website:
                        websiteBody(tab)
                    case .notes:
                        notesBody(tab)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                EmptyHint(icon: "questionmark.folder", title: "Tab not found", message: "This custom tab was deleted. Pick another tab on the left.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func header(_ tab: CustomTab) -> some View {
        let tint = Color(hex: tab.colorHex)
        return TabHeader(
            title: tab.title,
            subtitle: tab.kind == .website
                ? "Custom web tab · \(tab.urlString.isEmpty ? "No address yet" : tab.urlString)"
                : "Custom notes tab · saved on this Mac",
            icon: tab.icon,
            tint: tint,
            trailing: AnyView(
                HStack(spacing: 8) {
                    Pill(text: "CUSTOM \(tab.kind.rawValue.uppercased())", color: tint, icon: "square.dashed", compact: true)
                    if tab.kind == .website {
                        Button {
                            reloadToken += 1
                        } label: {
                            Label("Reload", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(SecondaryButtonStyle(tint: Theme.accent))
                        if let url = normalizedURL(tab.urlString) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Label("Open in Browser", systemImage: "safari")
                            }
                            .buttonStyle(SecondaryButtonStyle(tint: Theme.green))
                        }
                    }
                    Button {
                        settings.editorRequest = CustomTabEditorRequest(tab: tab, isNew: false)
                    } label: {
                        Label("Edit Tab", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: tint))
                }
            )
        )
    }

    @ViewBuilder
    private func websiteBody(_ tab: CustomTab) -> some View {
        if let url = normalizedURL(tab.urlString) {
            WebTabView(url: url, reloadToken: reloadToken)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.strokeHi, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.3), radius: 16, y: 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 12) {
                EmptyHint(icon: "globe", title: "No website address", message: "Open the tab editor and add a URL to load a website inside PingPulse.")
                Button {
                    settings.editorRequest = CustomTabEditorRequest(tab: tab, isNew: false)
                } label: {
                    Label("Edit Tab", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(PrimaryButtonStyle(tint: Color(hex: tab.colorHex)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .panel(padding: 24, radius: 20)
        }
    }

    private func notesBody(_ tab: CustomTab) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: Binding(
                get: { settings.customTab(tabID)?.note ?? "" },
                set: { settings.updateNote(for: tabID, note: $0) }
            ))
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(Theme.text)
            .scrollContentBackground(.hidden)
            .padding(12)
            .background(Theme.bgDeep.opacity(0.55), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text("Notes save automatically in this custom tab.")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.faint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panel(padding: 14, radius: 18, glow: Color(hex: tab.colorHex))
    }

    private func normalizedURL(_ raw: String) -> URL? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let s = t.contains("://") ? t : "https://" + t
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else { return nil }
        return url
    }
}

struct WebTabView: NSViewRepresentable {
    let url: URL
    let reloadToken: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        context.coordinator.lastURL = url
        context.coordinator.lastToken = reloadToken
        web.load(URLRequest(url: url))
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        if context.coordinator.lastURL != url {
            context.coordinator.lastURL = url
            web.load(URLRequest(url: url))
        } else if context.coordinator.lastToken != reloadToken {
            context.coordinator.lastToken = reloadToken
            web.reload()
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastURL: URL?
        var lastToken = 0
    }
}

// MARK: - Custom tab editor sheet

struct CustomTabEditorSheet: View {
    @EnvironmentObject var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var tab: CustomTab
    @State private var collectionID: String = ""
    let isNew: Bool

    private let icons = ["globe", "star.fill", "bookmark.fill", "note.text", "play.rectangle.fill", "music.note", "newspaper.fill", "gamecontroller.fill", "sparkles", "briefcase.fill", "graduationcap.fill", "cart.fill", "terminal.fill", "heart.fill", "flame.fill", "bolt.fill"]
    private let colors = ["#3B82F6", "#14B8A6", "#22C55E", "#F97316", "#EF4444", "#EC4899", "#8B5CF6", "#EAB308", "#94A3B8"]

    init(tab: CustomTab, isNew: Bool) {
        _tab = State(initialValue: tab)
        self.isNew = isNew
    }

    private var tint: Color { Color(hex: tab.colorHex) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.18)).frame(width: 36, height: 36)
                    Image(systemName: tab.icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(isNew ? "New Custom Tab" : "Edit Custom Tab")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text("Make your own tab with a website or a notes page.")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.subtext)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(Theme.faint)
                }
                .buttonStyle(.plain)
            }

            field("Title") {
                TextField("My tab", text: $tab.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, design: .rounded))
                    .padding(9)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            field("Type") {
                Picker("", selection: $tab.kind) {
                    ForEach(CustomTabKind.allCases) { k in
                        Text(k == .website ? "Website" : "Notes").tag(k)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if tab.kind == .website {
                field("Website URL") {
                    TextField("https://example.com", text: $tab.urlString)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .monospaced))
                        .padding(9)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            } else {
                field("Notes") {
                    TextEditor(text: $tab.note)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(Theme.bgDeep.opacity(0.6), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .frame(height: 120)
                }
            }

            field("Icon") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                    ForEach(icons, id: \.self) { ic in
                        Button {
                            tab.icon = ic
                        } label: {
                            Image(systemName: ic)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(tab.icon == ic ? tint : Theme.subtext)
                                .frame(width: 30, height: 30)
                                .background(tab.icon == ic ? tint.opacity(0.18) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(tab.icon == ic ? tint.opacity(0.5) : Color.clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            field("Color") {
                HStack(spacing: 9) {
                    ForEach(colors, id: \.self) { hex in
                        Button {
                            tab.colorHex = hex
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().stroke(Color.white, lineWidth: tab.colorHex == hex ? 2 : 0))
                                .padding(2)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if isNew {
                field("Add to collection") {
                    Picker("", selection: $collectionID) {
                        Text("Last collection").tag("")
                        ForEach(settings.layout) { c in
                            Text(c.name).tag(c.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }

            HStack(spacing: 10) {
                if !isNew {
                    Button {
                        settings.deleteCustomTab(tab.id)
                        dismiss()
                    } label: {
                        Label("Delete Tab", systemImage: "trash")
                    }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.red))
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(SecondaryButtonStyle(tint: Theme.subtext))
                Button(isNew ? "Create Tab" : "Save") {
                    save()
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle(tint: tint))
                .disabled(tab.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 480)
        .background(Theme.bg)
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(Theme.faint)
            content()
        }
    }

    private func save() {
        var t = tab
        t.title = t.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.kind == .website {
            var u = t.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
            if !u.isEmpty && !u.contains("://") { u = "https://" + u }
            t.urlString = u
        }
        if isNew {
            settings.addCustomTab(t, toCollection: collectionID.isEmpty ? nil : collectionID)
        } else {
            settings.updateCustomTab(t)
        }
    }
}
