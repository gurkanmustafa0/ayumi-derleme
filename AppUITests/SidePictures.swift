import XCTest




final class SidePictures: XCTestCase {
    func testTakeThem() throws {
        guard let folder = ProcessInfo.processInfo.environment["AYUMI_OUT"] else { throw XCTSkip("no folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        XCUIDevice.shared.orientation = .landscapeLeft
        for screen in ["bugun", "calisiyor", "tus", "tus-kitaplar", "tus-hedef", "yasam", "yasam-kartlar", "yasam-beslenme", "koc", "koc-plan", "koc-yaziyor", "ilerleme", "aliskanlik", "tema"] {
            let app = XCUIApplication()
            app.launchEnvironment["AYUMI_SHOT"] = screen
            app.launch()
            Thread.sleep(forTimeInterval: 5)

            let image = XCUIScreen.main.screenshot().image
            let upright = UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(at: .zero) }
            XCTAssertGreaterThan(upright.size.width, upright.size.height, "\(screen) yatay değil")
            try XCTUnwrap(upright.jpegData(compressionQuality: 0.9)).write(to: URL(fileURLWithPath: folder + "/\(screen).jpg"))
        }
    }
}
