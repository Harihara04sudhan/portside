import PortCore
import SwiftUI

struct ListenerRow: View {
    @Environment(Monitor.self) private var monitor
    @Environment(\.isSnapshot) private var isSnapshot
    let listener: Listener
    let expanded: Bool
    let highlighted: Bool
    let indent: Bool
    /// The arrow keys are on this row: it looks as it does under the pointer.
    var selected = false
    let toggle: () -> Void
    @State private var hovering = false
    @State private var confirmStop = false

    private let home = FileManager.default.homeDirectoryForCurrentUser.path

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summary
            if expanded { details }
        }
        .background(card)
        .padding(.horizontal, Style.inset)
        .onHover { hovering = $0 }
    }

    /// The colour that marks this listener's exposure, grey once the user has said it is expected.
    private var tint: Color {
        monitor.isExpected(listener) ? .secondary : riskColor(listener.risk == .none ? .notice : listener.risk)
    }

    /// A listener that needs a look keeps its tinted, outlined card whether or not it is open.
    @ViewBuilder private var card: some View {
        let shape = RoundedRectangle(cornerRadius: Style.cardRadius, style: .continuous)
        let lit = hovering || selected
        if highlighted {
            shape.fill(tint.opacity(lit ? 0.13 : 0.09))
                .overlay(shape.strokeBorder(tint.opacity(selected ? 0.6 : 0.32), lineWidth: 1))
        } else {
            shape.fill(Color.primary.opacity(expanded ? (selected ? 0.09 : 0.06) : selected ? 0.06 : hovering ? 0.045 : 0))
        }
    }

    // MARK: Summary line

    private var showActions: Bool { (hovering || expanded) && !isSnapshot }

    private var summary: some View {
        HStack(spacing: 6) {
            // A button, not a tap gesture, so the keyboard and VoiceOver can open a row too.
            Button(action: toggle) {
                HStack(spacing: 10) {
                    PortChip(port: listener.port, tint: highlighted ? tint : nil, dimmed: monitor.isStopping(listener))
                        .padding(.leading, indent ? 12 : 0)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(listener.label).font(Style.label).lineLimit(1)
                            if listener.scope.isExposed { ReachBadge(scope: listener.scope, tint: tint) }
                        }
                        Text(subtitle)
                            .font(Style.detail)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    if !showActions, let uptime = Format.uptime(since: listener.process?.startDate) {
                        Text(uptime)
                            .font(Style.detail.monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Running for \(uptime)")
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityHint("Shows details and actions")
            .accessibilityAddTraits(selected ? .isSelected : [])
            if showActions { actions }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private var subtitle: String {
        if monitor.isStopping(listener) {
            return monitor.isStubborn(listener) ? "Still running after SIGTERM" : "Stopping\u{2026}"
        }
        var parts: [String] = []
        if let project = listener.project { parts.append(project.name) }
        if listener.processName != listener.label { parts.append(listener.processName) }
        if let memory = Format.bytes(listener.process?.residentBytes) { parts.append(memory) }
        if parts.isEmpty { parts.append("pid \(listener.pid)") }
        return parts.joined(separator: " \u{00B7} ")
    }

    // MARK: Actions

    private var canStop: Bool {
        listener.kind != .system && listener.process?.uid == getuid() && listener.pid > 1
    }

    private var folder: String? { listener.project?.path ?? listener.process?.workingDirectory.flatMap { $0 == "/" ? nil : $0 } }

    private var actions: some View {
        HStack(spacing: 2) {
            if listener.looksLikeHTTP {
                iconButton("Open in browser", "safari", help: "Open http://localhost:\(listener.port)") { monitor.open(listener) }
            }
            iconButton("Copy address", "doc.on.doc", help: "Copy localhost:\(listener.port)") {
                monitor.copy("http://localhost:\(listener.port)", note: "Copied localhost:\(listener.port)")
            }
            if folder != nil {
                iconButton("Show in Finder", "folder", help: "Show the project in Finder") { monitor.reveal(listener) }
            }
            if canStop { stopButton }
        }
    }

    @ViewBuilder private var stopButton: some View {
        if monitor.isStubborn(listener) {
            Button("Force stop") { monitor.stop(listener, force: true) }
                .buttonStyle(DangerButtonStyle(strong: true))
                .help("Send SIGKILL")
        } else if confirmStop {
            Button("Stop") {
                confirmStop = false
                monitor.stop(listener)
            }
            .buttonStyle(DangerButtonStyle())
            .help("Send SIGTERM to \(listener.processName) (pid \(listener.pid))")
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { confirmStop = false }
            }
        } else {
            iconButton("Stop", "stop.circle", help: "Stop \(listener.processName)") { confirmStop = true }
                .disabled(monitor.isStopping(listener))
        }
    }

    /// The title is hidden but kept, so VoiceOver reads a name instead of a symbol.
    private func iconButton(_ title: String, _ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(IconButtonStyle())
            .help(help)
    }

    // MARK: Details

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if listener.scope.isExposed && !listener.riskReason.isEmpty { advice }
            if let command = Format.command(listener.process, home: home) {
                Text(command)
                    .font(Style.code)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: Style.chipRadius))
                    .accessibilityLabel("Command: \(command)")
            }
            facts
            buttons
        }
        .padding(.leading, 8 + (indent ? 12 : 0))
        .padding(.trailing, 8)
        .padding(.top, 4)
        .padding(.bottom, 10)
    }

    /// Why it matters, then what to do. The text stays in the primary colour so it is easy to
    /// read; the symbol and its colour carry the severity.
    private var advice: some View {
        VStack(alignment: .leading, spacing: 6) {
            adviceLine(riskSymbol(listener.risk), tint: tint, Text(listener.riskReason))
            if let fix = listener.fix {
                adviceLine("wrench.adjustable.fill", tint: .secondary, Text(inlineCode(fix)).textSelection(.enabled))
            }
        }
    }

    private func adviceLine(_ symbol: String, tint: Color, _ text: some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .font(Style.detail)
                .foregroundStyle(tint)
                .frame(width: 14)
                .accessibilityHidden(true)
            text
                .font(Style.prose)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var facts: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            fact("Listens on", listener.addresses.joined(separator: ", "))
            fact("Reach", Format.scope(listener.scope))
            fact("Process", "\(listener.processName), pid \(listener.pid)")
            if let path = folder { fact("Folder", Format.path(path, home: home)) }
            if let uptime = Format.uptime(since: listener.process?.startDate) { fact("Running", uptime) }
            if let lan = monitor.lanURL(listener) { fact("From a phone", lan) }
        }
        .font(Style.detail)
        .padding(.horizontal, 8)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
        }
    }

    /// With symbols when they fit, without when the row would overflow.
    private var buttons: some View {
        ViewThatFits(in: .horizontal) {
            buttonRow(symbols: true)
            buttonRow(symbols: false)
        }
    }

    private func buttonRow(symbols: Bool) -> some View {
        HStack(spacing: 6) {
            if let lan = monitor.lanURL(listener), listener.looksLikeHTTP {
                pill("Phone link", symbols ? "iphone" : nil, help: "Copy \(lan), which opens on a phone on the same Wi-Fi") { monitor.copy(lan, note: "Copied \(lan)") }
            }
            if let fix = listener.fix, listener.scope.isExposed, fix.contains("`") {
                pill("Copy fix", symbols ? "doc.on.doc" : nil, help: "Copy the fix as plain text") { monitor.copy(fix.replacingOccurrences(of: "`", with: ""), note: "Fix copied") }
            }
            if folder != nil {
                pill("Terminal", symbols ? "terminal" : nil, help: "Open Terminal in the project folder") { monitor.openTerminal(listener) }
            }
            if listener.scope.isExposed && listener.risk >= .warning {
                let expected = monitor.isExpected(listener)
                pill(expected ? "Warn again" : "Ignore", symbols ? (expected ? "bell" : "bell.slash") : nil,
                     help: expected ? "Flag this port again" : "This one is expected: stop flagging it in the menu bar and in notifications") { monitor.toggleExpected(listener) }
            }
        }
    }

    private func pill(_ title: String, _ symbol: String?, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).imageScale(.small).accessibilityHidden(true) }
                Text(title)
            }
        }
        .buttonStyle(PillButtonStyle())
        .help(help)
    }

    /// Markdown with its `inline code` set on a faint background, so a flag reads as one unit.
    private func inlineCode(_ text: String) -> AttributedString {
        guard var result = try? AttributedString(markdown: text) else { return AttributedString(text) }
        for run in result.runs where run.inlinePresentationIntent?.contains(.code) == true {
            result[run.range].swiftUI.font = Style.code
            result[run.range].swiftUI.backgroundColor = Color.primary.opacity(0.1)
        }
        return result
    }
}
