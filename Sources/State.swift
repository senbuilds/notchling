// Session state files → one aggregated Display.
//
// The hook writes <state dir>/<session_id>.json per session. Monitor watches
// that directory, drops dead/stale sessions, and picks the most urgent one.

import AppKit

enum Phase: String {
    case idle
    case working      // reasoning (hooks can't see inside; "not running a tool, not streaming")
    case streaming    // emitting text — MessageDisplay (Claude Code only)
    case tool         // a tool is running
    case subagent
    case compacting
    case permission   // waiting for the user to approve something
    case question     // AskUserQuestion is waiting for an answer
    case failed       // a tool errored
    case error        // the API errored (rate limit, auth, …)
    case done
}

struct SessionState: Decodable {
    var state = "idle"
    var tool = ""
    var detail = ""
    var started: Double = 0
    var updated: Double = 0
    var elapsed: Double = 0
    var steps = 0
    var pid: Int32 = 0
    var agent = "claude"
    var project = ""
    var cwd = ""
    var transcript = ""
    var prompt = ""           // the turn's prompt, one line
    var reply = ""            // the last finished turn's answer (Stop's last_assistant_message)
    var agents = 0            // filled in by Monitor from the marker directory
    var title = ""            // the session's own name (Claude app / `/rename`), filled in by Monitor
    var id = ""               // session id = file name, filled in by Monitor

    /// A session built in code rather than read from a hook's file (Grok).
    init() {}

    private enum K: String, CodingKey {
        case state, tool, detail, started, updated, elapsed, steps, pid, agent, project, cwd, transcript,
             prompt, reply
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        state      = try c.decodeIfPresent(String.self, forKey: .state) ?? "idle"
        tool       = try c.decodeIfPresent(String.self, forKey: .tool) ?? ""
        detail     = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
        started    = try c.decodeIfPresent(Double.self, forKey: .started) ?? 0
        updated    = try c.decodeIfPresent(Double.self, forKey: .updated) ?? 0
        elapsed    = try c.decodeIfPresent(Double.self, forKey: .elapsed) ?? 0
        steps      = try c.decodeIfPresent(Int.self, forKey: .steps) ?? 0
        pid        = try c.decodeIfPresent(Int32.self, forKey: .pid) ?? 0
        agent      = try c.decodeIfPresent(String.self, forKey: .agent) ?? "claude"
        project    = try c.decodeIfPresent(String.self, forKey: .project) ?? ""
        cwd        = try c.decodeIfPresent(String.self, forKey: .cwd) ?? ""
        transcript = try c.decodeIfPresent(String.self, forKey: .transcript) ?? ""
        prompt     = try c.decodeIfPresent(String.self, forKey: .prompt) ?? ""
        reply      = try c.decodeIfPresent(String.self, forKey: .reply) ?? ""
    }
}

/// One line in the expanded card's session list.
struct SessionRow: Equatable, Identifiable {
    var id: String
    /// The session's own title when it has one — two sessions in the same
    /// folder otherwise both read as that folder.
    var title: String = ""
    var phase: Phase
    var label: String
    var accent: NSColor
    var agent: String
    var project: String
    var detail: String
    var prompt: String
    var reply: String
    var started: Double
    var elapsed: Double
    var updated: Double
    var pid: Int32
}

struct Display: Equatable {
    var phase: Phase = .idle
    var label = ""
    /// The same state in English, for the island pill.
    var labelEN = ""
    var accent: NSColor = .white
    var startedAt: Date? = nil
    var elapsed = 0
    var steps = 0
    var agents = 0        // subagents of the shown session
    var sessions = 0      // active sessions across all agents
    var agent = "claude"
    var project = ""
    var detail = ""
    var pid: Int32 = 0
    var id = ""
    /// The next most important active session, for the detached circle.
    var second: Phase = .idle
    var secondAccent: NSColor = .white
    var secondPid: Int32 = 0
    var secondAgent = "claude"
    var secondId = ""

    static func == (a: Display, b: Display) -> Bool {
        a.phase == b.phase && a.label == b.label && a.labelEN == b.labelEN && a.accent == b.accent
            && a.startedAt == b.startedAt && a.elapsed == b.elapsed && a.steps == b.steps
            && a.agents == b.agents && a.sessions == b.sessions && a.agent == b.agent
            && a.project == b.project && a.detail == b.detail && a.pid == b.pid
            && a.second == b.second && a.secondAccent == b.secondAccent && a.secondPid == b.secondPid && a.secondAgent == b.secondAgent && a.secondId == b.secondId && a.id == b.id
    }
}

