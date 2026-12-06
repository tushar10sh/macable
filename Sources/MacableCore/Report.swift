import Foundation

public enum Report {
    public struct Document: Codable {
        public var generator: String
        public var snapshot: Snapshot
        public var findings: [Finding]
        public var events: [PortEvent]
    }

    static func mask(_ s: String?) -> String? {
        guard let s, s.count > 4 else { return s }
        return String(repeating: "•", count: 4) + s.suffix(4)
    }

    /// Returns a copy with serial numbers reduced to their last four characters.
    public static func redacted(_ s: Snapshot) -> Snapshot {
        var c = s
        c.usbDevices = c.usbDevices.map { var d = $0; d.serial = mask(d.serial); return d }
        let serial = mask(c.adapter?.serial)
        c.adapter?.serial = serial
        return c
    }

    public static func json(_ snapshot: Snapshot, findings: [Finding], events: [PortEvent] = [], redact: Bool = true) -> Data {
        let doc = Document(generator: "Macable", snapshot: redact ? redacted(snapshot) : snapshot, findings: findings, events: events)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return (try? enc.encode(doc)) ?? Data()
    }

    public static func text(_ s: Snapshot, findings: [Finding], events: [PortEvent] = [], redact: Bool = true) -> String {
        let s = redact ? redacted(s) : s
        var out: [String] = []
        let df = ISO8601DateFormatter()
        out.append("Macable report — \(df.string(from: s.date))")
        out.append("\(s.system.model) · \(s.system.osVersion) · \(s.system.isAppleSilicon ? "Apple silicon" : "Intel")")
        out.append("")

        out.append("== Diagnostics ==")
        let issues = findings.filter { $0.severity >= .notice }
        if issues.isEmpty { out.append("No problems found" + (findings.isEmpty ? "." : " (\(findings.count) informational note\(findings.count == 1 ? "" : "s")).")) }
        for f in findings {
            out.append("[\(f.severity.label.uppercased())] \(f.title)")
            out.append("    \(f.detail)")
            if let r = f.recommendation { out.append("    → \(r)") }
        }
        out.append("")

        for p in s.ports {
            let sum = PortSummary(port: p, snapshot: s)
            out.append("== \(p.name) (\(p.portTypeDescription)) ==")
            out.append("Status:     \(sum.headline)")
            if let d = sum.data { out.append("Data:       \(d)") }
            if let c = sum.cable { out.append("Cable:      \(c)") }
            if let pw = sum.power { out.append("Power:      \(pw)") }
            out.append("Transports: supported \(p.transportsSupported.joined(separator: ", ")); active \(p.transportsActive.joined(separator: ", "))")
            if let a = p.authorizationStatus { out.append("Accessory:  \(a)") }
            for t in p.transports where t.active && t.kind != "CC" {
                var line = "  \(t.kind)\(t.tunneled ? " (tunneled)" : ""):"
                if let r = t.dataRate { line += " \(r)" }
                if let g = t.signaling { line += " \(g)" }
                if let r = t.linkRate { line += " link \(r)" }
                if let l = t.laneCount { line += " lanes \(l)/\(t.maxLaneCount ?? 0)" }
                if let n = t.deviceName { line += " — \(n)" }
                if let a = t.authorization { line += " [\(a)]" }
                out.append(line)
                for kv in t.extra { out.append("      \(kv.key): \(kv.value)") }
            }
            for id in [p.partner, p.cable, p.cableFarEnd].compactMap({ $0 }) {
                out.append(contentsOf: identityLines(id).map { "  " + $0 })
            }
            for src in p.powerSources {
                out.append("  Power source \(src.name):")
                for o in src.options { out.append("    \(o == src.winning ? "▶" : " ") \(o.label)") }
            }
            if let tb = p.thunderbolt {
                out.append("  Thunderbolt: \(tb.speed ?? "?") · \(tb.status ?? "")")
                for d in tb.devices { out.append("    \(d.name) (\(d.vendor ?? "?"))") }
            }
            if p.overcurrentCount > 0 || p.liquidDetected {
                out.append("  Over-current events: \(p.overcurrentCount); liquid detected: \(p.liquidDetected ? "YES" : "no")")
            }
            out.append("  Plug events since boot: \(p.plugEventCount)")
            out.append("")
        }

        out.append("== USB devices ==")
        func walk(_ d: USBDevice, _ depth: Int) {
            let pad = String(repeating: "  ", count: depth + 1)
            out.append("\(pad)\(d.name) — \(d.vendorName ?? VendorDB.label(for: d.vendorID)) [\(String(format: "%04x:%04x", d.vendorID, d.productID))] USB \(d.usbVersion), \(d.negotiatedSpeed)" + (d.powerAllocationmA.map { ", \($0) mA" } ?? ""))
            for c in s.children(of: d) { walk(c, depth + 1) }
        }
        let roots = s.usbDevices.filter { $0.parentDeviceID == nil }
        if roots.isEmpty { out.append("  (none)") }
        for r in roots { walk(r, 0) }
        out.append("")

        out.append("== Power ==")
        if let a = s.adapter {
            out.append("Adapter: \(a.name ?? a.description ?? "Unknown") — \(a.watts.map { "\($0) W" } ?? "?") (\(a.manufacturer ?? "?"))")
            for (i, o) in a.options.enumerated() { out.append("  \(i == a.selectedIndex ? "▶" : " ") \(o.label)") }
        } else { out.append("Adapter: none") }
        if let t = s.telemetry {
            out.append(String(format: "System power in: %.1f W (%.2f V × %.2f A); system load %.1f W",
                              Double(t.systemPowerInmW ?? 0) / 1000, Double(t.systemVoltageInmV ?? 0) / 1000,
                              Double(t.systemCurrentInmA ?? 0) / 1000, Double(t.systemLoadmW ?? 0) / 1000))
        }
        if let b = s.battery {
            out.append("Battery: \(b.percent ?? 0)% · \(b.isCharging ? "charging" : b.externalConnected ? "on AC, not charging" : "discharging") · \(b.cycleCount ?? 0) cycles" +
                       (b.healthPercent.map { String(format: " · %.0f%% health", $0) } ?? "") +
                       (b.temperatureC.map { String(format: " · %.1f °C", $0) } ?? ""))
        }

        if !events.isEmpty {
            out.append("")
            out.append("== Recent events ==")
            let tf = DateFormatter(); tf.dateFormat = "HH:mm:ss"
            for e in events.suffix(50) { out.append("\(tf.string(from: e.date))  \(e.message)") }
        }
        return out.joined(separator: "\n")
    }

