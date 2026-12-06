import Foundation

public struct PortEvent: Codable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case connected, disconnected, transportUp, transportDown, deviceAdded, deviceRemoved
        case powerChanged, chargingChanged, cableChanged, linkChanged, finding
    }
    public var id = UUID()
    public var date: Date
    public var kind: Kind
    public var portID: String?
    public var message: String
}

/// Compares two snapshots and describes what changed.
public enum EventDiff {
    public static func diff(old: Snapshot, new: Snapshot) -> [PortEvent] {
        var events: [PortEvent] = []
        let now = new.date
        func ev(_ k: PortEvent.Kind, _ port: String?, _ msg: String) {
            events.append(PortEvent(date: now, kind: k, portID: port, message: msg))
        }

        for p in new.ports {
            guard let o = old.port(p.id) else { continue }
            if p.connectionActive != o.connectionActive {
                if p.connectionActive {
                    ev(.connected, p.id, "\(p.name): connected — \(PortSummary(port: p, snapshot: new).headline)")
                } else {
                    ev(.disconnected, p.id, "\(p.name): disconnected")
                }
            }
            let up = Set(p.transportsActive).subtracting(o.transportsActive)
            let down = Set(o.transportsActive).subtracting(p.transportsActive)
            for t in up.sorted() where t != "CC" { ev(.transportUp, p.id, "\(p.name): \(t) link up" + (p.transport(t)?.dataRate.map { " (\($0))" } ?? "")) }
            for t in down.sorted() where t != "CC" { ev(.transportDown, p.id, "\(p.name): \(t) link down") }
            for t in p.transports where t.active {
                if let ot = o.transports.first(where: { $0.id == t.id && $0.active }), ot.dataRate != t.dataRate || ot.linkRate != t.linkRate || ot.laneCount != t.laneCount {
                    ev(.linkChanged, p.id, "\(p.name): \(t.kind) link changed to \(t.dataRate ?? t.linkRate ?? "?")")
                }
            }
            if p.cable?.vdos != o.cable?.vdos, p.connectionActive, let c = p.cable?.cable {
                ev(.cableChanged, p.id, "\(p.name): cable identified — \(c.isActive ? "active" : "passive"), \(c.usbSpeed.short), \(c.maxWatts.map { "\($0) W" } ?? "?")")
            }
            if p.activePowerSource?.winning != o.activePowerSource?.winning {
                if let w = p.activePowerSource?.winning {
                    ev(.powerChanged, p.id, String(format: "%@: power contract %.0f V × %.2f A (%.0f W)", p.name,
                                                   Double(w.voltagemV) / 1000, Double(w.maxCurrentmA) / 1000, Double(w.maxPowermW) / 1000))
                } else if o.activePowerSource?.winning != nil {
                    ev(.powerChanged, p.id, "\(p.name): stopped supplying power")
                }
            }
        }

        let oldIDs = Dictionary(old.usbDevices.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newIDs = Dictionary(new.usbDevices.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, d) in newIDs where oldIDs[id] == nil {
            ev(.deviceAdded, d.portID, "USB device added: \(d.name) at \(d.negotiatedSpeed)")
        }
        for (id, d) in oldIDs where newIDs[id] == nil {
            ev(.deviceRemoved, d.portID, "USB device removed: \(d.name)")
        }

        if let ob = old.battery, let nb = new.battery {
            if ob.externalConnected != nb.externalConnected {
                ev(.chargingChanged, nil, nb.externalConnected ? "External power connected" + (new.adapter?.watts.map { " (\($0) W)" } ?? "") : "Running on battery")
            } else if ob.isCharging != nb.isCharging {
                ev(.chargingChanged, nil, nb.isCharging ? "Battery started charging" : "Battery stopped charging")
            }
        }
        return events.sorted { $0.message < $1.message }
    }
}
