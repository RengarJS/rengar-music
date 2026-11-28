const abort = require('abort-controller/dist/abort-controller.js');
const encoding = require('text-encoding');
globalThis.TextEncoder = encoding.TextEncoder;
globalThis.TextDecoder = encoding.TextDecoder;
const url = require('whatwg-url');
const compression = require('pako');
const crypto = require('crypto-browserify');
const { Buffer } = require('buffer');
globalThis.Buffer = Buffer;
globalThis.URL = url.URL;
globalThis.URLSearchParams = url.URLSearchParams;
globalThis.AbortController = abort.AbortController;
if (!abort.AbortSignal.prototype.throwIfAborted) abort.AbortSignal.prototype.throwIfAborted = function() { if (this.aborted) throw new Error('Operation aborted'); };
globalThis.TextEncoder = encoding.TextEncoder;
globalThis.TextDecoder = encoding.TextDecoder;
const inflate = (data, cb) => { try { cb(null, Buffer.from(compression.inflate(data))); } catch (e) { cb(e); } };
const modules = {
  '@ceru/crypto': crypto,
  '@ceru/compression': { inflate, unzipSync: (data) => Buffer.from(compression.ungzip(data)) },
  '@ceru/encoding': { decode: (data, codec) => new encoding.TextDecoder(codec).decode(data) },
};
globalThis.__ceruRequire = name => { if (!(name in modules)) throw new Error('Unsupported host module: ' + name); return modules[name]; };
