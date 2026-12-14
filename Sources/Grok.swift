// Grok Bot (xAI's desktop bot app, bundle com.anysphere.sand) as an agent.
//
// It has no hooks: its bots run in the cloud and the app only mirrors each
// conversation into a local cache — `~/Library/Application Support/Grok Bot/
// sand-client-persistence/`, one plain-JSON file per key, file names being the
// key in lower-case unpadded base32. We read three of them:
//
//   …transcript.replicas.<agentId>   a conversation's recent entries
//   …roster.last-roster              every bot's name
//   …weekly-usage.cache              the plan's weekly usage
//
// The same folder holds credentials (sand-secrets.json); those are never read.
// The format is the app's private business and may change with any update —
// anything we can't parse is simply not shown.
//
// State of a conversation, from its newest entries:
//   an unanswered form / choice / login / e-mail offer   → question
//   your message is the newest (≤ 15 min)                 → thinking
//   the bot drove your Mac in the last minute             → running
//   the bot sent anything in the last minute              → replying
//   then "done" for a while, then nothing.

import AppKit

@MainActor
final class GrokSource {
    static let shared = GrokSource()

    static let bundleID = "com.anysphere.sand"
    /// Debug: NOTCHLING_GROK_DIR points at a copy of the cache (replaying a moment).
    private let dir = ProcessInfo.processInfo.environment["NOTCHLING_GROK_DIR"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Grok Bot/sand-client-persistence")

    /// Parsed conversation, kept until its file changes.
    private struct Replica {
        var lastUser: Double = 0, userText = ""
        var lastBot: Double = 0, botText = ""
        var ask: Double = 0                     // newest unanswered question, 0 = none
        var computer: Double = 0, computerWhat = ""
        var streaming: Double = 0               // newest reply still marked as being written
    }
    private var replicas: [String: (mtime: Double, r: Replica)] = [:]
    private var names: [String: String] = [:]
    private var rosterMtime: Double = -1
    private var keyOf: [String: String] = [:]   // file name → decoded key

    private let window: TimeInterval = 30 * 60   // only conversations touched this recently
    /// After the bot's last output: replying for `replying`, then still
    /// working until `quiet`. The cache never says a turn is over, so this is
    /// a trade-off, set from real conversations: within one turn, 80 % of the
    /// pauses between the bot's outputs are under 48 s and 85 % under 84 s.
    /// 60 s ends a finished turn a minute after its last word (180 s left it
    /// "working" for three); a longer pause just shows as a new activity.
    private let replying: TimeInterval = 20
    private let quiet: TimeInterval = 60

    // MARK: - Files

    private func decode(_ file: String) -> String? {
        if let k = keyOf[file] { return k }
        let n = file.split(separator: ".").first.map(String.init) ?? file
        let pad = String(repeating: "=", count: (8 - n.count % 8) % 8)
        guard let data = base32(n.uppercased() + pad), let k = String(data: data, encoding: .utf8) else { return nil }
        keyOf[file] = k
        return k
    }

    private func base32(_ s: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var bits = 0, value = 0
        var out = Data()
        for ch in s where ch != "=" {
            guard let i = alphabet.firstIndex(of: ch) else { return nil }
            value = (value << 5) | i
            bits += 5
            if bits >= 8 {
                out.append(UInt8((value >> (bits - 8)) & 0xFF))
                bits -= 8
            }
        }
        return out
    }

    private func json(_ url: URL) -> [String: Any]? {
        guard let d = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return (o["value"] as? [String: Any]) ?? o
    }

    // MARK: - Sessions

    /// Grok conversations as sessions, or none when the app isn't running.
    func sessions(now: Date) -> [SessionState] {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first,
              let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        let t = now.timeIntervalSince1970
        var out: [SessionState] = []
        for f in files where !f.hasPrefix(".") && f.count > 40 {
            guard let key = decode(f) else { continue }
            let url = dir.appendingPathComponent(f)
            let mtime = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date)?
                .timeIntervalSince1970 ?? 0
            if key.hasSuffix(".roster.last-roster") {
                if mtime != rosterMtime { rosterMtime = mtime; readRoster(url) }
                continue
            }
            guard let r = key.range(of: ".transcript.replicas.") else { continue }
            guard t - mtime < window else { replicas[f] = nil; continue }
            let agentID = String(key[r.upperBound...])
            if replicas[f]?.mtime != mtime, let parsed = parse(url) { replicas[f] = (mtime, parsed) }
            guard let rep = replicas[f]?.r, let s = state(rep, agentID: agentID, now: t, pid: app.processIdentifier)
            else { continue }
            out.append(s)
        }
        debugLog("grok: " + out.map { "\($0.title.isEmpty ? $0.id : $0.title)=\($0.state)" }.joined(separator: ", "))
        return out
    }

    private func readRoster(_ url: URL) {
        guard let rows = json(url)?["rows"] as? [[String: Any]] else { return }
        var n: [String: String] = [:]
        for row in rows {
            if let id = row["id"] as? String, let name = (row["name"] as? String) ?? (row["title"] as? String) {
                n[id] = name
            }
        }
        names = n
    }