    public static func identityLines(_ id: PDIdentity) -> [String] {
        var l = ["\(id.address) — \(id.productType)" + (id.specRevisionLabel.map { " · \($0)" } ?? "")]
        l.append("  Vendor: \(VendorDB.label(for: id.vendorID))  Product: \(id.productID.map { String(format: "0x%04X", $0) } ?? "—")")
        if let h = id.header, !id.isCable {
            l.append("  Host-capable: \(h.usbHostCapable ? "yes" : "no"), device-capable: \(h.usbDeviceCapable ? "yes" : "no"), alt modes: \(h.modalOperation ? "yes" : "no"), DFP: \(h.productTypeDFP)")
        }
        if let c = id.cable {
            l.append("  Speed: \(c.usbSpeed.label)")
            l.append("  Current: \(c.maxCurrentmA.map { "\(Double($0) / 1000) A" } ?? "?") at up to \(c.maxVoltageV) V" + (c.maxWatts.map { " (\($0) W)" } ?? "") + (c.eprCapable ? " · EPR" : ""))
            l.append("  Length: \(c.latency) · Plug: \(c.plugType) · \(c.termination)")
            if let v2 = c.activeVDO2 {
                l.append("  Active: \(v2.physicalConnection), \(v2.activeElement), \(v2.lanes) lane(s), USB4 \(v2.usb4Supported ? "yes" : "no"), USB 3.2 \(v2.usb32Supported ? "yes" : "no")")
            }
        }
        if let u = id.ufp {
            l.append("  UFP: \(u.capabilities.joined(separator: ", ")) · max \(u.usbSpeed.label)" + (u.alternateModes.isEmpty ? "" : " · \(u.alternateModes.joined(separator: ", "))"))
        }
        if let d = id.dfp { l.append("  DFP: \(d.hostCapabilities.joined(separator: ", "))") }
        if let a = id.ama { l.append("  Alt Mode Adapter: \(a.usbSupport)") }
        l.append("  VDOs: " + id.vdos.map { String(format: "%08X", $0) }.joined(separator: " "))
        return l
    }

    public static func rawDump(_ entries: [RegistryEntry]) -> String {
        entries.map { e in
            "+-o \(e.name)  <class \(e.className), id 0x\(String(e.id, radix: 16))>\n" + PlistValue.describe(e.props.raw)
        }.joined(separator: "\n\n")
    }
}
