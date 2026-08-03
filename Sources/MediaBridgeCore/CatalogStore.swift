import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public actor CatalogStore {
    // FULLMUTEX protects SQLite during initialization/deinitialization; all public
    // database operations are still serialized by this actor.
    nonisolated(unsafe) private var database: OpaquePointer?
    public let databaseURL: URL

    public init(databaseURL: URL) throws {
        self.databaseURL = databaseURL
        try FileManager.default.createDirectory(
            at: databaseURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        guard sqlite3_open_v2(
            databaseURL.path,
            &database,
            SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK else {
            throw MediaBridgeError.database("无法打开 \(databaseURL.path)")
        }
        try execute("PRAGMA journal_mode=WAL;")
        try execute("PRAGMA foreign_keys=ON;")
        try execute("PRAGMA synchronous=FULL;")
        try migrate()
    }

    deinit {
        if let database { sqlite3_close(database) }
    }

    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("MediaBridge", isDirectory: true)
            .appendingPathComponent("catalog.sqlite")
    }

    public func save(job: CopyJob) throws {
        let sql = """
        INSERT INTO copy_job (
          id, project_name, source_path, destination_paths, status, created_at,
          started_at, completed_at, total_bytes, copied_bytes, verified_bytes,
          committed_bytes, total_files, copied_files, verified_files,
          current_relative_path, throughput, warning_count, error_message,
          audit_head_hash, policy_json, workflow_id, workflow_version
        ) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET
          project_name=excluded.project_name, source_path=excluded.source_path,
          destination_paths=excluded.destination_paths, status=excluded.status,
          started_at=excluded.started_at, completed_at=excluded.completed_at,
          total_bytes=excluded.total_bytes, copied_bytes=excluded.copied_bytes,
          verified_bytes=excluded.verified_bytes, committed_bytes=excluded.committed_bytes,
          total_files=excluded.total_files, copied_files=excluded.copied_files,
          verified_files=excluded.verified_files,
          current_relative_path=excluded.current_relative_path,
          throughput=excluded.throughput, warning_count=excluded.warning_count,
          error_message=excluded.error_message, audit_head_hash=excluded.audit_head_hash;
        """
        let destinations = try json(job.destinationPaths)
        let policy = try json(job.policy)
        try withStatement(sql) { statement in
            bind(job.id.uuidString, at: 1, to: statement)
            bind(job.projectName, at: 2, to: statement)
            bind(job.sourcePath, at: 3, to: statement)
            bind(destinations, at: 4, to: statement)
            bind(job.status.rawValue, at: 5, to: statement)
            bind(job.createdAt.timeIntervalSince1970, at: 6, to: statement)
            bind(job.startedAt?.timeIntervalSince1970, at: 7, to: statement)
            bind(job.completedAt?.timeIntervalSince1970, at: 8, to: statement)
            bind(job.totalBytes, at: 9, to: statement)
            bind(job.copiedBytes, at: 10, to: statement)
            bind(job.verifiedBytes, at: 11, to: statement)
            bind(job.committedBytes, at: 12, to: statement)
            bind(Int64(job.totalFiles), at: 13, to: statement)
            bind(Int64(job.copiedFiles), at: 14, to: statement)
            bind(Int64(job.verifiedFiles), at: 15, to: statement)
            bind(job.currentRelativePath, at: 16, to: statement)
            bind(job.throughputBytesPerSecond, at: 17, to: statement)
            bind(Int64(job.warningCount), at: 18, to: statement)
            bind(job.errorMessage, at: 19, to: statement)
            bind(job.auditHeadHash, at: 20, to: statement)
            bind(policy, at: 21, to: statement)
            bind(job.workflowID, at: 22, to: statement)
            bind(Int64(job.workflowVersion), at: 23, to: statement)
            try step(statement)
        }
    }

    public func save(transfer: TransferRecord) throws {
        let sql = """
        INSERT INTO file_transfer (
          id, job_id, relative_path, destination_path, size, phase,
          source_checksums_json, destination_checksums_json, completed_at, error_message
        ) VALUES (?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET phase=excluded.phase,
          source_checksums_json=excluded.source_checksums_json,
          destination_checksums_json=excluded.destination_checksums_json,
          completed_at=excluded.completed_at, error_message=excluded.error_message;
        """
        try withStatement(sql) { statement in
            bind(transfer.id.uuidString, at: 1, to: statement)
            bind(transfer.jobID.uuidString, at: 2, to: statement)
            bind(transfer.relativePath, at: 3, to: statement)
            bind(transfer.destinationPath, at: 4, to: statement)
            bind(transfer.size, at: 5, to: statement)
            bind(transfer.phase.rawValue, at: 6, to: statement)
            bind(try transfer.sourceChecksums.map(json), at: 7, to: statement)
            bind(try transfer.destinationChecksums.map(json), at: 8, to: statement)
            bind(transfer.completedAt?.timeIntervalSince1970, at: 9, to: statement)
            bind(transfer.errorMessage, at: 10, to: statement)
            try step(statement)
        }
    }

    public func save(asset: MediaAsset) throws {
        let sql = """
        INSERT INTO media_asset (
          id, job_id, relative_path, absolute_path, file_extension, size,
          media_kind, duration, width, height, codec, camera, timecode,
          rating, color_label, checksum, created_at, modified_at
        ) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET media_kind=excluded.media_kind,
          duration=excluded.duration, width=excluded.width, height=excluded.height,
          codec=excluded.codec, camera=excluded.camera, timecode=excluded.timecode,
          rating=excluded.rating, color_label=excluded.color_label,
          checksum=excluded.checksum, created_at=excluded.created_at,
          modified_at=excluded.modified_at;
        """
        try withStatement(sql) { statement in
            bind(asset.id.uuidString, at: 1, to: statement)
            bind(asset.jobID.uuidString, at: 2, to: statement)
            bind(asset.relativePath, at: 3, to: statement)
            bind(asset.absolutePath, at: 4, to: statement)
            bind(asset.fileExtension, at: 5, to: statement)
            bind(asset.size, at: 6, to: statement)
            bind(asset.mediaKind, at: 7, to: statement)
            bind(asset.duration, at: 8, to: statement)
            bind(asset.width.map(Int64.init), at: 9, to: statement)
            bind(asset.height.map(Int64.init), at: 10, to: statement)
            bind(asset.codec, at: 11, to: statement)
            bind(asset.camera, at: 12, to: statement)
            bind(asset.timecode, at: 13, to: statement)
            bind(Int64(asset.rating), at: 14, to: statement)
            bind(asset.colorLabel, at: 15, to: statement)
            bind(asset.checksum, at: 16, to: statement)
            bind(asset.createdAt?.timeIntervalSince1970, at: 17, to: statement)
            bind(asset.modifiedAt?.timeIntervalSince1970, at: 18, to: statement)
            try step(statement)
        }
    }

    public func save(workflow: WorkflowTemplate) throws {
        let document = try json(workflow)
        let sql = """
        INSERT OR IGNORE INTO workflow_version
          (template_id, version, schema_version, name, document, document_hash, created_at)
        VALUES (?,?,?,?,?,?,?);
        """
        try withStatement(sql) { statement in
            bind(workflow.id, at: 1, to: statement)
            bind(Int64(workflow.version), at: 2, to: statement)
            bind(workflow.schemaVersion, at: 3, to: statement)
            bind(workflow.name, at: 4, to: statement)
            bind(document, at: 5, to: statement)
            bind(workflow.documentHash, at: 6, to: statement)
            bind(Date().timeIntervalSince1970, at: 7, to: statement)
            try step(statement)
        }
    }

    public func jobs(limit: Int = 200) throws -> [CopyJob] {
        let sql = "SELECT * FROM copy_job ORDER BY created_at DESC LIMIT ?;"
        return try withStatement(sql) { statement in
            bind(Int64(limit), at: 1, to: statement)
            var result: [CopyJob] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                if let job = try decodeJob(statement) { result.append(job) }
            }
            return result
        }
    }

    public func transfers(jobID: UUID) throws -> [TransferRecord] {
        let sql = "SELECT * FROM file_transfer WHERE job_id=? ORDER BY relative_path, destination_path;"
        return try withStatement(sql) { statement in
            bind(jobID.uuidString, at: 1, to: statement)
            var records: [TransferRecord] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard
                    let id = UUID(uuidString: text(statement, 0) ?? ""),
                    let jobID = UUID(uuidString: text(statement, 1) ?? "")
                else { continue }
                var record = TransferRecord(
                    id: id,
                    jobID: jobID,
                    relativePath: text(statement, 2) ?? "",
                    destinationPath: text(statement, 3) ?? "",
                    size: sqlite3_column_int64(statement, 4),
                    phase: TransferPhase(rawValue: text(statement, 5) ?? "") ?? .failed
                )
                record.sourceChecksums = try decodeOptional(ChecksumSet.self, text(statement, 6))
                record.destinationChecksums = try decodeOptional(ChecksumSet.self, text(statement, 7))
                if sqlite3_column_type(statement, 8) != SQLITE_NULL {
                    record.completedAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 8))
                }
                record.errorMessage = text(statement, 9)
                records.append(record)
            }
            return records
        }
    }

    public func assets(search: String = "", limit: Int = 500) throws -> [MediaAsset] {
        let hasSearch = !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let columns = """
        a.id, a.job_id, a.relative_path, a.absolute_path, a.file_extension,
        a.size, a.media_kind, a.duration, a.width, a.height, a.codec, a.camera,
        a.timecode, a.rating, a.color_label, a.checksum, a.created_at, a.modified_at
        """
        let sql = hasSearch
            ? "SELECT \(columns) FROM media_asset a JOIN media_asset_fts f ON f.id=a.id WHERE media_asset_fts MATCH ? ORDER BY a.relative_path LIMIT ?;"
            : "SELECT \(columns) FROM media_asset a ORDER BY a.relative_path LIMIT ?;"
        return try withStatement(sql) { statement in
            var bindIndex: Int32 = 1
            if hasSearch {
                bind(search.replacingOccurrences(of: "\"", with: ""), at: bindIndex, to: statement)
                bindIndex += 1
            }
            bind(Int64(limit), at: bindIndex, to: statement)
            var result: [MediaAsset] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard
                    let id = UUID(uuidString: text(statement, 0) ?? ""),
                    let jobID = UUID(uuidString: text(statement, 1) ?? "")
                else { continue }
                var asset = MediaAsset(
                    id: id,
                    jobID: jobID,
                    relativePath: text(statement, 2) ?? "",
                    absolutePath: text(statement, 3) ?? "",
                    size: sqlite3_column_int64(statement, 5),
                    mediaKind: text(statement, 6) ?? "file"
                )
                if sqlite3_column_type(statement, 7) != SQLITE_NULL { asset.duration = sqlite3_column_double(statement, 7) }
                if sqlite3_column_type(statement, 8) != SQLITE_NULL { asset.width = Int(sqlite3_column_int64(statement, 8)) }
                if sqlite3_column_type(statement, 9) != SQLITE_NULL { asset.height = Int(sqlite3_column_int64(statement, 9)) }
                asset.codec = text(statement, 10)
                asset.camera = text(statement, 11)
                asset.timecode = text(statement, 12)
                asset.rating = Int(sqlite3_column_int64(statement, 13))
                asset.colorLabel = text(statement, 14)
                asset.checksum = text(statement, 15)
                if sqlite3_column_type(statement, 16) != SQLITE_NULL {
                    asset.createdAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 16))
                }
                if sqlite3_column_type(statement, 17) != SQLITE_NULL {
                    asset.modifiedAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 17))
                }
                if asset.createdAt == nil || asset.modifiedAt == nil {
                    let url = URL(fileURLWithPath: asset.absolutePath)
                    let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
                    asset.createdAt = asset.createdAt ?? values?.creationDate
                    asset.modifiedAt = asset.modifiedAt ?? values?.contentModificationDate
                }
                result.append(asset)
            }
            return result
        }
    }

    public func events(jobID: UUID) throws -> [AuditEvent] {
        let sql = "SELECT document FROM audit_event WHERE job_id=? ORDER BY sequence;"
        return try withStatement(sql) { statement in
            bind(jobID.uuidString, at: 1, to: statement)
            var result: [AuditEvent] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let value = text(statement, 0), let data = value.data(using: .utf8) else { continue }
                result.append(try decoder.decode(AuditEvent.self, from: data))
            }
            return result
        }
    }

    public func save(event: AuditEvent) throws {
        let document = try json(event)
        let sql = "INSERT INTO audit_event (id, job_id, sequence, event_hash, document) VALUES (?,?,?,?,?);"
        try withStatement(sql) { statement in
            bind(event.id.uuidString, at: 1, to: statement)
            bind(event.jobID.uuidString, at: 2, to: statement)
            bind(Int64(event.sequence), at: 3, to: statement)
            bind(event.eventHash, at: 4, to: statement)
            bind(document, at: 5, to: statement)
            try step(statement)
        }
    }

    nonisolated private func migrate() throws {
        try execute("""
        CREATE TABLE IF NOT EXISTS schema_migration (
          version INTEGER PRIMARY KEY,
          applied_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS copy_job (
          id TEXT PRIMARY KEY, project_name TEXT NOT NULL, source_path TEXT NOT NULL,
          destination_paths TEXT NOT NULL, status TEXT NOT NULL, created_at REAL NOT NULL,
          started_at REAL, completed_at REAL, total_bytes INTEGER NOT NULL,
          copied_bytes INTEGER NOT NULL, verified_bytes INTEGER NOT NULL,
          committed_bytes INTEGER NOT NULL, total_files INTEGER NOT NULL,
          copied_files INTEGER NOT NULL, verified_files INTEGER NOT NULL,
          current_relative_path TEXT, throughput REAL NOT NULL, warning_count INTEGER NOT NULL,
          error_message TEXT, audit_head_hash TEXT, policy_json TEXT NOT NULL,
          workflow_id TEXT NOT NULL, workflow_version INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS file_transfer (
          id TEXT PRIMARY KEY, job_id TEXT NOT NULL REFERENCES copy_job(id),
          relative_path TEXT NOT NULL, destination_path TEXT NOT NULL,
          size INTEGER NOT NULL, phase TEXT NOT NULL,
          source_checksums_json TEXT, destination_checksums_json TEXT,
          completed_at REAL, error_message TEXT
        );
        CREATE TABLE IF NOT EXISTS media_asset (
          id TEXT PRIMARY KEY, job_id TEXT NOT NULL REFERENCES copy_job(id),
          relative_path TEXT NOT NULL, absolute_path TEXT NOT NULL,
          file_extension TEXT NOT NULL, size INTEGER NOT NULL, media_kind TEXT NOT NULL,
          duration REAL, width INTEGER, height INTEGER, codec TEXT, camera TEXT,
          timecode TEXT, rating INTEGER NOT NULL DEFAULT 0, color_label TEXT, checksum TEXT
        );
        CREATE VIRTUAL TABLE IF NOT EXISTS media_asset_fts USING fts5(
          id UNINDEXED, relative_path, file_extension, codec, camera, timecode,
          content='media_asset', content_rowid='rowid'
        );
        CREATE TRIGGER IF NOT EXISTS media_asset_ai AFTER INSERT ON media_asset BEGIN
          INSERT INTO media_asset_fts(rowid,id,relative_path,file_extension,codec,camera,timecode)
          VALUES(new.rowid,new.id,new.relative_path,new.file_extension,new.codec,new.camera,new.timecode);
        END;
        CREATE TRIGGER IF NOT EXISTS media_asset_ad AFTER DELETE ON media_asset BEGIN
          INSERT INTO media_asset_fts(media_asset_fts,rowid,id,relative_path,file_extension,codec,camera,timecode)
          VALUES('delete',old.rowid,old.id,old.relative_path,old.file_extension,old.codec,old.camera,old.timecode);
        END;
        CREATE TRIGGER IF NOT EXISTS media_asset_au AFTER UPDATE ON media_asset BEGIN
          INSERT INTO media_asset_fts(media_asset_fts,rowid,id,relative_path,file_extension,codec,camera,timecode)
          VALUES('delete',old.rowid,old.id,old.relative_path,old.file_extension,old.codec,old.camera,old.timecode);
          INSERT INTO media_asset_fts(rowid,id,relative_path,file_extension,codec,camera,timecode)
          VALUES(new.rowid,new.id,new.relative_path,new.file_extension,new.codec,new.camera,new.timecode);
        END;
        CREATE TABLE IF NOT EXISTS audit_event (
          id TEXT PRIMARY KEY, job_id TEXT NOT NULL, sequence INTEGER NOT NULL,
          event_hash TEXT NOT NULL, document TEXT NOT NULL,
          UNIQUE(job_id, sequence)
        );
        CREATE TABLE IF NOT EXISTS workflow_version (
          template_id TEXT NOT NULL, version INTEGER NOT NULL, schema_version TEXT NOT NULL,
          name TEXT NOT NULL, document TEXT NOT NULL, document_hash TEXT NOT NULL,
          created_at REAL NOT NULL, PRIMARY KEY(template_id, version)
        );
        INSERT OR IGNORE INTO schema_migration(version, applied_at) VALUES(1, strftime('%s','now'));
        """)
        if try !hasColumn("created_at", in: "media_asset") {
            try execute("ALTER TABLE media_asset ADD COLUMN created_at REAL;")
        }
        if try !hasColumn("modified_at", in: "media_asset") {
            try execute("ALTER TABLE media_asset ADD COLUMN modified_at REAL;")
        }
        try execute("INSERT OR IGNORE INTO schema_migration(version, applied_at) VALUES(2, strftime('%s','now'));")
    }

    nonisolated private func hasColumn(_ column: String, in table: String) throws -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA table_info(\(table));", -1, &statement, nil) == SQLITE_OK else {
            throw MediaBridgeError.database("无法读取 \(table) 表结构")
        }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let value = sqlite3_column_text(statement, 1) else { continue }
            if String(cString: value) == column { return true }
        }
        return false
    }

    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func json<T: Encodable>(_ value: T) throws -> String {
        guard let string = String(data: try encoder.encode(value), encoding: .utf8) else {
            throw MediaBridgeError.database("JSON 编码失败")
        }
        return string
    }

    private func decodeOptional<T: Decodable>(_ type: T.Type, _ string: String?) throws -> T? {
        guard let string, let data = string.data(using: .utf8) else { return nil }
        return try decoder.decode(type, from: data)
    }

    private func decodeJob(_ statement: OpaquePointer?) throws -> CopyJob? {
        guard let id = UUID(uuidString: text(statement, 0) ?? "") else { return nil }
        let destinations = try decodeOptional([String].self, text(statement, 3)) ?? []
        let policy = try decodeOptional(CopyPolicy.self, text(statement, 20)) ?? .init()
        let request = CopyRequest(
            projectName: text(statement, 1) ?? "",
            source: URL(fileURLWithPath: text(statement, 2) ?? ""),
            destinations: destinations.map(URL.init(fileURLWithPath:)),
            policy: policy,
            workflow: .strictDualDestination
        )
        var job = CopyJob(id: id, request: request)
        job.status = JobStatus(rawValue: text(statement, 4) ?? "") ?? .failed
        job.createdAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 5))
        if sqlite3_column_type(statement, 6) != SQLITE_NULL { job.startedAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 6)) }
        if sqlite3_column_type(statement, 7) != SQLITE_NULL { job.completedAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 7)) }
        job.totalBytes = sqlite3_column_int64(statement, 8)
        job.copiedBytes = sqlite3_column_int64(statement, 9)
        job.verifiedBytes = sqlite3_column_int64(statement, 10)
        job.committedBytes = sqlite3_column_int64(statement, 11)
        job.totalFiles = Int(sqlite3_column_int64(statement, 12))
        job.copiedFiles = Int(sqlite3_column_int64(statement, 13))
        job.verifiedFiles = Int(sqlite3_column_int64(statement, 14))
        job.currentRelativePath = text(statement, 15)
        job.throughputBytesPerSecond = sqlite3_column_double(statement, 16)
        job.warningCount = Int(sqlite3_column_int64(statement, 17))
        job.errorMessage = text(statement, 18)
        job.auditHeadHash = text(statement, 19)
        return job
    }

    nonisolated private func execute(_ sql: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(database, sql, nil, nil, &errorPointer) == SQLITE_OK else {
            let message = errorPointer.map { String(cString: $0) } ?? "未知 SQLite 错误"
            sqlite3_free(errorPointer)
            throw MediaBridgeError.database(message)
        }
    }

    private func withStatement<T>(_ sql: String, _ body: (OpaquePointer?) throws -> T) throws -> T {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            throw MediaBridgeError.database(lastError)
        }
        defer { sqlite3_finalize(statement) }
        return try body(statement)
    }

    private func step(_ statement: OpaquePointer?) throws {
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw MediaBridgeError.database(lastError)
        }
    }

    private var lastError: String {
        database.flatMap(sqlite3_errmsg).map(String.init(cString:)) ?? "未知 SQLite 错误"
    }

    private func bind(_ value: String?, at index: Int32, to statement: OpaquePointer?) {
        if let value { sqlite3_bind_text(statement, index, value, -1, sqliteTransient) }
        else { sqlite3_bind_null(statement, index) }
    }

    private func bind(_ value: Int64?, at index: Int32, to statement: OpaquePointer?) {
        if let value { sqlite3_bind_int64(statement, index, value) }
        else { sqlite3_bind_null(statement, index) }
    }

    private func bind(_ value: Double?, at index: Int32, to statement: OpaquePointer?) {
        if let value { sqlite3_bind_double(statement, index, value) }
        else { sqlite3_bind_null(statement, index) }
    }

    private func text(_ statement: OpaquePointer?, _ column: Int32) -> String? {
        guard let value = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: value)
    }
}
