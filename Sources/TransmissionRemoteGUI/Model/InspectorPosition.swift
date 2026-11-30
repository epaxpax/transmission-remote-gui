import Foundation

/// Where the Details panel sits in the main window: beside the list or under it.
enum InspectorPosition: String, CaseIterable, Identifiable {
    case right, bottom

    static let storageKey = "inspectorPosition"

    var id: String { rawValue }

    /// Hungarian key for `loc`.
    var title: String {
        switch self {
        case .right: return "Jobbra"
        case .bottom: return "Alul"
        }
    }

    var systemImage: String {
        switch self {
        case .right: return "sidebar.right"
        case .bottom: return "rectangle.bottomhalf.inset.filled"
        }
    }
}
