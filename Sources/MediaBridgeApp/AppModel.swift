import Foundation
import MediaBridgeCore
import Observation
import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
    var icon: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.stars.fill"
        }
    }
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum OperatingMode: String, Sendable {
    case production
    case test
}

enum AssetCategoryFilter: String, CaseIterable, Identifiable {
    case all
    case video
    case image
    case audio
    case other

    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "全部"
        case .video: "视频"
        case .image: "图片"
        case .audio: "音频"
        case .other: "其他"
        }
    }
    var icon: String {
        switch self {
        case .all: "rectangle.stack"
        case .video: "film"
        case .image: "photo"
        case .audio: "waveform"
        case .other: "doc"
        }
    }

    func includes(_ asset: MediaAsset) -> Bool {
        switch self {
        case .all: true
        case .video: asset.mediaKind == "video"
        case .image: asset.mediaKind == "image"
        case .audio: asset.mediaKind == "audio"
        case .other: !["video", "image", "audio"].contains(asset.mediaKind)
        }
    }
}

struct SourceFolderSummary: Identifiable, Hashable {
    let id: String
    let name: String
    let fileCount: Int
    let totalBytes: Int64
}

enum AppSection: String, Identifiable, CaseIterable {
    case newJob = "新任务"
    case active = "执行"
    case media = "素材"
    case history = "历史"
    case workflows = "工作流"
    case plugins = "插件"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .newJob: "square.and.arrow.down"
        case .active: "waveform.path.ecg"
        case .media: "rectangle.stack"
        case .history: "clock.arrow.circlepath"
        case .workflows: "point.3.connected.trianglepath.dotted"
        case .plugins: "puzzlepiece.extension"
        }
    }
}

@Observable
@MainActor
final class AppModel {
    private enum PreferenceKey {
        static let appearance = "mediabridge.appearance"
        static let testMode = "mediabridge.developer.test-mode"
    }

    private struct RuntimePaths {
        let root: URL
        let catalog: URL
        let audit: URL
        let thumbnails: URL
        let plugins: URL
    }

    private struct RuntimeContext {
        let paths: RuntimePaths
        let store: CatalogStore
        let engine: CopyEngine
        let thumbnailService: ThumbnailService
        let pluginRegistry: PluginRegistry
    }

    private struct SourceInspection: Sendable {
        let files: [SourceFile]
        let volume: StorageVolume?
        let errorMessage: String?
    }

    var appearanceMode: AppearanceMode {
        didSet { defaults.set(appearanceMode.rawValue, forKey: PreferenceKey.appearance) }
    }
    private(set) var operatingMode: OperatingMode
    var isSwitchingMode = false
    var selectedSection: AppSection = .newJob
    var projectName = ""
    var sourceURL: URL?
    var destinationURLs: [URL] = []
    var policy = CopyPolicy()
    var workflow = WorkflowTemplate.strictDualDestination
    var preflight: PreflightResult?
    var currentJob: CopyJob?
    var progressMessage = "等待创建任务"
    var jobs: [CopyJob] = []
    var assets: [MediaAsset] = []
    var searchText = ""
    var assetCategoryFilter: AssetCategoryFilter = .all
    var selectedAssetID: UUID?
    var sourcePreviewFiles: [SourceFile] = []
    var sourceFolders: [SourceFolderSummary] = []
    var selectedSourceFolderKeys: Set<String> = []
    var sourcePreviewSearch = ""
    var sourceVolume: StorageVolume?
    var destinationVolumes: [String: StorageVolume] = [:]
    var sourcePreviewError: String?
    var isLoadingSourcePreview = false
    var isDetectingDestinations = false
    var selectedJobID: UUID?
    var selectedJobTransfers: [TransferRecord] = []
    var selectedJobEvents: [AuditEvent] = []
    var selectedJobDiffs: [AssetDiff] = []
    var plugins: [PluginManifest] = []
    var errorMessage: String?
    var isPreflighting = false
    var isPaused = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let applicationSupportBase: URL
    @ObservationIgnored private let cachesBase: URL
    @ObservationIgnored private var runtimePaths: RuntimePaths
    @ObservationIgnored private var store: CatalogStore?
    @ObservationIgnored private var engine: CopyEngine
    @ObservationIgnored private var thumbnailService: ThumbnailService?
    @ObservationIgnored private let proxyService = ProxyService()
    @ObservationIgnored private var pluginRegistry: PluginRegistry
    @ObservationIgnored private var jobTask: Task<Void, Never>?
    @ObservationIgnored private var sourceInspectionTask: Task<Void, Never>?
    @ObservationIgnored private var destinationInspectionTask: Task<Void, Never>?
    @ObservationIgnored private var securityScopedURLs: [URL] = []

