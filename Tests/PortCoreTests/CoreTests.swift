import Foundation
import Testing
@testable import PortCore

let home = "/Users/sam"

func facts(
    _ name: String,
    pid: Int32 = 100,
    path: String? = nil,
    args: [String] = [],
    cwd: String? = nil,
    start: UInt64? = 1_700_000_000_000_000
) -> ProcessFacts {
    ProcessFacts(pid: pid, uid: 501, name: name, executablePath: path, arguments: args, workingDirectory: cwd, startMicros: start)
}

@Suite struct AddressScope {
    @Test(arguments: [
        ("127.0.0.1", Scope.loopback), ("127.0.1.1", .loopback), ("::1", .loopback),
        ("::ffff:127.0.0.1", .loopback), ("fe80::1%lo0", .interface), ("0.0.0.0", .all), ("::", .all),
        ("*", .all), ("192.168.1.20", .interface), ("10.0.0.5", .interface), ("2409:40f4::1", .interface),
    ])
    func scope(address: String, expected: Scope) {
        #expect(Address.scope(of: address) == expected)
    }

    @Test func widestWins() {
        #expect(Address.widest(["127.0.0.1", "::1"]) == .loopback)
        #expect(Address.widest(["127.0.0.1", "192.168.1.4"]) == .interface)
        #expect(Address.widest(["::1", "::"]) == .all)
        #expect(Address.widest([]) == .loopback)
    }
}

@Suite struct Classification {
    @Test func viteOnLoopbackIsAQuietDevServer() {
        let listener = Assemble.make(
            pid: 1, port: 5173, addresses: ["::1"],
            process: facts("node", path: "/opt/homebrew/bin/node", args: ["node", "/Users/sam/site/node_modules/.bin/vite"], cwd: "/Users/sam/site"),
            project: Project(name: "site", path: "/Users/sam/site")
        )
        #expect(listener.kind == .devServer)
        #expect(listener.label == "Vite")
        #expect(listener.scope == .loopback)
        #expect(listener.risk == .none)
        #expect(listener.riskReason.isEmpty)
        #expect(listener.project?.name == "site")
        #expect(listener.looksLikeHTTP)
    }

    @Test func viteWithHostIsAWarningWithAFix() {
        let listener = Assemble.make(
            pid: 1, port: 5173, addresses: ["0.0.0.0"],
            process: facts("node", args: ["node", "node_modules/vite/bin/vite.js", "--host"], cwd: "/Users/sam/site")
        )
        #expect(listener.risk == .warning)
        #expect(listener.fix?.contains("--host") == true)
        #expect(listener.riskReason.contains("network"))
    }

    @Test func nextShowsUpUnderItsProcessTitle() {
        let listener = Assemble.make(pid: 1, port: 3000, addresses: ["::"], process: facts("node", args: ["next-server (v15.1.0)"]))
        #expect(listener.label == "Next.js")
    }

    @Test(arguments: [
        (["python3", "-m", "http.server", "8000"], "http.server"),
        (["/usr/bin/python3", "/Users/sam/.venv/bin/jupyter-lab"], "Jupyter"),
        (["python3", "manage.py", "runserver", "0.0.0.0:8000"], "Django"),
        (["/Users/sam/.venv/bin/python", "/Users/sam/.venv/bin/uvicorn", "app:app", "--host", "0.0.0.0"], "Uvicorn"),
        (["ruby", "bin/rails", "server"], "Rails"),
        (["node", "/Users/sam/app/node_modules/.bin/astro", "dev"], "Astro"),
        (["streamlit", "run", "app.py"], "Streamlit"),
    ])
    func recognisesFrameworks(args: [String], label: String) {
        let listener = Assemble.make(pid: 1, port: 8000, addresses: ["127.0.0.1"], process: facts("python3", args: args))
        #expect(listener.label == label)
        #expect(listener.kind == .devServer)
    }

    @Test func jupyterOnTheNetworkIsHighRisk() {
        let listener = Assemble.make(pid: 1, port: 8888, addresses: ["0.0.0.0"], process: facts("python3", args: ["python3", "-m", "jupyter", "lab", "--ip=0.0.0.0"]))
        #expect(listener.label == "Jupyter")
        #expect(listener.risk == .high)
    }

