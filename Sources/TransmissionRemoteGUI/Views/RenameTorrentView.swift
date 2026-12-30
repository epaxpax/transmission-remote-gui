import SwiftUI
import TransmissionKit

/// Sheet for `torrent-rename-path`: renames one path component of a single torrent — its
/// top-level name (the name shown in the list) or a file/folder inside it.
struct RenameTorrentView: View {
    let title: String
    let currentName: String?
    let onSubmit: (_ newName: String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @FocusState private var nameFocused: Bool

    init(title: String, currentName: String?, onSubmit: @escaping (_ newName: String) -> Void) {
        self.title = title
        self.currentName = currentName
        self.onSubmit = onSubmit
        _name = State(initialValue: currentName ?? "")
    }

    init(torrent: Torrent, onSubmit: @escaping (_ newName: String) -> Void) {
        self.init(title: loc("Torrent átnevezése"), currentName: torrent.name, onSubmit: onSubmit)
    }

    /// `current:` also rejects the unchanged name, so the button stays disabled until
    /// the user actually changes something.
    private var sanitized: String? { TorrentRowMenu.sanitizedName(name, current: currentName) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold())

            VStack(alignment: .leading, spacing: 6) {
                Text(loc("Új név")).font(.callout).foregroundStyle(.secondary)
                // Return is already bound to the default action below; a second
                // `.onSubmit` here would fire the rename twice.
                TextField("", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($nameFocused)
                    .accessibilityIdentifier("rename.name")
            }

            Text(loc("A daemon a letöltési mappában is átnevezi a fájlt/mappát. A név nem tartalmazhat „/” karaktert."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            HStack {
                Spacer()
                Button(loc("Mégse")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(loc("Átnevezés"), action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(sanitized == nil)
                    .accessibilityIdentifier("rename.submit")
            }
        }
        .padding(20)
        .frame(width: 480, height: 220)
        .onAppear { nameFocused = true }
    }

    private func submit() {
        guard let sanitized else { return }
        onSubmit(sanitized)
        dismiss()
    }
}
