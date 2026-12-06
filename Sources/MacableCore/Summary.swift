import Foundation

/// Human-readable one-liners describing what a port is doing right now.
public struct PortSummary: Sendable {
    public var connected: Bool
    public var headline: String
    public var data: String?
    public var cable: String?
    public var power: String?
    public var symbol: String

    public init(port: PhysicalPort, snapshot: Snapshot) {
        connected = port.connectionActive
        let usb3 = port.transport("USB3"), usb2 = port.transport("USB2")
        let cio = port.transport("CIO"), dp = port.transport("DisplayPort")

        // What is plugged in
        var name: String?
        if let t = [usb3, usb2].compactMap({ $0 }).first(where: { $0.active && $0.deviceName != nil }) {
            name = t.deviceName
        } else if let root = snapshot.devices(on: port).first(where: { $0.parentDeviceID == nil }) {
            name = root.name
        } else if let tb = port.thunderbolt?.devices.first(where: { _ in cio?.active == true }) {
            name = tb.name
        } else if let p = port.partner {
            let vendor = p.vendorName ?? (p.vendorID.map { String(format: "VID 0x%04X", $0) })
            name = [vendor, p.header?.productTypeUFP == "Not a UFP" ? nil : p.header?.productTypeUFP]
                .compactMap { $0 }.joined(separator: " ")
        }
        if port.activePowerSource != nil, name == nil { name = port.isMagSafe ? "Power adapter" : "Charger" }
        headline = port.connectionActive ? (name?.isEmpty == false ? name! : "Connected") : "Nothing connected"

        // Data
        var dataParts: [String] = []
        if let cio, cio.active {
            dataParts.append("Thunderbolt/USB4" + (port.thunderbolt?.speed.map { " · \($0)" } ?? ""))
        }
        if let usb3, usb3.active {
            let gen = usb3.signaling.map { "USB 3 \($0)" } ?? usb3.generation ?? "USB 3"
            dataParts.append(gen + (usb3.dataRate.map { " · \($0)" } ?? "") + (usb3.tunneled ? " (tunneled)" : ""))
        } else if let usb2, usb2.active {
            dataParts.append("USB 2.0 · 480 Mbps")
        }
        if let dp, dp.active {
            var s = "DisplayPort"
            if let l = dp.laneCount, l > 0 { s += " \(l)-lane" }
            if let r = dp.linkRate, r != "No Link" { s += " · \(r)" }
            dataParts.append(s)
        }
        data = dataParts.isEmpty ? (port.connectionActive ? "No data connection" : nil) : dataParts.joined(separator: " + ")

        // Cable
        if port.connectionActive, port.isUSBC {
            if let c = port.cable?.cable {
                var s = c.isActive ? "Active cable" : "Passive cable"
                s += " · \(c.usbSpeed.short)"
                if let w = c.maxWatts, let a = c.maxCurrentmA { s += " · \(a / 1000) A / \(w) W" }
                if let m = c.approxLengthMeters, m < 50 { s += " · ~\(Int(m)) m" }
                if let v = port.cable?.vendorName { s += " · \(v)" }
                cable = s
            } else if port.cable != nil {
                cable = "E-marked cable (unrecognised VDO)"
            } else {
                cable = "No e-marker · ≤3 A / 60 W"
            }
        }

        // Power
        if let src = port.activePowerSource, let w = src.winning {
            power = String(format: "Charging Mac · %.0f V × %.2f A = %.0f W", Double(w.voltagemV) / 1000,
                           Double(w.maxCurrentmA) / 1000, Double(w.maxPowermW) / 1000)
        }

        if !port.connectionActive { symbol = "circle.dashed" }
        else if cio?.active == true { symbol = "bolt.horizontal.fill" }
        else if dp?.active == true { symbol = "display" }
        else if usb3?.active == true || usb2?.active == true { symbol = "cable.connector" }
        else if power != nil { symbol = "powerplug.fill" }
        else { symbol = "cable.connector" }
    }
}