    /// Entries are not stored in time order (a message can land after newer
    /// ones), so everything goes by timestamp: newest user message, newest bot
    /// output, newest unanswered question — the last cleared by any newer
    /// message of yours.
    private func parse(_ url: URL) -> Replica? {
        guard let entries = json(url)?["entries"] as? [[String: Any]] else { return nil }
        var r = Replica()
        var userAt = 0.0, botTextAt = 0.0
        for e in entries {
            let ts = ((e["timestampMs"] as? Double) ?? 0) / 1000
            switch e["kind"] as? String {
            case "message":
                let text = e["content"] as? String ?? ""
                if (e["role"] as? String) == "user" {
                    if ts >= userAt { userAt = ts; r.userText = oneLine(text) }
                    r.lastUser = max(r.lastUser, ts)
                } else {
                    // The bot's own reply, possibly still being written.
                    r.lastBot = max(r.lastBot, ts)
                    if ts >= botTextAt, !text.isEmpty { botTextAt = ts; r.botText = oneLine(text) }
                    if (e["isStreaming"] as? Bool) == true { r.streaming = max(r.streaming, ts) }
                }
            case "send-message":
                let m = e["message"] as? [String: Any] ?? [:]
                r.lastBot = max(r.lastBot, ts)
                var open = false
                // When you answer one of these, it is your move like a message
                // is: the bot wakes up and works, writing nothing locally until
                // its next message.
                var answered: Double? = nil
                switch m["type"] as? String {
                case "text":
                    if ts >= botTextAt, let t = m["content"] as? String { botTextAt = ts; r.botText = oneLine(t) }
                case "user-form":
                    if let fx = e["formSubmissionEffect"] as? [String: Any] {
                        // Submitted values are kept 12 h: expiry − 12 h = when you sent it.
                        answered = (fx["secureValuesExpiresAtMs"] as? Double).map { $0 / 1000 - 12 * 3600 } ?? ts + 0.001
                    } else { open = true }
                case "widget", "email-offer":
                    if e["respondedValue"] != nil { answered = ts + 0.001 } else { open = true }
                case "credential-request":
                    if e["credentialResolution"] != nil { answered = ts + 0.001 } else { open = true }
                case "auto-review-approval":
                    let a = m["approval"] as? [String: Any] ?? [:]
                    if ((a["subagent"] as? [String: Any])?["type"] as? String) == "computerUse", ts >= r.computer {
                        r.computer = ts
                        r.computerWhat = oneLine(a["summary"] as? String ?? "")
                    }
                default: break
                }
                if open { r.ask = max(r.ask, ts) }
                if let a = answered, a > r.lastUser {
                    r.lastUser = a
                    r.userText = oneLine((m["formRequest"] as? [String: Any])?["title"] as? String
                                         ?? (m["widget"] as? [String: Any])?["prompt"] as? String ?? r.userText)
                }
            default: break
            }
        }
        if r.lastUser > r.ask { r.ask = 0 }          // you've spoken since: it's moot
        return r
    }

    private func oneLine(_ s: String) -> String {
        let l = s.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
        return String(l.prefix(200))
    }

    private func state(_ r: Replica, agentID: String, now t: Double, pid: pid_t) -> SessionState? {
        var s = SessionState()
        s.agent = "grok"
        // The card's second line already says "Grok Bot"; the bot's own name is the title.
        s.title = names[agentID] ?? ""
        s.project = s.title.isEmpty ? "Grok" : ""
        s.id = "grok-" + agentID
        s.pid = pid
        s.prompt = r.userText
        s.reply = r.botText
        s.started = r.lastUser
        s.updated = max(r.lastUser, r.lastBot)

        if r.ask > 0, t - r.ask < window {
            s.state = "question"
            s.updated = r.ask
        } else if r.lastUser > r.lastBot, t - r.lastUser < 15 * 60 {
            s.state = "working"
        } else if r.streaming >= r.lastUser, r.streaming > 0, t - r.streaming < 5 * 60 {
            s.state = "streaming"                    // a reply is being written right now
        } else if r.lastBot >= r.lastUser, t - r.lastBot < quiet {
            if r.computer > 0, t - r.computer < 60 {
                s.state = "tool"
                s.tool = "Bash"                          // "Running"
                s.detail = r.computerWhat
            } else if t - r.lastBot < replying {
                s.state = "streaming"
            } else {
                s.state = "working"                      // gone quiet, still on it
            }
        } else if r.lastBot >= r.lastUser, r.lastBot > 0, t - r.lastBot < window {
            s.state = "done"
            s.updated = r.lastBot + quiet               // the moment we called it over
            s.elapsed = max(0, r.lastBot + quiet - r.lastUser)
        } else {
            return nil
        }
        return s
    }

    // MARK: - Usage

    /// Weekly plan usage as the app last read it.
    func usage() -> PlanUsage {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path),
              let f = files.first(where: { decode($0)?.hasSuffix(".weekly-usage.cache") == true }),
              let v = json(dir.appendingPathComponent(f)),
              let u = (v["reading"] as? [String: Any])?["usage"] as? [String: Any],
              let pct = u["percentUsed"] as? Double,
              let reset = u["nextResetMs"] as? Double else { return PlanUsage() }
        let at = Date(timeIntervalSince1970: reset / 1000)
        return at > Date() ? PlanUsage(fiveHour: nil, week: PlanWindow(used: pct, resetsAt: at)) : PlanUsage()
    }
}
