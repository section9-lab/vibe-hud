import Foundation
import Testing
@testable import vibe_hud

@Suite("WorkBuddy session monitoring")
struct WorkBuddySessionMonitorTests {
    @Test("Skips unchanged transcript reads and refreshes after appended data")
    func skipsUnchangedTranscriptReads() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let transcript = directory.appendingPathComponent("session.jsonl")
        try #"{"type":"message","role":"assistant","status":"completed","timestamp":1000,"message":{"usage":{}}}"#.write(
            to: transcript, atomically: true, encoding: .utf8
        )

        guard case .changed(let initialToken, let initialState) =
            WorkBuddyTranscriptState.readIfChanged(at: transcript, since: nil) else {
            Issue.record("Expected the first transcript read to return changed state")
            return
        }
        #expect(initialState?.status == "waiting_for_input")
        #expect(WorkBuddyTranscriptState.readIfChanged(at: transcript, since: initialToken) == .unchanged)

        let update = "\n" + #"{"type":"function_call","timestamp":2000}"#
        let handle = try FileHandle(forWritingTo: transcript)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(update.utf8))
        try handle.close()

        guard case .changed(let updatedToken, let updatedState) =
            WorkBuddyTranscriptState.readIfChanged(at: transcript, since: initialToken) else {
            Issue.record("Expected appended transcript data to invalidate the cached token")
            return
        }
        #expect(updatedToken != initialToken)
        #expect(updatedState?.status == "processing")
    }

    @Test("Restores both live WorkBuddy sessions while ignoring prewarm workers")
    func readsLiveSessions() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        try sessionFile(
            sessionId: "interactive-101",
            cwd: "/",
            pid: 101,
            at: directory.appendingPathComponent("main.json")
        )
        try sessionFile(
            sessionId: "task-202",
            cwd: "/tmp/workbuddy-task",
            pid: 202,
            at: directory.appendingPathComponent("task.json")
        )
        try sessionFile(
            sessionId: "prewarm-wb-pool-303",
            cwd: "/",
            pid: 303,
            at: directory.appendingPathComponent("prewarm.json")
        )
        try sessionFile(
            sessionId: "interactive-host-505",
            cwd: "/private/tmp/workbuddy-host-cli/__workbuddy_cli_host__-1-abc",
            pid: 505,
            at: directory.appendingPathComponent("host.json")
        )
        try sessionFile(
            sessionId: "stale-404",
            cwd: "/tmp/stale",
            pid: 404,
            at: directory.appendingPathComponent("stale.json")
        )

        let sessions = try WorkBuddySessionDirectory.sessions(
            at: directory,
            isProcessRunning: { $0 == 101 || $0 == 202 || $0 == 303 || $0 == 505 }
        )

        #expect(sessions == [
            WorkBuddySessionRecord(sessionId: "interactive-101", cwd: "/", pid: 101),
            WorkBuddySessionRecord(sessionId: "task-202", cwd: "/tmp/workbuddy-task", pid: 202),
        ])
    }

    private func sessionFile(sessionId: String, cwd: String, pid: Int, at url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "sessionId": sessionId,
            "cwd": cwd,
            "pid": pid,
        ])
        try data.write(to: url)
    }
}
