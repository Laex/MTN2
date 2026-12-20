# Modern Terminal Navigator 2 (MTN2)

[English](README.md) | [Русский](README.ru.md) | [Deutsch](README.de.md) | **中文** | [Türkçe](README.tr.md)

文件管理与真正的终端合二为一，全程键盘操作。基于 **Necromancer's DOS Navigator** 与 **Far Manager** 理念的双面板文件管理器，内置控制台、终端标签页、文件查看器和编辑器。

[![CI](https://github.com/Laex/MTN2/actions/workflows/ci.yml/badge.svg)](https://github.com/Laex/MTN2/actions/workflows/ci.yml)
[![License: MPL-2.0](https://img.shields.io/badge/license-MPL--2.0-blue.svg)](LICENSE)

![MTN2：带标签页的双面板](docs/images/mtn2-panels.png)

[项目主页](https://laex.github.io/MTN2/zh/) ·
[下载最新版本](https://github.com/Laex/MTN2/releases/latest) ·
[功能特性](docs/FEATURES.md)（英语） · [更新日志](CHANGELOG.md) · [常见问题](docs/FAQ.md)（英语） · [参与贡献](CONTRIBUTING.md)（英语） ·
[讨论区](https://github.com/Laex/MTN2/discussions) ·
[Habr 文章](https://habr.com/ru/articles/1087174/)（俄语）

MTN2 面向在 DOS Navigator 与 Far Manager 陪伴下成长、习惯用键盘工作的人：系统与网络工程师、开发者、管理员。它不取代 Far Manager，也不与 Total Commander 竞争，只是又一个有自己使用习惯的双面板管理器。

界面为文本用户界面（TUI），在常规 GUI 窗口中渲染：基于 Delphi FireMonkey 画布（Skia 渲染，支持通过 `--no-skia` 回退到标准画布）的虚拟字符网格，支持 TrueType 字体、Unicode 与 32 位色彩。中日韩（CJK）表意文字占用两列宽度（双宽），与其他现代终端表现一致。

## 为什么选择 MTN2

- **文件管理器与真正的终端合二为一。** 面板、基于 ConPTY 的终端标签页（cmd、PowerShell、WSL、SSH）；Vim、htop 等 TUI 程序与在普通终端中一样运行。
- **一切皆文件夹。** 压缩包（zip、7z 等）、SFTP、FTP/FTPS、WebDAV、S3、Docker 容器、Android 设备、系统进程、Windows 服务与注册表，以及其他插件文件系统，都能像普通目录一样打开和复制。
- **处理海量数据依然流畅。** 复制、移动、删除作为后台任务运行；搜索结果（最多 50,000 个）实时进入面板；大文件以流式方式读取。
- **强大的搜索。** 支持按通配符、文本内容（UTF-8、UTF-16、Windows-1251、CP866）、带 `??` 通配的十六进制字节、大小、日期和属性查找。
- **无需外部工具即可查看与编辑。** 十六进制、Markdown、语法高亮、跟随日志末尾、快速查看中的图片，编辑器中的矩形块与书签。
- **对比与同步。** 按时间、大小、内容比较文件夹；两个文件的逐行差异；双向同步，删除操作也会同步。
- **无需死记硬背。** 带说明的命令面板（**Shift+F9**）、新场景下的按键提示、**F1** 上下文帮助。
- **你的外观，你的按键。** 十余种主题（Far、Norton、Midnight、Total Commander、Dracula、Nord 等）、主题编辑器、文件颜色分组、可完全自定义的快捷键。
- **Windows 与 Linux。** Windows 上为图形窗口；Linux 上有 `mtn2-tui`（支持 SSH 与 `tmux`）和 SDL2 窗口；提供 `tar.gz`、`.deb`、`.rpm` 软件包。
- **自由且无意外。** MPL-2.0 许可，无遥测、无安装程序，提供便携版，仅在你同意后更新，支持插件（原生、WebAssembly 与 Lua 宏）。

## 快速开始

1. 从[最新发布页](https://github.com/Laex/MTN2/releases/latest)下载 `MTN2-<版本>-win64.zip`，解压到任意文件夹即可：无需安装程序，也无需管理员权限。
2. 运行 `MTN2.exe`。设置保存在 `%APPDATA%\MTN2`；便携版（`-portable.zip`）把所有内容放在程序旁边。
3. 从这些按键开始：

| 按键 | 作用 |
|---|---|
| **Shift+F9** | 命令面板：按名称查找任意菜单项，并在旁边显示它的按键 |
| **F1** | 当前窗口的帮助 |
| **Tab**、**F5**、**F6** | 切换面板、复制、移动 |
| **F3**、**F4** | 查看和编辑光标所在的文件 |
| **Ctrl+Q** | 在另一个面板中快速查看文件 |
| **Alt+F7** | 查找文件 |
| **Ctrl+O** | 面板下方的控制台（**Esc** 返回面板） |
| **Ctrl+Shift+N** | 新建终端标签页 |

Linux（`mtn2-tui`、`mtn2-sdl`）请见下文“安装指南”。程序在首次进入新的状态（压缩包、选中文件、控制台、查看器等）时，也会提示常用按键；可在**选项 → 界面**中关闭提示。

## 设计原则

- **无遥测、无云端功能。** 唯一的网络访问是向 GitHub 检查新版本（每天启动时一次）；可在 **≡ → 检查更新...** 中关闭（“启动时检查更新”）。
- **便携。** 单个目录，无需安装程序，不写注册表；便携版的设置保存在 `MTN2.exe` 同级目录，普通版保存在 `%APPDATA%\MTN2`。设置、主题与快捷键映射均为普通 JSON 文件。
- **键盘优先。** 快捷键布局接近 Far Manager，可完全自定义；标签页与终端的用法类似 ConEmu。
- **真正的终端。** 控制台基于 ConPTY（cmd、PowerShell、WSL、SSH），而非模拟。
- **可扩展。** 原生与 WebAssembly 插件以及 Lua 宏：自定义文件系统、面板、命令、对话框、文本着色。插件在首次使用时才加载，不用的插件不占内存。

> Habr 文章将名称解释为 Modern Turbo Navigator；当前名称为 **Modern Terminal Navigator**。


## 截图

| | |
|---|---|
| ![带标签页的双面板](docs/images/mtn2-panels.png) | ![压缩包作为文件夹](docs/images/mtn2-archive.png) |
| 带标签页的面板，Far Classic 主题 | 压缩包可作为文件夹打开 |
| ![Markdown 查看器](docs/images/mtn2-markdown.png) | ![带 JSON 高亮的编辑器](docs/images/mtn2-editor.png) |
| 支持表格的 Markdown 查看器 | 编辑器；高亮由插件提供 |
| ![内置控制台](docs/images/mtn2-console.png) | ![Dracula 主题](docs/images/mtn2-dracula.png) |
| 内置控制台（Ctrl+O） | Dracula 主题 |

## 演示

| | |
|---|---|
| ![命令面板](docs/images/mtn2-demo-palette.en.gif) | ![压缩包作为文件夹](docs/images/mtn2-demo-archive.en.gif) |
| 命令面板（**Shift+F9**）：按名称搜索，旁边显示按键 | 压缩包像文件夹一样打开，并给出按键提示 |
| ![选择文件与快速查看](docs/images/mtn2-demo-selection.en.gif) | ![跟随日志末尾](docs/images/mtn2-demo-follow.en.gif) |
| 选择文件（**Ins**）与快速查看（**Ctrl+Q**） | 查看日志并跟随其末尾（**Ctrl+Shift+F**） |

## 功能特性

- **面板：** 支持标签页的双面板、可调整面板宽度（鼠标拖动，`Ctrl+Alt+←` / `Ctrl+Alt+→`，`Ctrl+Num5` 重置）、展平视图（`Ctrl+B`）、简要/完整/多列显示模式、排序、快速搜索与实时筛选、通配符选择、目录对比、历史记录与常用文件夹列表、文件名末尾点高亮显示、支持长路径（> MAX_PATH）。
- **文件操作：** 支持进度显示的后台任务复制、移动与删除，同目录复制自动命名建议（`name (2).ext`），支持带引号名称创建，属性与时间戳修改，相对与绝对软/硬链接（`Alt+Shift+F6`），回收站，校验和计算，目录同步。
- **控制台与终端：** 面板下方的命令行输入、真正的 ConPTY（cmd、PowerShell、pwsh、Git Bash、WSL、SSH）、ANSI/VT 转义序列解析、面向 TUI 程序的备用屏幕缓冲、终端工作区。从面板或命令行启动的控制台程序在内置控制台中运行，输出保留在屏幕上（`Ctrl+O`）。
- **查看与编辑：** 内置 Viewer（文本、十六进制、大文件流式加载）、Editor、快速查看（`Ctrl+Q`）、Markdown 预览、支持外部查看器与编辑器。
- **虚拟文件系统（VFS）：** 压缩包浏览（zip、基于 `7z.dll` 的 7z）、SSH 上的 SFTP、FTP / FTPS / WebDAV / S3（“网络连接”插件）、Docker 与 Kubernetes 的容器和 Pod、通过 `adb` 访问 Android 设备（`adb` 取自 `PATH` 或 Android SDK）、系统进程与服务列表（状态、优先级、CPU、内存、启动/停止）、Windows 注册表、其他插件扩展 VFS。
- **搜索（`Alt+F7`）：** 按通配符、内容（UTF-8、UTF-16、Windows-1251、CP866）、带 `??` 通配的十六进制字节、大小、日期和属性。结果在搜索过程中就出现在面板里（最多 50,000 个文件），可像普通文件夹一样操作。进行中的搜索可发送到后台（标签行中的标记显示已找到的文件数），也可留在面板中，列表会继续增加。
- **对比与同步：** 按时间、大小或内容比较文件夹（后台运行，可中断）；两个文件的逐行差异（`Ctrl+Alt+C`）；目录同步（双向模式在确认后也会同步删除）；按 SHA-256 查找重复文件，并可按规则标记多余副本（保留最新、最旧、路径最短或指定文件夹中的那一份）；跳转到另一面板中的同名文件（`Ctrl+Alt+M`）。
- **日志与二进制文件：** 跟随不断增长文件的末尾（`Ctrl+Shift+F`，支持日志轮转）、十六进制模式下的字节搜索、文本文件高亮、快速查看中的图片。
- **命令行与自动化：** 按已输入前缀列出历史命令、为 shell 设置环境配置（`environment.json`）、`MTN2 路径1 路径2` 以标签页打开、`--view` 与 `--edit` 打开查看器和编辑器、`--update` 无窗口更新、将文件列表导出为 Markdown 或 CSV。
- **宏：** “宏”插件运行用 Lua 编写的宏。`Ctrl+.` 把按下的按键录制到宏文件；宏可用自己的快捷键或在面板、查看器、编辑器和控制台的“宏”菜单中启动，启动前还能检查程序状态（区域、已标记文件、选区）。宏是普通文本文件，发行包附带三个示例（`samples\macros`）。说明见宏对话框中的 F1 帮助。
- **Git 与其他：** “Git status” 插件在状态栏显示分支与变更数量，按 git 状态为面板中的文件名着色，Ctrl+Shift+G 在内置查看器中打开文件的 `git diff`；通过“插件”菜单可将文件加入或移出暂存区、提交和切换分支；Ctrl+Shift+F12 跳转到常用文件夹；可选的面板 Vim 按键（`hjkl`、`g`、`G`、`/`、`:`）；带优先级的颜色分组；空闲时出现鲨鱼屏保。
- **个性化设置：** 可自定义快捷键映射（`keymap.json`）、基于文件的主题系统（Far Classic、Norton Commander、Midnight Commander、Total Commander、Gruvbox、Tokyo Night、Dracula、Nord、Solarized、Light、High Contrast 等；可通过内置主题编辑器创建自定义主题）、用户菜单（F2）、专门的“跳转”菜单（Go menu）、自适应面板类型的上下文菜单、命令面板（`Shift+F9`，搜索菜单项、设置项、驱动器项及不可用命令）、文件关联、F1 上下文帮助。
- **多语言：** 界面和帮助文档支持英语、俄语、德语和简体中文；语言可在 **选项 → 界面...**（Options → User interface...）中选择并实时生效，无需重启。可通过在 `MTN2.exe` 同级目录下放置 `resource\<语言代码>\` 文件夹（`locale.json`、`strings.json`，帮助文档在 `help\` 中）添加自定义语言，无需重新编译。程序内仅内置英语。
- **Unicode：** CJK 汉字（基本多语言平面）、平假名、片假名、谚文及全角字符在控制台、面板、标签页和标题中均以双列宽度显示；缺失字符自动使用系统字体回退渲染。
- **插件系统：** 原生 DLL 与 WebAssembly（基于 Wasmtime）—— 支持自定义 VFS 方案及专属面板、菜单项、按键绑定、消息总线。已定义对话框、覆盖层与状态栏的插件协议，目前由主程序内部使用——详见 [PLUGIN_BOUNDARIES](docs/PLUGIN_BOUNDARIES.md)。插件清单（`plugin.json`）声明其命令、菜单项和唤醒它的事件，程序仅在用到其中之一时才加载该插件。
- **自动更新：** 每日自动检查 GitHub 上的新版本；下载（包含 SHA-256 校验）、安装及重启均需用户确认。菜单入口：**≡ → 检查更新...**。

支持 Windows x64（图形界面程序）与 Linux x86-64：`mtn2-tui` 运行在全屏文本终端中，拥有完全相同的面板、查看器、编辑器、控制台与插件，支持 SSH 远程连接与 `tmux`（参见 [docs/LINUX.md](docs/LINUX.md)）。实验性的 Linux 图形界面版本 `mtn2-sdl` 在普通 SDL2 窗口中显示相同的窗口：使用系统字体，支持鼠标与滚轮、任意键盘布局输入、桌面剪贴板，以及快速预览中的图片。它可运行于 X11 与 Wayland（Windows 下通过 WSLg），包含在 `tar.gz`、`.deb` 与 `.rpm` 软件包中，需要 `libSDL2` 与 `libfreetype`（PNG 和 JPEG 另需 `libSDL2_image`）：依赖项与参数详见 [docs/LINUX.md](docs/LINUX.md)（俄语）。macOS 构建已在规划中。

## 性能与体积

测试版本 0.5.13.11（Release 构建）：Windows 11 专业版（内部版本 26300）、Intel Core i9-13900KF、64 GB 内存、NVMe 固态硬盘，
Microsoft Defender 实时保护开启。文件数据已在系统缓存中；每个数值为多次运行的中位数。换用其他电脑、硬盘或杀毒软件，结果会不同。

**窗口**（默认设置，从启动 `MTN2.exe` 起计）：

| 项目 | 结果 |
|---|---|
| 窗口出现 / 面板绘制完成 | 0.34 秒 / 0.46 秒 |
| 启动 15 秒后的内存（专用工作集） | 41 MB |
| 同上，面板中打开含 100,000 个文件的文件夹 | 150 MB |
| 空闲时的 CPU 时间 | 低于单个逻辑处理器的 1% |

**核心操作**（不含屏幕绘制）：

| 项目 | 结果 |
|---|---|
| 读取并排序含 10,000 / 100,000 个文件的文件夹 | 0.1 秒 / 1.0 秒 |
| 列出含 10,000 个条目的 ZIP 压缩包 | 0.05 秒 |
| 在 1,000 个文件夹的 100,000 个文件中按掩码查找 | 0.15 秒 |
| 在 5,000 个 64 KB 文件中查找文本 | 1.3 秒 |
| 打开 1 GB 文本文件（1490 万行）：显示首批行 / 行索引完成 | 低于 0.01 秒 / 0.7 秒 |
| 跳转到该文件的任意位置 | 低于 1 毫秒 |
| 对整个文件查找字符串（查看器的搜索引擎） | 7 秒 |

**体积与组成：**0.5.13 正式版安装包 Windows（`.zip`）为 48 MB，Linux 为 30–54 MB；仓库包含 29 个插件、4 种界面语言、
23 个主题文件和 3,143 个测试（在 Windows 上全部通过）。

重复测量（需要 RAD Studio；请先关闭 MTN2，测量期间不要遮挡其窗口）：

```powershell
./src/build.ps1 -Config Release
./src/tools/measure.ps1     # -Root <文件夹> 指定磁盘；-SkipGui 跳过窗口测量
```

脚本会在临时文件夹中生成约 1.4 GB 测试数据，结束后删除，并使用独立的设置文件夹运行程序。

## 安装指南

预编译版本可在 [Releases](https://github.com/Laex/MTN2/releases) 页面下载：

- `MTN2-<版本>-win64.zip` – 配置和历史记录保存在 `%APPDATA%\MTN2`；
- `MTN2-<版本>-win64-portable.zip` – 便携版：所有内容均存放在 `MTN2.exe` 同级目录下；
- `MTN2-<版本>-linux-x64.tar.gz`、`MTN2-<版本>-linux-x64.deb` 与 `MTN2-<版本>-linux-x64.rpm` – Linux 版本：`mtn2-tui`（在终端窗口内运行，支持 SSH）与实验性的图形版 `mtn2-sdl`（SDL2 窗口，需要 `libSDL2` 与 `libfreetype`）：
  安装指南、依赖项与参数说明详见 [docs/LINUX.md](docs/LINUX.md)。

**Windows：** 通过 [Scoop](https://scoop.sh)：`scoop bucket add mtn2 https://github.com/Laex/scoop-mtn2` 与 `scoop install mtn2`。或者只需解压至任意文件夹并运行 `MTN2.exe` 即可。之后程序支持自动更新（菜单 **≡ → 检查更新...**）。发布包中包含来自 [7-Zip](https://www.7-zip.org) 的 `7z.dll`（GNU LGPL 许可；许可证文本位于 `plugins\mtn.7z\license.txt`，详情参阅 [THIRD-PARTY.md](THIRD-PARTY.md)），用于打开 7z 及其他 7-Zip 支持的格式。可在 `plugins\mtn.7z\` 中替换为您自己的 x64 版本；zip 格式无需此 DLL 即可原生打开。

**Linux：** `tar xzf MTN2-*-linux-x64.tar.gz && ./mtn2/install.sh`（为所有用户安装请加 `sudo`），、`sudo apt install ./MTN2-*-linux-x64.deb` 或 `sudo dnf install ./MTN2-*-linux-x64.rpm`。安装后 `mtn2` 启动终端版，`mtn2-sdl` 启动 SDL2 窗口。解压后的文件夹也可免安装运行：`mtn2/mtn2-tui` 与 `mtn2/mtn2-sdl` 可就地启动。

### 开发版构建（Dev Builds）

每次向 `main` 分支提交代码后，预发布（dev）构建会自动发布在独立仓库 [Laex/MTN2-dev](https://github.com/Laex/MTN2-dev/releases) 中。如需自动接收开发版更新，请打开 **≡ → 检查更新...** 并勾选 dev 渠道复选框；取消勾选即可随时切回稳定版本。开发版构建包含最新特性，但稳定性可能稍低。

## 编译源码

需要 RAD Studio 13（Delphi，`Studio\37.0`）及 Windows x64；编译 WASM 插件 `mtn.ws` 需要 Rust。
Linux 版本在 Windows 环境下通过 `dcclinux64` 编译器进行交叉编译，其测试套件在 WSL 中运行。

```powershell
./src/build.ps1 -Config Release -Platform Win64   # bin\win64\MTN2.exe + bin\win64\plugins\
./src/tests/run-tests.ps1                          # DUnitX 回归测试
./src/build-linux.ps1                              # bin\linux64\mtn2-tui
./src/tests/run-tests-linux.ps1                    # 在 WSL 中运行相同测试
```

运行：`bin\win64\MTN2.exe [--no-skia] [--fps] [路径]`。详细说明请参阅 [docs/BUILDING.md](docs/BUILDING.md)。

## 仓库结构

| 路径 | 内容说明 |
|---|---|
| `src/Core` | 核心引擎：面板、VFS、控制台、编辑器、对话框、插件宿主 |
| `src/Platform` | 平台适配层：包含同名模块的 `Windows` 与 `Posix` |
| `src/Hosts` | 外壳宿主：`Ansi` – 文本终端版本 |
| `src/Forms`, `src/dialogs`, `src/Assets/themes` | 主窗体、JSON 对话框、默认主题 |
| `src/plugins` | 内置插件（`mtn.7z`、`mtn.adb`、`mtn.tmp`、`mtn.git`、`mtn.csv`、`mtn.docview`、`mtn.pdf`、`mtn.logfilter`、`mtn.lua`、`mtn.ws`、`mtn.winsys`、`mtn.docker`、`mtn.rclone`、`mtn.everything`、`mtn.jtree`、`mtn.meta`、`mtn.diskmap`、WASM 演示） |
| `src/tests` | 按组划分的 DUnitX 回归测试及运行脚本 `run-tests.ps1` |
| `src/tools` | DialogDesigner、ExportDialogJson、`Group.groupproj` 项目组、工具脚本 |
| `bin/win64`, `bin/linux64` | 各平台构建输出目录 |
| `bin/win64/resource` | 语言包（界面文本和 F1 帮助文档：en/ru/de/zh）及随附主题（`themes/`），随程序一同发布 |
| `docs` | 开发者文档、截图（`docs/images`） |

## 相关文档

- [SDS.md](docs/SDS.md) – 完整软件规格说明书：理念、数据结构、API、路线图。
- [ARCHITECTURE.md](docs/ARCHITECTURE.md) – 架构分层、数据流及系统不变量。
- [BUILDING.md](docs/BUILDING.md) – 构建指南、测试、CI/CD。
- [LINUX.md](docs/LINUX.md) – Linux 终端版本：安装、运行参数与依赖说明。
- [THEMES.md](docs/THEMES.md) – 主题文件格式与颜色角色定义。
- [HELP.md](docs/HELP.md) – 单文件完整用户帮助手册。
- 插件接口规范：[PLUGIN_BOUNDARIES](docs/PLUGIN_BOUNDARIES.md)、[PANEL](docs/PANEL_PLUGIN.md)、
  [DIALOG](docs/DIALOG_PLUGIN.md)、[INPUT](docs/INPUT_PLUGIN.md), [OVERLAY](docs/OVERLAY_PLUGIN.md)、
  [STATUS](docs/STATUS_PLUGIN.md)、[TEXTAREA](docs/TEXTAREA_PLUGIN.md)、[TOOLBAR](docs/TOOLBAR_PLUGIN.md)、
  [UI_PRIMITIVES](docs/UI_PRIMITIVES.md)。

## 项目研发背景

在 MTN2 的开发过程中应用了人工智能辅助工具（包括自研工具）。利用 AI 完成了：

- 项目前期文档准备：规格说明书（[SDS.md](docs/SDS.md)）、架构概述、`docs/` 中的插件协议描述；
- 路线图跟踪与任务规划；
- 代码中绝大多数注释的编写；
- 基于 DUnitX 的回归测试套件（`src/tests`）；
- 面向用户的文本文档：F1 帮助（`bin/win64/resource/<语言代码>/help`）、[CHANGELOG.md](CHANGELOG.md) 以及版本发布说明。

## 许可证

[Mozilla Public License 2.0](LICENSE)。
