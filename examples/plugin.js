// Rengar Music v1. Replace the sample URL with an accessible audio file.
const song = {
  id: 'a4', provider: 'tone', title: '440 Hz', artists: ['测试音'], album: '音高练习',
  durationMs: 5000, qualities: ['wav']
}
const playlist = { id: 'demo', provider: 'tone', title: '音高练习', trackCount: 1 }
const page = items => ({ items })
const matches = (text, query) => text.toLowerCase().includes(query.toLowerCase())

export default {
  manifest: {
    apiVersion: 1,
    id: 'example.tone',
    name: '声音实验室',
    author: 'Example',
    version: '1.2.0',
    // 发布到线上后可声明稳定的更新地址，例如：
    // updateUrl: 'https://example.org/plugins/tone.js',
    providers: [{
      id: 'tone',
      name: '测试音',
      qualities: [{ id: 'wav', name: 'WAV' }],
      searchTypes: [
        { type: 'song', paginated: true },
        { type: 'artist', paginated: false, fromSongs: true },
        { type: 'album', paginated: false, fromSongs: true },
        { type: 'playlist', paginated: false },
        { type: 'practice', name: '练习曲', kind: 'song', paginated: false }
      ],
      capabilities: [
        'search', 'discover', 'playlist.list', 'playlist.detail',
        'rank.detail', 'music.resolve', 'lyrics.get'
      ]
    }],
    aggregate: {
      capabilities: ['search', 'discover', 'playlist.list'],
      searchTypes: [{ type: 'song' }, { type: 'playlist', paginated: false }]
    }
  },

  search(ctx, { type, query }) {
    if (type === 'playlist') return page(matches(playlist.title, query) ? [playlist] : [])
    return page(matches([song.title, ...song.artists, song.album].join(' '), query) ? [song] : [])
  },
  discover(ctx, { provider }) {
    const result = {
      sections: [
        {
          id: 'recommend', title: '热门歌单', children: [
            { id: 'hot', title: '热门', children: [{ kind: 'playlist', ...playlist }] },
            { id: 'practice', title: '练习', children: [{ kind: 'playlist', ...playlist }] }
          ]
        },
        {
          id: 'charts', title: '排行榜', children: [
            { kind: 'rank', id: 'top', provider: 'tone', title: '测试榜' }
          ]
        },
        {
          id: 'songs', title: '推荐歌曲', children: [{ kind: 'song', ...song }]
        }
      ]
    }
    if (provider === undefined) {
      for (const section of result.sections.slice(0, 2)) {
        const resources = section.id === 'recommend' ? section.children[0].children : section.children
        section.children = [
          { id: 'hot', title: '热门', children: resources },
          { id: 'platform-tone', title: '测试音', children: resources }
        ]
      }
    }
    return result
  },
  playlistList(ctx, { category = 'hot', cursor, pageSize }) {
    if (!Number.isSafeInteger(pageSize) || pageSize < 1) throw new Error('无效分页大小')
    if (!['hot', 'practice'].includes(category)) throw new Error('未知歌单分类')
    if (cursor === undefined) return { items: [playlist], nextCursor: '2' }
    if (cursor !== '2') throw new Error('无效游标')
    return { items: [{ ...playlist, id: 'demo-next', title: '更多练习' }] }
  },
  playlistDetail(ctx, { id }) {
    return page([playlist.id, 'demo-next'].includes(id) ? [song] : [])
  },
  rankDetail(ctx, { id }) {
    return page(id === 'top' ? [song] : [])
  },
  async resolve(ctx, { id, quality }) {
    if (id !== song.id) return { error: { code: 'NOT_FOUND' } }
    if (quality && !song.qualities.includes(quality)) return { error: { code: 'UNSUPPORTED' } }
    return { url: 'https://example.org/tone.wav' }
  },
  lyrics(ctx, { id }) {
    return { lines: id === song.id ? [
      { startTimeMs: 0, text: 'A4' },
      { startTimeMs: 2500, text: '440 Hz' }
    ] : [] }
  }
}
