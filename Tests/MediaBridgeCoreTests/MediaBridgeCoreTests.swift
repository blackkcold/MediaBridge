import Foundation
import XCTest
@testable import MediaBridgeCore

final class HashingTests: XCTestCase {
    func testXXH64OfficialVectors() {
        XCTAssertEqual(hashXXH64(Data()), "ef46db3751d8e999")
        XCTAssertEqual(hashXXH64(Data("a".utf8)), "d24ec4f1a98c6e5b")
        XCTAssertEqual(hashXXH64(Data("abc".utf8)), "44bc2cf5ad770999")
    }

    func testBLAKE3OfficialVectors() {
        XCTAssertEqual(BLAKE3.hex(Data()), "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")
        XCTAssertEqual(BLAKE3.hex(Data("abc".utf8)), "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85")
    }

    func testC4EmptyVector() {
        XCTAssertEqual(
            C4Hash.hash(Data()),
            "c459dsjfscH38cYeXXYogktxf4Cd9ibshE3BHUo6a58hBXmRQdZrAkZzsWcbWtDg5oQstpDuni4Hirj75GEmTc1sFT"
        )
    }

    private func hashXXH64(_ data: Data) -> String {
        var hasher = XXH64()
        hasher.update(data)
        return String(format: "%016llx", hasher.finalize())
    }
}

final class WorkflowTests: XCTestCase {
    func testDAGExpandsInDependencyOrder() throws {
        let order = try WorkflowTemplate.strictDualDestination.expandedOrder().map(\.id)
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: "preflight")), try XCTUnwrap(order.firstIndex(of: "copy")))
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: "copy")), try XCTUnwrap(order.firstIndex(of: "mhl")))
    }

    func testDAGRejectsCycle() {
        let workflow = WorkflowTemplate(id: "cycle", name: "Cycle", version: 1, nodes: [
            .init(id: "a", type: "copy", dependencies: ["b"]),
            .init(id: "b", type: "report", dependencies: ["a"])
        ])
        XCTAssertThrowsError(try workflow.expandedOrder())
    }
}

final class DiffServiceTests: XCTestCase {
    func testAddedChangedMissingAndRenameInference() {
        let old = [
            record(path: "same.mov", digest: "old"),
            record(path: "gone.mov", digest: "gone"),
            record(path: "old-name.mov", digest: "rename"),
        ]
        let new = [
            record(path: "same.mov", digest: "new"),
            record(path: "new.mov", digest: "added"),
            record(path: "new-name.mov", digest: "rename"),
        ]
        let kinds = DiffService.compare(old: old, new: new).map(\.kind)
        XCTAssertTrue(kinds.contains(.changed))
        XCTAssertTrue(kinds.contains(.missing))
        XCTAssertTrue(kinds.contains(.added))
        XCTAssertTrue(kinds.contains(.renamed))
    }

    private func record(path: String, digest: String) -> TransferRecord {
        var record = TransferRecord(jobID: UUID(), relativePath: path, destinationPath: "/target", size: 100, phase: .committed)
        record.destinationChecksums = .init(xxh64: digest, sha256: digest)
        return record
    }
}

final class SourceSelectionAndCatalogTests: XCTestCase {
    func testTopLevelFolderFilterControlsPreflightAndCopy() async throws {
        let root = try temporaryDirectory()
        let source = root.appendingPathComponent("SOURCE", isDirectory: true)
        let destination = root.appendingPathComponent("MASTER", isDirectory: true)
        let selected = source.appendingPathComponent("DCIM/clip.mov")
        let excluded = source.appendingPathComponent("AUDIO/take.wav")
        for url in [selected, excluded] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(url.lastPathComponent.utf8).write(to: url)
        }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        var policy = CopyPolicy()
        policy.requiredDestinationCount = 1
        policy.requireIndependentDestinations = false
        policy.generateMHL = false
        policy.generateJSONReport = false
        policy.generateCSVReport = false
        policy.generatePDFReport = false
        policy.includedSourceFolders = ["DCIM"]
        let request = CopyRequest(
            projectName: "Folder Filter",
            source: source,
            destinations: [destination],
            policy: policy
        )

        let preflight = PreflightEngine().evaluate(request)
        XCTAssertEqual(preflight.sourceFiles.map(\.relativePath), ["DCIM/clip.mov"])

