<p align="center">
  <img src="Artwork/Screcord.png" width="136" height="136" alt="Screcord">
</p>

<h1 align="center">Screcord</h1>
<p align="center">
  macOS 录屏工具 · <a href="https://github.com/YinMo19/screcord/releases/latest">下载最新版</a> · Apple Silicon / Intel
</p>

按 **⌃⌘R** 选择窗口、全屏或任意区域。录完后，MP4 会保存到「下载」文件夹，并自动复制到剪贴板。

用 Swift、AppKit、SwiftUI 和 ScreenCaptureKit 实现的 macOS 录屏工具。界面跟随系统语言，支持简体中文和英语。

## 安装

在 **macOS 15 或更高版本**上，从 [Releases](https://github.com/YinMo19/screcord/releases/latest) 下载名称以 `macOS-universal.zip` 结尾的文件。解压后将 `Screcord.app` 拖入「应用程序」并打开。发布版内置 FFmpeg，无需另装 Homebrew。打开后默认没有窗口，按 **Control + Command + R** 唤起选区。

如果系统要求授权，请在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」中允许 Screcord。只有开启麦克风录制时才会请求麦克风权限。

**Quick start** — Download the [universal macOS release](https://github.com/YinMo19/screcord/releases/latest), unzip it, move Screcord to Applications and open it. Press **⌃⌘R** to select a window or drag a region. Press **Space** for the whole display, **Return** to record, then **⌃⌘R** to stop. The MP4 lands in Downloads and is copied to the clipboard.

## 使用

1. 启动 `screcord.app` 后应用在后台等待快捷键，首次启动也不弹窗。默认隐藏 Dock 和菜单栏图标。待机时不枚举窗口，不启动录屏、编码或轮询任务。
2. 按 **⌃⌘R** 进入灰色遮罩。移动鼠标预选窗口，单击确定。也可以从任意位置拖动框选区域。点桌面空白处或按 **空格** 选择当前显示器全屏。
3. 松开鼠标后，选区下方出现一行工具条。下方空间不足时会避开屏幕边缘。可调整画质、帧率、系统声音和麦克风。默认开启系统声音，关闭麦克风。框选后可以拖动选区或用八个控制点缩放，在选区外拖动可重新框选。按 **Esc** 直接取消并隐藏。
4. 按 **Return**、再按一次 **⌃⌘R** 或点击“录制”。首次录制时请按系统提示允许屏幕与系统音频录制。开启麦克风时才申请麦克风权限。macOS 如要求重新打开应用，请按系统提示操作。
5. 按 **⌃⌘R** 或点击计时器中的停止按钮。完成后在 **下载** 文件夹找到 MP4，也可以直接按 **⌘V** 把文件粘贴到访达或支持文件的聊天输入框。

**录制菜单栏弹窗**时，先打开菜单，再按快捷键。把鼠标移到弹窗上，按一次 **Return** 选中，第二次 **Return** 开始录制。这个流程无需点击菜单外部。要同时包含图标和菜单，可以从屏幕顶边开始拖动框选。

预选框使用 macOS 报告的窗口边界，包含应用留出的透明区域。如需缩小范围，可直接拖动框选或调整浮窗选区的控制点。

选择遮罩和录制工具条不会请求键盘焦点。选择期间临时注册 Esc、Return 和空格，退出选择时释放。普通窗口按窗口 ID 跟随，菜单和浮窗按屏幕区域录制。弹窗关闭后，该区域内露出的其他内容也会被录制。部分应用会自行收起菜单，建议录制前先授权，并在收起后重新打开菜单。

选好录制范围后点击齿轮，可修改全局快捷键、鼠标指针和菜单栏图标，也可开启按快捷键直接录制全屏。重新打开正在运行的应用也能进入选择界面。退出应用请用设置里的“退出 Screcord”。

如果另一应用也使用该快捷键，设置中会出现橙色提示，两个应用可能同时响应。若系统拒绝注册，应用会打开设置提醒重新选择。

## 录制与文件

应用把时间戳、NV12 视频和 PCM 音频通过内存管道交给 FFmpeg。视频采用 libx264 的 H.264 High、8 位 4:2:0、veryfast 预设和可变帧率。画面不动时会减少重复帧。启用声音时输出 AAC-LC 48 kHz 立体声，系统音频和麦克风混为一轨。

| 画质 | 长边上限 | CRF |
| --- | ---: | ---: |
| 小体积 | 1280 px | 24 |
| 高清（默认） | 1920 px | 20 |
| 超清 | 3840 px | 17 |

输出保持宽高比并对齐到偶数像素。可选帧率上限为 30 或 60 fps。降低 CRF 通常会改善细节并增大文件。体积也取决于画面变化、分辨率和帧率。高分辨率的 60 fps 软件编码需要较多 CPU。

录制过程中直接在 `~/Downloads` 写入压缩的 MKV。停止后用 `-c copy -movflags +faststart` 转封装到临时 MP4，成功发布后删除 MKV。请为两份文件预留可用空间。转封装失败时会保留 MKV。对于可读的中断文件，可用下列命令手动恢复，替换示例路径即可。

```sh
ffmpeg -n -i "$HOME/Downloads/recording.mkv" -map 0 -c copy -movflags +faststart "$HOME/Downloads/recovered.mp4"
```

## 构建

目标系统为 macOS 15 或更高版本。项目使用 Xcode 27，保留了原有的签名团队配置。其他机器上请在 Signing & Capabilities 中选择自己的开发团队。

从源码直接运行时，需要带 libx264 和 AAC 编码器的 FFmpeg。可通过 `brew install ffmpeg` 安装。程序依次检查应用内的辅助可执行文件、`/opt/homebrew/bin/ffmpeg` 和 `/usr/local/bin/ffmpeg`。项目关闭了 App Sandbox，开启 Hardened Runtime。

如需单独构建发布版使用的通用 FFmpeg，请安装 NASM 和 pkg-config，再运行 [Scripts/build-encoder.sh](Scripts/build-encoder.sh)。输出位于 `build/encoder`。发布版把 FFmpeg 放在应用的 `Contents/MacOS` 目录，作为独立子进程运行。对应源码随每个 Release 提供，详见[第三方组件说明](THIRD_PARTY.md)。

可直接在 Xcode 中打开 `screcord.xcodeproj` 并运行，也可使用以下命令。

```sh
xcodebuild -project screcord.xcodeproj -scheme screcord -configuration Release -derivedDataPath build/DerivedData build
open build/DerivedData/Build/Products/Release/screcord.app
```

## 测试

```sh
xcodebuild test -project screcord.xcodeproj -scheme screcord -destination 'platform=macOS' -only-testing:screcordTests
```

测试使用合成画面、合成 PCM、临时目录和独立剪贴板，覆盖编码、混音、静止画面时长、文件冲突、选区操作、快捷键注册与文件复制。真实窗口采集、设备权限和跨显示器操作需在已授权的 Mac 上验证。
