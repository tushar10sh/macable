import Foundation
import IOKit

/// A snapshot of one IORegistry entry: identity plus its property table.
public struct RegistryEntry: Identifiable {
    public let id: UInt64
    public let name: String
    public let className: String
    public let path: String
    public let parentID: UInt64?
    /// Registry id of the nearest ancestor that conforms to the class passed as `ancestorClass`, if requested.
    public let ancestorID: UInt64?
    public let props: Props
}

/// Typed accessors over an IOKit property dictionary.
public struct Props {
    public let raw: [String: Any]

    public init(_ raw: [String: Any]) { self.raw = raw }

    public subscript(key: String) -> Any? { raw[key] }

    public func string(_ key: String) -> String? {
        guard let s = raw[key] as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    public func int(_ key: String) -> Int? {
        guard let n = raw[key] as? NSNumber else { return nil }
        return Int(truncatingIfNeeded: n.int64Value)
    }

    public func uint64(_ key: String) -> UInt64? { (raw[key] as? NSNumber)?.uint64Value }

    public func bool(_ key: String) -> Bool? { (raw[key] as? NSNumber)?.boolValue }

    /// Arrays and sets (OSSet bridges to NSSet) as a Swift array.
    public func array(_ key: String) -> [Any] {
        switch raw[key] {
        case let a as [Any]: return a
        case let s as NSSet: return s.allObjects
        default: return []
        }
    }

    public func strings(_ key: String) -> [String] { array(key).compactMap { $0 as? String } }

    public func dict(_ key: String) -> Props? { (raw[key] as? [String: Any]).map(Props.init) }

    public func dicts(_ key: String) -> [Props] { array(key).compactMap { ($0 as? [String: Any]).map(Props.init) } }

    public func data(_ key: String) -> Data? { raw[key] as? Data }

    public func datas(_ key: String) -> [Data] { array(key).compactMap { $0 as? Data } }
}

public enum IORegistry {
    /// All services that conform to `className` (subclasses included).
    public static func entries(conformingTo className: String, ancestorClass: String? = nil) -> [RegistryEntry] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching(className),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }

        var result: [RegistryEntry] = []
        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            result.append(makeEntry(service, ancestorClass: ancestorClass))
            IOObjectRelease(service)
        }
        return result
    }

    static func makeEntry(_ service: io_registry_entry_t, ancestorClass: String?) -> RegistryEntry {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &id)

        var nameBuf = [CChar](repeating: 0, count: 128)
        IORegistryEntryGetName(service, &nameBuf)
        let name = String(cString: nameBuf)

        let className = (IOObjectCopyClass(service)?.takeRetainedValue() as String?) ?? "?"

        var pathBuf = [CChar](repeating: 0, count: 512)
        IORegistryEntryGetPath(service, kIOServicePlane, &pathBuf)
        let path = String(cString: pathBuf)

        var unmanaged: Unmanaged<CFMutableDictionary>?
        IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0)
        let dict = (unmanaged?.takeRetainedValue() as? [String: Any]) ?? [:]

        var parentID: UInt64?
        var parent: io_registry_entry_t = 0
        if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS {
            var pid: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(parent, &pid)
            parentID = pid
            IOObjectRelease(parent)
        }

        var ancestorID: UInt64?
        if let ancestorClass {
            ancestorID = nearestAncestor(of: service, conformingTo: ancestorClass)
        }

        return RegistryEntry(id: id, name: name, className: className, path: path,
                             parentID: parentID, ancestorID: ancestorID, props: Props(dict))
    }

    static func nearestAncestor(of service: io_registry_entry_t, conformingTo cls: String) -> UInt64? {
        var current = service
        IOObjectRetain(current)
        defer { IOObjectRelease(current) }
        for _ in 0..<64 {
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
            IOObjectRelease(current)
            current = parent
            if IOObjectConformsTo(parent, cls) != 0 {
                var pid: UInt64 = 0
                IORegistryEntryGetRegistryEntryID(parent, &pid)
                return pid
            }
        }
        return nil
    }
}

// MARK: - JSON-safe conversion for raw dumps

public enum PlistValue {
    /// Converts an IOKit property value into something JSONSerialization accepts.
    public static func jsonSafe(_ value: Any) -> Any {
        switch value {
        case let d as Data: return "<" + d.map { String(format: "%02x", $0) }.joined() + ">"
        case let s as String: return s
        case let n as NSNumber: return n
        case let a as [Any]: return a.map(jsonSafe)
        case let set as NSSet: return set.allObjects.map(jsonSafe)
        case let d as [String: Any]: return d.mapValues(jsonSafe)
        default: return String(describing: value)
        }
    }

    /// Human-readable, ioreg-like rendering of a property value.
    public static func describe(_ value: Any, indent: Int = 0) -> String {
        let pad = String(repeating: "  ", count: indent)
        switch value {
        case let d as Data: return "<" + d.map { String(format: "%02x", $0) }.joined() + ">"
        case let s as String: return "\"\(s)\""
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "Yes" : "No" }
            return n.stringValue
        case let a as [Any]:
            if a.isEmpty { return "()" }
            return "(\n" + a.map { pad + "  " + describe($0, indent: indent + 1) }.joined(separator: ",\n") + "\n" + pad + ")"
        case let set as NSSet:
            return describe(set.allObjects, indent: indent)
        case let d as [String: Any]:
            if d.isEmpty { return "{}" }
            return "{\n" + d.keys.sorted().map { "\(pad)  \"\($0)\" = \(describe(d[$0]!, indent: indent + 1))" }.joined(separator: "\n") + "\n" + pad + "}"
        default: return String(describing: value)
        }
    }
}
