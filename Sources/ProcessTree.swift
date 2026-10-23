// Walk the process tree: find the terminal app that owns an agent process.

import AppKit
import Darwin

enum ProcessTree {
    static func parent(of pid: pid_t) -> pid_t? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let ppid = info.kp_eproc.e_ppid
        return ppid > 0 ? ppid : nil
    }

    /// Bring the GUI app (Ghostty, Terminal, iTerm, VS Code…) that hosts `pid`
    /// to the front. Returns false if none was found within a few hops.
    @MainActor
    static func activateOwner(of pid: pid_t) -> Bool {
        var cur: pid_t? = pid
        for _ in 0..<12 {
            guard let p = cur, p > 1 else { return false }
            if let app = NSRunningApplication(processIdentifier: p),
               app.bundleIdentifier != nil, app.activationPolicy == .regular {
                return app.activate()
            }
            cur = parent(of: p)
        }
        return false
    }
}
