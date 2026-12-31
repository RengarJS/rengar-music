// 演示 CommonJS 播放接口如何与平台数据中的 tx 标识对应。
export default {
  manifest: {
    apiVersion: 1,
    kind: 'adapter',
    id: 'example.tone.adapter',
    name: 'Tone 协议适配器',
    version: '2.0.0'
  },

  adapt(source) {
    const module = { exports: {} }
    new Function('module', source)(module)
    const api = module.exports
    if (typeof api.url !== 'function') {
      throw new Error('不支持的 Tone 脚本')
    }
    return {
      manifest: {
        apiVersion: 1,
        id: api.id,
        name: api.name,
        version: api.version,
        updateUrl: api.updateUrl,
        providers: [{
          id: 'tx', name: 'QQ音乐', capabilities: ['music.resolve']
        }]
      },
      async resolve(ctx, { id }) {
        return { url: await api.url(id, ctx.request) }
      }
    }
  }
}
