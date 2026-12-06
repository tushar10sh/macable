import MacableCore
import SwiftUI

struct MenuContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "cable.connector").font(.title2)
                Text("Macable").font(.title3.weight(.semibold))
                Spacer()
                Button { model.refresh(trigger: .manual) } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Refresh")
            }

            ForEach(model.snapshot.ports) { port in
                Button {
                    model.selection = .port(port.id)
                    open()
                } label: {
                    MenuPortRow(port: port, summary: PortSummary(port: port, snapshot: model.snapshot),
                                findings: model.findings(for: port))
                }
                .buttonStyle(.plain)
            }

            if model.snapshot.ports.isEmpty {
                Text("No USB-C port controllers found. Open Macable for USB device and power details.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            let general = model.findings.filter { $0.portID == nil && $0.severity >= .notice }
            if !general.isEmpty {
                Divider()
                ForEach(general) { FindingRow(finding: $0, compact: true) }
            }

            if let a = model.snapshot.adapter, let b = model.snapshot.battery {
                Divider()
                HStack(spacing: 6) {
                    Image(systemName: b.isCharging ? "battery.100percent.bolt" : "powerplug")
                    Text("\(a.name ?? "Power adapter") · \(a.watts.map { "\($0) W" } ?? "")")
                    Spacer()
                    Text("\(b.percent ?? 0)%").monospacedDigit()
                }
                .font(.callout).foregroundStyle(.secondary)
            }

            Divider()
            HStack {
                Button("Open Macable") { model.selection = .overview; open() }
                Button("Diagnostics") { model.selection = .diagnostics; open() }
                Spacer()
                Menu {
                    Button("Copy Report") { model.copyReport() }
                    Button("Export Report…") { model.exportReport(json: false) }
                    Button("Export JSON…") { model.exportReport(json: true) }
                    Divider()
                    Button("Settings…") { NSApp.activate(ignoringOtherApps: true); openSettings() }
                    Button("Quit Macable") { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize()
            }
        }
        .padding(14)
        .frame(width: 380)
        .onAppear { model.surfaceAppeared("menu") }
        .onDisappear { model.surfaceDisappeared("menu") }
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct MenuPortRow: View {
    var port: PhysicalPort
    var summary: PortSummary
    var findings: [Finding]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: summary.symbol)
                .font(.title3)
                .frame(width: 26)
                .foregroundStyle(summary.connected ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(port.name).font(.callout.weight(.semibold))
                    Spacer()
                    if let worst = findings.map(\.severity).max(), worst >= .warning {
                        Image(systemName: worst.symbol).foregroundStyle(worst.color)
                    }
                }
                Text(summary.headline).font(.callout)
                Group {
                    if let d = summary.data, summary.connected { Text(d) }
                    if let c = summary.cable { Text(c) }
                    if let p = summary.power { Text(p) }
                }
                .font(.caption).foregroundStyle(.secondary)
                ForEach(findings.filter { $0.severity >= .warning }) { f in
                    Text(f.title.replacingOccurrences(of: "\(port.name): ", with: ""))
                        .font(.caption.weight(.medium)).foregroundStyle(f.severity.color)
                }
            }
        }
        .padding(8)
        .background(.quaternary.opacity(summary.connected ? 0.6 : 0.25), in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }
}
