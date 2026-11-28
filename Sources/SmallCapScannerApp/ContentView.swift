import SwiftUI
import SmallCapScannerCore

/// The window of design §9: mode switch and status on top, filter chips and
/// the stale-data banner below, the table, then the footer.
struct ContentView: View {
    let model: ScreenerModel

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
            set: { model.select($0) }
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
        if model.rows.isEmpty && model.lastError == nil {
            VStack {
                Spacer()
                Text(loc("No stocks match the filter"))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        } else {
            ScreenerTableView(
                columns: model.mode.columns,
                rows: model.rows,
                sortKey: model.sortKey,
                sortAscending: model.sortAscending,
                onSort: { model.setSort(key: $0) },
                markings: model.markings
            )
            .opacity(model.lastError == nil ? 1 : 0.4)
            .padding(.top, 6)
        }
    }
}
