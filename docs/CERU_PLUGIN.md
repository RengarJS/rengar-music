# 澜音插件适配

首版目标为用户自行导入的 Ceru 插件，不再以洛雪 `globalThis.lx` 为插件接口。项目根目录的 `cr3-music-source.js` 是用户私有测试文件，不打包、不提交到仓库。

## 当前状态

- 已支持不执行脚本地解析 JSON 清单，识别 `manifestVersion: 3` 和 `ceru-js@1`，提取插件名称、版本、作者、声明的平台和能力。
- 已将插件导入文件上限提升至 4 MiB，并按插件 ID 和版本处理重复导入；原有旧格式音源不会被自动删除，但标为不支持。
- 音源长按菜单支持手动在线检查更新：仅在用户触发时允许插件通过 `ctx.ui.pluginUpdate.request` 提供更新地址；下载后校验插件 ID 和声明版本，确认后替换。没有提供该更新能力的插件可通过本地导入替换。
- 清单可能包含私有 API 凭据，界面、本地偏好设置和测试输出不保存这些凭据。完整插件仅保存在应用本地文件中，导入前请确认来源可信。
- 搜索通过独立的无界面系统 WebView 调用插件注册的 `music.search@1` provider；首次搜索时提示插件联网及潜在凭据传输。旧的自定义搜索服务入口已移除。
- 已通过 `music.resolve@1` 使用歌曲原始资源引用解析播放地址，并传递请求头；支持播放、暂停、拖动进度、顺序切歌和失败重试。播放地址支持 HTTP 和 HTTPS。
- 播放页通过歌曲所属插件的 `music.lyrics@1` 获取结构化歌词，显示歌词和翻译，随播放进度滚动并支持点击跳转；音源提供有效逐字时间时按时间高亮，否则按整行高亮。本次运行中已获取的歌词会缓存在内存。
- 推荐页通过插件的 `playlists.categories/list/get` 展示平台分类和横向歌单，并通过 `charts.list/getTracks` 获取榜单歌曲；支持打开歌单及播放，首次联网会征求用户同意。榜单按插件返回的列表选择，并支持分页加载歌曲。内容和实际可用性取决于插件及平台接口。
- 已使用受控插件和真实插件样本的模拟网络响应验证搜索和解析流程。真实联网播放、后台控制及 iOS 真机兼容性尚待验证，不能依据清单承诺各平台均可用。
- 插件可注册 `ctx.services.register`，但宿主不提供插件间服务调用。
- 播放支持通过 `ctx.streams.registerTransform` 注册的等长、可随机定位（`seekable: true`）处理器。插件需返回 `stream.transform`、`contentLength` 和 `contentType`。宿主按分段传入 `offset` 和 `info`，只将处理后的数据交给播放器。下载和普通直链解析仍拒绝 `stream`。
- 宿主只提供搜索、播放和歌单浏览所需的部分接口；插件网络请求支持 HTTP 和 HTTPS，包括本机和内网地址，并限制方法、响应大小、超时和重定向次数。HTTP 内容未经加密，实际可用性仍取决于插件和平台接口。宿主尚未实现完整的 Ceru 协议。
- 应用启动时后台预热一个空白 WebView，供首次音源调用使用；每次调用使用独立 WebView 并在结束后销毁，后续调用按需创建；iOS、macOS 和 Windows 使用无痕模式，Android 禁用缓存和 DOM 存储，避免无痕设置清除应用内其他 WebView 的 Cookie；浏览器页面策略限制直接网络访问，插件的 Ceru 网络请求继续通过受控 Dart 桥接。WebView 及该策略不构成完整安全沙箱，超时和销毁也不能保证各平台均能可靠终止卡死脚本，仍应只导入可信插件。
- 支持情况取决于系统 WebView：macOS 已通过搜索、WebAssembly 模块执行和网络桥接集成测试；iOS、Android 和 Windows 的实际设备、后台行为和 WebAssembly 兼容性仍需验证。Windows 需要可用的 WebView2 运行时。WebView 能执行 JavaScript 的 `WebAssembly` 接口并不代表宿主已实现 Ceru 的 `ctx.wasm.instantiate` 资源接口。

## 待实现

1. 在各目标平台验证 WebView 对直接网络访问的限制、脚本执行隔离、可靠终止和资源限制，以及后台、异常和死循环时的行为。
2. 按各平台逐一验证网络、加密、编码和搜索错误处理；完善请求取消、并发限制和网络权限。
3. 验证不同平台的音质、歌词、请求头、失败恢复及真实音频播放，之后接入建议等其他能力。不得以清单声明代替真实可用性验证。
4. 在模拟器和真机验证；正式发布前确认动态执行代码、内容授权及目标分发方式的要求。

`assets/ceru/polyfills.js` 由 `tool/ceru_host/polyfills.js` 使用该目录锁定的 npm 依赖和 browserify 生成，变更依赖或源文件后需重新生成。

参考：[澜音运行时和模块](https://ceru.docs.shiqianjiang.cn/guide/plugins/v2/runtime.html)、[插件兼容性](https://ceru.docs.shiqianjiang.cn/guide/plugins/v2/compatibility.html)。
