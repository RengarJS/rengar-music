// 演示第三方脚本以 CommonJS 导出单曲查询和地址解析方法。
export default {
  manifest: {
    apiVersion: 1,
    kind: 'adapter',
    id: 'example.tone.adapter',
    name: 'Tone 协议适配器',
    version: '1.0.0'
  },

  adapt(source) {
    const module = { exports: {} }
    new Function('module', source)(module)
    const api = module.exports
    if (typeof api.lookup !== 'function' || typeof api.url !== 'function') {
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
          id: 'tone', name: 'Tone', capabilities: ['search', 'music.resolve']
        }]
      },
      async search(ctx, { query }) {
        const songs = await api.lookup(query, ctx.request)
        return { items: songs.map(song => ({ id: song.key, title: song.label })) }
      },
      async resolve(ctx, { id }) {
        return { url: await api.url(id, ctx.request) }
      }
    }
  }
}
