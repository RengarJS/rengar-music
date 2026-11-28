# 澜音插件适配

首版目标为用户自行导入的 Ceru 插件，不再以洛雪 `globalThis.lx` 为插件接口。项目根目录的 `cr3-music-source.js` 是用户私有测试文件，不打包、不提交到仓库。

## 当前状态

- 已支持不执行脚本地解析 JSON 清单，识别 `manifestVersion: 3` 和 `ceru-js@1`，提取插件名称、版本、作者、声明的平台和能力。
- 已将插件导入文件上限提升至 4 MiB，并检测重复插件 ID；原有旧格式音源不会被自动删除，但标为不支持。
- 清单可能包含私有 API 凭据，界面、本地偏好设置和测试输出不保存这些凭据。完整插件仅保存在应用本地文件中，导入前请确认来源可信。
- 搜索通过隔离的 Dart isolate 启动 JavaScriptCore，调用插件注册的 `music.search@1` provider；首次搜索时提示插件联网及潜在凭据传输。旧的自定义搜索服务入口已移除。
- 已使用受控插件和真实插件的模拟网络响应验证搜索流程。真实联网结果及 iOS 真机兼容性尚待验证，不能依据清单承诺各平台均可用。
- 宿主只提供首版搜索所需的部分接口，限制 HTTPS、请求方法、响应大小、超时和重定向，未实现完整的 Ceru 宿主协议；部分仅支持 HTTP 的平台接口会失败。
- 插件执行依赖用户信任：Dart isolate 和超时不能保证能终止卡死于原生 JavaScript 引擎的脚本，也不构成完整安全沙箱。

## 待实现

1. 增强脚本执行隔离、可靠终止和资源限制，验证后台、异常和死循环时的行为。
2. 按各平台逐一验证网络、加密、编码和搜索错误处理；完善请求取消、并发限制和网络权限。
3. 对接 `music.resolve@1`，保留 provider ID、资源引用与平台原始字段，让搜索结果通过插件解析地址后进入播放器。
4. 验证音质、失败与播放，之后接入歌词、建议等其他能力。不得以清单声明代替真实可用性验证。
5. 在模拟器和真机验证；正式发布前确认动态执行代码、内容授权及目标分发方式的要求。

`assets/ceru/polyfills.js` 由 `tool/ceru_host/polyfills.js` 使用该目录锁定的 npm 依赖和 browserify 生成，变更依赖或源文件后需重新生成。

参考：[澜音运行时和模块](https://ceru.docs.shiqianjiang.cn/guide/plugins/v2/runtime.html)、[插件兼容性](https://ceru.docs.shiqianjiang.cn/guide/plugins/v2/compatibility.html)。
