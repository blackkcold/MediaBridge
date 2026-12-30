# Contributing to MediaBridge

感谢你参与 MediaBridge。这个项目处理片场原始素材，正确性、可恢复性和可审计性优先于功能数量与界面便利。

## 开始之前

1. 搜索现有 Issue，确认问题尚未被跟踪。
2. 对较大功能先提交设计 Issue，说明使用场景、安全影响、数据格式变化和测试方案。
3. 安全漏洞不要提交公开 Issue，请按 [SECURITY.md](SECURITY.md) 报告。
4. 不要提交真实片场素材、客户名称、设备序列号、访问令牌、证书或本机绝对路径。

## 本地开发

需要 macOS 14+、Xcode 16 或兼容的 Swift 5.10+ 工具链。

```bash
swift build --disable-sandbox
swift test --disable-sandbox
```

若本机 SwiftPM 缓存不可写，可使用项目内缓存：

```bash
SWIFT_MODULECACHE_PATH="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
swift test --disable-sandbox
```

## 分支与提交

- 从最新 `main` 创建短生命周期分支：`feat/<topic>`、`fix/<topic>`、`docs/<topic>`。
- 推荐 Conventional Commits，例如 `feat: add source folder selection`。
- 一个提交只解决一个清晰问题，不混入无关格式化或生成文件。
- 不提交 `.build/`、`dist/`、真实媒体、数据库、缓存或签名材料。

## Pull Request

PR 必须说明：

- 改动内容和使用场景；
- 对源只读、目标提交、校验、恢复、数据库迁移和插件隔离的影响；
- 已运行的测试及结果；
- UI 改动的截图或录屏；
- 新增数据格式、权限、依赖或专有 SDK 的许可信息。

合并前必须通过构建与测试。涉及复制引擎、checkpoint、清单、审计或数据库迁移的变更，需要增加对应的单元或集成测试。

## Review 原则

- 阻止任何可能修改源介质的路径。
- 阻止未经完整目标读回就标记成功的实现。
- 阻止覆盖正式目标、静默跳过冲突或降低审计证据的行为。
- 阻止在仓库、日志、报告、二进制和发布附件中泄露个人或片场信息。
- 厂商 SDK 集成必须提供明确许可、隔离边界和无 SDK 时的退化行为。

提交新贡献即表示你同意按仓库当前的 [MITNC-1.0](LICENSE) 提供你有权许可的原创贡献。既有 MIT 授权与第三方材料的许可不受追溯变更。
