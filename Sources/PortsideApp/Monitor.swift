import AppKit
import Foundation
import Observation
import PortCore
import PortProbe
import ServiceManagement
import UserNotifications

/// The app's state: the latest scan, settings, and what is being stopped.
@MainActor @Observable
final class Monitor {
    private(set) var listeners: [Listener] = []
    private(set) var lastScan: Date?
    private(set) var scanning = false
    private(set) var firewallOn: Bool?
    private(set) var lanAddress: String?
    /// Listener ids being stopped, with the time the signal went out.
    private(set) var stopping: [String: Date] = [:]
    /// Listener ids whose SIGTERM did not end them within a few seconds.
    private(set) var stubborn: Set<String> = []
    var message: String?

    var panelOpen = false {
        didSet { if panelOpen && !oldValue { refresh(); schedule() } else if !panelOpen && oldValue { schedule() } }
    }

    /// Ports the user said are expected, as "label:port". They never colour the menu bar icon
    /// and never notify.
    private(set) var expected: Set<String>
    var notify: Bool { didSet { defaults.set(notify, forKey: Keys.notify); if notify { requestNotifications() } } }
    var showCount: Bool { didSet { defaults.set(showCount, forKey: Keys.showCount) } }

    private let defaults: UserDefaults
    private let scan: @Sendable () -> [Listener]
    private var timer: Timer?
    private var firewallCheckedAt: Date?
    private var announced = false

    enum Keys {
        static let notify = "notifyWhenExposed"
        static let showCount = "showCountInMenuBar"
        static let expected = "expectedListeners"
    }

    init(defaults: UserDefaults = .standard, scan: @escaping @Sendable () -> [Listener] = { Probe.listeners() }) {
        self.defaults = defaults
        self.scan = scan
        defaults.register(defaults: [Keys.notify: true, Keys.showCount: true])
        notify = defaults.bool(forKey: Keys.notify)
        showCount = defaults.bool(forKey: Keys.showCount)
        expected = Set(defaults.stringArray(forKey: Keys.expected) ?? [])
    }

    /// Fills the model with fixed values, for screenshots and previews.
    init(sample: [Listener], firewallOn: Bool? = true, lanAddress: String? = "192.168.1.24") {
        defaults = UserDefaults(suiteName: "portside.sample") ?? .standard
        scan = { sample }
        notify = true
        showCount = true
        expected = []
        listeners = Assemble.sorted(sample)
        lastScan = Date()
        self.firewallOn = firewallOn
        self.lanAddress = lanAddress
    }

    func start() {
        refresh()
        schedule()
        if notify { requestNotifications() }
    }

    private func schedule() {
        timer?.invalidate()
        // Quick while the panel is open, slow in the background: a scan is a few milliseconds
        // of libproc plus one netstat.
        let interval: TimeInterval = panelOpen ? 2 : 8
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer?.tolerance = interval / 4
    }

    func refresh() {
        guard !scanning else { return }
        scanning = true
        let scan = self.scan
        let checkFirewall = firewallCheckedAt.map { Date().timeIntervalSince($0) > 60 } ?? true
        Task {
            let result = await Task.detached(priority: .utility) { () -> ([Listener], Bool??, String?) in
                let listeners = scan()
                let firewall: Bool?? = checkFirewall ? .some(Network.firewallEnabled()) : .none
                let lan = Network.lanAddresses().first?.address
                return (listeners, firewall, lan)
            }.value
            apply(result.0)
            if let firewall = result.1 {
                firewallOn = firewall
                firewallCheckedAt = Date()
            }
            lanAddress = result.2
            scanning = false
        }
    }

    private func apply(_ fresh: [Listener]) {
        let previous = listeners
        listeners = fresh
        lastScan = Date()

        let live = Set(fresh.map(\.id))
        for (id, sent) in stopping {
            if !live.contains(id) {
                stopping[id] = nil
                stubborn.remove(id)
            } else if Date().timeIntervalSince(sent) > 3 {
                stubborn.insert(id)
            }
        }

        // The first scan is the baseline; only later changes notify.
        if announced {
            let fresh = Query.newlyExposed(previous: previous, current: listeners).filter { !isExpected($0) }
            if notify { for listener in fresh { post(listener) } }
        }
        announced = true
    }

    // MARK: Derived