@MainActor
func errorLabel(_ type: String) -> String {
    switch type {
    case "rate_limit":            return L10n.t(.rateLimited)
    case "authentication_failed": return L10n.t(.authFailed)
    case "billing_error":         return L10n.t(.billing)
    case "max_output_tokens":     return L10n.t(.maxOutput)
    case "server_error":          return L10n.t(.serverError)
    default:                      return L10n.t(.error)
    }
}

/// Tool name → label + accent. Covers Claude Code and Codex tool names.
@MainActor
func describe(tool: String) -> (String, NSColor) {
    let th = Theme.current
    switch tool {
    case "Read", "view_image":
        return (L10n.t(.reading), th.reading)
    case "Grep", "Glob", "LSP", "grep_files", "list_dir", "read_file":
        return (L10n.t(.searching), th.reading)
    case "Edit", "Write", "NotebookEdit", "apply_patch", "write_file", "edit_file":
        return (L10n.t(.editing), th.editing)
    case "Bash", "BashOutput", "shell", "shell_command", "local_shell", "exec_command", "write_stdin":
        return (L10n.t(.running), th.running)
    case "WebFetch", "WebSearch", "web_search", "browser":
        return (L10n.t(.browsing), th.web)
    case "Task", "Agent", "spawn_agent", "send_input", "wait":
        return (L10n.t(.delegating), th.subagent)
    default:
        if tool.hasPrefix("mcp__") || tool.contains("__") { return (L10n.t(.callingTool), th.running) }
        return (tool.isEmpty ? L10n.t(.working) : tool, th.thinking)
    }
}

/// What one session is doing, in display terms. `nil` = nothing to show.
@MainActor
func classify(_ s: SessionState) -> (Phase, String, NSColor) {
    let th = Theme.current
    switch s.state {
    case "permission": return (.permission, L10n.t(.permission), th.permission)
    case "question":   return (.question, L10n.t(.question), th.permission)
    case "error":      return (.error, errorLabel(s.detail), th.error)
    case "failed":     return (.failed, L10n.t(.toolFailed), th.error)
    case "compacting": return (.compacting, L10n.t(.compacting), Theme.working(s.agent, th.compacting))
    case "tool":       let (l, c) = describe(tool: s.tool); return (.tool, l, Theme.working(s.agent, c))
    case "streaming":  return (.streaming, L10n.t(.streaming), Theme.working(s.agent, th.streaming))
    case "working":    return (.working, L10n.t(.thinking), Theme.working(s.agent, th.thinking))
    case "done":       return (.done, L10n.t(.done), th.done)
    default:           return (.idle, L10n.t(.idleState), NSColor.white.withAlphaComponent(0.35))
    }
}

// MARK: - Monitor

@MainActor
final class Monitor {
    private(set) var display = Display()
    private(set) var rows: [SessionRow] = []
    private(set) var asks: [PendingAsk] = []
    var onChange: ((Display) -> Void)?
    /// The session list or the pending approvals changed.
    var onSessions: (() -> Void)?
    /// Fires every second so the timer digits can advance.
    var onTick: (() -> Void)?

    static var stateDir: URL {
        if let env = ProcessInfo.processInfo.environment["NOTCHLING_STATE_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/notchling/sessions")
    }

    private let dir: URL
    private var timer: Timer?
    private var source: DispatchSourceFileSystemObject?
    private var refreshQueued = false

    /// Between two tool calls the agent reports a moment of plain "working".
    /// Showing it would flip the island tool→thinking→tool a couple of times a
    /// second — visually noisy, and every flip is a full re-render. Hold the
    /// tool for a beat and most of those gaps never surface at all.
    private var workingSince: Date?
    private let toolGrace: TimeInterval = 0.9

    /// The first refresh after launch stays silent: if a session was already
    /// waiting for approval, that is not a new event — we just opened our eyes.
    private var primed = false

    private let doneHold: TimeInterval = 3.2

    /// How long a state may sit without a heartbeat before we assume the turn
    /// died (ESC interrupt in Claude Code fires no Stop hook). The transcript
    /// file's mtime counts as a heartbeat too, so this is the last resort.
    private func staleLimit(for state: String) -> TimeInterval {
        switch state {
        // Streaming refreshes itself about once a second while text is really
        // flowing, so anything older than a minute is a leftover, not a turn.
        case "streaming":             return 90
        case "working":               return 5 * 60
        case "tool":                  return 30 * 60   // long builds / downloads
        case "permission":            return 15 * 60
        // PreCompact with no PostCompact (a failed or interrupted compaction)
        // otherwise sat on the island for the 6 h default. Compaction takes a
        // minute or two, and the transcript's mtime still counts as a heartbeat.
        case "compacting":            return 10 * 60
        default:                      return 6 * 3600
        }
    }

    private func alive(_ pid: Int32) -> Bool {
        guard pid > 1 else { return true }   // unknown pid: can't judge
        return kill(pid, 0) == 0 || errno == EPERM
    }

