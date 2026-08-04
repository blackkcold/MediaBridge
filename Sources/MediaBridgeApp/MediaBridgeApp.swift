import MediaBridgeCore
import SwiftUI

@main
@MainActor
struct MediaBridgeApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("MediaBridge") {
            RootView()
                .environment(model)
                .preferredColorScheme(model.appearanceMode.preferredColorScheme)
                .frame(minWidth: 1_050, minHeight: 680)
        }
        .defaultSize(width: 1_360, height: 860)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands {
            CommandMenu("任务") {
                Button("运行预检") { Task { await model.runPreflight() } }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .disabled(!model.canPreflight)
                Button("开始安全复制") { model.startJob() }
                    .keyboardShortcut(.return, modifiers: [.command])
                    .disabled(!model.canStart)
                Divider()
                Button(model.isPaused ? "继续任务" : "暂停任务") {
                    model.togglePause()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(model.currentJob?.status.isRunning != true)
            }
            InspectorCommands()
        }

        Settings {
            SettingsView()
                .environment(model)
                .preferredColorScheme(model.appearanceMode.preferredColorScheme)
                .frame(width: 600, height: 520)
        }
    }
}
