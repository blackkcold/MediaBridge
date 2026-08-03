import SwiftUI

enum MBColor {
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let panel = Color(nsColor: .controlBackgroundColor)
    static let safety = Color(red: 0.08, green: 0.55, blue: 0.48)
    static let warning = Color(red: 0.92, green: 0.58, blue: 0.12)
    static let danger = Color(red: 0.82, green: 0.22, blue: 0.25)
    static let source = Color(red: 0.28, green: 0.48, blue: 0.88)
    static let destination = Color(red: 0.52, green: 0.36, blue: 0.83)
    static let separator = Color(nsColor: .separatorColor)
}

struct PanelModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(18)
            .background(MBColor.panel)
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(.separator.opacity(0.6), lineWidth: 1)
            }
            .compositingGroup()
            .clipShape(.rect(cornerRadius: 12))
    }
}

extension View {
    func mbPanel() -> some View { modifier(PanelModifier()) }
}

struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(color)
            .background(color.opacity(0.12), in: .capsule)
            .accessibilityLabel(text)
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(tint.opacity(0.08), in: .rect(cornerRadius: 10))
    }
}

enum MBFormat {
    static let bytes = ByteCountFormatStyle(style: .file, allowedUnits: .all, spellsOutZero: true, includesActualByteCount: false)

    static func byteCount(_ value: Int64) -> String { value.formatted(bytes) }
    static func speed(_ value: Double) -> String { "\(Int64(value).formatted(bytes))/s" }
    static func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
    static func timestamp(_ value: Date?) -> String {
        value?.formatted(
            .dateTime
                .year().month(.twoDigits).day(.twoDigits)
                .hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits)
        ) ?? "未记录"
    }
}
