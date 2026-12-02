import SwiftUI
import AppKit
import TransmissionKit

@main
struct TransmissionRemoteGUIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// Owned by the app delegate, so Finder / browser open events (which AppKit delivers to the
    /// delegate, possibly before any window exists) can reach it.
    private var model: AppModel { appDelegate.model }

    /// Identifier of the main window — used to reopen it from the menu bar (`openWindow`).
    static let mainWindowID = "main"

    @AppStorage(InspectorPosition.storageKey) private var inspectorPosition = InspectorPosition.right

    var body: some Scene {
        WindowGroup(id: Self.mainWindowID) {
            ContentView()
                .environment(model)
                .frame(minWidth: 960, minHeight: 560)
        }
        .windowToolbarStyle(.unified)
        // Open events (.torrent files, magnet links) are handled by `AppDelegate`; without this
        // SwiftUI would additionally open a new main window for each one.
        .handlesExternalEvents(matching: [])
        .commands {
            CommandGroup(after: .appInfo) {
                Button(loc("Frissítések keresése…")) { Task { await UpdateChecker.shared.check(manual: true) } }
            }
            SidebarCommands()
            CommandGroup(after: .sidebar) {
                Button(loc("Részletek panel megjelenítése/elrejtése")) { model.inspectorToggleRequest += 1 }
                    .keyboardShortcut("i", modifiers: .command)
                Picker(loc("Részletek helye"), selection: $inspectorPosition) {
                    ForEach(InspectorPosition.allCases) { position in
                        Text(loc(position.title)).tag(position)
                    }
                }
            }
            CommandMenu(loc("Szerver")) {
                Button(loc("Csatlakozás")) { model.connectSelected() }
                    .keyboardShortcut("k", modifiers: .command)
                    .disabled(model.selectedServer == nil || model.isConnected)
                Button(loc("Kapcsolat bontása")) { model.disconnectByUser() }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .disabled(model.connection == .disconnected)
                if !model.servers.isEmpty {
                    Divider()
                    Picker(loc("Szerver"), selection: Binding(
                        get: { model.selectedServerID },
                        set: { id in if let server = model.servers.first(where: { $0.id == id }) { model.connect(to: server) } }
                    )) {
                        ForEach(model.servers) { server in
                            Text(server.name).tag(Optional(server.id))
                        }
                    }
                    .pickerStyle(.inline)
                }
            }
            MainWindowCommands(delegate: appDelegate)
            CommandGroup(after: .toolbar) {
                Button(loc("Nagyítás")) { model.zoomIn() }
                    .keyboardShortcut("+", modifiers: .command)
                Button(loc("Kicsinyítés")) { model.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                Button(loc("Eredeti méret")) { model.zoomReset() }
                    .keyboardShortcut("0", modifiers: .command)
                Divider()
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .frame(width: 580, height: 460)
        }

        // Menu bar (tray) icon: shows down/up speed in the bar; the popover shows a live
        // speed graph + stats (Stats-app style) and window/quit controls.
        MenuBarExtra(isInserted: Binding(get: { model.showMenuBarItem }, set: { model.showMenuBarItem = $0 })) {
            MenuBarContent(model: model)
        } label: {
            MenuBarLabel(model: model, delegate: appDelegate)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Window → Main Window. Commands exist from launch on even without a menu bar item, so this
/// is also where the app delegate gets a way to (re)open the main window for open events.
private struct MainWindowCommands: Commands {
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        let open = openWindow
        if delegate.openMainWindow == nil {
            DispatchQueue.main.async { delegate.openMainWindow = { open(id: TransmissionRemoteGUIApp.mainWindowID) } }
        }
        return CommandGroup(before: .windowList) {
            Button(loc("Fő ablak")) { delegate.showMainWindow() }
                .keyboardShortcut("1", modifiers: .command)
            Divider()
        }
    }
}

/// Label shown in the menu bar: icon + current down/up speed.
private struct MenuBarLabel: View {
    let model: AppModel
    let delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        let down = model.sessionStats?.downloadSpeed ?? 0
        let up = model.sessionStats?.uploadSpeed ?? 0
        Image(nsImage: AppIcon.menuBarImage(text: model.isConnected ? "↓\(short(down)) ↑\(short(up))" : nil))
        // The menu bar label is rendered from launch on, even when no window exists — so it is
        // where the app delegate gets a way to (re)open the main window for open events.
        .task { delegate.openMainWindow = { openWindow(id: TransmissionRemoteGUIApp.mainWindowID) } }
    }

    /// Compact speed for the menu bar (e.g. "1.2M").
    private func short(_ bytesPerSec: Int) -> String {
        guard bytesPerSec > 0 else { return "0" }
        let kb = Double(bytesPerSec) / 1024
        if kb < 1000 { return "\(Int(kb))k" }
        return String(format: "%.1fM", kb / 1024)
    }
}

/// Popover content of the menu bar icon: live speed graph + stats, and controls.
private struct MenuBarContent: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.isConnected, let stats = model.sessionStats {
                HStack(spacing: 28) {
                    speed(loc("Letöltés"), Format.rateOrZero(stats.downloadSpeed ?? 0), .green)
                    speed(loc("Feltöltés"), Format.rateOrZero(stats.uploadSpeed ?? 0), .blue)
                }
                if model.speedHistory.count > 1 {
                    SpeedChartView(samples: model.speedHistory, showBaseline: false)
                        .frame(height: 56)
                }
                if let free = model.freeSpace, free > 0 {
                    Text(loc("Szabad hely") + ": " + Format.size(free))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(loc("Nincs kapcsolat")).foregroundStyle(.secondary)
            }

            Divider()
            Button { showWindow() } label: { Label(loc("Ablak előtérbe"), systemImage: "macwindow") }
                .buttonStyle(.plain)
            Toggle(loc("Dock-ikon megjelenítése"), isOn: $model.showDockIcon)
                .toggleStyle(.checkbox)
            Divider()
            Button { NSApp.terminate(nil) } label: { Label(loc("Kilépés"), systemImage: "power") }
                .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 260)
    }

    private func speed(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }

    /// Brings the main window to the front; if no live window remains (e.g. it was closed
    /// while the app lived only in the menu bar), reopens the `WindowGroup`.
    private func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let win = NSApp.windows.first(where: { $0.canBecomeMain }) {
            win.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: TransmissionRemoteGUIApp.mainWindowID)
        }
    }
}

