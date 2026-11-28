# 澜音插件适配

首版目标为用户自行导入的 Ceru 插件，不再以洛雪 `globalThis.lx` 为插件接口。项目根目录的 `cr3-music-source.js` 是用户私有测试文件，不打包、不提交到仓库。

## 当前状态

- 已支持不执行脚本地解析 JSON 清单，识别 `manifestVersion: 3` 和 `ceru-js@1`，提取插件名称、版本、作者、声明的平台和能力。
- 已将插件导入文件上限提升至 4 MiB，并检测重复插件 ID；原有旧格式音源不会被自动删除，但标为不支持。
- 清单可能包含私有 API 凭据，界面、本地偏好设置和测试输出不保存这些凭据。完整插件仅保存在应用本地文件中，导入前请确认来源可信。
- **插件尚未执行**。当前搜索页中原有的自定义搜索服务和直接播放 URL 只是开发用的独立接口，与澜音插件没有接通。

## 待实现

1. 设计可终止、具备资源限制的 iOS 脚本运行环境，验证应用切后台、异常和死循环时的行为。
2. 根据插件实际需求提供受限的宿主能力：`ctx.config`、`ctx.plugin`、`ctx.providers`、`ctx.effects`、`ctx.permissions`、`ctx.http`、`ctx.log`、`ctx.actions`、`ctx.lyricConverters`、`ctx.playlistImporters`、`ctx.ui` 和 `ctx.playback`，以及 `@ceru/crypto`、`@ceru/compression`、`@ceru/encoding`。
3. 在用户明确启用插件后接入网络，限制可访问地址、并发、超时、重定向和响应大小，不将凭据写入日志；支持插件的网络权限及取消行为。
4. 对接 `music.search@1` 与 `music.resolve@1`，保留 provider ID、资源引用与平台原始字段，让搜索结果通过插件解析地址后进入播放器。
5. 按各平台逐一验证搜索、音质、失败与播放，之后接入歌词、建议等其他能力。不得以清单声明代替真实可用性验证。
6. 在模拟器和真机验证；正式发布前确认动态执行代码、内容授权及目标分发方式的要求。

参考：[澜音运行时和模块](https://ceru.docs.shiqianjiang.cn/guide/plugins/v2/runtime.html)、[插件兼容性](https://ceru.docs.shiqianjiang.cn/guide/plugins/v2/compatibility.html)。
