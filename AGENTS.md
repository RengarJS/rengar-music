# 项目启动

启动模拟器或连接设备后，在项目根目录运行：

```bash
python3 tool/dev.py
```

多个设备可用时，先用 `flutter devices` 查看设备，再指定设备 ID：

```bash
python3 tool/dev.py -d <设备 ID>
```

该脚本监听 `lib/` 下的 Dart 文件并在修改后自动热重载。在运行脚本的终端中输入 `r`、`R` 或 `q` 并回车，分别执行热重载、热重启或退出。避免同时为同一应用启动多个调试会话。更多说明见 [本地开发与热重载](docs/DEVELOPMENT.md)。