    @Test func redisAndOllamaOnTheNetworkAreHighRisk() {
        let redis = Assemble.make(pid: 1, port: 6379, addresses: ["0.0.0.0", "::"], process: facts("redis-server", path: "/opt/homebrew/bin/redis-server", args: ["redis-server *:6379"]))
        #expect(redis.label == "Redis")
        #expect(redis.kind == .service)
        #expect(redis.risk == .high)
        #expect(redis.fix?.contains("bind 127.0.0.1") == true)

        let ollama = Assemble.make(pid: 2, port: 11434, addresses: ["*"], process: facts("ollama", path: "/Applications/Ollama.app/Contents/Resources/ollama"))
        #expect(ollama.label == "Ollama")
        #expect(ollama.risk == .high)
        #expect(ollama.looksLikeHTTP)
    }

    @Test func postgresOnLoopbackIsFine() {
        let listener = Assemble.make(pid: 1, port: 5432, addresses: ["127.0.0.1", "::1"], process: facts("postgres", path: "/opt/homebrew/opt/postgresql@16/bin/postgres"))
        #expect(listener.label == "PostgreSQL")
        #expect(listener.risk == .none)
    }

    @Test func dockerPublishedPortsAreFlagged() {
        let listener = Assemble.make(pid: 1, port: 8080, addresses: ["::"], process: facts("com.docker.backend", path: "/Applications/Docker.app/Contents/MacOS/com.docker.backend"))
        #expect(listener.label == "Docker container")
        #expect(listener.risk == .warning)
        #expect(listener.fix?.contains("127.0.0.1:HOST:CONTAINER") == true)
    }

    @Test func appsAreNamedAfterTheirBundle() {
        let listener = Assemble.make(pid: 1, port: 49600, addresses: ["127.0.0.1"], process: facts("Code Helper", path: "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper"))
        #expect(listener.kind == .app)
        #expect(listener.label == "Visual Studio Code")
    }

    @Test func remoteDesktopToolsAreAWarning() {
        let listener = Assemble.make(pid: 1, port: 7070, addresses: ["0.0.0.0"], process: facts("AnyDesk", path: "/Applications/AnyDesk.app/Contents/MacOS/AnyDesk"))
        #expect(listener.label == "AnyDesk")
        #expect(listener.risk == .warning)
    }

