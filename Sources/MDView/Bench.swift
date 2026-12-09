import Foundation

/// Optional timing log for scripts/bench.sh. Off unless the defaults key is set:
///   defaults write com.markduell.MDView MDViewBenchmark -string /path/to/log
/// Each line is "<unix time, seconds> <event> <detail>". Costs nothing when off.
enum Bench {
    static let logPath: String? = {
        let p = UserDefaults.standard.string(forKey: "MDViewBenchmark")
        return (p?.isEmpty == false) ? p : nil
    }()
    static var enabled: Bool { logPath != nil }

    /// For A/B runs only: optimisations listed in the MDViewBenchOff defaults key are skipped,
    /// e.g. "pool". Ignored unless benchmarking is on.
    static let off: Set<String> = {
        guard enabled, let s = UserDefaults.standard.string(forKey: "MDViewBenchOff") else { return [] }
        return Set(s.split(separator: ",").map { String($0) })
    }()

    private static let handle: FileHandle? = {
        guard let logPath else { return nil }
        if !FileManager.default.fileExists(atPath: logPath) {
            FileManager.default.createFile(atPath: logPath, contents: nil)
        }
        let h = FileHandle(forWritingAtPath: logPath)
        h?.seekToEndOfFile()
        return h
    }()

    static func mark(_ event: String, _ detail: String = "") {
        guard let handle else { return }
        let line = String(format: "%.6f %@ %@\n", Date().timeIntervalSince1970, event, detail)
        handle.write(line.data(using: .utf8)!)
    }

    /// When the kernel started this process (before dyld and main), as unix time.
    static func markProcessStart() {
        guard enabled else { return }
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        if sysctl(&mib, 4, &info, &size, nil, 0) == 0 {
            let t = info.kp_proc.p_un.__p_starttime
            let start = Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000
            handle?.write(String(format: "%.6f processStart \n", start).data(using: .utf8)!)
        }
        mark("main")
    }
}
