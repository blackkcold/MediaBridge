import MediaBridgeCore
import SwiftUI

@MainActor
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        @Bindable var model = model
        TabView {
            Form {
                    Section("默认策略") {
                        Picker("验证级别", selection: $model.policy.verification) {
                            Text("快速").tag(VerificationPolicy.fast)
                            Text("标准").tag(VerificationPolicy.standard)
                            Text("严格").tag(VerificationPolicy.strict)
                        }
                        Stepper("必需目标：\(model.policy.requiredDestinationCount)", value: $model.policy.requiredDestinationCount, in: 1...8)
                        Toggle("要求独立物理设备", isOn: $model.policy.requireIndependentDestinations)
                    }
                    Section {
                        Text("任何未完成目标读回验证的文件都不会显示为完成。")
                            .foregroundStyle(.secondary)
                    }
            }
            .formStyle(.grouped)
            .tabItem { Label("安全", systemImage: "checkmark.shield") }

            Form {
                Section("界面主题") {
                    Picker("外观", selection: $model.appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.icon).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("当前生效", value: colorScheme == .dark ? "深色" : "浅色")
                }
                Section {
                    Text(model.appearanceMode == .system
                         ? "MediaBridge 正在监听并跟随 macOS 的深浅色外观变化。"
                         : "当前窗口固定使用所选外观；切回“跟随系统”即可恢复自动检测。")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("外观", systemImage: "circle.lefthalf.filled") }

            Form {
                    Toggle("MHL", isOn: $model.policy.generateMHL)
                    Toggle("JSON", isOn: $model.policy.generateJSONReport)
                    Toggle("CSV", isOn: $model.policy.generateCSVReport)
                    Toggle("PDF", isOn: $model.policy.generatePDFReport)
            }
            .formStyle(.grouped)
            .tabItem { Label("报告", systemImage: "doc.text") }

            Form {
                Section("开发者选项") {
                    Toggle("测试模式", isOn: testModeBinding)
                        .disabled(model.isSwitchingMode || model.currentJob?.status.isRunning == true)
                    if model.isSwitchingMode {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("正在切换隔离运行环境…")
                        }
                    }
                }
                Section("隔离保证") {
                    Label("使用独立 SQLite、审计日志、缩略图缓存和插件目录", systemImage: "externaldrive.badge.checkmark")
                    Label("自动载入可操作的示例源卡、双目标、历史和素材", systemImage: "shippingbox.fill")
                    Label("测试模式拒绝选择隔离目录之外的源和目标", systemImage: "lock.shield.fill")
                    LabeledContent("测试根目录") {
                        Text(model.testModeRootPath)
                            .font(.caption.monospaced())
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                }
                Section {
                    Text("切换模式会清空当前界面选择并连接到对应目录库，但不会删除任一模式的数据。运行中的任务必须先结束或取消。")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("开发者", systemImage: "hammer.fill") }

            VStack(spacing: 12) {
                    Image("AppIcon-1024", bundle: .module)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 82, height: 82)
                        .clipShape(.rect(cornerRadius: 18))
                        .accessibilityLabel("MediaBridge App 图标")
                    Text("MediaBridge").font(.title.weight(.bold))
                    Text("本地优先、离线可用、以数据安全为第一优先级的个人 DIT 工作站。")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Text("\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development") Preview")
                        .font(.caption.monospaced())
            }
            .padding(32)
            .tabItem { Label("关于", systemImage: "info.circle") }
        }
        .scenePadding()
    }

    private var testModeBinding: Binding<Bool> {
        Binding(
            get: { model.isTestMode },
            set: { model.setTestModeEnabled($0) }
        )
    }
}
