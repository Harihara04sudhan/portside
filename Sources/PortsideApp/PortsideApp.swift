import AppKit
import PortCore
import SwiftUI

@main
enum Entry {
    @MainActor static func main() {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
            exit(Snapshot.render(
                to: arguments[index + 1],
                dark: !arguments.contains("--light"),
                real: arguments.contains("--real")
            ))
        }
        PortsideApp.main()
    }
}

struct PortsideApp: App {
    @State private var monitor = Monitor()

    init() {
        // A menu bar app: no Dock icon, no main window. Info.plist says the same for the
        // bundled app; this covers `swift run`.
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environment(monitor)
        } label: {
            MenuLabel(monitor: monitor)
                .task { monitor.start() }
        }
        .menuBarExtraStyle(.window)
        // The window takes its height from the panel, in both directions. Left to itself it
        // grows with the list but stays tall when the list gets shorter (macOS 27).
        .windowResizability(.contentSize)
    }
}

struct MenuLabel: View {
    let monitor: Monitor

    var body: some View {
        let risk = monitor.worstRisk
        let count = monitor.summary.devServers
        HStack(spacing: 3) {
            Image(systemName: risk >= .warning ? "exclamationmark.triangle.fill" : "point.3.filled.connected.trianglepath.dotted")
            if monitor.showCount && count > 0 {
                Text(verbatim: "\(count)").monospacedDigit()
            }
        }
        .accessibilityLabel(accessibility(risk: risk, count: count))
    }

    private func accessibility(risk: Risk, count: Int) -> String {
        var text = "Portside, \(count) dev \(count == 1 ? "server" : "servers")"
        if risk >= .warning { text += ", something is reachable from your network" }
        return text
    }
}
