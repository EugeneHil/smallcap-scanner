import SwiftUI
import SmallCapScannerCore

/// Placeholder until the full table lands: a plain list of tickers.
struct ScreenerTableView: View {
    let columns: [ColumnSpec]
    let rows: [ScanRow]
    let sortKey: String
    let sortAscending: Bool
    let onSort: (String) -> Void
    let markings: MarkingStore

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(rows) { row in
                    Text(row.ticker)
                        .padding(.horizontal)
                        .padding(.vertical, 2)
                }
            }
        }
    }
}
