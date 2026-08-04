import MediaBridgeCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct PluginsView: View {
    @Environment(AppModel.self) private var model
    @State private var showImporter = false

    var body: some View {
        Group {
            if model.plugins.isEmpty {
                ContentUnavailableView {
                    Label("没有已安装插件", systemImage: "puzzlepiece.extension")
                } description: {
                    Text("专有 RAW 解码器通过独立进程插件接入；复制与校验不依赖任何解码器。")
                } actions: {
                    Button("选择插件目录…", systemImage: "folder.badge.plus") { showImporter = true }
                }
            } else {
                List(model.plugins, id: \.pluginID) { plugin in
                    PluginRow(plugin: plugin)
                }
                .listStyle(.inset)
            }
        }
        .toolbar {
            ToolbarItem {
                Button("扫描插件目录", systemImage: "folder.badge.gearshape") { showImporter = true }
            }
            ToolbarItem {
                Button("刷新", systemImage: "arrow.clockwise") { Task { await model.refreshPlugins() } }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.folder]) { result in
            if case .success(let directory) = result {
                Task { await model.refreshPlugins(extraDirectory: directory) }
            }
            if case .failure(let error) = result { model.errorMessage = error.localizedDescription }
        }
        .fileDialogMessage("选择包含 plugin.json 的插件目录")
        .fileDialogConfirmationLabel("扫描目录")
    }
}

private struct PluginRow: View {
    let plugin: PluginManifest

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.title2)
                    .foregroundStyle(MBColor.destination)
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(plugin.name).font(.headline)
                    Text("\(plugin.pluginID) · v\(plugin.pluginVersion)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StatusPill(text: plugin.processModel, color: MBColor.safety)
            }
            HStack {
                Label(plugin.networkAllowed ? "允许网络" : "无网络权限", systemImage: plugin.networkAllowed ? "network" : "network.slash")
                Label(plugin.gpuAllowed ? "GPU" : "CPU", systemImage: "cpu")
                Label("Host API \(plugin.hostAPI)", systemImage: "shippingbox")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(plugin.capabilities.joined(separator: " · "))
                .font(.caption.monospaced())
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