    private func agentsDir(for json: URL) -> URL {
        json.deletingPathExtension().appendingPathExtension("agents")
    }

    /// Subagents are counted as marker files, never as a number in the JSON —
    /// concurrent SubagentStart hooks would race on a read-modify-write.
    private func countAgents(for json: URL) -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: agentsDir(for: json).path).count) ?? 0
    }

    private func mtime(_ path: String) -> Double {
        guard !path.isEmpty,
              let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let date = attrs[.modificationDate] as? Date else { return 0 }
        return date.timeIntervalSince1970
    }

    init() {
        dir = Self.stateDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        watch()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.heartbeat()
                self?.refresh()
            }
        }
        heartbeat()
        refresh()
    }

    /// React to directory changes immediately instead of waiting for the tick.
    private func watch() {
        let fd = open(dir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .attrib], queue: .main)
        // A burst of writes (parallel tool calls) is one refresh, not eight.
        s.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.refreshQueued else { return }
                self.refreshQueued = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    MainActor.assumeIsolated {
                        self.refreshQueued = false
                        self.refresh()
                    }
                }
            }
        }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
    }

    /// The hook only waits for a click while this file is fresh — a crashed
    /// app must not leave the agent hanging on an approval nobody can see.
    private func heartbeat() {
        let url = dir.deletingLastPathComponent().appendingPathComponent("app.alive")
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    func refresh() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil)) ?? []
        let now = Date()
        var sessions: [SessionState] = []
        var pending: [PendingAsk] = []

        for f in files where f.pathExtension == "ask" {
            guard let a = PendingAsk.load(f) else { continue }
            // The hook was killed (turn interrupted, timeout): nobody is listening.
            if !alive(a.hookpid) || a.hookpid <= 1 {
                try? FileManager.default.removeItem(at: f)
                continue
            }
            pending.append(a)
        }
        pending.sort { $0.created < $1.created }

        for f in files where f.pathExtension == "json" {
            guard let data = try? Data(contentsOf: f),
                  var s = try? JSONDecoder().decode(SessionState.self, from: data) else { continue }

            // Agent process gone → the file is debris (SessionEnd never fired).
            if !alive(s.pid) {
                try? FileManager.default.removeItem(at: f)
                try? FileManager.default.removeItem(at: agentsDir(for: f))
                continue
            }
            let written = mtime(s.transcript)
            let heartbeat = max(s.updated, written)
            if now.timeIntervalSince1970 - heartbeat > staleLimit(for: s.state) { continue }

            // Answered in the terminal: nothing writes the transcript while an
            // approval or a question waits, and a terminal "No"/Esc fires no
            // hook at all — so a newer transcript means it was handled there.
            let sid = f.deletingPathExtension().lastPathComponent
            if s.state == "permission" || s.state == "question",
               !pending.contains(where: { $0.session == sid }),
               written > s.updated + 1 {
                s.state = "idle"
            }

            s.agents = countAgents(for: f)
            s.id = f.deletingPathExtension().lastPathComponent
            s.title = TitleCache.shared.title(transcript: s.transcript)
            sessions.append(s)
        }
        // Agents without hooks, read from their own apps' local caches.
        sessions.append(contentsOf: GrokSource.shared.sessions(now: now))
        publishRows(sessions, pending)

        var d = Display()
        d.sessions = sessions.filter { $0.state != "idle" && $0.state != "done" }.count

        func fill(_ s: SessionState, _ phase: Phase, _ label: () -> String, _ color: NSColor) {
            d.phase = phase
            d.label = label()
            d.labelEN = L10n.english(label)
            d.accent = color
            d.startedAt = Date(timeIntervalSince1970: s.started)
            d.steps = s.steps
            d.agents = s.agents
            d.agent = s.agent
            d.project = s.project
            d.detail = s.detail
            d.pid = s.pid
            d.id = s.id
        }

        let th = Theme.current
        // Priority: the more it needs *you*, the earlier it wins.
        if let s = sessions.first(where: { $0.state == "permission" }) {
            fill(s, .permission, { L10n.t(.permission) }, th.permission)
            d.labelEN = "Approve?"      // the pill's word; "Needs approval" made it too wide
        } else if let s = sessions.first(where: { $0.state == "question" }) {
            fill(s, .question, { L10n.t(.question) }, th.permission)
        } else if let s = sessions.first(where: { $0.state == "error" }) {
            fill(s, .error, { errorLabel(s.detail) }, th.error)
        } else if let s = sessions.first(where: { $0.state == "failed" }) {
            fill(s, .failed, { L10n.t(.toolFailed) }, th.error)
        } else if let s = sessions.first(where: { $0.state == "compacting" }) {
            fill(s, .compacting, { L10n.t(.compacting) }, Theme.working(s.agent, th.compacting))
        } else if let s = sessions.first(where: { $0.state == "tool" }) {
            let color = Theme.working(s.agent, describe(tool: s.tool).1)
            fill(s, .tool, { describe(tool: s.tool).0 }, color)
        } else if let s = sessions.first(where: { $0.state == "streaming" }) {
            fill(s, .streaming, { L10n.t(.streaming) }, Theme.working(s.agent, th.streaming))
        } else if let s = sessions.first(where: { $0.state == "working" }) {
            fill(s, .working, { L10n.t(.thinking) }, Theme.working(s.agent, th.thinking))
        } else if let s = sessions.filter({ $0.state == "done" }).max(by: { $0.updated < $1.updated }),
                  now.timeIntervalSince1970 - s.updated < doneHold {
            // Show "done" for a few seconds after the most recent completion.
            // Computed from the file's own timestamp — a cached deadline here
            // once swallowed every second session's completion.
            fill(s, .done, { L10n.t(.done) }, th.done)
            d.elapsed = Int(s.elapsed)
        }

        // rows are already ranked by how much they need you
        if d.phase != .idle,
           let r = rows.first(where: { $0.id != d.id && $0.phase != .idle && $0.phase != .done }) {
            d.second = r.phase
            d.secondAccent = r.accent
            d.secondPid = r.pid
            d.secondAgent = r.agent
            d.secondId = r.id
        }

        if d.phase == .working, display.phase == .tool {
            let since = workingSince ?? now
            workingSince = since
            if now.timeIntervalSince(since) < toolGrace {
                onTick?()          // keep the clock moving, leave the tool showing
                return
            }
        } else {
            workingSince = nil
        }

        // Chime only on the frame we *enter* these states.
        if primed, d.phase != display.phase {
            switch d.phase {
            case .permission, .question: Chime.shared.playPermission()
            case .done:       Chime.shared.playDone()
            default:          break
            }
        }
        primed = true

        if d != display {
            display = d
            onChange?(d)
        } else {
            onTick?()
        }
    }

    private func publishRows(_ sessions: [SessionState], _ pending: [PendingAsk]) {
        func rank(_ p: Phase) -> Int {
            switch p {
            case .permission, .question: return 0
            case .error, .failed:        return 1
            case .idle, .done:           return 3
            default:                     return 2
            }
        }
        let built = sessions.map { s -> SessionRow in
            let (phase, label, color) = classify(s)
            return SessionRow(id: s.id, title: s.title, phase: phase, label: label, accent: color, agent: s.agent,
                              project: s.project, detail: s.detail, prompt: s.prompt, reply: s.reply,
                              started: s.started, elapsed: s.elapsed, updated: s.updated, pid: s.pid)
        }.sorted {
            rank($0.phase) != rank($1.phase) ? rank($0.phase) < rank($1.phase) : $0.updated > $1.updated
        }
        if built != rows || pending != asks {
            rows = built
            asks = pending
            onSessions?()
        }
    }
}