        let store = try CatalogStore(databaseURL: root.appendingPathComponent("catalog.sqlite"))
        let engine = CopyEngine(store: store, auditDirectory: root.appendingPathComponent("audit"))
        let job = try await engine.execute(request) { _ in }
        XCTAssertEqual(job.verifiedFiles, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("DCIM/clip.mov").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent("AUDIO/take.wav").path))
        let savedJobs = try await store.jobs()
        XCTAssertEqual(savedJobs.first?.policy.includedSourceFolders, ["DCIM"])
    }

    func testCatalogPersistsAssetCreationAndModificationTimes() async throws {
        let root = try temporaryDirectory()
        let store = try CatalogStore(databaseURL: root.appendingPathComponent("catalog.sqlite"))
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        let modifiedAt = Date(timeIntervalSince1970: 1_700_000_500)
        let request = CopyRequest(
            projectName: "Timestamp",
            source: root,
            destinations: [],
            policy: .init()
        )
        let job = CopyJob(request: request)
        try await store.save(job: job)
        let asset = MediaAsset(
            jobID: job.id,
            relativePath: "CARD/clip.mov",
            absolutePath: root.appendingPathComponent("missing.mov").path,
            size: 42,
            createdAt: createdAt,
            modifiedAt: modifiedAt,
            mediaKind: "video"
        )

        try await store.save(asset: asset)
        let savedAssets = try await store.assets()
        let saved = try XCTUnwrap(savedAssets.first)
        XCTAssertEqual(saved.createdAt, createdAt)
        XCTAssertEqual(saved.modifiedAt, modifiedAt)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaBridgeSelectionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}

final class AuditAndCheckpointTests: XCTestCase {
    func testAuditChainDetectsTampering() async throws {
        let root = try temporaryDirectory()
        let jobID = UUID()
        let audit = try AuditTrail(jobID: jobID, directory: root)
        try await audit.append(type: "started")
        try await audit.append(type: "completed", payload: ["files": "1"])
        let url = await audit.logURL()
        XCTAssertTrue(try AuditTrail.verify(fileURL: url))
        let original = try String(contentsOf: url, encoding: .utf8)
        let tampered = original.replacingOccurrences(of: "completed", with: "corrupted")
        try Data(tampered.utf8).write(to: url)
        XCTAssertFalse((try? AuditTrail.verify(fileURL: url)) ?? false)
    }

