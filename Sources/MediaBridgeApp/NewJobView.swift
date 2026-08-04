import MediaBridgeCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct NewJobView: View {
    @Environment(AppModel.self) private var model
    @State private var showSourceImporter = false
    @State private var showDestinationImporter = false

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                TextField("项目名称", text: $model.projectName)
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
                    .accessibilityLabel("项目名称")

                HStack(alignment: .top, spacing: 16) {
                    SourcePanel(
                        url: model.sourceURL,
                        volume: model.sourceVolume,
                        isLoading: model.isLoadingSourcePreview
                    ) { showSourceImporter = true }
                    DestinationPanel(
                        urls: model.destinationURLs,
                        volumes: model.destinationVolumes,
                        isLoading: model.isDetectingDestinations,
                        onAdd: { showDestinationImporter = true },
                        onRemove: model.removeDestination
                    )
                    PolicyPanel(policy: $model.policy)
                }

                SourcePreviewPanel()
                NamingPreview(projectName: model.projectName, sourceURL: model.sourceURL)
                PreflightPanel(
                    result: model.preflight,
                    isRunning: model.isPreflighting,
                    canRun: model.canPreflight,
                    onRun: { Task { await model.runPreflight() } }
                )

                HStack {
                    Label("MediaBridge 永远不会修改、删除或格式化源介质", systemImage: "lock.shield")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("开始安全复制", systemImage: "arrow.down.doc.fill", action: model.startJob)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .tint(MBColor.safety)
                        .disabled(!model.canStart)
                }
            }
            .padding(28)
        }
        .fileImporter(
            isPresented: $showSourceImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first { model.setSource(url) }
            if case .failure(let error) = result { model.errorMessage = error.localizedDescription }
        }
        .fileDialogMessage("选择只读源介质或素材目录")
        .fileDialogConfirmationLabel("选择源介质")
        .fileImporter(
            isPresented: $showDestinationImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { model.addDestinations(urls) }
            if case .failure(let error) = result { model.errorMessage = error.localizedDescription }
        }
        .fileDialogMessage("选择一个或多个独立目标盘目录")
        .fileDialogConfirmationLabel("添加目标")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("创建安全复制任务")
                .font(.largeTitle.weight(.bold))
            Text("先冻结源、目标与验证策略，再开始任何写入。")
                .font(.body)
                .foregroundStyle(.secondary)
        }
    }
}

private struct SourcePanel: View {
    let url: URL?
    let volume: StorageVolume?
    let isLoading: Bool
    let onSelect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("源介质", systemImage: "sdcard")
                .font(.headline)
                .foregroundStyle(MBColor.source)
            if let url {
                Text(url.lastPathComponent)
                    .font(.title3.weight(.semibold))
                Text(url.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                DeviceIdentityView(volume: volume, isLoading: isLoading)
            } else {
                ContentUnavailableView(
                    "未选择源",
                    systemImage: "sdcard",
                    description: Text("支持任意普通文件和目录")
                )
                .frame(maxHeight: 150)
            }
            Button("选择源介质…", systemImage: "folder", action: onSelect)
        }
        .frame(maxWidth: .infinity, minHeight: 215, alignment: .topLeading)
        .mbPanel()
    }
}

private struct DestinationPanel: View {
    let urls: [URL]
    let volumes: [String: StorageVolume]
    let isLoading: Bool
    let onAdd: () -> Void
    let onRemove: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("目标存储", systemImage: "externaldrive.badge.plus")
                .font(.headline)
                .foregroundStyle(MBColor.destination)
            if urls.isEmpty {
                ContentUnavailableView(
                    "未添加目标",
                    systemImage: "externaldrive",
                    description: Text("默认要求两个独立物理目标")
                )
                .frame(maxHeight: 120)
            } else {
                ForEach(urls, id: \.path) { url in
                    HStack(spacing: 8) {
                        Image(systemName: "externaldrive.fill")
                            .foregroundStyle(MBColor.destination)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent).lineLimit(1)
                            Text(url.path).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            DeviceIdentityView(
                                volume: volumes[url.standardizedFileURL.path],
                                isLoading: isLoading
                            )
                        }
                        Spacer(minLength: 4)
                        Button("移除 \(url.lastPathComponent)", systemImage: "xmark.circle") { onRemove(url) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                    }
                }
            }
            Button("添加目标…", systemImage: "plus", action: onAdd)
        }
        .frame(maxWidth: .infinity, minHeight: 215, alignment: .topLeading)
        .mbPanel()
    }
}