    @Test func airPlayIsANoticeWithSettingsAdvice() {
        let listener = Assemble.make(pid: 1, port: 7000, addresses: ["::"], process: facts("ControlCenter", path: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter"))
        #expect(listener.kind == .system)
        #expect(listener.label == "AirPlay Receiver")
        #expect(listener.risk == .notice)
        #expect(listener.fix?.contains("AirPlay Receiver") == true)
    }

    @Test func toolsRunningInAProjectAreNotDevServers() {
        let listener = Assemble.make(pid: 1, port: 49823, addresses: ["127.0.0.1"], process: facts("claude", path: "/Users/sam/.local/share/claude/versions/2.1.0", cwd: "/Users/sam/code/app"))
        #expect(listener.kind == .service)
    }

    @Test func binariesBuiltInTheProjectAreDevServers() {
        let cargo = Assemble.make(pid: 1, port: 8080, addresses: ["0.0.0.0"], process: facts("api", path: "/Users/sam/api/target/debug/api", cwd: "/Users/sam/api"))
        #expect(cargo.kind == .devServer)
        #expect(cargo.risk == .warning)
        let goRun = Assemble.make(pid: 2, port: 8081, addresses: ["127.0.0.1"], process: facts("main", path: "/private/var/folders/x/T/go-build123/b001/exe/main", cwd: "/Users/sam/svc"))
        #expect(goRun.kind == .devServer)
    }

    @Test func unreadableProcessesAreSystem() {
        let listener = Assemble.make(pid: 1, port: 22, addresses: ["0.0.0.0"], process: nil)
        #expect(listener.kind == .system)
        #expect(listener.risk == .notice)
    }

    @Test func oneInterfaceNamesTheAddress() {
        let listener = Assemble.make(pid: 1, port: 3000, addresses: ["192.168.1.9"], process: facts("node", args: ["node", "server.js"], cwd: "/Users/sam/x"))
        #expect(listener.scope == .interface)
        #expect(listener.riskReason.contains("192.168.1.9"))
    }
}

@Suite struct Grouping {
    @Test func socketsOfOnePortAreMerged() {
        let sockets = [
            RawSocket(pid: 10, port: 5432, address: "::1"),
            RawSocket(pid: 10, port: 5432, address: "127.0.0.1"),
            RawSocket(pid: 11, port: 6379, address: "0.0.0.0"),
            RawSocket(pid: 11, port: 6379, address: "::"),
        ]
        let processes: [Int32: ProcessFacts] = [10: facts("postgres", pid: 10), 11: facts("redis-server", pid: 11)]
        let listeners = Assemble.listeners(sockets: sockets, processes: processes)
        #expect(listeners.count == 2)
        #expect(listeners[0].label == "Redis", "riskiest first")
        #expect(listeners[0].addresses == ["0.0.0.0", "::"])
        #expect(listeners[1].addresses == ["127.0.0.1", "::1"])
    }

    @Test func netstatNamesFillInForUnreadableProcesses() {
        let listeners = Assemble.listeners(sockets: [RawSocket(pid: 90, port: 22, address: "::", processName: "sshd")], processes: [:])
        #expect(listeners.first?.label == "Remote Login (SSH)")
        #expect(listeners.first?.processName == "sshd")
    }

    @Test func projectsAreLookedUpFromTheWorkingDirectory() {
        let listeners = Assemble.listeners(
            sockets: [RawSocket(pid: 5, port: 5173, address: "::1")],
            processes: [5: facts("node", pid: 5, args: ["node", "vite"], cwd: "/Users/sam/site/packages/web")],
            project: { $0 == "/Users/sam/site/packages/web" ? Project(name: "@site/web", path: $0) : nil }
        )
        #expect(listeners.first?.project?.name == "@site/web")
    }
}

@Suite struct Projects {
    let files: [String: String] = [
        "/Users/sam/site/package.json": #"{"name": "marketing-site", "private": true}"#,
        "/Users/sam/site/.git": "",
        "/Users/sam/tools/api/go.mod": "module api",
        "/Users/sam/notes/plain.txt": "",
        "/Users/sam/broken/package.json": "{ not json",
    ]

    func find(_ directory: String) -> Project? {
        ProjectFinder.find(from: directory, home: home, exists: { files[$0] != nil }, read: { files[$0] })
    }

    @Test func nearestMarkerWinsAndPackageNameIsUsed() {
        #expect(find("/Users/sam/site/src/components") == Project(name: "marketing-site", path: "/Users/sam/site"))
    }

    @Test func otherMarkersUseTheFolderName() {
        #expect(find("/Users/sam/tools/api") == Project(name: "api", path: "/Users/sam/tools/api"))
    }

    @Test func brokenPackageJsonFallsBackToTheFolderName() {
        #expect(find("/Users/sam/broken")?.name == "broken")
    }

    @Test func noMarkerUsesTheFolderItRunsIn() {
        #expect(find("/Users/sam/notes") == Project(name: "notes", path: "/Users/sam/notes"))
    }

    @Test func homeRootAndOutsideHomeAreNotProjects() {
        #expect(find("/Users/sam") == nil)
        #expect(find("/Users/sam/") == nil)
        #expect(find("/") == nil)
        #expect(find("/private/tmp") == nil)
    }
}

@Suite struct NetstatParsing {
    let sample = """
    Active Internet connections (including servers)
    Proto Recv-Q Send-Q  Local Address          Foreign Address        (state)          rxbytes      txbytes  rhiwat  shiwat          process:pid    state  options           gencnt    flags   flags1 usecnt rtncnt fltrs
    tcp4       0      0  127.0.0.1.8788         *.*                    LISTEN                 0            0  131072  131072             node:21083  00100 00000106 00000000025271de 00000001 00000800      1      0 000000
    tcp46      0      0  *.7000                 *.*                    LISTEN                 0            0  131072  131072    ControlCenter:775    00100 00000006 0000000002577569 00000000 00080800      1      0 000000
    tcp6       0      0  ::1.51162              *.*                    LISTEN                 0            0  131072  131072             node:87514  00100 00000106 000000000254a110 00000001 00000800      1      0 000000
    tcp4       0      0  *.22                   *.*                    LISTEN                 0            0  131072  131072  Code Helper (Pl:60367  00100 00000106 000000000254a110 00000001 00000800      1      0 000000
    tcp6       0      0  2409:40f4:404a:a.52170 2607:6bc0::10.443      ESTABLISHED        10058         3887  131072  132080           claude:81693  00102 00000008 000000000258e89b 00000081 04000900      2      0 000000
    """

    @Test func readsListeningSocketsOnly() {
        let sockets = Netstat.parse(sample)
        #expect(sockets == [
            RawSocket(pid: 21083, port: 8788, address: "127.0.0.1", processName: "node"),
            RawSocket(pid: 775, port: 7000, address: "::", processName: "ControlCenter"),
            RawSocket(pid: 87514, port: 51162, address: "::1", processName: "node"),
            RawSocket(pid: 60367, port: 22, address: "0.0.0.0", processName: "Code Helper (Pl"),
        ])
    }

