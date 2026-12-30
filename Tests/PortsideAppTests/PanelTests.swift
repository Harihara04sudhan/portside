import AppKit
import PortCore
import SwiftUI
import Testing
@testable import PortsideApp

/// The height of the live panel. `make snapshot` draws the panel without its scroll view, so the
/// screenshots cannot show what these check.
@Suite @MainActor struct PanelHeight {
    /// The least and the most height the panel accepts with this many dev servers in its list.
    private func heights(devServers count: Int) -> (least: CGFloat, most: CGFloat) {
        let listeners = (0..<count).map { index in
            let pid = Int32(4000 + index)
            let folder = "/Users/sam/code/app\(index)"
            return Assemble.make(
                pid: pid, port: UInt16(3000 + index), addresses: ["::1"],
                process: ProcessFacts(pid: pid, uid: 501, name: "node", executablePath: nil,
                                      arguments: ["node", folder + "/node_modules/.bin/vite"],
                                      workingDirectory: folder, startMicros: 1_700_000_000_000_000),
                project: Project(name: "app\(index)", path: folder))
        }
        let panel = NSHostingController(rootView: PanelView().environment(Monitor(sample: listeners)))
        return (panel.sizeThatFits(in: CGSize(width: 400, height: 0)).height,
                panel.sizeThatFits(in: CGSize(width: 400, height: 10_000)).height)
    }

    /// On macOS 26 and 27 the menu bar window opens at the least height the panel accepts. If
    /// the list can be squeezed, that height has no room for it, and the panel opens without
    /// its rows.
    @Test(arguments: [0, 1, 3, 12, 40])
    func acceptsOneHeightOnly(devServers: Int) {
        let (least, most) = heights(devServers: devServers)
        #expect(least == most)
    }

    @Test func growsWithTheList() {
        let one = heights(devServers: 1).least
        let three = heights(devServers: 3).least
        let twelve = heights(devServers: 12).least
        #expect(one < three)
        #expect(three < twelve)
    }

    /// Past 520 points the list scrolls instead of making the panel taller.
    @Test func stopsGrowingOnceTheListScrolls() {
        #expect(heights(devServers: 40).least == heights(devServers: 80).least)
    }
}

/// The lines the arrow keys step through, in the sample the screenshots use.
@Suite @MainActor struct KeyboardLines {
    private let sample = Assemble.sorted(Snapshot.sample())

    private func lines(query: String = "", openGroups: Set<String> = [], showSystem: Bool = false) -> [String] {
        PanelView.lines(Query.filter(sample, query), query: query, openGroups: openGroups,
                        showSystem: showSystem, isExpected: { _ in false })
    }

    /// Top to bottom as drawn: the exposed Jupyter first, then dev servers, services, the folded
    /// group of Visual Studio Code ports and the folded macOS section.
    @Test func followTheDrawnOrder() {
        #expect(lines() == [
            "4120:8888",
            "3977:3000", "3981:5173", "4402:8000",
            "812:5432", "815:6379", "1203:11434",
            PanelView.groupLine("Visual Studio Code"),
            PanelView.systemLine,
        ])
    }

    /// Opening a fold puts its rows straight after it.
    @Test func openFoldsShowTheirRows() throws {
        let open = lines(openGroups: ["Visual Studio Code"], showSystem: true)
        let group = try #require(open.firstIndex(of: PanelView.groupLine("Visual Studio Code")))
        #expect(Array(open[(group + 1)...(group + 4)]) == ["2210:49611", "2210:49612", "2210:49613", "2210:49614"])
        let system = try #require(open.firstIndex(of: PanelView.systemLine))
        #expect(Set(open[(system + 1)...]) == ["640:5000", "640:7000"])
    }

    /// While searching nothing is folded, so every match is a line of its own.
    @Test func searchUnfoldsEverything() {
        #expect(lines(query: "Visual") == ["2210:49611", "2210:49612", "2210:49613", "2210:49614"])
        #expect(lines(query: "ControlCenter").sorted() == ["640:5000", "640:7000"])
    }
}
