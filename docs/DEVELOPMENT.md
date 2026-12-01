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
