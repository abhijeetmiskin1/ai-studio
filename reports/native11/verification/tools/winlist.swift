import Foundation
import CoreGraphics

// Lists on-screen windows (owner, name, id, bounds) for screenshot targeting.
let opts: CGWindowListOption = [.optionAll]
guard let raw = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else {
    FileHandle.standardError.write(Data("no window list\n".utf8)); exit(2)
}
print("id\tlayer\towner\tname\tbounds")
for w in raw {
    let id = w[kCGWindowNumber as String] as? Int ?? -1
    let owner = w[kCGWindowOwnerName as String] as? String ?? "?"
    let name = w[kCGWindowName as String] as? String ?? ""
    let layer = w[kCGWindowLayer as String] as? Int ?? -1
    var b = "?"
    if let d = w[kCGWindowBounds as String] as? [String: Any],
       let x = d["X"] as? Double, let y = d["Y"] as? Double,
       let ww = d["Width"] as? Double, let hh = d["Height"] as? Double {
        b = String(format: "%.0f,%.0f,%.0f,%.0f", x, y, ww, hh)
    }
    if layer == 0 || owner.lowercased().contains("aistudio") {
        print("\(id)\t\(layer)\t\(owner)\t\(name)\t\(b)")
    }
}
