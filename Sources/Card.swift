// The card that grows out of the capsule: a pending approval or question when
// an agent is waiting on you, otherwise every session and the plan usage.
//
// SwiftUI inside the Core Animation plate: the plate (IslandView) still owns
// the shape and its spring; this view only draws what sits on it. Same rules
// as the capsule — white text at a few fixed alphas, colour only on state.

import AppKit
import SwiftUI

@MainActor
final class CardModel: ObservableObject {
    @Published var rows: [SessionRow] = []
    @Published var asks: [PendingAsk] = []
    @Published var claude = PlanUsage()
    @Published var codex = PlanUsage()
    @Published var grok = PlanUsage()
    @Published var now = Date()
    /// Hovering one island shape shows that one session only (nil = all).
    @Published var focus: String?
    /// The card is on screen. Looping animations run only then: a hidden
    /// SwiftUI card animating forever kept the main thread re-laying it out
    /// every frame (12–15 % CPU, laggy hover).
    @Published var visible = false

    /// Clicked answers vanish at once; the hook deletes the file a beat later.
    private var answered: Set<String> = []

    // Question stepping lives here, not in @State: the card is measured by a
    // second, off-screen copy of the view, and both must show the same step.
    @Published var qIndex = 0
    @Published var qAnswers: [String: String] = [:]
    @Published var qPicked: Set<String> = []
    private var qFor = ""

    /// Height the card actually laid out at; the plate follows it.
    var height: CGFloat = 0
    var onHeight: (() -> Void)?

    var onOpenSession: ((SessionRow) -> Void)?
    var onAnswered: (() -> Void)?

    func setAsks(_ a: [PendingAsk]) {
        answered.formIntersection(a.map(\.id))
        let visible = a.filter { !answered.contains($0.id) }
        if visible != asks { asks = visible }
        if let first = asks.first?.id, first != qFor {
            qFor = first
            qIndex = 0
            qAnswers = [:]
            qPicked = []
        }
    }

    func answer(_ ask: PendingAsk, _ decision: String, answers: [String: String] = [:]) {
        ask.reply(decision, answers: answers)
        answered.insert(ask.id)
        asks.removeAll { $0.id == ask.id }
        onAnswered?()
    }

    var hasUsage: Bool { Config.shared.showUsage && !(claude.isEmpty && codex.isEmpty && grok.isEmpty) }
    var hasContent: Bool { !asks.isEmpty || !rows.isEmpty || hasUsage }
}

// MARK: - Style

private enum S {
    static let width: CGFloat = 392
    static func ink(_ a: Double) -> Color { Color.white.opacity(a) }
    static let title  = Font.system(size: 12, weight: .semibold)
    static let body   = Font.system(size: 11.5)
    static let small  = Font.system(size: 10.5, weight: .medium)
    static let mono   = Font.system(size: 11, design: .monospaced)
    static let digits = Font.system(size: 11, weight: .medium).monospacedDigit()
}

@MainActor private func agentName(_ a: String) -> String {
    switch a {
    case "codex": return L10n.t(.codex)
    case "grok":  return "Grok Bot"
    default:      return L10n.t(.claudeCode)
    }
}

private func clock(_ secs: Int) -> String { String(format: "%d:%02d", secs / 60, secs % 60) }

/// "2:13" under an hour, "3h", "2d" beyond — how long until a window resets.
private func until(_ d: Date, now: Date) -> String {
    let s = max(0, Int(d.timeIntervalSince(now)))
    if s < 3600 { return clock(s) }
    if s < 48 * 3600 { return "\(s / 3600)h\(s % 3600 / 60 > 0 ? String(format: "%02d", s % 3600 / 60) : "")" }
    return "\(s / 86400)d"
}

/// Agent replies are Markdown; a few lines of plain text read better here.
private func plain(_ md: String) -> String {
    md.components(separatedBy: .newlines)
        .map { line -> String in
            var l = line.trimmingCharacters(in: .whitespaces)
            while l.hasPrefix("#") { l.removeFirst() }
            if l.hasPrefix("- ") || l.hasPrefix("* ") { l = "· " + l.dropFirst(2) }
            return l.replacingOccurrences(of: "**", with: "")
                    .replacingOccurrences(of: "`", with: "")
                    .trimmingCharacters(in: .whitespaces)
        }
        .filter { !$0.isEmpty && $0 != "---" && !$0.hasPrefix("|-") }
        .joined(separator: "\n")
}

