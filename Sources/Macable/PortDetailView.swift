import MacableCore
import SwiftUI

struct PortDetailView: View {
    @Environment(AppModel.self) private var model
    var port: PhysicalPort
    @State private var showRaw = false

    var body: some View {
        let s = PortSummary(port: port, snapshot: model.snapshot)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: s.symbol).font(.system(size: 34)).foregroundStyle(s.connected ? Color.accentColor : .secondary)
                    VStack(alignment: .leading) {
                        Text(port.name).font(.largeTitle.weight(.semibold))
                        Text(s.headline).font(.title3).foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                let findings = model.findings(for: port)
                if !findings.isEmpty {
                    Card(title: "Diagnostics", symbol: "stethoscope") {
                        ForEach(findings) { FindingRow(finding: $0) }
                    }
                }

                if port.connectionActive && port.isUSBC {
                    CapabilityChainView(port: port, snapshot: model.snapshot)
                }

                Card(title: "Connection", symbol: "cable.connector") {
                    InfoRow("Status", port.connectionActive ? "Connected" : "Nothing connected")
                    InfoRow("Port type", port.portTypeDescription)
                    InfoRow("Supported", port.transportsSupported.map(transportName).joined(separator: ", "))
                    InfoRow("Active", port.transportsActive.isEmpty ? "None" : port.transportsActive.map(transportName).joined(separator: ", "))
                    if port.connectionActive {
                        InfoRow("Plug orientation", port.plugOrientation.map { $0 == 1 ? "Normal (CC1)" : $0 == 2 ? "Flipped (CC2)" : "Unknown (\($0))" })
                        InfoRow("Mac's USB role", port.usbConnectString.map { $0 == "Device" ? "Host (device attached)" : $0 })
                        InfoRow("Accessory security", port.authorizationStatus)
                        InfoRow("Active cable", port.activeCable ? (port.opticalCable ? "Yes (optical)" : "Yes") : "No")
                    }
                    InfoRow("Plug events since boot", "\(port.plugEventCount)")
                    InfoRow("Over-current events", "\(port.overcurrentCount)", emphasis: port.overcurrentCount > 0 ? .orange : nil)
                    InfoRow("Liquid detection", port.liquidDetected ? "LIQUID DETECTED" : (port.liquidState ?? "—"), emphasis: port.liquidDetected ? .red : nil)
                    if let fw = port.firmwareVersion { InfoRow("Port controller FW", fw, mono: true) }
                }

                if port.isUSBC && port.connectionActive {
                    CableCard(port: port)
                }

                if let partner = port.partner {
                    Card(title: "Connected device (USB Power Delivery)", symbol: "rectangle.connected.to.line.below") {
                        IdentityRows(identity: partner)
                    }
                }

                let devices = model.snapshot.devices(on: port)
                if !devices.isEmpty {
                    Card(title: "USB devices on this port", symbol: "point.3.connected.trianglepath.dotted") {
                        ForEach(devices.filter { $0.parentDeviceID == nil }) { d in
                            USBTreeRows(device: d, depth: 0)
                        }
                    }
                }

                if let tb = port.thunderbolt, port.transportsSupported.contains("CIO") {
                    Card(title: "Thunderbolt / USB4", symbol: "bolt.horizontal.fill") {
                        InfoRow("Link speed", tb.speed)
                        InfoRow("Status", tb.status)
                        ForEach(tb.devices) { d in InfoRow(d.vendor ?? "Device", "\(d.name)\(d.speed.map { " · \($0)" } ?? "")") }
                    }
                }

                ForEach(port.transports.filter { $0.kind != "CC" }) { t in
                    TransportCard(transport: t)
                }

                ForEach(port.powerSources) { src in
                    PowerSourceCard(source: src)
                }

                Card(title: "Raw IORegistry properties", symbol: "curlybraces") {
                    DisclosureGroup(isExpanded: $showRaw) {
                        if showRaw { RawPropertiesText(ids: Set(port.registryIDs)) }
                    } label: { Text("\(port.registryIDs.count) registry entries") }
                }
            }
            .padding(20)
        }
    }
}

struct CableCard: View {
    var port: PhysicalPort

