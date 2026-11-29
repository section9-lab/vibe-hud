import Foundation
import SQLite3

struct OpenCodeStoredMessage: Sendable {
    let id: String
    let createdAtMilliseconds: Int64
    let data: Data
    let parts: [Data]

    nonisolated init(id: String, createdAtMilliseconds: Int64, data: Data, parts: [Data]) {
        self.id = id
        self.createdAtMilliseconds = createdAtMilliseconds
        self.data = data
        self.parts = parts
    }
}

struct OpenCodeDatabaseSnapshot: Sendable {
    let title: String?
    let messages: [OpenCodeStoredMessage]

    nonisolated init(title: String?, messages: [OpenCodeStoredMessage]) {
        self.title = title
        self.messages = messages
    }
}

/// Cheap identity for one stored message: how many parts it has and when the newest part was written.
/// Reading these from the index costs nothing compared to loading the (potentially huge) JSON payloads.
struct OpenCodeMessageManifest: Sendable, Equatable {
    let id: String
    let createdAtMilliseconds: Int64
    let updatedAtMilliseconds: Int64
    let partCount: Int
    let latestPartUpdateMilliseconds: Int64

    nonisolated init(
        id: String,
        createdAtMilliseconds: Int64,
        updatedAtMilliseconds: Int64,
        partCount: Int,
        latestPartUpdateMilliseconds: Int64
    ) {
        self.id = id
        self.createdAtMilliseconds = createdAtMilliseconds
        self.updatedAtMilliseconds = updatedAtMilliseconds
        self.partCount = partCount
        self.latestPartUpdateMilliseconds = latestPartUpdateMilliseconds
    }
}

struct OpenCodeMessageManifestSnapshot: Sendable {
    let title: String?
    let messages: [OpenCodeMessageManifest]
    let tracksUpdates: Bool

    nonisolated init(title: String?, messages: [OpenCodeMessageManifest], tracksUpdates: Bool) {
        self.title = title
        self.messages = messages
        self.tracksUpdates = tracksUpdates
    }
}

struct OpenCodeStoredContent: Sendable {
    let data: Data
    let parts: [Data]

    nonisolated init(data: Data, parts: [Data]) {
        self.data = data
        self.parts = parts
    }
}

/// Cheap file-system token for SQLite writes, including changes that only touch the WAL.
struct OpenCodeDatabaseFileToken: Sendable, Equatable {
    let databaseModified: Date?
    let databaseSize: Int?
    let walModified: Date?
    let walSize: Int?

    nonisolated init(
        databaseModified: Date?, databaseSize: Int?, walModified: Date?, walSize: Int?
    ) {
        self.databaseModified = databaseModified
        self.databaseSize = databaseSize
        self.walModified = walModified
        self.walSize = walSize
    }
}

/// Reads a consistent snapshot without creating, migrating, or modifying OpenCode's database.
enum OpenCodeSessionDatabase {
    /// Maximum number of ids bound into one `IN (...)` clause per query.
    private nonisolated static let idBatchSize = 400

