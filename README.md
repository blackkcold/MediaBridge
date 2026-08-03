# MediaBridge

<p align="center">
  <img src="Sources/MediaBridgeApp/Resources/AppIcon-1024.png" width="128" alt="MediaBridge app icon">
</p>

<p align="center">
  Native macOS media safety-copy and cataloging for DIT workflows.<br>
  面向 DIT 工作流的 macOS 原生素材安全复制与管理工具。
</p>

MediaBridge 通过预检、多目标复制、完整目标读回、双哈希、原子提交、断点恢复、ASC MHL 和审计链，为片场素材建立可复核的数据安全闭环。应用默认本地运行，不包含账号系统、云同步或遥测。

> MediaBridge 当前是开发预览版。公开构建采用 ad-hoc 签名，尚未经过 Apple notarization，也不能替代片场既有的介质管理制度、人工核验和灾难恢复方案。

## 功能

- macOS 14+ 原生 SwiftUI 界面，包含新任务、执行监控、素材、历史、差异、工作流、插件和设置。
- 自动识别源盘与目标盘的内置/外接属性、连接总线、容量、权限和物理设备拓扑。
- 按源顶层文件夹筛选真实复制范围，并预览文件名、大小、创建时间和修改时间。
- 单次源读取向 1–8 个目标扇出，目标文件完整读回后才允许原子提交。
- XXH64 + SHA-256 校验，BLAKE3 checkpoint 边界验证和可恢复复制。
- ASC MHL 2.0、C4 chain、JSONL SHA-256 前向审计链以及 JSON/CSV/PDF 报告。
- SQLite WAL + FTS5 素材目录库、Quick Look 缩略图、分类筛选、星级和颜色标签。
- H.264 1080p 代理、`.cube` LUT 解析以及非破坏性色彩 recipe 数据模型。
- 隔离进程插件协议，为需要厂商授权的 RAW SDK 适配器保留稳定边界。
- 跟随系统、浅色和深色主题；与实际工作模式完全隔离的开发者测试模式。

## 下载与运行

从 GitHub 的 [Releases](../../releases) 下载最新的 `MediaBridge-<version>-macos-arm64.zip`，解压后将 `MediaBridge.app` 移入“应用程序”。首次启动时可在 Finder 中右键应用并选择“打开”。

当前预编译版本面向 Apple Silicon。由于公开开发构建尚未使用 Developer ID 签名和 notarization，macOS 可能显示安全提示；请先核对 Release 中的 SHA-256，再决定是否运行。

## 构建与测试

环境要求：

- macOS 14 或更高版本
- Xcode 16 或兼容的 Swift 5.10+ 工具链

```bash
SWIFT_MODULECACHE_PATH="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
swift test --disable-sandbox

bash scripts/build-app.sh 0.3.1
```

版本化 `.app`、ZIP 和相对路径 SHA-256 清单位于 `dist/MediaBridge-<version>-macos-<arch>/`。构建脚本拒绝覆盖既有输出，并在不包含开发者本机路径的临时目录中编译发布二进制。

## 安全语义

1. 预检通过前不写入目标。
2. 正式路径存在时阻断，不覆盖，也不按大小静默跳过。
3. 写入阶段计算的哈希不视为落盘证明；每个目标必须关闭后完整重新读取。
4. 只有哈希一致的临时文件才能原子提交到正式路径。
5. checkpoint 只用于恢复；恢复完成后仍执行完整目标读回。
6. 媒体探测、缩略图、代理和插件失败不会改变素材复制结果。
7. MediaBridge 不在源根目录创建、删除、格式化或重命名内容。

详细设计参见 [架构说明](Docs/ARCHITECTURE.md) 和 [插件 API](Docs/PLUGIN_API.md)。

## 专有格式边界

所有文件格式都能作为不透明字节完成复制和校验。Sony X-OCN、ARRIRAW/HDE、RED R3D、Blackmagic RAW 等格式的原生解码或播放，需要相应厂商 SDK、许可、真实介质样本和认证。仓库提供插件宿主，但不包含或伪造未获授权的解码支持。内置探测和代理能力取决于 macOS AVFoundation 与 Quick Look 提供的系统解码器。

## 参与开发

- 贡献流程：[CONTRIBUTING.md](CONTRIBUTING.md)
- 开发规范：[DEVELOPMENT.md](DEVELOPMENT.md)
- 安全问题：[SECURITY.md](SECURITY.md)
- 行为准则：[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)
- 版本记录：[CHANGELOG.md](CHANGELOG.md)

## License

MediaBridge 采用 [MIT License](LICENSE) 发布。厂商 SDK、编解码器、素材样本和第三方插件仍受各自许可约束。
