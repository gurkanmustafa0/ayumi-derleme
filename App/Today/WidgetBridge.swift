import Foundation
#if MYAPP_WIDGET && canImport(WidgetKit)
import WidgetKit
import UIKit
#endif



enum WidgetBridge {
    @MainActor private static var lastWritten: WidgetSnapshot?
    @MainActor private static var lastPublishedAt: Date?
    @MainActor private static var lastZone: String?

    @MainActor static func publish(_ snapshot: WidgetSnapshot?) {
        #if MYAPP_WIDGET && canImport(WidgetKit)
        let now = Date(), zone = TimeZone.current.identifier
        guard UIApplication.shared.isProtectedDataAvailable, let snapshot,
              let url = WidgetSnapshot.fileURL,
              let data = try? JSONEncoder().encode(WidgetSnapshot.Stored(snapshot, at: now, timeZoneID: zone)),
              WidgetSnapshot.decode(data) != nil else {
            invalidate()
            return
        }
        let elapsed = lastPublishedAt.map { now.timeIntervalSince($0) }
        let refresh = elapsed.map { $0 < 0 || $0 >= 5 * 60 } ?? true
        guard snapshot != lastWritten || refresh || zone != lastZone ||
                !FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            lastWritten = snapshot
            lastPublishedAt = now
            lastZone = zone
            WidgetCenter.shared.reloadAllTimelines()
        } catch { invalidate() }
        #endif
    }

    @MainActor static func invalidate() {
        #if MYAPP_WIDGET && canImport(WidgetKit)
        let wasPublished = lastWritten != nil
        lastWritten = nil
        lastPublishedAt = nil
        lastZone = nil
        guard let url = WidgetSnapshot.fileURL else { return }
        let existed = FileManager.default.fileExists(atPath: url.path)
        if existed { try? FileManager.default.removeItem(at: url) }


        if wasPublished || existed { WidgetCenter.shared.reloadAllTimelines() }
        #endif
    }
}
