import MacableCore
import SwiftUI

extension Severity {
    var color: Color {
        switch self {
        case .info: return .blue
        case .notice: return .teal
        case .warning: return .orange
        case .critical: return .red
        }
    }

    var symbol: String {
        switch self {
        case .info: return "info.circle.fill"
        case .notice: return "lightbulb.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "xmark.octagon.fill"
        }
    }
}

/// A rounded section container used throughout the detail views.
struct Card<Content: View>: View {
    var title: String?
    var symbol: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Label {
                    Text(title).font(.headline)
                } icon: {
                    if let symbol { Image(systemName: symbol).foregroundStyle(.secondary) }
                }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator.opacity(0.5)))
    }
}

/// Label / value row with a fixed-width label column.
struct InfoRow: View {
    var label: String
    var value: String
    var mono = false
    var emphasis: Color? = nil

    init(_ label: String, _ value: String?, mono: Bool = false, emphasis: Color? = nil) {
        self.label = label
        self.value = value ?? "—"
        self.mono = mono
        self.emphasis = emphasis
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).foregroundStyle(.secondary).frame(width: 170, alignment: .leading)
            Text(value)
                .font(mono ? .system(.body, design: .monospaced) : .body)
                .foregroundStyle(emphasis ?? .primary)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}

struct FindingRow: View {
    var finding: Finding
    var compact = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: finding.severity.symbol)
                .foregroundStyle(finding.severity.color)
                .font(compact ? .body : .title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(finding.title).font(compact ? .callout.weight(.semibold) : .body.weight(.semibold))
                if !compact || finding.severity >= .warning {
                    Text(finding.detail).font(compact ? .caption : .callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let r = finding.recommendation, !compact {
                    Label(r, systemImage: "arrow.right.circle").font(.callout).foregroundStyle(.primary.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .textSelection(.enabled)
    }
}

struct Pill: View {
    var text: String
    var color: Color = .secondary
    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

func formatW(_ mW: Int?) -> String {
    guard let mW else { return "—" }
    return String(format: "%.1f W", Double(mW) / 1000)
}

func formatV(_ mV: Int?) -> String {
    guard let mV else { return "—" }
    return String(format: "%.2f V", Double(mV) / 1000)
}

func formatA(_ mA: Int?) -> String {
    guard let mA else { return "—" }
    return String(format: "%.2f A", Double(mA) / 1000)
}

func hex(_ v: Int?, digits: Int = 4) -> String {
    guard let v else { return "—" }
    return String(format: "0x%0\(digits)X", v)
}