private struct Pill: View {
    let title: String
    var primary = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(primary ? Color.black : S.ink(0.92))
                .padding(.horizontal, 13)
                .frame(height: 26)
                .background(Capsule().fill(primary ? S.ink(hover ? 1 : 0.9) : S.ink(hover ? 0.2 : 0.12)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct TextLink: View {
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(S.small).foregroundStyle(S.ink(hover ? 0.8 : 0.45))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Card

struct CardView: View {
    @ObservedObject var model: CardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let ask = model.asks.first {
                switch ask.kind {
                case .permission: PermissionCard(ask: ask, waiting: model.asks.count - 1, model: model)
                case .question:   QuestionCard(ask: ask, waiting: model.asks.count - 1, model: model)
                }
            } else if let id = model.focus, let row = model.rows.first(where: { $0.id == id }) {
                SessionRowView(row: row, now: model.now, full: true) { model.onOpenSession?(row) }
                // Only this session's own agent: a Claude card never shows Codex's plan.
                if Config.shared.showUsage {
                    Rectangle().fill(S.ink(0.08)).frame(height: 1)
                    UsageView(model: model, only: row.agent)
                }
            } else {
                SessionList(model: model)
                if model.hasUsage {
                    Rectangle().fill(S.ink(0.08)).frame(height: 1)
                    UsageView(model: model)
                }
            }
        }
        .frame(width: S.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        // Report the real height and pin to the top of a taller host: measuring
        // a SwiftUI view from outside (fittingSize, a twin's sizeThatFits) was
        // off by tens of points either way once text wrapped.
        .background(GeometryReader { g in
            Color.clear.preference(key: CardHeight.self, value: g.size.height)
        })
        .onPreferenceChange(CardHeight.self) { h in
            MainActor.assumeIsolated {
                guard abs(h - model.height) > 0.5 else { return }
                model.height = h
                model.onHeight?()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.cardVisible, model.visible)
    }

    static let width = S.width
}

private struct CardHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: Header shared by the two request cards

private struct AskHeader: View {
    let symbol: String
    let title: String
    let ask: PendingAsk
    let waiting: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(nsColor: Theme.current.permission))
            Text(title).font(S.title).foregroundStyle(S.ink(0.92))
            Text([ask.project, agentName(ask.agent)].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(S.small).foregroundStyle(S.ink(0.45)).lineLimit(1)
            Spacer(minLength: 8)
            if waiting > 0 {
                Text(L10n.t(.more, waiting)).font(S.small).foregroundStyle(S.ink(0.45))
            }
        }
    }
}

// MARK: Permission

private struct PermissionCard: View {
    let ask: PendingAsk
    let waiting: Int
    let model: CardModel

    private var toolTitle: String {
        if ask.tool.hasPrefix("mcp__") {
            return ask.tool.dropFirst(5).split(separator: "_", omittingEmptySubsequences: true)
                .joined(separator: " ")
        }
        return ask.tool
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            AskHeader(symbol: "hand.raised.fill", title: toolTitle, ask: ask, waiting: waiting)
            if !ask.purpose.isEmpty, ask.purpose != ask.subject {
                Text(ask.purpose).font(S.body).foregroundStyle(S.ink(0.6)).lineLimit(2)
            }
            if !ask.subject.isEmpty {
                Text(ask.subject)
                    .font(S.mono).foregroundStyle(S.ink(0.88))
                    .lineLimit(6).truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9).fill(S.ink(0.07)))
            }
            HStack(spacing: 8) {
                TextLink(title: L10n.t(.terminal)) { model.answer(ask, "terminal") }
                Spacer()
                Pill(title: L10n.t(.deny)) { model.answer(ask, "deny") }
                if ask.always { Pill(title: L10n.t(.always)) { model.answer(ask, "always") } }
                Pill(title: L10n.t(.allow), primary: true) { model.answer(ask, "allow") }
            }
            .padding(.top, 1)
        }
    }
}

// MARK: Question (AskUserQuestion)

private struct QuestionCard: View {
    let ask: PendingAsk
    let waiting: Int
    @ObservedObject var model: CardModel

    private var index: Int { model.qIndex }
    private var picked: Set<String> { model.qPicked }

