// Approvals and questions answered from the notch.
//
// The hook (blocked inside the agent's PermissionRequest / PreToolUse call)
// drops <sid>.<rid>.ask into the state directory and polls for
// <sid>.<rid>.reply. We read the first, write the second; the hook deletes both.

import Foundation

struct AskQuestion: Equatable {
    struct Option: Equatable { var label: String; var description: String }
    var question: String
    var header: String
    var options: [Option]
    var multiSelect: Bool
}

struct PendingAsk: Equatable, Identifiable {
    enum Kind: String { case permission, question }

    var id: String
    var kind: Kind
    var agent: String
    var session: String
    var project: String
    var tool: String
    var input: [String: Any]
    var always: Bool            // Claude Code offered a rule to remember ("always allow")
    var created: Double
    var hookpid: Int32
    var file: URL

    static func == (a: PendingAsk, b: PendingAsk) -> Bool { a.id == b.id && a.file == b.file }

    static func load(_ url: URL) -> PendingAsk? {
        guard let data = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = o["id"] as? String,
              let kind = Kind(rawValue: o["kind"] as? String ?? "") else { return nil }
        return PendingAsk(
            id: id, kind: kind,
            agent: o["agent"] as? String ?? "claude",
            session: o["session"] as? String ?? "",
            project: o["project"] as? String ?? "",
            tool: o["tool"] as? String ?? "",
            input: o["input"] as? [String: Any] ?? [:],
            always: o["always"] as? Bool ?? false,
            created: o["created"] as? Double ?? 0,
            hookpid: Int32(o["hookpid"] as? Int ?? 0),
            file: url)
    }

    /// What is being asked for, as the one string worth reading.
    var subject: String {
        func s(_ k: String) -> String? { (input[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        switch tool {
        case "Bash", "shell", "shell_command", "local_shell", "exec_command":
            return s("command") ?? ""
        case "Edit", "Write", "MultiEdit", "NotebookEdit", "Read":
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let path = s("file_path") ?? s("notebook_path") ?? ""
            return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
        case "WebFetch":  return s("url") ?? ""
        case "WebSearch": return s("query") ?? ""
        default:
            if let v = s("command") ?? s("file_path") ?? s("path") ?? s("url") ?? s("query")
                ?? s("description") ?? s("prompt") { return v }
            guard !input.isEmpty,
                  let d = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]),
                  let t = String(data: d, encoding: .utf8) else { return "" }
            return t
        }
    }

    /// Bash's own one-line explanation, when the model wrote one.
    var purpose: String { input["description"] as? String ?? "" }

    var questions: [AskQuestion] {
        (input["questions"] as? [[String: Any]] ?? []).map { q in
            AskQuestion(
                question: q["question"] as? String ?? "",
                header: q["header"] as? String ?? "",
                options: (q["options"] as? [[String: Any]] ?? []).map {
                    .init(label: $0["label"] as? String ?? "", description: $0["description"] as? String ?? "")
                },
                multiSelect: q["multiSelect"] as? Bool ?? false)
        }
    }

    /// decision: allow | always | deny | terminal | answer
    func reply(_ decision: String, answers: [String: String] = [:]) {
        var o: [String: Any] = ["decision": decision]
        if !answers.isEmpty { o["answers"] = answers }
        guard let data = try? JSONSerialization.data(withJSONObject: o) else { return }
        let out = file.deletingPathExtension().appendingPathExtension("reply")
        let tmp = out.appendingPathExtension("tmp")
        // Write-then-rename: the hook polls for a non-empty file and must never
        // read half of one.
        guard (try? data.write(to: tmp)) != nil else { return }
        rename(tmp.path, out.path)
    }
}
