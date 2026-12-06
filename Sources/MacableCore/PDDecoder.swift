import Foundation

/// USB data rate classes, as advertised in PD Discover Identity VDOs.
public enum USBSpeedClass: Int, Codable, Comparable, Sendable {
    case usb2 = 0
    case gen1 = 1
    case gen2 = 2
    case gen3 = 3
    case gen4 = 4
    case unknown = 99

    public init(pdCode: UInt32) {
        self = USBSpeedClass(rawValue: Int(pdCode)) ?? .unknown
    }

    /// Fastest total data rate in Gbit/s.
    public var gbps: Double {
        switch self {
        case .usb2: return 0.48
        case .gen1: return 5
        case .gen2: return 10
        case .gen3: return 40
        case .gen4: return 80
        case .unknown: return 0
        }
    }

    public var label: String {
        switch self {
        case .usb2: return "USB 2.0 (480 Mbps)"
        case .gen1: return "USB 3.2 Gen 1 (5 Gbps)"
        case .gen2: return "USB 3.2 Gen 2 / USB4 Gen 2 (10–20 Gbps)"
        case .gen3: return "USB4 Gen 3 / Thunderbolt (40 Gbps)"
        case .gen4: return "USB4 Gen 4 (80 Gbps)"
        case .unknown: return "Unknown"
        }
    }

    public var short: String {
        switch self {
        case .usb2: return "USB 2.0"
        case .gen1: return "5 Gbps"
        case .gen2: return "10 Gbps"
        case .gen3: return "40 Gbps"
        case .gen4: return "80 Gbps"
        case .unknown: return "?"
        }
    }

    public static func < (a: Self, b: Self) -> Bool { a.gbps < b.gbps }
}

/// Decoded ID Header VDO (USB PD 3.x, 6.4.4.3.1.1).
public struct IDHeader: Codable, Sendable {
    public var raw: UInt32
    public var usbHostCapable: Bool
    public var usbDeviceCapable: Bool
    public var productTypeUFPCode: Int
    public var productTypeUFP: String
    public var modalOperation: Bool
    public var productTypeDFPCode: Int
    public var productTypeDFP: String
    public var connectorType: String
    public var vendorID: Int

    public init(raw: UInt32, isCablePlug: Bool) {
        self.raw = raw
        usbHostCapable = raw.bit(31)
        usbDeviceCapable = raw.bit(30)
        productTypeUFPCode = Int(raw.bits(29, 27))
        modalOperation = raw.bit(26)
        productTypeDFPCode = Int(raw.bits(25, 23))
        vendorID = Int(raw.bits(15, 0))

        if isCablePlug {
            switch productTypeUFPCode {
            case 0: productTypeUFP = "Not a cable plug"
            case 3: productTypeUFP = "Passive Cable"
            case 4: productTypeUFP = "Active Cable"
            case 6: productTypeUFP = "VCONN-Powered Device"
            default: productTypeUFP = "Reserved (\(productTypeUFPCode))"
            }
        } else {
            switch productTypeUFPCode {
            case 0: productTypeUFP = "Not a UFP"
            case 1: productTypeUFP = "PDUSB Hub"
            case 2: productTypeUFP = "PDUSB Peripheral"
            case 3: productTypeUFP = "Power Sink Device"
            case 5: productTypeUFP = "Alternate Mode Adapter"
            default: productTypeUFP = "Reserved (\(productTypeUFPCode))"
            }
        }
        switch productTypeDFPCode {
        case 0: productTypeDFP = "Not a DFP"
        case 1: productTypeDFP = "PDUSB Hub"
        case 2: productTypeDFP = "PDUSB Host"
        case 3: productTypeDFP = "Power Brick"
        default: productTypeDFP = "Reserved (\(productTypeDFPCode))"
        }
        switch raw.bits(22, 21) {
        case 2: connectorType = "USB-C Receptacle"
        case 3: connectorType = "USB-C Plug"
        default: connectorType = "Not specified"
        }
    }

    public var isCable: Bool { productTypeUFPCode == 3 || productTypeUFPCode == 4 }
    public var isActiveCable: Bool { productTypeUFPCode == 4 }
}

