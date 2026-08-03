# MediaBridge architecture

## Runtime boundaries

```text
SwiftUI application
  ├─ AppModel (@Observable, MainActor)
  ├─ CopyEngine actor
  │    ├─ DeviceDiscovery / PreflightEngine
  │    ├─ HashPipeline / BLAKE3 / CheckpointManager
  │    ├─ CatalogStore actor (SQLite WAL + FTS5)
  │    ├─ AuditTrail / ManifestService / ReportService
  │    └─ MediaProbe / Proxy (non-critical post-process)
  └─ PluginRegistry → isolated JSON-line worker processes
```

`CopyEngine` is the authority for transfer state. UI state is a projection and cannot mark a file committed. SQLite writes are serialized by one actor. Decoder and proxy failures are recorded as post-process failures and do not downgrade a verified copy.

## Per-file state and commit

```text
discovered → copying → flushing → readbackVerify → committed
                  ↘ recoverableFailed → boundary validation → copying
readback mismatch → quarantine
```

Each target writes `.mediabridge-part/<job-id>/<relative>.partial`. After a synchronized checkpoint, a crash may leave bytes beyond the last trusted boundary; recovery truncates all targets to the validated boundary. Final files are never opened for in-place overwrite.

## Persistent formats

| Data | Version | Authority |
|---|---|---|
| SQLite schema | integer migration | local index and task state |
| Audit JSONL | `dit.audit.event/1` | immutable operation evidence |
| Checkpoint JSON | `mediabridge.checkpoint/1` | restart state only |
| Report JSON | `mediabridge.report/1` | machine-readable handoff |
| Workflow JSON | schema `1.0`, id + version | frozen task policy |
| ASC MHL | namespace `urn:ASC:MHL:v2.0` | interoperable file history |

Caches and proxies are rebuildable and are not content authority. Original MHL generation documents remain immutable.

## Production and test isolation

The developer test mode switches the entire runtime context, rather than adding demo rows to the production database.

| Resource | Production | Test mode |
|---|---|---|
| Catalog | `Application Support/MediaBridge/catalog.sqlite` | `Application Support/MediaBridge/TestMode/catalog.sqlite` |
| Audit | `Application Support/MediaBridge/audit` | `Application Support/MediaBridge/TestMode/audit` |
| Thumbnails | `Caches/MediaBridge/Thumbnails` | `Application Support/MediaBridge/TestMode/cache/thumbnails` |
| Plugins | `Application Support/MediaBridge/Plugins` | `Application Support/MediaBridge/TestMode/plugins` |
| Source/targets | user-selected security-scoped URLs | app-owned paths below `TestMode/SampleWorkspace` only |

Mode changes replace the store, copy engine, thumbnail service and plugin registry together. Test mode path validation rejects any source or destination outside its isolated root.
