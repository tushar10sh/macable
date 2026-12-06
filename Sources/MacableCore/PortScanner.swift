import Foundation
import IOKit

/// Reads the IORegistry and assembles a `Snapshot` of every port, cable, device and power source.
public enum PortScanner {
    public static func scan(thunderbolt: [ThunderboltLink] = []) -> Snapshot {
        let usbDevices = scanUSBDevices()
        var ports = scanPorts(thunderbolt: thunderbolt)
        let mapped = mapDevicesToPorts(usbDevices, ports: &ports)
        let (adapter, battery, telemetry) = scanBattery()
        return Snapshot(date: Date(), system: systemInfo(), ports: ports, usbDevices: mapped,
                        adapter: adapter, battery: battery, telemetry: telemetry)
    }

    // MARK: Ports

    static func portKey(type: Int?, number: Int?) -> String { "\(type ?? -1)-\(number ?? -1)" }

    static func parentKey(_ p: Props) -> String {
        portKey(type: p.int("ParentBuiltInPortType") ?? p.int("ParentPortType"),
                number: p.int("ParentBuiltInPortNumber") ?? p.int("ParentPortNumber"))
    }

    static func scanPorts(thunderbolt: [ThunderboltLink]) -> [PhysicalPort] {
        let portEntries = IORegistry.entries(conformingTo: "IOPort").filter {
            $0.props.int("PortType") != nil && ($0.props.bool("BuiltIn") ?? true)
        }
        let transportEntries = IORegistry.entries(conformingTo: "IOPortTransportState")
        let componentEntries = IORegistry.entries(conformingTo: "IOPortTransportComponent")
        let powerSourceEntries = IORegistry.entries(conformingTo: "IOPortFeaturePowerSource")
        let powerInEntries = IORegistry.entries(conformingTo: "IOPortFeaturePowerIn")

        var ports: [PhysicalPort] = []
        for e in portEntries {
            let p = e.props
            let type = p.int("PortType") ?? -1
            let number = p.int("PortNumber") ?? -1
            let key = portKey(type: type, number: number)
            let typeDesc = p.string("PortTypeDescription") ?? "Port"

            let myTransports = transportEntries.filter { parentKey($0.props) == key }
            var transports: [Transport] = []
            var counts: [String: Int] = [:]
            for t in myTransports {
                var tr = makeTransport(t.props)
                let n = counts[tr.kind, default: 0]
                counts[tr.kind] = n + 1
                tr.id = tr.kind + (tr.tunneled ? "-tunneled" : "") + (n > 0 ? "-\(n)" : "")
                transports.append(tr)
            }
            transports.sort { order($0.kind) < order($1.kind) }

            var partner: PDIdentity?, cable: PDIdentity?, farEnd: PDIdentity?
            for c in componentEntries where parentKey(c.props) == key {
                let id = makeIdentity(c.props)
                switch id.address {
                case "SOP": partner = id
                case "SOP'": cable = id
                case "SOP''": farEnd = id
                default: break
                }
            }

            let sources = powerSourceEntries.filter { parentKey($0.props) == key }.map { makePowerSource($0) }
            let powerIn = powerInEntries.first { parentKey($0.props) == key }?.props.bool("Active") ?? false

            let tb = thunderbolt.first { $0.receptacle == number && typeDesc.contains("USB-C") }

            let name: String = typeDesc.contains("USB-C") ? "USB-C Port \(number)"
                : (portEntries.filter { $0.props.int("PortType") == type }.count > 1 ? "\(typeDesc) \(number)" : typeDesc)

            let fw = p.data("FW Version").map { d in d.map { String(format: "%02x", $0) }.joined() }

            var registryIDs = [e.id]
            registryIDs += myTransports.map(\.id)
            registryIDs += componentEntries.filter { parentKey($0.props) == key }.map(\.id)
            registryIDs += powerSourceEntries.filter { parentKey($0.props) == key }.map(\.id)

            ports.append(PhysicalPort(
                id: key, name: name, portType: type, portTypeDescription: typeDesc, portNumber: number,
                connectionActive: p.bool("ConnectionActive") ?? false,
                transportsSupported: p.strings("TransportsSupported"),
                transportsProvisioned: p.strings("TransportsProvisioned"),
                transportsActive: p.strings("TransportsActive"),
                plugOrientation: p.int("PlugOrientation"),
                activeCable: p.bool("ActiveCable") ?? false,
                opticalCable: p.bool("OpticalCable") ?? false,
                usbConnectString: p.string("IOAccessoryUSBConnectString"),
                superSpeedActive: p.bool("IOAccessoryUSBSuperSpeedActive") ?? false,
                authorizationStatus: p.string("UserAuthorizationStatusDescription"),
                authorizationPending: (p.bool("UserAuthorizationPending") ?? false) || (p.bool("AuthorizationPending") ?? false),
                liquidDetected: p.bool("LDCM_LiquidDetected") ?? false,
                liquidState: p.string("LDCM_StateDescription"),
                overcurrentCount: p.int("Overcurrent Count") ?? 0,
                plugEventCount: p.int("Plug Event Count") ?? 0,
                connectionCount: p.int("ConnectionCount") ?? 0,
                firmwareVersion: fw,
                displayPortPinAssignment: p.int("DisplayPortPinAssignment"),
                hpdAsserted: p.bool("HPDAsserted") ?? false,
                transports: transports,
                partner: partner, cable: cable, cableFarEnd: farEnd,
                powerSources: sources, powerInActive: powerIn,
                thunderbolt: tb, usbDeviceIDs: [], registryIDs: registryIDs))
        }
        // USB-C ports first, by number; then everything else.
        return ports.sorted { ($0.isUSBC ? 0 : 1, $0.portNumber) < ($1.isUSBC ? 0 : 1, $1.portNumber) }
    }

