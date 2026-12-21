# Rengar Music JavaScript 插件 API 参考（v1）

本文档定义 Rengar Music 音源插件的导出格式、能力声明、方法参数和返回值。

## 插件结构

插件以单个 UTF-8 编码的 `.js` 文件发布，通过 `export default` 导出一个包含 `manifest` 和功能方法的对象。客户端在导入时校验插件信息及方法完整性。

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `manifest.apiVersion` | number | 是 | 协议版本，固定为整数 `1` |
| `manifest.id` | string | 是 | 插件唯一标识，更新时保持不变 |
| `manifest.name` | string | 是 | 插件显示名称 |
| `manifest.version` | string | 是 | 插件版本号 |
| `manifest.author` | string | 否 | 作者名称 |
| `manifest.updateUrl` | string | 否 | 指向完整插件文件的更新地址 |
| `manifest.providers` | object[] | 是 | 非空平台列表 |

每个平台必须提供标识 `id`、显示名称 `name` 和非空能力列表 `capabilities`。可选字段 `qualities` 为音质标识字符串数组。平台标识在同一插件内必须唯一。

插件标识和平台标识均以英文字母或数字开头，仅允许英文字母、数字、点、下划线和短横线，长度为 1 至 128 个字符。

## 能力与方法

`capabilities` 中的每个能力标识都必须对应一个已导出的方法。客户端拒绝导入包含未知能力或缺少对应方法的插件。

| 功能 | 能力名 | 方法 | 返回内容 |
|---|---|---|---|
| 分类搜索 | `search` | `search` | 指定分类的结果列表 |
| 播放、切换音质、下载 | `music.resolve` | `resolve` | 音频直链 |
| 显示歌词 | `lyrics.get` | `lyrics` | 带时间的歌词行 |
| 浏览歌单分类 | `playlist.categories` | `playlistCategories` | 分类列表 |
| 浏览分类下的歌单 | `playlist.list` | `playlistList` | 歌单列表 |
| 打开歌单 | `playlist.detail` | `playlistDetail` | 歌单里的歌曲 |
| 浏览排行榜 | `rank.list` | `rankList` | 榜单列表 |
| 打开榜单 | `rank.detail` | `rankDetail` | 榜单里的歌曲 |

客户端根据以下条件展示功能入口。

- **平台选择器**展示声明 `search` 的平台。
- **首页歌单**要求当前平台同时声明 `playlist.list` 和 `playlist.detail`。
- **首页榜单**位于歌单区域内，另需声明 `rank.list` 和 `rank.detail`。

## 插件示例

以下示例声明歌曲搜索和播放解析能力。音频地址为占位地址，实际播放需要有效的音频直链。[完整示例](../examples/plugin.js) 实现了全部八个方法。

```js
export default {
  manifest: {
    apiVersion: 1,
    id: 'example.tone',
    name: '声音实验室',
    version: '1.0.0',
    providers: [{
      id: 'tone',
      name: '测试音',
      qualities: ['wav'],
      capabilities: ['search', 'music.resolve']
    }]
  },

  search(ctx, { query }) {
    const song = { id: 'a4', title: '440 Hz', artists: ['测试音'] }
    return { items: song.title.includes(query) ? [song] : [] }
  },

  async resolve(ctx, { id }) {
    if (id !== 'a4') return { error: { code: 'NOT_FOUND' } }
    return { url: 'https://example.org/tone.wav' }
  }
}
```

## 方法参考

所有方法均接收 `(ctx, params)` 两个参数。下文的请求示例列出 `params` 的内容，响应示例列出方法返回的对象。方法支持同步返回或通过 Promise 返回对象。

| 参数 | 类型 | 说明 |
|---|---|---|
| `ctx` | object | 客户端提供的运行上下文，包含 `request` 方法 |
| `params.provider` | string | 当前平台标识，所有方法均传入 |
| `params.type` | string | 搜索分类标识，仅调用 `search` 时传入 |
| `params.query` | string | 搜索关键词，仅搜索方法使用 |
| `params.id` | string | 资源标识，具体含义由方法定义 |
| `params.cursor` | string | 可选分页游标，首次请求时省略 |
| `params.quality` | string | 可选音质标识，仅播放解析使用 |

列表项必须包含非空字符串 `id` 和 `title`。可选字段 `provider` 指定资源所属平台，取值必须在当前插件的 `providers` 中声明。省略时沿用请求平台。所有时间字段均以整数毫秒表示。

