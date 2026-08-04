import AppKit
import MediaBridgeCore
import SwiftUI

@MainActor
struct MediaBrowserView: View {
    @Environment(AppModel.self) private var model
    @State private var showInspector = true

    private let columns = [GridItem(.adaptive(minimum: 165, maximum: 240), spacing: 14)]

    var body: some View {
        @Bindable var model = model
        Group {
            if model.assets.isEmpty {
                ContentUnavailableView(
                    "还没有素材",
                    systemImage: "rectangle.stack.badge.plus",
                    description: Text("完成安全复制后，媒体探测结果会出现在这里；未知格式仍可安全复制。")
                )
            } else if model.filteredAssets.isEmpty {
                ContentUnavailableView(
                    "没有符合分类的素材",
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text("切换分类或清除搜索条件后重试。")
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(model.filteredAssets) { asset in
                            AssetCard(asset: asset, isSelected: asset.id == model.selectedAssetID) {
                                model.selectedAssetID = asset.id
                                showInspector = true
                            }
                        }
                    }
                    .padding(20)
                }
            }
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "路径、格式、编解码或相机")
        .onSubmit(of: .search) { Task { await model.refreshAssets() } }
        .onChange(of: model.searchText) { _, newValue in
            if newValue.isEmpty { Task { await model.refreshAssets() } }
        }
        .onChange(of: model.assetCategoryFilter) {
            if let selectedAssetID = model.selectedAssetID,
               !model.filteredAssets.contains(where: { $0.id == selectedAssetID }) {
                model.selectedAssetID = model.filteredAssets.first?.id
            }
        }
        .inspector(isPresented: $showInspector) {
            AssetInspector(asset: model.selectedAsset)
                .inspectorColumnWidth(min: 250, ideal: 300, max: 380)
        }
        .toolbar {
            ToolbarItem {
                Picker("素材分类", selection: $model.assetCategoryFilter) {
                    ForEach(AssetCategoryFilter.allCases) { category in
                        Label(category.title, systemImage: category.icon).tag(category)
                    }
                }
                .pickerStyle(.menu)
                .help("按素材类型筛选")
            }
            ToolbarItem {
                Button("检查器", systemImage: "sidebar.trailing") { showInspector.toggle() }
            }
            ToolbarItem {
                Button("刷新", systemImage: "arrow.clockwise") { Task { await model.refreshAssets() } }
            }
        }
    }
}

@MainActor
private struct AssetCard: View {
    @Environment(AppModel.self) private var model
    let asset: MediaAsset
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var thumbnailURL: URL?

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                thumbnail
                    .frame(maxWidth: .infinity)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .background(.black.opacity(0.08))
                    .clipShape(.rect(cornerRadius: 8))
                Text(URL(fileURLWithPath: asset.relativePath).lastPathComponent)
                    .font(.headline)
                    .lineLimit(1)
                HStack {
                    Text(asset.mediaKind.uppercased())
                    Spacer()
                    Text(MBFormat.byteCount(asset.size))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Label("创建 \(MBFormat.timestamp(asset.createdAt))", systemImage: "calendar.badge.plus")
                    Label("修改 \(MBFormat.timestamp(asset.modifiedAt))", systemImage: "clock.arrow.circlepath")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .padding(10)
            .background(isSelected ? MBColor.source.opacity(0.14) : MBColor.panel)
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .stroke(isSelected ? MBColor.source : MBColor.separator.opacity(0.55), lineWidth: isSelected ? 2 : 1)
            }
            .compositingGroup()
            .clipShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(asset.relativePath)，\(asset.mediaKind)，\(MBFormat.byteCount(asset.size))，创建时间 \(MBFormat.timestamp(asset.createdAt))，修改时间 \(MBFormat.timestamp(asset.modifiedAt))"
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: asset.id) { thumbnailURL = await model.thumbnailURL(for: asset) }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let thumbnailURL, let image = NSImage(contentsOf: thumbnailURL) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Rectangle().fill(.quaternary)
                Image(systemName: icon)
                    .font(.system(size: 38))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private var icon: String {
        switch asset.mediaKind {
        case "video": "film"
        case "audio": "waveform"
        case "image": "photo"
        default: "doc"
        }
    }
}

@MainActor
private struct AssetInspector: View {
    @Environment(AppModel.self) private var model
    let asset: MediaAsset?

    var body: some View {
        if let asset {
            Form {
                Section("素材") {
                    LabeledContent("名称", value: URL(fileURLWithPath: asset.relativePath).lastPathComponent)
                    LabeledContent("类型", value: asset.mediaKind)
                    LabeledContent("大小", value: MBFormat.byteCount(asset.size))
                    LabeledContent("格式", value: asset.fileExtension.uppercased())
                }
                Section("文件时间") {
                    LabeledContent("创建时间", value: MBFormat.timestamp(asset.createdAt))
                    LabeledContent("修改时间", value: MBFormat.timestamp(asset.modifiedAt))
                }
                Section("选片标记") {
                    HStack {
                        ForEach(0...5, id: \.self) { rating in
                            Button {
                                Task { await model.updateAsset(asset, rating: rating) }
                            } label: {
                                Image(systemName: rating == 0 ? "xmark.circle" : (rating <= asset.rating ? "star.fill" : "star"))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(rating == 0 ? "清除星级" : "设为 \(rating) 星")
                        }
                    }
                    Picker("颜色标签", selection: colorBinding(asset)) {
                        Text("无").tag("")
                        Text("红色").tag("red")
                        Text("黄色").tag("yellow")
                        Text("绿色").tag("green")
                        Text("蓝色").tag("blue")
                        Text("紫色").tag("purple")
                    }
                }
                Section("技术信息") {
                    LabeledContent("编解码", value: asset.codec ?? "未探测")
                    LabeledContent("分辨率", value: resolution(asset))
                    LabeledContent("时长", value: duration(asset.duration))
                    LabeledContent("时间码", value: asset.timecode ?? "未提供")
                    LabeledContent("相机", value: asset.camera ?? "未提供")
                }
                Section("完整性") {
                    LabeledContent("内容哈希", value: asset.checksum ?? "未提供")
                    Text(asset.checksum ?? "")
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                }
                Section("色彩预览") {
                    LabeledContent("输入色彩空间", value: "未解释")
                    Text("LUT 与 OCIO 参数仅影响预览，不修改源素材。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if asset.mediaKind == "video" {
                    Section {
                        Button("生成 1080p 代理", systemImage: "film.stack") {
                            Task { await model.generateProxy(for: asset) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("选择素材", systemImage: "info.circle")
        }
    }

    private func colorBinding(_ asset: MediaAsset) -> Binding<String> {
        Binding(
            get: { asset.colorLabel ?? "" },
            set: { value in Task { await model.updateAsset(asset, colorLabel: value) } }
        )
    }

    private func resolution(_ asset: MediaAsset) -> String {
        guard let width = asset.width, let height = asset.height else { return "未探测" }
        return "\(width) × \(height)"
    }

    private func duration(_ value: Double?) -> String {
        guard let value else { return "未探测" }
        return Duration.seconds(value).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2)))
    }
}
