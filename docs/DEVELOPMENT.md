# 本地开发与热重载

## 环境变量

在应用根目录将 `env/.env.example` 复制为 `env/.env.dev`，按需修改 `API_BASE_URL`。开发脚本和 VS Code 调试使用该文件。开发脚本在文件不存在时使用示例。Android 模拟器访问宿主机通常使用 `http://10.0.2.2:8000`，真机使用电脑可访问的局域网地址。

本地发布脚本读取可选的 `env/.env.prod`。GitHub 云端发布从仓库 Actions Variables 读取 `APP_ENV` 和 `API_BASE_URL`，并在构建时传给 Flutter。未设置的值使用生产文件或代码中的默认值。SSH Windows 构建只传送已提交的源码，使用内置生产默认值。

通过 `AppEnvironment.name` 和 `AppEnvironment.apiBaseUrl` 读取配置。它们由 Flutter 在编译时写入，修改后需重新启动或构建。不要在环境文件中放入密码或密钥。直接运行 Flutter 命令时可使用 `--dart-define-from-file=env/.env.dev` 或 `--dart-define-from-file=env/.env.prod`。

## Git 提交检查

在应用仓库根目录执行一次以下命令，启用提交前的 Dart 分析。分析未通过时 Git 会停止提交。首次使用请先运行 `flutter pub get`。

```bash
git config core.hooksPath .github/hooks
```

钩子只分析暂存的新增、修改或重命名的 Dart 文件。文件存在未暂存改动时会停止提交，避免分析到错误的版本。GitHub Actions 仍会分析整个项目。

## 启动应用