### `search(ctx, params)` · 分类搜索

客户端按平台的 `searchTypes` 声明顺序展示分类。每次调用传入一个 `type` 和搜索关键词 `query`，插件返回该分类的 `items`。多个分类时，客户端将各分类的首页结果汇总到“综合”页，无需声明或处理额外的分类。

#### 分类声明

`manifest.providers[].searchTypes` 为可选的非空数组。省略时默认为 `[{ type: 'song', paginated: true }]`。

```js
searchTypes: [
  { type: 'song', paginated: true },
  { type: 'playlist', paginated: false },
  { type: 'practice', name: '练习曲', kind: 'song', paginated: false }
]
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `type` | string | 必填。同一平台内唯一，格式与平台标识相同 |
| `name` | string | 分类显示名称。自定义分类必填，内置分类可覆盖默认名称 |
| `kind` | string | 结果类型。内置分类固定与 `type` 相同，自定义分类默认为 `item` |
| `paginated` | boolean | 默认 `true`。设为 `false` 时一次返回全部结果，客户端忽略 `nextCursor` 和 `totalEstimate` |

内置分类为 `song`（单曲）、`playlist`（歌单）、`artist`（歌手）和 `album`（专辑）。自定义分类的 `kind` 可选上述四种类型或 `item`。客户端按 `kind` 处理结果。歌曲和歌单分别使用播放解析和歌单详情能力。歌手、专辑和通用条目仅展示 `title`、可选的 `subtitle` 和 `cover`。

各分类独立分页。后续请求保持 `provider`、`type` 和 `query` 不变，仅传入该分类上一页返回的游标，详见[分页规则](#分页规则)。

#### 单曲（支持分页）

```js
// 请求
{ provider: 'tone', type: 'song', query: '440' }

// 响应
{
  items: [{
    id: 'a4', title: '440 Hz', artists: ['测试音'],
    album: '音高练习', durationMs: 5000, qualities: ['wav']
  }]
}
```

歌曲可选字段包括歌手数组 `artists`、专辑名称 `album`、封面地址 `cover`、时长 `durationMs` 和音质数组 `qualities`。客户端将歌曲的 `id` 传给 `resolve` 和 `lyrics`。

#### 歌单（不分页）

```js
// 请求
{ provider: 'tone', type: 'playlist', query: '音高' }

// 响应
{ items: [{ id: 'demo', title: '音高练习', trackCount: 1 }] }
```

歌单可选字段包括副标题 `subtitle`、封面地址 `cover` 和歌曲总数 `trackCount`。总数必须为非负整数，未知时省略。

#### 自定义分类（歌曲列表）

```js
// 请求
{ provider: 'tone', type: 'practice', query: '440' }

// 响应
{ items: [{ id: 'a4', title: '440 Hz', artists: ['测试音'] }] }
```

### `resolve(ctx, params)` · 解析播放地址

根据歌曲 `id` 和可选的 `quality` 返回音频直链。播放、切换音质和下载共用此方法。

```js
// 请求
{ provider: 'tone', id: 'a4', quality: 'wav' }

// 响应
{ url: 'https://example.org/tone.wav' }
```

成功时返回 `url`，可附加字符串请求头对象 `headers`。v1 不支持 `stream`。失败时返回错误对象，例如 `{ error: { code: 'NOT_FOUND' } }`。

支持的错误码包括 `NOT_FOUND`、`UNSUPPORTED`、`AUTH_REQUIRED`、`ENTITLEMENT_EXPIRED`、`RATE_LIMITED`、`REGION_UNAVAILABLE` 和 `PERMISSION_DENIED`。

### `lyrics(ctx, params)` · 获取歌词

根据歌曲 `id` 返回歌词行数组 `lines`。无歌词时返回 `{ lines: [] }`。

```js
// 请求
{ provider: 'tone', id: 'a4' }

