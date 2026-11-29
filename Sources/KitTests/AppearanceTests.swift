import AppKit
import TransmissionKit

func testAppearance(_ t: TestHarness) async {
    print("\nAppearance mode")
    await t.test("Light/Dark map to the AppKit appearance names, System to nil") {
        try t.expectEqual(AppAppearanceMode.system.appearanceName, nil)
        try t.expectEqual(AppAppearanceMode.light.appearanceName, NSAppearance.Name.aqua.rawValue)
        try t.expectEqual(AppAppearanceMode.dark.appearanceName, NSAppearance.Name.darkAqua.rawValue)
        for mode in [AppAppearanceMode.light, .dark] {
            let name = NSAppearance.Name(try t.unwrap(mode.appearanceName))
            try t.expectEqual(NSAppearance(named: name)?.name, name)
        }
    }
    await t.test("Missing or unknown stored value falls back to System") {
        try t.expectEqual(AppAppearanceMode(storedValue: nil), .system)
        try t.expectEqual(AppAppearanceMode(storedValue: ""), .system)
        try t.expectEqual(AppAppearanceMode(storedValue: "sepia"), .system)
        try t.expectEqual(AppAppearanceMode(storedValue: "dark"), .dark)
    }
    await t.test("The setting survives a save/load round trip") {
        let suite = "trgui.kittests.appearance.\(UUID().uuidString)"
        let defaults = try t.unwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try t.expectEqual(AppAppearanceMode.load(from: defaults), .system)
        for mode in AppAppearanceMode.allCases {
            mode.save(to: defaults)
            try t.expectEqual(defaults.string(forKey: AppAppearanceMode.defaultsKey), mode.rawValue)
            try t.expectEqual(AppAppearanceMode.load(from: defaults), mode)
        }
        defaults.set(42, forKey: AppAppearanceMode.defaultsKey)
        try t.expectEqual(AppAppearanceMode.load(from: defaults), .system)
    }
}
