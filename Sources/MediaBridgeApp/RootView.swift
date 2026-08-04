import MediaBridgeCore
import SwiftUI

@MainActor
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(AppSection.allCases, selection: $model.selectedSection) { section in
                Label(section.rawValue, systemImage: section.icon)
                    .tag(section)
            }
            .navigationTitle("MediaBridge")
            .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 260)
            .safeAreaInset(edge: .bottom) {
                SidebarStatusView(job: model.currentJob)
            }
        } detail: {
            VStack(spacing: 0) {
                if model.isTestMode {
                    TestModeBanner(rootPath: model.testModeRootPath)
                }

                Group {
                    switch model.selectedSection {
                    case .newJob: NewJobView()
                    case .active: ActiveJobView()
                    case .media: MediaBrowserView()
                    case .history: HistoryView()
                    case .workflows: WorkflowView()
                    case .plugins: PluginsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(MBColor.canvas)
            }
            .navigationTitle(model.selectedSection.rawValue)
        }
        .navigationSplitViewStyle(.balanced)
        .alert("MediaBridge", isPresented: errorBinding) {
            Button("好") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "未知错误")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )
    }
}

private struct TestModeBanner: View {
    let rootPath: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "testtube.2")
                .accessibilityHidden(true)
            Text("测试模式")
                .fontWeight(.semibold)
            Text("示例任务、目录库和文件均与实际工作模式隔离")
            Spacer()
            Text(rootPath)
                .font(.caption.monospaced())
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .foregroundStyle(.black.opacity(0.82))
        .background(MBColor.warning)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("测试模式。示例任务、目录库和文件均与实际工作模式隔离。")
    }
}

private struct SidebarStatusView: View {
    let job: CopyJob?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            if let job {
                HStack {
                    Circle()
                        .fill(job.status == .completed ? MBColor.safety : MBColor.source)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(job.projectName)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(MBFormat.percent(job.overallProgress))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else {
                Label("没有活动任务", systemImage: "circle.dashed")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .background(.bar)
    }
}
