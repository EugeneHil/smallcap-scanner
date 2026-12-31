import SwiftUI
import SmallCapScannerCore

/// The marking picker in the footer: the four colours plus "No colour" as
/// round swatches, the selected one ringed. A colour is chosen once and then
/// painted onto any number of tickers by clicking their row swatches, with no
/// menu in between.
struct MarkingPickerView: View {
    let markings: MarkingStore

    var body: some View {
        HStack(spacing: 2) {
            ForEach(MarkingColour.allCases, id: \.self) { colour in
                swatch(colour)
            }
            swatch(nil)
        }
    }

    private func swatch(_ colour: MarkingColour?) -> some View {
        let title = colour?.menuLabel ?? loc("No colour")
        return Button {
            markings.selectTool(colour)
        } label: {
            glyph(colour)
                .frame(width: 12, height: 12)
                .overlay {
                    if markings.tool == colour {
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.7), lineWidth: 1)
                            .frame(width: 18, height: 18)
                    }
                }
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private func glyph(_ colour: MarkingColour?) -> some View {
        if let colour {
            Circle().fill(colour.appColour)
        } else {
            // An empty circle with a slash: no colour.
            ZStack {
                Circle().strokeBorder(Color.secondary.opacity(0.7), lineWidth: 1)
                Rectangle()
                    .fill(Color.secondary.opacity(0.7))
                    .frame(width: 1, height: 10)
                    .rotationEffect(.degrees(45))
            }
        }
    }
}

/// The small field in front of a ticker: filled with the marking's colour,
/// outlined while unmarked. One click applies the picker's colour, or removes
/// the marking while "No colour" is selected or the ticker already carries
/// the selected colour.
struct RowSwatch: View {
    let marking: MarkingColour?
    let tool: MarkingColour?
    let action: () -> Void

    @State private var isHovering = false

    /// Swatch plus its share of the cell: the ticker text starts after it,
    /// and so does the column header.
    static let footprint: CGFloat = 20

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 3)
                .fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(border, lineWidth: 1))
                .frame(width: 12, height: 12)
                .frame(width: 16, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }

    private var help: String {
        removesMarking ? loc("Remove marking") : locf("Mark %@", tool?.menuLabel ?? "")
    }

    /// Whether a click takes the marking off rather than putting one on.
    private var removesMarking: Bool {
        marking != nil && (tool == nil || tool == marking)
    }

    /// Hovered, the swatch previews the result: an unmarked one shows the
    /// picker's colour faintly, one about to be cleared dims.
    private var fill: Color {
        if let marking {
            return isHovering && removesMarking ? marking.appColour.opacity(0.4) : marking.appColour
        }
        if isHovering, let tool { return tool.appColour.opacity(0.4) }
        return isHovering ? Color.primary.opacity(0.12) : .clear
    }

    private var border: Color {
        marking == nil ? Color.primary.opacity(isHovering ? 0.6 : 0.25) : .clear
    }
}