    init(
        defaults: UserDefaults = .standard,
        applicationSupportBase: URL? = nil,
        cachesBase: URL? = nil
    ) {
        let resolvedApplicationSupport = applicationSupportBase
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let resolvedCaches = cachesBase
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let initialMode: OperatingMode = defaults.bool(forKey: PreferenceKey.testMode) ? .test : .production
        self.defaults = defaults
        self.applicationSupportBase = resolvedApplicationSupport
        self.cachesBase = resolvedCaches
        self.appearanceMode = defaults.string(forKey: PreferenceKey.appearance)
            .flatMap(AppearanceMode.init(rawValue:)) ?? .system
        self.operatingMode = initialMode

        do {
            let runtime = try Self.makeRuntime(
                mode: initialMode,
                applicationSupportBase: resolvedApplicationSupport,
                cachesBase: resolvedCaches
            )
            self.runtimePaths = runtime.paths
            self.store = runtime.store
            self.engine = runtime.engine
            self.thumbnailService = runtime.thumbnailService
            self.pluginRegistry = runtime.pluginRegistry
        } catch {
            let fallbackPaths = Self.paths(
                for: initialMode,
                applicationSupportBase: resolvedApplicationSupport,
                cachesBase: resolvedCaches
            )
            self.runtimePaths = fallbackPaths
            self.store = nil
            self.engine = CopyEngine(auditDirectory: fallbackPaths.audit)
            self.thumbnailService = nil
            self.pluginRegistry = PluginRegistry()
            self.errorMessage = error.localizedDescription
        }
        Task { await loadCurrentMode() }
    }

    var isTestMode: Bool { operatingMode == .test }
    var testModeRootPath: String { Self.paths(for: .test, applicationSupportBase: applicationSupportBase, cachesBase: cachesBase).root.path }

    var canPreflight: Bool {
        sourceURL != nil
            && !destinationURLs.isEmpty
            && !projectName.trimmingCharacters(in: .whitespaces).isEmpty
            && !isLoadingSourcePreview
            && (sourceFolders.isEmpty || selectedSourceFileCount > 0)
    }

    var canStart: Bool {
        canPreflight && preflight?.canStart == true && currentJob?.status.isRunning != true
    }

    var selectedAsset: MediaAsset? { assets.first { $0.id == selectedAssetID } }
    var selectedJob: CopyJob? { jobs.first { $0.id == selectedJobID } }
    var filteredAssets: [MediaAsset] { assets.filter(assetCategoryFilter.includes) }
    var filteredSourcePreviewFiles: [SourceFile] {
        let query = sourcePreviewSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return sourcePreviewFiles.filter { file in
            selectedSourceFolderKeys.contains(file.topLevelFolderKey)
                && (query.isEmpty || file.relativePath.localizedCaseInsensitiveContains(query))
        }
    }
    var selectedSourceFileCount: Int {
        sourcePreviewFiles.lazy.filter { self.selectedSourceFolderKeys.contains($0.topLevelFolderKey) }.count
    }
    var selectedSourceBytes: Int64 {
        sourcePreviewFiles.lazy
            .filter { self.selectedSourceFolderKeys.contains($0.topLevelFolderKey) }
            .reduce(0) { $0 + $1.size }
    }

    func setSource(_ url: URL) {
        guard isURLAllowedInCurrentMode(url) else {
            errorMessage = "测试模式只能使用隔离测试目录内的源和目标。"
            return
        }
        retainSecurityScope(for: url)
        sourceURL = url
        sourceInspectionTask?.cancel()
        sourcePreviewFiles = []
        sourceFolders = []
        selectedSourceFolderKeys = []
        sourcePreviewSearch = ""
        sourceVolume = nil
        sourcePreviewError = nil
        preflight = nil
        sourceInspectionTask = Task { [weak self] in
            await self?.inspectSource(url)
        }
    }

    func addDestinations(_ urls: [URL]) {
        let accepted = urls.filter(isURLAllowedInCurrentMode)
        if accepted.count != urls.count {
            errorMessage = "已忽略测试目录之外的目标；测试模式不会访问真实工作路径。"
        }
        for url in accepted where !destinationURLs.contains(where: { $0.standardizedFileURL == url.standardizedFileURL }) {
            retainSecurityScope(for: url)
            destinationURLs.append(url)
        }
        preflight = nil
        inspectDestinations()
    }

    func removeDestination(_ url: URL) {
        destinationURLs.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        url.stopAccessingSecurityScopedResource()
        securityScopedURLs.removeAll { $0 == url }
        destinationVolumes[url.standardizedFileURL.path] = nil
        preflight = nil
        inspectDestinations()
    }

