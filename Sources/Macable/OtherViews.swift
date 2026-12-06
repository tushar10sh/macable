import MacableCore
import ServiceManagement
import SwiftUI

// MARK: - USB devices

struct USBNode: Identifiable {
    let device: USBDevice
    let children: [USBNode]?
    var id: UInt64 { device.id }
}

struct USBDevicesView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: UInt64?

    var nodes: [USBNode] {
        let s = model.snapshot
        func build(_ d: USBDevice) -> USBNode {
            let kids = s.children(of: d).map(build)
            return USBNode(device: d, children: kids.isEmpty ? nil : kids)
        }
        return s.usbDevices.filter { $0.parentDeviceID == nil }.map(build)
    }

    var body: some View {
        HSplitView {
            List(selection: $selection) {
                if nodes.isEmpty { Text("No USB devices connected").foregroundStyle(.secondary) }
                OutlineGroup(nodes, children: \.children) { node in
                    let d = node.device
                    VStack(alignment: .leading, spacing: 2) {
                        Label(d.name, systemImage: d.isHub ? "rectangle.split.3x1" : "externaldrive.connected.to.line.below")
                        Text("\(d.negotiatedSpeed)\(d.portID.flatMap { model.snapshot.port($0)?.name }.map { " · \($0)" } ?? "")")
                            .font(.caption)
                            .foregroundStyle(d.declaresSuperSpeed && !d.isSuperSpeedLink ? .orange : .secondary)
                    }
                    .tag(d.id)
                }
            }
            .frame(minWidth: 280)

            ScrollView {
                if let id = selection, let d = model.snapshot.usbDevices.first(where: { $0.id == id }) {
                    Card(title: d.name, symbol: "externaldrive") {
                        InfoRow("Vendor", d.vendorName ?? VendorDB.label(for: d.vendorID))
                        InfoRow("VID:PID", "\(hex(d.vendorID)):\(hex(d.productID))", mono: true)
                        InfoRow("Port", d.portID.flatMap { model.snapshot.port($0)?.name } ?? "Unknown / internal")
                        InfoRow("USB version (bcdUSB)", "\(d.usbVersion) (\(hex(d.bcdUSB)))")
                        InfoRow("Negotiated speed", d.negotiatedSpeed,
                                emphasis: d.declaresSuperSpeed && !d.isSuperSpeedLink ? .orange : nil)
                        InfoRow("Device class", d.isHub ? "Hub (9)" : "\(d.deviceClass)")
                        InfoRow("Power allocated", d.powerAllocationmA.map { "\($0) mA" })
                        InfoRow("Location ID", hex(d.locationID, digits: 8), mono: true)
                        InfoRow("Serial", model.showSerials ? d.serial : (d.serial == nil ? nil : "Hidden (enable in Settings)"), mono: true)
                        if d.declaresSuperSpeed && !d.isSuperSpeedLink {
                            Label("This device supports USB 3 but is running at USB 2 speed. Check the cable, hub and port.", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding(20)
                } else {
                    ContentUnavailableView("Select a device", systemImage: "point.3.connected.trianglepath.dotted",
                                           description: Text("\(model.snapshot.usbDevices.count) USB device(s) connected"))
                        .padding(.top, 80)
                }
            }
            .frame(minWidth: 380, maxWidth: .infinity)
        }
        .navigationTitle("USB Devices")
    }
}

// MARK: - Diagnostics

struct DiagnosticsView: View {
    @Environment(AppModel.self) private var model
    @State private var showInfo = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Diagnostics").font(.largeTitle.weight(.semibold))
                    Spacer()
                    Button { model.refresh(trigger: .manual) } label: { Label("Run again", systemImage: "arrow.clockwise") }
                    Button { model.copyReport() } label: { Label("Copy report", systemImage: "doc.on.doc") }
                    Button { model.exportReport(json: false) } label: { Label("Export…", systemImage: "square.and.arrow.up") }
                }

                let counts = Dictionary(grouping: model.findings, by: \.severity).mapValues(\.count)
                HStack(spacing: 10) {
                    ForEach(Severity.allCases.reversed(), id: \.self) { s in
                        Pill(text: "\(counts[s] ?? 0) \(s.label)", color: (counts[s] ?? 0) > 0 ? s.color : .secondary)
                    }
                    Spacer()
                    Toggle("Show informational", isOn: $showInfo).toggleStyle(.switch).controlSize(.small)
                }

                let shown = model.findings.filter { showInfo || $0.severity >= .notice }
                if shown.isEmpty {
                    Card {
                        Label("No problems detected with your ports, cables, chargers or connected devices.", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    }
                }
                ForEach(shown) { f in
                    Card {
                        FindingRow(finding: f)
                        HStack {
                            Pill(text: f.category.rawValue)
                            if let p = f.portID, let port = model.snapshot.port(p) {
                                Button("Show \(port.name)") { model.selection = .port(p) }.buttonStyle(.link)
                            }
                        }
                    }
                }

                Card(title: "What Macable checks", symbol: "checklist") {
                    Text("""
                    • Cable e-marker: data speed, current rating (3 A / 5 A), voltage (20–50 V EPR), length, active/passive/optical
                    • USB 3 devices stuck at USB 2 speed (charge-only or USB 2 cables, hubs, adapters)
                    • Cable vs. device bottlenecks (e.g. USB4 device on a 5 Gbps cable)
                    • Charging limited by a 3 A cable, low-wattage chargers, battery draining while plugged in
                    • DisplayPort lane sharing, link training and hot-plug problems
                    • Thunderbolt/USB4 link running below 40 Gb/s
                    • Accessory security approvals, over-current shutdowns, liquid detection
                    • Unstable connections (repeated disconnects), battery health, temperature and cell balance
                    """).font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
    }
}

// MARK: - Event log

struct EventLogView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Event Log").font(.largeTitle.weight(.semibold))
                Spacer()
                Text("Plug and unplug cables to see what changes.").foregroundStyle(.secondary)
                Button("Clear") { model.events.removeAll() }
            }
            .padding(20)
            if model.events.isEmpty {
                ContentUnavailableView("No events yet", systemImage: "list.bullet.rectangle",
                                       description: Text("Connections, link changes, power contracts and device arrivals appear here."))
            } else {
                Table(model.events.reversed()) {
                    TableColumn("Time") { e in Text(e.date.formatted(date: .omitted, time: .standard)).monospacedDigit() }
                        .width(min: 80, ideal: 90, max: 110)
                    TableColumn("Port") { e in Text(e.portID.flatMap { model.snapshot.port($0)?.name } ?? "—") }
                        .width(min: 80, ideal: 110, max: 140)
                    TableColumn("Event") { e in Text(e.message).textSelection(.enabled) }
                }
            }
        }
    }
}

