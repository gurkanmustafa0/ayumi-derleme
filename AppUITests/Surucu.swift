import XCTest

/// Uzaktan kullanım: komut dosyasını bekler, gerçek dokunuşla uygular,
/// ekran görüntüsünü ve ekrandaki öğeleri yazar. Yalnız arayüz hareketi yapar.
final class Surucu: XCTestCase {
    private var app: XCUIApplication!

    func testDrive() throws {
        guard let path = ProcessInfo.processInfo.environment["AYUMI_DRIVE"] else { throw XCTSkip("sürücü kapalı") }
        continueAfterFailure = true
        let dir = URL(fileURLWithPath: path)
        app = XCUIApplication()
        open(["AYUMI_SHOT": "bugun", "AYUMI_FRESH": "1"])
        Thread.sleep(forTimeInterval: 4)
        try report(0, ["açıldı"], dir)
        var n = 1, last = Date()
        while Date().timeIntervalSince(last) < 900 {
            let file = dir.appendingPathComponent("komut-\(n).json")
            guard let data = try? Data(contentsOf: file) else { Thread.sleep(forTimeInterval: 0.5); continue }
            let steps = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
            var log: [String] = steps.isEmpty ? ["HATA komut okunamadı"] : []
            for s in steps { log.append(run(s)) }
            Thread.sleep(forTimeInterval: 1.2)
            try report(n, log, dir)
            if steps.contains(where: { $0["bitir"] != nil }) { return }
            n += 1; last = Date()
        }
    }

    private func open(_ env: [String: String]) {
        app.launchEnvironment = env
        app.launch()
    }

    private func point(_ x: Double, _ y: Double) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    private func run(_ s: [String: Any]) -> String {
        if let label = s["dokun"] as? String {
            let all = items().filter { app.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            let hits = all.filter { $0.label == label }
            let found = hits.isEmpty ? all.filter { $0.label.hasPrefix(label) } : hits
            let i = s["sira"] as? Int ?? 0
            guard found.indices.contains(i) else { return "HATA bulunamadı: \(label)" }
            point(found[i].frame.midX, found[i].frame.midY).tap()
            return "dokunuldu: \(found[i].label.prefix(60))"
        }
        if let p = s["nokta"] as? [Double], p.count == 2 { point(p[0], p[1]).tap(); return "nokta \(p)" }
        if let p = s["kaydir"] as? [Double], p.count == 4 {
            point(p[0], p[1]).press(forDuration: 0.05, thenDragTo: point(p[2], p[3])); return "kaydırıldı \(p)"
        }
        if let text = s["yaz"] as? String {
            guard app.keyboards.firstMatch.waitForExistence(timeout: 3) else { return "HATA klavye yok" }
            app.typeText(text); return "yazıldı"
        }
        if let t = s["bekle"] as? Double { Thread.sleep(forTimeInterval: min(t, 60)); return "beklendi" }
        if let env = s["ac"] as? [String: String] { open(env); Thread.sleep(forTimeInterval: 4); return "yeniden açıldı \(env)" }
        if s["arkaplan"] != nil { XCUIDevice.shared.press(.home); Thread.sleep(forTimeInterval: 2); app.activate(); return "arka plandan dönüldü" }
        if let side = s["cevir"] as? String { XCUIDevice.shared.orientation = side == "yatay" ? .landscapeLeft : .portrait; return "çevrildi" }
        if s["bak"] != nil || s["bitir"] != nil { return "bakıldı" }
        return "HATA bilinmeyen komut"
    }

    private struct Item { let kind: UInt, label: String, value: String, frame: CGRect, enabled: Bool }

    private func items() -> [Item] {
        guard let root = try? app.snapshot() else { return [] }
        var out: [Item] = []
        func walk(_ e: XCUIElementSnapshot) {
            let value = e.value.map { "\($0)" } ?? ""
            if !e.label.isEmpty || !value.isEmpty { out.append(Item(kind: e.elementType.rawValue, label: e.label, value: value, frame: e.frame, enabled: e.isEnabled)) }
            e.children.forEach(walk)
        }
        walk(root)
        return out
    }

    private func report(_ n: Int, _ log: [String], _ dir: URL) throws {
        let names: [UInt: String] = [9: "düğme", 48: "yazı", 49: "alan", 52: "uzun-alan", 40: "anahtar"]
        let lines = items().filter { $0.frame.intersects(app.frame) }.map {
            "\(names[$0.kind] ?? "\($0.kind)")\t\(Int($0.frame.midX)),\(Int($0.frame.midY))\t\($0.enabled ? "" : "[kapalı] ")\($0.label)\($0.value.isEmpty ? "" : " = \($0.value)")"
        }
        let text = (["durum \(app.state.rawValue) · ekran \(app.frame.size)"] + log + ["---"] + lines).joined(separator: "\n")
        let shot = XCUIScreen.main.screenshot().image
        let size = CGSize(width: shot.size.width, height: shot.size.height)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1.5
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.6) { _ in shot.draw(in: CGRect(origin: .zero, size: size)) }
        try jpeg.write(to: dir.appendingPathComponent("sonuc-\(n).jpg"))
        try Data(text.utf8).write(to: dir.appendingPathComponent("yarim-\(n)"))
        try FileManager.default.moveItem(at: dir.appendingPathComponent("yarim-\(n)"), to: dir.appendingPathComponent("sonuc-\(n).txt"))
    }
}
