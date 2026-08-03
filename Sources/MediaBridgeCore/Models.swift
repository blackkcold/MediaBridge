import Foundation

public enum JobStatus: String, Codable, Sendable, CaseIterable {
    case draft
    case preflighting
    case ready
    case copying
    case paused
    case flushing
    case verifying
    case sealing
    case completed
    case recoverableFailed
    case failed
    case cancelled

    public var isRunning: Bool {
        [.copying, .flushing, .verifying, .sealing, .paused].contains(self)
    }
}

public enum TransferPhase: String, Codable, Sendable {
    case discovered
    case copying
    case flushing
    case readbackVerify
    case committed
    case failed
}

public enum VerificationPolicy: String, Codable, Sendable, CaseIterable {
    case fast
    case standard
    case strict

    public var usesSHA256: Bool { self != .fast }
    public var rereadsSource: Bool { self == .strict }
}

public struct CopyPolicy: Codable, Hashable, Sendable {
    public var verification: VerificationPolicy
    public var requireIndependentDestinations: Bool
    public var requiredDestinationCount: Int
    public var generateMHL: Bool
    public var generateJSONReport: Bool
    public var generateCSVReport: Bool
    public var generatePDFReport: Bool
    public var generateProxies: Bool
    public var chunkSize: Int
    /// `nil` means all top-level folders; an empty array intentionally selects no files.
    public var includedSourceFolders: [String]?

    public init(
        verification: VerificationPolicy = .standard,
        requireIndependentDestinations: Bool = true,
        requiredDestinationCount: Int = 2,
        generateMHL: Bool = true,
        generateJSONReport: Bool = true,
        generateCSVReport: Bool = true,
        generatePDFReport: Bool = true,
        generateProxies: Bool = false,
        chunkSize: Int = 32 * 1_024 * 1_024,
        includedSourceFolders: [String]? = nil
    ) {
        self.verification = verification
        self.requireIndependentDestinations = requireIndependentDestinations
        self.requiredDestinationCount = requiredDestinationCount
        self.generateMHL = generateMHL
        self.generateJSONReport = generateJSONReport
        self.generateCSVReport = generateCSVReport
        self.generatePDFReport = generatePDFReport
        self.generateProxies = generateProxies
        self.chunkSize = chunkSize
        self.includedSourceFolders = includedSourceFolders
    }
}

public struct CopyRequest: Sendable {
    public let projectName: String
    public let source: URL
    public let destinations: [URL]
    public let policy: CopyPolicy
    public let workflow: WorkflowTemplate

    public init(
        projectName: String,
        source: URL,
        destinations: [URL],
        policy: CopyPolicy = .init(),
        workflow: WorkflowTemplate = .strictDualDestination
    ) {
        self.projectName = projectName
        self.source = source
        self.destinations = destinations
        self.policy = policy
        self.workflow = workflow
    }
}

public struct CopyJob: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var projectName: String
    public var sourcePath: String
    public var destinationPaths: [String]
    public var status: JobStatus
    public var createdAt: Date
    public var startedAt: Date?
    public var completedAt: Date?
    public var totalBytes: Int64
    public var copiedBytes: Int64
    public var verifiedBytes: Int64
    public var committedBytes: Int64
    public var totalFiles: Int
    public var copiedFiles: Int
    public var verifiedFiles: Int
    public var currentRelativePath: String?
    public var throughputBytesPerSecond: Double
    public var warningCount: Int
    public var errorMessage: String?
    public var auditHeadHash: String?
    public var policy: CopyPolicy
    public var workflowID: String
    public var workflowVersion: Int

    public init(id: UUID = UUID(), request: CopyRequest) {
        self.id = id
        self.projectName = request.projectName
        self.sourcePath = request.source.path
        self.destinationPaths = request.destinations.map(\.path)
        self.status = .draft
        self.createdAt = Date()
        self.totalBytes = 0
        self.copiedBytes = 0
        self.verifiedBytes = 0
        self.committedBytes = 0
        self.totalFiles = 0
        self.copiedFiles = 0
        self.verifiedFiles = 0
        self.throughputBytesPerSecond = 0
        self.warningCount = 0
        self.policy = request.policy
        self.workflowID = request.workflow.id
        self.workflowVersion = request.workflow.version
    }

    public var overallProgress: Double {
        guard totalBytes > 0 else { return 0 }
        let weighted = Double(copiedBytes) * 0.45
            + Double(verifiedBytes) * 0.45
            + Double(committedBytes) * 0.10
        return min(max(weighted / Double(totalBytes), 0), 1)
    }
}

public struct SourceFile: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let relativePath: String
    public let size: Int64
    public let createdAt: Date?
    public let modifiedAt: Date

    public init(
        id: UUID = UUID(),
        relativePath: String,
        size: Int64,
        createdAt: Date? = nil,
        modifiedAt: Date
    ) {
        self.id = id
        self.relativePath = relativePath
        self.size = size
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }

    public var topLevelFolderKey: String {
        Self.topLevelFolderKey(for: relativePath)
    }

    public static func topLevelFolderKey(for relativePath: String) -> String {
        let components = relativePath.split(separator: "/", omittingEmptySubsequences: true)
        return components.count > 1 ? String(components[0]) : "."
    }
}

public struct ChecksumSet: Codable, Hashable, Sendable {
    public let xxh64: String
    public let sha256: String?

