// Plan usage: how much of the 5-hour and weekly limits is gone.
//
// Claude Code only hands rate_limits to statusLine commands, so the hook's
// --statusline mode leaves the latest copy in ~/.config/notchling/usage.json.
// Codex answers `account/rateLimits/read` over `codex app-server` — the same
// source as its /status — which we ask every few minutes.

import Foundation

struct PlanWindow: Equatable {
    var used: Double        // 0…100
    var resetsAt: Date
}

struct PlanUsage: Equatable {
    var fiveHour: PlanWindow?
    var week: PlanWindow?
    var isEmpty: Bool { fiveHour == nil && week == nil }
}

@MainActor
final class UsageStore {
    static let shared = UsageStore()

    private(set) var claude = PlanUsage()
    private(set) var codex = PlanUsage()
    private(set) var grok = PlanUsage()
    var onChange: (() -> Void)?

    private var timer: Timer?
    private var codexFetching = false
    private var codexFetched = Date.distantPast
    private let codexEvery: TimeInterval = 5 * 60

    private let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/notchling/usage.json")

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Cheap; also called whenever the card opens so the numbers are fresh.
    func refresh() {
        guard Config.shared.showUsage else { return }
        let c = readClaude()
        if c != claude { claude = c; onChange?() }
        let g = GrokSource.shared.usage()
        if g != grok { grok = g; onChange?() }
        if Date().timeIntervalSince(codexFetched) > codexEvery { fetchCodex() }
    }

    private func readClaude() -> PlanUsage {
        guard let data = try? Data(contentsOf: file),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return PlanUsage() }
        func window(_ k: String) -> PlanWindow? {
            guard let w = o[k] as? [String: Any],
                  let pct = w["used_percentage"] as? Double,
                  let r = w["resets_at"] as? Double else { return nil }
            let at = Date(timeIntervalSince1970: r)
            return at > Date() ? PlanWindow(used: pct, resetsAt: at) : nil   // window already rolled over
        }
        return PlanUsage(fiveHour: window("five_hour"), week: window("seven_day"))
    }

    // MARK: Codex

    nonisolated private static func codexPath() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex",
                "\(home)/.npm-global/bin/codex", "\(home)/.bun/bin/codex"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func fetchCodex() {
        guard !codexFetching, let path = Self.codexPath() else { return }
        codexFetching = true
        codexFetched = Date()
        Task.detached {
            let u = Self.readCodex(path)
            await MainActor.run {
                self.codexFetching = false
                if let u, u != self.codex { self.codex = u; self.onChange?() }
            }
        }
    }

    nonisolated private static func readCodex(_ path: String) -> PlanUsage? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["app-server"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [URL(fileURLWithPath: path).deletingLastPathComponent().path,
                       "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"].joined(separator: ":")
        p.environment = env
        let inPipe = Pipe(), outPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        // Terminating closes stdout, which ends the read loop below.
        let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: kill)
        defer { kill.cancel(); if p.isRunning { p.terminate() } }

        let req = [
            #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"notchling","version":"1"}}}"#,
            #"{"method":"initialized"}"#,
            #"{"id":2,"method":"account/rateLimits/read"}"#,
        ].joined(separator: "\n") + "\n"
        inPipe.fileHandleForWriting.write(Data(req.utf8))

        var buf = Data()
        while true {
            let chunk = outPipe.fileHandleForReading.availableData
            if chunk.isEmpty { return nil }
            buf.append(chunk)
            while let nl = buf.firstIndex(of: 0x0A) {
                let line = buf[buf.startIndex..<nl]
                buf.removeSubrange(buf.startIndex...nl)
                guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                      o["id"] as? Int == 2 else { continue }
                guard let limits = (o["result"] as? [String: Any])?["rateLimits"] as? [String: Any]
                else { return nil }
                var u = PlanUsage()
                // primary/secondary are not pinned to a window; sort them by length.
                for k in ["primary", "secondary"] {
                    guard let w = limits[k] as? [String: Any],
                          let pct = (w["usedPercent"] as? NSNumber)?.doubleValue,
                          let r = (w["resetsAt"] as? NSNumber)?.doubleValue else { continue }
                    let win = PlanWindow(used: pct, resetsAt: Date(timeIntervalSince1970: r))
                    if ((w["windowDurationMins"] as? NSNumber)?.intValue ?? 0) <= 24 * 60 {
                        u.fiveHour = win
                    } else {
                        u.week = win
                    }
                }
                return u.isEmpty ? nil : u
            }
        }
    }
}
