import Foundation

public enum Severity: Int, Codable, Comparable, Sendable, CaseIterable {
    case info = 0, notice = 1, warning = 2, critical = 3

    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    public var label: String {
        switch self {
        case .info: return "Info"
        case .notice: return "Notice"
        case .warning: return "Warning"
        case .critical: return "Critical"
        }
    }
}

public enum FindingCategory: String, Codable, Sendable {
    case cable = "Cable", data = "Data", power = "Power", display = "Display"
    case thunderbolt = "Thunderbolt", battery = "Battery", port = "Port", security = "Security", system = "System"
}

public struct Finding: Codable, Identifiable, Sendable, Hashable {
    public var id: String
    public var severity: Severity
    public var category: FindingCategory
    public var portID: String?
    public var title: String
    public var detail: String
    public var recommendation: String?
}

/// Context the diagnostics engine can't read from a single snapshot (e.g. connection churn over time).
public struct DiagnosticHistory: Sendable {
    /// Number of connect events per port in the recent window.
    public var recentConnects: [String: Int]
    public var windowSeconds: Int
    public init(recentConnects: [String: Int] = [:], windowSeconds: Int = 120) {
        self.recentConnects = recentConnects
        self.windowSeconds = windowSeconds
    }
}

public enum Diagnostics {
    public static func evaluate(_ s: Snapshot, history: DiagnosticHistory = .init()) -> [Finding] {
        var out: [Finding] = []
        if s.ports.isEmpty {
            out.append(Finding(id: "system.noports", severity: .info, category: .system, portID: nil,
                               title: "Port details unavailable",
                               detail: s.system.isAppleSilicon
                                   ? "No USB-C port controllers were found in the IORegistry."
                                   : "Per-port cable, USB-PD and e-marker details are only published on Apple silicon Macs. USB devices and power information are still shown.",
                               recommendation: nil))
        }
        for port in s.ports { out += evaluate(port: port, in: s, history: history) }
        out += evaluateUSBDevices(s)
        out += evaluatePower(s)
        return out.sorted { ($0.severity, $1.title) > ($1.severity, $0.title) }
    }

    // MARK: Per port

