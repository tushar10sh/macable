import Foundation

public struct KeyValue: Codable, Hashable, Sendable {
    public var key: String
    public var value: String
    public init(_ key: String, _ value: String) { self.key = key; self.value = value }
}

/// One transport (CC, USB2, USB3, CIO/Thunderbolt, DisplayPort) on a physical port.
public struct Transport: Codable, Identifiable, Sendable {
    public var id: String
    public var kind: String
    public var active: Bool
    public var tunneled: Bool
    public var dataRate: String?
    public var generation: String?
    public var signaling: String?
    public var dataRole: String?
    public var authorization: String?
    public var authorizationRequired: Bool
    public var driverStatus: String?
    public var restricted: Bool
    // Directly attached USB device, as seen by this transport
    public var deviceName: String?
    public var manufacturer: String?
    public var vendorID: Int?
    public var productID: Int?
    // DisplayPort
    public var linkRate: String?
    public var laneCount: Int?
    public var maxLaneCount: Int?
    public var sinkCount: Int?
    public var hpdState: String?
    public var role: String?
    /// Every other "...Description" property, for transports we don't model explicitly (e.g. CIO).
    public var extra: [KeyValue]
}

public struct PowerOption: Codable, Hashable, Sendable {
    public var kind: String
    public var voltagemV: Int
    public var maxCurrentmA: Int
    public var maxPowermW: Int

    public var label: String {
        String(format: "%@ %.1f V @ %.2f A (%.0f W)", kind, Double(voltagemV) / 1000,
               Double(maxCurrentmA) / 1000, Double(maxPowermW) / 1000)
    }
}

public struct PowerSource: Codable, Identifiable, Sendable {
    public var id: String { name }
    public var name: String
    public var type: Int
    public var options: [PowerOption]
    public var winning: PowerOption?
    public var maxOfferedmW: Int { options.map(\.maxPowermW).max() ?? 0 }
}

public struct ThunderboltLink: Codable, Sendable {
    public var receptacle: Int
    public var speed: String?
    public var status: String?
    public var devices: [ThunderboltDevice]
}

public struct ThunderboltDevice: Codable, Sendable, Identifiable {
    public var id: String { name + (uid ?? "") }
    public var name: String
    public var vendor: String?
    public var speed: String?
    public var uid: String?
}

public struct PhysicalPort: Codable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var portType: Int
    public var portTypeDescription: String
    public var portNumber: Int
    public var connectionActive: Bool
    public var transportsSupported: [String]
    public var transportsProvisioned: [String]
    public var transportsActive: [String]
    public var plugOrientation: Int?
    public var activeCable: Bool
    public var opticalCable: Bool
    public var usbConnectString: String?
    public var superSpeedActive: Bool
    public var authorizationStatus: String?
    public var authorizationPending: Bool
    public var liquidDetected: Bool
    public var liquidState: String?
    public var overcurrentCount: Int
    public var plugEventCount: Int
    public var connectionCount: Int
    public var firmwareVersion: String?
    public var displayPortPinAssignment: Int?
    public var hpdAsserted: Bool
    public var transports: [Transport]
    public var partner: PDIdentity?
    public var cable: PDIdentity?
    public var cableFarEnd: PDIdentity?
    public var powerSources: [PowerSource]
    public var powerInActive: Bool
    public var thunderbolt: ThunderboltLink?
    public var usbDeviceIDs: [UInt64]
    public var registryIDs: [UInt64]

    public func transport(_ kind: String) -> Transport? { transports.first { $0.kind == kind } }
    public var isUSBC: Bool { portTypeDescription.localizedCaseInsensitiveContains("USB-C") }
    public var isMagSafe: Bool { portTypeDescription.localizedCaseInsensitiveContains("MagSafe") }
    public var activePowerSource: PowerSource? { powerSources.first { $0.winning != nil } }
}

public struct USBDevice: Codable, Identifiable, Sendable {
    public var id: UInt64
    public var parentDeviceID: UInt64?
    public var name: String
    public var vendorName: String?
    public var vendorID: Int
    public var productID: Int
    public var serial: String?
    public var bcdUSB: Int
    public var deviceClass: Int
    public var speedCode: Int?
    public var linkSpeedBps: Int64?
    public var locationID: Int
    public var powerAllocationmA: Int?
    public var builtIn: Bool
    public var portID: String?

    public var isHub: Bool { deviceClass == 9 }

