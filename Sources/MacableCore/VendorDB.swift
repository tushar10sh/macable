import Foundation

/// A small built-in table of USB-IF vendor IDs commonly seen on cables, chargers, docks and peripherals.
public enum VendorDB {
    static let table: [Int: String] = [
        0x03F0: "HP",
        0x0403: "FTDI",
        0x0424: "Microchip (SMSC)",
        0x043E: "LG Electronics",
        0x0451: "Texas Instruments",
        0x045E: "Microsoft",
        0x046D: "Logitech",
        0x04A9: "Canon",
        0x04B0: "Nikon",
        0x04B4: "Cypress / Infineon",
        0x04E8: "Samsung",
        0x050D: "Belkin",
        0x054C: "Sony",
        0x056A: "Wacom",
        0x057E: "Nintendo",
        0x059F: "LaCie",
        0x05AC: "Apple",
        0x05E3: "Genesys Logic",
        0x0781: "SanDisk",
        0x08BB: "Texas Instruments (Audio)",
        0x091E: "Garmin",
        0x0951: "Kingston",
        0x0955: "NVIDIA",
        0x0B05: "ASUS",
        0x0BC2: "Seagate",
        0x0BDA: "Realtek",
        0x0FD9: "Elgato",
        0x1004: "LG Electronics",
        0x1050: "Yubico",
        0x1058: "Western Digital",
        0x10C4: "Silicon Labs",
        0x12D1: "Huawei",
        0x152D: "JMicron",
        0x1532: "Razer",
        0x174C: "ASMedia",
        0x17EF: "Lenovo",
        0x18D1: "Google",
        0x1B1C: "Corsair",
        0x1E91: "OWC",
        0x2109: "VIA Labs",
        0x22B8: "Motorola",
        0x2717: "Xiaomi",
        0x291A: "Anker",
        0x2A70: "OnePlus",
        0x413C: "Dell",
        0x8086: "Intel",
        0x8087: "Intel",
    ]

    public static func name(for vid: Int) -> String? {
        if vid == 0 { return nil }
        return table[vid]
    }

    public static func label(for vid: Int?) -> String {
        guard let vid else { return "—" }
        if vid == 0 { return "Unregistered (0x0000)" }
        let hex = String(format: "0x%04X", vid)
        if let n = table[vid] { return "\(n) (\(hex))" }
        return hex
    }
}