安装 [uv](https://docs.astral.sh/uv/getting-started/installation/) 并连接真机或启动模拟器后，在项目根目录运行：

```bash
uv run dev
```

脚本会查找 Flutter 支持的已连接设备，包括真机和已启动的模拟器。不加 `-d` 时，只有一个设备会自动使用；有多个设备时，在终端输入编号手动选择。也可以通过 `-d` 指定 `windows`、`macos`、`iphone`、`ipad` 或 `android`，自动查找并启动对应设备（非交互式环境下有多个设备时请指定目标设备）：

```bash
uv run dev -d <windows|macos|iphone|ipad|android>
```

- `windows` / `macos`：自动查找对应的桌面设备。
- `iphone` / `ipad`：优先使用已连接的对应真机；未连接真机时在 macOS 上自动复用已启动或启动最新 iOS 版本的对应模拟器（iPad 同版本优先 11 英寸 iPad Pro）。
- `android`：优先使用已连接的 Android 真机或已启动的模拟器；均未运行时自动启动可用 Android 模拟器并等待就绪。

使用生产配置调试时运行 `uv run dev:prod -d <windows|macos|iphone|ipad|android>`，会加载 `env/.env.prod`，并保留热重载。
Windows 的可执行文件名不能包含冒号，请使用 `uv run dev-prod -d <windows|macos|iphone|ipad|android>`。

脚本保持 Flutter 调试会话运行，并监听 `lib/` 下的 Dart 文件；保存文件或由外部工具修改文件后会自动热重载。终端输入 `r`、`R` 或 `q` 并回车，分别执行热重载、热重启或退出。按 Ctrl+C 或输入 `q` 会请求关闭调试应用；手动关闭应用后，脚本也会退出。

也可以在 VS Code 中选择模拟器并按 F5 启动「Rengar Music (Flutter)」，保存 Dart 文件时会自动热重载。不要同时使用脚本和 VS Code 启动同一个调试会话。

热重载保留大部分应用状态。原生 iOS/Android 代码、依赖、资源文件或部分初始化逻辑发生变化时，可能需要热重启或停止后重新运行；脚本只自动监听 Dart 源码。

## 设备信息

应用启动时读取设备信息，整个应用可通过 `ref.watch(deviceInfoProvider)` 或 `ref.read(deviceInfoProvider)` 同步访问 `AppDeviceInfo`。`isMobile`、`isPad`、`isPc` 分别代表手机、平板和电脑；`operatingSystem`、`operatingSystemVersion` 和 `model` 提供系统及型号信息（桌面端型号可能为空）。设备分类在应用启动时读取一次，不会在窗口变化时自动更新。

iOS 使用系统设备类型，桌面系统识别为电脑。Android 优先根据系统设备特征识别电脑；其他设备使用 Android 报告的最小屏幕宽度，达到 600 dp 视为平板，否则视为手机。无法获取宽度时默认视为手机。最小宽度由 Android 配置提供，可能受分屏或设备显示配置影响。其他无法识别的设备类型三个标志均为 `false`，可通过 `type` 判断 `DeviceType.unknown`。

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
- `RengarMusic-<版本>-macos-arm-64.dmg`：包含未使用开发者证书签名的 macOS 应用、Applications 快捷方式，以及带拖拽箭头的 Finder 安装窗口，仅支持 Apple 芯片 Mac。

文件名不包含构建号；脚本会检查两种应用的主程序架构是否仅为 arm64。IPA 需要使用有效的 Apple 证书和描述文件重新签名后才能安装到设备。macOS 发布版采用 ad hoc 签名并保留主应用沙盒，未使用 Developer ID 或 Apple 公证，系统可能阻止打开。

### macOS 应用内更新

本地与 Actions 都通过 `tool/build.py` 将独立的非沙盒安装助手嵌入 DMG 内的应用。单独运行 `flutter build macos` 不包含助手。首次从旧版升级需手动安装带助手的版本，建议放在可写的应用程序目录。后续发布时递增 X.Y.Z，沿用现有标签和文件名即可，仅递增构建号不会触发更新。

启动或在关于页检查更新时，客户端直连 GitHub 的 latest Release API，安装包优先走现有代理。助手会再次向 GitHub 核对正式版本和资产 SHA-256，检查应用标识、版本、架构及签名。用户确认后才退出应用，原子交换新旧版本并重启。启动请求失败时尝试换回旧版。请保护仓库发布权限，校验值依赖 GitHub，ad hoc 签名不能证明开发者身份。

即使某个平台失败，脚本仍会尝试另一个平台，并以非零状态退出。开始构建后版本更新会保留；重新运行时可选择保持版本，构建号会再次递增。请将版本更改与发布代码一同提交。

## 构建 Windows 安装包

在 x64 Windows 上安装 Flutter、Visual Studio 的 C++ 桌面开发工具和 Inno Setup 6，在项目根目录运行 `flutter pub get`，然后运行：

```bash
python -m tool.build_windows
```

脚本使用 `pubspec.yaml` 的当前版本构建并检查 x64 主程序，然后生成 `build/installPackages/RengarMusic-<版本>-windows-x64-setup.exe`。安装包未签名，Windows 可能显示安全提示。

### Mac 一键打包四端

在 Mac 上配置好 Apple 和 Android 构建环境。Windows x64 机器除上述工具外还需要 Python 3、NuGet CLI、tar、PowerShell 和 OpenSSH Server，SSH 默认 shell 使用 cmd.exe。确认 SSH 会话能运行 Flutter、Python 和 NuGet。先核对 Windows 主机指纹并配置密钥登录，建议使用专用的普通构建账号。每个 Mac 仓库只需设置一次 SSH 目标，可使用 SSH 别名或 `用户名@主机`。

```bash
git config --local rengar.windowsHost builder@windows-host
uv run publish --build-only
```

`--build-only` 要求 Windows 构建输入与当前提交一致，其他三端使用 Mac 工作区，依次生成 IPA、DMG、APK 和 EXE，写入 `build/installPackages/`，会替换同名产物。无需 gh，不改版本、不提交、不打标签、不上传。Windows 离线或主机指纹未受信时会在编译前停止。

脚本只将 HEAD 中的 Windows 构建输入传到独立目录，包括共享的 `native/` 源码。不会传送整个工作区、Git 历史或 Android 签名文件。Windows 使用锁文件安装依赖，运行 `python -m tool.build_windows`，Mac 通过 SCP 取回安装包，核对两端 SHA-256 后替换文件。脚本最后清理远端临时目录。连接中断时请根据输出的目录名检查残留文件。

### Windows 应用内更新

本地和 Actions 共用 Inno Setup 脚本。应用内更新只接受当前正式版本对应的 x64 安装包，下载后和启动前均核对 GitHub 返回的 SHA-256。选择“安装并重启”后，安装器等待所有实例退出（最多 15 秒），静默覆盖当前目录并重新打开应用。不会重启 Windows。若更新失败，可从“打开文件位置”手动运行安装包。双击安装包仍显示正常向导。

## Android 应用内更新

本地和云端发布须使用相同签名，递增版本号和构建号。客户端只匹配正式版 ARM64 APK，检查包名、版本、签名，并在写入系统安装会话时再次核对 GitHub SHA-256。首次授权安装来源后会继续安装。Android 12 起请求免二次确认的自更新，系统仍可能要求确认。安装成功后尝试打开应用，系统限制后台启动时请从桌面打开。

## 发布到 GitHub

发布工作流由版本标签触发，需要在仓库中启用 GitHub Actions 并允许发布任务写入仓库内容。GitHub Actions 使用固定的 Flutter 3.50.1，先执行分析和 Python 测试，再构建选择云端的平台。四端安装包全部通过检查后才公开发布 Release。日常分支推送和 PR 也会运行独立的检查。发布产物包括：

- iOS ARM64 IPA：未签名，安装前需要有效证书和描述文件重新签名。
- macOS Apple 芯片 DMG：未使用开发者证书签名或公证，系统可能阻止打开。
- Windows x64 安装包：未签名，仅支持 x64 Windows。
- Android ARM64 APK：使用正式密钥签名，适用于 64 位 ARM 设备。
- `SHA256SUMS.txt`：各安装包的 SHA-256 校验值。

也可以在 Actions 页面手动运行 `Build and publish release`：手动运行只验证和构建当前选定分支的产物，供检查和下载，不创建标签或 Release。

发布前在 GitHub 仓库的 Settings → Secrets and variables → Actions 中配置以下 repository secrets：

- `ANDROID_KEYSTORE_BASE64`：正式签名密钥库文件的 Base64 内容。可用 `base64 < 密钥库文件 | tr -d '\n'` 生成；不要把密钥或输出提交到仓库。
- `ANDROID_STORE_PASSWORD`：密钥库密码。
- `ANDROID_KEY_ALIAS`：签名密钥别名。
- `ANDROID_KEY_PASSWORD`：签名密钥密码。

工作流将密钥库临时写入 runner 并在构建结束后删除；缺少签名配置时 Android 构建失败，Release 不会发布。更新已有安装时必须使用与已安装版本相同的签名密钥。

本地构建 Android release 时，可在 `android/key.properties` 中设置 `storeFile`（相对 android 目录或绝对路径）、`storePassword`、`keyAlias` 和 `keyPassword`。请勿提交密钥库和密码文件。设置任一 `RENGAR_ANDROID_*` 环境变量后，构建会忽略本地文件，需完整提供同一密钥的四项配置：`RENGAR_ANDROID_KEYSTORE`（密钥库绝对路径）、`RENGAR_ANDROID_STORE_PASSWORD`、`RENGAR_ANDROID_KEY_ALIAS`、`RENGAR_ANDROID_KEY_PASSWORD`。运行 `python3 -m tool.build_android`，产物为 `build/installPackages/RengarMusic-<版本>-android-arm64.apk`。脚本检查 APK 的原生库是否均为 ARM64。没有配置签名时 release 构建会停止，不会使用调试密钥代替。

1. 先检查并提交所有希望包含在本次发布中的代码，使工作区干净。脚本不会自动提交其他改动，包含未跟踪文件时也会停止。同步远程分支和标签，避免基于旧版本或旧日志发布：

   ```bash
   git pull --ff-only
   git fetch --tags
   ```

2. 在准备发布的分支运行：

   ```bash
   uv run publish
   ```

   使用 `uv run publish --all-local` 可跳过四次平台选择，在 Mac 构建 Apple 和 Android，Windows 通过上述 SSH 主机构建。仍需选择版本并确认日志。

   使用默认命令时，选择递增补丁版本、次版本或主版本。依次为 iOS、macOS、Android、Windows 选择构建位置。按回车或输入 `1` 选择 GitHub 云端，输入 `2` 选择本地（在 Mac 上为 Windows 选 `2` 使用局域网 SSH，在 Windows 上仍使用本机）。例如，在 Mac 上依次输入 `2`、`2`、回车、回车，即可本地打包 Apple 两端，云端打包 Android 和 Windows。

   全云端无需本机安装 GitHub CLI。选择本地时，先安装 GitHub CLI（macOS 可用 `brew install gh`），运行 `gh auth login`，确保有仓库写权限。本地 Apple 构建需要 macOS 和 Xcode，Windows 需要 x64 Windows、Visual Studio C++ 和 Inno Setup 6，Android 需要 SDK 和上面的签名配置。

   脚本展示更新日志初稿，输入 `e` 使用 `VISUAL`、`EDITOR` 或 Git 配置的编辑器修改，输入 `y` 确认，输入 `n` 取消。确认后脚本按选择更新版本并递增构建号，写入 `.github/release-notes/v<版本>.md`，仅提交该日志和 `pubspec.yaml`，然后使用当前版本构建选中的本地平台，在附注标签 `v<版本>` 中记录本地安装包的 SHA-256，并将这些包上传到 GitHub Release 草稿。全云端只创建本地提交和标签。已有本地标签或日志时会停止，避免覆盖。

   如果本地构建失败，保留发布提交，修复环境并确保工作区干净后按提示重试，例如四端重试使用 `uv run publish --resume ios macos android windows`。如果已打标签但草稿上传失败，先检查 GitHub 草稿。已有草稿时用 `gh release upload v<版本> <本地安装包路径> --clobber` 补传原文件；没有草稿时先在 GitHub 创建同名标签的草稿并填入对应更新日志。不要手动公开草稿或重新生成已记录校验值的文件。

3. 全云端准备完成或所有本地包上传成功后，推送提交和标签：

   ```bash
   git push --follow-tags
   ```

   普通 `git push` 默认可能不推送标签；`--follow-tags` 会推送此次推送范围内所有远程尚未拥有的附注标签，不仅限于本版本。请先确认标签是否符合预期。对于需要通过 PR 合并到默认分支的仓库，应先合并代码，再在默认分支创建发布提交和标签，避免标签指向合并前的提交。

4. 在仓库的 Actions 页面查看执行状态。工作流检查标签、发布提交、版本和日志一致，只构建选择云端的平台，下载草稿中的本地包并校验 SHA-256。四个安装包均存在且非空后，生成校验文件并上传，最后核对草稿附件名称、上传状态和大小。任一环节失败都不会公开发布。失败时可以在 Actions 中重新运行失败的工作流；若 Release 草稿已创建，重试会继续上传并发布。已有正式 Release、标签被更改或被删除时会停止，需先人工检查。

更新日志以本地可达的最近一个 `v` 开头的版本标签为起点，逐条列出其后 Git 提交的标题，并跳过之前的发布提交。`feat:` 和 `fix:` 提交会分别归入新功能和问题修复，其他标题归入其他变更。首次发布没有标签时会列出整个历史；日志内容取决于提交信息，建议在确认前整理为面向用户的说明。工作流使用提交到仓库的日志，不依赖 GitHub 的 PR 自动生成日志。远程标签需要同步到本地后，下一次才会以上次发布为起点。

脚本不执行 Git 推送；首次启用此功能需要先把脚本和工作流作为普通代码提交并推送。标签一旦推送就会触发发布，不要通过 `git commit --amend` 或移动标签来修改该版本；如果提交后、推送前必须修改，先删除本地标签、修改提交，再重新创建附注标签并确保版本和日志一致。发布失败时检查 Actions 日志并重试，必要时准备新版本。仓库保护规则如果禁止直接推送或创建标签，需要按仓库规则配置发布权限。

## 插件运行与测试

音源执行使用 QuickJS-NG，源代码固定在 `native/quickjs`，由 `hook/build.dart` 编译并启用 WebAssembly。Windows 需要支持 C11 原子操作的 MSVC。

用 `flutter test test/plugin_worker_test.dart` 验证原生引擎。用 `flutter test integration_test/plugin_worker_test.dart -d <设备 ID>` 检查真机。可选的 `flutter test test/ceru_offline_test.dart --dart-define=CERU_SOURCE=<原始音源路径>` 在本地用模拟响应测试两套适配器，不访问音源服务。

## iOS CarPlay

模拟器构建默认带有 CarPlay Audio 权限。用 `uv run dev -d iphone` 启动，在 Simulator 中选择 **I/O → External Displays → CarPlay**。首次使用需在手机端完成使用声明。车机与手机共享播放队列、音源、歌单和下载，车机选曲后进入系统“正在播放”。

真机默认保留普通签名。为 `com.RengarJS.RengarMusic` [向 Apple 申请 CarPlay Audio 权限](https://developer.apple.com/carplay/)，获批后启用对应能力并更新开发和分发描述文件。在 Runner 的 Build Settings 中添加用户自定义设置 `RENGAR_CARPLAY_ENTITLEMENTS`，对需要车载功能的配置设为 `Runner/CarPlay.entitlements`。也可以只为本次归档传入设置：

```bash
xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/ios/archive/Runner.xcarchive \
  RENGAR_CARPLAY_ENTITLEMENTS=Runner/CarPlay.entitlements archive
codesign -d --entitlements - build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app
```

确认签名中 `com.apple.developer.carplay-audio` 为 true。停车时验证车机先启动、手机先启动、锁屏切歌、来电恢复、断开重连，以及在线歌单翻页和离线下载播放。
