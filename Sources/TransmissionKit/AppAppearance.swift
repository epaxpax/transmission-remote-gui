import Foundation

/// The app's light/dark setting. `system` follows macOS, including live changes.
public enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    public var id: Self { self }

    public static let defaultsKey = "appearanceMode"

    /// Raw `NSAppearance.Name` to put on `NSApp.appearance`; nil hands the choice back to macOS.
    public var appearanceName: String? {
        switch self {
        case .system: nil
        case .light: "NSAppearanceNameAqua"
        case .dark: "NSAppearanceNameDarkAqua"
        }
    }

    /// A missing or unknown stored value (e.g. written by a newer version) means `system`.
    public init(storedValue: String?) {
        self = storedValue.flatMap(Self.init(rawValue:)) ?? .system
    }

    public static func load(from defaults: UserDefaults = .standard) -> Self {
        Self(storedValue: defaults.string(forKey: defaultsKey))
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}
