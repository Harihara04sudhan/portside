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
