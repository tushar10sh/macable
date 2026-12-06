import Foundation
import MacableCore

let args = Set(CommandLine.arguments.dropFirst())

if args.contains("-h") || args.contains("--help") {
    print("""
    macable-cli — inspect USB-C ports, cables, chargers and connected devices.

    Usage: macable-cli [options]
      (no options)     Human-readable report with diagnostics
      --json           Machine-readable JSON report
      --raw            Raw IORegistry properties for ports, transports, PD, USB and battery
      --watch          Print events as cables and devices are plugged and unplugged
      --no-tb          Skip the (slower) Thunderbolt query via system_profiler
      --show-serials   Don't mask serial numbers
    """)
    exit(0)
}

let redact = !args.contains("--show-serials")
func takeSnapshot() -> Snapshot {
    PortScanner.scan(thunderbolt: args.contains("--no-tb") ? [] : SystemProfiler.thunderbolt())
}

if args.contains("--raw") {
    print(Report.rawDump(PortScanner.rawEntries()))
    exit(0)
}

if args.contains("--watch") {
    var last = takeSnapshot()
    print(Report.text(last, findings: Diagnostics.evaluate(last), redact: redact))
    print("\nWatching for changes (Ctrl-C to stop)…")
    let tf = DateFormatter(); tf.dateFormat = "HH:mm:ss"
    var reported = Set(Diagnostics.evaluate(last).map(\.id))
    let watcher = RegistryWatcher {
        let now = takeSnapshot()
        for e in EventDiff.diff(old: last, new: now) { print("\(tf.string(from: e.date))  \(e.message)") }
        let findings = Diagnostics.evaluate(now)
        for f in findings where !reported.contains(f.id) && f.severity >= .notice {
            print("\(tf.string(from: Date()))  ⚠︎ \(f.title) — \(f.detail)")
        }
        reported = Set(findings.map(\.id))
        last = now
    }
    watcher.start()
    dispatchMain()
}

let snap = takeSnapshot()
let findings = Diagnostics.evaluate(snap)
if args.contains("--json") {
    FileHandle.standardOutput.write(Report.json(snap, findings: findings, redact: redact))
    print()
} else {
    print(Report.text(snap, findings: findings, redact: redact))
}