    static func order(_ kind: String) -> Int {
        ["CC": 0, "USB2": 1, "USB3": 2, "CIO": 3, "DisplayPort": 4][kind] ?? 9
    }

    static let modeledDescriptionKeys: Set<String> = [
        "TransportTypeDescription", "TransportDescription", "ParentPortTypeDescription",
        "ParentBuiltInPortTypeDescription", "DataRateDescription", "GenerationDescription",
        "SuperSpeedSignalingDescription", "DataRoleDescription", "AuthorizationStatusDescription",
        "DriverStatusDescription", "LinkRateDescription", "HPD_StateDescription", "RoleDescription",
        "PortDataRoleDescription",
    ]

    static func makeTransport(_ p: Props) -> Transport {
        let kind = p.string("TransportTypeDescription") ?? "?"
        var extra: [KeyValue] = []
        for key in p.raw.keys.sorted() where key.hasSuffix("Description") && !modeledDescriptionKeys.contains(key) {
            if let v = p.string(key) {
                extra.append(KeyValue(key.replacingOccurrences(of: "Description", with: "")
                                        .replacingOccurrences(of: "_", with: " "), v))
            }
        }
        // Capture a few useful numeric fields that have no description twin (common on CIO/USB4 transports).
        for key in ["LinkWidth", "LinkSpeed", "Lanes", "LaneCount", "Generation", "Bandwidth"] where p[key] != nil && kind == "CIO" {
            if let v = p[key] { extra.append(KeyValue(key, PlistValue.describe(v))) }
        }
        let auth = p.string("AuthorizationStatusDescription")
        return Transport(
            id: kind, kind: kind,
            active: p.bool("Active") ?? false,
            tunneled: p.bool("Tunneled") ?? false,
            dataRate: p.string("DataRateDescription"),
            generation: p.string("GenerationDescription"),
            signaling: p.string("SuperSpeedSignalingDescription"),
            dataRole: p.string("DataRoleDescription"),
            authorization: auth,
            authorizationRequired: p.bool("AuthorizationRequired") ?? false,
            driverStatus: p.string("DriverStatusDescription"),
            restricted: p.bool("TRM_TransportRestricted") ?? false,
            deviceName: p.string("Product"),
            manufacturer: p.string("Manufacturer"),
            vendorID: p.int("Vendor ID"),
            productID: p.int("Product ID"),
            linkRate: p.string("LinkRateDescription"),
            laneCount: p.int("LaneCount"),
            maxLaneCount: p.int("MaxLaneCount"),
            sinkCount: p.int("SinkCount"),
            hpdState: p.string("HPD_StateDescription"),
            role: p.string("RoleDescription"),
            extra: extra)
    }

