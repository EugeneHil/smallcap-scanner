import SwiftUI
import SmallCapScannerCore

/// The popover of a filter chip: the active mode's four editable thresholds
/// (volume minimum, price range, change minimum), stored per mode and
/// restored on launch (design §6).
struct ThresholdPopoverView: View {
    let model: ScreenerModel
    let mode: Mode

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
        }
        .padding(14)
        .frame(width: 300)
    }

    private func numberField(_ keyPath: WritableKeyPath<Thresholds, Double>) -> some View {
        let binding = Binding<Double>(
            get: {
                (model.thresholds[mode.id] ?? mode.defaultThresholds)[keyPath: keyPath]
            },
            set: { newValue in
                var updated = model.thresholds[mode.id] ?? mode.defaultThresholds
                updated[keyPath: keyPath] = newValue
                model.setThresholds(updated, for: mode.id)
            }
        )
        return TextField("", value: binding, format: .number)
            .textFieldStyle(.roundedBorder)
            .frame(width: 110)
            .multilineTextAlignment(.trailing)
    }
}
