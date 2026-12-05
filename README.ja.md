<div align="center">

[English](README.md) · [한국어](README.ko.md) · **日本語** · [简体中文](README.zh-CN.md) · [Español](README.es.md) · [Deutsch](README.de.md) · [Français](README.fr.md)

<img src="docs/images/icon.png" width="128" alt="Explorer for Mac のアイコン">

# Explorer for Mac

**使い慣れた Windows 11 のエクスプローラーを、macOS ネイティブで作り直しました。**

Enter で開く。F2 で名前の変更。切り取りと貼り付けもそのまま使えます。アドレスバーにはパスを直接入力できます。<br>
そのすべてを、すっきりとしたネイティブの Mac ウインドウで。

[![最新リリース](https://img.shields.io/github/v/release/vp-k/explorer-for-mac?label=release&color=2f6fde)](https://github.com/vp-k/explorer-for-mac/releases/latest)
[![macOS 14 以降](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](#動作環境)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Apple による公証済み](https://img.shields.io/badge/Apple-notarized-34c759)](#インストール)
[![ライセンス: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**ダウンロード**](https://github.com/vp-k/explorer-for-mac/releases/latest) ·
[機能](#機能) ·
[ショートカット](#キーボードショートカット) ·
[ソースからビルド](#ソースからビルド)

<br>

<img src="docs/images/demo-en.gif" width="820" alt="デモ：Enter で開く、F2 で名前の変更、切り取りと貼り付け、パスの入力、この Mac、タブ">

</div>

## Explorer for Mac を選ぶ理由

Windows から乗り換えると、ファイル管理のやり方を一から覚え直すことになります。
Finder は Return を押すと名前の変更になり、本当の意味での切り取りと貼り付けがなく、Backspace は効かず、パスも見えません。

Explorer for Mac なら、Windows での操作の感覚をそのままネイティブの Mac アプリで使えます。
移植版でも Web ラッパーでもありません。Swift と AppKit で書かれており、すぐに起動し、システムのテーマと言語に従います。

| やりたいこと | Explorer for Mac | Finder |
|---|---|---|
| 選択した項目を開く | <kbd>Enter</kbd> | <kbd>⌘</kbd> <kbd>↓</kbd>（Return は名前の変更） |
| 名前の変更 | <kbd>F2</kbd> | <kbd>Return</kbd> |
| 切り取りと貼り付け | <kbd>⌘</kbd> <kbd>X</kbd> のあと <kbd>⌘</kbd> <kbd>V</kbd> | コピーしてから <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> のみ |
| 前に戻る | <kbd>Backspace</kbd> | <kbd>⌘</kbd> <kbd>[</kbd> |
| 1 つ上の階層へ | <kbd>⌥</kbd> <kbd>↑</kbd> | <kbd>⌘</kbd> <kbd>↑</kbd> |
| パスを入力する | <kbd>⌘</kbd> <kbd>L</kbd>、<kbd>⌥</kbd> <kbd>D</kbd> または <kbd>F4</kbd> でアドレスバーに直接 | 別の「フォルダへ移動」ダイアログ |
| フォルダーを先に表示 | 常に。数字も自然な順序で並べ替え | 設定が必要 |
| テキストファイルを作成 | 新規作成 ▸ テキスト ドキュメント | 非対応 |
| ファイルのパスをコピー | 右クリック ▸ パスのコピー | <kbd>⌥</kbd> を押しながら右クリック |
| 同じフォルダーに貼り付け | `レポート - コピー.txt` | `レポート のコピー.txt` |
| フォルダーを別のフォルダーに上書きコピー | Windows と同じく中身を統合 | フォルダー全体を置き換え |

> [!TIP]
> Windows の <kbd>Ctrl</kbd> ショートカットもほとんどそのまま使えます。<kbd>Ctrl</kbd> <kbd>C</kbd> でコピー、<kbd>Ctrl</kbd> <kbd>V</kbd> で貼り付け。日本語入力のままでも動作します。

## 機能

### ナビゲーション
- **パンくず式アドレスバー。** パスの一部をクリックするとそこへ移動し、横の `›` をクリックするとサブフォルダーを選べます。
- **どんなパスでも入力可能。** `~`、Windows 形式のバックスラッシュ、`%USERPROFILE%` にも対応しています。
- **タブ。** フォルダーを新しいタブで開き、ドラッグで並べ替え、<kbd>Ctrl</kbd> <kbd>Tab</kbd> で切り替えられます。
- **ナビゲーション ウィンドウ**には、ホーム、クイック アクセス、ドライブの使用量付きの「この Mac」、ゴミ箱があります。
- **クイック アクセス。** フォルダーをドラッグするか右クリックメニューからピン留めでき、今開いているフォルダーもピン留めできます。ピン留めしたフォルダーはドラッグで並べ替えられます。
- **「この Mac」ビュー。** Windows の「PC」のように、標準フォルダーとすべてのドライブを空き容量とともに表示します。

### ファイル操作
- フォルダー、タブ、ウインドウの間で**切り取り、コピー、貼り付け**。切り取った項目は貼り付けるまで薄く表示されます。
- 移動、コピー、名前の変更、新規作成、ゴミ箱への移動を**元に戻す／やり直す**。
- **競合ダイアログ**で置き換え、スキップ、両方残すを選べ、すべてに適用するオプションもあります。
- **進行状況ウインドウ**には速度、残り時間、キャンセルボタンを表示。キャンセルするとコピー済みの分も元に戻します。
- **新しいフォルダーと新しいテキスト ドキュメント**をワンクリックで作成し、すぐに名前を付けられます。
- **ZIP。** ZIP 形式で圧縮、すべて展開に対応。英語以外のファイル名は UTF-8 として記録します。
- 現在のフォルダー以下を**検索**。`*.pdf` のようなワイルドカードも使えます。

### 表示
- **詳細、一覧、中アイコン、大アイコン**を <kbd>⌘</kbd> <kbd>1</kbd>〜<kbd>⌘</kbd> <kbd>4</kbd> で切り替え。
- 名前、更新日時、種類、サイズ、作成日時で**並べ替え**。フォルダーは常に先頭に表示されます。
- 画像やテキストなど、クイックルックで表示できるものは**プレビュー ウィンドウ**で確認できます。
- サイズ、内容、日付、場所を表示する**プロパティ ウインドウ**。
- **隠しファイル**と**ファイル名拡張子**の表示切り替え。

### ネイティブな Mac アプリ
- ライト、ダーク、システム設定に合わせたテーマ。
- システムの言語に合わせて日本語、英語、韓国語、中国語（簡体字）、スペイン語、ドイツ語、フランス語で表示。
- Apple シリコンと Intel に対応したユニバーサルバイナリ。
- Developer ID で署名済み、Apple による公証済み。
- 新しいバージョンが出るとお知らせ。テレメトリなし、アカウント不要。

## スクリーンショット

<table>
  <tr>
    <td width="50%"><img src="docs/images/this-mac.png" alt="フォルダーとドライブを表示した「この Mac」ビュー"></td>
    <td width="50%"><img src="docs/images/icons-dark.png" alt="ダークモードの大アイコン表示"></td>
  </tr>
  <tr>
    <td align="center">標準フォルダーとドライブの使用量を表示する<b>「この Mac」</b></td>
    <td align="center">ダークモードの<b>大アイコン</b>表示</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/tabs.png" alt="スクロール矢印付きで多数のタブを開いた状態"></td>
    <td width="50%"><img src="docs/images/japanese.png" alt="日本語インターフェイスの詳細表示"></td>
  </tr>
  <tr>
    <td align="center">たくさん開くとスクロールできる<b>タブ</b></td>
    <td align="center">システムの言語に合わせた<b>日本語</b>インターフェイス</td>
  </tr>
</table>

## インストール

[Homebrew](https://brew.sh) を使う場合：

```sh
brew install --cask vp-k/tap/explorer-for-mac
```

アップデートは `brew upgrade --cask explorer-for-mac` で行えます。

手動でインストールする場合：

1. [最新リリース](https://github.com/vp-k/explorer-for-mac/releases/latest)から `Explorer-x.y.z.zip` をダウンロードします。
2. 解凍して、**Explorer.app** を**アプリケーション**フォルダーにドラッグします。
3. アプリを開きます。

Apple による公証済みなので、セキュリティ警告なしで開けます。

### 動作環境

- macOS 14 Sonoma 以降
- Apple シリコンまたは Intel 搭載の Mac

### アクセス許可

デスクトップ、書類、ダウンロードなどのフォルダーを初めて開くとき、macOS がアクセスの許可を求めることがあります。
Explorer が中身を表示できるように**許可**をクリックしてください。
確認なしですべてを閲覧したい場合は、**システム設定 ▸ プライバシーとセキュリティ ▸ フルディスクアクセス**で Explorer をオンにしてください。

## キーボードショートカット

<details open>
<summary><b>ナビゲーション</b></summary>

| 操作 | ショートカット |
|---|---|
| 開く | <kbd>Enter</kbd> または <kbd>⌘</kbd> <kbd>↓</kbd> |
| 戻る / 進む | <kbd>Backspace</kbd> または <kbd>⌘</kbd> <kbd>[</kbd> / <kbd>⌘</kbd> <kbd>]</kbd> |
| 1 つ上の階層へ | <kbd>⌥</kbd> <kbd>↑</kbd> または <kbd>⌘</kbd> <kbd>↑</kbd> |
| アドレスを編集 | <kbd>⌘</kbd> <kbd>L</kbd>、<kbd>⌥</kbd> <kbd>D</kbd>、<kbd>F4</kbd> または <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd> |
| 検索 | <kbd>⌘</kbd> <kbd>F</kbd>、<kbd>F3</kbd> または <kbd>Ctrl</kbd> <kbd>E</kbd> |
| 最新の情報に更新 | <kbd>⌘</kbd> <kbd>R</kbd> または <kbd>F5</kbd> |
| この Mac / ホーム | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>H</kbd> |
| アプリケーション | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>ファイル操作</b></summary>

| 操作 | ショートカット |
|---|---|
| 名前の変更 | <kbd>F2</kbd> |
| 切り取り / コピー / 貼り付け | <kbd>⌘</kbd> <kbd>X</kbd> / <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>V</kbd> |
| ここに移動 | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| パスのコピー | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> |
| 複製 | <kbd>⌘</kbd> <kbd>D</kbd> |
| ゴミ箱に入れる | <kbd>Delete</kbd>、<kbd>⌘</kbd> <kbd>Backspace</kbd> または <kbd>Ctrl</kbd> <kbd>D</kbd> |
| 完全に削除 | <kbd>⇧</kbd> <kbd>Delete</kbd> または <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Backspace</kbd> |
| 新しいフォルダー | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> |
| 元に戻す / やり直す | <kbd>⌘</kbd> <kbd>Z</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Z</kbd> または <kbd>Ctrl</kbd> <kbd>Y</kbd> |
| プロパティ | <kbd>⌘</kbd> <kbd>I</kbd> |
| すべて選択 | <kbd>⌘</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>ウインドウ、タブ、表示</b></summary>

| 操作 | ショートカット |
|---|---|
| 新しいウインドウ / 新しいタブ | <kbd>⌘</kbd> <kbd>N</kbd> / <kbd>⌘</kbd> <kbd>T</kbd> |
| タブを閉じる | <kbd>⌘</kbd> <kbd>W</kbd> |
| 次のタブ / 前のタブ | <kbd>Ctrl</kbd> <kbd>Tab</kbd> / <kbd>Ctrl</kbd> <kbd>⇧</kbd> <kbd>Tab</kbd> |
| 詳細 / 一覧 / 中アイコン / 大アイコン | <kbd>⌘</kbd> <kbd>1</kbd>〜<kbd>⌘</kbd> <kbd>4</kbd> |
| プレビュー ウィンドウ | <kbd>⌥</kbd> <kbd>P</kbd> |
| 隠しファイルを表示 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>.</kbd> |

</details>

ここでの `Delete` は前方削除キーのことで、MacBook では <kbd>Fn</kbd> <kbd>Backspace</kbd> です。

## よくある質問

<details>
<summary><b>Finder の代わりになりますか？</b></summary>

いいえ。macOS はデスクトップの表示に Finder を使うため、Finder は動作し続けます。
Explorer は、Finder のウインドウの代わりに使う別のアプリです。
Finder が必要なときは、右クリックメニューから **Finder に表示** を選んでください。
</details>

<details>
<summary><b>ターミナルからフォルダーを Explorer で開けますか？</b></summary>

はい。

```sh
open -a Explorer ~/Projects
```
</details>

<details>
<summary><b>どの言語に対応していますか？</b></summary>

アプリは日本語、英語、韓国語、中国語（簡体字）、スペイン語、ドイツ語、フランス語で表示でき、システムの言語に従います。それ以外の言語のシステムでは英語で表示されます。
翻訳ファイルは `Resources/*.lproj` にあり、新しい言語の追加を歓迎しています。
</details>

<details>
<summary><b>データを収集しますか？</b></summary>

いいえ。アプリには分析機能がありません。
ネットワーク通信は 1 日 1 回 GitHub で最新バージョンを確認するだけで、送信するのはアプリのバージョンのみです。
**エクスプローラー ▸ アップデートを自動的に確認** でオフにできます。
</details>

## ソースからビルド

Swift 6 ツールチェーンを含む Xcode 16 以降が必要です。

```sh
git clone https://github.com/vp-k/explorer-for-mac.git
cd explorer-for-mac
scripts/build-app.sh
open build/Explorer.app
```

| コマンド | 内容 |
|---|---|
| `scripts/build-app.sh` | ユニバーサルのリリースビルド（アドホック署名） |
| `CONFIG=debug scripts/build-app.sh` | この Mac 専用の高速なデバッグビルド |
| `swift test` | コアのユニットテストを実行 |
| `python3 scripts/check-strings.py` | 不足している翻訳や不一致の翻訳を検出 |
| `scripts/package.sh` | リリースをビルドして ZIP に圧縮 |

自分の Apple デベロッパアカウントで署名と公証を行う場合:

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=your-notarytool-profile \
scripts/package.sh
```

### プロジェクト構成

```
Sources/
  ExplorerCore/   File operations, sorting, history, path parsing, search, folder watching
  Explorer/       AppKit user interface, built in code without storyboards
Tests/
  ExplorerCoreTests/
Resources/
  en.lproj/       English strings
  ko.lproj/       Korean strings (Korean source text is the key)
  ja, zh-Hans, es, de, fr.lproj/   Japanese, Simplified Chinese, Spanish, German and French strings
scripts/          Build, packaging and translation checks
```

コアモジュールは Foundation のみに依存し、ユニットテストでカバーされています。
アプリはサードパーティの依存関係を一切持ちません。

## コントリビュート

バグ報告、アイデア、プルリクエストを歓迎します。
まず [CONTRIBUTING.md](CONTRIBUTING.md) をお読みください。
質問やアイデアは [Discussions](https://github.com/vp-k/explorer-for-mac/discussions) へどうぞ。

気に入っていただけたら、GitHub で ⭐ を付けてください。Windows から移ってくる人が見つけやすくなります。

## ライセンス

Explorer for Mac は [MIT ライセンス](LICENSE)のもとで公開されています。

Windows およびエクスプローラーは Microsoft Corporation の商標です。
このプロジェクトは Microsoft および Apple とは無関係であり、両社による承認を受けたものではありません。
