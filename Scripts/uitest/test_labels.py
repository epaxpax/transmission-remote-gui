#!/usr/bin/env python3
"""Label pickers (#66): choose labels while adding a torrent, and edit them from the list's
Labels column and the detail pane. A label created in the Add dialog can be unticked again,
a comma is refused everywhere, and an edit keeps the existing order (new labels go last).
Transmission 3.00 gets the labels with a follow-up torrent-set, 4.x inside torrent-add —
the result on the daemon must be the same, so this runs against both tr3 and tr4."""
import base64, os, sys, time
sys.path.insert(0, os.path.dirname(__file__))
import trgui_uitest as ui

APP = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ui.ROOT, "dist", "Transmission Remote GUI.app")
T = "table 1 of scroll area 1 of group 1 of splitter group 1 of group 2 of splitter group 1 of group 1 of window 1"
DETAIL = "group 2 of splitter group 1 of group 2 of splitter group 1 of group 1 of window 1"
SHEET = "sheet 1 of window 1"
KEYCODES = {"a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
            "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35,
            "l": 37, "j": 38, "k": 40, "n": 45, "m": 46}
RETURN = 36
failed = []

def check(name, ok, detail=""):
    print(f"  {'✓' if ok else '✗'} {name}{'' if ok else '  → ' + str(detail)}")
    if not ok:
        failed.append(name)
        try:
            diag = os.path.join(os.environ["RUNNER_TEMP"], "diag") if "RUNNER_TEMP" in os.environ else ui.WORK
            os.makedirs(diag, exist_ok=True)
            ui.sh("screencapture", "-x", os.path.join(diag, f"labels-fail-{len(failed)}.png"), check=False)
        except Exception:
            pass

def labels_of(name):
    rows = [t for t in ui.torrents(("id", "name", "labels")) if t["name"] == name]
    return rows[0].get("labels") if rows else None

def wait_labels(name, expected, what):
    try:
        ui.wait_for(lambda: labels_of(name) == expected, what=what)
    except Exception:
        pass
    got = labels_of(name)
    check(what, got == expected, got)

def keys(text, enter=True):
    """Posts key presses as CGEvents: a tracking NSMenu cannot be read through AX, but it
    still takes type-select keys."""
    codes = [KEYCODES[c] for c in text] + ([RETURN] if enter else [])
    ui.jxa('''ObjC.import("CoreGraphics"); ObjC.import("Foundation");
function nap(s) { $.NSThread.sleepForTimeInterval(s); }
function key(k) { $.CGEventPost(0, $.CGEventCreateKeyboardEvent($(), k, true)); nap(0.03);
  $.CGEventPost(0, $.CGEventCreateKeyboardEvent($(), k, false)); nap(0.08); }
[%s].forEach(key);
"ok"''' % ", ".join(str(c) for c in codes))

def centre(ident, scope):
    out = ui.ax_id(ident, "return {position, size} of e", scope)
    x, y, w, h = (float(v) for v in out.split(", "))
    return x + w / 2, y + h / 2

def menu_pick(ident, scope, text):
    """Opens the menu behind `ident` with a real click and type-selects `text`."""
    ui.activate()
    x, y = centre(ident, scope)
    wx, wy, ww, wh = (float(v) for v in ui.ax("get {position, size} of window 1").split(", "))
    assert wx <= x <= wx + ww and wy <= y <= wy + wh, f"{ident} at {x},{y} is outside the window"
    ui.left_click(x, y)
    time.sleep(0.8)
    keys(text)
    time.sleep(0.8)

def sheet_open():
    return ui.ax(f"exists {SHEET}") == "true"

