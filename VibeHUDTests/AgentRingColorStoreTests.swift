import Foundation
import Testing
@testable import vibe_hud

@Suite("Agent ring colour store")
@MainActor
struct AgentRingColorStoreTests {
    private func freshDefaults() -> UserDefaults {
        let name = "AgentRingColorStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("Starts from distinct brand presets")
    func startsFromPresets() {
        let store = AgentRingColorStore(defaults: freshDefaults())
        for source in SessionSource.allCases {
            #expect(store.color(for: source) == source.defaultRingColor)
        }
    }

    @Test("Refuses a colour another agent owns")
    func refusesConflicts() {
        let store = AgentRingColorStore(defaults: freshDefaults())
        #expect(store.set(.pink, for: .claude))
        #expect(store.color(for: .claude) == .pink)
        #expect(store.owner(of: .pink, excluding: .codex) == .claude)
        #expect(store.set(.pink, for: .codex) == false)
        #expect(store.color(for: .codex) == .codexBlue)
    }

    @Test("Persists selected colours")
    func persists() {
        let defaults = freshDefaults()
        let store = AgentRingColorStore(defaults: defaults)
        #expect(store.set(.amber, for: .pi))
        let reloaded = AgentRingColorStore(defaults: defaults)
        #expect(reloaded.color(for: .pi) == .amber)
    }

    @Test("Repairs duplicate or unknown stored colours")
    func repairsStoredDuplicates() {
        let defaults = freshDefaults()
        defaults.set(
            ["claude": "pink", "codex": "pink", "pi": "chartreuse"],
            forKey: AgentRingColorStore.storageKey
        )
        let store = AgentRingColorStore(defaults: defaults)
        #expect(store.color(for: .claude) == .pink)
        #expect(store.color(for: .codex) != .pink)
        #expect(store.color(for: .pi) == .piMint)
        let all = Set(SessionSource.allCases.map { store.color(for: $0) })
        #expect(all.count == SessionSource.allCases.count)
    }
}
