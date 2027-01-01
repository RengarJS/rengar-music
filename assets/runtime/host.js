;(() => {
  const random = globalThis.__random;
  delete globalThis.__random;
  globalThis.crypto = {
    getRandomValues(array) {
      if (!ArrayBuffer.isView(array) || array instanceof DataView ||
          array instanceof Float32Array || array instanceof Float64Array ||
          array.byteLength > 65536) throw new TypeError('Invalid random buffer');
      new Uint8Array(array.buffer, array.byteOffset, array.byteLength)
        .set(new Uint8Array(random(array.byteLength)));
      return array;
    }
  };
  globalThis.self = globalThis;
  globalThis.console = {log(){}, error(){}, warn(){}, debug(){}, info(){}};
  globalThis.fetch = async () => { throw new Error('Use ctx.request'); };
  const timers = new Map();
  const now = Date.now;
  let next = 0, reply;
  const schedule = repeat => (fn, delay = 0, ...args) => {
    if (typeof fn !== 'function') throw TypeError('Expected callback');
    const ms = Math.max(0, Number(delay) || 0);
    timers.set(++next, {fn, args, repeat, ms, due: now() + ms});
    return next;
  };
  globalThis.setTimeout = schedule(false);
  globalThis.setInterval = schedule(true);
  globalThis.clearTimeout = globalThis.clearInterval = id => timers.delete(id);
  globalThis.postMessage = value => { reply = value; };
  globalThis.__tick = data => {
    if (data !== null) globalThis.onmessage({data});
    const at = now();
    for (const [id, timer] of [...timers]) {
      if (timer.due > at || !timers.has(id)) continue;
      if (timer.repeat) timer.due = at + timer.ms;
      else timers.delete(id);
      timer.fn(...timer.args);
    }
  };
  globalThis.__take = () => {
    if (reply !== undefined) {
      const out = reply;
      reply = undefined;
      return out;
    }
    let wait = 100;
    for (const timer of timers.values()) wait = Math.min(wait, timer.due - now());
    return String(Math.max(0, Math.ceil(wait)));
  };
})();
