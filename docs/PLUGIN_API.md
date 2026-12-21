# Rengar Music JavaScript 插件开发指南 v1

一个插件就是一个 UTF-8 编码的 `.js` 文件。用 `export default` 导出插件信息和方法。App 传入参数并校验返回的数据，方法内部的实现由作者决定。

## 写第一个插件

将下面的代码保存为 `demo.js`，在 App 的音源管理中选择「从本地导入」，搜索「测试」。示例中的音频 URL 是占位地址，试听前请换成自己可用的音频链接。

```js
export default {
  manifest: {
    apiVersion: 1,
    id: 'example.demo',
    name: '演示插件',
    version: '1.0.0',
    providers: [{
      id: 'demo',
      name: '演示平台',
      capabilities: ['search', 'music.resolve']
    }]
  },

  search(ctx, { query }) {
    const song = { id: '1', title: '测试音乐', artists: ['示例歌手'] }
    return { items: song.title.includes(query) ? [song] : [] }
  },

  async resolve(ctx, { id }) {
    if (id !== '1') return { error: { code: 'NOT_FOUND' } }
    return { url: 'https://example.org/song.mp3' }
  }
}
```

[完整插件示例](../examples/plugin.js) 包含全部九个方法。导入后搜索「440」，或搜索歌单「音高练习」。示例数据内置，播放链接同样需要替换。

## 声明插件

- `manifest.apiVersion` 固定为数字 1。插件的 `id`、`name`、`version`、`providers` 必填，`author` 和 `updateUrl` 可选。
- `providers` 是非空平台数组。每项需要 `id`、`name` 和非空 `capabilities`。可选 `qualities` 是音质标识字符串数组，例如 `['128k', '320k', 'flac']`。
- 两级 ID 均以英文字母或数字开头，只使用这些字符和点、下划线、短横线，最多 128 个字符。插件 ID 应长期稳定，平台 ID 在插件内唯一。
- 平台图标由 App 提供。使用 `tx`、`wy`、`kg`、`kw`、`mg`、`qs` 分别匹配 QQ 音乐、网易云音乐、酷狗、酷我、咪咕和汽水音乐。其他 ID 使用文字标识。
- 远程导入地址和 `updateUrl` 指向完整 JS 文件。更新保留插件 ID 并修改版本号，经用户确认后生效。

## 实现方法

每个方法接收 `(ctx, params)`，可以直接返回普通对象，也可以返回解析为该对象的 Promise。所有参数均含 `params.provider`，表示本次选择的平台。没有值的可选参数会省略。请不要手动将返回对象转换成 JSON 字符串。

| 声明的能力 | 导出的方法 | 其他参数 | 返回 |
|---|---|---|---|
| search | search | query、可选 cursor | 歌曲页 |
| playlist.search | searchPlaylists | query、可选 cursor | 歌单页 |
| playlist.categories | playlistCategories | 无 | 分类列表 |
| playlist.list | playlistList | 分类 id、可选 cursor | 歌单页 |
| playlist.detail | playlistDetail | 歌单 id、可选 cursor | 歌曲页 |
| rank.list | rankList | 无 | 榜单目录 |
| rank.detail | rankDetail | 榜单 id、可选 cursor | 歌曲页 |
| music.resolve | resolve | 歌曲 id、可选 quality | 播放结果 |
| lyrics.get | lyrics | 歌曲 id | 歌词 |

只声明已经实现的能力。导入时会检查对应方法是否存在。多个平台共用一组方法，在方法里通过 `params.provider` 区分。

平台选择器展示声明了 search 的平台。首页歌单还需要 playlist.list 和 playlist.detail，默认分类 ID 为 `hot`，App 自动添加。首页榜单在歌单区域下方，还需要 rank.list 和 rank.detail。播放和歌词按歌曲所属平台调用，不自动跨插件组合。

## 返回数据

### 歌曲页

```js
return {
  items: [{
    id: 'song-1', title: '示例歌曲', artists: ['甲', '乙'],
    album: '示例专辑', cover: 'https://example.org/cover.jpg',
    durationMs: 180000, qualities: ['128k', 'flac']
  }],
  nextCursor: '2',
  totalEstimate: 36
}
```

