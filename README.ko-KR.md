# MediaBridge

<p align="center">
  <img src="Sources/MediaBridgeApp/Resources/AppIcon-1024.png" width="128" alt="MediaBridge 앱 아이콘">
</p>

<p align="center">
  <strong>macOS DIT 워크플로를 위한 검증 가능한 미디어 안전 복사와 카탈로그 관리.</strong><br>
  네이티브·로컬 우선으로, 확인 가능한 증거를 중심에 둡니다.
</p>

<p align="center">
  <a href="https://github.com/blackkcold/MediaBridge/actions/workflows/ci.yml?query=branch%3Amain"><img src="https://github.com/blackkcold/MediaBridge/actions/workflows/ci.yml/badge.svg?branch=main" alt="빌드 및 테스트"></a>
  <a href="https://github.com/blackkcold/MediaBridge/releases/latest"><img src="https://img.shields.io/github/v/release/blackkcold/MediaBridge?display_name=tag&sort=semver" alt="최신 릴리스"></a>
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

MediaBridge는 디지털 이미징 테크니션과 소규모 제작팀을 위한 macOS 네이티브 앱입니다. 미디어 인계에 필요한 명확하고 반복 가능한 체인 오브 커스터디를 구축합니다. 소스 범위를 고정하고, 독립된 대상에 복사하고, 모든 대상을 완전히 다시 읽은 뒤, 로컬 카탈로그와 감사 로그에 증거를 남깁니다.

앱은 로컬에서 실행됩니다. 계정 시스템, 클라우드 동기화, 텔레메트리는 포함하지 않습니다.

> **개발 프리뷰:** 공개 빌드는 ad-hoc 서명이며 Apple notarization이 적용되지 않았습니다. MediaBridge는 현장의 기존 미디어 관리 절차, 수동 검토, 재해 복구 계획을 보완하며 이를 대체하지 않습니다.

## MediaBridge를 선택하는 이유

미디어에 쓰기가 끝났다고 인계가 완료되는 것은 아닙니다. 신뢰할 수 있는 인계에는 최소한 다음 세 가지 질문에 대한 답이 필요합니다.

1. 소스에서 무엇을 선택했는가?
2. 어떤 독립 대상에 도착했는가?
3. 각 대상을 올바르게 다시 읽을 수 있음을 증명하는 증거는 무엇인가?

MediaBridge는 이 질문을 워크플로에 포함하고, 확인 가능한 기록으로 보존합니다.

## 주요 기능

### 검증된 전송

- 대상에 쓰기 전에 프리플라이트 검사 수행.
- 소스를 한 번 읽어 1–8개의 대상에 분기 복사.
- 내장/외장 볼륨, 연결 정보, 용량, 권한, 물리 장치 토폴로지 자동 인식.
- 대상 파일을 완전히 다시 읽은 후에만 완료로 표시.
- 검증된 임시 파일만 원자적으로 커밋하며, 기존 대상 경로는 덮어쓰지 않고 차단.

### 복구와 증거

- BLAKE3 checkpoint 경계를 사용한 재개 가능한 전송.
- XXH64 및 SHA-256 검증.
- ASC MHL 2.0, C4 chain, JSONL 순방향 감사 체인, JSON/CSV/PDF 보고서.
- 복구 시 소스 식별, 신뢰 가능한 오프셋, 최종 전체 재읽기를 다시 검증.

### 카탈로그와 검토

- SQLite WAL + FTS5 로컬 미디어 카탈로그.
- 생성/수정 시간, 카테고리 필터, 평점, 색상 라벨, Quick Look 썸네일.
- 소스 최상위 폴더 필터와 파일 미리보기. 선택 범위는 실제 복사 범위를 직접 제어.
- 비파괴 프록시, LUT, 색상 recipe 데이터 모델.

### 확장성과 격리

- 공급업체 인증 RAW SDK 어댑터를 위한 안정적인 격리 플러그인 경계.
- 카탈로그, 감사 로그, 캐시, 플러그인 디렉터리, 샘플 미디어 루트를 분리한 개발자 테스트 모드.
- 프로브, 썸네일, 프록시, 플러그인 실패가 검증된 복사 결과를 변경하지 않음.

## 포맷 경계

모든 파일 포맷은 불투명한 바이트로 복사하고 검증할 수 있습니다. Sony X-OCN, ARRIRAW/HDE, RED R3D, Blackmagic RAW와 같은 포맷의 네이티브 디코딩이나 재생에는 해당 공급업체 SDK, 라이선스, 실제 미디어 샘플, 인증이 필요합니다. 저장소는 플러그인 호스트를 제공하지만 승인되지 않은 디코더를 포함하거나 모방하지 않습니다. 기본 프로브와 프록시 기능은 macOS AVFoundation 및 Quick Look이 제공하는 코덱에 의존합니다.

