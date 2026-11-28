import SwiftUI
import SmallCapScannerCore

/// One read-only chip per filter of the active mode (design §9). The three
/// threshold chips open a popover with the mode's four editable numbers; the
/// exchanges and the stock rule are constants and stay plain labels.
struct FilterChipsView: View {
    let model: ScreenerModel

    var body: some View {
        let mode = model.mode
        let thresholds = model.thresholds[mode.id] ?? mode.defaultThresholds
        let volumeTitle = loc(column(mode, key: mode.volumeFilterKey).title)
        let priceTitle = loc(column(mode, kind: .price).title)
        let changeTitle = loc(column(mode, kind: .percent).title)
        let priceRange = "\(Format.price(thresholds.priceMin))–\(Format.price(thresholds.priceMax)) USD"

        return HStack(spacing: 8) {
            Text("NASDAQ · NYSE · NYSE Arca")
                .chipStyle()

            ThresholdChip(label: "\(volumeTitle) > \(Format.compact(thresholds.volumeMin))") {
                ThresholdPopoverView(model: model, mode: mode)
            }

            ThresholdChip(label: "\(priceTitle) \(priceRange)") {
                ThresholdPopoverView(model: model, mode: mode)
            }

            ThresholdChip(label: "\(changeTitle) > \(Format.change(thresholds.changeMin))") {
                ThresholdPopoverView(model: model, mode: mode)
            }

            Text(loc("Only stocks"))
                .chipStyle()

            Spacer()
        }
        .font(.caption)
    }

    private func column(_ mode: Mode, key: String) -> ColumnSpec {
        mode.columns.first { $0.key == key } ?? mode.columns[1]
    }

    private func column(_ mode: Mode, kind: ColumnKind) -> ColumnSpec {
        mode.columns.first { $0.kind == kind } ?? mode.columns[0]
    }
}

/// A chip that opens the threshold popover when clicked.
private struct ThresholdChip<Popover: View>: View {
    let label: String
    @ViewBuilder let popover: Popover

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Text(label)
        }
        .buttonStyle(.plain)
        .chipStyle()
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            popover
        }
    }
}

extension View {
    func chipStyle() -> some View {
        self.padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.06), in: Capsule())
            .foregroundStyle(.secondary)
    }
}
