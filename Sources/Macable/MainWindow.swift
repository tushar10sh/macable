import MacableCore
import SwiftUI

struct MainWindow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.selection) {
                Label("Overview", systemImage: "square.grid.2x2").tag(SidebarItem.overview)
                Section("Ports") {
                    ForEach(model.snapshot.ports) { port in
                        let s = PortSummary(port: port, snapshot: model.snapshot)
                        HStack {
                            Label(port.name, systemImage: s.symbol)
                            Spacer()
                            if let w = model.findings(for: port).map(\.severity).max(), w >= .warning {
                                Image(systemName: w.symbol).foregroundStyle(w.color)
                            } else if port.connectionActive {
                                Circle().fill(.green).frame(width: 7, height: 7)
                            }
                        }
                        .tag(SidebarItem.port(port.id))
                    }
                }
                Section("System") {
                    Label("Power & Battery", systemImage: "bolt.fill").tag(SidebarItem.power)
                    Label("USB Devices", systemImage: "point.3.connected.trianglepath.dotted").tag(SidebarItem.usb)
                }
                Section("Troubleshooting") {
                    HStack {
                        Label("Diagnostics", systemImage: "stethoscope")
                        Spacer()
                        if model.issueCount > 0 { Pill(text: "\(model.issueCount)", color: .orange) }
                    }
                    .tag(SidebarItem.diagnostics)
                    Label("Event Log", systemImage: "list.bullet.rectangle").tag(SidebarItem.events)
                    Label("Raw IORegistry", systemImage: "curlybraces").tag(SidebarItem.raw)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } detail: {
            SectionView(item: model.selection ?? .overview)
            .toolbar {
                ToolbarItemGroup {
                    if model.isRefreshingThunderbolt { ProgressView().controlSize(.small) }
                    Button { model.refresh(trigger: .manual) } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    Menu {
                        Button("Copy Report") { model.copyReport() }
                        Button("Export Report…") { model.exportReport(json: false) }
                        Button("Export JSON…") { model.exportReport(json: true) }
                        Button("Export Raw IORegistry…") { model.exportRawRegistry() }
                    } label: { Label("Share", systemImage: "square.and.arrow.up") }
                }
            }
        }
    }
}

/// The detail pane for one sidebar item.
struct SectionView: View {
    @Environment(AppModel.self) private var model
    var item: SidebarItem

    var body: some View {
        switch item {
        case .overview: OverviewView()
        case .port(let id):
            if let p = model.snapshot.port(id) { PortDetailView(port: p) } else { ContentUnavailableView("Port not found", systemImage: "questionmark") }
        case .power: PowerView()
        case .usb: USBDevicesView()
        case .diagnostics: DiagnosticsView()
        case .events: EventLogView()
        case .raw: RawRegistryView()
        }
    }
}

// MARK: - Overview

struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Overview").font(.largeTitle.weight(.semibold))
                    Spacer()
                    Text("\(model.snapshot.system.model) · updated \(model.lastRefresh.formatted(date: .omitted, time: .standard))")
                        .foregroundStyle(.secondary).font(.callout)
                }

                let issues = model.findings.filter { $0.severity >= .warning }
                Card(title: issues.isEmpty ? "Everything looks good" : "\(issues.count) issue\(issues.count == 1 ? "" : "s") found",
                     symbol: issues.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill") {
                    if issues.isEmpty {
                        Text("No cable, power or connection problems detected. \(model.findings.count) informational note\(model.findings.count == 1 ? "" : "s").")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(issues) { FindingRow(finding: $0, compact: true) }
                    Button("Open Diagnostics") { model.selection = .diagnostics }.buttonStyle(.link)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                    ForEach(model.snapshot.ports) { port in
                        PortCard(port: port)
                            .onTapGesture { model.selection = .port(port.id) }
                    }
                }

                if let a = model.snapshot.adapter {
                    Card(title: "Power", symbol: "bolt.fill") {
                        InfoRow("Adapter", "\(a.name ?? a.description ?? "Unknown") (\(a.watts.map { "\($0) W" } ?? "?"))")
                        if let t = model.snapshot.telemetry {
                            InfoRow("Power in now", formatW(t.systemPowerInmW))
                            InfoRow("System load", formatW(t.systemLoadmW))
                        }
                        if let b = model.snapshot.battery {
                            InfoRow("Battery", "\(b.percent ?? 0)% · \(b.isCharging ? "Charging" : b.externalConnected ? "Not charging" : "Discharging")")
                        }
                    }
                    .onTapGesture { model.selection = .power }
                }
            }
            .padding(20)
        }
    }
}

struct PortCard: View {
    @Environment(AppModel.self) private var model
    var port: PhysicalPort

    var body: some View {
        let s = PortSummary(port: port, snapshot: model.snapshot)
        Card {
            HStack(alignment: .top) {
                Image(systemName: s.symbol).font(.system(size: 26))
                    .foregroundStyle(s.connected ? Color.accentColor : .secondary).frame(width: 36)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(port.name).font(.headline)
                        Spacer()
                        Pill(text: s.connected ? "Connected" : "Empty", color: s.connected ? .green : .secondary)
                    }
                    Text(s.headline).font(.title3)
                    if s.connected {
                        if let d = s.data { Label(d, systemImage: "arrow.left.arrow.right").font(.callout) }
                        if let c = s.cable { Label(c, systemImage: "cable.connector.horizontal").font(.callout) }
                        if let p = s.power { Label(p, systemImage: "bolt.fill").font(.callout) }
                    } else {
                        Text("Supports " + port.transportsSupported.filter { $0 != "CC" }.map(transportName).joined(separator: ", "))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(model.findings(for: port).filter { $0.severity >= .warning }) { f in
                        Label(f.title.replacingOccurrences(of: "\(port.name): ", with: ""), systemImage: f.severity.symbol)
                            .foregroundStyle(f.severity.color).font(.callout.weight(.medium))
                    }
                }
            }
        }
        .contentShape(Rectangle())
    }
}

func transportName(_ t: String) -> String {
    switch t {
    case "CIO": return "Thunderbolt/USB4"
    case "USB2": return "USB 2"
    case "USB3": return "USB 3"
    case "CC": return "USB-PD"
    default: return t
    }
}
