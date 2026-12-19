import SwiftUI

struct UptimeView: View {
    let startedAt: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Mac uptime", systemImage: "clock.arrow.circlepath")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(startedAt, style: .timer)
                .font(.system(.title, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Date {
    static var systemStart: Date {
        Date.now.addingTimeInterval(-ProcessInfo.processInfo.systemUptime)
    }
}