    @Test func ignoresGarbage() {
        #expect(Netstat.parse("").isEmpty)
        #expect(Netstat.parse("tcp4 0 0 nonsense LISTEN").isEmpty)
    }
}

@Suite struct Queries {
    let listeners = [
        Assemble.make(pid: 1, port: 3000, addresses: ["::1"], process: facts("node", pid: 1, args: ["next-server"]), project: Project(name: "shop", path: "/Users/sam/shop")),
        Assemble.make(pid: 2, port: 3001, addresses: ["::1"], process: facts("node", pid: 2, args: ["node", "vite"])),
        Assemble.make(pid: 3, port: 5432, addresses: ["127.0.0.1"], process: facts("postgres", pid: 3)),
        Assemble.make(pid: 4, port: 300, addresses: ["127.0.0.1"], process: facts("thing", pid: 4)),
    ]

    @Test func exactPortComesFirst() {
        #expect(Query.filter(listeners, "300").map(\.port) == [300, 3000, 3001])
        #expect(Query.filter(listeners, ":5432").map(\.port) == [5432])
        #expect(Query.filter(listeners, "300", portPrefix: false).map(\.port) == [300])
        #expect(Query.filter(listeners, "1", portPrefix: false).isEmpty)
    }

    @Test func wordsMatchLabelProjectAndProcess() {
        #expect(Query.filter(listeners, "shop").map(\.port) == [3000])
        #expect(Query.filter(listeners, "NODE vite").map(\.port) == [3001])
        #expect(Query.filter(listeners, "postgresql").map(\.port) == [5432])
        #expect(Query.filter(listeners, "  ").count == 4)
    }

    @Test func newlyExposedOnlyReportsNewRiskyListeners() {
        let quiet = Assemble.make(pid: 1, port: 5173, addresses: ["::1"], process: facts("node", pid: 1, args: ["vite"]))
        let loud = Assemble.make(pid: 1, port: 5173, addresses: ["0.0.0.0"], process: facts("node", pid: 1, args: ["vite", "--host"]))
        let airplay = Assemble.make(pid: 9, port: 7000, addresses: ["::"], process: facts("ControlCenter", pid: 9))
        #expect(Query.newlyExposed(previous: [quiet], current: [loud, airplay]).map(\.port) == [5173])
        #expect(Query.newlyExposed(previous: [loud], current: [loud]).isEmpty)

        var restarted = loud
        restarted.process?.startMicros = 1_800_000_000_000_000
        #expect(Query.newlyExposed(previous: [loud], current: [restarted]).count == 1)
    }

    @Test func summaryCounts() {
        let exposed = Assemble.make(pid: 7, port: 6379, addresses: ["0.0.0.0"], process: facts("redis-server", pid: 7))
        let summary = Query.summary(listeners + [exposed])
        #expect(summary == Query.Summary(total: 5, exposed: 1, risky: 1, devServers: 2))
    }
}

@Suite struct Invocations {
    func message(_ arguments: [String]) -> String? {
        do {
            _ = try Invocation.parse(arguments)
            return nil
        } catch {
            return error.message
        }
    }

