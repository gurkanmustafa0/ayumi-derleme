import SwiftUI
#if canImport(SyncContracts)
import SyncContracts
#endif





struct OtherDeviceTimerBanner: View {
    @Environment(DeviceSync.self) private var sync: DeviceSync?

    var body: some View {
        if let t = sync?.otherTimer {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 12) {
                    Image(systemName: t.running ? "timer" : "pause.circle")
                        .font(.title3).foregroundStyle(t.running ? Theme.currentAccent : Theme.muted)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.running ? "\(t.device)'de TUS sürüyor" : "\(t.device)'de TUS duraklatıldı")
                            .font(.subheadline.weight(.semibold))
                        Text(t.title).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(LiveTimer.clock(t.shownSeconds(now: context.date)))
                        .font(.title3.monospacedDigit().weight(.semibold))
                }
                .padding(12)
                .background(Theme.current, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}
