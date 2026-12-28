# Rengar Music JavaScript 插件 API 参考（v1）

## 插件分类与启用条件

- 「完整插件」自身具备搜索、发现、播放和歌词功能，且每个平台都能独立查找并播放歌曲。其他带播放能力的插件显示为「功能插件」。分类只反映插件自身声明的能力。
- 音源至少需要一个平台提供播放，并通过单曲搜索或发现获取歌曲。缺少查找能力时，可由已启用的数据插件按相同平台 ID 补充。搜索和发现只展示满足上述条件的平台；聚合入口和其他播放音源不能替代这项检查。
- 数据插件可单独启用。禁用、删除或更新它时，如果会使已启用的音源失去最后一个可用平台，需先禁用该音源。
- 下载使用播放解析能力。没有可用的播放解析或歌曲音质不匹配时，下载按钮保留并禁用。

## 数据插件

不声明 `music.resolve` 的业务插件归为数据插件。至少提供搜索、发现或歌词中的一项即可启用。插件 ID 由作者自定。歌词是数据能力，可单独发布，也可与搜索、发现、歌单、榜单一起实现。只提供歌词的插件不占用音源选择器，也不能单独满足播放插件的查找依赖。

```js
export default {
  manifest: {
    apiVersion: 1, id: 'example.tone.words', name: 'Tone 歌词', version: '1.0.0',
    providers: [{ id: 'tone', name: 'Tone', capabilities: ['lyrics.get'] }]
  },
  lyrics(ctx, { id }) {
    return { lines: id === 'a4' ? [{ startTimeMs: 0, text: '示例文本' }] : [] }
  }
}
```

## 协议适配器

[适配器示例](../examples/adapter.js) 和 [第三方脚本示例](../examples/tone-source.js) 演示虚构的 Tone 协议。先导入适配器，再导入第三方文件。原生检查未通过时，用户可以选择一个已安装的适配器。App 将关联的适配器 ID 与插件元数据一起保存在本机，原文件分开存储。备份不包含插件文件，换机后需要重新导入并选择适配器。

- 适配器默认导出 `{ manifest, adapt }`。声明 `apiVersion: 1`、`kind: 'adapter'`、`id`、`name`、`version`，可选 `author`、`updateUrl`，省略 `providers` 和 `aggregate`。
- `adapt(source)` 同步接收原始 UTF-8 脚本文本，返回包含独立 manifest 和业务方法的标准插件对象。不得返回另一个适配器。平台、音质、调用方式和数据结构由适配器转换。初始化时没有网络上下文，业务方法通过 `ctx.request` 发起请求。
- 每次检查都在新的 WebView Worker 环境里重新执行适配器；同一脚本的连续调用会优先复用空闲 Worker，但插件不得假设全局状态永久存在。适配器与关联脚本共享执行环境，应同时信任两者。适配器源码与 JSON 转义后的脚本及封装合计受 4 MB 限制。App 不内置第三方运行库。
- 一个适配器可关联多个脚本。各自的 `updateUrl` 只更新自身。更新适配器前会重新检查全部关联脚本的声明、标识和依赖。适配器安装后即可使用，无需单独启用。删除前须先删除所有关联插件，包括已禁用的插件。

## 音源开发方式

先确定用户安装你的插件后，能否独立完成你承诺的功能。两种方式都使用 v1 协议，按平台声明能力，不需要在 `manifest` 里增加模式字段。