    public init(xxh64: String, sha256: String?) {
        self.xxh64 = xxh64
        self.sha256 = sha256
    }
}

public struct TransferRecord: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let jobID: UUID
    public let relativePath: String
    public let destinationPath: String
    public let size: Int64
    public var phase: TransferPhase
    public var sourceChecksums: ChecksumSet?
    public var destinationChecksums: ChecksumSet?
    public var completedAt: Date?
    public var errorMessage: String?

    public init(
        id: UUID = UUID(),
        jobID: UUID,
        relativePath: String,
        destinationPath: String,
        size: Int64,
        phase: TransferPhase = .discovered
    ) {
        self.id = id
        self.jobID = jobID
        self.relativePath = relativePath
        self.destinationPath = destinationPath
        self.size = size
        self.phase = phase
    }
}

public enum PreflightSeverity: String, Codable, Sendable {
    case information
    case warning
    case blocking
}

public struct PreflightIssue: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let code: String
    public let severity: PreflightSeverity
    public let title: String
    public let detail: String
    public let recoverySuggestion: String?

    public init(
        id: UUID = UUID(),
        code: String,
        severity: PreflightSeverity,
        title: String,
        detail: String,
        recoverySuggestion: String? = nil
    ) {
        self.id = id
        self.code = code
        self.severity = severity
        self.title = title
        self.detail = detail
        self.recoverySuggestion = recoverySuggestion
    }
}

public struct PreflightResult: Codable, Sendable {
    public let sourceFiles: [SourceFile]
    public let issues: [PreflightIssue]
    public let destinationDevices: [StorageVolume]

    public var canStart: Bool { !issues.contains { $0.severity == .blocking } }
    public var totalBytes: Int64 { sourceFiles.reduce(0) { $0 + $1.size } }

    public init(sourceFiles: [SourceFile], issues: [PreflightIssue], destinationDevices: [StorageVolume]) {
        self.sourceFiles = sourceFiles
        self.issues = issues
        self.destinationDevices = destinationDevices
    }
}

public struct StorageVolume: Identifiable, Codable, Hashable, Sendable {
    public var id: String { volumeIdentifier ?? mountPath }
    public let name: String
    public let mountPath: String
    public let volumeIdentifier: String?
    public let physicalDevice: String?
    public let fileSystem: String?
    public let availableBytes: Int64?
    public let totalBytes: Int64?
    public let isReadOnly: Bool
    public let isRemovable: Bool
    public let isExternal: Bool
    public let isEjectable: Bool
    public let connectionType: String?
}

public struct AuditEvent: Identifiable, Codable, Hashable, Sendable {
    public let schema: String
    public let id: UUID
    public let sequence: Int
    public let timestampUTC: Date
    public let jobID: UUID
    public let eventType: String
    public let payload: [String: String]
    public let previousEventHash: String
    public let eventHash: String

    public init(
        schema: String = "dit.audit.event/1",
        id: UUID = UUID(),
        sequence: Int,
        timestampUTC: Date = Date(),
        jobID: UUID,
        eventType: String,
        payload: [String: String],
        previousEventHash: String,
        eventHash: String
    ) {
        self.schema = schema
        self.id = id
        self.sequence = sequence
        self.timestampUTC = timestampUTC
        self.jobID = jobID
        self.eventType = eventType
        self.payload = payload
        self.previousEventHash = previousEventHash
        self.eventHash = eventHash
    }
}

public struct MediaAsset: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let jobID: UUID
    public let relativePath: String
    public let absolutePath: String
    public let fileExtension: String
    public let size: Int64
    public var createdAt: Date?
    public var modifiedAt: Date?
    public var mediaKind: String
    public var duration: Double?
    public var width: Int?
    public var height: Int?
    public var codec: String?
    public var camera: String?
    public var timecode: String?
    public var rating: Int
    public var colorLabel: String?
    public var checksum: String?

    public init(
        id: UUID = UUID(),
        jobID: UUID,
        relativePath: String,
        absolutePath: String,
        size: Int64,
        createdAt: Date? = nil,
        modifiedAt: Date? = nil,
        mediaKind: String = "file"
    ) {
        self.id = id
        self.jobID = jobID
        self.relativePath = relativePath
        self.absolutePath = absolutePath
        self.fileExtension = URL(fileURLWithPath: relativePath).pathExtension.lowercased()
        self.size = size
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.mediaKind = mediaKind
        self.rating = 0
    }
}

public struct JobProgress: Sendable {
    public let job: CopyJob
    public let message: String
    public init(job: CopyJob, message: String) {
        self.job = job
        self.message = message
    }
}

public enum MediaBridgeError: LocalizedError, Sendable {
    case preflightFailed([PreflightIssue])
    case sourceChanged(String)
    case checksumMismatch(path: String, destination: String)
    case pathCollision(String)
    case cancelled
    case database(String)
    case invalidWorkflow(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case .preflightFailed: "预检未通过"
        case .sourceChanged(let path): "源文件在任务期间发生变化：\(path)"
        case .checksumMismatch(let path, let destination): "目标读回校验失败：\(path)（\(destination)）"
        case .pathCollision(let path): "目标已存在同名文件：\(path)"
        case .cancelled: "任务已取消"
        case .database(let message): "数据库错误：\(message)"
        case .invalidWorkflow(let message): "工作流无效：\(message)"
        case .io(let message): "文件系统错误：\(message)"
        }
    }
}
