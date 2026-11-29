import SwiftUI
import UniformTypeIdentifiers
import TransmissionKit

struct AddTorrentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var magnet = ""
    @State private var paused = false
    @State private var fileImporter = false
    @State private var torrentFile: URL?
    @State private var isAdding = false
    /// Daemon-side destination for this torrent only; prefilled with the daemon's default.
    @State private var downloadDir = ""
    @State private var selectedLabels: [String] = []
    /// Labels created in this dialog; listed in the menu so they can be unticked again.
    @State private var createdLabels: [String] = []
    @State private var newLabel = ""
    /// Set when the torrent was added but its labels could not be applied afterwards.
    @State private var labelFailure: String?

    init(incoming: IncomingTorrent? = nil) {
        switch incoming {
        case .file(let url): _torrentFile = State(initialValue: url)
        case .link(let value): _magnet = State(initialValue: value)
        case nil: break
        }
    }

    /// The field may be empty (= daemon default), otherwise it must be an absolute daemon path.
    private var downloadDirIsValid: Bool {
        let trimmed = downloadDir.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || TorrentRowMenu.sanitizedLocation(trimmed) != nil
    }

    private var currentDirIsFavorite: Bool { model.downloadDirs.isFavorite(downloadDir) }
    private var canFavoriteCurrentDir: Bool {
        TorrentRowMenu.sanitizedLocation(downloadDir) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(loc("Torrent hozzáadása")).font(.title2.bold())

            VStack(alignment: .leading, spacing: 6) {
                if let torrentFile {
                    Text(torrentFile.lastPathComponent)
                        .lineLimit(2)
                        .accessibilityIdentifier("add.file")
                    Button(loc("Magnet link vagy URL")) { self.torrentFile = nil }
                } else {
                    Text(loc("Magnet link vagy URL")).font(.callout).foregroundStyle(.secondary)
                    TextField("magnet:?xt=… vagy https://…", text: $magnet, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("add.magnet")
                }
            }

            downloadDirSection

            if model.labelsSupported { labelsSection }

            HStack {
                Button {
                    fileImporter = true
                } label: {
                    Label(loc(".torrent fájl választása"), systemImage: "doc.badge.plus")
                }
                Spacer()
                Toggle(loc("Leállítva add hozzá"), isOn: $paused)
            }

            Spacer()

            if let labelFailure {
                Text(loc("A torrent hozzáadva, de a címkéket nem sikerült beállítani:") + " " + labelFailure)
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("add.labels.error")
            }

            HStack {
                Spacer()
                if labelFailure != nil {
                    Button(loc("Kész")) { dismiss() }
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("add.done")
                } else {
                    Button(loc("Mégse")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button(loc("Hozzáadás")) {
                        submit()
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled((torrentFile == nil && magnet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                              || !downloadDirIsValid || !model.isConnected)
                    .accessibilityIdentifier("add.submit")
                }
            }
        }
        .disabled(isAdding)
        .interactiveDismissDisabled(isAdding)
        .padding(20)
        .frame(width: 520, height: model.labelsSupported ? 440 : 350)
        .fileImporter(
            isPresented: $fileImporter,
            allowedContentTypes: [UTType(filenameExtension: "torrent") ?? .data]
        ) { result in
            if case .success(let url) = result {
                torrentFile = url
            }
        }
        .onAppear { prefillDownloadDir() }
        // Session info may arrive after the sheet opened: fill in the default if still empty.
        .onChange(of: model.defaultDownloadDir) { prefillDownloadDir() }
    }

    private var labelsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(loc("Címkék")).font(.callout).foregroundStyle(.secondary)
            Menu {
                Button {
                    selectedLabels.removeAll()
                } label: {
                    Label(loc("Nincs címke"), systemImage: selectedLabels.isEmpty ? "checkmark" : "tag")
                }
                if !labelChoices.isEmpty {
                    Divider()
                    ForEach(labelChoices, id: \.self) { label in
                        Button {
                            selectedLabels = TorrentLabels.toggling(label, in: selectedLabels)
                        } label: {
                            Label(label, systemImage: selectedLabels.contains(label) ? "checkmark" : "tag")
                        }
                    }
                }
            } label: {
                HStack {
                    Text(selectedLabels.isEmpty ? loc("Nincs címke") : selectedLabels.joined(separator: ", "))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            }
            .accessibilityIdentifier("add.labels")
            HStack(spacing: 6) {
                TextField(loc("Új címke"), text: $newLabel)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("add.label.new")
                    .onSubmit(createLabel)
                Button(loc("Létrehozás"), action: createLabel)
                    .disabled(TorrentLabels.problem(with: newLabel) != nil)
                    .accessibilityIdentifier("add.label.create")
            }
            if TorrentLabels.problem(with: newLabel) == .containsComma {
                Text(loc("A címke nem tartalmazhat vesszőt.")).font(.caption).foregroundStyle(.red)
                    .accessibilityIdentifier("add.label.error")
            }
        }
    }

    private var labelChoices: [String] {
        TorrentLabels.choices(model.labelGroups.map(\.value), including: createdLabels)
    }

    private func createLabel() {
        guard TorrentLabels.problem(with: newLabel) == nil else { return }
        let label = TorrentLabels.normalized(newLabel)
        if !createdLabels.contains(label) { createdLabels.append(label) }
        selectedLabels = TorrentLabels.adding(label, to: selectedLabels)
        newLabel = ""
    }

    // MARK: - Download directory

    private var downloadDirSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(loc("Célmappa a szerveren (abszolút útvonal)")).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                TextField(model.defaultDownloadDir ?? "/mnt/data/…", text: $downloadDir)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("add.downloadDir")
                    .accessibilityLabel(loc("Célmappa a szerveren (abszolút útvonal)"))
                Button {
                    if currentDirIsFavorite {
                        model.removeFavoriteDownloadDir(downloadDir)
                    } else {
                        model.addFavoriteDownloadDir(downloadDir)
                    }
                } label: {
                    Image(systemName: currentDirIsFavorite ? "star.fill" : "star")
                }
                .buttonStyle(.borderless)
                .disabled(!canFavoriteCurrentDir)
                .help(currentDirIsFavorite ? loc("Eltávolítás a kedvencek közül") : loc("Hozzáadás a kedvencekhez"))
                .accessibilityLabel(currentDirIsFavorite ? loc("Eltávolítás a kedvencek közül") : loc("Hozzáadás a kedvencekhez"))
                .accessibilityIdentifier("add.downloadDir.favorite")
                downloadDirMenu
            }
            let mapped = DownloadDirectories.mappedDestinations(model.selectedServer?.pathMappings ?? [])
            if !mapped.isEmpty {
                Picker(loc("Mentés ide:"), selection: $downloadDir) {
                    if !mapped.contains(downloadDir) {
                        Text(downloadDir.isEmpty ? loc("Alapértelmezett mappa") : downloadDir).tag(downloadDir)
                    }
                    ForEach(mapped, id: \.self) { dir in
                        Text(dir).tag(dir)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("add.downloadDir.mappings")
            }
            if downloadDirIsValid {
                Text(loc("Csak ennél a torrentnél — a szerver alapértelmezett mappája nem változik."))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(loc("Abszolút útvonalat adj meg, vagy hagyd üresen az alapértelmezett mappához."))
                    .font(.caption).foregroundStyle(.red)
                    .accessibilityIdentifier("add.downloadDir.error")
            }
        }
    }

    private var downloadDirMenu: some View {
        let dirs = model.downloadDirs
        return Menu {
            if let defaultDir = model.defaultDownloadDir {
                Button(loc("Alapértelmezett mappa") + ": " + defaultDir) { downloadDir = defaultDir }
                    .accessibilityIdentifier("add.downloadDir.default")
            }
            if !dirs.favorites.isEmpty {
                Section(loc("Kedvencek")) {
                    ForEach(dirs.favorites, id: \.self) { dir in
                        Button(dir) { downloadDir = dir }
                    }
                }
            }
            if !dirs.recent.isEmpty {
                Section(loc("Legutóbb használt")) {
                    ForEach(dirs.recent, id: \.self) { dir in
                        Button(dir) { downloadDir = dir }
                    }
                }
            }
            Divider()
            if currentDirIsFavorite {
                Button(loc("Eltávolítás a kedvencek közül")) { model.removeFavoriteDownloadDir(downloadDir) }
            } else {
                Button(loc("Hozzáadás a kedvencekhez")) { model.addFavoriteDownloadDir(downloadDir) }
                    .disabled(!canFavoriteCurrentDir)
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
        .accessibilityIdentifier("add.downloadDir.menu")
    }

    private func prefillDownloadDir() {
        if downloadDir.isEmpty, let dir = model.defaultDownloadDir { downloadDir = dir }
    }

    /// What to send with `torrent-add` (nil = let the daemon use its default) and how to record
    /// it in this server's history once the add succeeded. The server is captured now, so a
    /// server switch while the request runs cannot file the path under the wrong server.
    private func resolvedDownloadDir() -> (dir: String?, record: @MainActor () -> Void) {
        let dir = DownloadDirectories.effectiveDownloadDir(downloadDir, daemonDefault: model.defaultDownloadDir)
        let serverID = model.selectedServerID
        return (dir, {
            if let dir, let serverID { model.recordUsedDownloadDir(dir, serverID: serverID) }
        })
    }

    private func submit() {
        guard !isAdding, model.isConnected, downloadDirIsValid else { return }
        let value = magnet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard torrentFile != nil || !value.isEmpty else { return }
        let target = resolvedDownloadDir()
        let labels = model.labelsSupported ? selectedLabels : []
        // Transmission 4.0+ takes the labels in torrent-add; older daemons need a torrent-set.
        let inline = !labels.isEmpty && model.torrentAddAcceptsLabels
        isAdding = true
        Task {
            let result: TorrentAddResult?
            if let torrentFile {
                result = await model.addTorrentFile(torrentFile, paused: paused, downloadDir: target.dir,
                                                    labels: inline ? labels : nil)
            } else {
                result = await model.add(filename: value, paused: paused, downloadDir: target.dir,
                                         labels: inline ? labels : nil)
            }
            guard let result else { isAdding = false; return }
            target.record()
            // Duplicate responses never overwrite the existing torrent's labels.
            if !inline, !labels.isEmpty, let id = result.added?.id,
               !(await model.setLabels(labels, ids: .ids([.id(id)]))) {
                labelFailure = model.actionError ?? ""
                model.actionError = nil
                isAdding = false
                return
            }
            isAdding = false
            dismiss()
        }
    }
}
