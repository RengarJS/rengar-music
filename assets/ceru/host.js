// The host exposes the capabilities used by search and playback providers.
// Plugin output and credentials are intentionally not logged.
var console = {log(){}, info(){}, warn(){}, error(){}, debug(){}};
var exports = {};
var __audioTransforms = Object.create(null);
var __audioTransform = null;
var __providers = Object.create(null);
var __noop = () => () => {};
var __checkingUpdate = false;
var __updateRequest = null;
var __updatePending = new Set();
var __updateRequestCount = 0;
var __updateFailed = false;
function __operation() {
  return {id: 'search-' + Date.now(), deadlineAt: Date.now() + 30000,
    signal: new AbortController().signal, userIntent: 'user'};
}
async function __http(request) {
  const binary = request.responseType === 'arraybuffer';
  const result = await sendMessage('ceruHttp', JSON.stringify({
    binary,
    url: request.url, method: request.method || 'GET', headers: request.headers || {},
    body: request.body == null ? null : String(request.body),
    timeoutMs: Math.min(Number(request.timeoutMs) || 15000, 20000)
  }));
  if (!result || result.error) throw new Error(result && result.error || '网络请求失败');
  if (binary) result.body = __decodeBytes(result.body).buffer;
  return result;
}
function __client(options = {}) {
  return {
    async request(address, input = {}) {
      const url = new URL(address, options.baseURL);
      // Update checks run separately at startup or on request. Plugins may
      // also start one during every activation; finish those without a request.
      if (!__checkingUpdate && url.pathname.endsWith('/script')) {
        return {status: 204, headers: {}, data: {}};
      }
      for (const [key, value] of Object.entries(input.query || {})) {
        url.searchParams.delete(key);
        for (const item of Array.isArray(value) ? value : [value]) if (item != null) url.searchParams.append(key, String(item));
      }
      const pending = __http({url: url.href, method: input.method || 'GET', headers: {...options.headers, ...input.headers}, body: input.json !== undefined ? JSON.stringify(input.json) : input.body, timeoutMs: input.timeoutMs, responseType: input.responseType ?? options.responseType});
      if (__checkingUpdate) { __updateRequestCount++; __updatePending.add(pending); }
      let response;
      try { response = await pending; }
      catch (error) { if (__checkingUpdate) __updateFailed = true; throw error; }
      finally { __updatePending.delete(pending); }
      if (__checkingUpdate && (response.status < 200 || response.status >= 300)) __updateFailed = true;
      let data = response.body;
      if (typeof data === 'string') { try { data = JSON.parse(data); } catch (_) {} }
      if (input.throwHttpErrors !== false && (response.status < 200 || response.status >= 300)) throw new Error('HTTP ' + response.status);
      return {status: response.status, headers: response.headers, data};
    },
    async get(address, input) { return (await this.request(address, {...input, method:'GET'})).data; },
    async post(address, input) { return (await this.request(address, {...input, method:'POST'})).data; }
  };
}
async function __startPlugin(checkingUpdate = false) {
  __checkingUpdate = checkingUpdate;
  const manifest = exports.manifest;
  const ctx = {
    config: {get: async () => manifest.config || {}},
    plugin: {id: manifest.id, version: manifest.version, manifest},
    permissions: {query: async () => ({status:'granted'}), request: async () => ({status:'granted'})},
    http: {request: __http, create: __client},
    providers: {register: (id, impl) => { __providers[id] = impl; return () => delete __providers[id]; }},
    effects: {add: () => {}},
    actions: {register: __noop}, lyricConverters: {register: __noop}, playlistImporters: {register: __noop},
    // Registration must not prevent unrelated capabilities from loading.
    streams: {registerTransform: (id, impl) => {
      if (typeof id !== 'string' || !id || !impl || typeof impl.create !== 'function' || __audioTransforms[id]) throw new Error('音频处理器注册无效');
      __audioTransforms[id] = impl;
      return () => delete __audioTransforms[id];
    }},
    // Service registration alone must not block this plugin's own providers.
    // Cross-plugin invocation is not available in this host.
    services: {register: __noop},
    plugins: {
      use: async () => { throw new Error('当前版本不支持插件间服务调用'); },
      list: async () => [],
      on: __noop,
    },
    log: console,
    ui: {toast: async () => {}, pluginUpdate: {request: async (update) => { if (__checkingUpdate) __updateRequest = update; }}, playlistImport: {open: async () => {}}},
    playback: {failure: (error) => ({ok: false, error})}
  };
  await exports.activate(ctx);
  return Object.keys(__providers);
}
async function __checkUpdate() {
  while (__updatePending.size) {
    await Promise.allSettled(Array.from(__updatePending));
    await Promise.resolve();
  }
  return {update: __updateRequest, requested: __updateRequestCount > 0, failed: __updateFailed};
}
async function __search(providerId, query, cursor) {
  const provider = __providers[providerId];
  if (!provider || !provider.tracks || typeof provider.tracks.search !== 'function') throw new Error('该平台不支持搜索');
  return await provider.tracks.search({query, limit: 20, ...(cursor == null ? {} : {cursor})}, __operation());
}

