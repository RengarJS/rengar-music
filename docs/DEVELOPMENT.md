# 本地开发与热重载

安装 [uv](https://docs.astral.sh/uv/getting-started/installation/) 并连接真机或启动模拟器后，在项目根目录运行：

```bash
uv run dev
```

脚本会查找 Flutter 支持的已连接设备，包括真机和已启动的模拟器。只有一个设备时自动使用；有多个设备时，在终端输入编号选择。也可以运行 `flutter devices` 查看设备 ID，然后直接指定设备（非交互式环境下有多个设备时必须指定）：

```bash
uv run dev -d <设备 ID>
```

脚本保持 Flutter 调试会话运行，并监听 `lib/` 下的 Dart 文件；保存文件或由外部工具修改文件后会自动热重载。终端输入 `r`、`R` 或 `q` 并回车，分别执行热重载、热重启或退出。

也可以在 VS Code 中选择模拟器并按 F5 启动「Rengar Music (Flutter)」，保存 Dart 文件时会自动热重载。不要同时使用脚本和 VS Code 启动同一个调试会话。

热重载保留大部分应用状态。原生 iOS/Android 代码、依赖、资源文件或部分初始化逻辑发生变化时，可能需要热重启或停止后重新运行；脚本只自动监听 Dart 源码。

## 播放状态和本地存储

应用使用 Riverpod 共享 `MusicController`。在 `ConsumerWidget` 或 `ConsumerState` 中，使用 `ref.watch(musicControllerProvider)` 读取并监听播放状态；只执行操作时使用 `ref.read(musicControllerProvider)`。应用创建的控制器由 provider 负责释放，使用声明同意前不会初始化播放数据。

`MusicStorage` 负责通过 `SharedPreferences` 读写播放队列、歌单、最近播放、搜索历史及音源设置。它沿用原来的键和数据格式，按键顺序写入；`MusicController` 负责播放行为、状态和数据恢复。主题及使用声明继续使用各自的存储逻辑。

## 构建 IPA 和 DMG

在 macOS 上安装 Flutter、完整的 Xcode 和 CocoaPods，并完成 Xcode 的首次运行配置后，在项目根目录执行：

```bash
uv run build
```

每次执行都会询问版本更新方式：保持当前版本、递增补丁版本、次版本或主版本。版本采用 [语义化版本控制](https://semver.org/lang/zh-CN/)的 `主版本.次版本.补丁版本`：分别用于不兼容变更、向下兼容的新功能和向下兼容的问题修复。当前只支持稳定版版本号，不支持预发布版本。`pubspec.yaml` 中 `+` 后面的数字是独立的构建号，每次打包都会递增，即使保持版本不变也是如此。

脚本将选择的版本和构建号写入 `pubspec.yaml`，然后分别尝试构建两个平台，每次选择版本后都会清空 `build/installPackages/`，本次产物统一输出到该目录：

- `RengarMusic-<版本>-ios-arm-64.ipa`：未签名的 iOS ARM 64 位设备版应用。
- `RengarMusic-<版本>-macos-arm-64.dmg`：包含未使用开发者证书签名的 macOS 应用和 Applications 快捷方式，仅支持 Apple 芯片 Mac。

文件名不包含构建号；脚本会检查两种应用的主程序架构是否仅为 arm64。IPA 需要使用有效的 Apple 证书和描述文件重新签名后才能安装到设备。DMG 没有开发者签名或 Apple 公证，macOS 可能阻止打开；禁用签名也意味着应用的签名权限和沙盒设置不会生效，实际运行情况需在目标系统验证。

即使某个平台失败，脚本仍会尝试另一个平台，并以非零状态退出。开始构建后版本更新会保留；重新运行时可选择保持版本，构建号会再次递增。请将版本更改与发布代码一同提交。其他平台的打包暂未接入。
