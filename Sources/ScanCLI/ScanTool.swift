import Foundation
import SmallCapScannerCore

/// `scan [premarket|regular] [--cookie]` — runs either mode once through the
/// same core as the app and prints the table as text with the data mode and
/// the lag (design §12). Used for the live checks of design §13.
@main
struct ScanTool {
    static func main() async {
        var mode = Mode.premarket
        var wantsCookie = false
        for argument in CommandLine.arguments.dropFirst() {
            switch argument {
            case "premarket": mode = .premarket
            case "regular": mode = .regular
            case "--cookie": wantsCookie = true
            default:
                FileHandle.standardError.write(Data("usage: scan [premarket|regular] [--cookie]\n".utf8))
                exit(2)
            }
        }

        let cookie: String?
        if wantsCookie {
            cookie = readHiddenLine(prompt: "Session cookie (input hidden): ")
        } else {
            cookie = nil
        }

        do {
            let scanner = URLSessionScanner()
            let request = ScanRequest(mode: mode, thresholds: mode.defaultThresholds)
            let response = try await scanner.scan(request, cookie: cookie)
            let processed = ScreenerPipeline.process(response, mode: mode)
            let rows = processed.rows.sorted { left, right in
                number(of: left[mode.sortKey]) ?? -1 > number(of: right[mode.sortKey]) ?? -1
            }
            printTable(mode: mode, rows: rows)
            printFooter(response: response)
        } catch {
            FileHandle.standardError.write(Data("scan failed: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func number(of value: FieldValue) -> Double? {
        if case let .number(n) = value { return n }
        return nil
    }

    private static func printTable(mode: Mode, rows: [ScanRow]) {
        if rows.isEmpty {
            print(loc("No stocks match the filter"))
            return
        }
        let cells = rows.map { row in
            mode.columns.map { column in text(of: column, row: row) }
        }
        let headers = mode.columns.map { loc($0.title) }
        var widths = headers.map(\.count)
        for line in cells {
            for (index, cell) in line.enumerated() {
                widths[index] = max(widths[index], cell.count)
            }
        }
        printRow(cells: headers, widths: widths)
        for line in cells {
            printRow(cells: line, widths: widths)
        }
    }

    private static func printRow(cells: [String], widths: [Int]) {
        var line = ""
        for (index, cell) in cells.enumerated() {
            if index > 0 { line += "  " }
            line += cell.padding(toLength: widths[index], withPad: " ", startingAt: 0)
        }
        print(line)
    }

    private static func text(of column: ColumnSpec, row: ScanRow) -> String {
        switch column.kind {
        case .ticker: return row.ticker
        case .compact:
            if case let .number(value) = row[column.key] { return Format.compact(value) }
            return Format.compact(nil)
        case .price:
            if case let .number(value) = row[column.key] { return Format.price(value) }
            return Format.price(nil)
        case .percent:
            if case let .number(value) = row[column.key] {
                return Format.change(value) + " " + (Format.changeColour(value) == .green ? "▲" : "▼")
            }
            return Format.change(nil)
        case .country:
            if case let .string(raw) = row[column.key] {
                let display = Country.display(raw)
                return (display.flag ?? "") + (display.flag != nil ? " " : "") + display.name
            }
            return "—"
        }
    }

    private static func printFooter(response: ScanResponse) {
        let dataMode = DataMode.from(response.updateMode)
        var parts = [locf("Data mode: %@", dataMode.label)]
        if let updateDate = response.updateDate {
            let lagMinutes = Int(Date().timeIntervalSince(updateDate) / 60)
            parts.append(locf("lag ≈ %d min", max(lagMinutes, 0)))
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm:ss"
            formatter.timeZone = TimeZone(identifier: "America/New_York")!
            formatter.locale = Locale(identifier: "en_US_POSIX")
            parts.append(locf("updated %@", formatter.string(from: updateDate) + " ET"))
        }
        print()
        print(parts.joined(separator: " · "))
    }
}
