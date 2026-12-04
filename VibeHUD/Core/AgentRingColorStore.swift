//
//  AgentRingColorStore.swift
//  VibeHUD
//
//  Persists one exclusive ring colour per agent.
//

import Combine
import Foundation

/// Remembers which notch-ring colour each agent owns.
///
/// Colours are exclusive: the picker disables colours another agent already holds,
/// and `set(_:for:)` refuses them as well, so even hand-edited defaults cannot end
/// up drawing two agents in the same colour.
@MainActor
final class AgentRingColorStore: ObservableObject {
    static let shared = AgentRingColorStore()
    nonisolated static let storageKey = "agentRingColors"

    @Published private(set) var colors: [SessionSource: AgentRingColor] = [:]

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.colors = Self.resolvedColors(from: defaults)
    }

    func color(for source: SessionSource) -> AgentRingColor {
        colors[source] ?? source.defaultRingColor
    }

    /// The agent that already holds `color`, ignoring `source` itself.
    func owner(of color: AgentRingColor, excluding source: SessionSource) -> SessionSource? {
        colors.first { $0.key != source && $0.value == color }?.key
    }

    /// Assigns `color` to `source` unless another agent owns it.
    /// - Returns: `true` when the colour is now in place (including when it already was).
    @discardableResult
    func set(_ newColor: AgentRingColor, for source: SessionSource) -> Bool {
        guard color(for: source) != newColor else { return true }
        guard owner(of: newColor, excluding: source) == nil else { return false }

        colors[source] = newColor
        persist()
        return true
    }

    private func persist() {
        let stored = Dictionary(uniqueKeysWithValues: colors.map { ($0.key.rawValue, $0.value.rawValue) })
        defaults.set(stored, forKey: Self.storageKey)
    }

    private static func resolvedColors(from defaults: UserDefaults) -> [SessionSource: AgentRingColor] {
        let stored = defaults.dictionary(forKey: storageKey) as? [String: String] ?? [:]
        var resolved: [SessionSource: AgentRingColor] = [:]
        var taken: Set<AgentRingColor> = []

        for source in SessionSource.allCases {
            if let raw = stored[source.rawValue],
               let color = AgentRingColor(rawValue: raw),
               !taken.contains(color) {
                resolved[source] = color
                taken.insert(color)
                continue
            }

            // Missing, unknown, or already claimed: use the brand preset, or the
            // first free colour when the preset is taken.
            let preset = source.defaultRingColor
            if !taken.contains(preset) {
                resolved[source] = preset
                taken.insert(preset)
            } else if let free = AgentRingColor.allCases.first(where: { !taken.contains($0) }) {
                resolved[source] = free
                taken.insert(free)
            }
        }

        return resolved
    }
}