    @Test func listsWithAQueryAndFlagsInAnyOrder() throws {
        #expect(try Invocation.parse([]) == Invocation(action: .list(query: "", port: nil)))
        #expect(try Invocation.parse(["--json", "next", "shop", "--exposed"])
            == Invocation(action: .list(query: "next shop", port: nil), exposedOnly: true, json: true))
        #expect(try Invocation.parse(["3000", "--no-color"]) == Invocation(action: .list(query: "3000", port: 3000), noColor: true))
        #expect(try Invocation.parse([":5432"]).action == .list(query: ":5432", port: 5432))
        #expect(try Invocation.parse(["65535"]).action == .list(query: "65535", port: 65535))
    }

    @Test func helpWinsOverEverythingElse() throws {
        #expect(try Invocation.parse(["-h"]).action == .help)
        #expect(try Invocation.parse(["stop", "--help"]).action == .help)
    }

    @Test func stopTakesOnePort() throws {
        #expect(try Invocation.parse(["stop", "3000"]) == Invocation(action: .stop(port: 3000)))
        #expect(try Invocation.parse(["--force", "stop", ":3000"]) == Invocation(action: .stop(port: 3000), force: true))
        #expect(message(["stop"]) == "stop needs one port number, as in `portside stop 3000`")
        #expect(message(["stop", "vite"]) == "stop needs one port number, as in `portside stop 3000`")
        #expect(message(["stop", "3000", "3001"]) == "stop needs one port number, as in `portside stop 3000`")
    }

    // A typo in `portside --exposed` must not turn into a search that finds nothing and exits 0.
    @Test(arguments: ["--exposd", "--bogus", "-x", "-", "--"])
    func unknownOptionsAreUsageErrors(option: String) {
        #expect(message([option]) == "unknown option \(option). Run `portside --help` for the options.")
        #expect(message(["3000", option, "--json"]) != nil)
    }

    @Test(arguments: ["0", "65536", "99999", ":0", "123456789012345678901234567890"])
    func numbersNoPortCanHaveAreUsageErrors(text: String) {
        let digits = text.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        let expected = "\(digits) is not a port number. Ports run from 1 to 65535."
        #expect(message([text]) == expected)
        #expect(message(["stop", text]) == expected)
    }

    @Test func wordsWithDigitsAreStillSearches() throws {
        #expect(try Invocation.parse(["h2"]).action == .list(query: "h2", port: nil))
        #expect(try Invocation.parse(["30", "00"]).action == .list(query: "30 00", port: nil))
    }
}

@Suite struct Encoding {
    @Test func jsonSpellsOutEnums() throws {
        let listener = Assemble.make(pid: 7, port: 6379, addresses: ["0.0.0.0"], process: facts("redis-server", pid: 7))
        let text = String(decoding: try JSONEncoder().encode(listener), as: UTF8.self)
        #expect(text.contains(#""risk":"high""#))
        #expect(text.contains(#""scope":"all""#))
        #expect(text.contains(#""kind":"service""#))
        let back = try JSONDecoder().decode(Listener.self, from: Data(text.utf8))
        #expect(back == listener)
    }

    @Test func ordering() {
        #expect(Risk.none < .notice && Risk.notice < .warning && Risk.warning < .high)
        #expect(Kind.devServer < .service && Kind.app < .system)
        #expect(Scope.loopback < .interface && Scope.interface < .all)
    }
}

@Suite struct Formatting {
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func uptime() {
        #expect(Format.uptime(since: nil) == nil)
        #expect(Format.uptime(since: now.addingTimeInterval(-42), now: now) == "42s")
        #expect(Format.uptime(since: now.addingTimeInterval(-600), now: now) == "10m")
        #expect(Format.uptime(since: now.addingTimeInterval(-7200), now: now) == "2h")
        #expect(Format.uptime(since: now.addingTimeInterval(-7500), now: now) == "2h 5m")
        #expect(Format.uptime(since: now.addingTimeInterval(-90000), now: now) == "1d 1h")
        #expect(Format.uptime(since: now.addingTimeInterval(60), now: now) == "0s")
    }

    @Test func bytes() {
        #expect(Format.bytes(nil) == nil)
        #expect(Format.bytes(1000) == "<1 MB")
        #expect(Format.bytes(180 * 1_048_576) == "180 MB")
        #expect(Format.bytes(3 * 1_073_741_824 / 2) == "1.5 GB")
    }

    @Test func pathsAndCommands() {
        #expect(Format.path("/Users/sam/site", home: home) == "~/site")
        #expect(Format.path("/Users/sam", home: home) == "~")
        #expect(Format.path("/Users/samuel/x", home: home) == "/Users/samuel/x")
        let process = facts("node", args: ["/opt/homebrew/bin/node", "/Users/sam/site/node_modules/.bin/vite", "--port", "5173"])
        #expect(Format.command(process, home: home) == "node ~/site/node_modules/.bin/vite --port 5173")
        #expect(Format.command(facts("x"), home: home) == nil)
    }

    @Test func appNames() {
        #expect(Catalog.appName(for: "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper") == "Visual Studio Code")
        #expect(Catalog.appName(for: "/opt/homebrew/bin/node") == nil)
        #expect(Catalog.appName(for: nil) == nil)
    }
}
