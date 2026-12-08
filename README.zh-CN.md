<div align="center">

[English](README.md) · **简体中文**

<img src="docs/images/icon.png" width="128" alt="Explorer for Mac 图标">

# Explorer for Mac

**你熟悉的 Windows 11 文件资源管理器，为 macOS 原生重建。**

回车打开，F2 重命名，剪切粘贴开箱即用，地址栏直接输入路径。

[![最新版本](https://img.shields.io/github/v/release/leeechsh/Explorer-for-mac?label=release&color=2f6fde)](https://github.com/leeechsh/Explorer-for-mac/releases/latest)
[![构建](https://img.shields.io/github/actions/workflow/status/leeechsh/Explorer-for-mac/release.yml?label=build)](https://github.com/leeechsh/Explorer-for-mac/actions/workflows/release.yml)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](#系统要求)
[![Apple 芯片与 Intel](https://img.shields.io/badge/arm64%20%7C%20x86__64-supported-555)](#安装)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[**下载**](https://github.com/leeechsh/Explorer-for-mac/releases/latest) ·
[功能](#功能) ·
[安装](#安装) ·
[快捷键](#快捷键) ·
[从源码构建](#从源码构建)

<br>

<img src="docs/images/details-light.png" width="820" alt="Explorer for Mac 的详细信息视图">

</div>

## 为什么选择 Explorer for Mac？

从 Windows 换到 Mac，意味着要重新学习如何管理文件。
访达按回车是重命名，没有真正的剪切粘贴，不认退格键，还把路径藏了起来。

Explorer for Mac 让你在原生 Mac 应用里保留 Windows 的使用习惯。
它用 Swift 和 AppKit 编写，秒开，并跟随系统的外观和语言。

| 你想要… | Explorer for Mac | 访达 |
|---|---|---|
| 打开选中的项目 | <kbd>Enter</kbd> | <kbd>⌘</kbd> <kbd>↓</kbd>（回车是重命名） |
| 重命名 | <kbd>F2</kbd> | <kbd>Return</kbd> |
| 剪切粘贴 | <kbd>⌘</kbd> <kbd>X</kbd>，再 <kbd>⌘</kbd> <kbd>V</kbd> | 只能先拷贝，再 <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| 返回 | <kbd>Backspace</kbd> | <kbd>⌘</kbd> <kbd>[</kbd> |
| 输入路径 | 在地址栏里按 <kbd>⌘</kbd> <kbd>L</kbd>、<kbd>⌥</kbd> <kbd>D</kbd> 或 <kbd>F4</kbd> | 单独的“前往文件夹”对话框 |
| 文件夹排在前面 | 始终如此，并按数字自然排序 | 需要改设置 |
| 新建文本文件 | 新建 ▸ 文本文档 | 不支持 |
| 拷贝文件路径 | 右键 ▸ 复制文件地址 | 按住 <kbd>⌥</kbd> 再右键 |
| 把文件夹拷贝到同名文件夹上 | 像 Windows 一样合并内容 | 替换整个文件夹 |

> [!TIP]
> Windows 上的大多数 <kbd>Ctrl</kbd> 快捷键同样可用。<kbd>Ctrl</kbd> <kbd>C</kbd> 拷贝、<kbd>Ctrl</kbd> <kbd>V</kbd> 粘贴，使用中文输入法时也一样。

## 功能

### 导航
- **面包屑地址栏。** 点击路径中的一段即可跳转，点击旁边的 `›` 可选择子文件夹。可输入任意路径，支持 `~`、Windows 风格的反斜杠和 `%USERPROFILE%`。
- **标签页和多窗口。** 在新标签页中打开文件夹，拖动调整顺序（也可用“窗口”菜单中的**将标签页左移/右移**），用 <kbd>Ctrl</kbd> <kbd>Tab</kbd> 切换。可从菜单或程序坞打开更多窗口。
- **导航窗格**：主页、快速访问，以及“位置”：此 Mac 及其磁盘、云盘和废纸篓。
- **快速访问。** 把文件夹拖进来或通过右键菜单固定，拖动已固定的文件夹调整顺序。
- **此 Mac 视图。** 像 Windows 的“此电脑”一样显示常用文件夹和每个磁盘的可用空间。外接磁盘和网络磁盘可在导航窗格中推出。

### 文件
- 在文件夹、标签页和窗口之间**剪切、拷贝和粘贴**。剪切的项目在粘贴前保持半透明。
- 移动、拷贝、重命名、新建和移到废纸篓都可以**撤销和重做**。
- **冲突对话框**：替换、跳过或保留两者，并可应用到全部。
- **进度窗口**显示速度、剩余时间和取消按钮。取消会回滚已拷贝的内容。
- 一键**新建文件夹和文本文档**，并直接进入重命名。
- **ZIP**：压缩为 ZIP 和全部解压。非英文文件名会标记为 UTF-8。
- 用 `*.pdf` 这样的通配符**搜索**当前文件夹及其子文件夹。

### 云盘
- iCloud 云盘、OneDrive、Google Drive、Dropbox 等文件提供程序云盘显示在“位置”下。
- **状态**列像 Windows 一样显示每个项目是仅在线、已在此 Mac 上、正在同步还是出错。
- 右键可**下载**项目，或在此 Mac 上**释放空间**。

### 视图
- **详细信息、列表、中图标和大图标**，用 <kbd>⌘</kbd> <kbd>1</kbd> 到 <kbd>⌘</kbd> <kbd>4</kbd> 切换。
- 按名称、修改日期、类型、大小或创建日期**排序**，文件夹始终在前。
- 大小以易读的单位显示：`512 B`、`12.3 MB`、`1.24 GB`。
- **预览窗格**可预览图片、文本以及“快速查看”支持的所有内容。
- **属性窗口**显示大小、包含内容、日期和位置。
- 可切换显示**隐藏项目**和**文件扩展名**。

### 真正的 Mac 应用
- 浅色、深色或跟随系统的外观。
- 支持英语、韩语、日语、简体中文、西班牙语、德语和法语，跟随系统语言。
- 为 Apple 芯片和 Intel 分别提供原生版本。
- 节省内存：暂时不看的标签页会释放内存，切回时恢复原样。
- 自动更新：有新版本时，Explorer 会下载适合你的 Mac 的版本，核对校验值后重新启动。没有遥测，无需账号。

## 截图

<table>
  <tr>
    <td width="50%"><img src="docs/images/this-mac.png" alt="此 Mac 视图，显示文件夹和磁盘"></td>
    <td width="50%"><img src="docs/images/icons-dark.png" alt="深色模式下的大图标视图和两个标签页"></td>
  </tr>
  <tr>
    <td align="center"><b>此 Mac</b>：常用文件夹和磁盘用量</td>
    <td align="center">深色模式下的<b>大图标</b>和标签页</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/cut-paste.png" alt="三个已剪切的文件在粘贴前保持半透明"></td>
    <td width="50%"><img src="docs/images/type-a-path.png" alt="在地址栏中输入路径"></td>
  </tr>
  <tr>
    <td align="center"><b>剪切粘贴</b>：剪切的项目保持半透明</td>
    <td align="center">直接在地址栏中<b>输入路径</b></td>
  </tr>
</table>

## 安装

1. 打开[最新版本](https://github.com/leeechsh/Explorer-for-mac/releases/latest)，下载与你的 Mac 对应的文件：

   | 你的 Mac | 下载 |
   |---|---|
   | Apple 芯片（M1 或更新） | `Explorer-x.y.z-arm64.dmg` |
   | Intel | `Explorer-x.y.z-x86_64.dmg` |

   每个 DMG 旁边也有同一应用的 `.zip`，按需选择。

   不确定？选择 **苹果菜单 ▸ 关于本机**。显示“芯片：Apple M…”即为 Apple 芯片，显示“处理器：Intel…”即为 Intel。
2. 打开 DMG，把 **Explorer.app** 拖到**应用程序**快捷方式上。
3. 从应用程序文件夹打开 Explorer。

之后的版本会自动安装：有新版本时，Explorer 会提供**更新并重新启动**。

### 首次打开

发布的版本未经 Apple 公证，第一次打开时 macOS 会提示无法验证该应用并阻止打开。
用下面任意一种方式允许一次即可：

- 打开 **系统设置 ▸ 隐私与安全性**，向下滚动，点击 Explorer 旁边的**仍要打开**。
- 或在终端中运行：

  ```sh
  xattr -dr com.apple.quarantine /Applications/Explorer.app
  ```

之后即可正常打开。每个版本都附有文件的 SHA-256 校验值，可用来核对下载的文件。

### 系统要求

- macOS 14 Sonoma 或更新版本
- Apple 芯片或 Intel 处理器的 Mac

### 权限

第一次打开桌面、文稿或下载等文件夹时，macOS 可能会请求访问权限。
点击**允许**，Explorer 才能列出其中的内容。
如果想不受提示地浏览所有位置（包括废纸篓），请在 **系统设置 ▸ 隐私与安全性 ▸ 完全磁盘访问权限** 中打开 Explorer。

## 快捷键

<details open>
<summary><b>导航</b></summary>

| 操作 | 快捷键 |
|---|---|
| 打开 | <kbd>Enter</kbd> 或 <kbd>⌘</kbd> <kbd>↓</kbd> |
| 后退 / 前进 | <kbd>Backspace</kbd> 或 <kbd>⌘</kbd> <kbd>[</kbd> / <kbd>⌘</kbd> <kbd>]</kbd> |
| 向上一级 | <kbd>⌥</kbd> <kbd>↑</kbd> 或 <kbd>⌘</kbd> <kbd>↑</kbd> |
| 编辑地址 | <kbd>⌘</kbd> <kbd>L</kbd>、<kbd>⌥</kbd> <kbd>D</kbd>、<kbd>F4</kbd> 或 <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>G</kbd> |
| 搜索 | <kbd>⌘</kbd> <kbd>F</kbd>、<kbd>F3</kbd> 或 <kbd>Ctrl</kbd> <kbd>E</kbd> |
| 刷新 | <kbd>⌘</kbd> <kbd>R</kbd> 或 <kbd>F5</kbd> |
| 此 Mac / 主页 | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>H</kbd> |
| 应用程序 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>A</kbd> |

</details>

<details>
<summary><b>文件</b></summary>

| 操作 | 快捷键 |
|---|---|
| 重命名 | <kbd>F2</kbd> |
| 剪切 / 拷贝 / 粘贴 | <kbd>⌘</kbd> <kbd>X</kbd> / <kbd>⌘</kbd> <kbd>C</kbd> / <kbd>⌘</kbd> <kbd>V</kbd> |
| 移动到这里 | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>V</kbd> |
| 复制文件地址 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>C</kbd> |
| 复制副本 | <kbd>⌘</kbd> <kbd>D</kbd> |
| 移到废纸篓 | <kbd>Delete</kbd>、<kbd>⌘</kbd> <kbd>Backspace</kbd> 或 <kbd>Ctrl</kbd> <kbd>D</kbd> |
| 永久删除 | <kbd>⇧</kbd> <kbd>Delete</kbd> 或 <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Backspace</kbd> |
| 新建文件夹 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>N</kbd> |
| 撤销 / 重做 | <kbd>⌘</kbd> <kbd>Z</kbd> / <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>Z</kbd> 或 <kbd>Ctrl</kbd> <kbd>Y</kbd> |
| 属性 | <kbd>⌘</kbd> <kbd>I</kbd> |
| 全选 | <kbd>⌘</kbd> <kbd>A</kbd> |

这里的 `Delete` 指向前删除键，在 MacBook 上是 <kbd>Fn</kbd> <kbd>Backspace</kbd>。

</details>

<details>
<summary><b>窗口、标签页和视图</b></summary>

| 操作 | 快捷键 |
|---|---|
| 新建窗口 / 新建标签页 | <kbd>⌘</kbd> <kbd>N</kbd> / <kbd>⌘</kbd> <kbd>T</kbd> |
| 关闭标签页 | <kbd>⌘</kbd> <kbd>W</kbd> |
| 下一个 / 上一个标签页 | <kbd>Ctrl</kbd> <kbd>Tab</kbd> / <kbd>Ctrl</kbd> <kbd>⇧</kbd> <kbd>Tab</kbd> |
| 详细信息 / 列表 / 中图标 / 大图标 | <kbd>⌘</kbd> <kbd>1</kbd> 到 <kbd>⌘</kbd> <kbd>4</kbd> |
| 预览窗格 | <kbd>⌥</kbd> <kbd>P</kbd> |
| 显示隐藏项目 | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>.</kbd> |

</details>

## 常见问题

<details>
<summary><b>它会取代访达吗？</b></summary>

不会。访达会继续运行，因为 macOS 用它来显示桌面。
Explorer 是一个独立的应用，用来代替访达窗口。
需要访达时，在右键菜单中选择**在访达中显示**即可。
</details>

<details>
<summary><b>能让其他应用的"在访达中显示"打开 Explorer 吗？</b></summary>

大多数应用可以。在终端中运行下面的命令，然后退出并重新打开你使用的应用：

```sh
defaults write -g NSFileViewer -string com.vp.explorer
```

Explorer 会在新标签页中打开项目所在的文件夹并选中它。
这是 macOS 的隐藏设置。直接调用访达的应用仍会打开访达，
Explorer 自己的**在访达中显示**也始终打开访达。
要恢复原样：

```sh
defaults delete -g NSFileViewer
```
</details>

<details>
<summary><b>能从终端用 Explorer 打开文件夹吗？</b></summary>

可以。

```sh
open -a Explorer ~/Projects
```
</details>

<details>
<summary><b>为什么 Apple 芯片和 Intel 要分开下载？</b></summary>

每个文件只包含你的 Mac 实际运行的代码，下载大小约为通用版本的一半。
从源码构建时，`scripts/build-app.sh` 仍会生成同时支持两种架构的通用应用。
</details>

<details>
<summary><b>自动更新是怎样工作的？</b></summary>

Explorer 每天检查一次 GitHub 上的最新版本，也可以选择 **Explorer ▸ 检查更新…** 手动检查。
点击**更新并重新启动**后，它会下载适合你的 Mac 芯片的 zip，用该版本的 `SHA256SUMS.txt` 核对校验值，再检查应用的 Bundle ID、版本号和代码签名，然后替换自身并打开新版本。
任何一步失败，当前应用都保持原样。
如果 Explorer 无法替换自身（例如运行在只读位置），则会打开发布页面。
</details>

<details>
<summary><b>会收集数据吗？</b></summary>

不会。应用没有任何统计分析。
所有网络请求都只发往 GitHub：每天检查一次最新版本（只发送应用版本号），以及你选择安装更新时的下载。
可在 **Explorer ▸ 自动检查更新** 中关闭每日检查。
</details>

## 从源码构建

需要 Xcode 16 或更新版本以及 Swift 6 工具链。

```sh
git clone https://github.com/leeechsh/Explorer-for-mac.git
cd Explorer-for-mac
scripts/build-app.sh
open build/Explorer.app
```

| 命令 | 作用 |
|---|---|
| `scripts/build-app.sh` | 通用版本的发布构建（Apple 芯片和 Intel） |
| `ARCHS=arm64 scripts/build-app.sh` | 只为一种架构构建（`arm64` 或 `x86_64`） |
| `CONFIG=debug scripts/build-app.sh` | 只为本机构建的调试版本，速度更快 |
| `swift test` | 运行核心单元测试 |
| `python3 scripts/check-strings.py` | 查找缺失或不一致的翻译 |
| `scripts/make-signing-cert.sh` | 创建本地签名证书，重新构建后隐私权限依然有效 |
| `scripts/make-icon.sh` | 用 `scripts/make-icon.swift` 重新绘制应用图标 |
| `scripts/make-dmg.sh` | 把应用打包成拖放安装的 DMG |

### 发布版本

版本由 [GitHub Actions](.github/workflows/release.yml) 构建。

1. 在 `Resources/Info.plist` 中设置新版本号（`CFBundleShortVersionString` 和 `CFBundleVersion`）并提交。
2. 给这个提交打标签并推送标签：

   ```sh
   git tag v1.6.0
   git push origin v1.6.0
   ```

工作流会运行测试，为 `arm64` 和 `x86_64` 各构建一个 DMG 和一个 zip，并连同 `SHA256SUMS.txt` 一起发布为 GitHub Release。
应用内更新使用 zip 和校验值文件，请不要更改它们的文件名。
在 Actions 页面手动运行该工作流，只会构建这些文件，不会发布。

### 项目结构

```
Sources/
  ExplorerCore/   文件操作、排序、历史记录、路径解析、搜索、云同步状态
  Explorer/       AppKit 界面，全部用代码构建，不使用 storyboard
Tests/
  ExplorerCoreTests/
Resources/        Info.plist、应用图标和 *.lproj 字符串（以韩语原文为键）
scripts/          构建、打包、图标和翻译检查脚本
```

核心模块只依赖 Foundation，并有单元测试覆盖。
应用不依赖任何第三方库。

## 参与贡献

欢迎提交问题报告、想法和拉取请求。
请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md)，遇到问题请提交 [issue](https://github.com/leeechsh/Explorer-for-mac/issues/new/choose)。

## 致谢

Explorer for Mac 起源于 vp 的 [vp-k/explorer-for-mac](https://github.com/vp-k/explorer-for-mac)，该项目以 MIT 许可证发布。
本仓库在此基础上独立维护，并发布自己的版本。

## 许可证

以 [MIT 许可证](LICENSE) 发布。

Windows 和文件资源管理器是 Microsoft Corporation 的商标。
本项目与 Microsoft 或 Apple 没有关联，也未获得其认可。