    var body: some View {
        let qs = ask.questions
        if qs.isEmpty {
            EmptyView()
        } else {
            let q = qs[min(index, qs.count - 1)]
            VStack(alignment: .leading, spacing: 9) {
                AskHeader(symbol: "questionmark.bubble.fill",
                          title: q.header.isEmpty ? L10n.t(.question) : q.header,
                          ask: ask, waiting: waiting)
                HStack(alignment: .firstTextBaseline) {
                    Text(q.question).font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(S.ink(0.92)).lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                    if qs.count > 1 {
                        Spacer(minLength: 6)
                        Text("\(index + 1)/\(qs.count)").font(S.digits).foregroundStyle(S.ink(0.4))
                    }
                }
                VStack(spacing: 5) {
                    ForEach(Array(q.options.enumerated()), id: \.offset) { _, opt in
                        OptionRow(option: opt, multi: q.multiSelect, on: picked.contains(opt.label)) {
                            if q.multiSelect {
                                if picked.contains(opt.label) { model.qPicked.remove(opt.label) }
                                else { model.qPicked.insert(opt.label) }
                            } else {
                                commit(q, [opt.label], total: qs.count)
                            }
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextLink(title: L10n.t(.terminal)) { model.answer(ask, "terminal") }
                    Spacer()
                    if q.multiSelect {
                        Pill(title: index + 1 < qs.count ? L10n.t(.next) : L10n.t(.submit), primary: true) {
                            // keep the options' order, not the click order
                            let labels = q.options.map(\.label).filter { picked.contains($0) }
                            if !labels.isEmpty { commit(q, labels, total: qs.count) }
                        }
                        .opacity(picked.isEmpty ? 0.4 : 1)
                    }
                }
            }
        }
    }

    private func commit(_ q: AskQuestion, _ labels: [String], total: Int) {
        model.qAnswers[q.question] = labels.joined(separator: ", ")
        model.qPicked = []
        if index + 1 < total {
            model.qIndex += 1
        } else {
            model.answer(ask, "answer", answers: model.qAnswers)
        }
    }
}

private struct OptionRow: View {
    let option: AskQuestion.Option
    let multi: Bool
    let on: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 8) {
                if multi {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 12))
                        .foregroundStyle(on ? Color(nsColor: Theme.current.done) : S.ink(0.4))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.label).font(.system(size: 12, weight: .medium)).foregroundStyle(S.ink(0.92))
                    if !option.description.isEmpty {
                        Text(option.description).font(S.small).foregroundStyle(S.ink(0.5)).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(S.ink(hover || on ? 0.13 : 0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Sessions

private struct SessionList: View {
    @ObservedObject var model: CardModel

    var body: some View {
        if model.rows.isEmpty {
            Text(L10n.t(.noSessions)).font(S.body).foregroundStyle(S.ink(0.45))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(model.rows.prefix(5)) { row in
                    SessionRowView(row: row, now: model.now) { model.onOpenSession?(row) }
                }
            }
        }
    }
}

private struct SessionRowView: View {
    let row: SessionRow
    let now: Date
    /// One session on its own: no line limits, and what it was asked as well.
    var full = false
    let action: () -> Void
    @State private var hover = false

    private var active: Bool { row.phase != .idle && row.phase != .done }

    private var time: String {
        if active, row.started > 0 { return clock(max(0, Int(now.timeIntervalSince1970 - row.started))) }
        if row.phase == .done, row.elapsed > 0 { return clock(Int(row.elapsed)) }
        return ""
    }

    /// Working: what it is doing right now. Finished: what it said.
    private var secondLine: (String, Bool)? {
        if active, !row.detail.isEmpty { return (row.detail, true) }
        let r = plain(row.reply)
        if !r.isEmpty { return (r, false) }
        if !row.prompt.isEmpty { return (row.prompt, false) }
        return nil
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Circle().fill(Color(nsColor: row.accent)).frame(width: 6, height: 6)
                    Text(!row.title.isEmpty ? row.title : row.project.isEmpty ? L10n.t(.nothingYet) : row.project)
                        .font(S.title).foregroundStyle(S.ink(0.92)).lineLimit(1)
                    Text([row.title.isEmpty ? "" : row.project, agentName(row.agent)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(S.small).foregroundStyle(S.ink(0.38)).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(row.label).font(S.small)
                        .foregroundStyle(active || row.phase == .done ? Color(nsColor: row.accent) : S.ink(0.4))
                        .modifier(Shimmer(on: active))
                    if !time.isEmpty {
                        Text(time).font(S.digits).foregroundStyle(S.ink(0.5))
                    }
                }
                if full, !row.prompt.isEmpty, secondLine?.0 != row.prompt {
                    Text(row.prompt)
                        .font(S.body).foregroundStyle(S.ink(0.85))
                        .lineLimit(2).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 13)
                }
                if let (text, mono) = secondLine {
                    Text(text)
                        .font(mono ? S.mono : S.body)
                        .foregroundStyle(S.ink(mono ? 0.5 : 0.62))
                        .lineLimit(mono ? (full ? 2 : 1) : (full ? 6 : 3)).truncationMode(mono ? .middle : .tail)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 13)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9).fill(S.ink(hover ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .padding(.horizontal, -8)
    }
}

/// A band of light sweeping across the label while the session works — the
/// "Thinking" shimmer of the dot-matrix badge.
private struct CardVisibleKey: EnvironmentKey {
    static let defaultValue = false
}
extension EnvironmentValues {
    var cardVisible: Bool {
        get { self[CardVisibleKey.self] }
        set { self[CardVisibleKey.self] = newValue }
    }
}

private struct Shimmer: ViewModifier {
    let on: Bool
    @Environment(\.cardVisible) private var visible
    @State private var x: CGFloat = -1

    func body(content: Content) -> some View {
        if on, visible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            content
                .overlay(
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, .white.opacity(0.75), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.6)
                            .offset(x: x * g.size.width * 1.3 + g.size.width * 0.2)
                            .blendMode(.plusLighter)
                    }
                    .mask(content)
                    .allowsHitTesting(false)
                )
                .onAppear {
                    x = -1
                    withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { x = 1 }
                }
        } else {
            content
        }
    }
}

// MARK: - Plan usage

private struct UsageView: View {
    @ObservedObject var model: CardModel
    /// "claude" / "codex": that agent's plan only; nil: every plan we have.
    var only: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if only == nil || only == "claude" {
                if !model.claude.isEmpty {
                    UsageLine(name: "Claude", usage: model.claude, now: model.now)
                } else if only == "claude" {
                    // The Claude app's sessions never run statusLine, the only
                    // place Claude Code hands out its plan usage.
                    Text(L10n.t(.claudeUsageMissing)).font(S.small).foregroundStyle(S.ink(0.38))
                }
            }
            if only == nil || only == "codex" {
                if !model.codex.isEmpty { UsageLine(name: "Codex", usage: model.codex, now: model.now) }
            }
            if only == nil || only == "grok" {
                if !model.grok.isEmpty { UsageLine(name: "Grok", usage: model.grok, now: model.now) }
            }
        }
    }
}