    static func makeIdentity(_ p: Props) -> PDIdentity {
        let meta = p.dict("Metadata") ?? Props([:])
        let vdos = meta.datas("VDOs").compactMap(PDDecoder.vdo(from:))
        let address = p.string("AddressDescription") ?? p.string("Address Description") ?? p.string("ComponentName") ?? "?"
        return PDDecoder.decode(
            address: address, vdos: vdos,
            vendorID: p.int("Vendor ID") ?? meta.int("Vendor ID"),
            productID: p.int("Product ID") ?? meta.int("Product ID"),
            bcdDevice: meta.int("bcdDevice"),
            specRevision: p.int("Specification Revision"),
            appleProductType: p.string("Product Type Description") ?? meta.string("Product Type Description"))
    }

    static func makeOption(_ o: Props) -> PowerOption {
        let cls = o.string("Class") ?? ""
        let kind = cls.replacingOccurrences(of: "IOPortFeaturePowerSourceOption", with: "")
        let v = o.int("Voltage (mV)") ?? o.int("Max Voltage (mV)") ?? 0
        let a = o.int("Max Current (mA)") ?? 0
        return PowerOption(kind: kind.isEmpty ? "Fixed" : kind, voltagemV: v, maxCurrentmA: a,
                           maxPowermW: o.int("Max Power (mW)") ?? v * a / 1000)
    }

    static func makePowerSource(_ e: RegistryEntry) -> PowerSource {
        let p = e.props
        let options = p.dicts("PowerSourceOptions").map(makeOption).sorted { $0.voltagemV < $1.voltagemV }
        return PowerSource(name: p.string("PowerSourceName") ?? e.name, type: p.int("PowerSourceType") ?? -1,
                           options: options, winning: p.dict("WinningPowerSourceOption").map(makeOption))
    }

    // MARK: USB devices

    static func scanUSBDevices() -> [USBDevice] {
        IORegistry.entries(conformingTo: "IOUSBHostDevice", ancestorClass: "IOUSBHostDevice").map { e in
            let p = e.props
            let name = p.string("USB Product Name") ?? p.string("kUSBProductString") ?? e.name
            return USBDevice(
                id: e.id, parentDeviceID: e.ancestorID, name: name,
                vendorName: p.string("USB Vendor Name") ?? p.string("kUSBVendorString"),
                vendorID: p.int("idVendor") ?? 0, productID: p.int("idProduct") ?? 0,
                serial: p.string("USB Serial Number") ?? p.string("kUSBSerialNumberString"),
                bcdUSB: p.int("bcdUSB") ?? 0, deviceClass: p.int("bDeviceClass") ?? 0,
                speedCode: p.int("Device Speed"),
                linkSpeedBps: (p["UsbLinkSpeed"] as? NSNumber)?.int64Value,
                locationID: p.int("locationID") ?? 0,
                powerAllocationmA: p.int("UsbPowerSinkAllocation"),
                builtIn: (p.bool("Built-In") ?? false) || p.string("non-removable") == "yes",
                portID: nil)
        }.sorted { $0.locationID < $1.locationID }
    }

    /// Ties root USB devices to physical ports by matching the VID/PID that each port's USB transport reports,
    /// then propagates the port to every device below it.
    static func mapDevicesToPorts(_ devices: [USBDevice], ports: inout [PhysicalPort]) -> [USBDevice] {
        var result = devices
        let ids = Set(devices.map(\.id))
        var portOf: [UInt64: String] = [:]
        for (i, d) in result.enumerated() where d.parentDeviceID == nil || !ids.contains(d.parentDeviceID!) {
            result[i].parentDeviceID = nil
            if let port = ports.first(where: { port in
                port.transports.contains { $0.active && !$0.tunneled && $0.vendorID == d.vendorID && $0.productID == d.productID && ($0.kind == "USB3" || $0.kind == "USB2") }
            }) {
                portOf[d.id] = port.id
            }
        }
        // Propagate down the tree.
        var changed = true
        while changed {
            changed = false
            for d in result where portOf[d.id] == nil {
                if let parent = d.parentDeviceID, let pid = portOf[parent] { portOf[d.id] = pid; changed = true }
            }
        }
        for i in result.indices { result[i].portID = portOf[result[i].id] }
        for i in ports.indices { ports[i].usbDeviceIDs = result.filter { $0.portID == ports[i].id && $0.parentDeviceID == nil }.map(\.id) }
        return result
    }

