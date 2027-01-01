import SwiftUI
import SmallCapScannerCore

/// Top right of the window: status dot + headline, the data-mode capsule
/// ("с задержкой 15 мин" / "реальное время"), the pause button with the
/// current interval, and the manual refresh button (design §9, §5).
struct StatusAreaView: View {
    let model: ScreenerModel

    var body: some View {
        let area = HStack(spacing: 10) {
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
        // The raw error behind a red status, as the tooltip of the whole area.
        if let errorDetail {
            area.help(errorDetail)
        } else {
            area
        }
    }

    private var errorDetail: String? {
        model.lastError.map { String(describing: $0) }
    }

    /// "❚❚ 8 с" while running, "▶ 60 с" while paused: the interval the loop
    /// really runs at right now (design §9), fast in a live session, 60 s
    /// otherwise, 30 s after a failure.
    private var pauseButton: some View {
        let interval = locf("%d s", model.refreshInterval)
        return Button {
            model.togglePause()
        } label: {
            Text(model.isPaused ? "▶ \(interval)" : "❚❚ \(interval)")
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
        .disabled(model.isFetching)
    }

    private func colour(_ statusColour: StatusColour) -> Color {
        statusColour.appColour
    }
}