// MARK: - Raw registry

struct RawRegistryView: View {
    @State private var entries: [RegistryEntry] = []
    @State private var selection: UInt64?
    @State private var filter = ""

    var filtered: [RegistryEntry] {
        guard !filter.isEmpty else { return entries }
        return entries.filter {
            $0.name.localizedCaseInsensitiveContains(filter) || $0.className.localizedCaseInsensitiveContains(filter)
                || PlistValue.describe($0.props.raw).localizedCaseInsensitiveContains(filter)
        }
    }

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                TextField("Filter (name, class or property)", text: $filter)
                    .textFieldStyle(.roundedBorder).padding(8)
                List(filtered, selection: $selection) { e in
                    VStack(alignment: .leading) {
                        Text(e.name).font(.body.weight(.medium))
                        Text(e.className).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(e.id)
                }
            }
            .frame(minWidth: 260, idealWidth: 300)

            Group {
                if let id = selection, let e = entries.first(where: { $0.id == id }) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(e.name).font(.title2.weight(.semibold))
                                Spacer()
                                Button("Copy") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(Report.rawDump([e]), forType: .string)
                                }
                            }
                            Text("\(e.className) · id 0x\(String(e.id, radix: 16))").foregroundStyle(.secondary)
                            Text(e.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            Divider()
                            Text(PlistValue.describe(e.props.raw))
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(16)
                    }
                } else {
                    ContentUnavailableView("Select an entry", systemImage: "curlybraces",
                                           description: Text("Port controllers, transports, USB-PD identities, power sources, USB devices and battery."))
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar {
            Button { entries = PortScanner.rawEntries() } label: { Label("Reload", systemImage: "arrow.clockwise") }
        }
        .onAppear { entries = PortScanner.rawEntries() }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var launchAtLogin = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .disabled(!model.isBundled)
                    .onChange(of: launchAtLogin) { _, v in model.launchAtLogin = v }
                if !model.isBundled {
                    Text("Available when running the bundled Macable.app.").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Notify me about new cable and power problems", isOn: $model.notifyOnIssues)
                Picker("Refresh power readings every", selection: $model.pollInterval) {
                    Text("1 second").tag(1.0)
                    Text("3 seconds").tag(3.0)
                    Text("10 seconds").tag(10.0)
                    Text("30 seconds").tag(30.0)
                }
            }
            Section("Privacy") {
                Toggle("Show serial numbers (also in exported reports)", isOn: $model.showSerials)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear { launchAtLogin = model.launchAtLogin }
    }
}
