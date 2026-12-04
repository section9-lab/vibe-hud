import Foundation

extension SessionSource {
    fileprivate var activityRingOrder: Int {
        switch self {
        case .claude: 0
        case .codex: 1
        case .cursor: 2
        case .pi: 3
        case .opencode: 4
        case .workbuddy: 5
        }
    }
}

struct AgentActivitySummary: Equatable {
    struct Ring: Equatable {
        let source: SessionSource?
        let isActive: Bool
        let lastActivity: Date?
        /// Ring colour resolved when the summary was built; nil for the empty slots.
        let color: AgentRingColor?

        var hasGap: Bool {
            isActive
        }
    }

    let runningSessionCount: Int
    let activeSources: [SessionSource]
    let rings: [Ring]

    init(sessions: [SessionState], colors: [SessionSource: AgentRingColor] = [:]) {
        let groupedSessions = Dictionary(grouping: sessions, by: \.source)
        let activeSessions = sessions.filter(\.phase.isActive)

        let selectedRings = groupedSessions.map { source, sessions in
            let activeSourceSessions = sessions.filter(\.phase.isActive)
            let relevantSessions = activeSourceSessions.isEmpty ? sessions : activeSourceSessions
            return Ring(
                source: source,
                isActive: !activeSourceSessions.isEmpty,
                lastActivity: relevantSessions.map(\.lastActivity).max(),
                color: colors[source] ?? source.defaultRingColor
            )
        }
        .sorted { lhs, rhs in
            if lhs.isActive != rhs.isActive {
                return lhs.isActive
            }
            if lhs.lastActivity != rhs.lastActivity {
                return (lhs.lastActivity ?? .distantPast)
                    > (rhs.lastActivity ?? .distantPast)
            }
            return (lhs.source?.activityRingOrder ?? .max)
                < (rhs.source?.activityRingOrder ?? .max)
        }
        .prefix(3)

        var rings = selectedRings
            .sorted {
                ($0.source?.activityRingOrder ?? .max)
                    < ($1.source?.activityRingOrder ?? .max)
            }

        rings.append(
            contentsOf: repeatElement(
                Ring(source: nil, isActive: false, lastActivity: nil, color: nil),
                count: 3 - rings.count
            )
        )

        runningSessionCount = activeSessions.count
        activeSources = Array(Set(activeSessions.map(\.source)))
            .sorted { $0.activityRingOrder < $1.activityRingOrder }
        self.rings = rings
    }
}
