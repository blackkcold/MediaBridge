# MediaBridge

<p align="center">
  <img src="Sources/MediaBridgeApp/Resources/AppIcon-1024.png" width="128" alt="MediaBridge アプリアイコン">
</p>

<p align="center">
  <strong>macOS DIT ワークフローのための検証可能なメディア安全コピーとカタログ管理。</strong><br>
  ネイティブ、ローカル優先、確認可能な証跡を中心に設計されています。
</p>

<p align="center">
  <a href="https://github.com/blackkcold/MediaBridge/actions/workflows/ci.yml?query=branch%3Amain"><img src="https://github.com/blackkcold/MediaBridge/actions/workflows/ci.yml/badge.svg?branch=main" alt="ビルドとテスト"></a>
  <a href="https://github.com/blackkcold/MediaBridge/releases/latest"><img src="https://img.shields.io/github/v/release/blackkcold/MediaBridge?display_name=tag&sort=semver" alt="最新リリース"></a>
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

MediaBridge は、デジタル・イメージング・テクニシャンと小規模な制作チーム向けの macOS ネイティブアプリです。メディアの受け渡しに必要な明確で再現可能なチェーン・オブ・カストディを構築します。ソース範囲を固定し、独立した保存先へコピーし、すべての保存先を完全に読み戻し、ローカルカタログと監査ログに証跡を残します。

アプリはローカルで動作します。アカウント、クラウド同期、テレメトリーはありません。

> **開発プレビュー:** 公開ビルドは ad-hoc 署名で、Apple の notarization は行われていません。MediaBridge は現場の既存のメディア管理、人手による確認、災害復旧計画を補完するものであり、それらに置き換わるものではありません。

## MediaBridge を選ぶ理由

メディアの書き込みが終わっても、受け渡しが完了したとは限りません。信頼できる受け渡しには、少なくとも次の三つの問いへの答えが必要です。

1. ソースから何を選択したのか。
2. どの独立した保存先に届いたのか。
3. 各保存先を正しく読み戻せることを示す証跡は何か。

MediaBridge はこれらをワークフローに組み込み、確認可能な記録として保存します。

## 主な機能

### 検証済みコピー

- 保存先への書き込み前にプレフライトを実行。
- ソースを一度読み、1～8 個の保存先へ分岐コピー。
- 内蔵/外付けボリューム、接続情報、容量、権限、物理デバイス構成を自動認識。
- 保存先ファイルを完全に読み戻してから完了と判定。
- 検証済みの一時ファイルのみをアトミックにコミット。既存パスは上書きせずブロック。

### 復旧と証跡

- BLAKE3 checkpoint 境界による再開可能なコピー。
- XXH64 と SHA-256 による検証。
- ASC MHL 2.0、C4 chain、JSONL 前方監査チェーン、JSON/CSV/PDF レポート。
- 復旧時にもソース識別、信頼できるオフセット、最終完全読み戻しを再検証。

### カタログとレビュー

- SQLite WAL + FTS5 のローカルメディアカタログ。
- 作成/変更日時、カテゴリーフィルター、評価、カラーラベル、Quick Look サムネイル。
- ソースのトップレベルフォルダー選択とファイルプレビュー。選択範囲は実際のコピー範囲に直結。
- 非破壊のプロキシ、LUT、カラー recipe データモデル。

### 拡張性と分離

- ベンダー認可 RAW SDK アダプター向けの安定した分離プラグイン境界。
- カタログ、監査ログ、キャッシュ、プラグインディレクトリ、サンプルメディアルートを分離した開発者テストモード。
- プローブ、サムネイル、プロキシ、プラグインの失敗が検証済みコピーを変更することはありません。

## フォーマットの境界

すべてのファイル形式は不透明なバイト列としてコピーおよび検証できます。Sony X-OCN、ARRIRAW/HDE、RED R3D、Blackmagic RAW などのネイティブデコードや再生には、各ベンダーの SDK、ライセンス、実素材サンプル、認証が必要です。リポジトリはプラグインホストを提供しますが、許可のないデコーダーを同梱または再現しません。内蔵のプローブとプロキシ機能は macOS AVFoundation と Quick Look が提供するコーデックに依存します。

