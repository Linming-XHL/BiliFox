<p align="center">
  <img src="assets/images/logo/logo.png" width="160" height="160" alt="BiliFox 狐狸播放标志">
</p>

<h1 align="center">BiliFox</h1>
<p align="center">使用 Flutter 开发的跨平台哔哩哔哩第三方客户端</p>

<p align="center">
  <a href="#主要功能">主要功能</a> ·
  <a href="#下载与安装">下载安装</a> ·
  <a href="#从源码构建">源码构建</a> ·
  <a href="https://github.com/Linming-XHL/BiliFox/issues">问题反馈</a> ·
  <a href="README.en.md">English</a>
</p>

BiliFox 支持浏览推荐、番剧和直播，播放视频并查看弹幕、字幕和评论，也可以使用动态、收藏夹、稍后再看和离线缓存。项目提供 Android、iOS、Windows、macOS 和 Linux 的构建配置，部分功能取决于平台实现、设备能力和哔哩哔哩账号权限。

## 主要功能

| 类别 | 功能 |
| --- | --- |
| 发现与搜索 | 浏览推荐、热门、番剧和直播分区。在搜索中切换视频、番剧、直播间与用户，查看热搜和搜索历史，按排序或时长筛选视频。 |
| 视频播放 | 切换画质、音质和可用编码。支持倍速、记忆进度、分 P 与合集跳转、画面比例调整、片段信息和进度条缩略图。 |
| 播放控制 | 支持手势快进和快退、亮度与音量调节、长按加速、全屏方向设置。画中画和 DLNA 投屏视平台与设备而定。 |
| 弹幕与字幕 | 支持视频弹幕、直播弹幕、自定义弹幕大小和显示区域、弹幕过滤以及字幕样式调整。 |
| 互动与动态 | 查看和回复楼中楼评论，按热度或时间排序。支持点赞、投币、收藏、浏览和发布动态、查看专栏与用户图文。 |
| 个人内容 | 查看历史记录、关注、收藏和稍后再看，管理收藏夹与追番。支持多账号、站内私信以及视频离线缓存。 |
| 界面与设置 | 支持亮色、暗色和跟随系统主题，设置移动网络与 Wi‑Fi 下的播放偏好，以及使用 WebDAV 备份或恢复设置。 |

部分功能依赖服务端提供的码流、账号权限和接口签名配置。移动网络和 Wi‑Fi 可分别设置默认画质。

## 下载与安装

优先在 [BiliFox Releases](https://github.com/Linming-XHL/BiliFox/releases) 查看已发布的安装包。需要验证某次提交时，可以查看 [Build 工作流](https://github.com/Linming-XHL/BiliFox/actions/workflows/build.yml) 的成功运行记录，从对应运行的 **Artifacts** 下载构建产物。

| 平台 | 工作流配置的产物 | 安装方式 |
| --- | --- | --- |
| Android | 分架构的 `.apk`，包括 `arm64-v8a`、`armeabi-v7a` 和 `x86_64` | 选择与设备架构一致的 APK 后安装。 |
| iOS / iPadOS | `.ipa` | CI 产物需要使用适合设备的签名和安装方式，也可以用 Xcode 构建并安装到自己的设备。 |
| Windows x64 | 安装版 `.exe`、便携版 `.zip` | 运行安装程序，或者将便携版完整解压后启动。 |
| macOS | `.dmg` | 打开 DMG，将 BiliFox 移到“应用程序”，并按系统提示处理签名要求。 |
| Linux x64 | `.deb`、`.rpm`、`.AppImage`、`.tar.gz` | 按发行版选择软件包。也可以给 AppImage 添加执行权限，或解压归档后在原目录启动 `bilifox`。 |

表格列出仓库中的打包目标。实际可下载的文件以对应 Release 或工作流运行为准。

## 从源码构建

### 准备开发环境

- 安装 Git、PowerShell 7 和 [.fvmrc](.fvmrc) 指定版本的 Flutter。当前项目使用 Flutter `3.47.9`。
- 运行 `flutter doctor -v` 检查目标平台的工具链。Android 需要 Android SDK 和 JDK 17，iOS 与 macOS 需要 macOS 和 Xcode，Windows 需要 Visual Studio 的 C++ 桌面开发工具，Linux 需要 C++ 构建工具、GTK、ALSA、WebKitGTK 和 libmpv 开发依赖。各平台的具体配置见 [.github/workflows](.github/workflows)。
- 构建依赖 [patch.ps1](lib/scripts/patch.ps1) 对 Flutter SDK 和部分依赖应用补丁。脚本会改动 SDK 和默认 Pub 缓存中的文件，部分平台还会重置 SDK 工作树。使用专用的干净 SDK 和构建环境，并将该 SDK 的 `bin` 放在 `PATH` 前面。

### 构建示例

以下以 Linux 为例，在 PowerShell 7 中执行。将 `FLUTTER_ROOT` 设为实际 SDK 目录。

```powershell
git clone https://github.com/Linming-XHL/BiliFox.git
Set-Location BiliFox

$env:FLUTTER_ROOT = '/path/to/flutter'
$env:GITHUB_WORKSPACE = (Get-Location).Path
flutter doctor -v

& ./lib/scripts/patch.ps1 linux
flutter build linux --release --no-pub
```

构建其他平台时，在匹配的开发环境中选用对应参数与命令。补丁脚本会执行 `flutter pub get`。

| 构建目标 | 补丁脚本参数 | Flutter 命令 |
| --- | --- | --- |
| Android | `android` | `flutter build apk --release --split-per-abi --no-pub` |
| iOS | `ios` | `flutter build ios --release --no-codesign --no-pub` |
| Windows | `windows` | `flutter build windows --release --no-pub` |
| macOS | `macos` | `flutter build macos --release --no-pub` |
| Linux | `linux` | `flutter build linux --release --no-pub` |

要复现 CI 的版本元数据、安装器和归档格式，请按对应工作流执行。准备好补丁和依赖后，可运行 `flutter test --no-pub`。

### 接口签名与功能限制

BiliFox 沿用上游的接口签名配置和登录流程。扫码、密码、短信及 Cookie 登录的可用性取决于账号状态和哔哩哔哩接口。

## 播放性能与排查

支持在播放器中检查实际启用的硬件解码方式。报告卡顿时，请附上设备型号、系统版本、视频 BV 号、画质及编码。

## 反馈与贡献

- 在 [Issues](https://github.com/Linming-XHL/BiliFox/issues) 查找已有报告，补充可复现的现象或提交新问题。
- 提交 Pull Request 时，说明改动涉及的平台、验证过的场景和仍待验证的行为。播放器改动可以附上相同片段和画质的前后测试结果。

## 许可证与致谢

BiliFox 是独立维护的第三方客户端，与哔哩哔哩官方无隶属关系。项目采用 [GNU GPL v3](LICENSE)，保留源码中的版权和许可证声明。

感谢 Flutter、[media-kit](https://github.com/media-kit/media-kit)、[Dio](https://pub.dev/packages/dio) 和相关项目的维护者。

BiliFox 基于 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 开发。感谢上游维护者、贡献者，以及项目沿革中的 [PiliPalaX](https://github.com/orz12/PiliPalaX) 和 [PiliPala](https://github.com/guozhigq/pilipala)。BiliFox 自 2026 年 11 月 28 日起使用独立的项目标识、图标和发布配置，并移除了会向外部应用传递登录 Cookie 的评论检查集成。
