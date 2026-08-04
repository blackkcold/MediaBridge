# Changelog

All notable changes to MediaBridge are documented in this file. The project follows Semantic Versioning.

## [Unreleased]

## [0.3.2] - 2026-08-04

### Fixed

- Restore Swift 5.10 compatibility for `.cube` LUT parsing on GitHub Actions macOS runners.

## [0.3.1] - 2026-08-03

### Added

- Native macOS DIT media safety-copy workflow with multi-destination read-back verification.
- Resumable BLAKE3 checkpoints, XXH64/SHA-256 verification, ASC MHL, audit trails and handoff reports.
- Media catalog with timestamps, category filtering, thumbnails, ratings and color labels.
- Source folder filtering and file preview that directly control the preflight and copy scope.
- Automatic internal/external volume identification for source and destination storage.
- Isolated developer test mode, system/light/dark themes and a custom app icon.

### Security

- Neutral app identity and commit identity for public distribution.
- Release builds use an anonymous temporary build path.
- Release checksum manifests contain relative paths only.

[Unreleased]: ../../compare/v0.3.2...HEAD
[0.3.2]: ../../compare/v0.3.1...v0.3.2
[0.3.1]: ../../releases/tag/v0.3.1
