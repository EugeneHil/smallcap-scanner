import SwiftUI
import SmallCapScannerCore

/// The footer (design §9): row count, the marking picker, marked count, the
/// two reset buttons, and the time of the last successful update on the right.
struct FooterView: View {
    let model: ScreenerModel

    var body: some View {
        HStack(spacing: 8) {
            Text("\(model.rows.count) \(Format.stocksPlural(model.rows.count))")
                .foregroundStyle(.secondary)

            // Ahead of the marked count, which comes and goes, so the picker
            // keeps its place.
            MarkingPickerView(markings: model.markings)

            // Rows of the current table that are marked; the reset button
            // below stays active while any marking is stored at all.
            if model.markedRowCount > 0 {
                Text("\(model.markedRowCount) \(loc("marked"))")
                    .foregroundStyle(.secondary)
            }

            Button(loc("Reset all markings")) {
                model.markings.clearAll()
            }
            .disabled(model.markings.markedCount == 0)

            Button(loc("Reset filters")) {
                model.resetFilters()
                Task { await model.refreshAfterFilterEdit() }
            }

            Spacer()

            if let lastUpdate = model.lastUpdate {
                Text(locf("Updated %@", updatedClock(lastUpdate)))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .font(.caption)
        .padding(.horizontal)
        .padding(.top, 6)
    }

    /// "07:42:15 ET".
    private func updatedClock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        formatter.timeZone = TimeZone(identifier: "America/New_York")!
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date) + " ET"
    }
}
