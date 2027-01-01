import SwiftUI
import SmallCapScannerCore

/// The window of design §9: mode switch and status on top, filter chips and
/// the stale-data banner below, the table, then the footer.
struct ContentView: View {
    let model: ScreenerModel
    let chartLinks: ChartLinkStore

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: modeBinding) {
                    ForEach(Mode.all, id: \.id) { mode in
                        Text(loc(mode.segment)).tag(mode.id)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 340)

                Spacer()

                StatusAreaView(model: model)
            }
            .padding(.horizontal)
            .padding(.top, 10)

            FilterChipsView(model: model)
                .padding(.horizontal)
                .padding(.top, 8)

            if let banner = model.status.banner {
                bannerLine(banner)
            }

            tableArea
                .frame(maxHeight: .infinity)

            FooterView(model: model)
        }
        .navigationTitle(loc(model.mode.title))
        .padding(.bottom, 8)
    }

    private var modeBinding: Binding<ModeID> {
        Binding(
            get: { model.selectedMode },
            set: { id in Task { await model.select(id) } }
        )
    }

    private func bannerLine(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
            Spacer()
        }
        .font(.callout)
        .foregroundStyle(.orange)
        .padding(.horizontal)
        .padding(.top, 6)
    }

    @ViewBuilder
    private var tableArea: some View {
        if !model.hasAnswer {
            // Launch and the moment of a mode switch: no answer of the current
            // mode yet, so neither "no stocks" nor an empty table would be true.
            placeholder(loc("Loading…"))
        } else if model.rows.isEmpty && model.lastError == nil {
            placeholder(emptyTableMessage)
        } else {
            ScreenerTableView(
                columns: model.mode.columns,
                rows: model.rows,
                sortKey: model.sortKey,
                sortAscending: model.sortAscending,
                onSort: { model.setSort(key: $0) },
                markings: model.markings,
                openChart: { symbol in
                    // The default browser: TradingView's desktop app takes no
                    // chart link, and the browser loads the user's own layout.
                    if let url = ChartLink.url(chartLinks.links[model.selectedMode], for: symbol) {
                        NSWorkspace.shared.open(url)
                    }
                }
            )
            .opacity(model.lastError == nil ? 1 : 0.4)
            .padding(.top, 6)
        }
    }

    /// An empty table is explained when the reason is known (an inverted price
    /// range can never match), otherwise it is a plain "no stocks".
    private var emptyTableMessage: String {
        model.activeThresholds.isPriceRangeInverted
            ? loc("The price range is inverted: the maximum is not above the minimum")
            : loc("No stocks match the filter")
    }

    private func placeholder(_ text: String) -> some View {
        VStack {
            Spacer()
            Text(text)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }
}
