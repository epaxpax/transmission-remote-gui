#!/usr/bin/env python3
"""Bulk download location replace (#95): right-click a multi-selection → Replace Location…,
the preview counts only the torrents whose directory changes, Cancel sends nothing, a literal
and a regex replace reach the daemon, and an invalid regex keeps Replace disabled.
Uses torrent-set-location without moving data, so it runs against both tr3 and tr4."""
import base64, os, sys, time
sys.path.insert(0, os.path.dirname(__file__))
import trgui_uitest as ui

APP = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ui.ROOT, "dist", "Transmission Remote GUI.app")
T = "table 1 of scroll area 1 of group 1 of splitter group 1 of group 2 of splitter group 1 of group 1 of window 1"
S = "sheet 1 of window 1"
KEY_REPLACE = [15, 14, 35, 37, 36]   # type-select "repl" (Replace Location…), Return
failed = []

def check(name, ok, detail=""):
    print(f"  {'✓' if ok else '✗'} {name}{'' if ok else '  → ' + str(detail)}", flush=True)
    if not ok:
        failed.append(name)

def add(name):
    p = os.path.join(ui.WORK, f"{name}.torrent")
    ui.make_torrent(p, name=name)
    ui.rpc("torrent-add", metainfo=base64.b64encode(open(p, "rb").read()).decode(), paused=True)

def dirs():
    return {t["name"]: t["downloadDir"].rstrip("/") for t in ui.torrents(("id", "name", "downloadDir"))}

def status():
    return ui.id_value("replace.status", S)

def open_sheet():
    ui.activate()
    # A real click + ⌘A: setting AXSelectedRows does not reach the table's selection model.
    x, y = ui.position(f"UI element 1 of row 1 of {T}")
    ui.left_click(x, y); time.sleep(0.3)
    ui.ax('keystroke "a" using command down'); time.sleep(0.5)
    ui.context_menu_pick(x, y, KEY_REPLACE)
    ui.wait_for(lambda: ui.id_exists("replace.find", S), what="replace sheet")

def type_field(ident, text):
    ui.id_type(ident, text, S)
    time.sleep(0.5)

ui.setup(APP)
try:
    ui.remove_all()
    for name in ("replace-a", "replace-b", "replace-c"):
        add(name)
    ids = {t["name"]: t["id"] for t in ui.torrents()}
    ui.rpc("torrent-set-location", ids=[ids["replace-a"], ids["replace-b"]], location="/downloads/old/movies", move=False)
    ui.rpc("torrent-set-location", ids=[ids["replace-c"]], location="/downloads/other", move=False)
    before = dirs()
    ui.defaults("appLanguage", "english")
    ui.launch(); ui.assert_isolated(); time.sleep(3)

    # 1. Differing directories: no prefill; the preview counts only matches; Cancel sends nothing.
    open_sheet()
    check("find is empty when directories differ", ui.id_value("replace.find", S) == "", ui.id_value("replace.find", S))
    check("Replace disabled without a search", not ui.id_enabled("replace.submit", S))
    type_field("replace.find", "/downloads/old")
    type_field("replace.with", "/downloads/new")
    check("preview counts the two matching torrents", status().startswith("2 "), status())
    ui.id_click("replace.cancel", S); time.sleep(1.5)
    check("Cancel sends nothing", dirs() == before, dirs())

    # 2. Literal replace, location only.
    open_sheet()
    type_field("replace.find", "/downloads/old")
    type_field("replace.with", "/downloads/new")
    ui.id_click("replace.move", S); time.sleep(0.3)
    ui.id_click("replace.submit", S)
    ui.wait_for(lambda: dirs()["replace-a"] == "/downloads/new/movies", what="literal replace applied")
    after = dirs()
    check("literal replace moves the matching torrents",
          after["replace-a"] == after["replace-b"] == "/downloads/new/movies", after)
    check("non-matching torrent keeps its directory", after["replace-c"] == "/downloads/other", after)

    # 3. Invalid regex keeps Replace disabled; a valid one with a capture group applies.
    open_sheet()
    ui.id_click("replace.regex", S); time.sleep(0.3)
    type_field("replace.find", "([")
    check("invalid regex is reported", status() == "Invalid regular expression", status())
    check("Replace disabled for an invalid regex", not ui.id_enabled("replace.submit", S))
    type_field("replace.find", "^/downloads/(new|other)")
    type_field("replace.with", "/downloads/r/$1")
    check("regex preview counts all three", status().startswith("3 "), status())
    ui.id_click("replace.move", S); time.sleep(0.3)
    ui.id_click("replace.submit", S)
    ui.wait_for(lambda: dirs()["replace-c"] == "/downloads/r/other", what="regex replace applied")
    after = dirs()
    check("regex replace uses the capture group",
          after == {"replace-a": "/downloads/r/new/movies", "replace-b": "/downloads/r/new/movies",
                    "replace-c": "/downloads/r/other"}, after)
finally:
    ui.remove_all(); ui.teardown()
print(f"\n{'all replace-location checks OK' if not failed else str(len(failed)) + ' failed'}")
sys.exit(1 if failed else 0)
