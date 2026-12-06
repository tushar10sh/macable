import AppKit
import Foundation
import MacableCore
import Observation
import ServiceManagement
import UniformTypeIdentifiers
import UserNotifications

struct PowerSample: Identifiable {
    let id = UUID()
    let date: Date
    let powerInW: Double
    let loadW: Double
    let batteryW: Double
}

@MainActor
@Observable
final class AppModel {
    var snapshot: Snapshot
    var findings: [Finding] = []
    var events: [PortEvent] = []
    var thunderbolt: [ThunderboltLink] = []
    var powerSamples: [PowerSample] = []
    var lastRefresh = Date()
    var isRefreshingThunderbolt = false
    var selection: SidebarItem? = .overview

    // Settings
    var notifyOnIssues: Bool { didSet { defaults.set(notifyOnIssues, forKey: "notifyOnIssues"); if notifyOnIssues { requestNotificationPermission() } } }
    var showSerials: Bool { didSet { defaults.set(showSerials, forKey: "showSerials") } }
    var pollInterval: Double { didSet { defaults.set(pollInterval, forKey: "pollInterval"); startTimer() } }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var watcher: RegistryWatcher?
    @ObservationIgnored private var timer: Timer?
    /// On-screen surfaces (main window, menu-bar panel). Live polling runs only while one is visible;
    /// otherwise IOKit notifications alone keep the snapshot and menu-bar icon current.
    @ObservationIgnored private var visibleSurfaces: Set<String> = []
    @ObservationIgnored private var connectTimes: [String: [Date]] = [:]
    @ObservationIgnored private var notifiedFindingIDs: Set<String> = []
    @ObservationIgnored private var lastCIOState: [String: Bool] = [:]
    static let historyWindow: TimeInterval = 120

    var isBundled: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app" }

    init() {
        defaults.register(defaults: ["notifyOnIssues": true, "showSerials": false, "pollInterval": 3.0])
        notifyOnIssues = defaults.bool(forKey: "notifyOnIssues")
        showSerials = defaults.bool(forKey: "showSerials")
        pollInterval = defaults.double(forKey: "pollInterval")
        snapshot = PortScanner.scan()
        findings = Diagnostics.evaluate(snapshot)
        notifiedFindingIDs = Set(findings.map(\.id))
        lastCIOState = cioState(snapshot)
        recordPowerSample()

        watcher = RegistryWatcher { [weak self] in
            MainActor.assumeIsolated { self?.refresh(trigger: .registry) }
        }
        watcher?.start()
        refreshThunderbolt()
        if notifyOnIssues { requestNotificationPermission() }
    }

    enum Trigger { case registry, timer, manual }

    func surfaceAppeared(_ name: String) {
        let wasHidden = visibleSurfaces.isEmpty
        visibleSurfaces.insert(name)
        guard wasHidden else { return }
        refresh(trigger: .timer)   // catch up on battery/power readings that weren't polled while hidden
        startTimer()
    }

