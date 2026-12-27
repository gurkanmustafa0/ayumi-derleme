

import AppKit
import Vision

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let files = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
    .filter { $0.pathExtension == "jpg" }.sorted { $0.path < $1.path }
for file in files {
    guard let image = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["tr-TR", "en-US"]
    try? VNImageRequestHandler(cgImage: image).perform([request])
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    print("SHOT \(file.deletingLastPathComponent().lastPathComponent)/\(file.deletingPathExtension().lastPathComponent) | " + lines.joined(separator: " / "))
}