/// Decoded Passive or Active Cable VDO (VDO1), plus Active Cable VDO2 when present.
public struct CableVDO: Codable, Sendable {
    public var raw: UInt32
    public var isActive: Bool
    public var hardwareVersion: Int
    public var firmwareVersion: Int
    public var vdoVersion: Int
    public var plugType: String
    public var eprCapable: Bool
    public var latencyCode: Int
    public var latency: String
    public var approxLengthMeters: Double?
    public var termination: String
    public var maxVoltageV: Int
    public var maxCurrentmA: Int?
    public var usbSpeed: USBSpeedClass

    // Active-cable fields (VDO1)
    public var sbuSupported: Bool?
    public var sbuType: String?
    public var vbusThroughCable: Bool?
    public var sopDoublePrimePresent: Bool?

    // Active cable VDO2
    public var activeVDO2: ActiveCableVDO2?

    public var maxWatts: Int? { maxCurrentmA.map { $0 * maxVoltageV / 1000 } }

    public init(raw: UInt32, isActive: Bool, vdo2: UInt32? = nil) {
        self.raw = raw
        self.isActive = isActive
        hardwareVersion = Int(raw.bits(31, 28))
        firmwareVersion = Int(raw.bits(27, 24))
        vdoVersion = Int(raw.bits(23, 21))
        switch raw.bits(19, 18) {
        case 2: plugType = "USB-C"
        case 3: plugType = "Captive"
        case 0: plugType = "USB-A (legacy)"
        default: plugType = "USB-B (legacy)"
        }
        eprCapable = raw.bit(17)
        latencyCode = Int(raw.bits(16, 13))
        switch latencyCode {
        case 1: latency = "<10 ns (~1 m)"; approxLengthMeters = 1
        case 2: latency = "10–20 ns (~2 m)"; approxLengthMeters = 2
        case 3: latency = "20–30 ns (~3 m)"; approxLengthMeters = 3
        case 4: latency = "30–40 ns (~4 m)"; approxLengthMeters = 4
        case 5: latency = "40–50 ns (~5 m)"; approxLengthMeters = 5
        case 6: latency = "50–60 ns (~6 m)"; approxLengthMeters = 6
        case 7: latency = "60–70 ns (~7 m)"; approxLengthMeters = 7
        case 8: latency = isActive ? "1000 ns (~100 m)" : ">70 ns (>~7 m)"; approxLengthMeters = isActive ? 100 : 8
        case 9: latency = "2000 ns (~200 m)"; approxLengthMeters = 200
        case 10: latency = "3000 ns (~300 m)"; approxLengthMeters = 300
        default: latency = "Unspecified"; approxLengthMeters = nil
        }
        let term = raw.bits(12, 11)
        if isActive {
            termination = term == 3 ? "Both ends active, VCONN required" : term == 2 ? "One end active, VCONN required" : "Reserved"
        } else {
            termination = term == 1 ? "VCONN required" : term == 0 ? "VCONN not required" : "Reserved"
        }
        switch raw.bits(10, 9) {
        case 0: maxVoltageV = 20
        case 1: maxVoltageV = 30
        case 2: maxVoltageV = 40
        default: maxVoltageV = 50
        }
        switch raw.bits(6, 5) {
        case 1: maxCurrentmA = 3000
        case 2: maxCurrentmA = 5000
        case 0: maxCurrentmA = isActive ? nil : 3000 // USB Type-C default
        default: maxCurrentmA = nil
        }
        usbSpeed = USBSpeedClass(pdCode: raw.bits(2, 0))

        if isActive {
            sbuSupported = !raw.bit(8)
            sbuType = raw.bit(7) ? "Active" : "Passive"
            vbusThroughCable = raw.bit(4)
            sopDoublePrimePresent = raw.bit(3)
            if let vdo2 { activeVDO2 = ActiveCableVDO2(raw: vdo2) }
        }
    }
}

public struct ActiveCableVDO2: Codable, Sendable {
    public var raw: UInt32
    public var maxOperatingTempC: Int
    public var shutdownTempC: Int
    public var physicalConnection: String
    public var activeElement: String
    public var usb4Supported: Bool
    public var usb32Supported: Bool
    public var usb2Supported: Bool
    public var usb2HubHops: Int
    public var lanes: Int
    public var opticallyIsolated: Bool
    public var usb4Asymmetric: Bool
    public var usbGen: String

