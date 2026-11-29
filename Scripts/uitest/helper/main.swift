// TRGUI UITest Helper — runs an AppleScript file on behalf of the UI test harness.
//
// Why an .app: macOS grants Accessibility per *responsible app*. Processes spawned by
// Claude Code / a terminal are attributed to `osascript` itself, which the System Settings
// picker cannot select. Launched with `open`, this app is the responsible process for the
// `osascript` it spawns, so ONE Accessibility toggle for this app covers every UI test.
//
// Usage: open -W -n -a "TRGUI UITest Helper" --args <script.applescript> <result.json>
//        open -g -n -a "TRGUI UITest Helper" --args --serve <dir>
//
// --serve keeps one instance running for the whole test run: launching the app through
// LaunchServices for every AppleScript call costs more than the call itself on a CI runner.
// The harness drops `req-*.json` into <dir> and waits for the matching `res-*.json`. Besides
// AppleScript it answers two native queries: the app's on-screen windows (CoreGraphics), and
// the child-index path to an element by AXIdentifier — walking the tree with System Events
// takes one Apple event per element, natively it is a few milliseconds.
import ApplicationServices
import CoreGraphics
import Foundation

let args = CommandLine.arguments
// First run: registers the app in System Settings → Accessibility (with the system prompt).
let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)

func runScript(_ path: String) -> [String: Any] {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = [path]
    let out = Pipe(), err = Pipe()
    p.standardOutput = out; p.standardError = err
    do { try p.run() } catch {
        return ["trusted": trusted, "status": 127, "stdout": "", "stderr": "\(error)"]
    }
    let stdout = out.fileHandleForReading.readDataToEndOfFile()
    let stderr = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return [
        "trusted": trusted,
        "status": Int(p.terminationStatus),
        "stdout": String(decoding: stdout, as: UTF8.self),
        "stderr": String(decoding: stderr, as: UTF8.self),
    ]
}

func writeAtomically(_ object: Any, to path: String) {
    guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
    let tmp = path + ".tmp"
    try? data.write(to: URL(fileURLWithPath: tmp))
    rename(tmp, path)
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func children(_ element: AXUIElement) -> [AXUIElement] {
    attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
}

// Same order and depth limit as the AppleScript `findId` it replaces: pre-order, a child is
// matched before its own subtree is searched.
func findPath(_ element: AXUIElement, _ identifier: String, _ depth: Int) -> [Int]? {
    for (index, child) in children(element).enumerated() {
        if attribute(child, "AXIdentifier") as? String == identifier { return [index + 1] }
        if depth < 30, let rest = findPath(child, identifier, depth + 1) { return [index + 1] + rest }
    }
    return nil
}

func resolveScope(_ pid: pid_t, _ scope: [[Any]]) -> AXUIElement? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 10)
    var current: AXUIElement? = nil
    for step in scope {
        guard let role = step.first as? String, let n = step.last as? Int, n >= 1 else { return nil }
        let candidates: [AXUIElement]
        if let parent = current {
            candidates = children(parent).filter { attribute($0, kAXRoleAttribute) as? String == role }
        } else {
            candidates = (attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? [])
                .filter { attribute($0, kAXRoleAttribute) as? String == role }
        }
        guard candidates.count >= n else { return nil }
        current = candidates[n - 1]
    }
    return current
}

func windowList(_ pid: Int) -> [[String: Any]] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    var out: [[String: Any]] = []
    for w in list where (w[kCGWindowOwnerPID as String] as? Int) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
        out.append(["id": w[kCGWindowNumber as String]!, "name": w[kCGWindowName as String] ?? "", "bounds": w[kCGWindowBounds as String]!])
    }
    return out
}

func handle(_ request: [String: Any]) -> [String: Any] {
    switch request["op"] as? String {
    case "osa":
        return runScript(request["script"] as? String ?? "")
    case "windows":
        return ["trusted": trusted, "windows": windowList(request["pid"] as? Int ?? -1)]
    case "find":
        guard let pid = request["pid"] as? Int, let identifier = request["ident"] as? String,
              let scope = request["scope"] as? [[Any]], let root = resolveScope(pid_t(pid), scope) else {
            return ["trusted": trusted, "path": NSNull(), "scope": false]
        }
        let path = findPath(root, identifier, 1)
        return ["trusted": trusted, "path": path.map { $0 as Any } ?? NSNull(), "scope": true]
    default:
        return ["trusted": trusted, "status": 2, "stdout": "", "stderr": "unknown request"]
    }
}

func serve(_ dir: String) -> Never {
    let fm = FileManager.default
    try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    writeAtomically(["pid": Int(getpid()), "trusted": trusted], to: dir + "/ready.json")
    let queue = DispatchQueue(label: "requests", attributes: .concurrent)
    var lastRequest = Date()
    while true {
        let names = ((try? fm.contentsOfDirectory(atPath: dir)) ?? [])
            .filter { $0.hasPrefix("req-") && $0.hasSuffix(".json") }.sorted()
        for name in names {
            let taken = dir + "/" + name + ".work"
            guard rename(dir + "/" + name, taken) == 0 else { continue }
            lastRequest = Date()
            let response = dir + "/res-" + name.dropFirst(4)
            queue.async {
                let data = fm.contents(atPath: taken) ?? Data()
                let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                var result = handle(request)
                result["trusted"] = AXIsProcessTrusted()
                writeAtomically(result, to: response)
                try? fm.removeItem(atPath: taken)
            }
        }
        if Date().timeIntervalSince(lastRequest) > 900 { break }
        usleep(5_000)
    }
    try? fm.removeItem(atPath: dir + "/ready.json")
    exit(0)
}

if args.count >= 3 && args[1] == "--serve" { serve(args[2]) }
guard args.count >= 3 else { exit(trusted ? 0 : 2) }
try JSONSerialization.data(withJSONObject: runScript(args[1])).write(to: URL(fileURLWithPath: args[2]))