| 开发方式 | 你需要实现什么 | 用户需要安装什么 |
|---|---|---|
| [独立插件](#方式一独立插件) | 自行实现从查找歌曲到播放的完整流程，以及你提供的其他功能 | 只需导入并选用你的音源 |
| [部分能力插件](#方式二部分能力插件) | 自行实现播放解析，按需实现搜索、发现、歌词等功能 | 导入并选用你的音源，另行安装并启用能补齐所需功能的数据插件 |

下面两个例子都使用虚构平台 `tone` 和歌曲 `a4`。音频 URL 是占位地址，测试播放前请换成可访问的音频直链。完整的字段和调用约定见[插件结构](#插件结构)、[能力与方法](#能力与方法)和[方法参考](#方法参考)。

### 方式一：独立插件

以“搜索歌曲并播放”为例，插件自己实现 `search` 和 `resolve`。搜索返回的歌曲 ID 和音质 ID 必须能直接交给自己的 `resolve`。用户只安装这一个文件就能完成整个流程。

```js
export default {
  manifest: {
    apiVersion: 1,
    id: 'example.tone.standalone',
    name: '声音实验室',
    version: '1.0.0',
    providers: [{
      id: 'tone',
      name: '测试音',
      qualities: [{ id: 'wav', name: 'WAV' }],
      capabilities: ['search', 'music.resolve']
    }]
  },

  search(ctx, { query }) {
    const song = { id: 'a4', title: '440 Hz', artists: ['测试音'], qualities: ['wav'] }
    return { items: song.title.includes(query) ? [song] : [] }
  },

  async resolve(ctx, { id }) {
    if (id !== 'a4') return { error: { code: 'NOT_FOUND' } }
    return { url: 'https://example.org/tone.wav' }
  }
}
```

如果还提供歌词、发现、歌单和榜单，请一并实现对应方法。[完整示例](../examples/plugin.js) 演示了七种能力和聚合入口。直链播放无需实现 `transformAudio`。

### 方式二：部分能力插件

如果你只有播放接口，可以只声明 `music.resolve`。用户需要另外安装数据插件来查找歌曲。也可以自行实现单曲搜索和播放，交给数据插件补充歌单搜索、发现和歌词。只声明真正实现的能力，省略缺失项。把 `search` 声明为空结果会占用对应分类，客户端不会再从数据插件查询该分类。

以下示例假设数据插件能返回平台 `tone` 的歌曲 `a4`，歌曲音质为 `['wav']`。播放接口使用的音质 ID 是 `pcm`，因此在 `sourceId` 中声明对应的 `wav`。

```js
export default {
  manifest: {
    apiVersion: 1,
    id: 'example.tone.playback',
    name: '测试音播放',
    version: '1.0.0',
    providers: [{
      id: 'tone',
      name: '测试音',
      capabilities: ['music.resolve'],
      qualities: [{ id: 'pcm', name: '无损 WAV', sourceId: 'wav' }]
    }]
  },

  resolve(ctx, { provider, id, quality }) {
    if (provider !== 'tone' || id !== 'a4') return { error: { code: 'NOT_FOUND' } }
    if (quality && quality !== 'pcm') return { error: { code: 'UNSUPPORTED' } }
    return { url: 'https://example.org/tone.wav' }
  }
}
```

用户选择「无损 WAV」后，客户端调用上述插件的 `resolve`，传入 `{ provider: 'tone', id: 'a4', quality: 'pcm' }`。这个例子依赖支持 `tone` 的数据插件。实际接入时，请使用双方约定的真实平台和歌曲标识。

**安装与发布**

1. 作者在发布说明中列出支持的平台 ID、自行提供的能力、依赖的数据插件及其安装地址。明确说明缺少或停用数据插件后哪些功能不可用。
2. 用户在「设置 → 插件管理 → 导入插件」从本地文件或远程 URL 分别导入音源和数据插件，选用音源并启用数据插件。两者独立管理、分别更新。客户端不会自动下载依赖，也不会把两个普通音源的能力合并。
3. 仅安装数据插件时，可以使用它提供的搜索和浏览功能。播放仍需选用支持对应平台的音源。若播放依赖音频分块处理，提供 `resolve` 的音源还需自行实现 `transformAudio`。

## 插件结构

插件以单个 UTF-8 编码的 `.js` 文件发布，通过 `export default` 导出一个包含 `manifest` 和功能方法的对象。客户端在导入时校验插件信息及方法完整性。

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `manifest.apiVersion` | number | 是 | 协议版本，固定为整数 `1` |
| `manifest.id` | string | 是 | 插件唯一标识，更新时保持不变 |
| `manifest.name` | string | 是 | 插件显示名称 |
| `manifest.version` | string | 是 | 插件版本号，建议使用递增的语义化版本 |
| `manifest.author` | string | 否 | 作者名称，提供时不能为空 |
| `manifest.updateUrl` | string | 否 | 指向最新完整插件文件的在线更新地址 |
| `manifest.providers` | object[] | 是 | 非空平台列表 |
| `manifest.aggregate` | object | 否 | 聚合搜索及发现的能力声明 |

插件的 `id`、`name`、`version` 均须为非空字符串。每个平台必须提供唯一的 `id`、显示名称 `name` 和非空能力列表 `capabilities`。

平台可声明 `qualities` 音质对象数组，按音质从低到高排列。客户端沿用此顺序和显示名称。旧版字符串数组不能用于平台声明。

| 音质字段 | 类型 | 必填 | 用途 |
|---|---|---|---|
| `id` | string | 是 | 平台内唯一的非空音质 ID，调用 `resolve` 时作为 `quality` 传入 |
| `name` | string | 是 | 非空显示名称，如「无损」 |
| `sourceId` | string | 否 | 匹配数据插件歌曲音质的非空 ID，省略时使用 `id`，见[跨插件音质映射](#跨插件音质映射) |

歌曲条目的 `qualities` 使用字符串 ID 数组，例如 `['128k', 'flac']`。音源自己返回的歌曲应使用本平台声明的音质 ID。

插件标识和平台标识均以英文字母或数字开头，仅允许英文字母、数字、点、下划线和短横线，长度为 1 至 128 个字符。

`aggregate` 是客户端保留的聚合入口标识。声明聚合能力时不得同时声明 ID 为 `aggregate` 的真实平台，已有插件若未声明聚合能力则仍按原平台处理。支持聚合的插件可声明：

```js
aggregate: {
  capabilities: ['search', 'discover'],
  searchTypes: [{ type: 'song', paginated: true }, { type: 'playlist', paginated: true }]
}
```

`capabilities` 必须为非空数组，只允许 `search`、`discover` 和 `playlist.list`，每项能力至少有一个真实平台支持。`searchTypes` 与平台搜索分类的格式和默认值相同，声明聚合搜索时，每个聚合搜索分类的 `type` 和 `kind` 至少有一个支持搜索的真实平台声明。独立使用时，只有声明聚合能力的插件才显示“聚合”入口。组合使用时，客户端还会检查双方的平台覆盖范围。

## 数据插件如何补充能力

同平台优先使用音源自身的能力，再按导入顺序从已启用的数据插件补充。歌词请求失败或为空时继续尝试下一个数据插件。没有选用音源时也可浏览多个数据插件提供的平台。

发布前，先核对双方的真实平台 ID 和歌曲 ID。同名平台或歌曲不会自动匹配。如果播放还需要其他编号，请约定[歌曲的补充资源标识](#歌曲的补充资源标识)。

| 功能 | 客户端如何选择插件 |
|---|---|
| 平台与聚合 | 搜索和发现只展示能播放并通过单曲搜索或发现查找歌曲的平台。音源有平台不满足条件时隐藏自身聚合入口；只有音源的可用平台覆盖数据插件的全部平台时，才可补充数据插件的聚合能力 |
| 搜索 | 按平台和分类 `type` 优先使用当前音源，仅补充缺失分类。`fromSongs` 分类由实际单曲结果分组生成 |
| 发现 | 按整个平台选择来源。当前音源声明了 `discover` 时，使用它返回的完整页面 |
| 分页、歌单和榜单 | 续页沿用原插件及其游标。歌单列表、歌单详情和榜单详情跟随资源来源，提供入口的插件应同时实现对应方法 |
| 歌词 | 当前音源未声明 `lyrics.get`、返回空歌词或请求失败时，尝试数据插件同平台的歌词方法 |
| 播放、切换音质和下载 | 从数据插件取得的歌曲交由当前音源解析，使用真实的 `provider`、原始歌曲 `id` 和选定的播放音质 ID |

搜索和发现不会因结果为空或请求失败而更换插件。停用数据插件后，当前音源自行实现的功能仍可使用。

### 跨插件音质映射

客户端按播放插件的声明顺序逐项匹配，用 `sourceId`（省略时用 `id`）查找数据插件返回的歌曲音质。匹配只影响可选项，显示用 `name`，解析用 `id`。例如播放插件声明：

```js
qualities: [
  { id: '128k', name: '标准' },
  { id: 'sq', name: '无损', sourceId: 'flac' }
]
```

| 歌曲来源 | 歌曲的 `qualities` | 可选音质及传给 `resolve` 的值 |
|---|---|---|
| 数据插件 | `['flac', '128k', 'hires']` | 标准（`128k`）、无损（`sq`），沿用播放插件顺序 |
| 数据插件 | `['flac']` | 仅无损（`sq`） |
| 数据插件 | 缺失或 `[]` | 标准（`128k`）、无损（`sq`），保留全部选项 |
| 数据插件 | `['hires']` | 无交集，提示没有匹配的音质，不调用该音源的默认解析 |
| 当前音源自己返回 | `['sq']` | 仅无损（`sq`），直接匹配 `id` |

没有声明平台音质的播放插件仍按默认方式解析。常见歌曲音质标识包括 `128k`、`320k`、`flac`、`flac24bit`、`hires`、`atmos`、`atmos_plus` 和 `master`，以双方约定为准。音质标识只用于筛选选项，实际能否播放仍取决于解析结果。

## 在线导入与在线更新

### 在线导入

插件作者可以提供一个可直接访问的插件 URL。用户在客户端的“从远程导入”入口输入此地址，客户端使用 HTTP `GET` 下载完整插件，并验证默认导出、协议版本、插件标识、平台及能力声明。通过验证且经用户确认后安装。

在线插件地址及 HTTP 响应应满足以下约定：

- URL 使用 HTTPS，本机调试允许 `http://localhost`、`http://127.0.0.1` 和 `http://[::1]`。地址可包含查询参数，不能包含用户信息和片段。客户端最多跟随五次重定向，每次都校验目标地址。
- 成功响应使用 HTTP `200`，返回完整 UTF-8 JavaScript 源文件，大小大于零且不超过 4 MiB。建议使用 `Content-Type: application/javascript`。地址应能通过普通 GET 请求访问，不依赖浏览器登录状态或自定义认证请求头。
- 插件以 `manifest.id` 唯一识别。同一插件版本重复导入时无需安装，不同版本可由用户确认后手动替换现有插件。

### 在线更新

支持在线更新的插件需在 `manifest` 中声明完整、稳定的 `updateUrl`，该地址可以与在线导入地址相同。例如：

```js
manifest: {
  apiVersion: 1,
  id: 'example.tone',
  name: '声音实验室',
  version: '1.1.0',
  updateUrl: 'https://example.org/plugins/tone.js',
  providers: [/* ... */]
}
```

客户端使用当前已安装插件声明的 `updateUrl` 进行 GET 请求，按照在线导入规则下载并校验最新完整 JS 文件。服务器每次发布时提升 `manifest.version`，保持 `manifest.id` 不变，并通过该地址返回新文件。建议最新版本接口使用 `Cache-Control: no-store`，避免更新检查读到旧缓存。

- 未声明 `updateUrl` 的插件仍支持本地、远程导入和手动替换。
- 下载插件的 `manifest.id` 必须与已安装插件一致。建议版本采用 `1.2.3` 格式，可使用预发布后缀（如 `1.2.3-beta.1`）。比较时忽略开头的 `v` 或 `V` 和 `+` 后的构建信息，缺少的数字段按零补齐。例如 `v1.2` 与 `1.2.0+2` 等价。仅修改构建信息无法触发重新导入或在线更新。可比较的低版本只能手动导入替换。数据插件在线更新需要可比较的版本号。其他插件使用无法排序的版本号时，版本不同时仍须由用户确认。
- 用户确认后，客户端替换插件文件、保留本地音源标识并刷新能力和音源状态。网络异常、校验失败或用户取消时保留当前已安装的插件。
- 更新后的插件可继续声明自己的 `updateUrl`。之后的更新检查以新版本中的地址为准。

若音源依赖数据插件，请分别提供两个文件的导入地址。每个文件的 `updateUrl` 只用于更新自身。

## 能力与方法

`capabilities` 中的每个能力标识都必须对应一个已导出的方法。客户端拒绝导入包含未知能力或缺少对应方法的插件。

| 功能 | 能力名 | 方法 | 返回内容 |
|---|---|---|---|
| 分类搜索 | `search` | `search` | 指定分类的结果列表 |
| 播放、切换音质、下载 | `music.resolve` | `resolve` | 音频直链 |
| 音频分块处理 | `audio.transform` | `transformAudio` | 等长处理后的 Base64 音频数据 |
| 显示歌词 | `lyrics.get` | `lyrics` | 带时间的歌词行 |
| 发现音乐 | `discover` | `discover` | 完整的发现页面数据树 |
| 全部歌单分页 | `playlist.list` | `playlistList` | 当前分类的歌单与分页游标 |
| 打开歌单 | `playlist.detail` | `playlistDetail` | 歌单里的歌曲 |
| 打开榜单 | `rank.detail` | `rankDetail` | 榜单里的歌曲 |

客户端根据以下条件展示功能入口。

- 首页平台选择器展示可用能力中包含 `search` 或 `discover` 的平台。搜索仅使用支持 `search` 的平台。使用部分能力插件时，按[数据插件如何补充能力](#数据插件如何补充能力)判断可用能力。
- 发现页仅使用声明 `discover` 的平台，具体展示规则见[发现页布局约定](#发现页布局约定)。歌单和榜单节点的所属平台须分别声明 `playlist.detail` 和 `rank.detail`。

## 方法参考

所有方法均接收 `(ctx, params)` 两个参数。下文的请求示例列出 `params` 的内容，响应示例列出方法返回的对象。方法支持同步返回或通过 Promise 返回对象。

| 参数 | 类型 | 说明 |
|---|---|---|
| `ctx` | object | 客户端提供的运行上下文，包含 `request` 方法 |
| `params.provider` | string | 当前平台标识；聚合 `search`、`discover` 和 `playlistList` 时省略 |
| `params.type` | string | 搜索分类标识，仅调用 `search` 时传入 |
| `params.query` | string | 搜索关键词，仅搜索方法使用 |
| `params.id` | string | 资源标识，具体含义由方法定义 |
| `params.identifiers` | object | 可选，歌曲的补充资源标识，仅传给 `resolve` 和 `lyrics` |
| `params.pageSize` | number | 搜索、歌单列表、歌单详情和榜单详情必传的每页条数 |
| `params.cursor` | string | 可选分页游标，首次请求时省略 |
| `params.category` | string | 歌单分类标识，仅 `playlistList` 使用 |
| `params.quality` | string | 可选音质标识，仅播放解析使用 |

列表项必须包含非空字符串 `id` 和 `title`。字段 `provider` 指定资源所属平台，取值必须在当前插件的 `providers` 中声明。单平台请求省略该字段时沿用请求平台；聚合请求的每个资源必须显式返回真实 `provider`。不同平台相同的 `id` 是独立资源。播放、歌词及歌单、榜单详情始终使用资源所属平台进行调用。所有时间字段均以整数毫秒表示。返回对象应能序列化为 JSON。只有 `resolve` 识别下文的 `error` 对象，其他方法调用失败时应抛出异常或拒绝 Promise。

### `search(ctx, params)` · 分类搜索

客户端按平台的 `searchTypes` 声明顺序展示分类。每次调用传入一个 `type` 和搜索关键词 `query`，插件返回该分类的 `items`。多个分类时，客户端将各分类的首页结果汇总到“综合”页，无需声明或处理额外的分类。

#### 分类声明

`manifest.providers[].searchTypes` 为可选的非空数组。省略时默认为 `[{ type: 'song', paginated: true }]`。

```js
searchTypes: [
  { type: 'song', paginated: true },
  { type: 'artist', paginated: false, fromSongs: true },
  { type: 'album', paginated: false, fromSongs: true },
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
| `fromSongs` | boolean | 默认 `false`。仅限内置 `artist`、`album`，启用时必须同时声明 `song` 并将分组分类的 `paginated` 设为 `false` |

启用 `fromSongs` 后，客户端复用同一搜索入口已加载的单曲，不对该分类调用 `search`。歌手按 `artists` 中的名称分组，专辑按专辑名和歌手组合分组，封面取组内歌曲的可用封面。单曲翻页后分组同步更新，点击分组可查看对应的已加载歌曲。聚合入口需单独声明该选项。

提供独立歌手或专辑搜索的插件省略 `fromSongs`，按对应 `type` 返回结果。可用 `paginated: true` 和 `nextCursor` 分页，也可用 `paginated: false` 一次返回。

内置分类为 `song`（单曲）、`playlist`（歌单）、`artist`（歌手）和 `album`（专辑）。自定义分类的 `kind` 可选上述四种类型或 `item`。客户端按 `kind` 处理结果。歌曲和歌单分别使用播放解析和歌单详情能力。由插件独立返回的歌手、专辑和通用条目仅展示 `title`、可选的 `subtitle` 和 `cover`。

各分类独立分页。后续请求保持 `provider`、`type` 和 `query` 不变，仅传入该分类上一页返回的游标，详见[分页规则](#分页规则)。

聚合搜索请求为 `{ type: 'song', query: '测试', pageSize: 20 }`。插件应搜索所有支持该分类的平台，并将资源合并在同一 `items` 数组中，保留各自真实平台标识。分页游标由插件维护各平台的独立进度，已结束的平台无需再次请求。某个平台失败时应尽可能返回其他平台的有效结果，并保留失败平台的进度供后续分页重试；全部失败时报告调用失败。聚合页面的大小可能随各平台的结果变化，不确定总数时省略 `totalEstimate`。

#### 单曲（支持分页）

```js
// 请求
{ provider: 'tone', type: 'song', query: '440', pageSize: 20 }

// 响应
{
  items: [{
    id: 'a4', title: '440 Hz', artists: ['测试音'],
    album: '音高练习', durationMs: 5000, qualities: ['wav']
  }]
}
```

歌曲可选字段包括歌手数组 `artists`、专辑名称 `album`、封面地址 `cover`、时长 `durationMs`（0 至 2147483647） 和音质数组 `qualities`。`artists` 和 `qualities` 的元素均须为非空字符串。客户端将歌曲的 `id` 传给 `resolve` 和 `lyrics`。

#### 歌单（不分页）

```js
// 请求
{ provider: 'tone', type: 'playlist', query: '音高', pageSize: 20 }

// 响应
{ items: [{ id: 'demo', title: '音高练习', trackCount: 1 }] }
```

歌单可选字段包括副标题 `subtitle`、封面地址 `cover` 和歌曲总数 `trackCount`。总数必须为非负整数，未知时省略。

#### 自定义分类（歌曲列表）

```js
// 请求
{ provider: 'tone', type: 'practice', query: '440', pageSize: 20 }

// 响应
{ items: [{ id: 'a4', title: '440 Hz', artists: ['测试音'] }] }
```

### 歌曲的补充资源标识

搜索、歌单详情和榜单详情返回的歌曲可以附带 `identifiers`。主标识 `id` 仍然必填，继续用于歌曲去重和缓存。各平台自行约定补充字段，键和值都必须是非空字符串，键不能为 `__proto__`。数字编号也请使用字符串，避免丢失精度或前导零。

```js
{ provider: 'tone', id: 'mid001', title: '示例',
  identifiers: { songId: '00123', songMid: 'mid001', mediaMid: 'media002' } }
```

App 保存这些标识，并在播放、切换音质、下载和获取歌词时传给实际调用的插件，包括跨插件调用。仅放入公开的资源标识，不要包含凭据。未提供或对象为空时省略该参数。插件可用 `params.identifiers?.songMid ?? params.id` 兼容旧歌曲，App 不推算缺失的标识。

### `resolve(ctx, params)` · 解析播放地址

根据歌曲 `id` 和可选的 `quality` 返回音频直链。播放、切换音质和下载共用此方法。

```js
// 请求
{ provider: 'tone', id: 'a4', quality: 'wav' }

// 响应
{ url: 'https://example.org/tone.wav' }
```

成功时返回 `url`，可附加字符串请求头对象 `headers`。需要客户端处理音频字节时，可以声明 `audio.transform` 能力并返回 `stream`。失败时返回错误对象，例如 `{ error: { code: 'NOT_FOUND' } }`。

```js
{ url: 'https://example.org/encrypted.audio', stream: {
  contentLength: 123456, contentType: 'audio/flac', info: { key: 'example' }
} }
```

分块处理要求歌曲所属平台声明 `audio.transform`。`contentLength` 是正整数总字节数，`contentType` 必须匹配 `^audio/[a-zA-Z0-9.+-]+$`，`info` 必须是对象。

App 按播放器所需的字节范围请求 `url`。源站须支持正确的 HTTP Range。每批数据独立调用 `transformAudio(ctx, { provider, info, offset, data })`，其中 `offset` 是原文件字节偏移，`data` 是 Base64 字符串。返回 `{ data }`，解码后的结果必须和输入等长。插件根据偏移处理数据，不能依赖前一次调用的 JS 状态。播放、拖动、下载共用此能力。

对于支持的 HLS 音频流，可使用以下专用声明。播放、拖动和下载共用本地代理，无需声明 `audio.transform`。

```js
{ url: 'https://example.org/audio/playlist.m3u8', stream: {
  type: 'apple-hls', adamId: '123456', keyUrl: 'https://example.org/plugin/music/key', codec: 'alac'
} }
```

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

每行必须包含整数 `startTimeMs`。正文取自 `text`，缺失或为空时拼接 `words` 中的文字，仍为空则跳过该行。响应顶层的整数 `offsetMs` 会加到行和字的时间上，正值延后，负值提前，结果最低为零。以下为包含翻译、罗马音和逐字时间的单行示例。

`words` 可选。逐字歌词的每个字或词使用相对于歌曲起点的毫秒时间，按顺序拼接 `words` 的 `text` 应与该行歌词的 `text` 一致（包括词间空格）。每项提供 `text` 和 `startTimeMs`，可附加 `endTimeMs` 或 `durationMs`，前者优先。缺少逐字时间或拼接结果与去除首尾空白的行正文不一致时，按行显示。

```js
{
  startTimeMs: 1000, text: '你好', translation: 'Hello', romanization: 'Ni hao',
  words: [
    { text: '你', startTimeMs: 1000, endTimeMs: 1300 },
    { text: '好', startTimeMs: 1300, endTimeMs: 1700 }
  ]
}
```

### `discover(ctx, params)` · 获取发现页面

根据当前平台返回发现页面的完整数据树，不分页。`sections` 是有序分区数组，分区和内部分类可包含子分类或资源节点。协议允许嵌套和混合资源，当前首页只提取歌单和榜单。首页歌曲来自 `rankDetail`，不会直接展示 `discover` 中的 `song` 节点。

聚合发现请求为 `{}`。插件汇总所有声明 `discover` 的平台的发现数据，确保同层分区、分类标识唯一，每个资源节点都包含真实 `provider`。部分平台失败时保留其他平台的有效分区；全部失败时报告调用失败。

发现页内容数量建议每个平台提供约 12 个推荐歌单、12 个排行榜和 12 首榜单歌曲。具体数量由插件根据平台数据自行决定，以上仅供参考，不是协议的必填数量或上限。榜单歌曲可通过 `rankDetail` 获取；其分页数量同样不受此建议限制。

#### 发现页布局约定

为呈现“分类、歌单、榜单切换与歌曲”的布局，发现页使用以下分区约定（沿用现有数据树，无需新增方法）：

- `recommend`：歌单分区。缺少此分区时取第一个含歌单的分区。只有直接子节点全部为分类时才显示分类栏，默认选中第一项，建议命名“热门”。每项递归汇总其下的歌单。若直接子节点中混入资源，则合并展示该分区的歌单，不调用 `playlistList`。
- `charts`：建议的榜单分区标识。客户端从所有分区递归提取榜单，以首个含榜单的分区标题作为栏标题。榜单以可展开的切换栏展示，默认选中第一个榜单，通过 `rankDetail` 加载歌曲。切换榜单重新加载；有 `nextCursor` 时可继续加载，歌曲可直接播放，支持播放当前已加载的全部歌曲。
- 聚合请求中，`recommend` 的分类按顺序组织为：`hot`（热门）、`platform-<provider>`（各真实平台）。热门内容由插件混合各平台资源，每个资源须带真实 `provider`。平台分类只包含该平台歌单。分类栏影响歌单列表；榜单栏跟随左上角的平台选择，聚合时展示各平台榜单，平台标识和名称由客户端显示。`charts` 可返回平铺或分组的榜单，客户端按所属平台与 ID 去重。
- 单平台请求中，`recommend` 分类使用该平台的实际歌单标签；`charts` 返回该平台的榜单，可沿用内部榜单分组，客户端将榜单展开成切换项。左上角切换平台时重新读取该平台发现数据。
- 歌单提供“查看全部”入口。声明 `playlist.list` 能力后，客户端调用 `playlistList` 从第一页查询当前分类，并按游标继续加载；聚合热门要求聚合入口声明该能力，请求省略 `provider`。聚合中的平台分类检查真实平台的能力，以真实 `provider` 和 `category: 'hot'` 查询。首页支持分页时会先查询当前分类第一页，“查看全部”继承已加载歌单与游标，再继续请求下一页。旧插件未声明此能力时仍展示已有发现数据。

聚合结构示例：

```js
{ sections: [
  { id: 'recommend', title: '热门歌单', children: [
    { id: 'hot', title: '热门', children: [
      { kind: 'playlist', provider: 'tone', id: 'demo', title: '练习歌单' }
    ] },
    { id: 'platform-tone', title: '测试平台', children: [
      { kind: 'playlist', provider: 'tone', id: 'demo', title: '练习歌单' }
    ] }
  ] },
  { id: 'charts', title: '热门榜单', children: [
    { id: 'hot', title: '热门', children: [
      { kind: 'rank', provider: 'tone', id: 'top', title: '流行榜' }
    ] },
    { id: 'platform-tone', title: '测试平台', children: [
      { kind: 'rank', provider: 'tone', id: 'top', title: '流行榜' }
    ] }
  ] }
] }
```

```js
// 请求
{ provider: 'tone' }

// 响应
{
  sections: [
    {
      id: 'recommend', title: '推荐歌单', children: [
        {
          id: 'hot', title: '热门', children: [
            { kind: 'playlist', id: 'demo', title: '音高练习', trackCount: 1 }
          ]
        }
      ]
    },
    {
      id: 'charts', title: '排行榜', children: [
        { kind: 'rank', id: 'top', title: '测试榜' }
      ]
    },
    {
      id: 'songs', title: '推荐歌曲', children: [
        { kind: 'song', id: 'a4', title: '440 Hz', artists: ['测试音'] }
      ]
    }
  ]
}
```

分区和分类对象须包含非空字符串 `id`、`title` 以及数组 `children`，同层分类标识唯一。`sections` 中只能放分区。分类可以继续嵌套，数据树最多支持 16 层嵌套。只有上述歌单分区的直接子分类生成切换项。

资源节点不能包含 `children`，须声明 `kind`，并包含对应资源的 `id`、`title`。单平台请求省略资源的 `provider` 时沿用当前平台，聚合请求必须显式指定。资源节点的字段与搜索结果一致。

| `kind` | 展示及操作 |
|---|---|
| `song` | 通过数据校验，当前首页不直接展示 |
| `playlist` | 歌单卡片，打开后调用 `playlistDetail` |
| `rank` | 榜单切换项，选中后调用 `rankDetail` 展示歌曲 |

没有发现内容时返回 `{ sections: [] }`。歌单和榜单的完整歌曲列表由对应详情方法按需加载，详情支持分页。

### `playlistList(ctx, params)` · 分页查询全部歌单

平台和聚合入口分别声明 `playlist.list` 能力并导出 `playlistList`。`category` 为 `recommend` 下分类的 `id`，普通分类原样传递。`platform-` 前缀保留给聚合平台分类，客户端会将这种分类的 `category` 改为 `hot`，单平台自定义分类应避免使用此前缀。`cursor` 为不透明字符串，首次请求省略，后续传入上次的 `nextCursor`。查询平台或分类改变时从第一页开始。

```js
// 单平台分类，随后翻页
{ provider: 'tone', category: 'practice', pageSize: 12 }
{ provider: 'tone', category: 'practice', pageSize: 12, cursor: '2' }
// 聚合热门，provider 省略
{ category: 'hot', pageSize: 12 }
// 响应；没有下一页时省略 nextCursor
{ items: [{ id: 'demo', provider: 'tone', title: '练习歌单' }], nextCursor: '2' }
```

资源字段沿用歌单搜索结果，聚合结果必须包含真实 `provider`。所属平台需支持 `playlist.detail`。客户端按平台与资源 ID 去重，追加显示；失败重试同一游标，不能跳过失败页。游标必须推进，结束时省略 `nextCursor`，允许空页携带后续游标。

聚合游标由插件维护各平台独立进度，并绑定分类：已结束的平台不再请求；部分平台失败时返回成功平台的数据，保留失败平台进度；全部失败时抛出错误供重试。不得用搜索关键词代替分类查询，也不得在客户端对同一份发现预览切片来模拟分页。

### `playlistDetail(ctx, params)` · 获取歌单歌曲

根据歌单 `id` 返回歌曲列表，支持 `cursor` 分页。歌单标识来自 `search`、`discover` 或 `playlistList` 返回的歌单资源。

```js
// 请求
{ provider: 'tone', id: 'demo', pageSize: 20 }

// 响应
{
  items: [{
    id: 'a4', title: '440 Hz', artists: ['测试音'],
    album: '音高练习', durationMs: 5000, qualities: ['wav']
  }]
}
```

### `rankDetail(ctx, params)` · 获取榜单歌曲

根据榜单 `id` 返回歌曲列表，支持 `cursor` 分页。榜单标识来自 `discover` 返回的榜单资源。

```js
// 请求
{ provider: 'tone', id: 'top', pageSize: 20 }

// 响应
{
  items: [{
    id: 'a4', title: '440 Hz', artists: ['测试音'],
    album: '音高练习', durationMs: 5000, qualities: ['wav']
  }]
}
```

## 分页规则

搜索、歌单详情和榜单详情的 `params.pageSize` 在 PC 和平板为 30，在手机和未知设备为 20。歌单列表分别为 18 和 12。每次请求都必须传入正整数，续页保持不变。上游固定分页时以实际返回为准，客户端始终按 `nextCursor` 续页。

支持分页的方法在首个请求中不接收 `cursor`。存在下一页时，插件返回非空字符串 `nextCursor`，不得与本次请求的 `cursor` 相同，否则整页校验失败。客户端在下一次调用时将其作为 `cursor` 原样传入。末页省略 `nextCursor`，无结果时返回 `{ items: [] }`。搜索结果可通过 `totalEstimate` 提供预计总数。

```js
// 第一次请求
{ provider: 'tone', type: 'song', query: '测试', pageSize: 20 }
// 第一页响应
{ items: [{ id: '1', title: '测试一' }], nextCursor: '2', totalEstimate: 2 }

// 第二页请求
{ provider: 'tone', type: 'song', query: '测试', pageSize: 20, cursor: '2' }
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

请求头名称只允许英文字母、数字、短横线和下划线，值不能含回车或换行。禁止设置 `Host`、`Connection`、`Content-Length`、`Transfer-Encoding`、`Upgrade` 和 `Proxy-Authorization`，不区分大小写。

HTTP 错误状态也会返回响应对象，请检查 `status`。同名响应头的多个值用逗号和空格连接。响应体 `body` 默认为文本，JSON 内容由插件解析。读取二进制时指定 `responseType: 'base64'`，响应体返回 Base64 字符串。请求不自动跟随重定向。网络错误会导致 Promise 被拒绝。

## 运行限制

- 所有插件和适配器统一使用系统 WebView 的独立 Worker，无需声明 `runtime`。插件必须为自包含 ES 模块，不能访问页面 DOM 或 Node.js。可以使用定时器、TextEncoder 和 WebAssembly，具体能力取决于系统内核。网络请求必须使用 `ctx.request`，页面内容安全策略禁止直接连接。
- 网络请求、插件更新、封面和音频地址使用 HTTPS，不能含用户信息或片段。本机调试允许通过 HTTP 访问 `localhost`、`127.0.0.1` 和 `[::1]`。
- 每次方法调用总超时为 15 秒。单平台最多发起 16 次请求，串行执行。聚合最多发起 128 次请求，每批最多并发 16 次。聚合搜索单次请求超时为 10 秒，聚合发现和聚合歌单列表均为 3 秒。
- 模块初始化和每步脚本执行各限 5 秒。内存由系统 WebView 管理，没有独立的插件内存硬上限。只导入可信来源的脚本。
- 插件文件、JS 每次向客户端输出的 JSON（包括外层包装）及单次文本响应体各限 4 MiB。`responseType: 'base64'` 时，编码前的响应体上限为 3 MiB 减 1 KiB。
- 插件文件内容对持有者可见。包含私人凭证的文件不应公开分发。