    public init(raw: UInt32) {
        self.raw = raw
        maxOperatingTempC = Int(raw.bits(31, 24))
        shutdownTempC = Int(raw.bits(23, 16))
        physicalConnection = raw.bit(10) ? "Optical" : "Copper"
        activeElement = raw.bit(9) ? "Re-timer" : "Re-driver"
        usb4Supported = !raw.bit(8)
        usb2HubHops = Int(raw.bits(7, 6))
        usb2Supported = !raw.bit(5)
        usb32Supported = !raw.bit(4)
        lanes = raw.bit(3) ? 2 : 1
        opticallyIsolated = raw.bit(2)
        usb4Asymmetric = raw.bit(1)
        usbGen = raw.bit(0) ? "Gen 2 or higher" : "Gen 1"
    }
}

/// UFP VDO (PD 3.1) – describes a peripheral's USB capabilities.
public struct UFPVDO: Codable, Sendable {
    public var raw: UInt32
    public var version: Int
    public var capabilities: [String]
    public var vconnPowerW: Double?
    public var vconnRequired: Bool
    public var vbusRequired: Bool
    public var alternateModes: [String]
    public var usbSpeed: USBSpeedClass

    public init(raw: UInt32) {
        self.raw = raw
        version = Int(raw.bits(31, 29))
        var caps: [String] = []
        if raw.bit(24) { caps.append("USB 2.0") }
        if raw.bit(25) { caps.append("USB 2.0 Billboard") }
        if raw.bit(26) { caps.append("USB 3.2") }
        if raw.bit(27) { caps.append("USB4") }
        capabilities = caps
        let vp = Int(raw.bits(10, 8))
        vconnPowerW = [1.0, 1.5, 2, 3, 4, 5, 6][safe: vp]
        vconnRequired = raw.bit(7)
        vbusRequired = !raw.bit(6)
        var modes: [String] = []
        if raw.bit(3) { modes.append("Thunderbolt 3") }
        if raw.bit(4) { modes.append("Reconfigurable alt modes (e.g. DisplayPort)") }
        if raw.bit(5) { modes.append("Non-reconfigurable alt modes") }
        alternateModes = modes
        usbSpeed = USBSpeedClass(pdCode: raw.bits(2, 0))
    }
}

/// DFP VDO (PD 3.1) – describes a host/hub's capabilities.
public struct DFPVDO: Codable, Sendable {
    public var raw: UInt32
    public var version: Int
    public var hostCapabilities: [String]
    public var portNumber: Int

    public init(raw: UInt32) {
        self.raw = raw
        version = Int(raw.bits(31, 29))
        var caps: [String] = []
        if raw.bit(24) { caps.append("USB 2.0") }
        if raw.bit(25) { caps.append("USB 3.2") }
        if raw.bit(26) { caps.append("USB4") }
        hostCapabilities = caps
        portNumber = Int(raw.bits(4, 0))
    }
}

/// Alternate Mode Adapter VDO (PD 3.0).
public struct AMAVDO: Codable, Sendable {
    public var raw: UInt32
    public var vconnPowerW: Double?
    public var vconnRequired: Bool
    public var vbusRequired: Bool
    public var usbSupport: String

    public init(raw: UInt32) {
        self.raw = raw
        vconnPowerW = [1.0, 1.5, 2, 3, 4, 5, 6][safe: Int(raw.bits(7, 5))]
        vconnRequired = raw.bit(4)
        vbusRequired = raw.bit(3)
        switch raw.bits(2, 0) {
        case 0: usbSupport = "USB 2.0 only"
        case 1: usbSupport = "USB 3.2 Gen 1 and USB 2.0"
        case 2: usbSupport = "USB 3.2 Gen 1/Gen 2 and USB 2.0"
        case 3: usbSupport = "USB 2.0 Billboard only"
        default: usbSupport = "Reserved"
        }
    }
}