    // MARK: Battery / adapter

    static func scanBattery() -> (AdapterInfo?, BatteryInfo?, PowerTelemetry?) {
        guard let e = IORegistry.entries(conformingTo: "AppleSmartBattery").first else {
            return (nil, nil, nil)
        }
        let p = e.props
        var adapter: AdapterInfo?
        if let a = p.dict("AdapterDetails"), !a.raw.isEmpty, (p.bool("ExternalConnected") ?? false) {
            let menu = a.dicts("UsbHvcMenu").map { m -> PowerOption in
                let v = m.int("MaxVoltage") ?? 0, c = m.int("MaxCurrent") ?? 0
                return PowerOption(kind: "Fixed", voltagemV: v, maxCurrentmA: c, maxPowermW: v * c / 1000)
            }
            adapter = AdapterInfo(
                name: a.string("Name"), manufacturer: a.string("Manufacturer"), description: a.string("Description"),
                watts: a.int("Watts"), voltagemV: a.int("AdapterVoltage"), currentmA: a.int("Current"),
                model: a.string("Model"), firmwareVersion: a.string("FwVersion"), hardwareVersion: a.string("HwVersion"),
                serial: a.string("SerialString"), isWireless: a.bool("IsWireless") ?? false,
                options: menu, selectedIndex: a.int("UsbHvcHvcIndex"))
        }

        let charger = p.dict("ChargerData")
        let bd = p.dict("BatteryData")
        let cells = (bd?["CellVoltage"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
        let rawTemp = p.int("Temperature")
        let timeRemaining = p.int("TimeRemaining")
        let battery = BatteryInfo(
            percent: p.int("CurrentCapacity"),
            isCharging: p.bool("IsCharging") ?? false,
            externalConnected: p.bool("ExternalConnected") ?? false,
            fullyCharged: p.bool("FullyCharged") ?? false,
            cycleCount: p.int("CycleCount"),
            designCapacitymAh: p.int("DesignCapacity"),
            maxCapacitymAh: p.int("AppleRawMaxCapacity") ?? p.int("NominalChargeCapacity"),
            currentCapacitymAh: p.int("AppleRawCurrentCapacity"),
            temperatureC: rawTemp.map { Double($0) / 100 },
            voltagemV: p.int("Voltage"),
            amperagemA: p.int("InstantAmperage") ?? p.int("Amperage"),
            cellVoltagesmV: cells,
            timeRemainingMin: (timeRemaining ?? 0) > 0 && (timeRemaining ?? 0) < 65535 ? timeRemaining : nil,
            notChargingReason: charger?.int("NotChargingReason"),
            slowChargingReason: charger?.int("SlowChargingReason"),
            chargerInhibitReason: charger?.int("ChargerInhibitReason"),
            chargingCurrentmA: charger?.int("ChargingCurrent"),
            chargingVoltagemV: charger?.int("ChargingVoltage"),
            thermallyLimitedSeconds: charger?.int("TimeChargingThermallyLimited"),
            optimizedChargingEngaged: p.bool("OptimizedBatteryChargingEngaged"))

        var telemetry: PowerTelemetry?
        if let t = p.dict("PowerTelemetryData") {
            telemetry = PowerTelemetry(
                systemPowerInmW: t.int("SystemPowerIn"), systemVoltageInmV: t.int("SystemVoltageIn"),
                systemCurrentInmA: t.int("SystemCurrentIn"), systemLoadmW: t.int("SystemLoad"),
                adapterEfficiencyLossmW: t.int("AdapterEfficiencyLoss"), wallEnergyEstimatemW: t.int("WallEnergyEstimate"))
        }
        return (adapter, battery, telemetry)
    }

    // MARK: System

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    public static func systemInfo() -> SystemInfo {
        SystemInfo(model: sysctlString("hw.model") ?? "Mac",
                   osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                   isAppleSilicon: sysctlInt("hw.optional.arm64") == 1)
    }

    /// Raw property dumps of every registry entry relevant to ports, cables, USB and power.
    public static func rawEntries() -> [RegistryEntry] {
        ["IOPort", "IOPortTransportState", "IOPortTransportComponent", "IOPortFeature",
         "IOUSBHostDevice", "IOThunderboltSwitch", "AppleSmartBattery"]
            .flatMap { IORegistry.entries(conformingTo: $0) }
    }
}