    func setSourceFolder(_ key: String, included: Bool) {
        if included { selectedSourceFolderKeys.insert(key) }
        else { selectedSourceFolderKeys.remove(key) }
        preflight = nil
    }

    func selectAllSourceFolders() {
        selectedSourceFolderKeys = Set(sourceFolders.map(\.id))
        preflight = nil
    }

    func clearSourceFolderSelection() {
        selectedSourceFolderKeys.removeAll()
        preflight = nil
    }

    func destinationVolume(for url: URL) -> StorageVolume? {
        destinationVolumes[url.standardizedFileURL.path]
    }

    func runPreflight() async {
        guard let request = makeRequest() else { return }
        isPreflighting = true
        errorMessage = nil
        progressMessage = "正在扫描源文件并核对设备拓扑"
        let result = await Task.detached(priority: .userInitiated) {
            PreflightEngine().evaluate(request)
        }.value
        preflight = result
        isPreflighting = false
        progressMessage = result.canStart ? "预检通过，可以开始安全复制" : "预检发现阻断项"
    }

    func startJob() {
        guard let request = makeRequest(), canStart else { return }
        selectedSection = .active
        errorMessage = nil
        jobTask?.cancel()
        jobTask = Task { [weak self] in
            guard let self else { return }
            do {
                let job = try await engine.execute(request) { progress in
                    await MainActor.run {
                        self.currentJob = progress.job
                        self.progressMessage = progress.message
                    }
                }
                currentJob = job
                await refreshAll()
            } catch {
                errorMessage = error.localizedDescription
                await refreshAll()
            }
        }
    }

    func setTestModeEnabled(_ enabled: Bool) {
        Task { await switchOperatingMode(to: enabled ? .test : .production) }
    }

    func switchOperatingMode(to newMode: OperatingMode) async {
        guard newMode != operatingMode, !isSwitchingMode else { return }
        guard currentJob?.status.isRunning != true else {
            errorMessage = "请先暂停并取消当前任务，再切换工作模式。"
            return
        }
        isSwitchingMode = true
        defer { isSwitchingMode = false }
        do {
            let runtime = try Self.makeRuntime(
                mode: newMode,
                applicationSupportBase: applicationSupportBase,
                cachesBase: cachesBase
            )
            var testSetup: TestModeSetup?
            if newMode == .test {
                testSetup = try await TestModeWorkspace.prepare(
                    at: runtime.paths.root,
                    store: runtime.store,
                    auditDirectory: runtime.paths.audit
                )
            }
            jobTask?.cancel()
            releaseSecurityScopes()
            runtimePaths = runtime.paths
            store = runtime.store
            engine = runtime.engine
            thumbnailService = runtime.thumbnailService
            pluginRegistry = runtime.pluginRegistry
            operatingMode = newMode
            defaults.set(newMode == .test, forKey: PreferenceKey.testMode)
            resetVisibleState()
            if let testSetup {
                applyTestSetup(testSetup)
                await inspectSource(testSetup.source)
                inspectDestinations()
            }
            await refreshAll()
            progressMessage = newMode == .test ? "已进入隔离测试模式" : "已返回实际工作模式"
        } catch {
            errorMessage = "无法切换工作模式：\(error.localizedDescription)"
        }
    }

    func recoverSelectedJob() {
        guard let job = selectedJob,
              job.status == .recoverableFailed || job.status == .cancelled
        else { return }
        let request = CopyRequest(
            projectName: job.projectName,
            source: URL(fileURLWithPath: job.sourcePath),
            destinations: job.destinationPaths.map(URL.init(fileURLWithPath:)),
            policy: job.policy,
            workflow: .strictDualDestination
        )
        selectedSection = .active
        currentJob = job
        errorMessage = nil
        jobTask?.cancel()
        jobTask = Task { [weak self] in
            guard let self else { return }
            do {
                currentJob = try await engine.recover(job, request: request) { progress in
                    await MainActor.run {
                        self.currentJob = progress.job
                        self.progressMessage = progress.message
                    }
                }
                await refreshAll()
            } catch {
                errorMessage = error.localizedDescription
                await refreshAll()
            }
        }
    }

    func togglePause() {
        isPaused.toggle()
        Task {
            if isPaused { await engine.pause() }
            else { await engine.resume() }
        }
    }

    func cancelJob() {
        jobTask?.cancel()
        isPaused = false
    }

    func refreshAll() async {
        if let store {
            jobs = (try? await store.jobs()) ?? []
            assets = (try? await store.assets(search: searchText)) ?? []
        }
        await refreshPlugins()
    }

