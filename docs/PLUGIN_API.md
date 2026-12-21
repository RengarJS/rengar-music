# Rengar Music 第三方音源协议 v1

App 只读取 UTF-8 JSON 清单，通过 HTTP 调用插件。所有服务使用相同协议，开发者自行决定后端语言、上游来源和部署方式。App 没有内置服务、预配置密钥或按平台标识分派的服务请求。

## 在本机体验

在项目根目录运行 `python3 examples/server.py`，在同一台电脑的 App 里打开音源管理，远程导入 `http://127.0.0.1:8765/plugin.json`，也可直接选择 [plugin.json](../examples/plugin.json)。搜索任意关键词，播放 5 秒的 440 Hz 测试音，查看两行歌词。示例固定返回一首歌，用于验证接入，音量请调低。停止服务可按 Ctrl+C。

[示例服务](../examples/server.py) 只监听本机。真机的 127.0.0.1 指向设备自身。跨设备请部署 HTTPS 服务并同时改清单和播放地址。示例不会随 App 安装。

## 清单

以示例为准。必填字段为整数 `apiVersion: 1`、`type: "http"`、稳定的插件 id、name、version、endpoint 和非空 providers。author 可选。updateUrl 可选，返回完整新清单，id 必须相同，版本变化后由用户确认。建议使用语义化版本，每次变更都递增版本。

每个平台必须提供 id、name 和非空 capabilities 数组。平台 id 在当前插件内唯一。两级 id 都以英文字母或数字开头，只包含这些字符和点、下划线、短横线，最多 128 个字符。可选字段 qualities 为音质标识字符串数组，建议从低到高。能力名称必须来自下表。

平台图标由 App 内置，插件无需提供图片。平台 id 使用 `tx`（QQ 音乐）、`wy`（网易云音乐）、`kg`（酷狗音乐）、`kw`（酷我音乐）、`mg`（咪咕音乐）或 `qs`（汽水音乐）时，App 自动显示对应图标。其他平台默认显示标识或首字符。

endpoint 是完整的 POST 地址。endpoint、updateUrl、封面、音频地址使用 HTTPS，本机调试可用 HTTP 的 localhost、127.0.0.1 或 [::1]。地址不含用户名、密码和片段。清单对用户可见，服务端凭证只保存在开发者自己的后端。请仅安装信任的插件。服务会收到查询词、资源标识、分页游标、所选音质等相应数据。

## 调用

每次向 endpoint POST 一个 application/json 对象。示例请求如下。

```json
{"apiVersion":1,"provider":"tone","action":"search","query":"440"}
```

| action | 附加参数 | 响应 |
|---|---|---|
| search | query、可选 cursor | 歌曲页 |
| playlist.search | query、可选 cursor | 歌单页 |
| playlist.categories | 无 | 分类列表 |
| playlist.list | id 为分类编号，默认 hot，可选 cursor | 歌单页 |
| playlist.detail | id 为歌单编号，可选 cursor | 歌曲页 |
| rank.list | 无 | 榜单目录 |
| rank.detail | id 为榜单编号，可选 cursor | 歌曲页 |
| music.resolve | id 为歌曲编号，可选 quality | 播放对象 |
| lyrics.get | id 为歌曲编号 | 歌词对象 |

当前界面的平台选择器展示声明 search 的平台。歌单搜索需另声明 playlist.search。首页歌单需同时声明 playlist.list 和 playlist.detail，分类可选。首页榜单位于歌单区域下方，另需 rank.list 和 rank.detail。播放和歌词按歌曲所属平台调用，不跨插件自动匹配。可在同一插件内用聚合平台搜索，再用结果中的 provider 指向实际平台。

返回 HTTP 200 和 JSON 对象，无外层 data 包装。操作请求不跟随重定向，超时 15 秒，响应最多 4 MiB。其他 HTTP 状态视为失败。音乐文件由播放器另行获取，不受 JSON 响应大小限制。

### 列表和分页

```json
{
  "items": [{
    "id": "a4",
    "title": "440 Hz",
    "artists": ["测试音"],
    "album": "音高练习",
    "durationMs": 5000,
    "qualities": ["wav"]
  }],
  "totalEstimate": 1
}
```

每项必须含非空字符串 id、title。可选 provider 必须属于本插件，默认使用请求平台。封面字段为 cover。歌单可附 subtitle 和非负整数 trackCount，未知总数时省略。分类和榜单目录只需 id 和 title。歌曲附加字段见上例。所有时间均以毫秒表示。

首请求无 cursor。还有下一页时返回非空字符串 nextCursor，下次请求原样传回，末页省略。空列表返回空数组。搜索建议每页 20 条，可返回 totalEstimate。分类和榜单目录一次返回全部。

### 播放和歌词

```json
{"url":"https://media.example.org/song.wav","headers":{"Referer":"https://example.org/"}}
```

headers 可选，只含字符串。返回播放器可直接读取的音频，建议支持 Range。v1 拒绝 stream。解析失败可返回 `{"error":{"code":"NOT_FOUND"}}`。其他识别的错误码有 AUTH_REQUIRED、ENTITLEMENT_EXPIRED、RATE_LIMITED、REGION_UNAVAILABLE、UNSUPPORTED、PERMISSION_DENIED。

```json
{"offsetMs":0,"lines":[{"startTimeMs":0,"text":"第一行","words":[{"startTimeMs":0,"endTimeMs":800,"text":"第一行"}]}]}
```

无歌词返回空 lines。逐字 words 和全局 offsetMs 可省略。
