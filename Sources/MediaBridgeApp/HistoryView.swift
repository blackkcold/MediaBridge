import MediaBridgeCore
import SwiftUI

@MainActor
struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HSplitView {
            Group {
                if model.jobs.isEmpty {
                    ContentUnavailableView(
                        "没有历史任务",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("已开始的任务会持久化到本地目录库。")
                    )
                } else {
                    Table(model.jobs, selection: $model.selectedJobID) {
                        TableColumn("项目") { job in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(job.projectName).font(.headline)
                                Text(job.createdAt, format: .dateTime.year().month().day().hour().minute())
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .width(min: 170, ideal: 230)
                        TableColumn("状态") { job in
                            StatusPill(text: job.status.rawValue, color: job.status == .completed ? MBColor.safety : MBColor.warning)
                        }
                        .width(100)
                        TableColumn("文件") { job in
                            Text("\(job.verifiedFiles) / \(job.totalFiles)").monospacedDigit()
                        }
                        .width(80)
                        TableColumn("大小") { job in
                            Text(MBFormat.byteCount(job.totalBytes)).monospacedDigit()
                        }
                        .width(100)
                    }
                    .tableStyle(.inset)
                }
            }
            .frame(minWidth: 440)

            HistoryDetailView(
                job: model.selectedJob,
                transfers: model.selectedJobTransfers,
                events: model.selectedJobEvents,
                diffs: model.selectedJobDiffs
            )
            .frame(minWidth: 420)
        }
        .onChange(of: model.selectedJobID) { _, _ in Task { await model.loadSelectedJob() } }
        .toolbar {
            if let job = model.selectedJob,
               job.status == .recoverableFailed || job.status == .cancelled {
                ToolbarItem {
                    Button("恢复任务", systemImage: "arrow.clockwise.circle.fill", action: model.recoverSelectedJob)
                }
            }
            ToolbarItem {
                Button("刷新", systemImage: "arrow.clockwise") { Task { await model.refreshAll() } }
            }
        }
    }
}

private struct HistoryDetailView: View {
    let job: CopyJob?
    let transfers: [TransferRecord]
    let events: [AuditEvent]
    let diffs: [AssetDiff]
    @State private var tab = DetailTab.timeline

    enum DetailTab: String, CaseIterable, Identifiable {
        case timeline = "时间线"
        case files = "文件"
        case verification = "校验"
        case audit = "审计"
        case diff = "差异"
        var id: String { rawValue }
    }

    var body: some View {
        if let job {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(job.projectName).font(.title.weight(.semibold))
                    Text(job.id.uuidString).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    Picker("详情", selection: $tab) {
                        ForEach(DetailTab.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(18)
                Divider()
                switch tab {
                case .timeline: TimelineList(events: events)
                case .files: TransferList(transfers: transfers, showChecksums: false)
                case .verification: TransferList(transfers: transfers, showChecksums: true)
                case .audit: AuditSummary(job: job, events: events)
                case .diff: DiffList(diffs: diffs)
                }
            }
        } else {
            ContentUnavailableView("选择历史任务", systemImage: "clock")
        }
    }
}

private struct DiffList: View {
    let diffs: [AssetDiff]

    var body: some View {
        if diffs.isEmpty {
            ContentUnavailableView("没有差异", systemImage: "equal.circle", description: Text("未找到可比较的历史变化。"))
        } else {
            List(diffs) { diff in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        StatusPill(text: diff.kind.rawValue, color: color(diff.kind))
                        Text(diff.newPath ?? diff.oldPath ?? "未知路径").font(.headline).lineLimit(1)
                    }
                    if diff.kind == .renamed, let oldPath = diff.oldPath, let newPath = diff.newPath {
                        Text("\(oldPath) → \(newPath)").font(.caption.monospaced()).textSelection(.enabled)
                    }
                    Text(diff.detail).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            .listStyle(.inset)
        }
    }

    private func color(_ kind: AssetDiffKind) -> Color {
        switch kind {
        case .added: MBColor.safety
        case .missing: MBColor.danger
        case .changed: MBColor.warning
        case .renamed: MBColor.source
        case .unknown: .secondary
        }
    }
}

private struct TimelineList: View {
    let events: [AuditEvent]

    var body: some View {
        List(events) { event in
            HStack(alignment: .top, spacing: 12) {
                Text(event.timestampUTC, format: .dateTime.hour().minute().second())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 68, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.eventType.replacingOccurrences(of: "_", with: " "))
                        .font(.headline)
                    if !event.payload.isEmpty {
                        Text(event.payload.sorted(by: { $0.key < $1.key }).map { "\($0.key): \($0.value)" }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
        .listStyle(.inset)
    }
}

private struct TransferList: View {
    let transfers: [TransferRecord]
    let showChecksums: Bool

    var body: some View {
        List(transfers) { transfer in
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(transfer.relativePath).font(.headline).lineLimit(1)
                    Spacer()
                    StatusPill(text: transfer.phase.rawValue, color: transfer.phase == .committed ? MBColor.safety : MBColor.warning)
                }
                Text(transfer.destinationPath).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if showChecksums, let checksum = transfer.destinationChecksums {
                    Text("XXH64 \(checksum.xxh64)")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    if let sha = checksum.sha256 {
                        Text("SHA-256 \(sha)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .listStyle(.inset)
    }
}

private struct AuditSummary: View {
    let job: CopyJob
    let events: [AuditEvent]

    var body: some View {
        Form {
            Section("审计链") {
                LabeledContent("事件数", value: "\(events.count)")
                LabeledContent("链头", value: job.auditHeadHash ?? "未密封")
                Text(job.auditHeadHash ?? "")
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
            }
            Section("策略快照") {
                LabeledContent("校验", value: job.policy.verification.rawValue)
                LabeledContent("必需目标", value: "\(job.policy.requiredDestinationCount)")
                LabeledContent("MHL", value: job.policy.generateMHL ? "开启" : "关闭")
                LabeledContent("工作流", value: "\(job.workflowID) v\(job.workflowVersion)")
            }
            Section {
                Text("审计事件使用规范化 JSON 编码与 SHA-256 前向哈希链；MHL 清单与应用审计分层保存。")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
