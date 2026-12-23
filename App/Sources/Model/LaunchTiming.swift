import Darwin
import Foundation
import os

/// Logs how long Farscreen took from process start to the library's first appearance (cold launch), once.
enum LaunchTiming {
    nonisolated(unsafe) private static var done = false
    private static let log = Logger(subsystem: "com.macloving.farscreen", category: "performance")

    static func libraryAppeared() {
        guard !done else { return }
        done = true
        report("Library appeared")
    }

    static func finishedLaunching() { report("Finished launching") }

    private static func report(_ what: String) {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return }
        let start = info.kp_proc.p_un.__p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        let ms = (Date().timeIntervalSince1970 - started) * 1000
        log.notice("\(what, privacy: .public) \(Int(ms), privacy: .public) ms after launch")
        #if DEBUG
        appendToFile("\(what) \(Int(ms)) ms")
        #else
        if UserDefaults.standard.bool(forKey: "FarscreenRecordLaunch") { appendToFile("\(what) \(Int(ms)) ms") }
        #endif
    }

    /// For measuring only (Debug, or Release with -FarscreenRecordLaunch YES): Caches/launch-timing.txt.
    private static func appendToFile(_ line: String) {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("launch-timing.txt")
        let text = ((try? String(contentsOf: url, encoding: .utf8)) ?? "") + line + "\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
