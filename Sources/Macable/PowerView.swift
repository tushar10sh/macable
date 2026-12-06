import Charts
import MacableCore
import SwiftUI

struct PowerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let s = model.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Power & Battery").font(.largeTitle.weight(.semibold))

                ForEach(model.findings.filter { [.power, .battery].contains($0.category) && $0.severity >= .notice }) {
                    FindingRow(finding: $0)
                }

                if let a = s.adapter {
                    Card(title: "Power adapter", symbol: "powerplug.fill") {
                        InfoRow("Name", a.name ?? a.description)
                        InfoRow("Manufacturer", a.manufacturer)
                        InfoRow("Rated power", a.watts.map { "\($0) W" })
                        InfoRow("Contract", "\(formatV(a.voltagemV)) × \(formatA(a.currentmA))")
                        InfoRow("Model / FW / HW", "\(a.model ?? "—") / \(a.firmwareVersion ?? "—") / \(a.hardwareVersion ?? "—")")
                        if model.showSerials { InfoRow("Serial", a.serial, mono: true) }
                        if a.isWireless { InfoRow("Wireless", "Yes") }
                        if !a.options.isEmpty {
                            Divider()
                            Text("Advertised power levels (PDOs)").font(.subheadline.weight(.semibold))
                            ForEach(Array(a.options.enumerated()), id: \.offset) { i, o in
                                HStack {
                                    Image(systemName: i == a.selectedIndex ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(i == a.selectedIndex ? .green : .secondary)
                                    Text(o.label).monospacedDigit()
                                }
                            }
                        }
                    }
                } else {
                    Card(title: "Power adapter", symbol: "powerplug") {
                        Text(s.battery == nil ? "No battery or adapter information available on this Mac." : "Running on battery — no power adapter connected.")
                            .foregroundStyle(.secondary)
                    }
                }

                if let t = s.telemetry {
                    Card(title: "Live power flow", symbol: "waveform.path.ecg") {
                        HStack(spacing: 24) {
                            stat("Power in", formatW(t.systemPowerInmW))
                            stat("System load", formatW(t.systemLoadmW))
                            stat("Battery", s.battery?.batteryPowerW.map { String(format: "%+.1f W", $0) } ?? "—")
                            stat("Adapter loss", formatW(t.adapterEfficiencyLossmW))
                            stat("Input", "\(formatV(t.systemVoltageInmV)) · \(formatA(t.systemCurrentInmA))")
                        }
                        if model.powerSamples.count > 1 {
                            Chart {
                                ForEach(model.powerSamples) { p in
                                    LineMark(x: .value("Time", p.date), y: .value("W", p.powerInW))
                                        .foregroundStyle(by: .value("Series", "Power in"))
                                    LineMark(x: .value("Time", p.date), y: .value("W", p.loadW))
                                        .foregroundStyle(by: .value("Series", "System load"))
                                    LineMark(x: .value("Time", p.date), y: .value("W", p.batteryW))
                                        .foregroundStyle(by: .value("Series", "Battery (+charging)"))
                                }
                            }
                            .chartYAxisLabel("Watts")
                            .frame(height: 180)
                        }
                    }
                }

                if let b = s.battery {
                    Card(title: "Battery", symbol: b.isCharging ? "battery.100percent.bolt" : "battery.75percent") {
                        HStack(alignment: .center, spacing: 18) {
                            Gauge(value: Double(b.percent ?? 0), in: 0...100) {
                                Text("Charge")
                            } currentValueLabel: { Text("\(b.percent ?? 0)%") }
                                .gaugeStyle(.accessoryCircularCapacity).tint(.green).scaleEffect(1.3).padding(8)
                            VStack(alignment: .leading, spacing: 4) {
                                InfoRow("State", b.fullyCharged ? "Fully charged" : b.isCharging ? "Charging" : b.externalConnected ? "On power, not charging" : "Discharging")
                                if let m = b.timeRemainingMin { InfoRow(b.isCharging ? "Time to full" : "Time remaining", "\(m / 60) h \(m % 60) min") }
                                InfoRow("Health", b.healthPercent.map { String(format: "%.1f%% (%d / %d mAh)", $0, b.maxCapacitymAh ?? 0, b.designCapacitymAh ?? 0) })
                                InfoRow("Cycle count", b.cycleCount.map(String.init))
                            }
                        }
                        Divider()
                        InfoRow("Temperature", b.temperatureC.map { String(format: "%.1f °C", $0) })
                        InfoRow("Voltage", formatV(b.voltagemV))
                        InfoRow("Current", b.amperagemA.map { "\($0) mA" })
                        if !b.cellVoltagesmV.isEmpty { InfoRow("Cell voltages", b.cellVoltagesmV.map { "\($0) mV" }.joined(separator: " · ")) }
                        InfoRow("Charger target", "\(formatV(b.chargingVoltagemV)) · \(b.chargingCurrentmA.map { "\($0) mA" } ?? "—")")
                        InfoRow("Not-charging reason", b.notChargingReason.map { $0 == 0 ? "None" : "0x" + String($0, radix: 16) })
                        InfoRow("Slow-charging reason", b.slowChargingReason.map { $0 == 0 ? "None" : "0x" + String($0, radix: 16) })
                        InfoRow("Thermally limited", b.thermallyLimitedSeconds.map { $0 == 0 ? "No" : "\($0) s" })
                        if let o = b.optimizedChargingEngaged { InfoRow("Optimized charging", o ? "Engaged" : "Not engaged") }
                    }
                }

                ForEach(s.ports.filter { !$0.powerSources.isEmpty }) { p in
                    VStack(alignment: .leading) {
                        Text(p.name).font(.headline)
                        ForEach(p.powerSources) { PowerSourceCard(source: $0) }
                    }
                }
            }
            .padding(20)
        }
    }

    func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }
}