private struct UsageLine: View {
    let name: String
    let usage: PlanUsage
    let now: Date

    var body: some View {
        HStack(spacing: 0) {
            Text(name).font(S.small).foregroundStyle(S.ink(0.6))
                .lineLimit(1).fixedSize()
                .frame(width: 50, alignment: .leading)
            Gauge(caption: L10n.t(.fiveHour), window: usage.fiveHour, now: now)
            Spacer(minLength: 14)
            Gauge(caption: L10n.t(.week), window: usage.week, now: now)
        }
    }
}

private struct Gauge: View {
    let caption: String
    let window: PlanWindow?
    let now: Date

    private var color: Color {
        guard let u = window?.used else { return S.ink(0.3) }
        if u >= 90 { return Color(nsColor: Theme.current.error) }
        if u >= 70 { return Color(nsColor: Theme.current.editing) }
        return S.ink(0.75)
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(caption).font(S.small).foregroundStyle(S.ink(0.4))
                .lineLimit(1).fixedSize()
            ZStack(alignment: .leading) {
                Capsule().fill(S.ink(0.12))
                Capsule().fill(color)
                    .frame(width: 44 * CGFloat(min(100, max(0, window?.used ?? 0))) / 100)
            }
            .frame(width: 44, height: 4)
            Text(window.map { "\(Int($0.used.rounded()))%" } ?? L10n.t(.nothingYet))
                .font(S.digits).foregroundStyle(S.ink(0.8))
                .lineLimit(1).fixedSize()
                .frame(width: 32, alignment: .trailing)
            Text(window.map { until($0.resetsAt, now: now) } ?? "")
                .font(S.digits).foregroundStyle(S.ink(0.35))
                .lineLimit(1).fixedSize()
                .frame(width: 34, alignment: .leading)
        }
    }
}

// MARK: - Hosting

/// A non-activating panel never becomes key; take the first click anyway.
final class CardHostingView: NSHostingView<CardView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
