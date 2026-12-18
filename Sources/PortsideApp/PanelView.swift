import PortCore
import SwiftUI

/// True when the panel is drawn into an image, where AppKit-backed controls cannot render.
struct SnapshotKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var isSnapshot: Bool {
        get { self[SnapshotKey.self] }
        set { self[SnapshotKey.self] = newValue }
    }
}

struct PanelView: View {
    @Environment(Monitor.self) private var monitor
    @Environment(\.isSnapshot) private var isSnapshot
    @State private var query = ""
    @State private var expanded: String?

    init(initialExpanded: String? = nil) {
        _expanded = State(initialValue: initialExpanded)
    }
    @State private var openGroups: Set<String> = []
    @State private var showSystem = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            search
            Divider().opacity(0.6)
            if isSnapshot {
                content.padding(.bottom, 6)
            } else {
                ScrollView { content.padding(.bottom, 6) }
                    .frame(maxHeight: 520)
            }
            Divider().opacity(0.6)
            footer
        }
        .frame(width: 400)
        .onAppear {
            monitor.panelOpen = true
            searchFocused = true
        }
        .onDisappear { monitor.panelOpen = false }
    }

    // MARK: Header and search

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Portside").font(.system(size: 13, weight: .semibold))
                headline.font(.system(size: 11))
            }
            Spacer()
            if let message = monitor.message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 220, alignment: .trailing)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var headline: Text {
        let summary = monitor.summary
        var parts = ["\(summary.total) listening"]
        if summary.devServers > 0 { parts.append("\(summary.devServers) dev \(summary.devServers == 1 ? "server" : "servers")") }
        var text = Text(parts.joined(separator: " \u{00B7} ")).foregroundStyle(.secondary)
        let attention = monitor.attention.count
        if attention > 0 {
            text = text + Text(" \u{00B7} ").foregroundStyle(.secondary)
                + Text("\(attention) \(attention == 1 ? "needs" : "need") a look").foregroundStyle(riskColor(monitor.worstRisk)).fontWeight(.medium)
        }
        return text
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.tertiary).font(.system(size: 12))
            if isSnapshot {
                Text("Port, app or project").foregroundStyle(.tertiary).font(.system(size: 12))
                Spacer()
            } else {
                TextField("Port, app or project", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($searchFocused)
                    .onSubmit(openSingleMatch)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear")
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    /// Enter on a query that matches one port opens it.
    private func openSingleMatch() {
        let matches = Query.filter(monitor.listeners, query)
        if matches.count == 1, let only = matches.first, only.looksLikeHTTP { monitor.open(only) }
        else if let first = matches.first { expanded = first.id }
    }

    // MARK: Sections

    private var filtered: [Listener] { Query.filter(monitor.listeners, query) }

    @ViewBuilder private var content: some View {
        let listeners = filtered
        if listeners.isEmpty {
            empty
        } else {
            let attention = listeners.filter { $0.scope.isExposed && $0.risk >= .warning && !monitor.isExpected($0) }
            let rest = listeners.filter { item in !attention.contains { $0.id == item.id } }
            VStack(alignment: .leading, spacing: 0) {
                if !attention.isEmpty {
                    sectionTitle("Reachable from your network", tint: riskColor(attention.map(\.risk).max() ?? .warning))
                    ForEach(attention) { row($0, highlighted: true) }
                }
                ForEach(Kind.allCases, id: \.self) { kind in
                    let members = rest.filter { $0.kind == kind }
                    if !members.isEmpty {
                        if kind == .system && query.isEmpty {
                            systemSection(members)
                        } else {
                            sectionTitle(kind.title)
                            if kind == .devServer {
                                // Each dev server is its own thing, even when several run on node.
                                ForEach(members) { row($0) }
                            } else {
                                grouped(members)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var empty: some View {
        VStack(spacing: 6) {
            if let port = UInt16(query.trimmingCharacters(in: CharacterSet(charactersIn: " :"))) {
                Image(systemName: "checkmark.circle").font(.system(size: 22)).foregroundStyle(.green)
                Text("Port \(port) is free").font(.system(size: 12, weight: .medium))
            } else if monitor.lastScan == nil {
                ProgressView().controlSize(.small)
            } else {
                Text(query.isEmpty ? "Nothing is listening" : "Nothing matches").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private func sectionTitle(_ title: String, tint: Color = .secondary) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(tint)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }

    /// macOS listeners start folded: they are expected, and there can be many.
    @ViewBuilder private func systemSection(_ members: [Listener]) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { showSystem.toggle() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .rotationEffect(.degrees(showSystem ? 90 : 0))
                Text(Kind.system.title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                Text("\(members.count)").font(.system(size: 10)).foregroundStyle(.tertiary)
                Spacer()
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 4)
        if showSystem { grouped(members) }
    }

    /// Three or more ports of the same service, app or macOS process fold into one row.
    @ViewBuilder private func grouped(_ members: [Listener]) -> some View {
        let counts = Dictionary(grouping: members, by: \.label).mapValues(\.count)
        let order = members.reduce(into: [String]()) { if !$0.contains($1.label) { $0.append($1.label) } }
        ForEach(order, id: \.self) { label in
            let items = members.filter { $0.label == label }
            if (counts[label] ?? 0) >= 3 && query.isEmpty {
                groupRow(label: label, items: items)
            } else {
                ForEach(items) { row($0) }
            }
        }
    }

    private func groupRow(label: String, items: [Listener]) -> some View {
        let open = openGroups.contains(label)
        let processes = Set(items.map(\.pid)).count
        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    if open { openGroups.remove(label) } else { openGroups.insert(label) }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .frame(width: 46, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(label).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                        Text("\(items.count) ports \u{00B7} \(processes) \(processes == 1 ? "process" : "processes")")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open { ForEach(items) { row($0, indent: true) } }
        }
    }

    private func row(_ listener: Listener, highlighted: Bool = false, indent: Bool = false) -> some View {
        ListenerRow(
            listener: listener,
            expanded: expanded == listener.id,
            highlighted: highlighted,
            indent: indent,
            toggle: {
                withAnimation(.easeOut(duration: 0.15)) {
                    expanded = expanded == listener.id ? nil : listener.id
                }
            }
        )
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            firewallNote
            Spacer()
            if isSnapshot {
                Image(systemName: "gearshape").foregroundStyle(.secondary)
            } else {
                Button {
                    monitor.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Scan now")
                .keyboardShortcut("r")
                settingsMenu
            }
        }
        .font(.system(size: 11))
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    @ViewBuilder private var firewallNote: some View {
        switch monitor.firewallOn {
        case .some(true):
            Label("Firewall on", systemImage: "checkmark.shield").foregroundStyle(.secondary)
        case .some(false):
            Label("Firewall off", systemImage: "shield.slash")
                .foregroundStyle(monitor.summary.exposed > 0 ? Color.orange : Color.secondary)
                .help("The macOS firewall is off, so nothing stands between the network and these ports. Turn it on in System Settings, Network, Firewall.")
        case .none:
            EmptyView()
        }
    }

    private var settingsMenu: some View {
        @Bindable var monitor = monitor
        return Menu {
            Toggle("Notify when something becomes reachable", isOn: $monitor.notify)
            Toggle("Show dev server count in the menu bar", isOn: $monitor.showCount)
            if monitor.isBundled {
                Toggle("Launch at login", isOn: Binding(get: { monitor.launchAtLogin }, set: { monitor.launchAtLogin = $0 }))
            }
            Divider()
            Button("Copy report as Markdown") { monitor.copy(monitor.report(), note: "Report copied") }
            Divider()
            Button("Quit Portside") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.secondary)
    }
}

func riskColor(_ risk: Risk) -> Color {
    switch risk {
    case .high: .red
    case .warning: .orange
    case .notice: .secondary
    case .none: .secondary
    }
}
