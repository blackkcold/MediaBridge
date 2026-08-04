import MediaBridgeCore
import SwiftUI

@MainActor
struct ActiveJobView: View {
    @Environment(AppModel.self) private var model
    @State private var showCancelConfirmation = false

    var body: some View {
        if let job = model.currentJob {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    JobHeader(job: job, message: model.progressMessage)
                    StageProgressPanel(job: job)
                    HStack(spacing: 14) {
                        MetricCard(title: "文件", value: "\(job.verifiedFiles) / \(job.totalFiles)", icon: "doc.on.doc", tint: MBColor.source)
                        MetricCard(title: "吞吐", value: MBFormat.speed(job.throughputBytesPerSecond), icon: "speedometer", tint: MBColor.safety)
                        MetricCard(title: "警告", value: "\(job.warningCount)", icon: "exclamationmark.triangle", tint: MBColor.warning)
                        MetricCard(title: "错误", value: job.errorMessage == nil ? "0" : "1", icon: "xmark.octagon", tint: MBColor.danger)
                    }
                    DestinationStatusPanel(job: job)
                    HStack {
                        Button(model.isPaused ? "继续" : "暂停", systemImage: model.isPaused ? "play.fill" : "pause.fill") {
                            model.togglePause()
                        }
                        .disabled(!job.status.isRunning || job.status == .completed)
                        Button("取消任务", systemImage: "xmark", role: .destructive) {
                            showCancelConfirmation = true
                        }
                        .disabled(!job.status.isRunning)
                        Spacer()
                        if job.status == .completed {
                            Label("所有必需目标均已完整读回并提交", systemImage: "checkmark.shield.fill")
                                .foregroundStyle(MBColor.safety)
                        }
                    }
                }
                .padding(28)
            }
            .confirmationDialog("取消当前安全复制任务？", isPresented: $showCancelConfirmation) {
                Button("取消任务并保留恢复数据", role: .destructive, action: model.cancelJob)
                Button("继续任务", role: .cancel) {}
            } message: {
                Text("已验证并提交的文件不会被删除；目标临时区会保留，便于后续恢复。")
            }
        } else {
            ContentUnavailableView(
                "没有执行中的任务",
                systemImage: "waveform.path.ecg",
                description: Text("在“新任务”中完成预检后开始安全复制。")
            )
        }
    }
}

private struct JobHeader: View {
    let job: CopyJob
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(job.projectName)
                    .font(.largeTitle.weight(.bold))
                StatusPill(text: localizedStatus, color: statusColor)
                Spacer()
                Text(MBFormat.percent(job.overallProgress))
                    .font(.largeTitle.monospacedDigit().weight(.semibold))
            }
            Text(message)
                .font(.title3)
                .foregroundStyle(.secondary)
            if let path = job.currentRelativePath {
                Text(path)
                    .font(.body.monospaced())
                    .lineLimit(1)
                    .help(path)
            }
        }
    }

    private var localizedStatus: String {
        switch job.status {
        case .draft: "草稿"
        case .preflighting: "预检"
        case .ready: "就绪"
        case .copying: "复制"
        case .paused: "暂停"
        case .flushing: "刷新"
        case .verifying: "读回校验"
        case .sealing: "密封"
        case .completed: "完成"
        case .recoverableFailed: "可恢复失败"
        case .failed: "失败"
        case .cancelled: "已取消"
        }
    }

    private var statusColor: Color {
        switch job.status {
        case .completed: MBColor.safety
        case .recoverableFailed, .failed, .cancelled: MBColor.danger
        case .paused: MBColor.warning
        default: MBColor.source
        }
    }
}

private struct StageProgressPanel: View {
    let job: CopyJob

    var body: some View {
        VStack(spacing: 16) {
            StageProgressRow(
                title: "源读取 / 目标写入",
                detail: MBFormat.byteCount(job.copiedBytes),
                value: fraction(job.copiedBytes),
                color: MBColor.source,
                icon: "arrow.right.doc.on.clipboard"
            )
            StageProgressRow(
                title: "目标完整读回",
                detail: MBFormat.byteCount(job.verifiedBytes),
                value: fraction(job.verifiedBytes),
                color: MBColor.destination,
                icon: "checkmark.arrow.trianglehead.counterclockwise"
            )
            StageProgressRow(
                title: "原子提交",
                detail: MBFormat.byteCount(job.committedBytes),
                value: fraction(job.committedBytes),
                color: MBColor.safety,
                icon: "checkmark.seal"
            )
        }
        .mbPanel()
    }

    private func fraction(_ value: Int64) -> Double {
        guard job.totalBytes > 0 else { return 0 }
        return min(max(Double(value) / Double(job.totalBytes), 0), 1)
    }
}

private struct StageProgressRow: View {
    let title: String
    let detail: String
    let value: Double
    let color: Color
    let icon: String

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14) {
            GridRow {
                Label(title, systemImage: icon)
                    .frame(width: 170, alignment: .leading)
                ProgressView(value: value)
                    .tint(color)
                Text(detail)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 110, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(MBFormat.percent(value))，\(detail)")
    }
}

private struct DestinationStatusPanel: View {
    let job: CopyJob

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("目标状态")
                .font(.title2.weight(.semibold))
            ForEach(job.destinationPaths, id: \.self) { path in
                HStack {
                    Image(systemName: "externaldrive.fill")
                        .foregroundStyle(MBColor.destination)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(URL(fileURLWithPath: path).lastPathComponent)
                        Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    StatusPill(
                        text: job.status == .completed ? "已验证" : "任务中",
                        color: job.status == .completed ? MBColor.safety : MBColor.source
                    )
                }
                .accessibilityElement(children: .combine)
            }
        }
        .mbPanel()
    }
}
