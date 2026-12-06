import Foundation
import Testing
@testable import MacableCore

@Suite struct PDDecoderTests {
    @Test func littleEndianVDO() {
        #expect(PDDecoder.vdo(from: Data([0x7E, 0x05, 0x00, 0x6C])) == 0x6C00_057E)
        #expect(PDDecoder.vdo(from: Data([0x01, 0x02])) == nil)
    }

    @Test func passiveCable5A5Gbps() throws {
        // Captured from a real e-marked cable (SOP').
        let id = PDDecoder.decode(address: "SOP'", vdos: [0x1800_0000, 0, 0, 0x0008_4841], vendorID: 0, productID: 0,
                                  bcdDevice: 0, specRevision: 3, appleProductType: "Passive Cable")
        #expect(id.header?.productTypeUFP == "Passive Cable")
        let c = try #require(id.cable)
        #expect(!c.isActive)
        #expect(c.usbSpeed == .gen1)
        #expect(c.maxCurrentmA == 5000)
        #expect(c.maxVoltageV == 20)
        #expect(c.maxWatts == 100)
        #expect(c.plugType == "USB-C")
        #expect(c.approxLengthMeters == 2)
        #expect(!c.eprCapable)
    }

    @Test func eprUSB4Cable() throws {
        // Passive, USB-C, EPR, ~1 m, 50 V, 5 A, USB4 Gen3
        var v: UInt32 = 0
        v |= 2 << 18      // USB-C plug
        v |= 1 << 17      // EPR
        v |= 1 << 13      // <10 ns
        v |= 3 << 9       // 50 V
        v |= 2 << 5       // 5 A
        v |= 3            // USB4 Gen3
        let id = PDDecoder.decode(address: "SOP'", vdos: [0x1800_0000, 0, 0, v], vendorID: nil, productID: nil,
                                  bcdDevice: nil, specRevision: 3, appleProductType: nil)
        let c = try #require(id.cable)
        #expect(c.eprCapable)
        #expect(c.maxWatts == 250)
        #expect(c.usbSpeed == .gen3)
    }

    @Test func activeCableWithVDO2() throws {
        let header: UInt32 = 4 << 27 // active cable
        let vdo1: UInt32 = (2 << 18) | (3 << 11) | (1 << 5) | 3
        let vdo2: UInt32 = (1 << 10) | (1 << 9) | (1 << 3) | 1 // optical, retimer, 2 lanes, gen2+
        let id = PDDecoder.decode(address: "SOP'", vdos: [header, 0, 0, vdo1, vdo2], vendorID: nil, productID: nil,
                                  bcdDevice: nil, specRevision: 3, appleProductType: nil)
        let c = try #require(id.cable)
        #expect(c.isActive)
        #expect(c.maxCurrentmA == 3000)
        let v2 = try #require(c.activeVDO2)
        #expect(v2.physicalConnection == "Optical")
        #expect(v2.activeElement == "Re-timer")
        #expect(v2.lanes == 2)
        #expect(v2.usb4Supported)
    }

    @Test func alternateModeAdapterPartner() throws {
        let id = PDDecoder.decode(address: "SOP", vdos: [0x6C00_057E, 0, 0x2003_0001, 0x0000_003B], vendorID: 1406,
                                  productID: 8195, bcdDevice: 1, specRevision: 3, appleProductType: nil)
        let h = try #require(id.header)
        #expect(h.usbDeviceCapable)
        #expect(!h.usbHostCapable)
        #expect(h.modalOperation)
        #expect(h.vendorID == 0x057E)
        #expect(id.vendorName == "Nintendo")
        #expect(id.ama?.usbSupport == "USB 2.0 Billboard only")
        #expect(id.cable == nil)
    }

    @Test func peripheralUFPVDO() throws {
        let header: UInt32 = (1 << 30) | (2 << 27) | 0x05AC
        let ufp: UInt32 = (1 << 24) | (1 << 26) | (1 << 4) | 2
        let id = PDDecoder.decode(address: "SOP", vdos: [header, 0, 0, ufp], vendorID: nil, productID: nil,
                                  bcdDevice: nil, specRevision: 3, appleProductType: nil)
        let u = try #require(id.ufp)
        #expect(u.usbSpeed == .gen2)
        #expect(u.capabilities == ["USB 2.0", "USB 3.2"])
        #expect(id.vendorID == 0x05AC)
    }
}

