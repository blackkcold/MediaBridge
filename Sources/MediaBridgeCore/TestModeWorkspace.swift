import CoreGraphics
import Foundation
import ImageIO

public struct TestModeSetup: Sendable {
    public let root: URL
    public let source: URL
    public let destinations: [URL]
}

/// Creates deterministic, app-owned demo content. Nothing outside `root` is read or written.
public enum TestModeWorkspace {
    public static func prepare(
        at root: URL,
        store: CatalogStore,
        auditDirectory: URL
    ) async throws -> TestModeSetup {
        let source = root.appendingPathComponent("SampleWorkspace/DEMO_CARD", isDirectory: true)
        let runRoot = root
            .appendingPathComponent("SampleWorkspace/RUNS", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let liveDestinations = [
            runRoot.appendingPathComponent("LIVE_MASTER_A", isDirectory: true),
            runRoot.appendingPathComponent("LIVE_MASTER_B", isDirectory: true)
        ]
        let historyDestinations = [
            root.appendingPathComponent("SampleWorkspace/HISTORY_MASTER_A", isDirectory: true),
            root.appendingPathComponent("SampleWorkspace/HISTORY_MASTER_B", isDirectory: true)
        ]
        for directory in [source] + liveDestinations + historyDestinations {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        let samples = try createSampleFiles(in: source)
        guard try await store.jobs(limit: 1).isEmpty else {
            return .init(root: root, source: source, destinations: liveDestinations)
        }

        for destination in historyDestinations {
            for sample in samples {
                let target = destination.appendingPathComponent(sample.relativePath)
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if !FileManager.default.fileExists(atPath: target.path) {
                    try FileManager.default.copyItem(at: sample.url, to: target)
                }
            }
        }

        var policy = CopyPolicy()
        policy.requireIndependentDestinations = false
        policy.requiredDestinationCount = 2
        policy.generateMHL = true
        let request = CopyRequest(
            projectName: "测试模式 · 城市夜景样片",
            source: source,
            destinations: historyDestinations,
            policy: policy
        )
        let jobID = UUID(uuidString: "10000000-0000-4000-8000-000000000001")!
        var job = CopyJob(id: jobID, request: request)
        let totalBytes = samples.reduce(Int64(0)) { $0 + $1.size }
        job.status = .completed
        job.startedAt = Date(timeIntervalSince1970: 1_786_000_000)
        job.completedAt = Date(timeIntervalSince1970: 1_786_000_180)
        job.totalBytes = totalBytes
        job.copiedBytes = totalBytes
        job.verifiedBytes = totalBytes
        job.committedBytes = totalBytes
        job.totalFiles = samples.count
        job.copiedFiles = samples.count
        job.verifiedFiles = samples.count
        job.throughputBytesPerSecond = 620 * 1_024 * 1_024
        try await store.save(job: job)
        try await store.save(workflow: .strictDualDestination)

        for (sampleIndex, sample) in samples.enumerated() {
            let checksums = try HashPipeline.hashFile(at: sample.url, includeSHA256: true)
            let timestamps = try? sample.url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
            for (destinationIndex, destination) in historyDestinations.enumerated() {
                var transfer = TransferRecord(
                    id: deterministicUUID(file: sampleIndex, destination: destinationIndex),
                    jobID: jobID,
                    relativePath: sample.relativePath,
                    destinationPath: destination.path,
                    size: sample.size,
                    phase: .committed
                )
                transfer.sourceChecksums = checksums
                transfer.destinationChecksums = checksums
                transfer.completedAt = job.completedAt
                try await store.save(transfer: transfer)
            }

            var asset = MediaAsset(
                id: deterministicAssetUUID(index: sampleIndex),
                jobID: jobID,
                relativePath: sample.relativePath,
                absolutePath: sample.url.path,
                size: sample.size,
                createdAt: timestamps?.creationDate,
                modifiedAt: timestamps?.contentModificationDate,
                mediaKind: sample.kind
            )
            asset.codec = sample.codec
            asset.camera = sample.camera
            asset.timecode = sample.timecode
            asset.width = sample.width
            asset.height = sample.height
            asset.duration = sample.duration
            asset.rating = sampleIndex == 0 ? 4 : sampleIndex == 1 ? 3 : 0
            asset.colorLabel = sampleIndex == 0 ? "green" : sampleIndex == 1 ? "blue" : nil
            asset.checksum = checksums.sha256
            try await store.save(asset: asset)
        }

        let audit = try AuditTrail(jobID: jobID, directory: auditDirectory, store: store)
        _ = try await audit.append(type: "test_mode_sample_created", payload: ["isolated_root": root.path])
        _ = try await audit.append(type: "preflight_passed", payload: ["destination_count": "2", "file_count": "\(samples.count)"])
        _ = try await audit.append(type: "job_completed", payload: ["total_bytes": "\(totalBytes)"])
        job.auditHeadHash = await audit.currentHeadHash()
        try await store.save(job: job)

        return .init(root: root, source: source, destinations: liveDestinations)
    }

    private struct Sample {
        let relativePath: String
        let url: URL
        let size: Int64
        let kind: String
        let codec: String?
        let camera: String?
        let timecode: String?
        let width: Int?
        let height: Int?
        let duration: Double?
    }

    private static func createSampleFiles(in source: URL) throws -> [Sample] {
        let video = source.appendingPathComponent("DCIM/100MEDIA/A001C001_260803.mov")
        let still = source.appendingPathComponent("STILLS/Location_Reference.png")
        let audio = source.appendingPathComponent("AUDIO/Scene_12_Take_03.wav")
        for url in [video, still, audio] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        if !FileManager.default.fileExists(atPath: video.path) {
            try deterministicData(count: 512 * 1_024, multiplier: 197).write(to: video, options: .atomic)
        }
        if !FileManager.default.fileExists(atPath: still.path) {
            try writeDemoPNG(to: still)
        }
        if !FileManager.default.fileExists(atPath: audio.path) {
            try deterministicData(count: 128 * 1_024, multiplier: 131).write(to: audio, options: .atomic)
        }
        return [
            try sample(video, relativePath: "DCIM/100MEDIA/A001C001_260803.mov", kind: "video", codec: "ProRes 422 HQ", camera: "A-CAM", timecode: "09:42:13:08", width: 4096, height: 2160, duration: 18.4),
            try sample(still, relativePath: "STILLS/Location_Reference.png", kind: "image", codec: "PNG", camera: "B-CAM", width: 640, height: 360),
            try sample(audio, relativePath: "AUDIO/Scene_12_Take_03.wav", kind: "audio", codec: "BWF PCM", timecode: "09:42:11:00", duration: 22.0)
        ]
    }

    private static func sample(
        _ url: URL,
        relativePath: String,
        kind: String,
        codec: String? = nil,
        camera: String? = nil,
        timecode: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        duration: Double? = nil
    ) throws -> Sample {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        return .init(
            relativePath: relativePath,
            url: url,
            size: Int64(values.fileSize ?? 0),
            kind: kind,
            codec: codec,
            camera: camera,
            timecode: timecode,
            width: width,
            height: height,
            duration: duration
        )
    }

    private static func deterministicData(count: Int, multiplier: Int) -> Data {
        Data((0..<count).map { UInt8(($0 * multiplier) % 251) })
    }

    private static func writeDemoPNG(to url: URL) throws {
        let width = 640
        let height = 360
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw MediaBridgeError.io("无法创建测试模式示例图") }
        context.setFillColor(CGColor(red: 0.025, green: 0.055, blue: 0.12, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0.08, green: 0.72, blue: 0.63, alpha: 1))
        context.fill(CGRect(x: 60, y: 70, width: 520, height: 28))
        context.setFillColor(CGColor(red: 0.28, green: 0.48, blue: 0.88, alpha: 1))
        context.fill(CGRect(x: 90, y: 130, width: 180, height: 150))
        context.setFillColor(CGColor(red: 0.52, green: 0.36, blue: 0.83, alpha: 1))
        context.fill(CGRect(x: 370, y: 130, width: 180, height: 150))
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { throw MediaBridgeError.io("无法编码测试模式示例图") }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw MediaBridgeError.io("无法写入测试模式示例图")
        }
    }

    private static func deterministicUUID(file: Int, destination: Int) -> UUID {
        UUID(uuidString: String(format: "20000000-0000-4000-8%03d-%012d", destination, file + 1))!
    }

    private static func deterministicAssetUUID(index: Int) -> UUID {
        UUID(uuidString: String(format: "30000000-0000-4000-8000-%012d", index + 1))!
    }
}
