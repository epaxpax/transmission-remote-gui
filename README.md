# Transmission Remote GUI

![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
[![Latest release](https://img.shields.io/github/v/release/epaxpax/transmission-remote-gui)](https://github.com/epaxpax/transmission-remote-gui/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![CI](https://github.com/epaxpax/transmission-remote-gui/actions/workflows/ci.yml/badge.svg)](https://github.com/epaxpax/transmission-remote-gui/actions/workflows/ci.yml)

Native **SwiftUI macOS** remote GUI for the [Transmission](https://transmissionbt.com/)
BitTorrent daemon, over the RPC protocol. A modern, from-scratch macOS reimagining of the
classic [transgui](https://github.com/transmission-remote-gui/transgui) (Lazarus/Free Pascal).

> **Clean-room reimplementation:** only the features were used as reference, no code from
> other projects. The entire source was written independently in Swift.

*Languages: English | [Magyar](README.hu.md) | [简体中文](README.zh-CN.md)*

![Transmission Remote GUI on macOS](docs/screenshot.png)

## Features

- Torrent list with columns (name, status, progress, size, ↓/↑ rate, ETA, ratio, peers, added, **last activity**) and fast native sorting
- **Customizable columns**: right-click the list header to show/hide columns — extra ones: completed on, remaining, downloaded, uploaded, download folder, **seeds / leechers** (connected, and the swarm size the trackers report — e.g. `3 (120)`), tracker, labels (click to tick / untick or create labels right in the list); order, widths and visibility are remembered, *Default Columns* resets them
- Sidebar filters with counts (All / Downloading / Done / Active / Inactive / Stopped / Error), plus **tracker**, **download folder** and **label (category)** filters with counts (the label section also has an **Unlabeled** row for torrents without any label) — they combine with each other and the status filter; each section's **All …** row (or clicking the selected row again) clears just that filter. The list scrolls above a separate status footer, so long tracker lists cannot overlap the connection status or speed graph.
- Search within the list
- **Download queue reordering**: right-click selected torrents → *Move to Top / Move Up / Move Down / Move to Bottom*. The optional **Queue Position** column (hidden by default) shows 1-based positions and sorts numerically; sorting the table alone never changes the daemon's queue.
- Add torrents via **magnet link / URL**, **`.torrent` file**, or **drag & drop** onto the window
- **Choose the download folder** in the Add dialog — a daemon-side path for that torrent only (defaults to the daemon's download folder, which stays unchanged), with per-server **favorite** and **recently used** folders
- **Pick labels when adding** a torrent: tick existing ones or create new ones (Transmission 3.00+; 4.x gets them in the add request itself)
- **Open With / double-click** a `.torrent` in Finder, click a **magnet link**, or drop a torrent onto the window — asks where to save before adding to the current server (queued until connected if the app was closed). The Add dialog offers the remote folders from your server's path mappings, and Cancel submits nothing. Choosing a `.torrent` file in the dialog also waits for Add.
- Start / stop / remove (optionally along with data), **verify**, and **reannounce** — from the toolbar or the row's **right-click context menu**
- **Right-click context menu** on torrent rows, which also offers **move** (`torrent-set-location`, with an optional "move the files" switch), **rename** (`torrent-rename-path`), and copy name / hash. A click inside a multi-selection acts on the whole selection, like Finder.
- **Replace Location…** (right-click, #95): search and replace part of the download path of every selected torrent — literal or **regular expression** (`$1` capture groups), with a **live preview** of old → new paths, and the choice of moving the files or only updating the registered location. Torrents ending up in the same folder share one `torrent-set-location` call
- **Batch-edit properties** of the selected torrents (right-click → *Properties…*): download / upload limit, honour global speed limits, bandwidth priority, peer limit and labels. Fields where the torrents differ show as *Mixed*; nothing changes unless you edit it. Labels can be **added / removed** (every other label stays) or **replaced** as a whole list (labels need Transmission 3.00+)
- **Labels from the right-click menu**: *Labels* submenu with every known label ticked when all selected torrents have it (a dash when only some do) — click to add / remove it on the whole selection, plus *Remove All Labels* and *New label…*
- **Details panel** (toggled with ⌘I or by double-clicking a torrent) with tabs: **General / Files / Peers / Trackers**
  - Steps aside while no torrent is selected, so the list gets the full width, and comes back on the next selection with the same tab and your dragged width; ⌘I with nothing selected still opens it
  - Peers with **country flags** (bundled, offline country data — see [Peers](#peers)); every Peers / Trackers column is **sortable**, addresses in numeric order
  - Add or remove a tracker for a single torrent using the + / − buttons below the Trackers table; removal asks for confirmation. Existing URLs and tracker tiers are preserved, with support for Transmission 3.00 and 4.x.
  - **Files as a folder tree**: expand/collapse folders with aggregated size and progress; a folder's checkbox (mixed when partly selected) and priority apply to every file inside in one call; **Show in Finder** for a single file or folder when a path mapping applies
  - **Per-torrent speed limit**; **labels/categories** editing: a checkmark menu of known labels, plus add / remove — existing labels keep their order, and a label with a comma is refused (Transmission does not allow it)
- **Torrent rules** — per-tracker, per-label or per-name rules that set seed ratio, idle limit, speed limits and labels, or stop the torrent. First match wins, each torrent is classified once (manual changes are never overwritten), and every change is shown in a **dry run** first. Ratio/idle limits are enforced by the daemon, so they keep working while the app is closed. [Screenshots ↓](#torrent-rules)
- **RSS auto-downloader** — watched feeds + title-match rules (substring or `/regex/`) → automatic torrent add, with dedup
- **Watch folder** — In Settings → Servers → Edit → Watch Folder, choose one local folder per server. While the app is running, it submits unprocessed `.torrent` files in that folder to that server using its default download directory and renames files to `.torrent.added` once the server confirms receipt. Files the daemon rejects as corrupt are renamed to `.torrent.invalid`. Files larger than 10 MB are skipped, and the Watch Folder tab shows filesystem problems.
- **HTTP or HTTPS** per server — plain HTTP works with any hostname, not just LAN addresses; the server editor warns when a password would cross the internet unencrypted
- **mTLS client-certificate** authentication (optional `.p12` per server) for a reverse proxy that requires it
- **JSON-RPC 2.0** with Transmission 4.1+ — detected automatically, with the classic protocol for older daemons; Settings → Servers → Edit → RPC protocol can pin either one
- **Speed graph** — a live mini-chart in the sidebar, a detailed **Statistics panel**, and a Stats-style **menu-bar popover**
- **Sequential ("streaming") download** (Transmission 4.1+) — pieces download in order so media can be watched while still downloading; no official GUI/Web UI exposes this yet
- **Multiple servers**, managed in Settings; passwords stored in the **Keychain**; **auto-connect** to the last used server on launch
- **Show in Finder** via per-server remote-to-local [path mappings](docs/path-mappings.md) for mounted shares (the menu item appears once a server has a mapping)
- **Window and menus**: the Details panel sits **right or bottom**, with a small grabber marking its divider (the arrow next to the Details toolbar button, or *View → Details Position*); sidebar sections collapse and stay collapsed; *Server → Connect / Disconnect* (⌘K / ⇧⌘K) stops polling without quitting; *Window → Main Window* (⌘1) reopens a closed window; the Move dialog has the same favorite / recent folders as the Add dialog, and with path mappings both can **pick a folder on the mounted share** and translate it to the server path; Show in Finder with several torrents opens each containing folder
- **Files tab** in compact columns (name, size, done, priority); select several files or folders and right-click to download / skip them or set their priority in one go, or **rename a single file or folder** inside the torrent (`torrent-rename-path`, seeding keeps going). **Menu bar item** is one click target (icon and speeds) and can be hidden in Settings → General (the Dock icon then stays). **Port test** next to the peer port (Settings → Peers). Settings tabs follow a disconnect / reconnect right away
- Full **session settings** (speed, peers, network, queues, download, seeding) — written immediately via `session-set`
- **Turtle mode** (alternative speed limits) with one click, plus a **bandwidth scheduler** (turbo on/off by time of day and day of week)
- **Notification** when a torrent finishes downloading
- **Menu bar (tray) icon** with ↓/↑ speeds and a live graph; the **Dock icon can be hidden** (app lives in the menu bar only)
- UI zoom (⌘+ / ⌘− / ⌘0), vertically centered torrent-list text at every zoom level, automatic refresh with configurable interval
- **Multilingual UI**: English, Hungarian, Simplified Chinese and French, switchable at runtime (Settings → General); separate, reusable [language packs](docs/localization.md)
- **Light, Dark or System appearance** (Settings → General): applies at once to every window, sheet and dialog; System follows macOS, including its automatic light/dark switch
- **Update check**: once a day (and from the app menu: *Check for Updates…*) — a new release shows as a small link in the sidebar (no pop-ups), with the `brew upgrade` command for Homebrew installs; *Skip This Version* is remembered
- **Opt-in, anonymous usage statistics** — off unless you switch it on in Settings → General; see [Privacy](https://github.com/epaxpax/transmission-remote-gui#privacy)

To monitor a folder on the server while the Mac app is closed, configure Transmission’s built-in `watch-dir` and `watch-dir-enabled` on the daemon. Those settings are not exposed over RPC.

## Torrent rules

<p>
  <img src="docs/rules.png" width="49%" alt="Rules window: ordered list of rules with the engine switch, reorder buttons and Run now">
  <img src="docs/rule-editor.png" width="49%" alt="Rule editor: condition (tracker host / label / name pattern) and actions (seed ratio, idle limit, speed limits, label, stop)">
</p>
<p><img src="docs/rules-dry-run.png" width="60%" alt="Dry run: every torrent the rules would change, with the old and new value, before anything is applied"></p>

## Peers

<p><img src="docs/peers.png" width="408" alt="Peers tab: a country flag for every peer, numeric address order, sortable client / done / speed columns"></p>

The country of a peer is looked up **inside the app**, in a table built from [IP Geolocation by DB-IP](https://db-ip.com) (*IP to Country Lite*, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)) and refreshed with every release. No peer address is sent anywhere. Private and unknown addresses get no flag; hover a flag for the country name.

## Privacy

The app talks to your Transmission daemon(s) and, only with your consent or setting, to two services:

- **Peer country flags** need no service: the lookup runs on a table shipped with the app.
- **Update check** (on by default, Settings → General): once a day it asks `api.github.com` for the latest release number. Nothing about you or your torrents is sent, and nothing pops up: a newer release is only a small link in the sidebar.
- **Anonymous usage statistics** (off by default and never asked for in a pop-up; switch it on in Settings → General): at most one request a day to [GoatCounter](https://www.goatcounter.com/) containing only the **app version, the macOS major version and the daemon's major.minor version**, e.g. `/app/0.1.9/macos-15/tr-4.1`. No identifier, no cookie, no language, no server address, no torrent data. Like any web request it comes from your IP address; GoatCounter derives at most the country from it and does not store the IP. Switch it off again any time.

## Architecture

| Layer | Contents |
|-------|----------|
| `TransmissionKit` | UI-independent core: `RPCClient` (409 handshake, basic auth, classic and JSON-RPC 2.0 protocols), Codable models, typed RPC wrappers, formatters. Testable without a daemon. |
| `TransmissionLocalization` | UI-independent language packs, locale selection, fallback and runtime language preference. |
| `TransmissionRemoteGUI` | SwiftUI app: `AppModel` (`@Observable`), `NavigationSplitView` + inspector, tray, settings. |
| `KitTests` | Standalone test runner (the CLT toolchain has no XCTest). |
| `LocalizationTests` | Standalone tests for translation coverage, language selection, persistence and status formatting. |

The client speaks both Transmission RPC protocols. It starts with the **classic** one
(`{"method":"torrent-get","arguments":{…},"tag":N}`, camelCase/kebab-case fields), which every
daemon from 3.x on understands, and switches to **JSON-RPC 2.0**
(`{"jsonrpc":"2.0","method":"torrent_get","params":{…},"id":N}`, snake_case fields) as soon as
the daemon reports RPC version 6.0.0 or later (Transmission 4.1+), from the 409 handshake's
`X-Transmission-Rpc-Version` header or from `session-get`. The protocol can also be fixed per
server.

## Requirements

- macOS 14+, Apple Silicon or Intel (the release is a universal binary)
- Swift 6 toolchain (full Xcode **not** required — Command Line Tools are enough)

## Build / run / test

```sh
swift build                            # compile
swift run TransmissionRemoteGUI        # run the app (for development)
swift run KitTests                     # unit tests (RPC envelope, 409 handshake, model decoding, URL normalization, rule engine)
swift run LocalizationTests            # language packs, fallback, Chinese/French coverage, preferences and statuses
```

### Installable `.app` bundle

A double-clickable application can be produced even without full Xcode:

```sh
./Scripts/build-app.sh          # → "dist/Transmission Remote GUI.app" (release build, icon, ad-hoc signing)
./Scripts/build-app.sh --dmg    # + portable .dmg
```

The build downloads DB-IP's monthly country file once a month (cached in `.build/geoip/`) and turns it into the flag table with `Scripts/geoip.py`; offline, pass a ready table: `GEOIP_TABLE=<file> ./Scripts/build-app.sh`.

Then drag **Transmission Remote GUI.app** into `/Applications`. Due to ad-hoc signing the
bundle runs on your own machine; distributing to other Macs requires an Apple Developer ID
and notarization.

### Homebrew

```sh
brew install --cask epaxpax/tap/transmission-remote-gui-macos
```

Installs the app into `/Applications`. Ad-hoc signed (not notarized) — the cask strips the
download quarantine so it launches without a Gatekeeper prompt. The `-macos` suffix avoids a
name clash with the (deprecated) `transmission-remote-gui` cask in Homebrew core.

### UI tests (no Xcode needed)

`Scripts/uitest/` drives an **isolated copy** of the built app (separate bundle id and home —
your own servers and settings are never touched) against a throw-away Transmission daemon in
Docker, via Accessibility, real mouse input and screenshots:

```sh
./Scripts/build-app.sh
./Scripts/uitest/helper/build-helper.sh        # once; then allow "TRGUI UITest Helper" in
                                               # System Settings → Privacy & Security → Accessibility
python3 Scripts/uitest/test_open_with.py       # Open With / magnet links
python3 Scripts/uitest/test_context_menu.py    # row context menu on every column
python3 Scripts/uitest/test_properties.py      # batch property editor: mixed values, only edited fields sent
python3 Scripts/uitest/test_replace_location.py # bulk location replace: preview, literal + regex, Cancel (tr3 + tr4)
python3 Scripts/uitest/test_columns.py         # header menu: show/hide columns, persistence, reset
python3 Scripts/uitest/test_queue.py           # queue moves, multi-selection, filtered/sorted lists (tr3 + tr4)
python3 Scripts/uitest/test_trackers.py        # tracker add/remove, tiers and sidebar cache (tr3 + tr4)
python3 Scripts/uitest/test_detail_tabs.py     # detail tab selection while switching torrents and loading metadata
python3 Scripts/uitest/test_filters.py         # sidebar tracker / folder filters, "All" rows
python3 Scripts/uitest/test_peers.py           # Peers tab: flags, sorting (made-up peers via a local proxy)
python3 Scripts/uitest/test_path_mappings.py   # Show in Finder via path mappings (local mock server)
python3 Scripts/uitest/test_file_tree.py       # Files tab tree: expand, folder select/priority, rename (local mock server)
python3 Scripts/uitest/test_updates.py         # update check + opt-in usage ping (local server)
python3 Scripts/uitest/test_add_download_dir.py # Add dialog: per-torrent download folder, favorites, history
python3 Scripts/uitest/test_labels.py          # label pickers: Add dialog, list column, detail pane
python3 Scripts/uitest/test_appearance.py     # Light / Dark / System reach the main window, persistence
bash Scripts/test-add-confirmation.sh          # Offline model regression: opens wait, Cancel never submits, server switches clear queued opens
python3 Scripts/uitest/test_rules.py "dist/Transmission Remote GUI.app"
UITEST_DAEMON=tr4 python3 Scripts/uitest/test_rules.py …   # against Transmission 4.x instead of 3.00
```

The same suites run on GitHub Actions for every pull request (`UI tests` workflow), on an
Apple-silicon macOS runner against native Transmission 3.00 and 4.x daemons — no Docker or
manual Accessibility toggle needed there (`Scripts/uitest/ci-*.sh` set the runner up).

### Testing against a real daemon

```sh
brew install transmission-cli
transmission-daemon --foreground --port 9091
# then in the app: Settings (⌘,) → Servers → +  →  127.0.0.1 : 9091
```

## Contributors

Thanks to everyone who sent code:

- [@chenz93](https://github.com/chenz93) — per-server watch folders
- [@metalnodeug](https://github.com/metalnodeug) — French localization, HTTP servers, label pickers, light/dark appearance, compact details panel

## License

[MIT](LICENSE) © 2026 Viktor Falcsik

The bundled peer-country table is derived from [IP Geolocation by DB-IP](https://db-ip.com), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
