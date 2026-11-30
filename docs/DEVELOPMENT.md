# 本地开发与热重载

安装 [uv](https://docs.astral.sh/uv/getting-started/installation/) 并启动 iOS 模拟器后，在项目根目录运行：

```bash
uv run dev
```

脚本会自动查找已启动的 iOS 模拟器；如果没有找到，会提示先启动模拟器。存在多个已启动的 iOS 模拟器时，脚本默认使用 Flutter 列出的第一个。也可以运行 `flutter devices`，然后手动指定模拟器或其他设备：

```bash
uv run dev -d <设备 ID>
```

脚本保持 Flutter 调试会话运行，并监听 `lib/` 下的 Dart 文件；保存文件或由外部工具修改文件后会自动热重载。终端输入 `r`、`R` 或 `q` 并回车，分别执行热重载、热重启或退出。

也可以在 VS Code 中选择模拟器并按 F5 启动「Rengar Music (Flutter)」，保存 Dart 文件时会自动热重载。不要同时使用脚本和 VS Code 启动同一个调试会话。

热重载保留大部分应用状态。原生 iOS/Android 代码、依赖、资源文件或部分初始化逻辑发生变化时，可能需要热重启或停止后重新运行；脚本只自动监听 Dart 源码。
