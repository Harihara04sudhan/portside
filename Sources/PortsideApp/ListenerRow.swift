import PortCore
import SwiftUI

struct ListenerRow: View {
    @Environment(Monitor.self) private var monitor
    @Environment(\.isSnapshot) private var isSnapshot
    let listener: Listener
    let expanded: Bool
    let highlighted: Bool
    let indent: Bool
    let toggle: () -> Void
    @State private var hovering = false
    @State private var confirmStop = false

    private let home = FileManager.default.homeDirectoryForCurrentUser.path

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summary
            if expanded { details }
        }
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(background)
                .padding(.horizontal, 6)
        )
        .onHover { hovering = $0 }
    }

    private var background: Color {
        if expanded { return Color.primary.opacity(0.07) }
        if hovering { return Color.primary.opacity(0.045) }
        if highlighted { return riskColor(listener.risk).opacity(0.08) }
        return .clear
    }

    // MARK: Summary line

    private var summary: some View {
        HStack(spacing: 10) {
            Text(verbatim: String(listener.port))
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(monitor.isStopping(listener) ? Color.secondary : Color.primary)
                .frame(width: 46, alignment: .leading)
                .padding(.leading, indent ? 12 : 0)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(listener.label).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    if listener.scope.isExposed { reachBadge }
                }
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
    }

    private var reachBadge: some View {
        let tint = monitor.isExpected(listener) ? Color.secondary : riskColor(listener.risk == .none ? .notice : listener.risk)
        return Text(listener.scope == .all ? "network" : "one network")
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().strokeBorder(tint.opacity(0.55), lineWidth: 0.8))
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

    @ViewBuilder private var trailing: some View {
        if (hovering || expanded) && !isSnapshot {
            actions
        } else if let uptime = Format.uptime(since: listener.process?.startDate) {
            Text(uptime)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: Actions

    private var canStop: Bool {
        listener.kind != .system && listener.process?.uid == getuid() && listener.pid > 1
    }

    private var folder: String? { listener.project?.path ?? listener.process?.workingDirectory.flatMap { $0 == "/" ? nil : $0 } }

    private var actions: some View {
        HStack(spacing: 2) {
            if listener.looksLikeHTTP {
                iconButton("safari", help: "Open http://localhost:\(listener.port)") { monitor.open(listener) }
            }
            iconButton("doc.on.doc", help: "Copy localhost:\(listener.port)") {
                monitor.copy("http://localhost:\(listener.port)", note: "Copied localhost:\(listener.port)")
            }
            if folder != nil {
                iconButton("folder", help: "Show the project in Finder") { monitor.reveal(listener) }
            }
            if canStop { stopButton }
        }
    }

    @ViewBuilder private var stopButton: some View {
        if monitor.isStubborn(listener) {
            Button("Force stop") { monitor.stop(listener, force: true) }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Color.red))
                .help("Send SIGKILL")
        } else if confirmStop {
            Button("Stop") {
                confirmStop = false
                monitor.stop(listener)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(Color.red.opacity(0.85)))
            .help("Send SIGTERM to \(listener.processName) (pid \(listener.pid))")
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { confirmStop = false }
            }
        } else {
            iconButton("stop.circle", help: "Stop \(listener.processName)") { confirmStop = true }
                .disabled(monitor.isStopping(listener))
        }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
    }

    // MARK: Details

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            if listener.scope.isExposed && !listener.riskReason.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(listener.riskReason)
                        .font(.system(size: 11.5))
                        .foregroundStyle(monitor.isExpected(listener) ? Color.secondary : riskColor(listener.risk == .none ? .notice : listener.risk))
                        .fixedSize(horizontal: false, vertical: true)
                    if let fix = listener.fix {
                        Text(markdown(fix))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
            if let command = Format.command(listener.process, home: home) {
                Text(command)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            facts
            buttons
        }
        .padding(.leading, 70 + (indent ? 12 : 0))
        .padding(.trailing, 14)
        .padding(.bottom, 10)
        .padding(.top, 2)
    }

    private var facts: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 3) {
            fact("Listens on", listener.addresses.joined(separator: ", "))
            fact("Reach", Format.scope(listener.scope))
            fact("Process", "\(listener.processName), pid \(listener.pid)")
            if let path = folder { fact("Folder", Format.path(path, home: home)) }
            if let uptime = Format.uptime(since: listener.process?.startDate) { fact("Running", uptime) }
            if let lan = monitor.lanURL(listener) { fact("From a phone", lan) }
        }
        .font(.system(size: 11))
    }

    private func fact(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.tertiary)
            Text(value).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            if let lan = monitor.lanURL(listener), listener.looksLikeHTTP {
                smallButton("Phone link", help: "Copy \(lan), which opens on a phone on the same Wi-Fi") { monitor.copy(lan, note: "Copied \(lan)") }
            }
            if let fix = listener.fix, listener.scope.isExposed, fix.contains("`") {
                smallButton("Copy fix", help: "Copy the fix as plain text") { monitor.copy(fix.replacingOccurrences(of: "`", with: ""), note: "Fix copied") }
            }
            if folder != nil {
                smallButton("Terminal", help: "Open Terminal in the project folder") { monitor.openTerminal(listener) }
            }
            if listener.scope.isExposed && listener.risk >= .warning {
                smallButton(monitor.isExpected(listener) ? "Warn again" : "Ignore", help: monitor.isExpected(listener) ? "Flag this port again" : "This one is expected: stop flagging it in the menu bar and in notifications") { monitor.toggleExpected(listener) }
            }
        }
    }

    private func smallButton(_ title: String, help: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .fixedSize()
            .help(help)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }
}
