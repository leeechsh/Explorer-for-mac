<div align="center">

[English](README.md) · [한국어](README.ko.md) · [日本語](README.ja.md) · **简体中文** · [Español](README.es.md) · [Deutsch](README.de.md) · [Français](README.fr.md)

<img src="docs/images/icon.png" width="128" alt="Explorer for Mac 图标">

# Explorer for Mac

**你熟悉的 Windows 11 文件资源管理器，为 macOS 原生重建。**

回车键打开，F2 重命名，剪切粘贴开箱即用，还能直接在地址栏输入路径。<br>
这一切都在一个简洁的原生 Mac 窗口中。

[![最新版本](https://img.shields.io/github/v/release/vp-k/explorer-for-mac?label=release&color=2f6fde)](https://github.com/vp-k/explorer-for-mac/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](#系统要求)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![已经过 Apple 公证](https://img.shields.io/badge/Apple-notarized-34c759)](#安装)
[![许可证：MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**下载**](https://github.com/vp-k/explorer-for-mac/releases/latest) ·
[功能](#功能) ·
[快捷键](#键盘快捷键) ·
[从源码构建](#从源码构建)

<br>

<img src="docs/images/demo-en.gif" width="820" alt="演示：按 Enter 打开、F2 重命名、剪切与粘贴、输入路径、这台 Mac、标签页">

</div>

## 为什么选择 Explorer for Mac？

从 Windows 转到 Mac，意味着要重新学习怎么管理文件。
在访达里按回车是重命名，没有真正的剪切粘贴，Backspace 键不起作用，路径也藏了起来。

Explorer for Mac 让你在原生 Mac 应用中保留 Windows 的使用习惯。
它不是移植版，也不是网页套壳，而是用 Swift 和 AppKit 编写，秒开，并跟随系统的主题和语言。

| 你想要… | Explorer for Mac | 访达 |
|---|---|---|
| 打开所选项目 | <kbd>Enter</kbd> | <kbd>⌘</kbd> <kbd>↓</kbd>（回车是重命名） |
| 重命名 | <kbd>F2</kbd> | <kbd>Return</kbd> |
| 剪切并粘贴 | <kbd>⌘</kbd> <kbd>X</kbd>，然后 <kbd>⌘</kbd> <kbd>V</kbd> | 只能先拷贝，再按 <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| 后退 | <kbd>Backspace</kbd> | <kbd>⌘</kbd> <kbd>[</kbd> |
| 返回上一级 | <kbd>⌥</kbd> <kbd>↑</kbd> | <kbd>⌘</kbd> <kbd>↑</kbd> |
| 输入路径 | <kbd>⌘</kbd> <kbd>L</kbd>、<kbd>⌥</kbd> <kbd>D</kbd> 或 <kbd>F4</kbd>，直接在地址栏中输入 | 单独的“前往文件夹”对话框 |
| 文件夹排在前面 | 始终如此，并按数字自然排序 | 需要手动设置 |
| 新建文本文件 | 新建 ▸ 文本文档 | 不支持 |
| 复制文件路径 | 右键 ▸ 复制为路径 | 按住 <kbd>⌥</kbd> 再右键 |
| 粘贴到同一文件夹 | `报告 - 副本.txt` | `报告 副本.txt` |
| 将文件夹复制到同名文件夹上 | 合并内容，与 Windows 一致 | 替换整个文件夹 |

> [!TIP]
> Windows 上的大多数 <kbd>Ctrl</kbd> 快捷键也能用。<kbd>Ctrl</kbd> <kbd>C</kbd> 复制，<kbd>Ctrl</kbd> <kbd>V</kbd> 粘贴，即使在使用中文等非拉丁输入法时也一样。

## 功能

### 导航
- **面包屑地址栏。** 点击路径中的某一段即可跳转，点击旁边的 `›` 可选择子文件夹。
- **输入任意路径。** 支持 `~`、Windows 风格的反斜杠以及 `%USERPROFILE%`。
- **标签页。** 在新标签页中打开文件夹，拖动可调整顺序，按 <kbd>Ctrl</kbd> <kbd>Tab</kbd> 切换。
- **导航窗格**，包含主目录、快速访问、显示磁盘用量的“此 Mac”以及废纸篓。
- **快速访问。** 将文件夹拖入、通过右键菜单，或直接固定当前所在的文件夹。拖动已固定的文件夹即可调整顺序。
- **“此 Mac”视图。** 显示标准文件夹以及每个磁盘的可用空间，就像 Windows 上的“此电脑”。

### 文件
- 在文件夹、标签页和窗口之间**剪切、复制和粘贴**。被剪切的项目在粘贴前会以半透明显示。
- 移动、复制、重命名、新建项目和移到废纸篓都支持**撤销和重做**。
- **冲突对话框**，可选择替换、跳过或保留两者，并可应用于全部项目。
- **进度窗口**，显示速度、剩余时间和取消按钮。取消时会回滚已复制的内容。
- 一键**新建文件夹和文本文档**，创建后即可直接重命名。
- **ZIP。** 压缩为 ZIP 和全部解压缩。非英文文件名会标记为 UTF-8。
- 在当前文件夹及其子文件夹中**搜索**，支持 `*.pdf` 这样的通配符。

### 视图
- **详细信息、列表、中图标和大图标**，可用 <kbd>⌘</kbd> <kbd>1</kbd> 到 <kbd>⌘</kbd> <kbd>4</kbd> 切换。
- 按名称、修改日期、类型、大小或创建日期**排序**。文件夹始终排在前面。
- **预览窗格**，支持图片、文本以及快速查看能显示的任何内容。
- **属性窗口**，显示大小、包含内容、日期和位置。
- 可切换显示**隐藏的项目**和**文件扩展名**。

### 地道的 Mac 应用
- 浅色、深色或跟随系统主题。
- 支持简体中文、英文、韩文、日文、西班牙文、德文和法文，跟随系统语言。
- 通用二进制，同时支持 Apple 芯片和 Intel。
- 使用 Developer ID 签名，并经过 Apple 公证。
- 有新版本时提醒你。无遥测、无需账户。

## 截图

<table>
  <tr>
    <td width="50%"><img src="docs/images/this-mac.png" alt="显示文件夹和磁盘的“此 Mac”视图"></td>
    <td width="50%"><img src="docs/images/icons-dark.png" alt="深色模式下的大图标视图"></td>
  </tr>
  <tr>
    <td align="center"><b>此 Mac</b>：标准文件夹与磁盘用量</td>
    <td align="center">深色模式下的<b>大图标</b></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/tabs.png" alt="打开了多个标签页并显示滚动箭头"></td>
    <td width="50%"><img src="docs/images/chinese-dark.png" alt="深色模式下的简体中文界面"></td>
  </tr>
  <tr>
    <td align="center">打开很多时可以滚动的<b>标签页</b></td>
    <td align="center">跟随系统语言的<b>简体中文</b>界面</td>
  </tr>
</table>

## 安装

使用 [Homebrew](https://brew.sh)：

```sh
brew install --cask vp-k/tap/explorer-for-mac
```

之后可用 `brew upgrade --cask explorer-for-mac` 更新。

或手动安装：

1. 从[最新版本](https://github.com/vp-k/explorer-for-mac/releases/latest)下载 `Explorer-x.y.z.zip`。
2. 解压后将 **Explorer.app** 拖入**应用程序**文件夹。
3. 打开它。

本应用已经过 Apple 公证，打开时不会出现安全警告。

### 系统要求

- macOS 14 Sonoma 或更高版本
- 搭载 Apple 芯片或 Intel 处理器的 Mac

### 权限

首次打开桌面、文稿或下载等文件夹时，macOS 可能会请求访问权限。
请点击**允许**，以便 Explorer 列出其中的内容。
如果想浏览所有位置而不再弹出提示，请在**系统设置 ▸ 隐私与安全性 ▸ 完全磁盘访问权限**中打开 Explorer。

## 键盘快捷键

<details open>
<summary><b>导航</b></summary>

| 操作 | 快捷键 |
|---|---|
| 打开 | <kbd>Enter</kbd> 或 <kbd>⌘</kbd> <kbd>↓</kbd> |
| 后退 / 前进 | <kbd>Backspace</kbd> 或 <kbd>⌘</kbd> <kbd>[</kbd> / <kbd>⌘</kbd> <kbd>]</kbd> |
| 返回上一级 | <kbd>⌥</kbd> <kbd>↑</kbd> 或 <kbd>⌘</kbd> <kbd>↑</kbd> |
| 编辑地址 | <kbd>⌘</kbd> <kbd>L</kbd>、<kbd>⌥</kbd> <kbd>D</kbd>、<kbd>F4</kbd> 或 <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd> |
| 搜索 | <kbd>⌘</kbd> <kbd>F</kbd>、<kbd>F3</kbd> 或 <kbd>Ctrl</kbd> <kbd>E</kbd> |
| 刷新 | <kbd>⌘</kbd> <kbd>R</kbd> 或 <kbd>F5</kbd> |
| 此 Mac / 主目录 | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>H</kbd> |
| 应用程序 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>文件</b></summary>

| 操作 | 快捷键 |
|---|---|
| 重命名 | <kbd>F2</kbd> |
| 剪切 / 复制 / 粘贴 | <kbd>⌘</kbd> <kbd>X</kbd> / <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>V</kbd> |
| 移动到此处 | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| 复制为路径 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> |
| 创建副本 | <kbd>⌘</kbd> <kbd>D</kbd> |
| 移到废纸篓 | <kbd>Delete</kbd>、<kbd>⌘</kbd> <kbd>Backspace</kbd> 或 <kbd>Ctrl</kbd> <kbd>D</kbd> |
| 永久删除 | <kbd>⇧</kbd> <kbd>Delete</kbd> 或 <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Backspace</kbd> |
| 新建文件夹 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> |
| 撤销 / 重做 | <kbd>⌘</kbd> <kbd>Z</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Z</kbd> 或 <kbd>Ctrl</kbd> <kbd>Y</kbd> |
| 属性 | <kbd>⌘</kbd> <kbd>I</kbd> |
| 全选 | <kbd>⌘</kbd> <kbd>A</kbd> |

</details>

<details open>
<summary><b>窗口、标签页和视图</b></summary>

| 操作 | 快捷键 |
|---|---|
| 新建窗口 / 新建标签页 | <kbd>⌘</kbd> <kbd>N</kbd> / <kbd>⌘</kbd> <kbd>T</kbd> |
| 关闭标签页 | <kbd>⌘</kbd> <kbd>W</kbd> |
| 下一个 / 上一个标签页 | <kbd>Ctrl</kbd> <kbd>Tab</kbd> / <kbd>Ctrl</kbd> <kbd>⇧</kbd> <kbd>Tab</kbd> |
| 详细信息 / 列表 / 中图标 / 大图标 | <kbd>⌘</kbd> <kbd>1</kbd> 到 <kbd>⌘</kbd> <kbd>4</kbd> |
| 预览窗格 | <kbd>⌥</kbd> <kbd>P</kbd> |
| 显示隐藏的项目 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>.</kbd> |

</details>

这里的 `Delete` 指向后删除键，在 MacBook 上是 <kbd>Fn</kbd> <kbd>Backspace</kbd>。

## 常见问题

<details>
<summary><b>它会取代访达吗？</b></summary>

不会。访达会继续运行，因为 macOS 需要用它来显示桌面。
Explorer 是一个独立的应用，你可以用它来代替访达窗口。
需要访达时，在右键菜单中选择**在访达中显示**即可。
</details>

<details>
<summary><b>可以从终端用 Explorer 打开文件夹吗？</b></summary>

可以。

```sh
open -a Explorer ~/Projects
```
</details>

<details>
<summary><b>支持哪些语言？</b></summary>

应用界面支持简体中文、英文、韩文、日文、西班牙文、德文和法文，并跟随系统语言；系统语言为其他语言时显示英文。
翻译文件位于 `Resources/*.lproj`，欢迎贡献新的语言。
</details>

<details>
<summary><b>它会收集数据吗？</b></summary>

不会。本应用没有任何分析统计。
唯一的网络请求是每天在 GitHub 上检查一次最新版本，除应用版本号外不发送任何信息。
可在 **资源管理器 ▸ 自动检查更新** 中关闭。
</details>

## 从源码构建

需要 Xcode 16 或更高版本，以及 Swift 6 工具链。

```sh
git clone https://github.com/vp-k/explorer-for-mac.git
cd explorer-for-mac
scripts/build-app.sh
open build/Explorer.app
```

| 命令 | 作用 |
|---|---|
| `scripts/build-app.sh` | 通用二进制发布构建，使用临时（ad-hoc）签名 |
| `CONFIG=debug scripts/build-app.sh` | 更快的调试构建，仅适用于本机 |
| `swift test` | 运行核心单元测试 |
| `python3 scripts/check-strings.py` | 查找缺失或不一致的翻译 |
| `scripts/package.sh` | 构建并打包发布用的 zip |

如需使用你自己的 Apple 开发者账户进行签名和公证：

```sh
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=your-notarytool-profile \
scripts/package.sh
```

### 项目结构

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

核心模块仅依赖 Foundation，并由单元测试覆盖。
本应用没有任何第三方依赖。

## 参与贡献

欢迎提交 Bug 报告、想法和拉取请求。
请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md)。
问题和想法欢迎发到 [Discussions](https://github.com/vp-k/explorer-for-mac/discussions)。

如果它对你有帮助，请在 GitHub 上点一个 ⭐，让更多从 Windows 换过来的人找到它。

## 许可证

Explorer for Mac 基于 [MIT 许可证](LICENSE)发布。

Windows 和文件资源管理器是 Microsoft Corporation 的商标。
本项目与 Microsoft 或 Apple 无关，也未获得其认可。
