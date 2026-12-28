// 虚构的第三方脚本，需先安装 examples/adapter.js。地址仅用于演示。
module.exports = {
  id: 'example.tone.source',
  name: 'Tone 示例音源',
  version: '1.0.0',
  lookup(query) {
    return [{ key: 'a4', label: query }]
  },
  url(key) {
    return 'https://example.org/' + key + '.wav'
  }
}
