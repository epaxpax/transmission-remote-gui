import SwiftUI
import AppKit
import TransmissionKit

/// The buttons next to a daemon-side destination field, shared by the Add and Move dialogs:
/// favorite star, a menu of the default, favorite and recently used directories, and — when
/// the server has path mappings — a folder picker that translates a local folder on a mounted
/// share into the daemon path.
struct DownloadDirControls: View {
    @Binding var path: String
    /// Accessibility identifier prefix ("add" / "move").
    let idPrefix: String

    @Environment(AppModel.self) private var model
    @State private var pickError: String?

    private var isFavorite: Bool { model.downloadDirs.isFavorite(path) }
    private var canFavorite: Bool { TorrentRowMenu.sanitizedLocation(path) != nil }
    private var mappings: [PathMapping] { model.selectedServer?.pathMappings ?? [] }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if isFavorite { model.removeFavoriteDownloadDir(path) } else { model.addFavoriteDownloadDir(path) }
            } label: {
                Image(systemName: isFavorite ? "star.fill" : "star")
            }
            .buttonStyle(.borderless)
            .disabled(!canFavorite)
            .help(isFavorite ? loc("Eltávolítás a kedvencek közül") : loc("Hozzáadás a kedvencekhez"))
            .accessibilityLabel(isFavorite ? loc("Eltávolítás a kedvencek közül") : loc("Hozzáadás a kedvencekhez"))
            .accessibilityIdentifier("\(idPrefix).downloadDir.favorite")

            menu

            if !mappings.isEmpty {
                Button { pickFolder() } label: { Image(systemName: "folder") }
                    .buttonStyle(.borderless)
                    .help(loc("Mappa kiválasztása a csatolt megosztáson"))
                    .accessibilityLabel(loc("Mappa kiválasztása a csatolt megosztáson"))
                    .accessibilityIdentifier("\(idPrefix).downloadDir.browse")
            }
        }
        .alert(loc("Ez a mappa nincs a szerver útvonal-hozzárendelései között."),
               isPresented: Binding(get: { pickError != nil }, set: { if !$0 { pickError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(pickError ?? "")
        }
    }

    private var menu: some View {
        let dirs = model.downloadDirs
        return Menu {
            if let defaultDir = model.defaultDownloadDir {
                Button(loc("Alapértelmezett mappa") + ": " + defaultDir) { path = defaultDir }
                    .accessibilityIdentifier("\(idPrefix).downloadDir.default")
            }
            if !dirs.favorites.isEmpty {
                Section(loc("Kedvencek")) {
                    ForEach(dirs.favorites, id: \.self) { dir in
                        Button(dir) { path = dir }
                    }
                }
            }
            if !dirs.recent.isEmpty {
                Section(loc("Legutóbb használt")) {
                    ForEach(dirs.recent, id: \.self) { dir in
                        Button(dir) { path = dir }
                    }
                }
            }
            Divider()
            if isFavorite {
                Button(loc("Eltávolítás a kedvencek közül")) { model.removeFavoriteDownloadDir(path) }
            } else {
                Button(loc("Hozzáadás a kedvencekhez")) { model.addFavoriteDownloadDir(path) }
                    .disabled(!canFavorite)
            }
            if !dirs.favorites.isEmpty {
                Menu(loc("Kedvenc eltávolítása")) {
                    ForEach(dirs.favorites, id: \.self) { dir in
                        Button(dir) { model.removeFavoriteDownloadDir(dir) }
                    }
                }
            }
            Button(loc("Előzmények törlése")) { model.clearRecentDownloadDirs() }
                .disabled(dirs.recent.isEmpty)
        } label: {
            Image(systemName: "folder.badge.gearshape")
        }
        .menuIndicator(.visible)
        .fixedSize()
        .help(loc("Kedvenc és legutóbbi mappák"))
        .accessibilityLabel(loc("Kedvenc és legutóbbi mappák"))
        .accessibilityIdentifier("\(idPrefix).downloadDir.menu")
    }

    /// Opens a folder panel on the mapped share (the current path's local folder when it maps,
    /// otherwise the first mapping's root) and writes back the daemon-side path.
    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = loc("Kiválasztás")
        if let current = try? PathMapping.resolve(path, using: mappings) {
            panel.directoryURL = current.url
        } else if let first = mappings.first {
            panel.directoryURL = URL(fileURLWithPath: first.localPath, isDirectory: true)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let remote = PathMapping.remotePath(forLocal: url.standardizedFileURL.path, using: mappings) {
            path = remote
        } else {
            pickError = url.path
        }
    }
}