## 안전 모델

| 단계 | 보장 |
| --- | --- |
| 범위 | 작업 시작 전에 소스 파일과 선택한 폴더를 고정. |
| 프리플라이트 | 검사 실패 시 대상에 아무것도 쓰지 않음. |
| 전송 | 각 대상의 최종 경로와 같은 볼륨에 임시 파일을 기록. |
| 검증 | 대상 종료 후 전체를 다시 읽고 소스 다이제스트와 비교. |
| 커밋 | 검증된 임시 파일만 원자적으로 커밋하며 충돌은 차단. |
| 증거 | MHL, 감사 이벤트, checkpoint, 보고서, 카탈로그 기록을 로컬에서 확인 가능. |

MediaBridge는 소스 루트 안의 콘텐츠를 생성, 삭제, 포맷, 이름 변경하지 않습니다.

## 다운로드

[Releases](https://github.com/blackkcold/MediaBridge/releases/latest)에서 최신 Apple Silicon 빌드를 다운로드하세요.

1. `MediaBridge-<version>-macos-arm64.zip`과 `SHA256SUMS.txt`를 다운로드합니다.
2. 열기 전에 ZIP 체크섬을 검증합니다.
3. 압축을 푼 `MediaBridge.app`을 `/Applications`로 이동합니다.
4. 첫 실행 시 보안 경고가 표시되면 Finder 컨텍스트 메뉴에서 **열기**를 선택합니다.

공개 프리뷰는 Apple Silicon용이며 ad-hoc 서명을 사용합니다. Developer ID 서명과 notarization은 아직 공개 릴리스 파이프라인에 포함되지 않았습니다.

## 소스에서 빌드

### 요구 사항

- macOS 14 이상
- Xcode 16 또는 Swift 5.10+ 호환 툴체인

```bash
SWIFT_MODULECACHE_PATH="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
swift test --disable-sandbox

bash scripts/build-app.sh <version>
```

빌드 스크립트는 `dist/MediaBridge-<version>-macos-<arch>/`에 버전이 지정된 결과물을 생성하고, 기존 릴리스 디렉터리를 덮어쓰지 않습니다. 익명 임시 빌드 루트를 사용하므로 로컬 머신 경로가 릴리스 결과물에 들어가지 않습니다.

GitHub Actions는 macOS 14에서 모든 Pull Request와 `main` 업데이트마다 빌드와 테스트를 실행합니다.

## 프로젝트 구조

```text
Sources/MediaBridgeCore/   복사 엔진, 카탈로그, 해시, 감사, 보고서, 플러그인
Sources/MediaBridgeApp/    SwiftUI 앱과 디자인 시스템
Tests/                     결정적 단위 테스트와 통합 테스트
Packaging/                 앱 메타데이터와 아이콘 리소스
Docs/                      아키텍처 및 플러그인 경계 문서
scripts/                   재현 가능한 로컬 빌드 도우미
```

## 문서

- [아키텍처](Docs/ARCHITECTURE.md)
- [플러그인 API](Docs/PLUGIN_API.md)
- [기여 가이드](CONTRIBUTING.md)
- [개발 가이드](DEVELOPMENT.md)
- [보안 정책](SECURITY.md)
- [행동 강령](CODE_OF_CONDUCT.md)
- [변경 기록](CHANGELOG.md)

## 기여하기

[CONTRIBUTING.md](CONTRIBUTING.md)와 [DEVELOPMENT.md](DEVELOPMENT.md)를 먼저 읽어 주세요.

- 소스를 읽기 전용으로 유지하고 검증 불변 조건을 보존합니다.
- 복사, checkpoint, 감사, 카탈로그, 마이그레이션 변경에는 테스트를 추가합니다.
- 실제 촬영 미디어, 고객 정보, 장치 시리얼 번호, 자격 증명, 서명 자료, 절대 경로를 커밋하지 않습니다.
- 보안 문제는 [SECURITY.md](SECURITY.md)를 통해 비공개로 신고합니다.

## 라이선스

MediaBridge의 라이선스 부여가 가능한 고유 자료는 [MITNC-1.0](LICENSE) (`LicenseRef-MITNC-1.0`)에 따른 소스 공개 자료이며 OSI 승인 오픈 소스 라이선스가 아닙니다. 제2절은 Anthropic 및 정의된 제외 대상에 대한 권리를 유보합니다. 기존 MIT 허가와 공급업체 SDK, 코덱, 샘플 미디어, 서드파티 플러그인의 원래 조건은 계속 적용됩니다. [NOTICE](NOTICE)를 참고하세요.
