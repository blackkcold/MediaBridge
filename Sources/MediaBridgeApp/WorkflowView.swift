import MediaBridgeCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct WorkflowView: View {
    @Environment(AppModel.self) private var model
    @State private var advancedMode = false
    @State private var showImporter = false
    @State private var showExporter = false

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(model.workflow.name)
                            .font(.largeTitle.weight(.bold))
                        Text("\(model.workflow.id) · v\(model.workflow.version) · schema \(model.workflow.schemaVersion)")
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("编辑模式", selection: $advancedMode) {
                        Text("简单").tag(false)
                        Text("高级 DAG").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260)
                }

                if advancedMode {
                    AdvancedWorkflowPanel(workflow: model.workflow)
                } else {
                    SimpleWorkflowPanel(policy: $model.policy)
                }

                WorkflowSafetySummary(policy: model.policy, workflow: model.workflow)
            }
            .padding(28)
        }
        .toolbar {
            ToolbarItemGroup {
                Button("导入模板", systemImage: "square.and.arrow.down") { showImporter = true }
                Button("导出模板", systemImage: "square.and.arrow.up") { showExporter = true }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let imported = try JSONDecoder().decode(WorkflowTemplate.self, from: Data(contentsOf: url))
                _ = try imported.expandedOrder()
                model.workflow = imported
            } catch {
                model.errorMessage = "工作流导入失败：\(error.localizedDescription)"
            }
        }
        .fileExporter(
            isPresented: $showExporter,
            document: WorkflowFileDocument(workflow: model.workflow),
            contentType: .json,
            defaultFilename: "\(model.workflow.id)-v\(model.workflow.version).json"
        ) { result in
            if case .failure(let error) = result { model.errorMessage = "工作流导出失败：\(error.localizedDescription)" }
        }
    }
}

private struct SimpleWorkflowPanel: View {
    @Binding var policy: CopyPolicy

    var body: some View {
        Form {
            Section("复制与验证") {
                Stepper("必需目标数：\(policy.requiredDestinationCount)", value: $policy.requiredDestinationCount, in: 1...8)
                Picker("验证级别", selection: $policy.verification) {
                    Text("快速：XXH64 目标读回").tag(VerificationPolicy.fast)
                    Text("标准：XXH64 + SHA-256 目标读回").tag(VerificationPolicy.standard)
                    Text("严格：标准 + 源二次读取").tag(VerificationPolicy.strict)
                }
                Toggle("要求目标位于独立物理设备", isOn: $policy.requireIndependentDestinations)
            }
            Section("后处理") {
                Toggle("ASC MHL generation", isOn: $policy.generateMHL)
                Toggle("JSON 机器报告", isOn: $policy.generateJSONReport)
                Toggle("CSV 文件清单", isOn: $policy.generateCSVReport)
                Toggle("PDF 交接摘要", isOn: $policy.generatePDFReport)
                Toggle("自动生成代理", isOn: $policy.generateProxies)
            }
            Section("恢复") {
                Picker("分块大小", selection: $policy.chunkSize) {
                    Text("16 MiB").tag(16 * 1_024 * 1_024)
                    Text("32 MiB").tag(32 * 1_024 * 1_024)
                    Text("64 MiB").tag(64 * 1_024 * 1_024)
                }
            }
        }
        .formStyle(.grouped)
        .mbPanel()
    }
}

private struct AdvancedWorkflowPanel: View {
    let workflow: WorkflowTemplate

    private var orderedNodes: [WorkflowNode] { (try? workflow.expandedOrder()) ?? workflow.nodes }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("展开后的执行 DAG")
                    .font(.title2.weight(.semibold))
                Spacer()
                Text("策略哈希 \(workflow.documentHash.prefix(12))…")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            ForEach(orderedNodes) { node in
                HStack(spacing: 14) {
                    Image(systemName: "\(orderedNodes.firstIndex(of: node).map { $0 + 1 } ?? 0).circle.fill")
                        .font(.title2)
                        .foregroundStyle(node.priority >= 80 ? MBColor.safety : MBColor.source)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(node.id).font(.headline.monospaced())
                            StatusPill(text: node.type, color: node.priority >= 80 ? MBColor.safety : MBColor.source)
                        }
                        Text(node.dependencies.isEmpty ? "无依赖" : "依赖：\(node.dependencies.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("P\(node.priority)")
                        Text("并发 \(node.concurrencyLimit) · 重试 \(node.retryLimit) · \(node.failurePolicy.rawValue)")
                    }
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 9))
                .accessibilityElement(children: .combine)
            }
        }
        .mbPanel()
    }
}

private struct WorkflowFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let workflow: WorkflowTemplate

    init(workflow: WorkflowTemplate) { self.workflow = workflow }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        workflow = try JSONDecoder().decode(WorkflowTemplate.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return FileWrapper(regularFileWithContents: try encoder.encode(workflow))
    }
}

private struct WorkflowSafetySummary: View {
    let policy: CopyPolicy
    let workflow: WorkflowTemplate

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("安全影响", systemImage: "checkmark.shield.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(MBColor.safety)
            Label("所有目标完成全量读回后才原子提交", systemImage: "checkmark")
            Label("策略和工作流版本随任务冻结，不受后续编辑影响", systemImage: "checkmark")
            Label(policy.verification.rereadsSource ? "源将额外读取一次" : "源只读取一次并扇出到目标", systemImage: "info.circle")
            Label("解码、缩略图和代理任务失败不会影响复制核心", systemImage: "checkmark")
        }
        .mbPanel()
    }
}