    var visible: [Listener] { listeners }

    var attention: [Listener] {
        listeners.filter { $0.scope.isExposed && $0.risk >= .warning && !isExpected($0) }
    }

    var summary: Query.Summary { Query.summary(listeners) }

    var worstRisk: Risk { attention.map(\.risk).max() ?? .none }

    func isExpected(_ listener: Listener) -> Bool { expected.contains(expectedKey(listener)) }

    private func expectedKey(_ listener: Listener) -> String { "\(listener.label):\(listener.port)" }

    func toggleExpected(_ listener: Listener) {
        let key = expectedKey(listener)
        if expected.contains(key) { expected.remove(key) } else { expected.insert(key) }
        defaults.set(expected.sorted(), forKey: Keys.expected)
    }

    // MARK: Actions

    func open(_ listener: Listener) {
        guard let url = listener.localURL else { return }
        NSWorkspace.shared.open(url)
    }

    func copy(_ text: String, note: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flash(note)
    }

    func lanURL(_ listener: Listener) -> String? {
        guard listener.scope.isExposed, let lanAddress else { return nil }
        if listener.scope == .interface, !listener.addresses.contains(lanAddress) { return nil }
        return "http://\(lanAddress):\(listener.port)"
    }

    func reveal(_ listener: Listener) {
        let path = listener.project?.path ?? listener.process?.workingDirectory
        guard let path else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    func openTerminal(_ listener: Listener) {
        guard let path = listener.project?.path ?? listener.process?.workingDirectory else { return }
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }

    func stop(_ listener: Listener, force: Bool = false) {
        switch Probe.stop(listener, force: force) {
        case .signalled:
            stopping[listener.id] = Date()
            if force { stubborn.remove(listener.id) }
            for delay in [0.4, 1.2, 3.2, 5.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.refresh() }
            }
        case .gone:
            refresh()
        case .replaced:
            flash("Port \(listener.port) now belongs to another process. Nothing was stopped.")
            refresh()
        case .notPermitted:
            flash("\(listener.label) belongs to another user, so it cannot be stopped from here.")
        case .failed(let code):
            flash("Could not stop \(listener.label): \(String(cString: strerror(code))).")
        }
    }

    func isStopping(_ listener: Listener) -> Bool { stopping[listener.id] != nil }
    func isStubborn(_ listener: Listener) -> Bool { stubborn.contains(listener.id) }

    private func flash(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.message == text { self?.message = nil }
        }
    }

    /// A Markdown report of every listener, for pasting into an issue or a chat.
    func report() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var lines = ["| Port | Reach | Risk | What | Project | PID |", "|---|---|---|---|---|---|"]
        for listener in listeners {
            lines.append("| \(listener.port) | \(Format.scope(listener.scope)) | \(listener.risk.rawValue) | \(listener.label) | \(listener.project.map { Format.path($0.path, home: home) } ?? "") | \(listener.pid) |")
        }
        let exposed = listeners.filter { $0.scope.isExposed && $0.risk >= .warning }
        if !exposed.isEmpty {
            lines.append("")
            for listener in exposed {
                lines.append("- **\(listener.label) on port \(listener.port)**: \(listener.riskReason)\(listener.fix.map { " Fix: \($0)" } ?? "")")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Launch at login and notifications

    /// Both need a real app bundle; `swift run` has none.
    var isBundled: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app" }

    var launchAtLogin: Bool {
        get { isBundled && SMAppService.mainApp.status == .enabled }
        set {
            guard isBundled else { return }
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                flash("Could not change Launch at Login: \(error.localizedDescription)")
            }
        }
    }

    private func requestNotifications() {
        guard isBundled else { return }
        // macOS answers on a queue of its own. Without `@Sendable`, Swift 6.0 and 6.1 take this
        // closure to belong to the main actor, as its class does, and stop the app when it runs
        // anywhere else.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { @Sendable _, _ in }
    }

    private func post(_ listener: Listener) {
        guard isBundled else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(listener.label) is reachable from your network"
        let project = listener.project.map { " (\($0.name))" } ?? ""
        content.body = "Port \(listener.port)\(project). \(listener.riskReason)"
        content.sound = listener.risk == .high ? .default : nil
        let request = UNNotificationRequest(identifier: "exposed-\(listener.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
