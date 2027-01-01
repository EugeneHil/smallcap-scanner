import SwiftUI
import SmallCapScannerCore

/// The popover of a filter chip: the active mode's four editable thresholds
/// (volume minimum, price range, change minimum), stored per mode and
/// restored on launch (design §6).
struct ThresholdPopoverView: View {
    let model: ScreenerModel
    let mode: Mode

    /// The thresholds as they were when the popover opened; on close they
    /// decide whether a request is due.
    @State private var initialThresholds: Thresholds?

    private var thresholds: Thresholds { model.thresholds[mode.id] ?? mode.defaultThresholds }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(loc(mode.title))
                .font(.headline)

            LabeledContent(loc(mode.columns.first { $0.kind == .compact }?.title ?? "")) {
                numberField(\.volumeMin)
            }
            LabeledContent(loc("Price minimum")) {
                numberField(\.priceMin)
            }
            LabeledContent(loc("Price maximum")) {
                numberField(\.priceMax)
            }
            LabeledContent(loc("Change minimum")) {
                numberField(\.changeMin)
            }

            // Fields are edited one by one, so an inverted range is allowed
            // while typing and only pointed out (design §6).
            if thresholds.isPriceRangeInverted {
                Text(loc("The price range is inverted: the maximum must be above the minimum"))
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { initialThresholds = thresholds }
        .onDisappear {
            // One request per closed popover, none when nothing changed.
            if let initialThresholds, initialThresholds != thresholds {
                Task { await model.refreshAfterFilterEdit() }
            }
        }
    }

    private func numberField(_ keyPath: WritableKeyPath<Thresholds, Double>) -> some View {
        let binding = Binding<Double>(
            get: {
                thresholds[keyPath: keyPath]
            },
            set: { newValue in
                var updated = thresholds
                updated[keyPath: keyPath] = newValue
                model.setThresholds(updated, for: mode.id)
            }
        )
        // The app is Russian-only and the chips print a comma (Format.*), so
        // the field parses by ru_RU regardless of the system region.
        return TextField("", value: binding, format: .number.locale(Locale(identifier: "ru_RU")))
            .textFieldStyle(.roundedBorder)
            .frame(width: 110)
            .multilineTextAlignment(.trailing)
    }
}