    func refreshAssets() async {
        guard let store else { return }
        assets = (try? await store.assets(search: searchText)) ?? []
    }

    func loadSelectedJob() async {
        guard let selectedJobID, let store else { return }
        selectedJobTransfers = (try? await store.transfers(jobID: selectedJobID)) ?? []
        selectedJobEvents = (try? await store.events(jobID: selectedJobID)) ?? []
        let comparison = jobs.first { $0.id != selectedJobID && $0.status == .completed }
        if let comparison {
            let old = (try? await store.transfers(jobID: comparison.id)) ?? []
            selectedJobDiffs = DiffService.compare(old: old, new: selectedJobTransfers)
        } else {
            selectedJobDiffs = []
        }
    }

    func updateAsset(_ asset: MediaAsset, rating: Int? = nil, colorLabel: String? = nil) async {
        guard let store else { return }
        var updated = asset
        if let rating { updated.rating = min(max(rating, 0), 5) }
        if let colorLabel { updated.colorLabel = colorLabel.isEmpty ? nil : colorLabel }
        do {
            try await store.save(asset: updated)
            if let index = assets.firstIndex(where: { $0.id == updated.id }) { assets[index] = updated }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshPlugins(extraDirectory: URL? = nil) async {
        var directories = [runtimePaths.plugins]
        if let extraDirectory {
            retainSecurityScope(for: extraDirectory)
            directories.append(extraDirectory)
        }
        try? await pluginRegistry.discover(in: directories)
        plugins = await pluginRegistry.manifests
    }

    func thumbnailURL(for asset: MediaAsset) async -> URL? {
        try? await thumbnailService?.thumbnail(for: asset)
    }

    func generateProxy(for asset: MediaAsset) async {
        let source = URL(fileURLWithPath: asset.absolutePath)
        let destination = source.deletingLastPathComponent()
            .appendingPathComponent("MediaBridge Proxies", isDirectory: true)
            .appendingPathComponent(source.deletingPathExtension().lastPathComponent + "_proxy.mp4")
        do {
            _ = try await proxyService.generate1080pProxy(for: source, output: destination)
            progressMessage = "代理已生成：\(destination.lastPathComponent)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func inspectSource(_ url: URL) async {
        isLoadingSourcePreview = true
        sourcePreviewError = nil
        let inspection = await Task.detached(priority: .userInitiated) {
            let volume = try? DeviceDiscovery.volume(for: url)
            do {
                return SourceInspection(
                    files: try PreflightEngine().scanSource(url),
                    volume: volume,
                    errorMessage: nil
                )
            } catch {
                return SourceInspection(files: [], volume: volume, errorMessage: error.localizedDescription)
            }
        }.value
        guard !Task.isCancelled,
              sourceURL?.standardizedFileURL == url.standardizedFileURL
        else { return }
        sourcePreviewFiles = inspection.files
        sourceFolders = Self.summarizeSourceFolders(inspection.files)
        selectedSourceFolderKeys = Set(sourceFolders.map(\.id))
        sourceVolume = inspection.volume
        sourcePreviewError = inspection.errorMessage
        isLoadingSourcePreview = false
        preflight = nil
    }

    private func inspectDestinations() {
        destinationInspectionTask?.cancel()
        let urls = destinationURLs
        guard !urls.isEmpty else {
            destinationVolumes = [:]
            isDetectingDestinations = false
            return
        }
        isDetectingDestinations = true
        destinationInspectionTask = Task { [weak self] in
            let volumes = await Task.detached(priority: .utility) {
                let pairs: [(String, StorageVolume)] = urls.compactMap { url -> (String, StorageVolume)? in
                    guard let volume = try? DeviceDiscovery.volume(for: url) else { return nil }
                    return (url.standardizedFileURL.path, volume)
                }
                return Dictionary(uniqueKeysWithValues: pairs)
            }.value
            guard !Task.isCancelled, let self else { return }
            destinationVolumes = volumes
            isDetectingDestinations = false
        }
    }

    private static func summarizeSourceFolders(_ files: [SourceFile]) -> [SourceFolderSummary] {
        Dictionary(grouping: files, by: \.topLevelFolderKey)
            .map { key, files in
                SourceFolderSummary(
                    id: key,
                    name: key == "." ? "根目录文件" : key,
                    fileCount: files.count,
                    totalBytes: files.reduce(0) { $0 + $1.size }
                )
            }
            .sorted { lhs, rhs in
                if lhs.id == "." { return true }
                if rhs.id == "." { return false }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    private func makeRequest() -> CopyRequest? {
        guard let sourceURL else { return nil }
        var requestPolicy = policy
        if !sourceFolders.isEmpty {
            let allFolders = Set(sourceFolders.map(\.id))
            requestPolicy.includedSourceFolders = selectedSourceFolderKeys == allFolders
                ? nil
                : selectedSourceFolderKeys.sorted()
        }
        return CopyRequest(
            projectName: projectName.trimmingCharacters(in: .whitespacesAndNewlines),
            source: sourceURL,
            destinations: destinationURLs,
            policy: requestPolicy,
            workflow: workflow
        )
    }

    private func loadCurrentMode() async {
        if operatingMode == .test, let store {
            do {
                let setup = try await TestModeWorkspace.prepare(
                    at: runtimePaths.root,
                    store: store,
                    auditDirectory: runtimePaths.audit
                )
                applyTestSetup(setup)
                await inspectSource(setup.source)
                inspectDestinations()
            } catch {
                errorMessage = "测试示例初始化失败：\(error.localizedDescription)"
            }
        }
        await refreshAll()
    }

    private func applyTestSetup(_ setup: TestModeSetup) {
        projectName = "测试模式 · 新安全复制任务"
        sourceURL = setup.source
        destinationURLs = setup.destinations
        policy.requireIndependentDestinations = false
        policy.requiredDestinationCount = 2
        preflight = nil
        selectedSection = .newJob
    }

    private func resetVisibleState() {
        selectedSection = .newJob
        projectName = ""
        sourceURL = nil
        destinationURLs = []
        policy = CopyPolicy()
        workflow = .strictDualDestination
        preflight = nil
        currentJob = nil
        progressMessage = "等待创建任务"
        jobs = []
        assets = []
        searchText = ""
        assetCategoryFilter = .all
        selectedAssetID = nil
        sourceInspectionTask?.cancel()
        destinationInspectionTask?.cancel()
        sourcePreviewFiles = []
        sourceFolders = []
        selectedSourceFolderKeys = []
        sourcePreviewSearch = ""
        sourceVolume = nil
        destinationVolumes = [:]
        sourcePreviewError = nil
        isLoadingSourcePreview = false
        isDetectingDestinations = false
        selectedJobID = nil
        selectedJobTransfers = []
        selectedJobEvents = []
        selectedJobDiffs = []
        plugins = []
        isPaused = false
    }

    private func isURLAllowedInCurrentMode(_ url: URL) -> Bool {
        guard operatingMode == .test else { return true }
        let root = runtimePaths.root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path == root || path.hasPrefix(root + "/")
    }

    private func releaseSecurityScopes() {
        for url in securityScopedURLs { url.stopAccessingSecurityScopedResource() }
        securityScopedURLs.removeAll()
    }

    private func retainSecurityScope(for url: URL) {
        if url.startAccessingSecurityScopedResource() { securityScopedURLs.append(url) }
    }

    private static func makeRuntime(
        mode: OperatingMode,
        applicationSupportBase: URL,
        cachesBase: URL
    ) throws -> RuntimeContext {
        let paths = paths(for: mode, applicationSupportBase: applicationSupportBase, cachesBase: cachesBase)
        let store = try CatalogStore(databaseURL: paths.catalog)
        let thumbnailService = try ThumbnailService(cacheDirectory: paths.thumbnails)
        return .init(
            paths: paths,
            store: store,
            engine: CopyEngine(store: store, auditDirectory: paths.audit),
            thumbnailService: thumbnailService,
            pluginRegistry: PluginRegistry()
        )
    }

    private static func paths(
        for mode: OperatingMode,
        applicationSupportBase: URL,
        cachesBase: URL
    ) -> RuntimePaths {
        let productionRoot = applicationSupportBase.appendingPathComponent("MediaBridge", isDirectory: true)
        if mode == .test {
            let root = productionRoot.appendingPathComponent("TestMode", isDirectory: true)
            return .init(
                root: root,
                catalog: root.appendingPathComponent("catalog.sqlite"),
                audit: root.appendingPathComponent("audit", isDirectory: true),
                thumbnails: root.appendingPathComponent("cache/thumbnails", isDirectory: true),
                plugins: root.appendingPathComponent("plugins", isDirectory: true)
            )
        }
        return .init(
            root: productionRoot,
            catalog: productionRoot.appendingPathComponent("catalog.sqlite"),
            audit: productionRoot.appendingPathComponent("audit", isDirectory: true),
            thumbnails: cachesBase.appendingPathComponent("MediaBridge/Thumbnails", isDirectory: true),
            plugins: productionRoot.appendingPathComponent("Plugins", isDirectory: true)
        )
    }
}