/// An app launched from SwiftPM (without a bundle) must request the `.regular` activation
/// policy manually, otherwise it gets no focus and no Dock icon appears.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    /// `.torrent` files (Finder "Open" / "Open With" / double-click) and `magnet:` links
    /// (clicked in a browser).
    func application(_ application: NSApplication, open urls: [URL]) {
        model.openIncoming(urls)
        showMainWindow()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        model.applyAppearance()   // before the first window is drawn
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Dock icon visibility is decided by the saved setting (toggleable from the menu bar).
        let showDock = (UserDefaults.standard.object(forKey: AppModel.showDockIconKey) as? Bool) ?? true
        NSApp.setActivationPolicy(showDock ? .regular : .accessory)
        NSApp.applicationIconImage = AppIcon.dockIcon()
        NSApp.activate(ignoringOtherApps: true)
        Notifier.requestAuthorization()
        model.watchFolders.update(servers: model.servers)
        startMaintenance()
    }

    /// Once a minute: the update check and the usage ping each decide themselves whether
    /// they are due (daily), so a tick is only a couple of date comparisons. The ping waits
    /// for a connection, because it reports the daemon version.
    private func startMaintenance() {
        guard Bundle.main.bundleIdentifier != nil else { return }   // not under `swift run`
        Task { @MainActor [model] in
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                await UpdateChecker.shared.checkIfDue()
                if model.isConnected { await UsageStats.shared.pingIfDue(daemonVersion: model.sessionInfo?.version) }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    /// Opens the main `WindowGroup` window (set by the menu bar label once it is rendered).
    var openMainWindow: (() -> Void)? {
        didSet { if wantsMainWindow { showMainWindow() } }
    }
    private var wantsMainWindow = false

    /// Brings the main window forward. Needed because the main scene does not handle open
    /// events: on a cold launch by double-clicking a `.torrent`, SwiftUI opens no window at all.
    func showMainWindow() {
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        // SwiftUI names WindowGroup windows "<id>-AppWindow-<n>"; this skips Settings, and a
        // minimized main window counts (bringing it back instead of opening a second one).
        let mainID = TransmissionRemoteGUIApp.mainWindowID
        if let win = NSApp.windows.first(where: {
            ($0.identifier?.rawValue.hasPrefix(mainID) ?? false) && ($0.isVisible || $0.isMiniaturized)
        }) {
            wantsMainWindow = false
            if win.isMiniaturized { win.deminiaturize(nil) }
            win.makeKeyAndOrderFront(nil)
        } else if let openMainWindow {
            wantsMainWindow = false
            openMainWindow()
        } else {
            wantsMainWindow = true   // label not rendered yet; `openMainWindow`'s didSet retries
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Because of the menu bar icon, do not quit when the last window closes (reopenable from the tray).
        false
    }
}
