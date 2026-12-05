import Foundation
import ApplicationServices
import AppKit

// Read the AX tree of a running app (read-only). Usage: axdump <pid> [maxDepth]
let args = CommandLine.arguments
guard args.count >= 2, let pid = pid_t(args[1]) else {
    FileHandle.standardError.write(Data("usage: axdump <pid> [maxDepth]\n".utf8)); exit(2)
}
let maxDepth = args.count >= 3 ? (Int(args[2]) ?? 3) : 3
let app = AXUIElementCreateApplication(pid)

func attr(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
    var v: CFTypeRef?
    let r = AXUIElementCopyAttributeValue(el, name as CFString, &v)
    return r == .success ? v : nil
}
func s(_ el: AXUIElement, _ name: String) -> String? { attr(el, name) as? String }

func walk(_ el: AXUIElement, depth: Int) {
    guard depth <= maxDepth else { return }
    let role = s(el, kAXRoleAttribute) ?? "?"
    let sub = s(el, kAXSubroleAttribute) ?? ""
    let title = s(el, kAXTitleAttribute) ?? ""
    let desc = s(el, kAXDescriptionAttribute) ?? ""
    let value: String
    if let v = attr(el, kAXValueAttribute) as? String { value = v } else { value = "" }
    let indent = String(repeating: "  ", count: depth)
    var line = "\(indent)\(role)\(sub.isEmpty ? "" : "/\(sub)")"
    if !title.isEmpty { line += " title=\"\(title)\"" }
    if !desc.isEmpty { line += " desc=\"\(desc)\"" }
    if !value.isEmpty { line += " value=\"\(value.prefix(200))\"" }
    print(line)
    if let kids = attr(el, kAXChildrenAttribute) as? [AXUIElement] {
        for k in kids { walk(k, depth: depth + 1) }
    }
}

print("AXIsProcessTrusted=\(AXIsProcessTrusted())")
walk(app, depth: 0)
