import SwiftUI
import TransmissionKit

/// Search and replace in the download directory of several torrents, with a live preview.
/// Each distinct new directory becomes one `torrent-set-location` call.
struct ReplaceLocationView: View {
    let torrents: [Torrent]
    let onSubmit: (_ groups: [LocationReplace.Group], _ move: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var find: String
    @State private var replace = ""
    @State private var useRegex = false
    @State private var moveData = true
    @FocusState private var findFocused: Bool

    init(torrents: [Torrent], onSubmit: @escaping (_ groups: [LocationReplace.Group], _ move: Bool) -> Void) {
        self.torrents = torrents
        self.onSubmit = onSubmit
        let dirs = Set(torrents.compactMap(\.downloadDir))
        _find = State(initialValue: dirs.count == 1 ? (dirs.first ?? "") : "")
    }

    private var plan: Result<[LocationReplace.Change], LocationReplace.PlanError> {
        LocationReplace.plan(torrents: torrents, find: find, replace: replace, regex: useRegex)
    }

    private var changes: [LocationReplace.Change] {
        if case .success(let changes) = plan { return changes }
        return []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(loc("Útvonal cseréje")).font(.title2.bold())
            Text("\(torrents.count) " + loc("kijelölt torrent"))
                .font(.callout)
                .foregroundStyle(.secondary)

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text(loc("Keresés")).gridColumnAlignment(.trailing)
                    TextField("/Volumes/…", text: $find)
                        .textFieldStyle(.roundedBorder)
                        .focused($findFocused)
                        .accessibilityIdentifier("replace.find")
                }
                GridRow {
                    Text(loc("Csere erre"))
                    TextField("/mnt/…", text: $replace)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("replace.with")
                }
            }

            HStack(spacing: 18) {
                Toggle(loc("Reguláris kifejezés"), isOn: $useRegex)
                    .accessibilityIdentifier("replace.regex")
                Toggle(loc("Fájlok átmozgatása"), isOn: $moveData)
                    .accessibilityIdentifier("replace.move")
            }
            Text(moveData
                 ? loc("A daemon átmozgatja a fájlokat az új helyre.")
                 : loc("Csak a nyilvántartott hely változik — a fájloknak már ott kell lenniük."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text(loc("Előnézet")).font(.headline)
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 6))

            HStack {
                Text(status)
                    .font(.callout)
                    .foregroundStyle(statusIsError ? .red : .secondary)
                    .accessibilityIdentifier("replace.status")
                Spacer()
                Button(loc("Mégse")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("replace.cancel")
                Button(loc("Csere")) { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(changes.isEmpty)
                    .accessibilityIdentifier("replace.submit")
            }
        }
        .padding(20)
        .frame(width: 640, height: 520)
        .onAppear { findFocused = true }
    }

    @ViewBuilder
    private var preview: some View {
        if changes.isEmpty {
            Text(loc("Nincs változó útvonal"))
                .foregroundStyle(.secondary)
        } else {
            List(changes, id: \.torrentID) { change in
                VStack(alignment: .leading, spacing: 2) {
                    Text(change.name).lineLimit(1)
                    Text(change.oldLocation).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Text("→ " + change.newLocation).font(.caption)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            .accessibilityIdentifier("replace.preview")
        }
    }

    private var statusIsError: Bool {
        if case .failure(let error) = plan, error != .emptySearch { return true }
        return false
    }

    private var status: String {
        switch plan {
        case .success(let changes):
            return "\(changes.count) " + loc("torrent útvonala változik")
        case .failure(.emptySearch):
            return loc("Add meg a keresett szöveget")
        case .failure(.invalidPattern):
            return loc("Hibás reguláris kifejezés")
        case .failure(.invalidResult(let name, let location)):
            return loc("Nem abszolút útvonal lenne") + ": \(name) → \(location)"
        }
    }

    private func submit() {
        guard !changes.isEmpty else { return }
        onSubmit(LocationReplace.groups(changes), moveData)
        dismiss()
    }
}
