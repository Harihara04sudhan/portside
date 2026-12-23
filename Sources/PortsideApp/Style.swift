import PortCore
import SwiftUI

/// The panel's shared look. Type, spacing and colour live here so rows, cards and buttons
/// stay consistent, and fonts are text styles rather than point sizes so they follow the system.
enum Style {
    // On macOS: headline and body are 13 points, callout 12, subheadline 11, caption2 10.
    static let title = Font.headline
    static let label = Font.body.weight(.medium)
    static let detail = Font.subheadline
    static let section = Font.subheadline.weight(.semibold)
    static let port = Font.system(.callout, design: .monospaced).weight(.semibold)
    static let badge = Font.caption2.weight(.semibold)
    static let prose = Font.callout
    static let code = Font.system(.subheadline, design: .monospaced)

    /// Panel edge to text.
    static let gutter: CGFloat = 14
    /// Panel edge to a row's background.
    static let inset: CGFloat = 6
    static let portWidth: CGFloat = 52
    static let controlHeight: CGFloat = 22
    static let cardRadius: CGFloat = 8
    static let chipRadius: CGFloat = 6

    /// Coloured text falls back to the primary colour when the user asks for more contrast.
    /// Symbols keep their colour, so the meaning is still there.
    static func text(_ tint: Color, _ contrast: ColorSchemeContrast) -> Color {
        contrast == .increased ? .primary : tint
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

/// The symbol that goes with a risk colour, so a warning never depends on colour alone.
func riskSymbol(_ risk: Risk) -> String {
    risk >= .warning ? "exclamationmark.triangle.fill" : "info.circle.fill"
}

/// The port number, set in a fixed-width chip so the eye can run down the column.
/// A tint colours the chip, never the digits, so the number stays easy to read.
struct PortChip: View {
    let port: UInt16
    var tint: Color?
    var dimmed = false

    var body: some View {
        Text(verbatim: String(port))
            .font(Style.port)
            .foregroundStyle(dimmed ? HierarchicalShapeStyle.secondary : .primary)
            .frame(width: Style.portWidth, height: Style.controlHeight)
            .background((tint ?? Color.primary).opacity(tint == nil ? 0.07 : 0.26), in: .rect(cornerRadius: Style.chipRadius))
    }
}

/// Marks a listener that other machines can reach. The symbol carries the meaning without the colour.
struct ReachBadge: View {
    let scope: Scope
    let tint: Color
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "wifi").imageScale(.small).foregroundStyle(tint)
            Text(scope == .all ? "Network" : "One network").foregroundStyle(Style.text(tint, contrast))
        }
        .font(Style.badge)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(tint.opacity(0.16), in: .capsule)
        .help(scope == .all ? "Listens on every network this Mac joins" : "Listens on one network interface")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(scope == .all ? "Reachable from every network" : "Reachable from one network")
    }
}

/// A small text button for the actions under a listener's details.
struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Pill(configuration: configuration) }

    private struct Pill: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(Style.detail.weight(.medium))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(height: Style.controlHeight)
                .background(Color.primary.opacity(configuration.isPressed ? 0.18 : hovering ? 0.12 : 0.08), in: .rect(cornerRadius: Style.chipRadius))
                .contentShape(.rect(cornerRadius: Style.chipRadius))
                .onHover { hovering = $0 }
        }
    }
}

/// A symbol-only button that lights up under the pointer.
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Icon(configuration: configuration) }

    private struct Icon: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(Style.prose)
                .foregroundStyle(hovering ? HierarchicalShapeStyle.primary : .secondary)
                .frame(width: 24, height: Style.controlHeight)
                .background(Color.primary.opacity(configuration.isPressed ? 0.18 : hovering ? 0.1 : 0), in: .rect(cornerRadius: 5))
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(.rect)
                .onHover { hovering = $0 }
        }
    }
}

/// A filled capsule for the one destructive action, stopping a process.
struct DangerButtonStyle: ButtonStyle {
    var strong = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Style.detail.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: Style.controlHeight - 2)
            .background(Color.red.opacity(configuration.isPressed ? 0.7 : strong ? 1 : 0.85), in: .capsule)
            .contentShape(.capsule)
    }
}
