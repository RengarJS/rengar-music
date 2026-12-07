# Rengar Music

Rengar Music 是一款面向手机、平板和电脑的音乐管理与播放工具。你可以导入 Ceru 音源插件，通过插件搜索和播放音乐、浏览推荐歌单与榜单，并在一个播放器中管理播放队列、歌词和聆听记录。应用提供本地歌单、下载管理、音质偏好和主题设置，适合按自己的音源与聆听习惯整理音乐。

音乐内容与可用功能由导入的音源插件及其对应平台接口提供；Rengar Music 本身不附带音乐音源。插件兼容性和服务可用性可能因平台而异。

## 功能

- 音乐搜索、播放队列、歌词和播放进度控制。
- 浏览插件提供的推荐歌单和榜单，管理本地歌单、最近播放和下载。
- 导入和管理 Ceru 音源插件，按平台设置默认音质。
- 支持深色和浅色主题；手机使用底部导航，平板和电脑使用侧栏导航。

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
```

测试脚本会定位 QuickJS 原生库，并将后续参数传给 `flutter test`，例如 `uv run test test/playback_test.dart`。macOS 使用依赖包自带的动态库；其他平台需要先构建 QuickJS 原生库，或通过 `LIBQUICKJSC_TEST_PATH` 指定库文件。

## 构建

在 macOS 上安装 Flutter、完整的 Xcode 和 CocoaPods，并完成 Xcode 首次运行配置后，可执行：

```bash
uv run build
```

脚本会询问版本更新方式、更新 `pubspec.yaml` 中的版本或构建号，并尝试构建 iOS IPA 和 macOS DMG，产物输出到 `build/installPackages/`。IPA 未签名，DMG 未使用开发者证书签名或公证；安装和使用限制详见[构建说明](docs/DEVELOPMENT.md#构建-ipa-和-dmg)。

Windows x64 安装包需要在 Windows 上安装 Flutter、Visual Studio 的 C++ 桌面开发工具和 Inno Setup 6，然后运行 `python -m tool.build_windows`。脚本使用 `pubspec.yaml` 中的当前版本，安装包输出到 `build/installPackages/`。

## 发布到 GitHub

先提交工作区里的改动并同步远程标签，然后运行 `uv run publish`。选择版本并确认更新日志后，脚本会创建发布提交和版本标签。执行 `git push --follow-tags` 推送提交和标签，GitHub Actions 会自动构建 iOS、macOS 和 Windows x64 安装包并发布 Release。发布流程、签名要求及更新日志的生成方式见[发布说明](docs/DEVELOPMENT.md#发布到-github)。

## 音源插件

应用支持导入用户自行提供的 Ceru 插件，目前只实现了部分宿主接口。请确认插件来源可信：插件可能发起网络请求，当前隔离机制不构成完整的安全沙箱。兼容性、已知限制和开发状态见[澜音插件适配](docs/CERU_PLUGIN.md)。
