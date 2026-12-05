import Foundation
import ApplicationServices

// Press an AX element by (role contains, text match). Read-only traversal + single AXPress.
// Usage: axpress <pid> <text> [role]
let args = CommandLine.arguments
guard args.count >= 3, let pid = pid_t(args[1]) else {
    FileHandle.standardError.write(Data("usage: axpress <pid> <text> [role]\n".utf8)); exit(2)
}
let needle = args[2]
let roleFilter = args.count >= 4 ? args[3] : ""
let app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 5.0)

func attr(_ el: AXUIElement, _ n: String) -> CFTypeRef? {
    var v: CFTypeRef?; return AXUIElementCopyAttributeValue(el, n as CFString, &v) == .success ? v : nil
}
func s(_ el: AXUIElement, _ n: String) -> String? { attr(el, n) as? String }

var target: AXUIElement?
func walk(_ el: AXUIElement, _ depth: Int) {
    if target != nil || depth > 20 { return }
    let role = s(el, kAXRoleAttribute) ?? ""
    let text = [s(el, kAXTitleAttribute), s(el, kAXDescriptionAttribute),
                (attr(el, kAXValueAttribute) as? String)].compactMap { $0 }.joined(separator: " ")
    if text.contains(needle) && (roleFilter.isEmpty || role.contains(roleFilter)) {
        target = el
        return
    }
    if let kids = attr(el, kAXChildrenAttribute) as? [AXUIElement] { for k in kids { walk(k, depth + 1) } }
}

// Ensure windows materialize. AXWindows is only populated while the app is active,
// so request frontmost first (same as a user clicking the Dock icon).
AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
for _ in 0..<20 {
    if let w = attr(app, kAXWindowsAttribute) as? [AXUIElement], !w.isEmpty { break }
    Thread.sleep(forTimeInterval: 0.25)
}
if let wins = attr(app, kAXWindowsAttribute) as? [AXUIElement] {
    for w in wins { walk(w, 0) }
} else {
    walk(app, 0)
}

guard let el = target else {
    print("NOTFOUND \(needle)")
    exit(1)
}

// Try, from the matched element outward: AXPress, then AXSelected=true (outline rows).
var cur: AXUIElement? = el
for level in 0..<7 {
    guard let c = cur else { break }
    var acts: CFArray?
    if AXUIElementCopyActionNames(c, &acts) == .success,
       let list = acts as? [String], list.contains(kAXPressAction) {
        let r = AXUIElementPerformAction(c, kAXPressAction as CFString)
        if r == .success {
            print("PRESS ok level=\(level) role=\(s(c, kAXRoleAttribute) ?? "?") text=\(needle)")
            exit(0)
        }
    }
    let sr = AXUIElementSetAttributeValue(c, kAXSelectedAttribute as CFString, kCFBooleanTrue)
    if sr == .success, level > 0 {
        print("SELECT ok level=\(level) role=\(s(c, kAXRoleAttribute) ?? "?") text=\(needle)")
        exit(0)
    }
    if let parent = attr(c, kAXParentAttribute) { cur = (parent as! AXUIElement) } else { cur = nil }
}
print("NOACTION \(needle)")
exit(3)