/// The result of decoding a Discover Identity response for one SOP address.
public struct PDIdentity: Codable, Sendable {
    public var address: String              // SOP, SOP', SOP''
    public var vendorID: Int?
    public var productID: Int?
    public var bcdDevice: Int?
    public var specRevision: Int?
    public var appleProductType: String?    // Apple's own label, when published
    public var vdos: [UInt32]
    public var header: IDHeader?
    public var certStatXID: UInt32?
    public var cable: CableVDO?
    public var ufp: UFPVDO?
    public var dfp: DFPVDO?
    public var ama: AMAVDO?

    public var vendorName: String? { vendorID.flatMap(VendorDB.name(for:)) }

    public var isCable: Bool { address != "SOP" || (header?.isCable ?? false) }

    public var productType: String {
        header?.productTypeUFP ?? appleProductType ?? "Unknown"
    }

    public var specRevisionLabel: String? {
        guard let r = specRevision else { return nil }
        switch r {
        case 1: return "USB PD 2.0"
        case 2: return "USB PD 3.0"
        case 3: return "USB PD 3.1+"
        default: return "PD rev \(r)"
        }
    }
}

public enum PDDecoder {
    /// VDOs as published by AppleHPM are little-endian 4-byte blobs.
    public static func vdo(from data: Data) -> UInt32? {
        guard data.count >= 4 else { return nil }
        return data.prefix(4).enumerated().reduce(UInt32(0)) { $0 | (UInt32($1.element) << (8 * UInt32($1.offset))) }
    }

    public static func decode(address: String, vdos: [UInt32], vendorID: Int?, productID: Int?,
                              bcdDevice: Int?, specRevision: Int?, appleProductType: String?) -> PDIdentity {
        let isCablePlug = address != "SOP"
        var id = PDIdentity(address: address, vendorID: vendorID, productID: productID, bcdDevice: bcdDevice,
                            specRevision: specRevision, appleProductType: appleProductType, vdos: vdos)
        guard let h = vdos.first, h != 0 || isCablePlug else { return id }
        let header = IDHeader(raw: h, isCablePlug: isCablePlug)
        id.header = header
        if id.vendorID == nil || id.vendorID == 0 { id.vendorID = header.vendorID }
        if vdos.count > 1 { id.certStatXID = vdos[1] }
        if vdos.count > 2 {
            let product = vdos[2]
            if id.productID == nil || id.productID == 0 { id.productID = Int(product.bits(31, 16)) }
            if id.bcdDevice == nil || id.bcdDevice == 0 { id.bcdDevice = Int(product.bits(15, 0)) }
        }

        let productVDOs = Array(vdos.dropFirst(3))
        if isCablePlug {
            // Treat as a cable when the header says so, or when Apple labels it one.
            let looksActive = header.isActiveCable || (appleProductType?.localizedCaseInsensitiveContains("active") ?? false)
            let looksCable = header.isCable || (appleProductType?.localizedCaseInsensitiveContains("cable") ?? false)
            if looksCable, let v1 = productVDOs.first {
                id.cable = CableVDO(raw: v1, isActive: looksActive, vdo2: productVDOs.count > 1 ? productVDOs[1] : nil)
            }
        } else {
            switch header.productTypeUFPCode {
            case 1, 2:
                if let v = productVDOs.first { id.ufp = UFPVDO(raw: v) }
            case 5:
                if let v = productVDOs.first { id.ama = AMAVDO(raw: v) }
            default: break
            }
            if header.productTypeDFPCode != 0 {
                // DFP VDO follows UFP VDO + padding for DRD devices, otherwise comes first.
                let index = header.productTypeUFPCode != 0 ? 2 : 0
                if productVDOs.count > index { id.dfp = DFPVDO(raw: productVDOs[index]) }
            }
        }
        return id
    }
}

extension UInt32 {
    @inline(__always) func bit(_ n: Int) -> Bool { (self >> UInt32(n)) & 1 == 1 }
    @inline(__always) func bits(_ hi: Int, _ lo: Int) -> UInt32 {
        let width = UInt32(hi - lo + 1)
        let mask: UInt32 = width >= 32 ? .max : (1 << width) - 1
        return (self >> UInt32(lo)) & mask
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
