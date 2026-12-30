# MediaBridge

<p align="center">
  <img src="Sources/MediaBridgeApp/Resources/AppIcon-1024.png" width="128" alt="MediaBridge 应用图标">
</p>

<p align="center">
  <strong>面向 macOS DIT 工作流的可验证素材安全复制与目录管理。</strong><br>
  原生、本地优先，并围绕可复核证据构建。
</p>

<p align="center">
  <a href="https://github.com/blackkcold/MediaBridge/actions/workflows/ci.yml?query=branch%3Amain"><img src="https://github.com/blackkcold/MediaBridge/actions/workflows/ci.yml/badge.svg?branch=main" alt="构建与测试"></a>
  <a href="https://github.com/blackkcold/MediaBridge/releases/latest"><img src="https://img.shields.io/github/v/release/blackkcold/MediaBridge?display_name=tag&sort=semver" alt="最新版本"></a>
  <a href="https://github.com/blackkcold/MediaBridge/blob/main/LICENSE"><img src="https://img.shields.io/badge/project%20license-MITNC--1.0-blue.svg" alt="MITNC-1.0"></a>
  <a href="https://www.apple.com/macos/sonoma/"><img src="https://img.shields.io/badge/macOS-14%2B-111111?logo=apple&logoColor=white" alt="macOS 14+"></a>
  <a href="https://www.swift.org/"><img src="https://img.shields.io/badge/Swift-5.10%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.10+"></a>
</p>

<p align="center">
  <a href="README.md">English</a> ·
  <a href="README.zh-CN.md">简体中文</a> ·
  <a href="README.ja-JP.md">日本語</a> ·
  <a href="README.ko-KR.md">한국어</a>
</p>

MediaBridge 是一款面向数字影像技术人员和小型制作团队的 macOS 原生应用，用于建立清晰、可重复的素材交接链路。它会冻结源介质范围，将素材复制到独立目标，完整读回每个目标，并在本地目录库和审计记录中保存证据。

应用默认本地运行，不包含账号系统、云同步或遥测。

> **开发预览版：**公开构建采用 ad-hoc 签名，尚未经过 Apple notarization。MediaBridge 用于补充片场既有的素材管理、人工复核和灾难恢复制度，不能替代这些制度。

## 为什么选择 MediaBridge

素材写入完成，并不代表交接完成。可靠的交接至少要明确回答三个问题：

1. 源介质中究竟选择了哪些内容？
2. 哪些独立目标已经收到这些内容？
3. 有什么证据证明每个目标都能被正确读回？

MediaBridge 将这些问题直接纳入工作流，并保留可检查的结果记录。

## 核心能力

### 可验证复制

- 所有目标写入前执行预检。
- 一次读取源介质，扇出复制到 1–8 个目标。
- 自动识别内置/外接卷、连接信息、容量、权限和物理设备拓扑。
- 目标文件完整读回后，才能标记为完成。
- 仅允许经过验证的临时文件原子提交；正式路径冲突时阻断，不覆盖。

### 可恢复与可审计

- 使用 BLAKE3 checkpoint 边界支持断点恢复。
- 支持 XXH64 和 SHA-256 校验。
- 支持 ASC MHL 2.0、C4 chain、JSONL 前向审计链及 JSON/CSV/PDF 报告。
- 恢复时重新验证源身份、可信偏移和最终完整读回。

### 素材目录与复核

- SQLite WAL + FTS5 本地素材目录库。
- 提供创建/修改时间、分类筛选、星级、颜色标签和 Quick Look 缩略图。
- 支持源顶层文件夹筛选和文件级预览，筛选结果直接控制实际复制范围。
- 提供非破坏性的代理、LUT 和色彩 recipe 数据模型。

### 扩展与隔离

- 为厂商授权 RAW SDK 适配器提供稳定、隔离的插件宿主边界。
- 开发者测试模式拥有独立目录库、审计记录、缓存、插件目录和示例素材根目录。
- 媒体探测、缩略图、代理和插件失败不会改变已验证复制结果。

