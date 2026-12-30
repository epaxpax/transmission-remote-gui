import SwiftUI
import UniformTypeIdentifiers
import TransmissionKit

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var showingStats = false
    @State private var showingRSS = false
    @State private var showingRules = false
    @State private var removeConfirm = false
    /// Whether the Details inspector is visible. Hidden by default; toggled via ⌘I / toolbar button. Persistent.
    @AppStorage("showInspector") private var showInspector = false
    /// Debounced "something is selected": a refresh or filter that drops the selection for a
    /// moment must not collapse and re-open the pane (the list columns would jump).
    @State private var hasSelection = false
    /// ⌘I with nothing selected shows the pane with its placeholder until something is selected.
    @State private var showsEmptyInspector = false

    @AppStorage(InspectorPosition.storageKey) private var inspectorPosition = InspectorPosition.right

    private static let inspectorWidthKey = "inspectorWidth"
    private static let defaultInspectorWidth = 400.0
    private static let inspectorHeightKey = "inspectorHeight"
    private static let defaultInspectorHeight = 300.0

    private var inspectorVisible: Bool {
        showInspector && (hasSelection || showsEmptyInspector)
    }

    /// Read without observing, so saving during a divider drag does not re-render the split view.
    private var inspectorWidth: CGFloat {
        let stored = UserDefaults.standard.double(forKey: Self.inspectorWidthKey)
        return CGFloat(stored >= 340 ? stored : Self.defaultInspectorWidth)
    }

    private var inspectorHeight: CGFloat {
        let stored = UserDefaults.standard.double(forKey: Self.inspectorHeightKey)
        return CGFloat(stored >= 200 ? stored : Self.defaultInspectorHeight)
    }

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 220)
        } detail: {
            // Details panel lives INSIDE the detail area (a split view), so its divider stays
            // below the toolbar and the table shares the space instead of the inspector
            // overlapping the toolbar. Beside the list or under it; the sidebar stays full height.
            Group {
                if inspectorPosition == .bottom {
                    VSplitView {
                        TorrentListView(detailsVisible: detailsVisible)
                            .frame(minHeight: 160)
                        if inspectorVisible {
                            TorrentDetailView()
                                .frame(minHeight: 200, idealHeight: inspectorHeight, maxHeight: .infinity)
                                .overlay(alignment: .top) { SplitGrip(vertical: false) }
                                .background(SplitDividerDragObserver { size in
                                    UserDefaults.standard.set(Double(size.height), forKey: Self.inspectorHeightKey)
                                })
                        }
                    }
                } else {
                    HSplitView {
                        TorrentListView(detailsVisible: detailsVisible)
                            .frame(minWidth: 420)
                        if inspectorVisible {
                            TorrentDetailView()
                                .frame(minWidth: 340, idealWidth: inspectorWidth, maxWidth: .infinity)
                                .overlay(alignment: .leading) { SplitGrip(vertical: true) }
                                .background(SplitDividerDragObserver { size in
                                    UserDefaults.standard.set(Double(size.width), forKey: Self.inspectorWidthKey)
                                })
                        }
                    }
                }
            }
            .searchable(text: $model.searchText, placement: .toolbar, prompt: loc("Keresés"))
            .task(id: model.selection.isEmpty) {
                if model.selection.isEmpty {
                    try? await Task.sleep(for: .milliseconds(300))
                    if !Task.isCancelled { hasSelection = false }
                } else {
                    hasSelection = true
                    showsEmptyInspector = false
                }
            }
        }
        .toolbar { toolbarContent }
        .onChange(of: model.inspectorToggleRequest) { toggleInspector() }
        .sheet(item: $model.addRequest, onDismiss: { model.presentNextIncoming() }) { request in
            AddTorrentView(incoming: request.incoming)
        }
        .sheet(isPresented: $showingStats) {
            StatisticsView().environment(model)
        }
        .sheet(isPresented: $showingRSS) {
            RSSView().environment(model)
        }
        .sheet(isPresented: $showingRules) {
            RulesView().environment(model)
        }
        .confirmationDialog(
            loc("Biztosan törlöd a kijelölt torrent(eket)?"),
            isPresented: $removeConfirm,
            titleVisibility: .visible
        ) {
            Button(loc("Törlés a listából"), role: .destructive) {
                Task { await model.remove(deleteData: false) }
            }
            Button(loc("Törlés az adatokkal együtt"), role: .destructive) {
                Task { await model.remove(deleteData: true) }
            }
            Button(loc("Mégse"), role: .cancel) {}
        }
        .dynamicTypeSize(DynamicTypeSize.forScale(model.uiScale))
        .onDrop(of: [.fileURL, .url, .text], isTargeted: nil) { providers in
            handleDrop(providers)
        }
        .task { model.autoConnectIfNeeded() }   // connect to the most recent server at launch
        .background { AppearanceProbe() }
    }

    /// UI-test copy only: exposes the window's effective light/dark scheme to Accessibility,
    /// so `Scripts/uitest/test_appearance.py` can check that the setting really reached it.
    private struct AppearanceProbe: View {
        @Environment(\.colorScheme) private var colorScheme
        private static let enabled = Bundle.main.bundleIdentifier?.hasSuffix(".uitest") == true
        var body: some View {
            // A static text, because AX reports its string as AXValue; an `accessibilityValue`
            // on a plain group never reaches System Events' `value` (it reads missing value).
            if Self.enabled {
                let scheme = colorScheme == .dark ? "dark" : "light"
                Text(scheme)
                    .foregroundStyle(.clear)
                    .frame(width: 1, height: 1)
                    .clipped()
                    .accessibilityIdentifier("main.appearance")
                    .accessibilityLabel(scheme)
            }
        }
    }

    /// Toggles what is on screen: if the pane is hidden only because nothing is selected,
    /// ⌘I shows it (with its placeholder) instead of silently switching the preference off.
    private func toggleInspector() {
        setInspectorVisible(!inspectorVisible)
    }

    private func setInspectorVisible(_ visible: Bool) {
        showInspector = visible
        showsEmptyInspector = visible && !hasSelection
    }

    /// What is on screen, for the torrent list's double-click.
    private var detailsVisible: Binding<Bool> {
        Binding(get: { inspectorVisible }, set: { setInspectorVisible($0) })
    }

    /// Dragged files and links use the same destination confirmation as Finder/browser opens.
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard model.isConnected else { return false }
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL, let item = IncomingTorrent.classify(url) else { return }
                    Task { @MainActor in model.enqueueIncoming([item]) }
                }
            } else if provider.canLoadObject(ofClass: URL.self) {
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, let item = IncomingTorrent.classify(url) else { return }
                    Task { @MainActor in model.enqueueIncoming([item]) }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                handled = true
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text, let item = IncomingTorrent.classify(text: text) else { return }
                    Task { @MainActor in model.enqueueIncoming([item]) }
                }
            }
        }
        return handled
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                model.showAddTorrent()
            } label: {
                Label(loc("Hozzáadás"), systemImage: "plus")
            }
            .disabled(!model.isConnected)

            Button {
                Task { await model.start() }
            } label: {
                Label(loc("Indítás"), systemImage: "play.fill")
            }
            .disabled(model.selection.isEmpty)

            Button {
                Task { await model.stop() }
            } label: {
                Label(loc("Leállítás"), systemImage: "pause.fill")
            }
            .disabled(model.selection.isEmpty)

            Button(role: .destructive) {
                removeConfirm = true
            } label: {
                Label(loc("Törlés"), systemImage: "trash")
            }
            .disabled(model.selection.isEmpty)

            Button {
                Task { await model.refresh() }
            } label: {
                Label(loc("Frissítés"), systemImage: "arrow.clockwise")
            }
            .disabled(!model.isConnected)
        }

        // More actions on the selection (verify / reannounce).
        ToolbarItem {
            Menu {
                Button { Task { await model.verify() } } label: {
                    Label(loc("Ellenőrzés (verify)"), systemImage: "checkmark.shield")
                }
                Button { Task { await model.reannounce() } } label: {
                    Label(loc("Újrabejelentés a trackernek"), systemImage: "dot.radiowaves.up.forward")
                }
                Divider()
                Button { Task { await model.setSequential(on: true) } } label: {
                    Label(loc("Streaming (sorrendi) letöltés be"), systemImage: "play.rectangle.on.rectangle")
                }
                .disabled(!model.supportsSequential)
                Button { Task { await model.setSequential(on: false) } } label: {
                    Label(loc("Streaming letöltés ki"), systemImage: "stop.rectangle")
                }
                .disabled(!model.supportsSequential)
                if !model.supportsSequential {
                    Text("\(loc("Sorrendi letöltéshez Transmission 4.1+ szükséges")) (\(loc("a szerveren")): \(model.daemonVersion))")
                }
            } label: {
                Label(loc("Egyéb műveletek"), systemImage: "ellipsis.circle")
            }
            .disabled(model.selection.isEmpty)
        }

        // Statistics panel (speed graph + totals).
        ToolbarItem {
            Button { showingStats = true } label: {
                Label(loc("Statisztika"), systemImage: "chart.line.uptrend.xyaxis")
            }
            .disabled(!model.isConnected)
        }

        // RSS auto-downloader manager.
        ToolbarItem {
            Button { showingRSS = true } label: {
                Label(loc("RSS auto-letöltő"), systemImage: "dot.radiowaves.up.forward")
            }
        }

        // Rule engine manager (list, order, run).
        ToolbarItem {
            Button { showingRules = true } label: {
                Label(loc("Szabályok"), systemImage: "slider.horizontal.3")
            }
            .disabled(!model.isConnected)
        }

        // Alternative ("turtle") speed limit on/off — global session toggle.
        ToolbarItem {
            Button {
                model.toggleAltSpeed()
            } label: {
                Label(loc("Turtle mód"), systemImage: model.isAltSpeedOn ? "tortoise.fill" : "tortoise")
            }
            .disabled(!model.isConnected)
            .foregroundStyle(model.isAltSpeedOn ? Color.green : Color.primary)
            .help(model.isAltSpeedOn ? loc("Alternatív sebességkorlát BE — kikapcsolás") : loc("Alternatív sebességkorlát (turtle) bekapcsolása"))
        }

        // Opens/closes the Details panel; the arrow chooses where it sits (right or bottom).
        ToolbarItem {
            Menu {
                Picker(loc("Részletek helye"), selection: $inspectorPosition) {
                    ForEach(InspectorPosition.allCases) { position in
                        Label(loc(position.title), systemImage: position.systemImage).tag(position)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(loc("Részletek"), systemImage: inspectorPosition.systemImage)
            } primaryAction: {
                toggleInspector()
            }
            .help(loc("Részletek panel megjelenítése/elrejtése (⌘I)"))
        }
    }
}

