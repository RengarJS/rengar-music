# Rengar Music

[![GitHub stars](https://img.shields.io/github/stars/RengarJS/rengar-music?style=flat)](https://github.com/RengarJS/rengar-music/stargazers)
[![License](https://img.shields.io/github/license/RengarJS/rengar-music?style=flat)](LICENSE)

Rengar Music 将音乐发现、播放与个人管理融为一体，提供从歌曲搜索、歌单探索到歌词聆听和收藏整理的流畅体验。应用面向 iOS、Android、macOS 与 Windows，让个人音乐空间自在延展于移动与桌面场景。

曲库、榜单与歌词等内容由实际接入的平台提供，具体内容与可用功能可能因平台而异。

## 功能亮点

- **探索音乐**：搜索歌曲，浏览推荐歌单与音乐榜单，持续发现新的聆听灵感。
- **沉浸聆听**：使用播放队列、歌词与翻译、进度控制和播放音质设置，打造顺畅的聆听体验。
- **管理收藏**：整理本地歌单、最近播放与听歌排行，并管理下载内容和音频缓存。
- **个性设置**：自定义主题与播放偏好，并备份或恢复个人数据。

## 支持平台与技术

- **平台**：iOS、Android、macOS、Windows。
- **技术**：基于 Flutter 构建，应用主体使用 Dart 开发。

## 加入 QQ 群

欢迎扫码加入 QQ 群，交流使用体验与项目相关问题。

<img width="240" alt="Rengar Music QQ 群二维码" src="https://github.com/user-attachments/assets/f1b5ebb5-99d9-4eeb-b607-19d796e6ac8c">

## 本地运行

准备好 Flutter 开发环境、Python 3.9 或更高版本和 [uv](https://docs.astral.sh/uv/getting-started/installation/)，并连接真机或启动模拟器，然后在项目根目录执行：

```bash
flutter pub get
uv run dev
```

脚本会查找 Flutter 支持的已连接设备：只有一个设备时自动使用，多个设备时可在终端选择。也可以通过 `flutter devices` 查看设备 ID，再指定设备启动；非交互式环境中有多个设备时必须指定：

```bash
uv run dev -d <设备 ID>
```

脚本监听 `lib/` 下的 Dart 文件并自动热重载。在运行脚本的终端输入 `r`、`R` 或 `q` 并回车，可分别执行热重载、热重启或退出。请避免为同一应用同时启动多个调试会话。详细说明见[本地开发与热重载](docs/DEVELOPMENT.md)。

## 测试

在项目根目录执行：

```bash
flutter analyze
uv run test
python3 -m unittest discover -s tool/tests
```

Flutter 单元和组件测试位于 `test/`，Python 脚本测试位于 `tool/tests/`。测试脚本会定位 QuickJS 原生库，并将后续参数传给 `flutter test`，例如 `uv run test test/source_download_test.dart`。macOS 使用依赖包自带的动态库；其他平台需要先构建 QuickJS 原生库，或通过 `LIBQUICKJSC_TEST_PATH` 指定库文件。

设备集成测试位于 `integration_test/`，连接设备或启动模拟器后单独运行：

```bash
flutter test integration_test/ceru_runtime_test.dart -d <设备 ID>
```

推送和 PR 的常规 CI 不运行设备集成测试。

## 构建

在 macOS 上安装 Flutter、完整的 Xcode 和 CocoaPods，并完成 Xcode 首次运行配置后，可执行：

```bash
uv run build
```

脚本会询问版本更新方式、更新 `pubspec.yaml` 中的版本或构建号，并尝试构建 iOS IPA 和 macOS DMG，产物输出到 `build/installPackages/`。IPA 未签名，DMG 未使用开发者证书签名或公证；安装和使用限制详见[构建说明](docs/DEVELOPMENT.md#构建-ipa-和-dmg)。

Windows x64 安装包需要在 Windows 上安装 Flutter、Visual Studio 的 C++ 桌面开发工具和 Inno Setup 6，然后运行 `python -m tool.build_windows`。脚本使用 `pubspec.yaml` 中的当前版本，安装包输出到 `build/installPackages/`。

## 发布到 GitHub

先提交工作区里的改动并同步远程标签，然后运行 `uv run publish`。选择版本并确认更新日志后，脚本会创建发布提交和版本标签。执行 `git push --follow-tags` 推送提交和标签，GitHub Actions 会自动构建 iOS、macOS 和 Windows x64 安装包并发布 Release。发布流程、签名要求及更新日志的生成方式见[发布说明](docs/DEVELOPMENT.md#发布到-github)。
