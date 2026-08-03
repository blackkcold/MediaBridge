# MediaBridge development guide

## Engineering priorities

优先级从高到低：数据完整性、源介质只读、失败可恢复、证据可审计、行为可测试、界面可理解、性能优化。

## Architecture boundaries

- `MediaBridgeApp` 负责 SwiftUI 展示和用户意图，不得直接把文件标记为已提交。
- `CopyEngine` 是复制状态的唯一权威；写入、刷新、读回和提交必须保持明确阶段。
- `CatalogStore` 通过 actor 串行化 SQLite 操作；Schema 变化必须提供向前迁移。
- 探测、缩略图、代理与插件属于非关键后处理，失败不得把已验证复制降级为失败或反向修改源。
- 测试模式必须使用独立目录库、审计、缓存、插件目录和文件根目录。

## Swift conventions

- 新状态模型使用 `@Observable`；共享 UI 状态限制在 `@MainActor`。
- View 自有状态必须为 `@State private`，只读输入使用 `let`。
- 交互元素使用 `Button`、`Toggle`、`Picker` 等原生控件并提供清晰的可访问性标签。
- `ForEach`、`List` 和 `Table` 使用稳定、唯一的身份，不使用动态数组索引作为 ID。
- 业务规则放入 Core 模型或服务，View 只编排展示和动作。
- 不引入强制解包处理可恢复的外部输入；错误必须提供可操作的上下文。

## Copy safety invariants

任何代码变更都必须保持以下不变量：

1. 源路径只读。
2. 预检失败时目标零写入。
3. 临时文件与正式文件位于同一目标卷，提交使用原子重命名。
4. 目标关闭后进行完整读回，并与源校验值比较。
5. 正式路径冲突必须阻断，不能覆盖或静默跳过。
6. 恢复前验证源身份、mtime、可信偏移和末块 BLAKE3；不可信尾部必须截断。
7. 审计事件使用前向哈希链，既有 MHL generation 不可修改。

## Testing

```bash
swift build --disable-sandbox
swift test --disable-sandbox
```

复制引擎测试应使用临时目录和小型确定性字节流。测试结束后清理临时内容，不依赖真实相机卡、外接盘、网络或用户目录。正式发布前还需要在真实介质上执行断连、空间耗尽、只读、同盘、多目标和恢复测试矩阵。

## Database and format changes

- SQLite 只允许向前迁移；打开旧数据库必须成功或返回明确错误。
- Codable 持久化模型新增字段时优先使用可选字段或自定义兼容解码。
- 修改审计、checkpoint、报告、工作流或插件协议时递增 Schema/API 版本并更新 `Docs/`。
- 数据库和缓存文件不得进入 Git。

## Release checklist

1. 更新 `CHANGELOG.md` 和 README 版本示例。
2. 运行完整测试。
3. 使用 `scripts/build-app.sh <version>` 生成版本化产物。
4. 检查 Bundle ID、签名、ZIP 和 `checksums/SHA256SUMS.txt`。
5. 对源码、二进制、Plist、文档和附件执行脱敏扫描。
6. 创建 annotated `vX.Y.Z` Tag，并发布 ZIP 与 SHA-256 清单。
7. Developer ID 和 notarization 完成前，Release 必须明确标注开发预览状态。