ui.setup(APP)
ui.defaults("appLanguage", "english")
# Step 3 needs the details pane; don't inherit its state from whichever suite ran before.
ui.defaults("showInspector", True)
try:
    ui.remove_all()
    seed = os.path.join(ui.WORK, "labels-seed.torrent")
    ui.make_torrent(seed, name="labels-seed")
    ui.rpc("torrent-add", metainfo=base64.b64encode(open(seed, "rb").read()).decode(), paused=True)
    seed_id = [t["id"] for t in ui.torrents() if t["name"] == "labels-seed"][0]
    ui.rpc("torrent-set", ids=[seed_id], labels=["zeta", "alpha"])

    ui.launch(); ui.assert_isolated(); time.sleep(3)
    ui.activate()
    ui.wait_for(lambda: ui.ax("count windows") != "0", what="the window in AX")
    # Pin the window to the left edge: the Labels column is the rightmost one, and a real
    # click has to land on screen.
    ui.ax("set position of window 1 to {0, 40}")
    ui.ax("set size of window 1 to {1650, 800}"); time.sleep(1)
    ui.wait_for(lambda: ui.ax('get enabled of (first button of toolbar 1 of window 1 whose description is "Add")') == "true",
                what="connection (Add enabled)")
    print(f"Label pickers ({ui.DAEMON})")

    # 1. Add dialog: create two labels, untick one of them again, tick an existing one.
    _, magnet = ui.make_magnet("labels-added")
    ui.click_toolbar("Add")
    ui.wait_for(sheet_open, what="Add sheet")
    time.sleep(0.5)
    ui.id_type("add.magnet", magnet, SHEET)
    ui.id_type("add.label.new", "bad,comma", SHEET)
    time.sleep(0.5)
    check("Add dialog: a comma shows an error", ui.id_exists("add.label.error", SHEET))
    check("Add dialog: Create is disabled for a comma", not ui.id_enabled("add.label.create", SHEET))
    ui.id_type("add.label.new", "fresh", SHEET)
    ui.id_click("add.label.create", SHEET); time.sleep(0.4)
    ui.id_type("add.label.new", "later", SHEET)
    ui.id_click("add.label.create", SHEET); time.sleep(0.4)
    menu_pick("add.labels", SHEET, "later")
    menu_pick("add.labels", SHEET, "zeta")
    ui.id_click("add.submit", SHEET)
    try:
        ui.wait_for(lambda: not sheet_open(), what="Add sheet to close")
    except Exception:
        pass
    check("Add dialog closes after the add", not sheet_open())
    wait_labels("labels-added", ["fresh", "zeta"], "added torrent has the created + picked labels")

    added = [t["id"] for t in ui.torrents() if t["name"] == "labels-added"]
    if added:
        ui.rpc("torrent-remove", ids=added)
    ui.wait_for(lambda: ui.ax(f"count rows of {T}") == "1", what="one row left")

    # 2. List: show the Labels column, then untick one label and create a new one.
    ui.activate()
    x, y = ui.position(f"button 2 of group 1 of {T}")
    ui.context_menu_pick(x, y, [KEYCODES["l"], KEYCODES["a"], KEYCODES["b"], RETURN])
    time.sleep(1.5)
    ui.wait_for(lambda: ui.id_exists("list.labels.picker", T), what="Labels column picker")
    menu_pick("list.labels.picker", T, "alpha")
    wait_labels("labels-seed", ["zeta"], "list: unticking a label keeps the others")
    menu_pick("list.labels.picker", T, "ne")
    ui.wait_for(lambda: ui.id_exists("list.label.new"), what="New label alert")
    ui.id_type("list.label.new", "x,y")
    keys("", enter=True); time.sleep(0.8)
    check("list: a comma keeps the New label alert open", ui.id_exists("list.label.new"))
    ui.id_type("list.label.new", "beta")
    keys("", enter=True)
    wait_labels("labels-seed", ["zeta", "beta"], "list: a new label is appended, order kept")

    # 3. Detail pane: add with the field, refuse a comma, remove one label.
    ui.activate()
    x, y = ui.position(f"UI element 1 of row 1 of {T}")
    ui.left_click(x, y); time.sleep(1)
    ui.wait_for(lambda: ui.id_exists("detail.label.new", DETAIL), what="detail label editor")
    check("detail: label picker is shown", ui.id_exists("detail.labels.picker", DETAIL))
    ui.id_type("detail.label.new", "a,b", DETAIL); time.sleep(0.5)
    check("detail: a comma shows an error", ui.id_exists("detail.label.error", DETAIL))
    check("detail: Add is disabled for a comma", not ui.id_enabled("detail.label.add", DETAIL))
    ui.id_type("detail.label.new", "gamma", DETAIL)
    ui.id_click("detail.label.add", DETAIL)
    wait_labels("labels-seed", ["zeta", "beta", "gamma"], "detail: added label goes last")
    ui.id_click("detail.label.remove", DETAIL)
    wait_labels("labels-seed", ["beta", "gamma"], "detail: removing the first label keeps the rest")

    ui.screenshot(os.path.join(ui.WORK, "labels-final.png"))
except Exception as e:
    check("no step errors", False, f"{type(e).__name__}: {e}")
finally:
    ui.remove_all(); ui.teardown()
print(f"\n{'all label checks OK' if not failed else str(len(failed)) + ' failed'}")
sys.exit(1 if failed else 0)