    var body: some View {
        Card(title: "Cable", symbol: "cable.connector.horizontal") {
            if let cable = port.cable {
                if let c = cable.cable {
                    HStack(spacing: 8) {
                        Pill(text: c.isActive ? "Active" : "Passive", color: .accentColor)
                        Pill(text: c.usbSpeed.short, color: c.usbSpeed >= .gen2 ? .green : c.usbSpeed == .usb2 ? .orange : .blue)
                        if let w = c.maxWatts { Pill(text: "\(w) W", color: w >= 100 ? .green : .blue) }
                        if c.eprCapable { Pill(text: "EPR", color: .purple) }
                    }
                    InfoRow("Data", c.usbSpeed.label)
                    InfoRow("Current rating", c.maxCurrentmA.map { "\($0 / 1000) A" } ?? "Unspecified")
                    InfoRow("Max voltage", "\(c.maxVoltageV) V")
                    InfoRow("Max power", c.maxWatts.map { "\($0) W" })
                    InfoRow("Length (from latency)", c.latency)
                    InfoRow("Plug", c.plugType)
                    InfoRow("Termination", c.termination)
                    if let sbu = c.sbuSupported { InfoRow("SBU", sbu ? "Supported (\(c.sbuType ?? ""))" : "Not supported") }
                    if let v2 = c.activeVDO2 {
                        InfoRow("Physical medium", v2.physicalConnection)
                        InfoRow("Active element", v2.activeElement)
                        InfoRow("Lanes", "\(v2.lanes)")
                        InfoRow("USB4 / USB 3.2 / USB 2", "\(v2.usb4Supported ? "Yes" : "No") / \(v2.usb32Supported ? "Yes" : "No") / \(v2.usb2Supported ? "Yes" : "No")")
                        InfoRow("Max operating temp", "\(v2.maxOperatingTempC) °C")
                    }
                    InfoRow("HW / FW version", "\(c.hardwareVersion) / \(c.firmwareVersion)")
                }
                InfoRow("Manufacturer", VendorDB.label(for: cable.vendorID))
                InfoRow("Product ID", hex(cable.productID))
                if let x = cable.certStatXID, x != 0 { InfoRow("USB-IF XID", hex(Int(x), digits: 8), mono: true) }
                InfoRow("PD revision", cable.specRevisionLabel)
                InfoRow("Raw VDOs", cable.vdos.map { String(format: "%08X", $0) }.joined(separator: " "), mono: true)
                if let far = port.cableFarEnd {
                    Divider()
                    Text("Far-end plug (SOP'')").font(.subheadline.weight(.semibold))
                    IdentityRows(identity: far)
                }
            } else {
                Label("No e-marker responded", systemImage: "questionmark.circle").font(.body.weight(.medium))
                Text("This cable didn't identify itself. Unmarked USB-C cables are limited to 3 A (60 W at 20 V). Full-featured USB 3/USB4/Thunderbolt USB-C to USB-C cables are required to carry an e-marker, so this cable is most likely USB 2.0-only for data. USB-C to A/B cables and some adapters never have e-markers.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct IdentityRows: View {
    var identity: PDIdentity

    var body: some View {
        InfoRow("Type", identity.productType)
        InfoRow("Vendor", VendorDB.label(for: identity.vendorID))
        InfoRow("Product ID", hex(identity.productID))
        if let b = identity.bcdDevice { InfoRow("bcdDevice", hex(b)) }
        InfoRow("PD revision", identity.specRevisionLabel)
        if let h = identity.header, !identity.isCable {
            InfoRow("USB host / device", "\(h.usbHostCapable ? "Yes" : "No") / \(h.usbDeviceCapable ? "Yes" : "No")")
            InfoRow("Alternate modes", h.modalOperation ? "Supported" : "None")
            if h.productTypeDFPCode != 0 { InfoRow("DFP type", h.productTypeDFP) }
            if h.connectorType != "Not specified" { InfoRow("Connector", h.connectorType) }
        }
        if let u = identity.ufp {
            InfoRow("USB capabilities", u.capabilities.joined(separator: ", "))
            InfoRow("Highest USB speed", u.usbSpeed.label)
            if !u.alternateModes.isEmpty { InfoRow("Alt modes", u.alternateModes.joined(separator: ", ")) }
        }
        if let d = identity.dfp { InfoRow("Host capabilities", d.hostCapabilities.joined(separator: ", ")) }
        if let a = identity.ama {
            InfoRow("USB over adapter", a.usbSupport)
            InfoRow("VCONN power", a.vconnPowerW.map { "\($0) W" })
        }
        if let x = identity.certStatXID, x != 0 { InfoRow("USB-IF XID", hex(Int(x), digits: 8), mono: true) }
        InfoRow("Raw VDOs", identity.vdos.map { String(format: "%08X", $0) }.joined(separator: " "), mono: true)
    }
}

struct TransportCard: View {
    var transport: Transport

    var body: some View {
        Card(title: "\(transportName(transport.kind))\(transport.tunneled ? " (tunneled)" : "")",
             symbol: transport.kind == "DisplayPort" ? "display" : transport.kind == "CIO" ? "bolt.horizontal" : "arrow.left.arrow.right") {
            InfoRow("Link", transport.active ? "Up" : "Down", emphasis: transport.active ? .green : .secondary)
            if transport.active {
                if let n = transport.deviceName { InfoRow("Device", "\(n)\(transport.manufacturer.map { " — \($0)" } ?? "")") }
                if let v = transport.vendorID { InfoRow("VID:PID", "\(hex(v)):\(hex(transport.productID))", mono: true) }
                if let r = transport.dataRate { InfoRow("Data rate", r) }
                if let g = transport.generation { InfoRow("Generation", [g, transport.signaling].compactMap { $0 }.joined(separator: " ")) }
                if let r = transport.dataRole { InfoRow("Data role", r) }
                if let l = transport.linkRate { InfoRow("Link rate", l) }
                if let l = transport.laneCount { InfoRow("Lanes", "\(l) of \(transport.maxLaneCount ?? 0)") }
                if let c = transport.sinkCount { InfoRow("Sinks", "\(c)") }
                if let h = transport.hpdState { InfoRow("Hot-plug detect", h) }
            }
            if let a = transport.authorization { InfoRow("Authorization", a) }
            if let d = transport.driverStatus { InfoRow("Driver", d) }
            if transport.restricted { InfoRow("Restricted", "Yes — blocked by accessory security", emphasis: .orange) }
            if transport.active || transport.kind == "CIO" {
                ForEach(transport.extra, id: \.self) { kv in InfoRow(kv.key, kv.value) }
            }
        }
    }
}

struct PowerSourceCard: View {
    var source: PowerSource

    var body: some View {
        Card(title: "Power source: \(source.name)", symbol: "bolt.fill") {
            if source.options.isEmpty { Text("No power options advertised").foregroundStyle(.secondary) }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
                GridRow {
                    Text("").gridColumnAlignment(.center)
                    Text("Type").foregroundStyle(.secondary)
                    Text("Voltage").foregroundStyle(.secondary)
                    Text("Current").foregroundStyle(.secondary)
                    Text("Power").foregroundStyle(.secondary)
                }
                ForEach(source.options, id: \.self) { o in
                    let won = o == source.winning
                    GridRow {
                        Image(systemName: won ? "checkmark.circle.fill" : "circle").foregroundStyle(won ? .green : .secondary)
                        Text(o.kind)
                        Text(formatV(o.voltagemV)).monospacedDigit()
                        Text(formatA(o.maxCurrentmA)).monospacedDigit()
                        Text(formatW(o.maxPowermW)).monospacedDigit().fontWeight(won ? .semibold : .regular)
                    }
                }
            }
            if source.winning != nil {
                Text("✓ marks the power contract currently in use.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct USBTreeRows: View {
    var device: USBDevice
    var depth: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: device.isHub ? "rectangle.split.3x1" : "externaldrive.connected.to.line.below")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(device.name).font(.body.weight(.medium))
                    Text("\(device.vendorName ?? VendorDB.label(for: device.vendorID)) · USB \(device.usbVersion) device · linked at \(device.negotiatedSpeed)" +
                         (device.powerAllocationmA.map { " · \($0) mA" } ?? ""))
                        .font(.caption).foregroundStyle(device.declaresSuperSpeed && !device.isSuperSpeedLink ? .orange : .secondary)
                }
            }
            .padding(.leading, CGFloat(depth) * 18)
            ForEach(model.snapshot.children(of: device)) { USBTreeRows(device: $0, depth: depth + 1) }
        }
    }
}

struct RawPropertiesText: View {
    var ids: Set<UInt64>
    var body: some View {
        let entries = PortScanner.rawEntries().filter { ids.contains($0.id) }
        Text(Report.rawDump(entries))
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Capability chain

/// Mac → Cable → Device, for data and power, highlighting the weakest link.
struct CapabilityChainView: View {
    var port: PhysicalPort
    var snapshot: Snapshot

    struct Node: Identifiable {
        let id: String
        let title: String
        let value: String
        let score: Double?   // comparable number (Gbps or W); nil = unknown
        let symbol: String
    }

    var dataNodes: [Node] {
        let tbMax = port.thunderbolt?.speed.flatMap(Self.number) ?? 40
        let macMax: Double = port.transportsSupported.contains("CIO") ? tbMax : port.transportsSupported.contains("USB3") ? 10 : 0.48
        var nodes = [Node(id: "mac", title: "This Mac", value: Self.fmtGbps(macMax), score: macMax, symbol: "laptopcomputer")]
        if let c = port.cable?.cable {
            nodes.append(Node(id: "cable", title: "Cable", value: c.usbSpeed.short, score: c.usbSpeed.gbps, symbol: "cable.connector.horizontal"))
        } else {
            nodes.append(Node(id: "cable", title: "Cable", value: "No e-marker", score: nil, symbol: "cable.connector.horizontal"))
        }
        // Device capability
        let devices = snapshot.devices(on: port).filter { $0.parentDeviceID == nil }
        if let u = port.partner?.ufp, u.usbSpeed != .unknown {
            nodes.append(Node(id: "dev", title: "Device", value: u.usbSpeed.short, score: u.usbSpeed.gbps, symbol: "externaldrive"))
        } else if let d = devices.first {
            nodes.append(Node(id: "dev", title: "Device", value: d.declaresSuperSpeed ? "USB \(d.usbVersion)" : "USB 2.0",
                              score: d.declaresSuperSpeed ? nil : 0.48, symbol: "externaldrive"))
        } else {
            nodes.append(Node(id: "dev", title: "Device", value: "—", score: nil, symbol: "externaldrive"))
        }
        nodes.append(Node(id: "link", title: "Negotiated", value: Self.linkLabel(port), score: Self.linkGbps(port), symbol: "arrow.left.arrow.right"))
        return nodes
    }

    var powerNodes: [Node]? {
        guard let src = port.activePowerSource else { return nil }
        let offered = Double(src.maxOfferedmW) / 1000
        let cableW: Double? = port.cable?.cable?.maxWatts.map(Double.init) ?? (port.cable == nil ? 60 : nil)
        let won = Double(src.winning?.maxPowermW ?? 0) / 1000
        return [
            Node(id: "chg", title: "Charger", value: String(format: "%.0f W", offered), score: offered, symbol: "powerplug"),
            Node(id: "cable", title: "Cable", value: cableW.map { String(format: "%.0f W", $0) } ?? "?", score: cableW, symbol: "cable.connector.horizontal"),
            Node(id: "mac", title: "This Mac", value: "Sink", score: nil, symbol: "laptopcomputer"),
            Node(id: "link", title: "Negotiated", value: String(format: "%.0f W", won), score: won, symbol: "bolt.fill"),
        ]
    }

    var body: some View {
        Card(title: "Weakest link", symbol: "link") {
            chain(label: "Data", nodes: dataNodes)
            if let p = powerNodes { chain(label: "Power", nodes: p) }
            Text("The capability of each part of the connection. The lowest-rated part (highlighted) limits the whole chain.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder func chain(label: String, nodes: [Node]) -> some View {
        let parts = nodes.filter { $0.id != "link" }
        let weakest = parts.compactMap(\.score).min()
        HStack(spacing: 6) {
            Text(label).font(.subheadline.weight(.semibold)).frame(width: 50, alignment: .leading)
            ForEach(Array(nodes.enumerated()), id: \.element.id) { i, n in
                if i > 0 { Image(systemName: n.id == "link" ? "equal" : "arrow.right").foregroundStyle(.tertiary) }
                let isWeak = n.id != "link" && n.score != nil && n.score == weakest && parts.compactMap(\.score).count > 1
                VStack(spacing: 3) {
                    Image(systemName: n.symbol).font(.title3)
                    Text(n.title).font(.caption).foregroundStyle(.secondary)
                    Text(n.value).font(.callout.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background((isWeak ? Color.orange : n.id == "link" ? Color.accentColor : Color.secondary).opacity(isWeak || n.id == "link" ? 0.15 : 0.07),
                            in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isWeak ? Color.orange : .clear))
            }
        }
    }

    static func number(_ s: String) -> Double? {
        let sc = Foundation.Scanner(string: s)
        sc.charactersToBeSkipped = CharacterSet.decimalDigits.inverted
        return sc.scanDouble()
    }

    static func fmtGbps(_ g: Double) -> String { g < 1 ? "\(Int(g * 1000)) Mbps" : "\(Int(g)) Gbps" }

    static func linkGbps(_ p: PhysicalPort) -> Double? {
        if p.transport("CIO")?.active == true { return p.thunderbolt?.speed.flatMap(number) }
        if let u3 = p.transport("USB3"), u3.active { return u3.dataRate.flatMap(number) ?? 5 }
        if p.transport("USB2")?.active == true { return 0.48 }
        return nil
    }

    static func linkLabel(_ p: PhysicalPort) -> String {
        if p.transport("CIO")?.active == true { return p.thunderbolt?.speed ?? "Thunderbolt" }
        if let u3 = p.transport("USB3"), u3.active { return u3.dataRate ?? "USB 3" }
        if p.transport("USB2")?.active == true { return "480 Mbps" }
        if p.transport("DisplayPort")?.active == true { return "Video only" }
        return "No data"
    }
}
