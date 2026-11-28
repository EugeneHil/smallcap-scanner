import SwiftUI
import SmallCapScannerCore

extension StatusColour {
    var appColour: Color {
        switch self {
        case .green: return .green
        case .amber: return .orange
        case .grey: return .gray
        case .red: return .red
        }
    }
}

extension MarkingColour {
    var appColour: Color {
        switch self {
        case .yellow: return .yellow
        case .red: return .red
        case .blue: return .blue
        case .purple: return .purple
        }
    }

    var menuLabel: String {
        switch self {
        case .yellow: return loc("Yellow")
        case .red: return loc("Red")
        case .blue: return loc("Blue")
        case .purple: return loc("Purple")
        }
    }
}
