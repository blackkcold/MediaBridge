import Foundation

public enum CopyEngineFaultInjection: Sendable {
    case none
    case failAfterCheckpoints(Int)
}

public actor CopyEngine {
    public typealias ProgressHandler = @Sendable (JobProgress) async -> Void

    private let preflightEngine: PreflightEngine
    private let store: CatalogStore?
    private let auditDirectory: URL
    private let faultInjection: CopyEngineFaultInjection
    private var checkpointCount = 0
    private var isPaused = false

    public init(
        store: CatalogStore? = nil,
        preflightEngine: PreflightEngine = .init(),
        auditDirectory: URL? = nil,
        faultInjection: CopyEngineFaultInjection = .none
    ) {
        self.store = store
        self.preflightEngine = preflightEngine
        self.auditDirectory = auditDirectory ?? Self.applicationSupportDirectory().appendingPathComponent("audit", isDirectory: true)
        self.faultInjection = faultInjection
    }

    public func pause() { isPaused = true }
    public func resume() { isPaused = false }

    public func execute(_ request: CopyRequest, onProgress: @escaping ProgressHandler) async throws -> CopyJob {
        try await execute(request, recovering: nil, onProgress: onProgress)
    }

    public func recover(
        _ existingJob: CopyJob,
        request: CopyRequest,
        onProgress: @escaping ProgressHandler
    ) async throws -> CopyJob {
        guard existingJob.status == .recoverableFailed || existingJob.status == .cancelled else {
            throw MediaBridgeError.io("只有可恢复失败或已取消的任务可以恢复")
        }
        return try await execute(request, recovering: existingJob, onProgress: onProgress)
    }

    private func execute(
        _ request: CopyRequest,
        recovering existingJob: CopyJob?,
        onProgress: @escaping ProgressHandler
    ) async throws -> CopyJob {
        var job = existingJob ?? CopyJob(request: request)
        let audit = try AuditTrail(jobID: job.id, directory: auditDirectory, store: store)

        do {
            job.status = .preflighting
            job.errorMessage = nil
            try await publish(&job, existingJob == nil ? "正在预检源介质和目标盘" : "正在验证恢复边界与已提交文件", onProgress)
            let priorTransfers: [TransferRecord]
            if existingJob != nil {
                priorTransfers = (try await store?.transfers(jobID: job.id)) ?? []
            } else {
                priorTransfers = []
            }
            let trustedEntries = try trustedCommittedEntries(request: request, transfers: priorTransfers)
            let preflight = preflightEngine.evaluate(
                request,
                allowingExistingCommittedPaths: Set(trustedEntries.keys)
            )
            guard preflight.canStart else {
                _ = try await audit.append(type: "preflight_failed", payload: [
                    "blocking_issue_count": "\(preflight.issues.filter { $0.severity == .blocking }.count)"
                ])
                throw MediaBridgeError.preflightFailed(preflight.issues)
            }

            job.status = .ready
            job.totalBytes = preflight.totalBytes
            job.totalFiles = preflight.sourceFiles.count
            job.warningCount = preflight.issues.filter { $0.severity == .warning }.count
            job.startedAt = job.startedAt ?? Date()
            job.completedAt = nil
            job.copiedBytes = trustedEntries.values.reduce(0) { $0 + $1.size }
            job.verifiedBytes = job.copiedBytes
            job.committedBytes = job.copiedBytes
            job.copiedFiles = trustedEntries.count
            job.verifiedFiles = trustedEntries.count
            try await store?.save(workflow: request.workflow)
            if existingJob != nil {
                _ = try await audit.append(type: "job_recovery_started", payload: [
                    "trusted_committed_files": "\(trustedEntries.count)"
                ])
            }
            _ = try await audit.append(type: "preflight_passed", payload: [
                "file_count": "\(job.totalFiles)",
                "total_bytes": "\(job.totalBytes)",
                "destination_count": "\(request.destinations.count)",
                "workflow_hash": request.workflow.documentHash
            ])
            try await publish(&job, "预检通过", onProgress)

            var manifestEntries: [ManifestEntry] = Array(trustedEntries.values)
            let start = ContinuousClock.now
            for sourceFile in preflight.sourceFiles {
                if trustedEntries[sourceFile.relativePath] != nil { continue }
                try await waitUntilResumed(job: &job, onProgress: onProgress)
                try Task.checkCancellation()
                job.status = .copying
                job.currentRelativePath = sourceFile.relativePath
                try await publish(&job, "复制 \(sourceFile.relativePath)", onProgress)
                let checksums = try await copy(
                    sourceFile,
                    request: request,
                    job: &job,
                    audit: audit,
                    onProgress: onProgress
                )
                manifestEntries.append(.init(
                    relativePath: sourceFile.relativePath,
                    size: sourceFile.size,
                    xxh64: checksums.xxh64,
                    sha256: checksums.sha256
                ))
                job.copiedFiles += 1
                job.verifiedFiles += 1
                job.committedBytes += sourceFile.size
                let elapsed = start.duration(to: .now)
                let seconds = max(Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18, 0.001)
                job.throughputBytesPerSecond = Double(job.copiedBytes) / seconds
                try await publish(&job, "已验证并提交 \(sourceFile.relativePath)", onProgress)
            }

            job.status = .sealing
            job.currentRelativePath = nil
            try await publish(&job, "正在密封清单、审计与报告", onProgress)
            var outputFiles: [String] = []
            for destination in request.destinations {
                if request.policy.generateMHL {
                    let mhl = try ManifestService.writeGeneration(job: job, entries: manifestEntries, destination: destination)
                    outputFiles.append(mhl.path)
                }
            }
            _ = try await audit.append(type: "manifest_sealed", payload: [
                "generation_count": "\(request.destinations.count)",
                "entry_count": "\(manifestEntries.count)"
            ])
            job.status = .completed
            job.completedAt = Date()
            job.copiedBytes = job.totalBytes
            job.verifiedBytes = job.totalBytes
            job.committedBytes = job.totalBytes
            _ = try await audit.append(type: "job_completed", payload: [
                "total_bytes": "\(job.totalBytes)",
                "verified_files": "\(job.verifiedFiles)"
            ])
            job.auditHeadHash = await audit.currentHeadHash()
            try await store?.save(job: job)

            let events = (try? await store?.events(jobID: job.id)) ?? []
            for destination in request.destinations {
                let reportDirectory = destination.appendingPathComponent("MediaBridge Reports", isDirectory: true)
                let reports = try ReportService.export(job: job, entries: manifestEntries, events: events, to: reportDirectory)
                outputFiles.append(contentsOf: reports.map(\.path))
                try cleanupTemporaryWorkspace(jobID: job.id, destination: destination)
            }
            try await publish(&job, "安全复制完成", onProgress)
            return job
        } catch is CancellationError {
            job.status = .cancelled
            job.errorMessage = MediaBridgeError.cancelled.localizedDescription
            _ = try? await audit.append(type: "job_cancelled")
            job.auditHeadHash = await audit.currentHeadHash()
            try? await store?.save(job: job)
            await onProgress(.init(job: job, message: "任务已取消；临时文件保留用于恢复"))
            throw MediaBridgeError.cancelled
        } catch {
            job.status = .recoverableFailed
            job.errorMessage = error.localizedDescription
            _ = try? await audit.append(type: "job_failed", payload: ["error": error.localizedDescription])
            job.auditHeadHash = await audit.currentHeadHash()
            try? await store?.save(job: job)
            await onProgress(.init(job: job, message: error.localizedDescription))
            throw error
        }
    }

    private func copy(
        _ sourceFile: SourceFile,
        request: CopyRequest,
        job: inout CopyJob,
        audit: AuditTrail,
        onProgress: @escaping ProgressHandler
    ) async throws -> ChecksumSet {
        let sourceURL = request.source.appendingPathComponent(sourceFile.relativePath)
        try validateIdentity(sourceFile, at: sourceURL)
        let sourceHandle = try FileHandle(forReadingFrom: sourceURL)
        defer { try? sourceHandle.close() }

        struct Target {
            let root: URL
            let temporary: URL
            let final: URL
            let handle: FileHandle
        }
        var targets: [Target] = []
        do {
            for destination in request.destinations {
                let temporary = destination
                    .appendingPathComponent(".mediabridge-part", isDirectory: true)
                    .appendingPathComponent(job.id.uuidString, isDirectory: true)
                    .appendingPathComponent(sourceFile.relativePath + ".partial")
                let final = destination.appendingPathComponent(sourceFile.relativePath)
                guard !FileManager.default.fileExists(atPath: final.path) else {
                    throw MediaBridgeError.pathCollision(final.path)
                }
                try FileManager.default.createDirectory(
                    at: temporary.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if !FileManager.default.fileExists(atPath: temporary.path) {
                    guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else {
                        throw MediaBridgeError.io("无法创建临时文件：\(temporary.path)")
                    }
                }
                let handle = try FileHandle(forWritingTo: temporary)
                targets.append(.init(root: destination, temporary: temporary, final: final, handle: handle))
            }

            let sourceFileID = try CheckpointManager.sourceFileID(at: sourceURL)
            let temporaryURLs = targets.map(\.temporary)
            let checkpoint = CheckpointManager.load(
                jobID: job.id,
                relativePath: sourceFile.relativePath,
                destinations: request.destinations
            )
            let canResume = try checkpoint.map {
                try CheckpointManager.validate(
                    $0,
                    sourceFile: sourceFile,
                    sourceURL: sourceURL,
                    temporaryURLs: temporaryURLs
                )
            } ?? false
            let resumeOffset = canResume ? (checkpoint?.completedOffset ?? 0) : 0
            var checkpointSequence = canResume ? (checkpoint?.writeSequence ?? 0) : 0
            for target in targets {
                try target.handle.truncate(atOffset: UInt64(resumeOffset))
                try target.handle.seek(toOffset: UInt64(resumeOffset))
            }

            _ = try await audit.append(type: "source_file_copy_started", payload: [
                "relative_path": sourceFile.relativePath,
                "size": "\(sourceFile.size)",
                "resume_offset": "\(resumeOffset)"
            ])
            var sourceHasher = HashPipeline(includeSHA256: request.policy.verification.usesSHA256)
            if resumeOffset > 0 {
                try sourceHandle.seek(toOffset: 0)
                var remaining = resumeOffset
                while remaining > 0 {
                    let count = min(Int64(4 * 1_024 * 1_024), remaining)
                    guard let prefix = try sourceHandle.read(upToCount: Int(count)), !prefix.isEmpty else {
                        throw MediaBridgeError.sourceChanged(sourceFile.relativePath)
                    }
                    sourceHasher.update(prefix)
                    remaining -= Int64(prefix.count)
                }
                try sourceHandle.seek(toOffset: UInt64(resumeOffset))
                job.copiedBytes += resumeOffset
                _ = try await audit.append(type: "checkpoint_restored", payload: [
                    "relative_path": sourceFile.relativePath,
                    "trusted_offset": "\(resumeOffset)",
                    "blake3": checkpoint?.lastChunkBLAKE3 ?? ""
                ])
            }
            var lastPublished = ContinuousClock.now
            let bufferSize = min(max(request.policy.chunkSize, 1_024 * 1_024), 64 * 1_024 * 1_024)
            var currentOffset = resumeOffset
            while true {
                try await waitUntilResumed(job: &job, onProgress: onProgress)
                try Task.checkCancellation()
                guard let data = try sourceHandle.read(upToCount: bufferSize), !data.isEmpty else { break }
                sourceHasher.update(data)
                for target in targets { try target.handle.write(contentsOf: data) }
                for target in targets { try target.handle.synchronize() }
                checkpointSequence += 1
                let nextOffset = currentOffset + Int64(data.count)
                let newCheckpoint = TransferCheckpoint(
                    jobID: job.id,
                    sourceFile: sourceFile,
                    sourceFileID: sourceFileID,
                    completedOffset: nextOffset,
                    chunkSize: bufferSize,
                    lastChunkOffset: currentOffset,
                    lastChunkLength: data.count,
                    lastChunkBLAKE3: BLAKE3.hex(data),
                    targetTemporaryPaths: temporaryURLs.map(\.path),
                    writeSequence: checkpointSequence
                )
                try CheckpointManager.save(newCheckpoint, destinations: request.destinations)
                checkpointCount += 1
                if case .failAfterCheckpoints(let limit) = faultInjection, checkpointCount >= limit {
                    throw MediaBridgeError.io("测试故障注入：checkpoint \(checkpointCount)")
                }
                currentOffset = nextOffset
                job.copiedBytes += Int64(data.count)
                if lastPublished.duration(to: .now) >= .milliseconds(150) {
                    try await publish(&job, "写入 \(sourceFile.relativePath)", onProgress)
                    lastPublished = .now
                }
                await Task.yield()
            }
            let sourceChecksums = sourceHasher.finalize()
            job.status = .flushing
            try await publish(&job, "刷新目标临时文件", onProgress)
            for target in targets {
                try target.handle.synchronize()
                try target.handle.close()
            }

            if request.policy.verification.rereadsSource {
                let secondRead = try HashPipeline.hashFile(at: sourceURL, includeSHA256: true)
                guard secondRead == sourceChecksums else {
                    throw MediaBridgeError.sourceChanged(sourceFile.relativePath)
                }
            }

            job.status = .verifying
            var records: [TransferRecord] = []
            let destinationCount = max(targets.count, 1)
            for target in targets {
                try await waitUntilResumed(job: &job, onProgress: onProgress)
                try await publish(&job, "完整读回 \(target.root.lastPathComponent) / \(sourceFile.relativePath)", onProgress)
                var verifiedDelta: Int64 = 0
                let destinationChecksums = try HashPipeline.hashFile(
                    at: target.temporary,
                    includeSHA256: request.policy.verification.usesSHA256,
                    chunkSize: bufferSize
                ) { bytes in
                    verifiedDelta += Int64(bytes) / Int64(destinationCount)
                }
                job.verifiedBytes += verifiedDelta
                guard destinationChecksums == sourceChecksums else {
                    let quarantine = target.temporary.deletingLastPathComponent()
                        .appendingPathComponent(target.temporary.lastPathComponent + ".quarantine")
                    try? FileManager.default.moveItem(at: target.temporary, to: quarantine)
                    throw MediaBridgeError.checksumMismatch(
                        path: sourceFile.relativePath,
                        destination: target.root.path
                    )
                }
                var record = TransferRecord(
                    jobID: job.id,
                    relativePath: sourceFile.relativePath,
                    destinationPath: target.root.path,
                    size: sourceFile.size,
                    phase: .readbackVerify
                )
                record.sourceChecksums = sourceChecksums
                record.destinationChecksums = destinationChecksums
                records.append(record)
            }

            for (index, target) in targets.enumerated() {
                try FileManager.default.createDirectory(at: target.final.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard !FileManager.default.fileExists(atPath: target.final.path) else {
                    throw MediaBridgeError.pathCollision(target.final.path)
                }
                try FileManager.default.moveItem(at: target.temporary, to: target.final)
                records[index].phase = .committed
                records[index].completedAt = Date()
                try await store?.save(transfer: records[index])
                _ = try await audit.append(type: "destination_file_verified", payload: [
                    "relative_path": sourceFile.relativePath,
                    "destination": target.root.path,
                    "size": "\(sourceFile.size)",
                    "xxh64": sourceChecksums.xxh64,
                    "sha256": sourceChecksums.sha256 ?? ""
                ])
            }

            if let firstTarget = targets.first {
                var asset = await MediaProbeService.probe(
                    url: firstTarget.final,
                    jobID: job.id,
                    relativePath: sourceFile.relativePath,
                    size: sourceFile.size,
                    createdAt: sourceFile.createdAt,
                    modifiedAt: sourceFile.modifiedAt
                )
                asset.checksum = sourceChecksums.sha256 ?? sourceChecksums.xxh64
                try await store?.save(asset: asset)
                if request.policy.generateProxies, asset.mediaKind == "video" {
                    do {
                        let proxyDirectory = firstTarget.root.appendingPathComponent("MediaBridge Proxies", isDirectory: true)
                        let proxyName = firstTarget.final.deletingPathExtension().lastPathComponent + "_proxy.mp4"
                        let proxyURL = proxyDirectory.appendingPathComponent(proxyName)
                        _ = try await ProxyService().generate1080pProxy(for: firstTarget.final, output: proxyURL)
                        _ = try await audit.append(type: "proxy_generated", payload: [
                            "relative_path": sourceFile.relativePath,
                            "proxy_path": proxyURL.path
                        ])
                    } catch {
                        _ = try? await audit.append(type: "proxy_failed", payload: [
                            "relative_path": sourceFile.relativePath,
                            "error": error.localizedDescription
                        ])
                    }
                }
            }
            CheckpointManager.remove(
                jobID: job.id,
                relativePath: sourceFile.relativePath,
                destinations: request.destinations
            )
            return sourceChecksums
        } catch {
            for target in targets { try? target.handle.close() }
            throw error
        }
    }

    private func trustedCommittedEntries(
        request: CopyRequest,
        transfers: [TransferRecord]
    ) throws -> [String: ManifestEntry] {
        let grouped = Dictionary(grouping: transfers.filter { $0.phase == .committed }, by: \.relativePath)
        var trusted: [String: ManifestEntry] = [:]
        for (relativePath, records) in grouped {
            guard records.count == request.destinations.count else { continue }
            var common: ChecksumSet?
            var size: Int64 = 0
            var valid = true
            for destination in request.destinations {
                guard let record = records.first(where: { $0.destinationPath == destination.path }),
                      let expected = record.destinationChecksums
                else { valid = false; break }
                let final = destination.appendingPathComponent(relativePath)
                guard FileManager.default.fileExists(atPath: final.path),
                      (try HashPipeline.hashFile(
                        at: final,
                        includeSHA256: expected.sha256 != nil,
                        chunkSize: request.policy.chunkSize
                      )) == expected
                else { valid = false; break }
                if let common, common != expected { valid = false; break }
                common = expected
                size = record.size
            }
            if valid, let common {
                trusted[relativePath] = ManifestEntry(
                    relativePath: relativePath,
                    size: size,
                    xxh64: common.xxh64,
                    sha256: common.sha256
                )
            }
        }
        return trusted
    }

    private func validateIdentity(_ file: SourceFile, at url: URL) throws {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let sizeMatches = Int64(values.fileSize ?? -1) == file.size
        let timeMatches = abs((values.contentModificationDate ?? .distantPast).timeIntervalSince(file.modifiedAt)) < 0.001
        guard sizeMatches && timeMatches else { throw MediaBridgeError.sourceChanged(file.relativePath) }
    }

    private func waitUntilResumed(job: inout CopyJob, onProgress: @escaping ProgressHandler) async throws {
        var announced = false
        while isPaused {
            try Task.checkCancellation()
            if !announced {
                job.status = .paused
                try await publish(&job, "任务已暂停；源和临时文件保持不变", onProgress)
                announced = true
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        if announced { job.status = .copying }
    }

    private func publish(_ job: inout CopyJob, _ message: String, _ handler: @escaping ProgressHandler) async throws {
        try await store?.save(job: job)
        await handler(.init(job: job, message: message))
    }

    private func cleanupTemporaryWorkspace(jobID: UUID, destination: URL) throws {
        let workspace = destination
            .appendingPathComponent(".mediabridge-part", isDirectory: true)
            .appendingPathComponent(jobID.uuidString, isDirectory: true)
        if FileManager.default.fileExists(atPath: workspace.path) {
            try FileManager.default.removeItem(at: workspace)
        }
    }

    private static func applicationSupportDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MediaBridge", isDirectory: true)
    }
}