/// A small grabber at the Details panel's edge, so the split divider does not look like
/// just another row separator. Drawn by SwiftUI on top of the pane, purely visual: the
/// divider itself (and NSSplitView's styling of it) is left alone.
private struct SplitGrip: View {
    let vertical: Bool

    var body: some View {
        Capsule()
            .fill(.tertiary)
            .frame(width: vertical ? 4 : 36, height: vertical ? 36 : 4)
            .padding(vertical ? .leading : .top, 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Reports the pane size only when the user drags the split divider: NSSplitView adds
/// `NSSplitViewDividerIndex` to the resize notification just for divider drags, so window
/// resizes and the pane appearing or disappearing are not saved.
private struct SplitDividerDragObserver: NSViewRepresentable {
    let onDrag: (CGSize) -> Void

    func makeNSView(context: Context) -> ProbeView { ProbeView() }

    func updateNSView(_ view: ProbeView, context: Context) { view.onDrag = onDrag }

    final class ProbeView: NSView {
        var onDrag: ((CGSize) -> Void)?
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard window != nil, let split = enclosingSplitView() else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSSplitView.didResizeSubviewsNotification, object: split, queue: .main
            ) { [weak self] note in
                guard note.userInfo?["NSSplitViewDividerIndex"] != nil else { return }
                MainActor.assumeIsolated {
                    guard let self, let pane = split.arrangedSubviews.first(where: { self.isDescendant(of: $0) })
                    else { return }
                    self.onDrag?(pane.frame.size)
                }
            }
        }

        private func enclosingSplitView() -> NSSplitView? {
            var view = superview
            while let current = view {
                if let split = current as? NSSplitView { return split }
                view = current.superview
            }
            return nil
        }
    }
}

extension DynamicTypeSize {
    /// Maps the continuous UI zoom to the nearest Dynamic Type step (for SwiftUI texts).
    static func forScale(_ s: Double) -> DynamicTypeSize {
        switch s {
        case ..<0.9: return .small
        case ..<1.05: return .medium
        case ..<1.2: return .large
        case ..<1.35: return .xLarge
        case ..<1.5: return .xxLarge
        case ..<1.75: return .xxxLarge
        case ..<2.0: return .accessibility1
        case ..<2.3: return .accessibility2
        default: return .accessibility3
        }
    }
}
