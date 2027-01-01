# QuickJS-NG

Pinned upstream [56499f410f593162fe2b64c782ca684fe0a3617d](https://github.com/quickjs-ng/quickjs/tree/56499f410f593162fe2b64c782ca684fe0a3617d).
This is a development snapshot after 0.19.0. Its optional WebAssembly interpreter
is enabled by the Dart native build hook. No JIT, CLI modules or filesystem
module loader are installed.

To reproduce, use a clean LF checkout of that revision, build qjs and run
`qjs amalgam.js quickjs-amalgam.c` in the upstream root. Copy the generated
file, quickjs.h and LICENSE here. Keep bridge.c local to this project.

The compatibility bundle in assets/runtime/web.js is a subset of the project's
previous assets/ceru/polyfills.js (parent of 343acad). It retains Browserify
modules 1 (abort-controller), 221 (text-encoding), 235 (whatwg-url), their
dependencies and a small entry point. host.js implements task scheduling and
the restricted host API. No user plugin or service key is bundled.