    func testCheckpointValidatesBoundaryAndDetectsMutation() throws {
        let root = try temporaryDirectory()
        let sourceRoot = root.appendingPathComponent("source", isDirectory: true)
        let targets = [root.appendingPathComponent("a", isDirectory: true), root.appendingPathComponent("b", isDirectory: true)]
        try FileManager.default.createDirectory(at: sourceRoot, withIntermediateDirectories: true)
        let sourceURL = sourceRoot.appendingPathComponent("clip.bin")
        let payload = Data((0..<4096).map { UInt8($0 % 251) })
        try payload.write(to: sourceURL)
        let values = try sourceURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let sourceFile = SourceFile(
            relativePath: "clip.bin",
            size: Int64(values.fileSize ?? 0),
            modifiedAt: try XCTUnwrap(values.contentModificationDate)
        )
        let jobID = UUID()
        let temporaryURLs = targets.map {
            $0.appendingPathComponent(".mediabridge-part/\(jobID.uuidString)/clip.bin.partial")
        }
        for temporary in temporaryURLs {
            try FileManager.default.createDirectory(at: temporary.deletingLastPathComponent(), withIntermediateDirectories: true)
            try payload.write(to: temporary)
        }
        let checkpoint = TransferCheckpoint(
            jobID: jobID,
            sourceFile: sourceFile,
            sourceFileID: try CheckpointManager.sourceFileID(at: sourceURL),
            completedOffset: Int64(payload.count),
            chunkSize: payload.count,
            lastChunkOffset: 0,
            lastChunkLength: payload.count,
            lastChunkBLAKE3: BLAKE3.hex(payload),
            targetTemporaryPaths: temporaryURLs.map(\.path),
            writeSequence: 1
        )
        try CheckpointManager.save(checkpoint, destinations: targets)
        XCTAssertTrue(try CheckpointManager.validate(checkpoint, sourceFile: sourceFile, sourceURL: sourceURL, temporaryURLs: temporaryURLs))
        try Data("corrupt".utf8).write(to: temporaryURLs[1])
        XCTAssertFalse(try CheckpointManager.validate(checkpoint, sourceFile: sourceFile, sourceURL: sourceURL, temporaryURLs: temporaryURLs))
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MediaBridgeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}

final class CopyEngineIntegrationTests: XCTestCase {
    func testDualDestinationCopyReadbackCommitMHLReportsAndCatalog() async throws {
        let root = try temporaryDirectory()
        let source = root.appendingPathComponent("SOURCE", isDirectory: true)
        let destinationA = root.appendingPathComponent("MASTER_A", isDirectory: true)
        let destinationB = root.appendingPathComponent("MASTER_B", isDirectory: true)
        for directory in [source, destinationA, destinationB] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let nested = source.appendingPathComponent("CARD/CLIP001.bin")
        try FileManager.default.createDirectory(at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
        let payload = Data((0..<(2 * 1_024 * 1_024 + 137)).map { UInt8($0 % 239) })
        try payload.write(to: nested)

        let databaseURL = root.appendingPathComponent("catalog/catalog.sqlite")
        let store = try CatalogStore(databaseURL: databaseURL)
        let engine = CopyEngine(store: store, auditDirectory: root.appendingPathComponent("audit"))
        var policy = CopyPolicy()
        policy.requireIndependentDestinations = false
        policy.requiredDestinationCount = 2
        policy.chunkSize = 1 * 1_024 * 1_024
        let request = CopyRequest(
            projectName: "Integration",
            source: source,
            destinations: [destinationA, destinationB],
            policy: policy
        )
        let job = try await engine.execute(request) { _ in }

        XCTAssertEqual(job.status, .completed)
        XCTAssertEqual(job.verifiedFiles, 1)
        for destination in [destinationA, destinationB] {
            let copied = destination.appendingPathComponent("CARD/CLIP001.bin")
            XCTAssertEqual(try Data(contentsOf: copied), payload)
            let mhlDirectory = destination.appendingPathComponent("ascmhl")
            let names = try FileManager.default.contentsOfDirectory(atPath: mhlDirectory.path)
            XCTAssertTrue(names.contains("ascmhl_chain.xml"))
            let generationName = try XCTUnwrap(names.first(where: { $0.hasSuffix(".mhl") }))
            let generation = try ManifestService.readGeneration(at: mhlDirectory.appendingPathComponent(generationName))
            XCTAssertEqual(generation.version, "2.0")
            XCTAssertEqual(generation.entries.count, 1)
            XCTAssertTrue(try ManifestService.verify(imported: generation, root: destination).isValid)
            let reportDirectory = destination.appendingPathComponent("MediaBridge Reports")
            let reports = try FileManager.default.contentsOfDirectory(atPath: reportDirectory.path)
            XCTAssertTrue(reports.contains(where: { $0.hasSuffix(".json") }))
            XCTAssertTrue(reports.contains(where: { $0.hasSuffix(".csv") }))
            XCTAssertTrue(reports.contains(where: { $0.hasSuffix(".pdf") }))
            XCTAssertFalse(FileManager.default.fileExists(atPath: destination.appendingPathComponent(".mediabridge-part/\(job.id.uuidString)").path))
        }
        let savedJobs = try await store.jobs()
        let savedTransfers = try await store.transfers(jobID: job.id)
        let savedAssets = try await store.assets()
        let savedEvents = try await store.events(jobID: job.id)
        XCTAssertEqual(savedJobs.first?.id, job.id)
        XCTAssertEqual(savedTransfers.count, 2)
        XCTAssertEqual(savedAssets.count, 1)
        XCTAssertGreaterThan(savedEvents.count, 3)
    }

    func testInterruptedCopyRecoversFromVerifiedBLAKE3Boundary() async throws {
        let root = try temporaryDirectory()
        let source = root.appendingPathComponent("SOURCE", isDirectory: true)
        let destinations = [
            root.appendingPathComponent("MASTER_A", isDirectory: true),
            root.appendingPathComponent("MASTER_B", isDirectory: true)
        ]
        for directory in [source] + destinations {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let sourceFile = source.appendingPathComponent("clip.dat")
        let payload = Data((0..<(3 * 1_024 * 1_024 + 31)).map { UInt8($0 % 197) })
        try payload.write(to: sourceFile)
        let store = try CatalogStore(databaseURL: root.appendingPathComponent("catalog.sqlite"))
        var policy = CopyPolicy()
        policy.requireIndependentDestinations = false
        policy.requiredDestinationCount = 2
        policy.chunkSize = 1 * 1_024 * 1_024
        policy.generateMHL = false
        policy.generateJSONReport = false
        policy.generateCSVReport = false
        policy.generatePDFReport = false
        let request = CopyRequest(projectName: "Recovery", source: source, destinations: destinations, policy: policy)
        let failingEngine = CopyEngine(
            store: store,
            auditDirectory: root.appendingPathComponent("audit"),
            faultInjection: .failAfterCheckpoints(1)
        )
        do {
            _ = try await failingEngine.execute(request) { _ in }
            XCTFail("应触发可恢复故障")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("故障注入"))
        }
        let failedJobs = try await store.jobs()
        let failedJob = try XCTUnwrap(failedJobs.first)
        XCTAssertEqual(failedJob.status, .recoverableFailed)
        let recoveryEngine = CopyEngine(store: store, auditDirectory: root.appendingPathComponent("audit"))
        let completed = try await recoveryEngine.recover(failedJob, request: request) { _ in }
        XCTAssertEqual(completed.status, .completed)
        for destination in destinations {
            XCTAssertEqual(try Data(contentsOf: destination.appendingPathComponent("clip.dat")), payload)
        }
        let events = try await store.events(jobID: completed.id)
        XCTAssertTrue(events.contains { $0.eventType == "checkpoint_restored" })
        XCTAssertTrue(events.contains { $0.eventType == "job_recovery_started" })
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MediaBridgeIntegration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}

final class TestModeWorkspaceTests: XCTestCase {
    func testDemoWorkspaceSeedsIsolatedContentAndRunsCopy() async throws {
        let container = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaBridgeTestMode-\(UUID().uuidString)", isDirectory: true)
        let testRoot = container.appendingPathComponent("TestMode", isDirectory: true)
        let productionSentinel = container.appendingPathComponent("Production/keep.txt")
        try FileManager.default.createDirectory(at: productionSentinel.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("production-data".utf8).write(to: productionSentinel)
        addTeardownBlock { try? FileManager.default.removeItem(at: container) }

        let store = try CatalogStore(databaseURL: testRoot.appendingPathComponent("catalog.sqlite"))
        let audit = testRoot.appendingPathComponent("audit", isDirectory: true)
        let setup = try await TestModeWorkspace.prepare(at: testRoot, store: store, auditDirectory: audit)

        XCTAssertTrue(setup.source.path.hasPrefix(testRoot.path + "/"))
        XCTAssertTrue(setup.destinations.allSatisfy { $0.path.hasPrefix(testRoot.path + "/") })
        let seededJobs = try await store.jobs()
        let seededAssets = try await store.assets()
        XCTAssertEqual(seededJobs.count, 1)
        XCTAssertEqual(seededAssets.count, 3)
        XCTAssertEqual(try String(contentsOf: productionSentinel, encoding: .utf8), "production-data")

        var policy = CopyPolicy()
        policy.requireIndependentDestinations = false
        policy.requiredDestinationCount = 2
        policy.generateMHL = false
        policy.generateJSONReport = false
        policy.generateCSVReport = false
        policy.generatePDFReport = false
        let request = CopyRequest(
            projectName: "测试模式集成任务",
            source: setup.source,
            destinations: setup.destinations,
            policy: policy
        )
        let engine = CopyEngine(store: store, auditDirectory: audit)
        let completed = try await engine.execute(request) { _ in }
        XCTAssertEqual(completed.status, .completed)
        XCTAssertEqual(completed.verifiedFiles, 3)
        for destination in setup.destinations {
            XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("DCIM/100MEDIA/A001C001_260803.mov").path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("STILLS/Location_Reference.png").path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("AUDIO/Scene_12_Take_03.wav").path))
        }
        XCTAssertEqual(try String(contentsOf: productionSentinel, encoding: .utf8), "production-data")

        let secondSetup = try await TestModeWorkspace.prepare(at: testRoot, store: store, auditDirectory: audit)
        XCTAssertNotEqual(secondSetup.destinations.first, setup.destinations.first)
        let finalJobs = try await store.jobs()
        XCTAssertEqual(finalJobs.count, 2)
    }
}