    static func evaluate(port: PhysicalPort, in s: Snapshot, history: DiagnosticHistory) -> [Finding] {
        var f: [Finding] = []
        let pid = port.id
        func add(_ key: String, _ sev: Severity, _ cat: FindingCategory, _ title: String, _ detail: String, _ rec: String? = nil) {
            f.append(Finding(id: "\(pid).\(key)", severity: sev, category: cat, portID: pid,
                             title: "\(port.name): \(title)", detail: detail, recommendation: rec))
        }

        if port.liquidDetected {
            add("liquid", .critical, .port, "Liquid detected",
                "The port's liquid-detection circuit reports moisture (state: \(port.liquidState ?? "unknown")). Power and data may be restricted to protect the Mac.",
                "Unplug everything from this port and let it dry completely before reconnecting.")
        }
        if port.overcurrentCount > 0 {
            add("overcurrent", .warning, .port, "Over-current events recorded",
                "This port has shut off power \(port.overcurrentCount) time(s) since boot because a device drew too much current.",
                "Try a different cable or a powered hub; a shorted cable or faulty device is the usual cause.")
        }
        if let n = history.recentConnects[pid], n >= 3 {
            add("flapping", .warning, .cable, "Unstable connection",
                "The port connected \(n) times in the last \(history.windowSeconds / 60) minutes.",
                "A loose plug, worn cable or debris in the port can cause repeated disconnects. Try another cable and check the port for lint.")
        }

        guard port.connectionActive else { return f }

        // Security / accessory authorisation
        if port.authorizationPending {
            add("auth.pending", .warning, .security, "Waiting for accessory approval",
                "macOS is waiting for you to allow this accessory. Until then, only power is available.",
                "Unlock your Mac and click Allow in the accessory prompt (System Settings › Privacy & Security › Allow accessories to connect).")
        }
        if let a = port.authorizationStatus, a.localizedCaseInsensitiveContains("denied") {
            add("auth.denied", .warning, .security, "Accessory was denied",
                "Data connections to this accessory were blocked (\(a)).",
                "Change the setting under System Settings › Privacy & Security › Allow accessories to connect, then reconnect.")
        }

        let usb2 = port.transport("USB2"), usb3 = port.transport("USB3")
        let cio = port.transport("CIO"), dp = port.transport("DisplayPort")
        let dataActive = [usb2, usb3, cio, dp].contains { $0?.active == true }
        let cableVDO = port.cable?.cable
        let supportsSuperSpeed = port.transportsSupported.contains("USB3")
        let supportsCIO = port.transportsSupported.contains("CIO")

        for t in port.transports where t.active {
            if let d = t.driverStatus, !["Ready", "Not Monitored"].contains(d) {
                add("driver.\(t.id)", .warning, .data, "\(t.kind) driver not ready",
                    "The \(t.kind) transport is active but its driver status is “\(d)”.",
                    "Reconnect the device; if it persists, restart the Mac.")
            }
        }

        // USB 3-capable device stuck at USB 2 on this port
        let rootDevices = s.devices(on: port).filter { $0.parentDeviceID == nil }
        if usb2?.active == true, usb3?.active != true, cio?.active != true, supportsSuperSpeed {
            let ssDevices = rootDevices.filter(\.declaresSuperSpeed)
            if !ssDevices.isEmpty || cableVDO?.usbSpeed == .usb2 {
                let names = ssDevices.map(\.name).joined(separator: ", ")
                let cause: String
                if cableVDO?.usbSpeed == .usb2 {
                    cause = "The cable's e-marker says it only carries USB 2.0 data."
                } else if port.cable == nil {
                    cause = "No e-marker was found, which is typical of USB 2.0-only charging cables."
                } else {
                    cause = "The cable or an adapter in the chain is the likely limit."
                }
                add("usb2only", .warning, .cable, "Running at USB 2.0 speed",
                    (names.isEmpty ? "The device" : names) + " supports USB 3 but is connected at 480 Mbps. " + cause,
                    "Use a USB 3 (5 Gbps or faster) or Thunderbolt/USB4 cable, and connect directly without adapters.")
            }
        }

        // Cable e-marker is slower than the partner says it can go
        if let c = cableVDO, let partnerSpeed = port.partner?.ufp?.usbSpeed, partnerSpeed != .unknown, c.usbSpeed != .unknown,
           c.usbSpeed < partnerSpeed {
            add("cable.bottleneck", .warning, .cable, "Cable limits data speed",
                "The device advertises \(partnerSpeed.label), but the cable is only rated for \(c.usbSpeed.label).",
                "Use a cable rated for \(partnerSpeed.short) or faster to get full speed.")
        }

        // Cable capability vs. what the Mac's port can do
        if let c = cableVDO, dataActive, supportsCIO, c.usbSpeed != .unknown, c.usbSpeed < .gen3, cio?.active != true {
            add("cable.capability", .info, .cable, "Cable is rated \(c.usbSpeed.short)",
                "This cable's e-marker advertises \(c.usbSpeed.label). The port supports Thunderbolt/USB4 at up to 40 Gbps, so a Thunderbolt or USB4 device would be limited by this cable.",
                nil)
        }

        if port.isUSBC, port.cable == nil, port.partner != nil, port.activePowerSource == nil {
            add("cable.nomarker", .info, .cable, "No e-marker in cable",
                "The cable didn't answer an e-marker query. Unmarked USB-C cables are limited to 3 A (60 W) and often carry USB 2.0 data only. (USB-C to USB-A/B cables never have e-markers.)",
                nil)
        }

        if port.activeCable || cableVDO?.isActive == true {
            var d = "An active cable with signal conditioning electronics is connected."
            if let v2 = cableVDO?.activeVDO2 {
                d += " \(v2.physicalConnection), \(v2.activeElement.lowercased()), \(v2.lanes) lane(s)"
                d += v2.usb4Supported ? ", USB4 capable." : ", not USB4 capable."
            }
            add("cable.active", .info, .cable, port.opticalCable ? "Optical active cable" : "Active cable", d, nil)
        }

        if cableVDO?.eprCapable == true {
            add("cable.epr", .info, .cable, "EPR (240 W) cable",
                "This cable supports USB PD Extended Power Range up to \(cableVDO!.maxVoltageV) V.", nil)
        }

        // Charging through this port
        if let src = port.activePowerSource, let win = src.winning {
            let offeredMax = src.options.max(by: { $0.maxPowermW < $1.maxPowermW })
            if port.isUSBC, let offeredMax, offeredMax.maxCurrentmA > 3000 {
                let cableLimit = cableVDO?.maxCurrentmA ?? 3000
                if cableLimit <= 3000 {
                    add("power.cablelimit", .warning, .power, "Cable limits charging",
                        String(format: "The charger can deliver %.0f W (%.1f A), but the cable is only rated for 3 A, capping charging at about %.0f W.",
                               Double(offeredMax.maxPowermW) / 1000, Double(offeredMax.maxCurrentmA) / 1000,
                               Double(offeredMax.voltagemV) * 3 / 1000),
                        "Use a 5 A (100 W or 240 W) e-marked USB-C cable.")
                }
            }
            if let offeredMax, win.maxPowermW + 2000 < offeredMax.maxPowermW {
                add("power.belowmax", .notice, .power, "Not using the charger's highest power level",
                    String(format: "Negotiated %.0f W but the charger offers up to %.0f W.",
                           Double(win.maxPowermW) / 1000, Double(offeredMax.maxPowermW) / 1000),
                    "This can be normal (the Mac picks the level it needs) or a sign that the cable can't carry more current.")
            }
        }

        // DisplayPort
        if let dp, dp.active {
            if let r = dp.linkRate, r == "No Link" {
                add("dp.nolink", .warning, .display, "DisplayPort has no link",
                    "Alternate mode is active but no DisplayPort link was trained.",
                    "Check the display input selection, try a different cable or reconnect the display.")
            }
            if let l = dp.laneCount, let m = dp.maxLaneCount, l > 0, l < m {
                add("dp.lanes", .info, .display, "DisplayPort using \(l) of \(m) lanes",
                    "Part of the cable's high-speed lanes are being used for USB data, halving display bandwidth. High-resolution or high-refresh displays may be limited.",
                    "Use a Thunderbolt connection, or a display/dock mode that dedicates all four lanes to video.")
            }
        } else if port.hpdAsserted, dp?.active != true {
            add("dp.hpd", .notice, .display, "Display detected but not active",
                "Hot-plug detect is asserted but DisplayPort is not running.", "Reconnect the display or check its input source.")
        }

        // Thunderbolt link speed
        if let cio, cio.active, let speed = port.thunderbolt?.speed, let gbps = Self.gbps(in: speed), gbps < 40 {
            add("tb.slow", .warning, .thunderbolt, "Thunderbolt link below full speed",
                "The Thunderbolt/USB4 link is running at \(speed) instead of up to 40 Gb/s.",
                "Use a certified Thunderbolt 4/USB4 40 Gbps cable (passive cables longer than ~1 m are often limited to 20 Gb/s).")
        }

        if !dataActive && port.activePowerSource == nil && !port.isMagSafe {
            let partner = port.partner
            add("nodata", .notice, .data, "No data connection",
                "Something is connected, but no USB, Thunderbolt or DisplayPort link came up." +
                    (partner == nil ? "" : " The device does respond to USB Power Delivery."),
                "If you expected data: the cable may be charge-only, or the device may be off or waiting for approval.")
        }
        return f
    }

