import Foundation
import Vision
import AppKit

// Usage: ocr_d <image path> [minConfidence]
// Prints OCR observations with normalized top-left-origin boxes.
let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write(Data("usage: ocr_d <path> [minConf]\n".utf8)); exit(2)
}
let path = args[1]
let minConf: Float = args.count >= 3 ? (Float(args[2]) ?? 0.0) : 0.0

guard let img = NSImage(contentsOfFile: path),
      let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write(Data("cannot load image\n".utf8)); exit(3)
}
let req = VNRecognizeTextRequest()
req.recognitionLevel = .accurate
req.usesLanguageCorrection = false
req.recognitionLanguages = ["en-US"]
let handler = VNImageRequestHandler(cgImage: cg, options: [:])
do { try handler.perform([req]) }
catch { FileHandle.standardError.write(Data("ocr failed: \(error)\n".utf8)); exit(4) }
let obs = req.results ?? []
print("WORDS \(obs.count) SIZE \(cg.width)x\(cg.height)")
for o in obs {
    guard let c = o.topCandidates(1).first else { continue }
    if c.confidence < minConf { continue }
    let bb = o.boundingBox
    let x = bb.origin.x, y = 1.0 - bb.origin.y - bb.size.height
    print(String(format: "%.3f %.3f %.3f %.3f\t%@", x, y, bb.size.width, bb.size.height, c.string))
}