    public var usbVersion: String {
        let major = (bcdUSB >> 8) & 0xFF
        let minor = (bcdUSB >> 4) & 0xF
        let sub = bcdUSB & 0xF
        return sub == 0 ? "\(String(major, radix: 16)).\(minor)" : "\(String(major, radix: 16)).\(minor).\(sub)"
    }

    /// Device descriptor declares SuperSpeed support (bcdUSB >= 3.0).
    public var declaresSuperSpeed: Bool { bcdUSB >= 0x0300 }

    public var negotiatedSpeed: String {
        if let bps = linkSpeedBps, bps > 0 { return Self.formatBps(bps) }
        switch speedCode {
        case 0: return "1.5 Mbps (Low Speed)"
        case 1: return "12 Mbps (Full Speed)"
        case 2: return "480 Mbps (High Speed)"
        case 3: return "5 Gbps (SuperSpeed)"
        case 4: return "10 Gbps (SuperSpeed+)"
        case 5: return "20 Gbps (SuperSpeed+ x2)"
        default: return "Unknown"
        }
    }

    public var isSuperSpeedLink: Bool {
        if let bps = linkSpeedBps, bps > 0 { return bps >= 5_000_000_000 }
        return (speedCode ?? 0) >= 3
    }

    static func formatBps(_ bps: Int64) -> String {
        let d = Double(bps)
        let base: String
        if d >= 1e9 { base = String(format: "%g Gbps", d / 1e9) } else { base = String(format: "%g Mbps", d / 1e6) }
        switch bps {
        case 1_500_000: return base + " (Low Speed)"
        case 12_000_000: return base + " (Full Speed)"
        case 480_000_000: return base + " (High Speed)"
        case 5_000_000_000: return base + " (SuperSpeed)"
        case 10_000_000_000: return base + " (SuperSpeed+)"
        case 20_000_000_000: return base + " (SuperSpeed+ 2x2)"
        default: return base
        }
    }
}

public struct AdapterInfo: Codable, Sendable {
    public var name: String?
    public var manufacturer: String?
    public var description: String?
    public var watts: Int?
    public var voltagemV: Int?
    public var currentmA: Int?
    public var model: String?
    public var firmwareVersion: String?
    public var hardwareVersion: String?
    public var serial: String?
    public var isWireless: Bool
    public var options: [PowerOption]
    public var selectedIndex: Int?
}

public struct BatteryInfo: Codable, Sendable {
    public var percent: Int?
    public var isCharging: Bool
    public var externalConnected: Bool
    public var fullyCharged: Bool
    public var cycleCount: Int?
    public var designCapacitymAh: Int?
    public var maxCapacitymAh: Int?
    public var currentCapacitymAh: Int?
    public var temperatureC: Double?
    public var voltagemV: Int?
    public var amperagemA: Int?
    public var cellVoltagesmV: [Int]
    public var timeRemainingMin: Int?
    public var notChargingReason: Int?
    public var slowChargingReason: Int?
    public var chargerInhibitReason: Int?
    public var chargingCurrentmA: Int?
    public var chargingVoltagemV: Int?
    public var thermallyLimitedSeconds: Int?
    public var optimizedChargingEngaged: Bool?

    public var healthPercent: Double? {
        guard let d = designCapacitymAh, d > 0, let m = maxCapacitymAh else { return nil }
        return Double(m) / Double(d) * 100
    }

    public var batteryPowerW: Double? {
        guard let v = voltagemV, let a = amperagemA else { return nil }
        return Double(v) * Double(a) / 1_000_000
    }
}

public struct PowerTelemetry: Codable, Sendable {
    public var systemPowerInmW: Int?
    public var systemVoltageInmV: Int?
    public var systemCurrentInmA: Int?
    public var systemLoadmW: Int?
    public var adapterEfficiencyLossmW: Int?
    public var wallEnergyEstimatemW: Int?
}

public struct SystemInfo: Codable, Sendable {
    public var model: String
    public var osVersion: String
    public var isAppleSilicon: Bool
}

public struct Snapshot: Codable, Sendable {
    public var date: Date
    public var system: SystemInfo
    public var ports: [PhysicalPort]
    public var usbDevices: [USBDevice]
    public var adapter: AdapterInfo?
    public var battery: BatteryInfo?
    public var telemetry: PowerTelemetry?

    public func port(_ id: String?) -> PhysicalPort? { ports.first { $0.id == id } }
    public func devices(on port: PhysicalPort) -> [USBDevice] { usbDevices.filter { $0.portID == port.id } }
    public func children(of device: USBDevice) -> [USBDevice] { usbDevices.filter { $0.parentDeviceID == device.id } }
}