    nonisolated static func isDatabase(at path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 16)) == Data("SQLite format 3\0".utf8)
    }

    nonisolated static func fileToken(at path: String) -> OpenCodeDatabaseFileToken {
        let database = fileState(at: path)
        let wal = fileState(at: path + "-wal")
        return OpenCodeDatabaseFileToken(
            databaseModified: database?.modified,
            databaseSize: database?.size,
            walModified: wal?.modified,
            walSize: wal?.size
        )
    }

    private nonisolated static func fileState(at path: String) -> (modified: Date, size: Int)? {
        guard let values = try? URL(fileURLWithPath: path).resourceValues(
            forKeys: [.contentModificationDateKey, .fileSizeKey]
        ), let modified = values.contentModificationDate, let size = values.fileSize else { return nil }
        return (modified, size)
    }

    /// Builds the indexed manifest query. Correlated aggregates preserve message ordering
    /// through the session index and avoid SQLite's temporary GROUP BY / ORDER BY B-trees.
    nonisolated static func manifestQuery(
        partTracksUpdates: Bool, messageTracksUpdates: Bool
    ) -> String {
        let changeColumn = partTracksUpdates ? "time_updated" : "time_created"
        let messageChangeColumn = messageTracksUpdates ? "m.time_updated" : "m.time_created"
        return """
            SELECT m.id, m.time_created, \(messageChangeColumn),
                   (SELECT COUNT(p.id) FROM part p WHERE p.message_id = m.id),
                   COALESCE((SELECT MAX(p.\(changeColumn)) FROM part p WHERE p.message_id = m.id), 0)
            FROM message m
            WHERE m.session_id = ?
            ORDER BY m.time_created, m.id
            """
    }

    /// Read only the message identities and part counters for a session.
    ///
    /// This never touches the `part.data` / `message.data` columns, so it stays cheap even when the
    /// session holds megabytes of tool output. Callers use it to decide what needs re-parsing.
    nonisolated static func manifest(
        sessionId: String, at path: String
    ) throws -> OpenCodeMessageManifestSnapshot? {
        try withConnection(at: path) { connection in
            try readManifest(sessionId: sessionId, in: connection)
        }
    }

    /// Load the JSON payloads for specific messages only.
    nonisolated static func contents(
        sessionId: String, at path: String, messageIds: [String]
    ) throws -> [String: OpenCodeStoredContent] {
        guard !messageIds.isEmpty else { return [:] }
        return try withConnection(at: path) { connection in
            try readContents(sessionId: sessionId, messageIds: messageIds, in: connection)
        }
    }

    /// Full session read. Used for one-shot loads and as the oracle for incremental parsing.
    nonisolated static func snapshot(
        sessionId: String, at path: String
    ) throws -> OpenCodeDatabaseSnapshot? {
        try withConnection(at: path) { connection in
            guard let manifest = try readManifest(sessionId: sessionId, in: connection) else { return nil }
            let ids = manifest.messages.map(\.id)
            let contents = try readContents(sessionId: sessionId, messageIds: ids, in: connection)
            let messages = manifest.messages.compactMap { entry -> OpenCodeStoredMessage? in
                guard let content = contents[entry.id] else { return nil }
                return OpenCodeStoredMessage(
                    id: entry.id,
                    createdAtMilliseconds: entry.createdAtMilliseconds,
                    data: content.data,
                    parts: content.parts
                )
            }
            return OpenCodeDatabaseSnapshot(title: manifest.title, messages: messages)
        }
    }

    // MARK: - Snapshot Reads

    private nonisolated static func readManifest(
        sessionId: String, in connection: OpaquePointer
    ) throws -> OpenCodeMessageManifestSnapshot? {
        let session = try prepare("SELECT title FROM session WHERE id = ?", sessionId: sessionId, in: connection)
        defer { sqlite3_finalize(session) }
        let sessionResult = sqlite3_step(session)
        if sessionResult == SQLITE_DONE { return nil }
        guard sessionResult == SQLITE_ROW else { throw failure(in: connection) }
        let title = string(session, column: 0)

        // `part.time_updated` exists in current OpenCode schemas; older databases only carry
        // `time_created`, which still detects appended parts (the trailing message is always
        // re-read, so streamed in-place writes are covered either way).
        let partTracksUpdates = try columnExists("part", column: "time_updated", in: connection)
        let messageTracksUpdates = try columnExists("message", column: "time_updated", in: connection)
        let query = try prepare(
            OpenCodeSessionDatabase.manifestQuery(
                partTracksUpdates: partTracksUpdates,
                messageTracksUpdates: messageTracksUpdates
            ),
            sessionId: sessionId,
            in: connection
        )
        defer { sqlite3_finalize(query) }

        var messages: [OpenCodeMessageManifest] = []
        while true {
            let step = sqlite3_step(query)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw failure(in: connection) }
            guard let id = string(query, column: 0) else { continue }
            messages.append(OpenCodeMessageManifest(
                id: id,
                createdAtMilliseconds: sqlite3_column_int64(query, 1),
                updatedAtMilliseconds: sqlite3_column_int64(query, 2),
                partCount: Int(sqlite3_column_int64(query, 3)),
                latestPartUpdateMilliseconds: sqlite3_column_int64(query, 4)
            ))
        }
        return OpenCodeMessageManifestSnapshot(
            title: title,
            messages: messages,
            tracksUpdates: partTracksUpdates && messageTracksUpdates
        )
    }

    private nonisolated static func readContents(
        sessionId: String, messageIds: [String], in connection: OpaquePointer
    ) throws -> [String: OpenCodeStoredContent] {
        var payloads: [String: Data] = [:]
        var parts: [String: [Data]] = [:]

        for batch in batches(of: messageIds) {
            try readMessages(batch, sessionId: sessionId, connection: connection, into: &payloads)
            try readParts(batch, sessionId: sessionId, connection: connection, into: &parts)
        }

        var contents: [String: OpenCodeStoredContent] = [:]
        for id in messageIds {
            guard let data = payloads[id] else { continue }
            contents[id] = OpenCodeStoredContent(data: data, parts: parts[id] ?? [])
        }
        return contents
    }

    // MARK: - SQL Helpers

    private nonisolated static func withConnection<T>(
        at path: String, _ body: (OpaquePointer) throws -> T
    ) throws -> T {
        var connection: OpaquePointer?
        let result = sqlite3_open_v2(path, &connection, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil)
        guard result == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw DatabaseError.operationFailed("Unable to open OpenCode session database")
        }
        defer { sqlite3_close(connection) }
        sqlite3_busy_timeout(connection, 250)
        try execute("BEGIN", in: connection)
        defer { sqlite3_exec(connection, "ROLLBACK", nil, nil, nil) }
        return try body(connection)
    }

    private nonisolated static func batches(of ids: [String]) -> [[String]] {
        var batches: [[String]] = []
        batches.reserveCapacity((ids.count + idBatchSize - 1) / idBatchSize)
        var index = 0
        while index < ids.count {
            let end = min(index + idBatchSize, ids.count)
            batches.append(Array(ids[index..<end]))
            index = end
        }
        return batches
    }

    private nonisolated static func readMessages(
        _ ids: [String], sessionId: String, connection: OpaquePointer, into payloads: inout [String: Data]
    ) throws {
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let query = try prepareInList(
            "SELECT id, data FROM message WHERE id IN (\(placeholders)) AND session_id = ?",
            ids: ids,
            sessionId: sessionId,
            in: connection
        )
        defer { sqlite3_finalize(query) }
        while true {
            let step = sqlite3_step(query)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw failure(in: connection) }
            if let id = string(query, column: 0), let json = string(query, column: 1) {
                payloads[id] = Data(json.utf8)
            }
        }
    }

    private nonisolated static func readParts(
        _ ids: [String], sessionId: String, connection: OpaquePointer, into parts: inout [String: [Data]]
    ) throws {
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let query = try prepareInList(
            """
            SELECT message_id, data FROM part
            WHERE message_id IN (\(placeholders)) AND session_id = ?
            ORDER BY message_id, time_created, id
            """,
            ids: ids,
            sessionId: sessionId,
            in: connection
        )
        defer { sqlite3_finalize(query) }
        while true {
            let step = sqlite3_step(query)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw failure(in: connection) }
            if let messageId = string(query, column: 0), let json = string(query, column: 1) {
                parts[messageId, default: []].append(Data(json.utf8))
            }
        }
    }

    private nonisolated static func prepare(
        _ query: String, sessionId: String, in connection: OpaquePointer
    ) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(connection, query, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw failure(in: connection)
        }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(statement, 1, sessionId, -1, transient) == SQLITE_OK else {
            sqlite3_finalize(statement)
            throw failure(in: connection)
        }
        return statement
    }

    private nonisolated static func prepareInList(
        _ query: String, ids: [String], sessionId: String, in connection: OpaquePointer
    ) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(connection, query, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw failure(in: connection)
        }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        var bound = true
        for (offset, id) in ids.enumerated() {
            bound = bound && sqlite3_bind_text(statement, Int32(offset + 1), id, -1, transient) == SQLITE_OK
        }
        bound = bound && sqlite3_bind_text(statement, Int32(ids.count + 1), sessionId, -1, transient) == SQLITE_OK
        guard bound else {
            sqlite3_finalize(statement)
            throw failure(in: connection)
        }
        return statement
    }

    private nonisolated static func columnExists(
        _ table: String, column: String, in connection: OpaquePointer
    ) throws -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(connection, "PRAGMA table_info(\(table))", -1, &statement, nil) == SQLITE_OK,
              let statement else {
            throw failure(in: connection)
        }
        defer { sqlite3_finalize(statement) }
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { return false }
            guard step == SQLITE_ROW else { throw failure(in: connection) }
            if string(statement, column: 1) == column { return true }
        }
    }

    private nonisolated static func execute(_ query: String, in connection: OpaquePointer) throws {
        guard sqlite3_exec(connection, query, nil, nil, nil) == SQLITE_OK else {
            throw failure(in: connection)
        }
    }

    private nonisolated static func string(_ statement: OpaquePointer, column: Int32) -> String? {
        sqlite3_column_text(statement, column).map { String(cString: $0) }
    }

    private nonisolated static func failure(in connection: OpaquePointer) -> DatabaseError {
        .operationFailed(String(cString: sqlite3_errmsg(connection)))
    }

    private enum DatabaseError: Error {
        case operationFailed(String)
    }
}
