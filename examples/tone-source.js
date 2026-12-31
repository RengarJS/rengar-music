// 虚构的第三方脚本，需先安装 examples/adapter.js。地址仅用于演示。
module.exports = {
  id: 'example.tone.source',
  name: 'Tone 示例音源',
  version: '2.0.0',
  url(key) {
    return 'https://example.org/' + encodeURIComponent(key) + '.wav'
  }
}