## 专有格式边界

所有文件格式都可以作为不透明字节完成复制和校验。Sony X-OCN、ARRIRAW/HDE、RED R3D、Blackmagic RAW 等格式的原生解码或播放，需要相应厂商 SDK、许可证、真实素材样本和认证。仓库提供插件宿主，但不包含或模拟未获授权的解码器。内置探测和代理能力取决于 macOS AVFoundation 与 Quick Look 提供的系统编解码器。

## 安全模型

| 阶段 | 保证 |
| --- | --- |
| 范围 | 任务开始前冻结源文件和选中的顶层文件夹。 |
| 预检 | 预检失败时目标零写入。 |
| 传输 | 每个目标先在与正式路径相同的卷上写入临时文件。 |
| 验证 | 目标关闭后完整读回，并与源摘要比较。 |
| 提交 | 只有验证通过的临时文件才能原子提交；冲突会被阻断。 |
| 证据 | MHL、审计事件、checkpoint、报告和目录记录均可在本地检查。 |

MediaBridge 不会在源根目录中创建、删除、格式化或重命名内容。

## 下载

从 [Releases](https://github.com/blackkcold/MediaBridge/releases/latest) 下载最新 Apple Silicon 构建：

1. 下载 `MediaBridge-<version>-macos-arm64.zip` 和 `SHA256SUMS.txt`。
2. 打开前先核对 ZIP 校验和。
3. 将解压出的 `MediaBridge.app` 移入“应用程序”。
4. 首次启动若出现安全提示，请在 Finder 中右键应用并选择“打开”。

公开预览版面向 Apple Silicon，并采用 ad-hoc 签名。Developer ID 签名和 notarization 尚未纳入公开发布流水线。

## 从源码构建

### 环境要求

- macOS 14 或更高版本
- Xcode 16 或兼容的 Swift 5.10+ 工具链

```bash
SWIFT_MODULECACHE_PATH="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
swift test --disable-sandbox

bash scripts/build-app.sh <version>
```

构建脚本会将版本化产物写入 `dist/MediaBridge-<version>-macos-<arch>/`，拒绝覆盖已有发布目录，并使用匿名临时构建根目录，从而避免将本机路径写入发布产物。

GitHub Actions 会在 macOS 14 上为每个 Pull Request 以及 `main` 的每次更新执行构建和测试。

## 项目结构

```text
Sources/MediaBridgeCore/   复制引擎、目录库、哈希、审计、报告、插件
Sources/MediaBridgeApp/    SwiftUI 应用与设计系统
Tests/                     确定性单元测试和集成测试
Packaging/                 应用元数据与图标资源
Docs/                      架构和插件边界文档
scripts/                   可重复的本地构建脚本
```

## 参与贡献

请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 和 [DEVELOPMENT.md](DEVELOPMENT.md)：

- 保持源介质只读，并维护所有校验不变量。
- 复制、checkpoint、审计、目录库和迁移改动必须增加测试。
- 不要提交真实片场素材、客户信息、设备序列号、凭据、签名材料或本机绝对路径。
- 安全问题请通过 [SECURITY.md](SECURITY.md) 私下报告。

## 文档

- [架构说明](Docs/ARCHITECTURE.md)
- [插件 API](Docs/PLUGIN_API.md)
- [贡献指南](CONTRIBUTING.md)
- [开发规范](DEVELOPMENT.md)
- [安全策略](SECURITY.md)
- [行为准则](CODE_OF_CONDUCT.md)
- [版本记录](CHANGELOG.md)

## 许可证

MediaBridge 可依法许可的原创材料采用 [MITNC-1.0](LICENSE)（`LicenseRef-MITNC-1.0`），属于源码可用（source-available），并非 OSI 认可的开源许可。第 2 节明确保留针对 Anthropic 及定义的相关方的权利。历史 MIT 授权及厂商 SDK、编解码器、素材样本和第三方插件的原许可继续有效，详见 [NOTICE](NOTICE)。
