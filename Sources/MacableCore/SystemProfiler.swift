import Foundation

/// Thunderbolt/USB4 link details are only exposed in a convenient form via system_profiler.
/// It takes ~0.5 s, so callers should run it off the main thread and only when something changed.
public enum SystemProfiler {
    public static func thunderbolt(timeout: TimeInterval = 8) -> [ThunderboltLink] {
        guard let json = run(["SPThunderboltDataType", "-json"], timeout: timeout),
              let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let buses = root["SPThunderboltDataType"] as? [[String: Any]]
        else { return [] }

        var links: [ThunderboltLink] = []
        for bus in buses {
            for (key, value) in bus where key.hasPrefix("receptacle_") {
                guard let r = value as? [String: Any],
                      let idString = r["receptacle_id_key"] as? String, let id = Int(idString) else { continue }
                let devices = ((bus["_items"] as? [[String: Any]]) ?? []).flatMap(flatten)
                links.append(ThunderboltLink(
                    receptacle: id,
                    speed: r["current_speed_key"] as? String,
                    status: (r["receptacle_status_key"] as? String).map(prettyStatus),
                    devices: devices))
            }
        }
        return links.sorted { $0.receptacle < $1.receptacle }
    }

    static func flatten(_ item: [String: Any]) -> [ThunderboltDevice] {
        var out = [ThunderboltDevice(
            name: (item["device_name_key"] as? String) ?? (item["_name"] as? String) ?? "Thunderbolt device",
            vendor: item["vendor_name_key"] as? String,
            speed: (item["receptacle_upstream_ambiguous_tag"] as? [String: Any])?["current_speed_key"] as? String
                ?? (item["mode_key"] as? String),
            uid: item["switch_uid_key"] as? String)]
        for child in (item["_items"] as? [[String: Any]]) ?? [] { out += flatten(child) }
        return out
    }

    static func prettyStatus(_ s: String) -> String {
        switch s {
        case "receptacle_no_devices_connected": return "No devices connected"
        case "receptacle_connected": return "Connected"
        default: return s.replacingOccurrences(of: "receptacle_", with: "").replacingOccurrences(of: "_", with: " ")
        }
    }

    static func run(_ args: [String], timeout: TimeInterval) -> Data? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let deadline = DispatchTime.now() + timeout
        DispatchQueue.global().asyncAfter(deadline: deadline) { if task.isRunning { task.terminate() } }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return task.terminationStatus == 0 ? data : nil
    }
}
