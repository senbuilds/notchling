// UI strings. English by default; Chinese when the system (or config) says so.

import Foundation

@MainActor
enum L10n {
    enum Key {
        case thinking, streaming, reading, searching, editing, running, browsing,
             delegating, callingTool, working, permission, compacting, toolFailed,
             done, error, rateLimited, authFailed, billing, maxOutput, serverError,
             interrupted, steps, sessions, subagents, claudeCode, codex,
             question, idleState, allow, always, deny, terminal, submit, more,
             fiveHour, week, resets, noSessions, next, reply, edit, nothingYet,
             claudeUsageMissing
    }

    /// Set while `english { … }` runs.
    private static var forceEnglish = false

    /// Evaluate `f` with English strings whatever the language — the island's
    /// one-word state ("Thinking"), after the dot-matrix badge.
    static func english<T>(_ f: () -> T) -> T {
        forceEnglish = true
        defer { forceEnglish = false }
        return f()
    }

    static var isChinese: Bool {
        if forceEnglish { return false }
        switch Config.shared.language {
        case "zh", "zh-Hans", "zh-Hant": return true
        case "en": return false
        default: return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") ?? false
        }
    }

    static func t(_ key: Key) -> String {
        isChinese ? zh[key] ?? en[key] ?? "" : en[key] ?? ""
    }

    static func t(_ key: Key, _ n: Int) -> String {
        String(format: t(key), n)
    }

    private static let en: [Key: String] = [
        .thinking: "Thinking", .streaming: "Replying", .reading: "Reading",
        .searching: "Searching", .editing: "Editing", .running: "Running",
        .browsing: "Browsing", .delegating: "Delegating", .callingTool: "Calling tool",
        .working: "Working", .permission: "Needs approval", .compacting: "Compacting",
        .toolFailed: "Tool failed", .done: "Done", .error: "Error",
        .rateLimited: "Rate limited", .authFailed: "Auth failed", .billing: "Billing issue",
        .maxOutput: "Output too long", .serverError: "Server error",
        .interrupted: "Interrupted", .steps: "%d steps", .sessions: "%d sessions",
        .subagents: "%d subagents", .claudeCode: "Claude Code", .codex: "Codex",
        .question: "Has a question", .idleState: "Idle", .allow: "Allow", .always: "Always allow",
        .deny: "Deny", .terminal: "In terminal", .submit: "Submit", .more: "+%d waiting",
        .fiveHour: "5h", .week: "Week", .resets: "resets %@", .noSessions: "No agent sessions",
        .next: "Next", .reply: "Reply", .edit: "Edit", .nothingYet: "—",
        .claudeUsageMissing: "Claude usage updates only while Claude Code runs in a terminal",
    ]

    private static let zh: [Key: String] = [
        .thinking: "思考中", .streaming: "回复中", .reading: "正在读取",
        .searching: "正在搜索", .editing: "正在编辑", .running: "正在执行",
        .browsing: "正在联网", .delegating: "子任务", .callingTool: "调用工具",
        .working: "工作中", .permission: "等你授权", .compacting: "整理上下文",
        .toolFailed: "工具失败", .done: "完成", .error: "出错了",
        .rateLimited: "被限流了", .authFailed: "认证失败", .billing: "账单问题",
        .maxOutput: "输出超长", .serverError: "服务端出错",
        .interrupted: "已中断", .steps: "%d 步", .sessions: "%d 个会话",
        .subagents: "%d 个子任务", .claudeCode: "Claude Code", .codex: "Codex",
        .question: "等你回答", .idleState: "空闲", .allow: "允许", .always: "总是允许",
        .deny: "拒绝", .terminal: "去终端", .submit: "提交", .more: "还有 %d 个在等",
        .fiveHour: "5 小时", .week: "本周", .resets: "%@ 后重置", .noSessions: "没有会话",
        .next: "下一题", .reply: "回复", .edit: "编辑", .nothingYet: "—",
        .claudeUsageMissing: "Claude 用量只在终端里运行 Claude Code 时更新",
    ]
}
