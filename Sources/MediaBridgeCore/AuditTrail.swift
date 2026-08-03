import Foundation

public actor AuditTrail {
    private let jobID: UUID
    private let fileURL: URL
    private let store: CatalogStore?
    private var sequence = 0
    private var headHash = String(repeating: "0", count: 64)

    public init(jobID: UUID, directory: URL, store: CatalogStore? = nil) throws {
        self.jobID = jobID
        self.store = store
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.fileURL = directory.appendingPathComponent("\(jobID.uuidString).jsonl")
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        } else if let data = try? Data(contentsOf: fileURL),
                  let string = String(data: data, encoding: .utf8),
                  let lastLine = string.split(separator: "\n").last {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let lastEvent = try? decoder.decode(AuditEvent.self, from: Data(lastLine.utf8)),
               lastEvent.jobID == jobID {
                self.sequence = lastEvent.sequence
                self.headHash = lastEvent.eventHash
            }
        }
    }

    @discardableResult
    public func append(type: String, payload: [String: String] = [:]) async throws -> AuditEvent {
        sequence += 1
        let timestamp = Date()
        let seed = EventSeed(
            schema: "dit.audit.event/1",
            id: UUID(),
            sequence: sequence,
            timestampUTC: timestamp,
            jobID: jobID,
            eventType: type,
            payload: payload,
            previousEventHash: headHash
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        let eventHash = HashPipeline.sha256Hex(try encoder.encode(seed))
        let event = AuditEvent(
            id: seed.id,
            sequence: sequence,
            timestampUTC: timestamp,
            jobID: jobID,
            eventType: type,
            payload: payload,
            previousEventHash: headHash,
            eventHash: eventHash
        )
        var line = try encoder.encode(event)
        line.append(0x0A)
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
        try handle.synchronize()
        headHash = eventHash
        try await store?.save(event: event)
        return event
    }

    public func currentHeadHash() -> String { headHash }
    public func logURL() -> URL { fileURL }

    public static func verify(fileURL: URL) throws -> Bool {
        let data = try Data(contentsOf: fileURL)
        guard let string = String(data: data, encoding: .utf8) else { return false }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        var previous = String(repeating: "0", count: 64)
        var expectedSequence = 1
        for line in string.split(separator: "\n") {
            let event = try decoder.decode(AuditEvent.self, from: Data(line.utf8))
            guard event.sequence == expectedSequence, event.previousEventHash == previous else { return false }
            let seed = EventSeed(
                schema: event.schema,
                id: event.id,
                sequence: event.sequence,
                timestampUTC: event.timestampUTC,
                jobID: event.jobID,
                eventType: event.eventType,
                payload: event.payload,
                previousEventHash: event.previousEventHash
            )
            guard HashPipeline.sha256Hex(try encoder.encode(seed)) == event.eventHash else { return false }
            previous = event.eventHash
            expectedSequence += 1
        }
        return true
    }
}

private struct EventSeed: Codable {
    let schema: String
    let id: UUID
    let sequence: Int
    let timestampUTC: Date
    let jobID: UUID
    let eventType: String
    let payload: [String: String]
    let previousEventHash: String
}
