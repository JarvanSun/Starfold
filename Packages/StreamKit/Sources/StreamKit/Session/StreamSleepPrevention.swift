#if os(macOS)
import Foundation

/// Release both sleep assertions when the stream ends or the controller is discarded.
final class StreamSleepPrevention {
    private let activity = ProcessInfo.processInfo.beginActivity(
        options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled],
        reason: "Starfold video stream"
    )

    deinit {
        ProcessInfo.processInfo.endActivity(activity)
    }
}
#endif
