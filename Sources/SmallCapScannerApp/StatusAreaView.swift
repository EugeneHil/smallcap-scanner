import SwiftUI
import SmallCapScannerCore

/// Top right of the window: status dot + headline, the data-mode capsule
/// ("с задержкой 15 мин" / "реальное время"), the pause button with the
/// current interval, and the manual refresh button (design §9, §5).
struct StatusAreaView: View {
    let model: ScreenerModel

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(colour(model.status.colour))
                .frame(width: 9, height: 9)
            Text(model.status.headline)
                .font(.callout.weight(.medium))

            if let dataMode = model.dataMode {
                Text(dataMode.label)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(colour(dataMode.colour).opacity(0.15), in: Capsule())
                    .foregroundStyle(colour(dataMode.colour))
            }

            pauseButton
            refreshButton
        }
    }

    /// "❚❚ 8 с" while running, "▶ 8 с" while paused; the interval shown is the
    /// mode's fast interval, the only one that matters during a session.
    private var pauseButton: some View {
        let interval = model.mode.fastInterval
        return Button {
            model.togglePause()
        } label: {
            Text(model.isPaused ? "▶ \(interval) с" : "❚❚ \(interval) с")
                .monospacedDigit()
                .frame(width: 62)
        }
        .help(loc(model.isPaused ? "Resume auto-refresh" : "Pause auto-refresh"))
    }

    private var refreshButton: some View {
        Button {
            Task { await model.refresh(manual: true) }
        } label: {
            Image(systemName: "arrow.clockwise")
        }
        .help(loc("Refresh now"))
    }

    private func colour(_ statusColour: StatusColour) -> Color {
        statusColour.appColour
    }
}
