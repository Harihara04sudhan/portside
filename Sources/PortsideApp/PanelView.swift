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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var query = ""
    @State private var expanded: String?

    init(initialExpanded: String? = nil) {
        _expanded = State(initialValue: initialExpanded)
    }
    @State private var openGroups: Set<String> = []
    @State private var showSystem = false
    /// The line the arrow keys are on: a listener's id, a folded group or the macOS section.
    @State private var selection: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            search
            Divider().opacity(0.6)
            if isSnapshot {
                content.padding(.bottom, 6)
            } else {
                // As tall as the list, up to 520 points, and never squeezed. On macOS 26 and 27
                // the menu bar window opens at the least height its content accepts, and a
                // scroll view on its own accepts none, so the panel opened without the list.
                ScrollViewReader { proxy in
                    ScrollView { content.padding(.bottom, 6) }
                        .onChange(of: selection) { _, line in
                            if let line { proxy.scrollTo(line) }
                        }
                }
                .frame(maxHeight: 520)
                .fixedSize(horizontal: false, vertical: true)
            }
            Divider().opacity(0.6)
            footer
        }
        .frame(width: 400)
        // The search field has the focus, so the arrow keys come here from it.
        .onKeyPress(.downArrow) { move(by: 1) }
        .onKeyPress(.upArrow) { move(by: -1) }
        .onChange(of: query) { selection = nil }
        .onAppear {
            monitor.panelOpen = true
            searchFocused = true
        }
        .onDisappear {
            monitor.panelOpen = false
            selection = nil
        }
    }

    // MARK: Header and search

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Portside").font(Style.title)
                Text(headline).font(Style.detail).foregroundStyle(.secondary)
            }
            Spacer()
            if let message = monitor.message {
                Text(message)
                    .font(Style.detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 220, alignment: .trailing)
                    .transition(.opacity)
            } else {
                status
            }
        }
        .padding(.horizontal, Style.gutter)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var headline: String {
        let summary = monitor.summary
        var parts = ["\(summary.total) listening"]
        if summary.devServers > 0 { parts.append("\(summary.devServers) dev \(summary.devServers == 1 ? "server" : "servers")") }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// The one thing to know at a glance: does anything need a look. Symbol and words, not colour alone.
    @ViewBuilder private var status: some View {
        let attention = monitor.attention.count
        if attention > 0 {
            let tint = riskColor(monitor.worstRisk)
            statusPill("\(attention) \(attention == 1 ? "needs" : "need") a look", riskSymbol(monitor.worstRisk), symbolTint: tint, text: Style.text(tint, contrast), fill: tint.opacity(0.16))
        } else if monitor.lastScan != nil {
            statusPill("No warnings", "checkmark.circle.fill", symbolTint: .green, text: .secondary, fill: Color.primary.opacity(0.06))
        }
    }

    private func statusPill(_ title: String, _ symbol: String, symbolTint: Color, text: Color, fill: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(symbolTint).accessibilityHidden(true)
            Text(title).foregroundStyle(text)
        }
        .font(Style.detail.weight(.semibold))
        .padding(.horizontal, 9)
        .frame(height: Style.controlHeight + 2)
        .background(fill, in: .capsule)
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(Style.prose).accessibilityHidden(true)
            if isSnapshot {
                Text("Port, app or project").foregroundStyle(.tertiary).font(.body)
                Spacer()
            } else {
                TextField("Port, app or project", text: $query)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .focused($searchFocused)
                    .onSubmit(openSingleMatch)
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.tertiary)
                        .help("Clear")
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: Style.cardRadius))
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    /// Enter acts on the line the arrow keys are on. Without one, a query that matches one
    /// port opens it in the browser, and otherwise the first match shows its details.
    private func openSingleMatch() {
        if let selection {
            activate(selection)
            return
        }
        let matches = Query.filter(monitor.listeners, query)
        if matches.count == 1, let only = matches.first, only.looksLikeHTTP { monitor.open(only) }
        else if let first = matches.first { expanded = first.id }
    }

    // MARK: Keyboard

    /// Keys for the lines that are not a listener.
    static let systemLine = "section:system"
    static func groupLine(_ label: String) -> String { "group:\(label)" }

    /// The lines the arrow keys step through, top to bottom, as the panel draws them: every
    /// listener row on screen, every folded group and the macOS section. Rows inside a closed
    /// group or a folded section are not on screen, so they are skipped.
    static func lines(_ listeners: [Listener], query: String, openGroups: Set<String>, showSystem: Bool,
                      isExpected: (Listener) -> Bool) -> [String] {
        let (attention, rest) = split(listeners, isExpected: isExpected)
        var lines = attention.map(\.id)
        for kind in Kind.allCases {
            let members = rest.filter { $0.kind == kind }
            if members.isEmpty { continue }
            var grouped: [String] {
                folds(members, query: query).flatMap { fold -> [String] in
                    switch fold {
                    case .rows(let items): items.map(\.id)
                    case .group(let label, let items): [groupLine(label)] + (openGroups.contains(label) ? items.map(\.id) : [])
                    }
                }
            }
            if kind == .system && query.isEmpty {
                lines.append(systemLine)
                if showSystem { lines += grouped }
            } else if kind == .devServer {
                lines += members.map(\.id)
            } else {
                lines += grouped
            }
        }
        return lines
    }

    private var lines: [String] {
        Self.lines(filtered, query: query, openGroups: openGroups, showSystem: showSystem, isExpected: monitor.isExpected)
    }

    /// Steps the selection, staying put at either end. The first press from nowhere lands on
    /// the first line going down, or the last going up.
    private func move(by step: Int) -> KeyPress.Result {
        let lines = self.lines
        guard !lines.isEmpty else { return .ignored }
        if let selection, let index = lines.firstIndex(of: selection) {
            self.selection = lines[min(max(index + step, 0), lines.count - 1)]
        } else {
            selection = step > 0 ? lines.first : lines.last
        }
        return .handled
    }

    /// Enter on a row shows or hides its details; on a fold it opens or closes it.
    private func activate(_ line: String) {
        if line == Self.systemLine {
            animate { showSystem.toggle() }
        } else if line.hasPrefix("group:") {
            let label = String(line.dropFirst("group:".count))
            animate {
                if openGroups.contains(label) { openGroups.remove(label) } else { openGroups.insert(label) }
            }
        } else {
            animate { expanded = expanded == line ? nil : line }
        }
    }

    /// Selected lines get the same faint fill as a line under the pointer.
    private func selectionFill(_ line: String) -> Color {
        Color.primary.opacity(selection == line ? 0.06 : 0)
    }

    // MARK: Sections

    private var filtered: [Listener] { Query.filter(monitor.listeners, query) }

    /// The listeners that need a look, then the rest.
    static func split(_ listeners: [Listener], isExpected: (Listener) -> Bool) -> (attention: [Listener], rest: [Listener]) {
        let attention = listeners.filter { $0.scope.isExposed && $0.risk >= .warning && !isExpected($0) }
        let rest = listeners.filter { item in !attention.contains { $0.id == item.id } }
        return (attention, rest)
    }

    enum Fold {
        case rows([Listener])
        case group(label: String, items: [Listener])
    }

    /// Three or more ports of the same service, app or macOS process fold into one group,
    /// unless a search is under way. The order follows the first port of each label.
    static func folds(_ members: [Listener], query: String) -> [Fold] {
        let order = members.reduce(into: [String]()) { if !$0.contains($1.label) { $0.append($1.label) } }
        return order.map { label in
            let items = members.filter { $0.label == label }
            return items.count >= 3 && query.isEmpty ? .group(label: label, items: items) : .rows(items)
        }
    }

    @ViewBuilder private var content: some View {
        let listeners = filtered
        if listeners.isEmpty {
            empty
        } else {
            let (attention, rest) = Self.split(listeners, isExpected: monitor.isExpected)
            VStack(alignment: .leading, spacing: 0) {
                if !attention.isEmpty {
                    let worst = attention.map(\.risk).max() ?? .warning
                    sectionTitle("Reachable from your network", count: attention.count, tint: Style.text(riskColor(worst), contrast))
                    VStack(spacing: 4) { ForEach(attention) { row($0, highlighted: true) } }
                }
                ForEach(Kind.allCases, id: \.self) { kind in
                    let members = rest.filter { $0.kind == kind }
                    if !members.isEmpty {
                        if kind == .system && query.isEmpty {
                            systemSection(members)
                        } else {
                            sectionTitle(kind.title, count: members.count)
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
                Image(systemName: "checkmark.circle").font(.title).foregroundStyle(.green).accessibilityHidden(true)
                Text("Port \(port) is free").font(Style.label)
            } else if monitor.lastScan == nil {
                ProgressView().controlSize(.small)
            } else {
                Text(query.isEmpty ? "Nothing is listening" : "Nothing matches").font(Style.prose).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private func sectionTitle(_ title: String, count: Int, tint: Color = .secondary) -> some View {
        sectionLabel(title, count: count)
            .foregroundStyle(tint)
            .padding(.horizontal, Style.gutter)
            .padding(.top, 14)
            .padding(.bottom, 5)
            .accessibilityAddTraits(.isHeader)
    }

    private func sectionLabel(_ title: String, count: Int) -> some View {
        HStack(spacing: 5) {
            Text(title)
            Text("\(count)").fontWeight(.regular).opacity(0.6).monospacedDigit()
            Spacer()
        }
        .font(Style.section)
    }

    /// macOS listeners start folded: they are expected, and there can be many.
    @ViewBuilder private func systemSection(_ members: [Listener]) -> some View {
        Button {
            animate { showSystem.toggle() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .rotationEffect(.degrees(showSystem ? 90 : 0))
                    .accessibilityHidden(true)
                sectionLabel(Kind.system.title, count: members.count)
            }
            .foregroundStyle(.secondary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(showSystem ? "Expanded" : "Collapsed")
        .padding(.horizontal, Style.gutter - Style.inset)
        .padding(.vertical, 3)
        .background(selectionFill(Self.systemLine), in: .rect(cornerRadius: Style.cardRadius, style: .continuous))
        .padding(.horizontal, Style.inset)
        .padding(.top, 11)
        .padding(.bottom, 2)
        .id(Self.systemLine)
        if showSystem { grouped(members) }
    }

    /// Three or more ports of the same service, app or macOS process fold into one row.
    @ViewBuilder private func grouped(_ members: [Listener]) -> some View {
        ForEach(Array(Self.folds(members, query: query).enumerated()), id: \.offset) { _, fold in
            switch fold {
            case .rows(let items): ForEach(items) { row($0) }
            case .group(let label, let items): groupRow(label: label, items: items)
            }
        }
    }

    private func groupRow(label: String, items: [Listener]) -> some View {
        let open = openGroups.contains(label)
        let processes = Set(items.map(\.pid)).count
        return VStack(spacing: 0) {
            Button {
                animate {
                    if open { openGroups.remove(label) } else { openGroups.insert(label) }
                }
            } label: {
                HStack(spacing: 10) {
                    // Sits in the port column, in the same chip, so the rows stay aligned.
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                        .frame(width: Style.portWidth, height: Style.controlHeight)
                        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: Style.chipRadius))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(label).font(Style.label).lineLimit(1)
                        Text("\(items.count) ports \u{00B7} \(processes) \(processes == 1 ? "process" : "processes")")
                            .font(Style.detail).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(selectionFill(Self.groupLine(label)), in: .rect(cornerRadius: Style.cardRadius, style: .continuous))
                .padding(.horizontal, Style.inset)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .id(Self.groupLine(label))
            if open { ForEach(items) { row($0, indent: true) } }
        }
    }

    private func row(_ listener: Listener, highlighted: Bool = false, indent: Bool = false) -> some View {
        ListenerRow(
            listener: listener,
            expanded: expanded == listener.id,
            highlighted: highlighted,
            indent: indent,
            selected: selection == listener.id,
            toggle: {
                animate { expanded = expanded == listener.id ? nil : listener.id }
            }
        )
        .id(listener.id)
    }

    /// Folding and unfolding is a short ease, or instant when the user has asked for less motion.
    private func animate(_ change: () -> Void) {
        if reduceMotion { change() } else { withAnimation(.easeOut(duration: 0.15), change) }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            firewallNote
            Spacer()
            if isSnapshot {
                Image(systemName: "arrow.clockwise").foregroundStyle(.secondary).frame(width: 24)
                Image(systemName: "gearshape").foregroundStyle(.secondary).frame(width: 24)
            } else {
                Button("Scan now", systemImage: "arrow.clockwise") { monitor.refresh() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(IconButtonStyle())
                    .help("Scan now")
                    .keyboardShortcut("r")
                settingsMenu
            }
        }
        .font(Style.detail)
        .padding(.leading, Style.gutter)
        .padding(.trailing, 10)
        .padding(.vertical, 7)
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
            Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.secondary)
    }
}