@MainActor
private struct SourcePreviewPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Label("源文件夹筛选与预览", systemImage: "folder.badge.gearshape")
                    .font(.title2.weight(.semibold))
                if model.sourceURL != nil, !model.isLoadingSourcePreview {
                    StatusPill(
                        text: "已选 \(model.selectedSourceFileCount) 个文件 · \(MBFormat.byteCount(model.selectedSourceBytes))",
                        color: model.selectedSourceFileCount > 0 ? MBColor.source : MBColor.warning
                    )
                }
                Spacer()
                TextField("筛选文件名或路径", text: $model.sourcePreviewSearch)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 190, idealWidth: 240, maxWidth: 300)
                    .disabled(model.sourceURL == nil)
            }

            if model.sourceURL == nil {
                ContentUnavailableView(
                    "选择源介质后预览",
                    systemImage: "folder",
                    description: Text("可按顶层文件夹决定安全复制范围，并预览其中的文件。")
                )
                .frame(maxWidth: .infinity, minHeight: 210)
            } else if model.isLoadingSourcePreview {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在扫描文件夹并识别设备…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 210)
            } else if let error = model.sourcePreviewError {
                ContentUnavailableView(
                    "无法预览源目录",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
                .frame(maxWidth: .infinity, minHeight: 210)
            } else {
                HSplitView {
                    folderFilter
                        .frame(minWidth: 200, idealWidth: 235, maxWidth: 290)
                    filePreview
                        .frame(minWidth: 520)
                }
                .frame(minHeight: 270, idealHeight: 320)
            }
        }
        .mbPanel()
    }

    private var folderFilter: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("复制文件夹")
                    .font(.headline)
                Spacer()
                Button("全选") { model.selectAllSourceFolders() }
                    .buttonStyle(.link)
                Button("清空") { model.clearSourceFolderSelection() }
                    .buttonStyle(.link)
            }
            List(model.sourceFolders) { folder in
                Toggle(isOn: folderBinding(folder.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(folder.name)
                            .lineLimit(1)
                        Text("\(folder.fileCount) 个文件 · \(MBFormat.byteCount(folder.totalBytes))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
                .accessibilityHint("控制该文件夹是否包含在安全复制任务中")
            }
            .listStyle(.sidebar)
        }
        .padding(.trailing, 8)
    }

    @ViewBuilder
    private var filePreview: some View {
        if model.filteredSourcePreviewFiles.isEmpty {
            ContentUnavailableView(
                model.selectedSourceFileCount == 0 ? "未选择文件夹" : "没有匹配的文件",
                systemImage: "doc.text.magnifyingglass",
                description: Text(model.selectedSourceFileCount == 0 ? "至少选择一个文件夹。" : "清除文件筛选条件后重试。")
            )
        } else {
            Table(model.filteredSourcePreviewFiles) {
                TableColumn("名称") { file in
                    Text(URL(fileURLWithPath: file.relativePath).lastPathComponent)
                        .lineLimit(1)
                        .help(file.relativePath)
                }
                .width(min: 150, ideal: 230)
                TableColumn("文件夹") { file in
                    Text(parentPath(of: file.relativePath))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .width(min: 100, ideal: 170)
                TableColumn("大小") { file in
                    Text(MBFormat.byteCount(file.size))
                        .monospacedDigit()
                }
                .width(min: 75, ideal: 95)
                TableColumn("创建时间") { file in
                    Text(MBFormat.timestamp(file.createdAt))
                        .monospacedDigit()
                }
                .width(min: 130, ideal: 155)
                TableColumn("修改时间") { file in
                    Text(MBFormat.timestamp(file.modifiedAt))
                        .monospacedDigit()
                }
                .width(min: 130, ideal: 155)
            }
            .tableStyle(.bordered(alternatesRowBackgrounds: true))
        }
    }

    private func folderBinding(_ key: String) -> Binding<Bool> {
        Binding(
            get: { model.selectedSourceFolderKeys.contains(key) },
            set: { model.setSourceFolder(key, included: $0) }
        )
    }

    private func parentPath(of relativePath: String) -> String {
        let components = relativePath.split(separator: "/")
        guard components.count > 1 else { return "根目录" }
        return components.dropLast().joined(separator: "/")
    }
}

private struct DeviceIdentityView: View {
    let volume: StorageVolume?
    let isLoading: Bool

    var body: some View {
        if let volume {
            HStack(spacing: 6) {
                Image(systemName: volume.isExternal ? "externaldrive.connected.to.line.below" : "internaldrive")
                    .foregroundStyle(volume.isExternal ? MBColor.source : .secondary)
                    .accessibilityHidden(true)
                Text(volume.isExternal ? "外接设备" : "内置存储")
                    .fontWeight(.semibold)
                if let connectionType = volume.connectionType, !connectionType.isEmpty {
                    Text("· \(connectionType)")
                        .foregroundStyle(.secondary)
                }
                if volume.isReadOnly {
                    Text("· 只读")
                        .foregroundStyle(MBColor.warning)
                }
            }
            .font(.caption2)
            .accessibilityElement(children: .combine)
        } else if isLoading {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("正在识别设备")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        } else {
            Label("设备类型未知", systemImage: "questionmark.circle")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

private struct PolicyPanel: View {
    @Binding var policy: CopyPolicy

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label("安全策略", systemImage: "checkmark.shield")
                .font(.headline)
                .foregroundStyle(MBColor.safety)
            Picker("校验级别", selection: $policy.verification) {
                Text("快速：XXH64").tag(VerificationPolicy.fast)
                Text("标准：双哈希").tag(VerificationPolicy.standard)
                Text("严格：源二次读回").tag(VerificationPolicy.strict)
            }
            Stepper("必需目标：\(policy.requiredDestinationCount)", value: $policy.requiredDestinationCount, in: 1...8)
            Toggle("独立物理设备", isOn: $policy.requireIndependentDestinations)
            Toggle("生成 MHL", isOn: $policy.generateMHL)
            Toggle("生成 PDF / JSON / CSV", isOn: reportBinding)
        }
        .frame(maxWidth: .infinity, minHeight: 215, alignment: .topLeading)
        .mbPanel()
    }

    private var reportBinding: Binding<Bool> {
        Binding(
            get: { policy.generatePDFReport || policy.generateJSONReport || policy.generateCSVReport },
            set: { value in
                policy.generatePDFReport = value
                policy.generateJSONReport = value
                policy.generateCSVReport = value
            }
        )
    }
}

private struct NamingPreview: View {
    let projectName: String
    let sourceURL: URL?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "textformat.alt")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("命名预览")
                .font(.headline)
            Text("\(projectName.isEmpty ? "PROJECT" : projectName)/\(sourceURL?.lastPathComponent ?? "SOURCE")")
                .font(.body.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mbPanel()
    }
}

private struct PreflightPanel: View {
    let result: PreflightResult?
    let isRunning: Bool
    let canRun: Bool
    let onRun: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("预检")
                    .font(.title2.weight(.semibold))
                if let result {
                    StatusPill(
                        text: result.canStart ? "全部通过" : "需要处理",
                        color: result.canStart ? MBColor.safety : MBColor.danger
                    )
                }
                Spacer()
                if isRunning { ProgressView().controlSize(.small) }
                Button("运行预检", systemImage: "checkmark.circle", action: onRun)
                    .disabled(!canRun || isRunning)
            }
            if let result {
                HStack(spacing: 18) {
                    Label("\(result.sourceFiles.count) 个文件", systemImage: "doc.on.doc")
                    Label(MBFormat.byteCount(result.totalBytes), systemImage: "sum")
                    Label("\(result.destinationDevices.count) 个目标卷", systemImage: "externaldrive.connected.to.line.below")
                }
                .foregroundStyle(.secondary)
                ForEach(result.issues) { issue in
                    PreflightIssueRow(issue: issue)
                }
                if result.issues.isEmpty {
                    Label("源可读、目标可写、容量与路径检查通过", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(MBColor.safety)
                }
            } else {
                Text("选择源和目标后运行预检。MediaBridge 在预检通过前不会开始复制。")
                    .foregroundStyle(.secondary)
            }
        }
        .mbPanel()
    }
}

private struct PreflightIssueRow: View {
    let issue: PreflightIssue

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(issue.title).font(.headline)
                Text(issue.detail).font(.callout).foregroundStyle(.secondary)
                if let recovery = issue.recoverySuggestion {
                    Text(recovery).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch issue.severity {
        case .information: "info.circle"
        case .warning: "exclamationmark.triangle.fill"
        case .blocking: "xmark.octagon.fill"
        }
    }

    private var color: Color {
        switch issue.severity {
        case .information: MBColor.source
        case .warning: MBColor.warning
        case .blocking: MBColor.danger
        }
    }
}
