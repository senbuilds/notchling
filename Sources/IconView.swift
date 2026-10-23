// State icon: SF Symbols with the system's own symbol effects, so the island
// animates the way Apple's does (variable-colour waveform, pulsing hand, …).

import AppKit

@MainActor
final class IconView: NSImageView {
    private var shownPhase: Phase = .idle
    private var shownColor: NSColor = .clear

    override init(frame: NSRect) {
        super.init(frame: frame)
        imageScaling = .scaleNone
        imageAlignment = .alignCenter
    }
    required init?(coder: NSCoder) { fatalError() }

    static func symbol(for phase: Phase) -> String? {
        switch phase {
        case .idle:              return nil
        case .working:           return "sparkles"
        case .streaming:         return "ellipsis"
        case .tool, .subagent:   return "waveform"
        case .compacting:        return "arrow.triangle.2.circlepath"
        case .permission:        return "hand.raised.fill"
        case .question:          return "questionmark.bubble.fill"
        case .failed, .error:    return "exclamationmark.triangle.fill"
        case .done:              return "checkmark.circle.fill"
        }
    }

    func show(phase: Phase, color: NSColor) {
        guard phase != shownPhase || color != shownColor else { return }
        shownPhase = phase
        shownColor = color
        removeAllSymbolEffects()

        guard let name = Self.symbol(for: phase) else { image = nil; return }
        let cfg = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(cfg)
        contentTintColor = color

        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        switch phase {
        case .working, .compacting:
            addSymbolEffect(.pulse, options: .repeating)
        case .streaming:
            if #available(macOS 15.0, *) {
                addSymbolEffect(.breathe, options: .repeating)
            } else {
                addSymbolEffect(.pulse, options: .repeating)
            }
        case .tool, .subagent:
            // variableColor dims the idle bars to near-invisible on black;
            // breathing keeps the whole glyph at full strength.
            if #available(macOS 15.0, *) {
                addSymbolEffect(.breathe, options: .repeating)
            } else {
                addSymbolEffect(.pulse, options: .repeating)
            }
        case .permission, .question:
            addSymbolEffect(.pulse.byLayer, options: .repeating)
        case .failed, .error:
            addSymbolEffect(.bounce, options: .nonRepeating)
        case .done:
            addSymbolEffect(.bounce.up, options: .nonRepeating)
        case .idle:
            break
        }
    }
}
