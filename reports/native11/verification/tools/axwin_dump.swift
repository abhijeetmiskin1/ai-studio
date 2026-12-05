import Foundation
import ApplicationServices

// Read-only AX dump including windows. Usage: axwin_dump <pid> [maxDepth]
let args = CommandLine.arguments
guard args.count >= 2, let pid = pid_t(args[1]) else {
    FileHandle.standardError.write(Data("usage: axwin_dump <pid> [maxDepth]\n".utf8)); exit(2)
}
let maxDepth = args.count >= 3 ? (Int(args[2]) ?? 6) : 6
let app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 5.0)

func attr(_ el: AXUIElement, _ n: String) -> CFTypeRef? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, n as CFString, &v) == .success ? v : nil
}
func s(_ el: AXUIElement, _ n: String) -> String? { attr(el, n) as? String }

var seen = 0
func walk(_ el: AXUIElement, depth: Int) {
    guard depth <= maxDepth, seen < 4000 else { return }
    seen += 1
    let role = s(el, kAXRoleAttribute) ?? "?"
    let title = s(el, kAXTitleAttribute) ?? ""
    let desc = s(el, kAXDescriptionAttribute) ?? ""
    let value = (attr(el, kAXValueAttribute) as? String) ?? ""
    let ident = s(el, kAXIdentifierAttribute) ?? ""
    let indent = String(repeating: "  ", count: depth)
    var line = "\(indent)\(role)"
    if !ident.isEmpty { line += " id=\(ident)" }
    if !title.isEmpty { line += " title=\"\(title)\"" }
    if !desc.isEmpty { line += " desc=\"\(desc)\"" }
    if !value.isEmpty { line += " value=\"\(value.prefix(220))\"" }
    print(line)
    if let kids = attr(el, kAXChildrenAttribute) as? [AXUIElement] {
        for k in kids { walk(k, depth: depth + 1) }
    }
}

if let wins = attr(app, kAXWindowsAttribute) as? [AXUIElement] {
    print("WINDOWS \(wins.count)")
    for (i, w) in wins.enumerated() {
        print("== window[\(i)] title=\(s(w, kAXTitleAttribute) ?? "") sub=\(s(w, kAXSubroleAttribute) ?? "")")
        walk(w, depth: 1)
    }
} else {
    print("NO WINDOWS")
}
print("NODES \(seen)")
