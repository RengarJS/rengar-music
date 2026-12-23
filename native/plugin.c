#include "quickjs.h"
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#define API __declspec(dllexport)
static int64_t now_ms(void) { return GetTickCount64(); }
#else
#include <time.h>
#define API __attribute__((visibility("default")))
static int64_t now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
#endif

typedef struct {
    JSContext *ctx;
    int64_t deadline;
    const char *result;
} Engine;

static int interrupted(JSRuntime *rt, void *opaque) {
    return now_ms() >= ((Engine *)opaque)->deadline;
}

static int drain(JSRuntime *rt, Engine *engine) {
    JSContext *ctx;
    while (JS_IsJobPending(rt)) {
        if (interrupted(rt, engine) || JS_ExecutePendingJob(rt, &ctx) < 0) return 0;
    }
    return 1;
}

API void rengar_close(Engine *engine) {
    JSRuntime *rt = JS_GetRuntime(engine->ctx);
    JS_UpdateStackTop(rt);
    if (engine->result) JS_FreeCString(engine->ctx, engine->result);
    JS_FreeContext(engine->ctx);
    JS_FreeRuntime(rt);
    free(engine);
}

// Only the ECMAScript core is linked. No filesystem or native module loader.
API Engine *rengar_open(const char *source) {
    JSRuntime *rt = JS_NewRuntime();
    if (!rt) return NULL;
    JS_SetMemoryLimit(rt, 48 * 1024 * 1024);
    JS_SetMaxStackSize(rt, 512 * 1024);
    JS_SetCanBlock(rt, false);
    Engine *engine = calloc(1, sizeof(Engine));
    if (!engine || !(engine->ctx = JS_NewContext(rt))) {
        JS_FreeRuntime(rt);
        free(engine);
        return NULL;
    }
    JSContext *ctx = engine->ctx;
    JS_SetInterruptHandler(rt, interrupted, engine);
    engine->deadline = now_ms() + 1000;
    JSValue module = JS_Eval(ctx, source, strlen(source), "plugin.js",
                            JS_EVAL_TYPE_MODULE | JS_EVAL_FLAG_COMPILE_ONLY);
    if (JS_IsException(module)) goto fail;
    JSModuleDef *def = JS_VALUE_GET_PTR(module);
    JSValue promise = JS_EvalFunction(ctx, module);
    int ready = !JS_IsException(promise) && drain(rt, engine) &&
                JS_PromiseState(ctx, promise) == JS_PROMISE_FULFILLED;
    JS_FreeValue(ctx, promise);
    if (!ready) goto fail;
    JSValue ns = JS_GetModuleNamespace(ctx, def);
    if (JS_IsException(ns)) goto fail;
    JSValue plugin = JS_GetPropertyStr(ctx, ns, "default");
    JS_FreeValue(ctx, ns);
    if (JS_IsException(plugin)) goto fail;
    JSValue global = JS_GetGlobalObject(ctx);
    int ok = JS_SetPropertyStr(ctx, global, "__plugin", plugin);
    JS_FreeValue(ctx, global);
    if (ok > 0) return engine;
fail:
    rengar_close(engine);
    return NULL;
}

API const char *rengar_step(Engine *engine, const char *command) {
    JSContext *ctx = engine->ctx;
    JSRuntime *rt = JS_GetRuntime(ctx);
    JS_UpdateStackTop(rt);
    engine->deadline = now_ms() + 1000;
    if (engine->result) JS_FreeCString(ctx, engine->result);
    engine->result = NULL;
    JSValue value = JS_Eval(ctx, command, strlen(command), "host.js", JS_EVAL_TYPE_GLOBAL);
    JS_FreeValue(ctx, value);
    if (JS_IsException(value) || !drain(rt, engine)) return NULL;
    const char *poll = "__poll()";
    value = JS_Eval(ctx, poll, strlen(poll), "host.js", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsString(value)) {
        size_t size;
        engine->result = JS_ToCStringLen(ctx, &size, value);
        if (engine->result && (size > 4194304 || strlen(engine->result) != size)) {
            JS_FreeCString(ctx, engine->result);
            engine->result = NULL;
        }
    }
    JS_FreeValue(ctx, value);
    return engine->result;
}
