import AppKit
import PortCore
import PortProbe
import SwiftUI

/// Draws the panel into a PNG without opening a window: `PortsideApp --snapshot out.png`.
/// Uses made-up sample listeners unless `--real` is passed, so screenshots never show
/// what is running on the machine that made them.
@MainActor
enum Snapshot {
    static func render(to path: String, dark: Bool, real: Bool) -> Int32 {
        _ = NSApplication.shared
        let monitor = real ? Monitor(sample: Probe.listeners()) : Monitor(sample: sample(), firewallOn: true)
        let expanded = real ? nil : monitor.listeners.first?.id
        let view = PanelView(initialExpanded: expanded)
            .environment(monitor)
            .environment(\.isSnapshot, true)
            .background(dark ? Color(white: 0.13) : Color(white: 0.97))
            .environment(\.colorScheme, dark ? .dark : .light)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("could not render\n".utf8))
            return 1
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            print("wrote \(path) (\(Int(image.size.width))x\(Int(image.size.height)) points)")
            return 0
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            return 1
        }
    }

    /// A believable afternoon on a developer's Mac. Every name here is invented.
    static func sample() -> [Listener] {
        let now = UInt64(Date().timeIntervalSince1970 * 1_000_000)
        func started(_ minutes: Double) -> UInt64 { now - UInt64(minutes * 60 * 1_000_000) }
        func process(_ name: String, _ pid: Int32, _ args: [String], cwd: String?, minutes: Double, mb: UInt64, path: String? = nil) -> ProcessFacts {
            ProcessFacts(pid: pid, uid: getuid(), name: name, executablePath: path, arguments: args,
                         workingDirectory: cwd, startMicros: started(minutes), residentBytes: mb * 1_048_576)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let code = home + "/code"
        return [
            Assemble.make(pid: 4120, port: 8888, addresses: ["0.0.0.0"],
                          process: process("python3.12", 4120, ["python3.12", "-m", "jupyter", "lab", "--ip=0.0.0.0", "--no-browser"], cwd: code + "/churn-model", minutes: 52, mb: 212),
                          project: Project(name: "churn-model", path: code + "/churn-model")),
            Assemble.make(pid: 3981, port: 5173, addresses: ["::1"],
                          process: process("node", 3981, ["node", code + "/atlas-web/node_modules/.bin/vite"], cwd: code + "/atlas-web", minutes: 134, mb: 184),
                          project: Project(name: "atlas-web", path: code + "/atlas-web")),
            Assemble.make(pid: 3977, port: 3000, addresses: ["::1"],
                          process: process("node", 3977, ["next-server (v15.2.4)"], cwd: code + "/storefront", minutes: 134, mb: 402),
                          project: Project(name: "storefront", path: code + "/storefront")),
            Assemble.make(pid: 4402, port: 8000, addresses: ["127.0.0.1"],
                          process: process("python3.12", 4402, ["python3.12", code + "/billing-api/.venv/bin/uvicorn", "app.main:app", "--reload"], cwd: code + "/billing-api", minutes: 9, mb: 96),
                          project: Project(name: "billing-api", path: code + "/billing-api")),
            Assemble.make(pid: 812, port: 5432, addresses: ["127.0.0.1", "::1"],
                          process: process("postgres", 812, ["/opt/homebrew/opt/postgresql@17/bin/postgres", "-D", "/opt/homebrew/var/postgresql@17"], cwd: nil, minutes: 4300, mb: 38, path: "/opt/homebrew/opt/postgresql@17/bin/postgres")),
            Assemble.make(pid: 815, port: 6379, addresses: ["127.0.0.1", "::1"],
                          process: process("redis-server", 815, ["/opt/homebrew/opt/redis/bin/redis-server 127.0.0.1:6379"], cwd: nil, minutes: 4300, mb: 12, path: "/opt/homebrew/opt/redis/bin/redis-server")),
            Assemble.make(pid: 1203, port: 11434, addresses: ["127.0.0.1"],
                          process: process("ollama", 1203, ["/Applications/Ollama.app/Contents/Resources/ollama", "serve"], cwd: nil, minutes: 1500, mb: 61, path: "/Applications/Ollama.app/Contents/Resources/ollama")),
        ] + (0..<4).map { index in
            Assemble.make(pid: 2210, port: UInt16(49611 + index), addresses: ["127.0.0.1"],
                          process: process("Code Helper (Plugin)", 2210, [], cwd: nil, minutes: 600, mb: 140,
                                           path: "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper (Plugin).app/Contents/MacOS/Code Helper (Plugin)"))
        } + [
            Assemble.make(pid: 640, port: 7000, addresses: ["0.0.0.0", "::"],
                          process: ProcessFacts(pid: 640, name: "ControlCenter", executablePath: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter")),
            Assemble.make(pid: 640, port: 5000, addresses: ["0.0.0.0", "::"],
                          process: ProcessFacts(pid: 640, name: "ControlCenter", executablePath: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter")),
        ]
    }
}
