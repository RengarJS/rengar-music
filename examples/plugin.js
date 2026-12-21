// Rengar Music v1. Replace the sample URL with an accessible audio file.
const song = {
  id: 'a4', title: '440 Hz', artists: ['测试音'], album: '音高练习',
  durationMs: 5000, qualities: ['wav']
}
const playlist = { id: 'demo', title: '音高练习', trackCount: 1 }
const page = items => ({ items })
const matches = (text, query) => text.toLowerCase().includes(query.toLowerCase())

export default {
  manifest: {
    apiVersion: 1,
    id: 'example.tone',
    name: '声音实验室',
    author: 'Example',
    version: '1.0.0',
    providers: [{
      id: 'tone',
      name: '测试音',
      qualities: ['wav'],
      searchTypes: [
        { type: 'song', paginated: true },
        { type: 'playlist', paginated: false },
        { type: 'practice', name: '练习曲', kind: 'song', paginated: false }
      ],
      capabilities: [
        'search', 'playlist.categories',
        'playlist.list', 'playlist.detail', 'rank.list',
        'rank.detail', 'music.resolve', 'lyrics.get'
      ]
    }]
  },

  search(ctx, { type, query }) {
    if (type === 'playlist') return page(matches(playlist.title, query) ? [playlist] : [])
    return page(matches([song.title, ...song.artists, song.album].join(' '), query) ? [song] : [])
  },
  playlistCategories() {
    return page([{ id: 'practice', title: '练习' }])
  },
  playlistList(ctx, { id }) {
    return page(['hot', 'practice'].includes(id) ? [playlist] : [])
  },
  playlistDetail(ctx, { id }) {
    return page(id === playlist.id ? [song] : [])
  },
  rankList() {
    return page([{ id: 'top', title: '测试榜' }])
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
