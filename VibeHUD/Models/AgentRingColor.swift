//
//  AgentRingColor.swift
//  VibeHUD
//
//  The fixed palette an agent can use for its notch ring.
//

import SwiftUI

/// Ring colours available to agents. The first six are the brand presets each
/// agent starts with; the rest exist so every agent can still hold a distinct
/// colour after the user starts swapping them.
enum AgentRingColor: String, CaseIterable, Identifiable, Sendable {
    case claudeOrange
    case codexBlue
    case cursorPurple
    case piMint
    case opencodeWhite
    case workBuddyGreen
    case coralRed
    case amber
    case pink
    case sky

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claudeOrange: "Claude orange"
        case .codexBlue: "Codex blue"
        case .cursorPurple: "Cursor purple"
        case .piMint: "Pi mint"
        case .opencodeWhite: "OpenCode white"
        case .workBuddyGreen: "WorkBuddy green"
        case .coralRed: "Coral red"
        case .amber: "Amber"
        case .pink: "Pink"
        case .sky: "Sky"
        }
    }

    var rgb: UInt32 {
        switch self {
        case .claudeOrange: 0xD97757
        case .codexBlue: 0x7A9DFF
        case .cursorPurple: 0xA78BFA
        case .piMint: 0x5EEAD4
        case .opencodeWhite: 0xFFFFFF
        case .workBuddyGreen: 0x22C55E
        case .coralRed: 0xE5484D
        case .amber: 0xE8B84B
        case .pink: 0xE36BA4
        case .sky: 0x4CC9F0
        }
    }

    var color: Color {
        Color(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

extension SessionSource {
    /// Brand preset an agent starts with; also the colour it falls back to when
    /// its saved choice is missing or clashes with another agent.
    var defaultRingColor: AgentRingColor {
        switch self {
        case .claude: .claudeOrange
        case .codex: .codexBlue
        case .cursor: .cursorPurple
        case .pi: .piMint
        case .opencode: .opencodeWhite
        case .workbuddy: .workBuddyGreen
        }
    }
}
