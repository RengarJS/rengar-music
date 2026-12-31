// 演示纯播放插件。发布前请接入你自己的合法音频服务。
export default {
  manifest: {
    apiVersion: 1,
    id: 'example.playback',
    name: '播放示例',
    version: '1.0.0',
    providers: [{
      id: 'tx',
      name: 'QQ音乐',
      capabilities: ['music.resolve'],
      qualities: [{id: 'standard', name: '标准', sourceId: '128k'}]
    }]
  },
  resolve(ctx, {provider, id, quality}) {
    if (provider !== 'tx' || (quality && quality !== 'standard')) {
      return {error: {code: 'UNSUPPORTED'}}
    }
    return {url: 'https://example.org/audio/' + encodeURIComponent(id)}
  }
}