async function __playlistSearch(providerId, query, cursor) {
  const provider = __providers[providerId];
  if (!provider || typeof provider.playlists?.search !== 'function') return {items: []};
  return await provider.playlists.search({query, limit: 20, ...(cursor == null ? {} : {cursor})}, __operation());
}

async function __resolve(providerId, resource, quality) {
  const provider = __providers[providerId];
  if (!provider || !provider.tracks || typeof provider.tracks.resolve !== 'function') throw new Error('该平台不支持播放');
  const result = await provider.tracks.resolve(resource, quality == null ? undefined : quality, __operation());
  if (result?.stream == null) return result;
  return {...result, stream: {...result.stream, seekable: __audioTransforms[result.stream.transform]?.seekable === true}};
}

async function __lyrics(providerId, resource) {
  const provider = __providers[providerId];
  if (!provider || typeof provider.tracks?.lyrics !== 'function') throw new Error('该平台不支持歌词');
  return await provider.tracks.lyrics(resource, __operation());
}

async function __playlistCategories(providerId) {
  const provider = __providers[providerId];
  if (!provider || typeof provider.playlists?.categories !== 'function') throw new Error('该平台不支持歌单分类');
  return await provider.playlists.categories(__operation());
}
async function __playlistList(providerId, resource, cursor) {
  const provider = __providers[providerId];
  if (!provider || typeof provider.playlists?.list !== 'function') throw new Error('该平台不支持歌单列表');
  return await provider.playlists.list(resource, cursor || undefined, __operation());
}
async function __playlistGet(providerId, resource, cursor) {
  const provider = __providers[providerId];
  if (!provider || typeof provider.playlists?.get !== 'function') throw new Error('该平台不支持歌单详情');
  return await provider.playlists.get(resource, cursor || undefined, __operation());
}
async function __chartList(providerId) {
  const provider = __providers[providerId];
  if (!provider || typeof provider.charts?.list !== 'function') throw new Error('该平台不支持排行榜');
  return await provider.charts.list(__operation());
}
async function __chartTracks(providerId, resource, cursor) {
  const provider = __providers[providerId];
  if (!provider || typeof provider.charts?.getTracks !== 'function') throw new Error('该平台不支持榜单歌曲');
  return await provider.charts.getTracks(resource, cursor || undefined, __operation());
}

function __decodeBytes(encoded) {
  const raw = atob(encoded);
  const bytes = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
  return bytes;
}
async function __openAudioTransform(id, options) {
  const implementation = __audioTransforms[id];
  if (implementation?.seekable !== true) throw new Error('插件未注册音频处理器');
  if (__audioTransform) throw new Error('音频处理器已经启动');
  __audioTransform = await implementation.create({...options, signal:new AbortController().signal});
  if (!__audioTransform || typeof __audioTransform.transform !== 'function') throw new Error('音频处理器无效');
  return {ok:true};
}
async function __audioChunk(input) {
  const bytes = input == null
    ? (await __audioTransform.finish?.() ?? new Uint8Array())
    : await __audioTransform.transform(__decodeBytes(input));
  if (!(bytes instanceof Uint8Array)) throw new Error('音频处理器返回无效数据');
  let raw = '';
  for (let i = 0; i < bytes.length; i += 8192) raw += String.fromCharCode(...bytes.subarray(i, i + 8192));
  return btoa(raw);
}
