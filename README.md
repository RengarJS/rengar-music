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

以下命令均在包含 `pubspec.yaml` 和 `pyproject.toml` 的应用根目录执行。CI 使用 Flutter 3.50.1，项目要求 Dart `^3.14.0`。

准备好 Flutter 开发环境、Python 3.9 或更高版本和 [uv](https://docs.astral.sh/uv/getting-started/installation/)，并准备好目标桌面环境、真机或模拟器，然后执行：

```bash
cp env/.env.example env/.env.dev
flutter pub get
uv run dev
```

`env/.env.dev` 配置本地后端地址，`env/.env.prod` 可覆盖发布版的生产地址。两者均被 Git 忽略。Windows 可使用 `copy env\.env.example env\.env.dev`。Android 模拟器访问宿主机通常使用 `http://10.0.2.2:8000`，真机需填写可访问的电脑局域网地址。详细说明见[环境变量](docs/DEVELOPMENT.md#环境变量)。

脚本会查找 Flutter 支持的已连接设备：只有一个设备时自动使用，多个设备时可在终端选择。也可以通过 `flutter devices` 查看设备 ID，再用 `uv run dev -d DEVICE_ID` 指定设备启动；非交互式环境中有多个设备时必须指定唯一设备 ID。以下示例按平台选择 iOS 设备，若匹配多台仍需选择：

```bash
uv run dev -d ios
```

使用生产配置调试时运行 `uv run dev:prod -d DEVICE_ID`，仍支持热重载。
Windows 使用 `uv run dev-prod -d DEVICE_ID`。

在 macOS 上运行 `uv run dev -d ipad` 可自动启动 iPad 模拟器并运行应用。优先复用已启动的 iPad，其次选择最新的可用 iOS 版本，同版本优先选择 11 英寸 iPad Pro。

脚本监听 `lib/` 下的 Dart 文件并自动热重载。在运行脚本的终端输入 `r`、`R` 或 `q` 并回车，可分别执行热重载、热重启或退出。请避免为同一应用同时启动多个调试会话。详细说明见[本地开发与热重载](docs/DEVELOPMENT.md)。

## 测试

在项目根目录执行：

```bash
flutter analyze
uv run test
python3 -m unittest discover -s tool/tests
```

Flutter 单元和组件测试位于 `test/`，Python 脚本测试位于 `tool/tests/`。测试脚本将后续参数传给 `flutter test`，例如 `uv run test test/source_download_test.dart`。

设备集成测试位于 `integration_test/`，将 `DEVICE_ID` 替换为实际设备 ID 后单独运行：

```bash
flutter test integration_test/main.dart -d DEVICE_ID
```

推送和 PR 的常规 CI 不运行设备集成测试。

## 插件管理

外部协议由独立的 JS 适配器处理。先导入并启用适配器，再导入第三方脚本并选择对应适配器。两者在同一列表管理，一个适配器可供多个脚本使用。只安装你信任的文件，适配器可以读取所选脚本的全部内容。参见[适配器示例](examples/adapter.js)和[配套脚本](examples/tone-source.js)。

在「设置 → 插件管理」中点击「完整插件」「功能插件」或「数据插件」，可查看各平台的能力。卡片右下角的开关控制插件启用状态。点击右上角的「⋮」可更新或删除插件。只有提供音质选项的插件才显示「音质管理」。

数据插件可单独用于搜索、浏览或提供歌词。音源自身的能力优先，缺失的能力按数据插件的导入顺序补齐。音源至少需要一个平台能播放并通过单曲搜索或发现查找歌曲；缺少查找能力时，可由同平台的数据插件补充。搜索和发现只展示满足条件的平台，补齐数据后其他平台也可使用。没有可用平台的音源会保留在列表里，补齐依赖后可手动启用。手动打开音源开关后优先使用该音源，关闭后自动切换到其他已启用的音源。

macOS、Windows、Android 和 iOS（含 iPadOS）支持将可信的 `.js` 插件从文件管理器拖入已打开的应用窗口，松手后自动进入导入确认流程。移动端需要系统和文件管理器支持跨应用拖放。

也可在应用内选择「设置 → 插件管理 → 导入插件 → 从本地导入」。

[插件开发协议 v1](docs/PLUGIN_API.md) · [JavaScript 插件示例](examples/plugin.js)

## 构建

在 macOS 上安装 Flutter、完整的 Xcode 和 CocoaPods，并完成 Xcode 首次运行配置后，可执行：

```bash
uv run build
```

脚本会询问版本更新方式，**清空 `build/installPackages/` 中的所有内容**，再更新 `pubspec.yaml` 的版本并递增构建号。即使构建失败也保留版本改动。iOS ARM64 IPA 和 macOS Apple 芯片 DMG 均输出到该目录。IPA 未签名，DMG 未使用开发者证书签名或公证；安装和使用限制详见[构建说明](docs/DEVELOPMENT.md#构建-ipa-和-dmg)。

Windows x64 安装包需要在 Windows 上安装 Flutter、Visual Studio 的 C++ 桌面开发工具和 Inno Setup 6，然后运行 `python -m tool.build_windows`。脚本使用 `pubspec.yaml` 中的当前版本，安装包输出到 `build/installPackages/`。

构建 Android ARM64 签名 APK 需要 Flutter、Android SDK 和正式签名密钥。按[签名说明](docs/DEVELOPMENT.md#发布到-github)配置 `android/key.properties` 或签名环境变量后运行 `python3 -m tool.build_android`，产物输出到 `build/installPackages/`。

在 Mac [配置 Windows SSH 构建机](docs/DEVELOPMENT.md#mac-一键打包四端) 后，运行 `uv run publish --build-only` 即可打包当前版本的四端安装包，无需 GitHub。

## 发布到 GitHub

1. 如果 Android 由云端构建，在 GitHub Actions 中配置 [Android 签名所需的四个 Secrets](docs/DEVELOPMENT.md#发布到-github)。缺少任一项都会阻止发布。
2. 确认发布分支已配置上游，提交所有改动，运行 `git fetch --tags` 同步标签。工作区必须干净。
3. 运行 `uv run publish --all-local` 在 Mac 和局域网 Windows 构建四端，或运行 `uv run publish` 为每个平台选择 GitHub 云端（默认，回车）或本地（输入 `2`，Mac 上的 Windows 走 SSH）。选择版本并确认更新日志后，脚本递增构建号，创建发布提交和附注标签。包含本地构建时需登录 GitHub CLI，脚本会将本地包上传到 Release 草稿。
4. 核对待推送的标签后执行 `git push --follow-tags`。这也可能推送其他尚未同步的附注标签。

本地构建和草稿上传成功后再推送标签。标签推送触发[发布工作流](.github/workflows/release.yml)。校验、测试和四端构建全部成功后，GitHub Release 会提供 iOS ARM64 IPA、macOS Apple 芯片 DMG、Windows x64 安装包、Android ARM64 签名 APK 和 `SHA256SUMS.txt`。手动运行工作流只校验和构建，不发布 Release。