    // MARK: USB devices behind hubs

    static func evaluateUSBDevices(_ s: Snapshot) -> [Finding] {
        var f: [Finding] = []
        for d in s.usbDevices where d.parentDeviceID != nil && d.declaresSuperSpeed && !d.isSuperSpeedLink && !d.isHub {
            if let parent = s.usbDevices.first(where: { $0.id == d.parentDeviceID }), parent.isSuperSpeedLink || parent.declaresSuperSpeed {
                f.append(Finding(id: "usb.\(d.id).hs", severity: .notice, category: .data, portID: d.portID,
                                 title: "\(d.name) running at USB 2.0 speed",
                                 detail: "\(d.name) declares USB \(d.usbVersion) support but is connected at \(d.negotiatedSpeed) behind \(parent.name).",
                                 recommendation: "Plug it into a USB 3 port on the hub, or check that its own cable is USB 3 capable."))
            }
        }
        return f
    }

    // MARK: Power & battery

    static func evaluatePower(_ s: Snapshot) -> [Finding] {
        var f: [Finding] = []
        if let a = s.adapter, let w = a.watts, w > 0, w < 30 {
            f.append(Finding(id: "power.lowwatt", severity: .warning, category: .power, portID: nil,
                             title: "Low-power charger (\(w) W)",
                             detail: "The connected power source provides \(w) W. The Mac may charge very slowly or drain under load.",
                             recommendation: "Use a charger rated at least as high as the one that came with this Mac."))
        }
        if let b = s.battery {
            if b.externalConnected, !b.isCharging, !b.fullyCharged, let r = b.notChargingReason, r != 0 {
                f.append(Finding(id: "battery.notcharging", severity: .notice, category: .battery, portID: nil,
                                 title: "Connected to power but not charging",
                                 detail: "The charger reports a not-charging reason code 0x\(String(r, radix: 16)). Common causes are Optimized Battery Charging, a charge limit, high temperature, or a power source too weak for the current load.",
                                 recommendation: nil))
            }
            if b.externalConnected, b.isCharging, let r = b.slowChargingReason, r != 0 {
                f.append(Finding(id: "battery.slow", severity: .notice, category: .battery, portID: nil,
                                 title: "Slow charging",
                                 detail: "The charger reports a slow-charging reason code 0x\(String(r, radix: 16)) (e.g. low-power adapter, temperature or cable limit).",
                                 recommendation: nil))
            }
            if b.externalConnected, !b.isCharging, !b.fullyCharged, let a = b.amperagemA, a < -100 {
                f.append(Finding(id: "battery.draining", severity: .warning, category: .power, portID: nil,
                                 title: "Battery draining while plugged in",
                                 detail: "The Mac is drawing \(abs(a)) mA from the battery even though external power is connected — the power source can't keep up with demand.",
                                 recommendation: "Use a higher-wattage charger and a 5 A cable."))
            }
            if let t = b.thermallyLimitedSeconds, t > 0 {
                f.append(Finding(id: "battery.thermal", severity: .info, category: .battery, portID: nil,
                                 title: "Charging was thermally limited",
                                 detail: "Charging has been slowed for \(t) s because of temperature.", recommendation: "Keep the Mac in a cooler place while charging."))
            }
            if let temp = b.temperatureC, temp >= 42 {
                f.append(Finding(id: "battery.hot", severity: .warning, category: .battery, portID: nil,
                                 title: String(format: "Battery is hot (%.0f °C)", temp),
                                 detail: "High temperatures slow charging and age the battery faster.", recommendation: nil))
            }
            if let h = b.healthPercent, h < 80 {
                f.append(Finding(id: "battery.health", severity: .warning, category: .battery, portID: nil,
                                 title: String(format: "Battery capacity at %.0f%%", h),
                                 detail: "The battery holds \(b.maxCapacitymAh ?? 0) of its \(b.designCapacitymAh ?? 0) mAh design capacity.",
                                 recommendation: "Consider a battery service."))
            }
            let c = b.cellVoltagesmV.filter { $0 > 0 }
            if c.count > 1, let mx = c.max(), let mn = c.min(), mx - mn > 100 {
                f.append(Finding(id: "battery.imbalance", severity: .notice, category: .battery, portID: nil,
                                 title: "Battery cells imbalanced",
                                 detail: "Cell voltages differ by \(mx - mn) mV (\(c.map(String.init).joined(separator: ", ")) mV).",
                                 recommendation: "This usually self-corrects after a full charge; if it persists, have the battery checked."))
            }
        }
        if let t = s.telemetry, let load = t.systemLoadmW, let inW = t.systemPowerInmW, inW > 0, load > inW + 5000 {
            f.append(Finding(id: "power.load", severity: .notice, category: .power, portID: nil,
                             title: "System load exceeds incoming power",
                             detail: String(format: "System is using %.0f W while %.0f W is coming in; the battery is making up the difference.",
                                            Double(load) / 1000, Double(inW) / 1000), recommendation: nil))
        }
        return f
    }

    static func gbps(in s: String) -> Double? {
        let scanner = Foundation.Scanner(string: s)
        scanner.charactersToBeSkipped = CharacterSet.decimalDigits.inverted
        return scanner.scanDouble()
    }
}
