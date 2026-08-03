import Foundation

public struct TransferCheckpoint: Codable, Hashable, Sendable {
    public let schema: String
    public let jobID: UUID
    public let relativePath: String
    public let sourceSize: Int64
    public let sourceModifiedAt: Date
    public let sourceFileID: String
    public let completedOffset: Int64
    public let chunkSize: Int
    public let lastChunkOffset: Int64
    public let lastChunkLength: Int
    public let lastChunkBLAKE3: String
    public let targetTemporaryPaths: [String]
    public let writeSequence: Int
    public let updatedAt: Date

    public init(
        jobID: UUID,
        sourceFile: SourceFile,
        sourceFileID: String,
        completedOffset: Int64,
        chunkSize: Int,
        lastChunkOffset: Int64,
        lastChunkLength: Int,
        lastChunkBLAKE3: String,
        targetTemporaryPaths: [String],
        writeSequence: Int
    ) {
        self.schema = "mediabridge.checkpoint/1"
        self.jobID = jobID
        self.relativePath = sourceFile.relativePath
        self.sourceSize = sourceFile.size
        self.sourceModifiedAt = sourceFile.modifiedAt
        self.sourceFileID = sourceFileID
        self.completedOffset = completedOffset
        self.chunkSize = chunkSize
        self.lastChunkOffset = lastChunkOffset
        self.lastChunkLength = lastChunkLength
        self.lastChunkBLAKE3 = lastChunkBLAKE3
        self.targetTemporaryPaths = targetTemporaryPaths
        self.writeSequence = writeSequence
        self.updatedAt = Date()
    }
}

public enum CheckpointManager {
    public static func sourceFileID(at url: URL) throws -> String {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let system = (attributes[.systemNumber] as? NSNumber)?.stringValue ?? "unknown-system"
        let file = (attributes[.systemFileNumber] as? NSNumber)?.stringValue ?? "unknown-file"
        return "\(system):\(file)"
    }

    public static func save(_ checkpoint: TransferCheckpoint, destinations: [URL]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(fractionalISO8601.string(from: date))
        }
        let data = try encoder.encode(checkpoint)
        for destination in destinations {
            let url = checkpointURL(jobID: checkpoint.jobID, relativePath: checkpoint.relativePath, destination: destination)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
    }

    public static func load(jobID: UUID, relativePath: String, destinations: [URL]) -> TransferCheckpoint? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = fractionalISO8601.date(from: value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "无效的 checkpoint UTC 时间")
            }
            return date
        }
        return destinations.compactMap { destination -> TransferCheckpoint? in
            let url = checkpointURL(jobID: jobID, relativePath: relativePath, destination: destination)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? decoder.decode(TransferCheckpoint.self, from: data)
        }.filter { checkpoint in
            checkpoint.schema == "mediabridge.checkpoint/1"
                && checkpoint.jobID == jobID
                && checkpoint.relativePath == relativePath
        }.max(by: { $0.writeSequence < $1.writeSequence })
    }

    public static func remove(jobID: UUID, relativePath: String, destinations: [URL]) {
        for destination in destinations {
            let url = checkpointURL(jobID: jobID, relativePath: relativePath, destination: destination)
            try? FileManager.default.removeItem(at: url)
        }
    }

    public static func validate(
        _ checkpoint: TransferCheckpoint,
        sourceFile: SourceFile,
        sourceURL: URL,
        temporaryURLs: [URL]
    ) throws -> Bool {
        guard checkpoint.sourceSize == sourceFile.size,
              abs(checkpoint.sourceModifiedAt.timeIntervalSince(sourceFile.modifiedAt)) < 0.01,
              checkpoint.sourceFileID == (try sourceFileID(at: sourceURL)),
              checkpoint.completedOffset >= 0,
              checkpoint.completedOffset <= sourceFile.size,
              checkpoint.lastChunkOffset >= 0,
              checkpoint.lastChunkLength >= 0,
              checkpoint.lastChunkOffset + Int64(checkpoint.lastChunkLength) == checkpoint.completedOffset,
              checkpoint.targetTemporaryPaths == temporaryURLs.map(\.path)
        else { return false }

        let sourceDigest = try hashRange(
            at: sourceURL,
            offset: checkpoint.lastChunkOffset,
            length: checkpoint.lastChunkLength
        )
        guard sourceDigest == checkpoint.lastChunkBLAKE3 else { return false }
        for temporary in temporaryURLs {
            let attributes = try FileManager.default.attributesOfItem(atPath: temporary.path)
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? -1
            guard size >= checkpoint.completedOffset else { return false }
            let digest = try hashRange(
                at: temporary,
                offset: checkpoint.lastChunkOffset,
                length: checkpoint.lastChunkLength
            )
            guard digest == checkpoint.lastChunkBLAKE3 else { return false }
        }
        return true
    }

    private static func hashRange(at url: URL, offset: Int64, length: Int) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        let data = try handle.read(upToCount: length) ?? Data()
        guard data.count == length else { throw MediaBridgeError.io("检查点边界数据不完整：\(url.path)") }
        return BLAKE3.hex(data)
    }

    private static func checkpointURL(jobID: UUID, relativePath: String, destination: URL) -> URL {
        let key = HashPipeline.sha256Hex(Data(relativePath.utf8))
        return destination
            .appendingPathComponent(".mediabridge-part", isDirectory: true)
            .appendingPathComponent(jobID.uuidString, isDirectory: true)
            .appendingPathComponent("checkpoints", isDirectory: true)
            .appendingPathComponent(key + ".json")
    }

    private static var fractionalISO8601: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }
}