/// Session titles live in the transcript as `{"type":"custom-title",
/// "customTitle":…}` lines (the Claude app's name for the session, or
/// `/rename`). Transcripts run to megabytes, so read each one once and then
/// only what was appended since.
@MainActor
final class TitleCache {
    static let shared = TitleCache()
    private var seen: [String: (offset: UInt64, title: String)] = [:]
    private let marker = Data(#""type":"custom-title""#.utf8)

    func title(transcript path: String) -> String {
        guard !path.isEmpty, let h = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? h.close() }
        var entry = seen[path] ?? (0, "")
        let end = (try? h.seekToEnd()) ?? 0
        if end < entry.offset { entry = (0, "") }          // rewritten
        guard end > entry.offset else { return entry.title }
        try? h.seek(toOffset: entry.offset)
        let chunk = h.readDataToEndOfFile()
        // Only whole lines: a half-written last line is read again next time.
        let usable = chunk.lastIndex(of: 0x0A).map { chunk[..<chunk.index(after: $0)] } ?? Data()
        if let r = usable.range(of: marker, options: .backwards) {
            let lineStart = usable[..<r.lowerBound].lastIndex(of: 0x0A).map { usable.index(after: $0) } ?? usable.startIndex
            let lineEnd = usable[r.upperBound...].firstIndex(of: 0x0A) ?? usable.endIndex
            if let obj = try? JSONSerialization.jsonObject(with: usable[lineStart..<lineEnd]) as? [String: Any],
               let t = obj["customTitle"] as? String, !t.isEmpty {
                entry.title = t
            }
        }
        entry.offset += UInt64(usable.count)
        seen[path] = entry
        return entry.title
    }
}