## 安全モデル

| 段階 | 保証 |
| --- | --- |
| 範囲 | ジョブ開始前にソースファイルと選択フォルダーを固定。 |
| プレフライト | 失敗時は保存先への書き込みゼロ。 |
| 転送 | 各保存先の最終パスと同じボリューム上に一時ファイルを書き込み。 |
| 検証 | クローズ後に完全読み戻しし、ソースダイジェストと比較。 |
| コミット | 検証済み一時ファイルのみをアトミックにコミット。衝突はブロック。 |
| 証跡 | MHL、監査イベント、checkpoint、レポート、カタログをローカルで確認可能。 |

MediaBridge はソースルート内のコンテンツを作成、削除、フォーマット、リネームしません。

## ダウンロード

[Releases](https://github.com/blackkcold/MediaBridge/releases/latest) から最新の Apple Silicon ビルドを取得します。

1. `MediaBridge-<version>-macos-arm64.zip` と `SHA256SUMS.txt` をダウンロード。
2. 開く前に ZIP のチェックサムを検証。
3. 解凍した `MediaBridge.app` を `/Applications` へ移動。
4. 初回起動時に警告が表示された場合は、Finder のコンテキストメニューから「開く」を選択。

公開プレビューは Apple Silicon 向けで ad-hoc 署名です。Developer ID 署名と notarization はまだ公開リリースパイプラインに含まれていません。

## ソースからビルド

### 必要環境

- macOS 14 以降
- Xcode 16 または Swift 5.10+ 対応ツールチェーン

```bash
SWIFT_MODULECACHE_PATH="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
swift test --disable-sandbox

bash scripts/build-app.sh <version>
```

ビルドスクリプトは `dist/MediaBridge-<version>-macos-<arch>/` にバージョン付き成果物を生成し、既存のリリースディレクトリを上書きしません。匿名の一時ビルドルートを使用するため、ローカルマシンのパスがリリース成果物へ入りません。

GitHub Actions は macOS 14 上で、すべての Pull Request と `main` の更新ごとにビルドとテストを実行します。

## プロジェクト構成

```text
Sources/MediaBridgeCore/   コピーエンジン、カタログ、ハッシュ、監査、レポート、プラグイン
Sources/MediaBridgeApp/    SwiftUI アプリとデザインシステム
Tests/                     決定的なユニットテストと統合テスト
Packaging/                 アプリメタデータとアイコンアセット
Docs/                      アーキテクチャとプラグイン境界のドキュメント
scripts/                   再現可能なローカルビルドヘルパー
```

## ドキュメント

- [アーキテクチャ](Docs/ARCHITECTURE.md)
- [プラグイン API](Docs/PLUGIN_API.md)
- [コントリビューション](CONTRIBUTING.md)
- [開発ガイド](DEVELOPMENT.md)
- [セキュリティポリシー](SECURITY.md)
- [行動規範](CODE_OF_CONDUCT.md)
- [変更履歴](CHANGELOG.md)

## コントリビューション

[CONTRIBUTING.md](CONTRIBUTING.md) と [DEVELOPMENT.md](DEVELOPMENT.md) を参照してください。特に以下を守ってください。

- ソースを読み取り専用に保ち、検証不変条件を維持する。
- コピー、checkpoint、監査、カタログ、マイグレーションの変更にはテストを追加する。
- 実際の撮影素材、顧客情報、デバイスシリアル、認証情報、署名材料、絶対パスをコミットしない。
- セキュリティ問題は [SECURITY.md](SECURITY.md) から非公開で報告する。

## ライセンス

MediaBridge の許諾可能な独自素材は [MITNC-1.0](LICENSE)（`LicenseRef-MITNC-1.0`）のソース公開ライセンスであり、OSI 承認のオープンソースライセンスではありません。第 2 節は Anthropic および定義された除外対象者に対する権利を留保します。従来の MIT 許諾、ベンダー SDK、コーデック、サンプルメディア、サードパーティプラグインの元の条件は引き続き有効です。詳細は [NOTICE](NOTICE) を参照してください。