@Suite struct DiagnosticsTests {
    func port(cable: PDIdentity?, transports: [Transport], power: [PowerSource] = []) -> PhysicalPort {
        PhysicalPort(id: "2-1", name: "USB-C Port 1", portType: 2, portTypeDescription: "USB-C", portNumber: 1,
             connectionActive: true, transportsSupported: ["CC", "USB2", "USB3", "CIO", "DisplayPort"],
             transportsProvisioned: [], transportsActive: transports.filter(\.active).map(\.kind),
             plugOrientation: 1, activeCable: false, opticalCable: false, usbConnectString: nil,
             superSpeedActive: false, authorizationStatus: nil, authorizationPending: false, liquidDetected: false,
             liquidState: nil, overcurrentCount: 0, plugEventCount: 1, connectionCount: 1, firmwareVersion: nil,
             displayPortPinAssignment: nil, hpdAsserted: false, transports: transports, partner: nil,
             cable: cable, cableFarEnd: nil, powerSources: power, powerInActive: !power.isEmpty, thunderbolt: nil,
             usbDeviceIDs: [], registryIDs: [])
    }

    func transport(_ kind: String, active: Bool, vid: Int? = nil, pid: Int? = nil) -> Transport {
        Transport(id: kind, kind: kind, active: active, tunneled: false, dataRate: nil, generation: nil, signaling: nil,
                  dataRole: nil, authorization: nil, authorizationRequired: false, driverStatus: "Ready", restricted: false,
                  deviceName: nil, manufacturer: nil, vendorID: vid, productID: pid, linkRate: nil, laneCount: nil,
                  maxLaneCount: nil, sinkCount: nil, hpdState: nil, role: nil, extra: [])
    }

    func snapshot(ports: [PhysicalPort], devices: [USBDevice] = []) -> Snapshot {
        Snapshot(date: Date(), system: SystemInfo(model: "Test", osVersion: "1", isAppleSilicon: true),
                 ports: ports, usbDevices: devices, adapter: nil, battery: nil, telemetry: nil)
    }

    @Test func usb3DeviceAtUSB2IsFlagged() {
        let p = port(cable: nil, transports: [transport("CC", active: true), transport("USB2", active: true, vid: 1, pid: 2), transport("USB3", active: false)])
        let d = USBDevice(id: 1, parentDeviceID: nil, name: "Fast SSD", vendorName: nil, vendorID: 1, productID: 2, serial: nil,
                          bcdUSB: 0x0320, deviceClass: 0, speedCode: 2, linkSpeedBps: 480_000_000, locationID: 0,
                          powerAllocationmA: nil, builtIn: false, portID: "2-1")
        let f = Diagnostics.evaluate(snapshot(ports: [p], devices: [d]))
        #expect(f.contains { $0.id == "2-1.usb2only" && $0.severity == .warning })
    }

    @Test func threeAmpCableWithFiveAmpCharger() {
        let cable = PDDecoder.decode(address: "SOP'", vdos: [0x1800_0000, 0, 0, (2 << 18) | (1 << 5) | 1], vendorID: nil,
                                     productID: nil, bcdDevice: nil, specRevision: 3, appleProductType: nil)
        let opt = PowerOption(kind: "Fixed", voltagemV: 20000, maxCurrentmA: 5000, maxPowermW: 100_000)
        let win = PowerOption(kind: "Fixed", voltagemV: 20000, maxCurrentmA: 3000, maxPowermW: 60_000)
        let src = PowerSource(name: "USB-PD", type: 2, options: [opt, win], winning: win)
        let p = port(cable: cable, transports: [transport("CC", active: true)], power: [src])
        let f = Diagnostics.evaluate(snapshot(ports: [p]))
        #expect(f.contains { $0.id == "2-1.power.cablelimit" })
        #expect(f.contains { $0.id == "2-1.power.belowmax" })
    }

    @Test func healthyPortHasNoWarnings() {
        let p = port(cable: nil, transports: [transport("CC", active: true), transport("USB3", active: true, vid: 1, pid: 2)])
        let f = Diagnostics.evaluate(snapshot(ports: [p]))
        #expect(!f.contains { $0.severity >= .warning })
    }

    @Test func gbpsParsing() {
        #expect(Diagnostics.gbps(in: "Up to 40 Gb/s") == 40)
        #expect(Diagnostics.gbps(in: "Up to 20 Gb/s x2") == 20)
    }
}