    func surfaceDisappeared(_ name: String) {
        visibleSurfaces.remove(name)
        if visibleSurfaces.isEmpty { timer?.invalidate(); timer = nil }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = nil
        guard !visibleSurfaces.isEmpty else { return }
        timer = Timer.scheduledTimer(withTimeInterval: max(1, pollInterval), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(trigger: .timer) }
        }
    }

    func refresh(trigger: Trigger = .manual) {
        let new = PortScanner.scan(thunderbolt: thunderbolt)
        let diff = EventDiff.diff(old: snapshot, new: new)
        if !diff.isEmpty {
            events.append(contentsOf: diff)
            if events.count > 1000 { events.removeFirst(events.count - 1000) }
            for e in diff where e.kind == .connected { if let p = e.portID { connectTimes[p, default: []].append(e.date) } }
        }
        let cutoff = Date().addingTimeInterval(-Self.historyWindow)
        connectTimes = connectTimes.mapValues { $0.filter { $0 > cutoff } }

        snapshot = new
        findings = Diagnostics.evaluate(new, history: DiagnosticHistory(
            recentConnects: connectTimes.mapValues(\.count), windowSeconds: Int(Self.historyWindow)))
        lastRefresh = Date()
        recordPowerSample()
        notifyNewFindings()

        // Thunderbolt link details come from system_profiler; re-query only when a CIO link changes.
        let cio = cioState(new)
        if cio != lastCIOState || trigger == .manual {
            lastCIOState = cio
            refreshThunderbolt()
        }
    }

    private func cioState(_ s: Snapshot) -> [String: Bool] {
        Dictionary(uniqueKeysWithValues: s.ports.map { ($0.id, $0.transport("CIO")?.active ?? false) })
    }

    func refreshThunderbolt() {
        guard !isRefreshingThunderbolt else { return }
        isRefreshingThunderbolt = true
        Task.detached(priority: .utility) {
            let tb = SystemProfiler.thunderbolt()
            await MainActor.run {
                self.thunderbolt = tb
                self.isRefreshingThunderbolt = false
                let new = PortScanner.scan(thunderbolt: tb)
                self.snapshot = new
                self.findings = Diagnostics.evaluate(new, history: DiagnosticHistory(
                    recentConnects: self.connectTimes.mapValues(\.count), windowSeconds: Int(Self.historyWindow)))
            }
        }
    }

    private func recordPowerSample() {
        guard let t = snapshot.telemetry else { return }
        powerSamples.append(PowerSample(
            date: Date(),
            powerInW: Double(t.systemPowerInmW ?? 0) / 1000,
            loadW: Double(t.systemLoadmW ?? 0) / 1000,
            batteryW: snapshot.battery?.batteryPowerW ?? 0))
        if powerSamples.count > 300 { powerSamples.removeFirst(powerSamples.count - 300) }
    }

    // MARK: Derived

    var issueCount: Int { findings.filter { $0.severity >= .warning }.count }
    var worstSeverity: Severity? { findings.map(\.severity).max() }

    var menuBarSymbol: String {
        if let w = worstSeverity, w >= .warning { return "exclamationmark.triangle" }
        return "cable.connector"
    }

    func findings(for port: PhysicalPort) -> [Finding] { findings.filter { $0.portID == port.id } }

    func port(for item: SidebarItem?) -> PhysicalPort? {
        if case .port(let id) = item { return snapshot.port(id) }
        return nil
    }

    // MARK: Reports

    var reportText: String { Report.text(snapshot, findings: findings, events: events, redact: !showSerials) }

    func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(reportText, forType: .string)
    }

    func exportReport(json: Bool) {
        let panel = NSSavePanel()
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "Macable Report \(stamp).\(json ? "json" : "txt")"
        panel.allowedContentTypes = [json ? .json : .plainText]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data = json ? Report.json(snapshot, findings: findings, events: events, redact: !showSerials)
                        : Data(reportText.utf8)
        try? data.write(to: url)
    }

    func exportRawRegistry() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Macable IORegistry.txt"
        panel.allowedContentTypes = [.plainText]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? Data(Report.rawDump(PortScanner.rawEntries()).utf8).write(to: url)
    }

    // MARK: Notifications

    private func requestNotificationPermission() {
        guard isBundled else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notifyNewFindings() {
        let current = Set(findings.map(\.id))
        defer { notifiedFindingIDs = current }
        guard notifyOnIssues, isBundled else { return }
        for f in findings where f.severity >= .warning && !notifiedFindingIDs.contains(f.id) {
            let content = UNMutableNotificationContent()
            content.title = f.title
            content.body = f.recommendation.map { "\(f.detail) \($0)" } ?? f.detail
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: f.id, content: content, trigger: nil))
        }
    }

    // MARK: Launch at login

    var launchAtLogin: Bool {
        get { isBundled && SMAppService.mainApp.status == .enabled }
        set {
            guard isBundled else { return }
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("Macable: launch at login change failed: \(error)")
            }
        }
    }
}

enum SidebarItem: Hashable {
    case overview, port(String), power, usb, diagnostics, events, raw
}
