// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Portside",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "portside", targets: ["PortsideCLI"]),
        .executable(name: "PortsideApp", targets: ["PortsideApp"]),
    ],
    targets: [
        // Pure rules: what a listener is, who it belongs to, how exposed it is and how to fix it.
        // No system calls, so every rule is testable with plain values.
        .target(name: "PortCore"),
        // Reads the machine: libproc for sockets and processes, netstat for what libproc may not see.
        .target(name: "PortProbe", dependencies: ["PortCore"]),
        .executableTarget(name: "PortsideCLI", dependencies: ["PortCore", "PortProbe"]),
        .executableTarget(name: "PortsideApp", dependencies: ["PortCore", "PortProbe"]),
        .testTarget(name: "PortCoreTests", dependencies: ["PortCore"]),
        .testTarget(name: "PortProbeTests", dependencies: ["PortCore", "PortProbe"]),
        .testTarget(name: "PortsideAppTests", dependencies: ["PortCore", "PortsideApp"]),
    ]
)