所有列表项都需要非空字符串 id、title。可选 provider 指向本插件已声明的平台，省略时沿用当前平台。歌曲的 qualities 可以限定这首歌可选的音质。所有时间使用整数毫秒。

第一次调用没有 cursor。还有下一页时返回非空字符串 nextCursor，App 在下次调用中原样传回。末页省略 nextCursor。搜索建议每页 20 条，totalEstimate 可省略。无结果返回 `{ items: [] }`。

### 歌单、分类与榜单

```js
// 歌单页
return { items: [{
  id: 'p1', title: '夜间歌单', subtitle: '精选',
  cover: 'https://example.org/list.jpg', trackCount: 80
}] }
```

歌单总数 trackCount 为非负整数，未知时省略。分类列表和榜单目录一次返回全部，例如 `{ items: [{ id: 'top', title: '热歌榜' }] }`。歌单详情和榜单详情返回歌曲页。

### 播放与下载

```js
return { url: 'https://example.org/song.flac', headers: { Referer: 'https://example.org/' } }
```

url 必须是可直接播放的音频地址。可选 headers 仅含字符串。播放和下载共用 resolve，音质切换时会重新调用。v1 不接收 stream。

解析失败可返回 `{ error: { code: 'NOT_FOUND' } }`。其他可识别错误码有 AUTH_REQUIRED、ENTITLEMENT_EXPIRED、RATE_LIMITED、REGION_UNAVAILABLE、UNSUPPORTED、PERMISSION_DENIED。

### 歌词

```js
return {
  offsetMs: 0,
  lines: [{
    startTimeMs: 1000, text: '你好', translation: 'Hello', romanization: 'Ni hao',
    words: [
      { text: '你', startTimeMs: 1000, endTimeMs: 1300 },
      { text: '好', startTimeMs: 1300, endTimeMs: 1700 }
    ]
  }]
}
```

每行需要 startTimeMs。逐字 words、翻译、罗马音和全局 offsetMs 可省略。没有歌词时返回 `{ lines: [] }`。

## 可选工具 ctx.request

需要联网时可以调用 `await ctx.request(options)`。下面是一个自定义搜索方法，展示如何把任意数据转换成歌曲页。

```js
async search(ctx, { query }) {
  const response = await ctx.request({
    url: 'https://example.org/find?q=' + encodeURIComponent(query),
    headers: { Accept: 'application/json' }
  })
  if (response.status !== 200) throw new Error('搜索失败')
  const tracks = JSON.parse(response.body)
  return { items: tracks.map(t => ({ id: String(t.key), title: t.name })) }
}
```

- options 包含 url、可选 method（默认 GET，另支持 POST、PUT、PATCH、DELETE、HEAD）、字符串请求头 headers 和 UTF-8 字符串 body。发送 JSON 时自行序列化并指定 Content-Type。
- 返回 `{ status, headers, body }`。body 是 UTF-8 文本，响应头名称为小写。非 200 状态由插件处理，不自动跳转。网络错误会拒绝 Promise。
- 插件自行处理授权信息，App 不提供密钥字段。文件内容对持有者可见，请勿公开带有私人凭证的插件。

## 运行边界

每次方法调用都使用新环境。顶层代码在检查插件和每次调用时都会执行，请保持声明稳定，避免顶层副作用。仅支持自包含 ES 模块，不提供外部模块加载、文件系统、DOM、Node.js、定时器或全局 fetch。异步操作请使用 Promise 和 ctx.request。

请求、更新、封面和音频地址使用 HTTPS。本机调试允许 HTTP 的 localhost、127.0.0.1 或 [::1]。地址不带用户信息和片段。插件文件、单次网络响应及宿主交换的 JSON 分别限制在 4 MiB 内。单次方法调用最多 16 次请求，总超时 15 秒，JS 堆限额 48 MiB，模块加载和每轮同步执行均有 1 秒中断限制。
