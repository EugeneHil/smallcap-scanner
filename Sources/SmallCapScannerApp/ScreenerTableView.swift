import SwiftUI
import SmallCapScannerCore

/// The table (design §9): one column per `ColumnSpec`, headers sort on click
/// (nulls last, handled by the model), numeric cells centred, marked rows
/// carry a low-alpha wash of their colour plus a short leading border. The
/// swatch in front of each ticker applies the picker's colour on click; the
/// right-click menu stays as the second way to mark.
struct ScreenerTableView: View {
    let columns: [ColumnSpec]
    let rows: [ScanRow]
    let sortKey: String
    let sortAscending: Bool
    let onSort: (String) -> Void
    let markings: MarkingStore
    /// Opens the symbol's chart; nil disables the click.
    let openChart: ((String) -> Void)?

    /// Relative widths of the columns, by kind.
    private var totalWeight: CGFloat {
        columns.map(\.weight).reduce(0, +)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            VStack(spacing: 0) {
                headerRow(width: width)
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            dataRow(row, width: width)
                            Divider().opacity(0.4)
                        }
                    }
                }
            }
        }
    }

    private func headerRow(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(columns, id: \.key) { column in
                Button {
                    onSort(column.key)
                } label: {
                    HStack(spacing: 3) {
                        // Lines the header up with the ticker text, which
                        // starts after its swatch.
                        if column.kind == .ticker {
                            Color.clear.frame(width: RowSwatch.footprint, height: 0)
                        }
                        Text(loc(column.title))
                        if column.key == sortKey {
                            Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                                .font(.caption2)
                        }
                    }
                    .frame(width: cellWidth(column, width: width),
                           alignment: column.kind == .ticker || column.kind == .country ? .leading : .center)
                    // One line per header: a long title is cut with an ellipsis,
                    // never wrapped inside the 26 pt row.
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
    }

    private func dataRow(_ row: ScanRow, width: CGFloat) -> some View {
        let marking = markings.markings[row.ticker]
        return HStack(spacing: 0) {
            ForEach(columns, id: \.key) { column in
                cellText(column: column, row: row)
                    .frame(width: cellWidth(column, width: width),
                           alignment: column.kind == .ticker || column.kind == .country ? .leading : .center)
                    // One line per cell: long country names are cut with an
                    // ellipsis instead of wrapping inside the 24 pt row.
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(marking?.appColour.opacity(0.16))
        .overlay(alignment: .leading) {
            if let marking {
                Rectangle()
                    .fill(marking.appColour)
                    .frame(width: 3)
            }
        }
        .contextMenu {
            ForEach(MarkingColour.allCases, id: \.self) { colour in
                Button(colour.menuLabel) {
                    markings.set(colour, for: row.ticker)
                }
            }
            Divider()
            Button(loc("Remove marking")) {
                markings.clear(row.ticker)
            }
        }
    }

    @ViewBuilder
    private func cellText(column: ColumnSpec, row: ScanRow) -> some View {
        switch column.kind {
        case .ticker:
            HStack(spacing: 4) {
                RowSwatch(marking: markings.markings[row.ticker], tool: markings.tool) {
                    markings.applyTool(to: row.ticker)
                }
                TickerLink(title: row.ticker, symbol: row.symbol, open: openChart)
            }
        case .compact:
            if case let .number(value) = row[column.key] {
                Text(Format.compact(value)).monospacedDigit()
            } else {
                Text("—").foregroundStyle(.tertiary)
            }
        case .price:
            if case let .number(value) = row[column.key] {
                Text(Format.price(value)).monospacedDigit()
            } else {
                Text("—").foregroundStyle(.tertiary)
            }
        case .percent:
            if case let .number(value) = row[column.key] {
                Text(Format.change(value))
                    .monospacedDigit()
                    .foregroundStyle(Format.changeColour(value) == .green ? Color.green : Color.red)
            } else {
                Text("—").foregroundStyle(.tertiary)
            }
        case .country:
            if case let .string(raw) = row[column.key] {
                let display = Country.display(raw)
                HStack(spacing: 4) {
                    if let flag = display.flag { Text(flag) }
                    Text(display.name)
                }
            } else {
                Text("—").foregroundStyle(.tertiary)
            }
        }
    }

    private func cellWidth(_ column: ColumnSpec, width: CGFloat) -> CGFloat {
        (width - 24) * column.weight / totalWeight
    }
}

/// The ticker as a link: the pointer turns into a hand and the text is
/// underlined while hovered; a click opens the chart.
private struct TickerLink: View {
    let title: String
    let symbol: String
    let open: ((String) -> Void)?

    @State private var isHovering = false

    var body: some View {
        Button {
            open?(symbol)
        } label: {
            Text(title)
                .foregroundStyle(isHovering && open != nil ? Color.accentColor : Color.primary)
                .underline(isHovering && open != nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(open == nil)
        .onHover { hovering in
            isHovering = hovering
            // A button that does nothing must not advertise a click.
            if open != nil {
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
        }
        .help(open == nil ? "" : locf("Open %@ on TradingView", title))
        .accessibilityLabel(open == nil ? title : locf("Open %@ on TradingView", title))
    }
}

private extension ColumnSpec {
    var weight: CGFloat {
        switch kind {
        case .ticker: return 1.2
        case .country: return 1.3
        case .percent: return 1.1
        default: return 1.0
        }
    }
}