// 响应
{
  lines: [
    { startTimeMs: 0, text: 'A4' },
    { startTimeMs: 2500, text: '440 Hz' }
  ]
}
```

每行必须包含 `startTimeMs`。整首歌词可通过 `offsetMs` 设置时间偏移。以下为包含翻译、罗马音和逐字时间的单行示例。

```js
{
  startTimeMs: 1000, text: '你好', translation: 'Hello', romanization: 'Ni hao',
  words: [
    { text: '你', startTimeMs: 1000, endTimeMs: 1300 },
    { text: '好', startTimeMs: 1300, endTimeMs: 1700 }
  ]
}
```

### `playlistCategories(ctx, params)` · 获取歌单分类

返回当前平台的全部歌单分类，不分页。客户端自动添加「热门」分类，保留标识为 `hot`。

```js
// 请求
{ provider: 'tone' }

// 响应
{ items: [{ id: 'practice', title: '练习' }] }
```

### `playlistList(ctx, params)` · 获取分类歌单

根据分类 `id` 返回歌单列表，支持 `cursor` 分页。默认分类为 `hot`，其他分类标识来自 `playlistCategories`。

```js
// 请求
{ provider: 'tone', id: 'practice' }

// 响应
{ items: [{ id: 'demo', title: '音高练习', trackCount: 1 }] }
```

### `playlistDetail(ctx, params)` · 获取歌单歌曲

根据歌单 `id` 返回歌曲列表，支持 `cursor` 分页。歌单标识来自 `search` 返回的歌单列表 或 `playlistList`。

```js
// 请求
{ provider: 'tone', id: 'demo' }

// 响应
{
  items: [{
    id: 'a4', title: '440 Hz', artists: ['测试音'],
    album: '音高练习', durationMs: 5000, qualities: ['wav']
  }]
}
```

### `rankList(ctx, params)` · 获取榜单目录

返回当前平台的全部榜单，不分页。每项的 `id` 为榜单标识，`title` 为榜单名称。

```js
// 请求
{ provider: 'tone' }

// 响应
{ items: [{ id: 'top', title: '测试榜' }] }
```

### `rankDetail(ctx, params)` · 获取榜单歌曲

根据榜单 `id` 返回歌曲列表，支持 `cursor` 分页。榜单标识来自 `rankList`。

```js
// 请求
{ provider: 'tone', id: 'top' }

// 响应
{
  items: [{
    id: 'a4', title: '440 Hz', artists: ['测试音'],
    album: '音高练习', durationMs: 5000, qualities: ['wav']
  }]
}
```

## 分页规则

支持分页的方法在首个请求中不接收 `cursor`。存在下一页时，插件返回非空字符串 `nextCursor`。客户端在下一次调用时将其作为 `cursor` 原样传入。末页省略 `nextCursor`，无结果时返回 `{ items: [] }`。搜索结果可通过 `totalEstimate` 提供预计总数。

```js
// 第一次请求
{ provider: 'tone', type: 'song', query: '测试' }
// 第一页响应
{ items: [{ id: '1', title: '测试一' }], nextCursor: '2', totalEstimate: 2 }

// 第二页请求
{ provider: 'tone', type: 'song', query: '测试', cursor: '2' }
// 末页响应
{ items: [{ id: '2', title: '测试二' }] }
```

## 上下文方法 `ctx.request(options)`

发送 HTTP 请求，返回 Promise。参数 `url` 必填，`method` 默认为 `GET`，另支持 `POST`、`PUT`、`PATCH`、`DELETE` 和 `HEAD`。可选参数 `headers` 为字符串键值对，`body` 为 UTF-8 字符串。

```js
// 请求
const response = await ctx.request({ url: 'https://example.org/tracks' })

// 响应示例
{ status: 200, headers: { 'content-type': 'application/json' }, body: '[]' }
```

响应头名称为小写。响应体 `body` 为文本，JSON 内容由插件解析。请求不自动跟随重定向。网络错误会导致 Promise 被拒绝。

## 运行限制

- 每次调用使用独立的 JavaScript 环境。插件必须为自包含模块，不支持外部模块、文件系统、浏览器 DOM、Node.js、定时器或全局 `fetch`。
- 网络请求、插件更新、封面和音频地址使用 HTTPS。本机调试允许通过 HTTP 访问 `localhost`、`127.0.0.1` 和 `[::1]`。
- 单次方法调用最多发起 16 次请求，总超时为 15 秒。插件文件、单次网络响应及交换的 JSON 数据大小分别限制为 4 MiB。
- 平台图标由客户端提供，内置标识为 `tx`、`wy`、`kg`、`kw`、`mg`、`qs`。插件无需声明图标。
- 插件文件内容对持有者可见。包含私人凭证的文件不应公开分发。
