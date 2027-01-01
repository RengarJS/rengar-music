#ifdef _WIN32
#define _CRT_RAND_S
#include <windows.h>
#define API __declspec(dllexport)
#else
#include <time.h>
#define API __attribute__((visibility("default"))) __attribute__((used))
#endif
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include "quickjs.h"

// Owned by a single Dart isolate. Never install the CLI's std/os modules or
// filesystem module loader. The only importable module is the supplied plugin.
typedef struct {
    JSRuntime *rt;
    JSContext *ctx;
    JSValue ready;
    int64_t deadline;
    const char *reply;
} Worker;

static int64_t now_ms(void) {
#ifdef _WIN32
    return (int64_t)GetTickCount64();
#else
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
#endif
}

static int expired(JSContext *ctx, void *opaque) {
    return now_ms() >= ((Worker *)opaque)->deadline;
}

static JSValue random_bytes(JSContext *ctx, JSValueConst self, int argc, JSValueConst *argv) {
    uint32_t n;
    if (!argc || JS_ToUint32(ctx, &n, argv[0]) || n > 65536)
        return JS_ThrowRangeError(ctx, "invalid byte count");
    uint8_t *bytes = js_malloc(ctx, n ? n : 1);
    if (!bytes) return JS_EXCEPTION;
    int ok = 1;
#ifdef _WIN32
    for (uint32_t i = 0; i < n; i += 4) {
        unsigned int word;
        if (rand_s(&word)) { ok = 0; break; }
        memcpy(bytes + i, &word, n - i < 4 ? n - i : 4);
    }
#elif defined(__APPLE__) || defined(__ANDROID__)
    arc4random_buf(bytes, n);
#else
    FILE *f = fopen("/dev/urandom", "rb");
    ok = f && fread(bytes, 1, n, f) == n;
    if (f) fclose(f);
#endif
    JSValue result = ok ? JS_NewArrayBufferCopy(ctx, bytes, n)
                        : JS_ThrowInternalError(ctx, "random unavailable");
    js_free(ctx, bytes);
    return result;
}

API void rengar_js_close(Worker *w) {
    if (!w) return;
    if (w->ctx) {
        JS_UpdateStackTop(w->rt);
        if (w->reply) JS_FreeCString(w->ctx, w->reply);
        JS_FreeValue(w->ctx, w->ready);
        JS_FreeContext(w->ctx);
    }
    if (w->rt) JS_FreeRuntime(w->rt);
    free(w);
}

API Worker *rengar_js_open(const char *shim, const char *script, const char *host) {
    Worker *w = calloc(1, sizeof(*w));
    if (!w) return NULL;
    w->deadline = now_ms() + 5000;
    w->ready = JS_UNDEFINED;
    w->rt = JS_NewRuntime();
    if (!w->rt) goto fail;
    JS_SetMemoryLimit(w->rt, 96u << 20);
    JS_SetMaxStackSize(w->rt, 512u << 10);
    JS_SetCanBlock(w->rt, false);
    JS_SetInterruptHandler(w->rt, expired, w);
    w->ctx = JS_NewContext(w->rt);
    if (!w->ctx) goto fail;
    JSContext *ctx = w->ctx;
    JSValue global = JS_GetGlobalObject(ctx);
    JS_SetPropertyStr(ctx, global, "__random", JS_NewCFunction(ctx, random_bytes, "__random", 1));
    JS_FreeValue(ctx, global);
    JSValue init = JS_Eval(ctx, shim, strlen(shim), "compat", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(init)) goto fail;
    JS_FreeValue(ctx, init);
    // Compile first. Importing from the host evaluates the module exactly once.
    JSValue mod = JS_Eval(ctx, script, strlen(script), "plugin", JS_EVAL_TYPE_MODULE | JS_EVAL_FLAG_COMPILE_ONLY);
    if (JS_IsException(mod)) goto fail;
    w->ready = JS_Eval(ctx, host, strlen(host), "host", JS_EVAL_TYPE_MODULE);
    JS_FreeValue(ctx, mod);
    if (JS_IsException(w->ready)) goto fail;
    return w;
fail:
    rengar_js_close(w);
    return NULL;
}

// A null message advances pending jobs/timers without extending the deadline.
// Returned text stays valid until the next step or close.
API const char *rengar_js_step(Worker *w, const char *message) {
    JSContext *ctx = w->ctx;
    JS_UpdateStackTop(w->rt);
    if (w->reply) JS_FreeCString(ctx, w->reply);
    w->reply = NULL;
    if (message) w->deadline = now_ms() + 5000;
    if (expired(ctx, w)) return NULL;
    JSValue global = JS_GetGlobalObject(ctx);
    JSValue tick = JS_GetPropertyStr(ctx, global, "__tick");
    JS_FreeValue(ctx, global);
    JSValue arg = message ? JS_ParseJSON(ctx, message, strlen(message), "input") : JS_NULL;
    JSValue value = JS_Call(ctx, tick, JS_UNDEFINED, 1, &arg);
    JS_FreeValue(ctx, arg);
    JS_FreeValue(ctx, tick);
    if (JS_IsException(value)) return NULL;
    JS_FreeValue(ctx, value);
    JSContext *job;
    int result;
    while ((result = JS_ExecutePendingJob(w->rt, &job)) > 0) {
        if (expired(ctx, w)) return NULL;
    }
    if (result < 0 || JS_PromiseState(ctx, w->ready) == JS_PROMISE_REJECTED) return NULL;
    const char *take = "globalThis.__take()";
    value = JS_Eval(ctx, take, strlen(take), "reply", JS_EVAL_TYPE_GLOBAL);
    if (!JS_IsString(value)) { JS_FreeValue(ctx, value); return NULL; }
    size_t size = 0;
    w->reply = JS_ToCStringLen(ctx, &size, value);
    JS_FreeValue(ctx, value);
    return size <= (4u << 20) ? w->reply : NULL;
}

