# MediaBridge

<p align="center">
  <img src="Sources/MediaBridgeApp/Resources/AppIcon-1024.png" width="128" alt="MediaBridge app icon">
</p>

<p align="center">
  <strong>Verified media safety-copy and cataloging for macOS DIT workflows.</strong><br>
  Native, local-first, and designed around evidence you can review.
</p>

<p align="center">
  <a href="https://github.com/blackkcold/MediaBridge/actions/workflows/ci.yml?query=branch%3Amain"><img src="https://github.com/blackkcold/MediaBridge/actions/workflows/ci.yml/badge.svg?branch=main" alt="Build and Test"></a>
  <a href="https://github.com/blackkcold/MediaBridge/releases/latest"><img src="https://img.shields.io/github/v/release/blackkcold/MediaBridge?display_name=tag&sort=semver" alt="Latest release"></a>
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

MediaBridge is a native macOS application for digital imaging technicians and small production teams that need a clear, repeatable chain of custody for media. It freezes the source scope, copies to independent destinations, reads every target back, and records the evidence in local catalogs and audit trails.

The application runs locally. There is no account system, cloud sync, or telemetry.

> **Development preview:** Public builds are ad-hoc signed and are not notarized by Apple. MediaBridge complements — and does not replace — established on-set media procedures, human review, and disaster-recovery plans.

## Why MediaBridge

Media work is not complete when bytes have been written. A dependable handoff needs to answer three questions:

1. What was selected from the source?
2. Which independent destinations received it?
3. What evidence proves that each destination can be read back correctly?

MediaBridge makes those questions explicit in the workflow and preserves the answers as inspectable records.

## Core capabilities

### Verified transfers

- Preflight checks before any destination write.
- One source read fanned out to 1–8 destinations.
- Internal/external volume detection, connection details, capacity, permissions, and physical-device topology.
- Full target read-back before a file can be marked complete.
- Atomic commit from a verified temporary file; existing destination paths are blocked rather than overwritten.

### Recovery and evidence

- BLAKE3 checkpoint boundaries for resumable transfers.
- XXH64 and SHA-256 verification.
- ASC MHL 2.0, C4 chain, JSONL forward audit chain, and JSON/CSV/PDF reports.
- Recovery revalidates source identity, trusted offsets, and the final full read-back.

### Catalog and review

- SQLite WAL + FTS5 local media catalog.
- Creation and modification timestamps, category filters, ratings, color labels, and Quick Look thumbnails.
- Source top-level folder filters and a file-level preview that controls the actual copy scope.
- Non-destructive proxy, LUT, and color-recipe data models.

### Extensibility and isolation

- Stable isolated plugin-host boundary for vendor-authorized RAW SDK adapters.
- Separate developer test mode with its own catalog, audit trail, cache, plugin directory, and sample media root.
- Probe, thumbnail, proxy, and plugin failures cannot alter a verified copy result.

## Format boundary

Every file format can be copied and verified as opaque bytes. Native decoding or playback for Sony X-OCN, ARRIRAW/HDE, RED R3D, Blackmagic RAW, and similar formats requires the appropriate vendor SDK, license, real media samples, and certification. The repository provides a plugin host but does not include or simulate unauthorized decoders. Built-in probing and proxy support depend on the codecs available through macOS AVFoundation and Quick Look.

## Safety model

| Stage | Guarantee |
| --- | --- |
| Scope | Source files and selected top-level folders are frozen before the job starts. |
| Preflight | Failed checks produce zero destination writes. |
| Transfer | Each target receives a temporary file on the same volume as its final path. |
| Verification | The closed target is read back in full and compared with the source digest. |
| Commit | Only a verified temporary file can be atomically committed. Conflicts are blocked. |
| Evidence | MHL, audit events, checkpoints, reports, and catalog records remain locally inspectable. |

MediaBridge never creates, deletes, formats, or renames content inside the source root.

## Download

Download the latest Apple Silicon build from [Releases](https://github.com/blackkcold/MediaBridge/releases/latest):

1. Download `MediaBridge-<version>-macos-arm64.zip` and `SHA256SUMS.txt`.
2. Verify the ZIP checksum before opening it.
3. Extract `MediaBridge.app` to `/Applications`.
4. On first launch, use **Open** from Finder's context menu if macOS shows a security prompt.

The published preview is for Apple Silicon and uses ad-hoc signing. Developer ID signing and notarization are not yet part of the public release pipeline.

## Build from source

### Requirements

- macOS 14 or later
- Xcode 16 or a compatible Swift 5.10+ toolchain

```bash
SWIFT_MODULECACHE_PATH="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
swift test --disable-sandbox

bash scripts/build-app.sh <version>
```

The build script writes versioned output to `dist/MediaBridge-<version>-macos-<arch>/`, refuses to overwrite an existing release directory, and compiles in an anonymous temporary build root so local machine paths do not enter release artifacts.

GitHub Actions runs the build and test suite on macOS 14 for every pull request and every update to `main`.

## Project layout

```text
Sources/MediaBridgeCore/   Copy engine, catalogs, hashing, audit, reports, plugins
Sources/MediaBridgeApp/    SwiftUI application and design system
Tests/                     Deterministic unit and integration tests
Packaging/                 App metadata and icon assets
Docs/                      Architecture and plugin boundary documentation
scripts/                   Reproducible local build helpers
```

## Contributing

Start with [CONTRIBUTING.md](CONTRIBUTING.md) and [DEVELOPMENT.md](DEVELOPMENT.md). In particular:

- Keep the source read-only and preserve the verification invariants.
- Add tests for copy, checkpoint, audit, catalog, and migration changes.
- Do not commit real production media, customer information, device serials, credentials, signing material, or absolute local paths.
- Report security issues privately using [SECURITY.md](SECURITY.md).

## Documentation

- [Architecture](Docs/ARCHITECTURE.md)
- [Plugin API](Docs/PLUGIN_API.md)
- [Contributing](CONTRIBUTING.md)
- [Development guide](DEVELOPMENT.md)
- [Security policy](SECURITY.md)
- [Code of Conduct](CODE_OF_CONDUCT.md)
- [Changelog](CHANGELOG.md)

## License

MediaBridge's project-owned material is source-available under [MITNC-1.0](LICENSE) (`LicenseRef-MITNC-1.0`), not an OSI-approved open-source license. Section 2 reserves rights against Anthropic and defined excluded parties. Earlier MIT grants and vendor SDK, codec, sample media, and third-party plugin terms remain intact. See [NOTICE](NOTICE).
