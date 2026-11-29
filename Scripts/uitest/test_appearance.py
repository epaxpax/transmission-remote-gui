#!/usr/bin/env python3
"""Appearance setting (Settings → General): Light / Dark reach the main window right away, going
back to System follows macOS again (the old `preferredColorScheme(nil)` kept the forced scheme),
the choice survives a relaunch, and an unknown stored value falls back to System. The main
window's effective scheme is read from the UI-test-only `main.appearance` AX probe."""
import os, sys, time
sys.path.insert(0, os.path.dirname(__file__))
import trgui_uitest as ui

APP = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ui.ROOT, "dist", "Transmission Remote GUI.app")
MAIN = 'window "uitest-tr3"'
TITLES = {"system": "System", "light": "Light", "dark": "Dark"}
failed = []

def check(name, ok, detail=""):
    print(f"  {'✓' if ok else '✗'} {name}{'' if ok else '  → ' + str(detail)}")
    if not ok:
        failed.append(name)

def os_scheme():
    r = ui.sh("defaults", "read", "-g", "AppleInterfaceStyle", check=False)
    return "dark" if r.returncode == 0 and r.stdout.strip().lower() == "dark" else "light"

def main_scheme():
    """The probe's text (AXValue), or its label (AXDescription) if the value is not exposed."""
    try:
        return ui.ax_id("main.appearance", '''set v to value of e
if v is missing value then set v to description of e
return v as text''', MAIN)
    except RuntimeError as e:
        return f"error: {e}"

def wait_scheme(expected, timeout=10):
    seen = []
    def matches():
        seen.append(main_scheme())
        return seen[-1] == expected
    try:
        ui.wait_for(matches, timeout=timeout, what=f"main window {expected}")
    except AssertionError:
        pass
    return seen[-1] if seen else None

def stored():
    r = ui.sh("defaults", "read", ui.BUNDLE_ID, "appearanceMode", check=False)
    return r.stdout.strip() if r.returncode == 0 else None

def open_settings():
    ui.activate()
    ui.ax('keystroke "," using command down')
    ui.wait_for(lambda: ui.id_exists("settings.appearance"), timeout=15, what="Settings → appearance picker")

def pick(mode):
    ui.ax_id("settings.appearance", f'''click e
delay 0.6
click menu item "{TITLES[mode]}" of menu 1 of e''')
    time.sleep(0.8)

def relaunch():
    ui.quit_app(); ui.launch(); ui.assert_isolated(); ui.activate()

system = os_scheme()
other = "light" if system == "dark" else "dark"
print(f"macOS is {system}")

ui.setup(APP)
ui.defaults("appLanguage", "english")
try:
    ui.launch(); ui.assert_isolated(); ui.activate()
    check("fresh install follows macOS", wait_scheme(system) == system, main_scheme())
    check("nothing stored before a choice", stored() is None, stored())

    open_settings()
    for mode in (other, system):   # end on the scheme opposite to macOS, so System has to undo it
        pick(mode)
        check(f"{TITLES[mode]} reaches the main window", wait_scheme(mode) == mode, main_scheme())
        check(f"{TITLES[mode]} is stored", stored() == mode, stored())
    pick(other)
    check(f"{TITLES[other]} again", wait_scheme(other) == other, main_scheme())
    pick("system")
    check("back to System follows macOS again", wait_scheme(system) == system, main_scheme())
    check("System is stored", stored() == "system", stored())

    pick(other)
    relaunch()
    check(f"{TITLES[other]} survives a relaunch", wait_scheme(other) == other, main_scheme())

    ui.quit_app(); ui.defaults("appearanceMode", "sepia"); ui.launch(); ui.assert_isolated(); ui.activate()
    check("unknown stored value → System", wait_scheme(system) == system, main_scheme())
finally:
    ui.teardown()
print(f"\n{'all appearance checks OK' if not failed else str(len(failed)) + ' failed'}")
sys.exit(1 if failed else 0)
