import Foundation
import MetricKit
import UIKit

// Evidence for "why did iOS close the app": memory use at the moment the app goes to the background,
// memory warnings, and iOS's own exit reports (MetricKit). Nothing here runs on a timer; MetricKit
// hands over its reports by itself (about once a day, at a later launch).
enum MemoryUse {
    // The memory this app is charged for, in megabytes (the number iOS uses when it picks apps to close).
    static func footprintMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Int(info.phys_footprint / 1_048_576)
    }
}

final class DiagnosticsWatcher: NSObject, MXMetricManagerSubscriber {
    static let shared = DiagnosticsWatcher()

    func start() {
        MXMetricManager.shared.add(self)
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification,
                                               object: nil, queue: .main) { _ in
            Log.shared.write("memory warning memoryMB=\(MemoryUse.footprintMB())")
        }
    }

    // Daily numbers, including how often iOS closed the app and why.
    func didReceive(_ payloads: [MXMetricPayload]) {
        for payload in payloads {
            guard let exits = payload.applicationExitMetrics else { continue }
            let back = exits.backgroundExitData
            let front = exits.foregroundExitData
            Log.shared.write(ExitReport.line(prefix: "ios exits (background)", counts: [
                ("normal", back.cumulativeNormalAppExitCount),
                ("memoryLimit", back.cumulativeMemoryResourceLimitExitCount),
                ("memoryPressure", back.cumulativeMemoryPressureExitCount),
                ("cpuLimit", back.cumulativeCPUResourceLimitExitCount),
                ("watchdog", back.cumulativeAppWatchdogExitCount),
                ("lockedFile", back.cumulativeSuspendedWithLockedFileExitCount),
                ("bgTaskTimeout", back.cumulativeBackgroundTaskAssertionTimeoutExitCount),
                ("badAccess", back.cumulativeBadAccessExitCount),
                ("illegal", back.cumulativeIllegalInstructionExitCount),
                ("abnormal", back.cumulativeAbnormalExitCount)]))
            Log.shared.write(ExitReport.line(prefix: "ios exits (foreground)", counts: [
                ("normal", front.cumulativeNormalAppExitCount),
                ("memoryLimit", front.cumulativeMemoryResourceLimitExitCount),
                ("watchdog", front.cumulativeAppWatchdogExitCount),
                ("badAccess", front.cumulativeBadAccessExitCount),
                ("illegal", front.cumulativeIllegalInstructionExitCount),
                ("abnormal", front.cumulativeAbnormalExitCount)]))
        }
    }

    // Crashes, hangs and similar, with the reason iOS gives.
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                Log.shared.write("ios diagnostic crash type=\(crash.exceptionType?.intValue ?? -1) "
                                 + "signal=\(crash.signal?.intValue ?? -1) reason=\(crash.terminationReason ?? "none")")
            }
            Log.shared.write("ios diagnostics hangs=\((payload.hangDiagnostics ?? []).count) "
                             + "cpu=\((payload.cpuExceptionDiagnostics ?? []).count) "
                             + "diskWrites=\((payload.diskWriteExceptionDiagnostics ?? []).count)")
        }
    }
}
