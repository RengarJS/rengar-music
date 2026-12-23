#ifdef _WIN32
#ifndef _CRT_RAND_S
#define _CRT_RAND_S
#endif
#endif

#include "librempeg_wasm.h"
#include "temari_wasm.h"
#include "wasm-rt-exceptions.h"
#include "wasm-rt-impl.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#define API __declspec(dllexport)
#else
#include <time.h>
#if !defined(__APPLE__) && !defined(__ANDROID__)
#include <stdio.h>
#endif
#define API __attribute__((visibility("default")))
#endif

static inline uint32_t read_u32_le(const uint8_t* p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
         ((uint32_t)p[3] << 24);
}

static inline void write_u32_le(uint8_t* p, uint32_t v) {
  p[0] = (uint8_t)(v & 0xffu);
  p[1] = (uint8_t)((v >> 8) & 0xffu);
  p[2] = (uint8_t)((v >> 16) & 0xffu);
  p[3] = (uint8_t)((v >> 24) & 0xffu);
}

static inline void write_u64_le(uint8_t* p, uint64_t v) {
  write_u32_le(p, (uint32_t)(v & 0xffffffffu));
  write_u32_le(p + 4, (uint32_t)(v >> 32));
}

static uint64_t now_unix_ns(void) {
#ifdef _WIN32
  FILETIME ft;
  GetSystemTimeAsFileTime(&ft);
  uint64_t ticks = ((uint64_t)ft.dwHighDateTime << 32) | ft.dwLowDateTime;
  const uint64_t epoch_diff = 116444736000000000ULL;
  return ticks > epoch_diff ? (ticks - epoch_diff) * 100ULL : 0ULL;
#else
  struct timespec ts;
  if (clock_gettime(CLOCK_REALTIME, &ts) != 0) return 0ULL;
  return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
#endif
}

static void fill_random(uint8_t* buf, size_t len) {
#if defined(__APPLE__) || defined(__ANDROID__)
  arc4random_buf(buf, len);
#elif defined(_WIN32)
  size_t i = 0;
  while (i < len) {
    unsigned int val = 0;
    if (rand_s(&val) != 0) {
      val = (unsigned int)GetTickCount64() ^ (unsigned int)(i * 2654435761u);
    }
    size_t chunk = len - i < sizeof(val) ? len - i : sizeof(val);
    memcpy(buf + i, &val, chunk);
    i += chunk;
  }
#else
  FILE* f = fopen("/dev/urandom", "rb");
  if (f) {
    size_t got = fread(buf, 1, len, f);
    fclose(f);
    if (got == len) return;
  }
  uint64_t s = now_unix_ns() ^ 0x9e3779b97f4a7c15ULL;
  for (size_t i = 0; i < len; i++) {
    s ^= s >> 12;
    s ^= s << 25;
    s ^= s >> 27;
    buf[i] = (uint8_t)((s * 0x2545F4914F6CDD1DULL) >> 56);
  }
#endif
}

/* ---------------- WASI preview1 stubs for librempeg ---------------- */

struct w2c_wasi__snapshot__preview1 {
  w2c_librempeg* librempeg;
};

static inline wasm_rt_memory_t* wasi_mem(
    struct w2c_wasi__snapshot__preview1* env) {
  return w2c_librempeg_memory(env->librempeg);
}

u32 w2c_wasi__snapshot__preview1_environ_sizes_get(
    struct w2c_wasi__snapshot__preview1* env,
    u32 count_ptr,
    u32 buf_size_ptr) {
  wasm_rt_memory_t* mem = wasi_mem(env);
  if ((uint64_t)count_ptr + 4 > mem->size ||
      (uint64_t)buf_size_ptr + 4 > mem->size) {
    return 21; /* EFAULT */
  }
  write_u32_le(mem->data + count_ptr, 0);
  write_u32_le(mem->data + buf_size_ptr, 0);
  return 0;
}

u32 w2c_wasi__snapshot__preview1_environ_get(
    struct w2c_wasi__snapshot__preview1* env,
    u32 environ_ptr,
    u32 buf_ptr) {
  (void)env;
  (void)environ_ptr;
  (void)buf_ptr;
  return 0;
}

u32 w2c_wasi__snapshot__preview1_clock_time_get(
    struct w2c_wasi__snapshot__preview1* env,
    u32 clock_id,
    u64 precision,
    u32 out_ptr) {
  (void)clock_id;
  (void)precision;
  wasm_rt_memory_t* mem = wasi_mem(env);
  if ((uint64_t)out_ptr + 8 > mem->size) return 21;
  write_u64_le(mem->data + out_ptr, now_unix_ns());
  return 0;
}

u32 w2c_wasi__snapshot__preview1_random_get(
    struct w2c_wasi__snapshot__preview1* env,
    u32 buf_ptr,
    u32 buf_len) {
  wasm_rt_memory_t* mem = wasi_mem(env);
  if ((uint64_t)buf_ptr + buf_len > mem->size) return 21;
  if (buf_len > 0) fill_random(mem->data + buf_ptr, buf_len);
  return 0;
}

u32 w2c_wasi__snapshot__preview1_fd_write(
    struct w2c_wasi__snapshot__preview1* env,
    u32 fd,
    u32 iovs_ptr,
    u32 iovs_len,
    u32 nwritten_ptr) {
  (void)fd;
  wasm_rt_memory_t* mem = wasi_mem(env);
  if ((uint64_t)nwritten_ptr + 4 > mem->size) return 21;
  if ((uint64_t)iovs_ptr + (uint64_t)iovs_len * 8 > mem->size) return 21;
  uint32_t total = 0;
  for (uint32_t i = 0; i < iovs_len; i++) {
    total += read_u32_le(mem->data + iovs_ptr + i * 8 + 4);
  }
  write_u32_le(mem->data + nwritten_ptr, total);
  return 0;
}

u32 w2c_wasi__snapshot__preview1_fd_prestat_get(
    struct w2c_wasi__snapshot__preview1* env,
    u32 fd,
    u32 buf_ptr) {
  (void)env;
  (void)fd;
  (void)buf_ptr;
  return 8; /* EBADF */
}

void w2c_wasi__snapshot__preview1_proc_exit(
    struct w2c_wasi__snapshot__preview1* env,
    u32 code) {
  (void)env;
  (void)code;
  wasm_rt_trap(WASM_RT_TRAP_UNREACHABLE);
}

u32 w2c_wasi__snapshot__preview1_fd_close(
    struct w2c_wasi__snapshot__preview1* env,
    u32 fd) {
  (void)env;
  (void)fd;
  return 52;
}

u32 w2c_wasi__snapshot__preview1_fd_fdstat_get(
    struct w2c_wasi__snapshot__preview1* env,
    u32 fd,
    u32 buf_ptr) {
  (void)env;
  (void)fd;
  (void)buf_ptr;
  return 52;
}

u32 w2c_wasi__snapshot__preview1_fd_fdstat_set_flags(
    struct w2c_wasi__snapshot__preview1* env,
    u32 fd,
    u32 flags) {
  (void)env;
  (void)fd;
  (void)flags;
  return 52;
}

u32 w2c_wasi__snapshot__preview1_fd_prestat_dir_name(
    struct w2c_wasi__snapshot__preview1* env,
    u32 fd,
    u32 path_ptr,
    u32 path_len) {
  (void)env;
  (void)fd;
  (void)path_ptr;
  (void)path_len;
  return 52;
}

u32 w2c_wasi__snapshot__preview1_fd_read(
    struct w2c_wasi__snapshot__preview1* env,
    u32 fd,
    u32 iovs_ptr,
    u32 iovs_len,
    u32 nread_ptr) {
  (void)env;
  (void)fd;
  (void)iovs_ptr;
  (void)iovs_len;
  (void)nread_ptr;
  return 52;
}

u32 w2c_wasi__snapshot__preview1_fd_seek(
    struct w2c_wasi__snapshot__preview1* env,
    u32 fd,
    u64 offset,
    u32 whence,
    u32 newoffset_ptr) {
  (void)env;
  (void)fd;
  (void)offset;
  (void)whence;
  (void)newoffset_ptr;
  return 52;
}

u32 w2c_wasi__snapshot__preview1_path_open(
    struct w2c_wasi__snapshot__preview1* env,
    u32 dirfd,
    u32 dirflags,
    u32 path_ptr,
    u32 path_len,
    u32 oflags,
    u64 fs_rights_base,
    u64 fs_rights_inheriting,
    u32 fs_flags,
    u32 fd_ptr) {
  (void)env;
  (void)dirfd;
  (void)dirflags;
  (void)path_ptr;
  (void)path_len;
  (void)oflags;
  (void)fs_rights_base;
  (void)fs_rights_inheriting;
  (void)fs_flags;
  (void)fd_ptr;
  return 52;
}

/* ---------------- Temari decryption FFI ---------------- */

typedef struct {
  w2c_temari inst;
  u32 handle;
  u32 bump;
  u32 scratch;
  int instantiated;
} RengarTemari;

static u32 temari_alloc(RengarTemari* t, const uint8_t* data, u32 len) {
  uint64_t aligned = ((uint64_t)len + 15ULL) & ~15ULL;
  uint64_t end = (uint64_t)t->bump + aligned;
  if (end > 64ULL * 1024ULL * 1024ULL) return 0;
  wasm_rt_memory_t* mem = w2c_temari_memory(&t->inst);
  if (end > mem->size) {
    uint64_t delta_pages = (end - mem->size + 65535ULL) / 65536ULL;
    if (wasm_rt_grow_memory(mem, delta_pages) == (uint64_t)-1) return 0;
    if (end > mem->size) return 0;
  }
  u32 ptr = t->bump;
  if (len > 0) {
    if (data) {
      memcpy(mem->data + ptr, data, len);
    } else {
      memset(mem->data + ptr, 0, len);
    }
  }
  t->bump = (u32)end;
  return ptr;
}

API void* rengar_temari_create(const uint8_t* json, uint32_t len) {
  if (!json || len == 0 || len > 4u * 1024u * 1024u) return NULL;
  wasm_rt_init();
  RengarTemari* t = (RengarTemari*)calloc(1, sizeof(RengarTemari));
  if (!t) return NULL;
  t->bump = 524288u;
  if (wasm_rt_impl_try() != 0) {
    if (t->instantiated) wasm2c_temari_free(&t->inst);
    free(t);
    return NULL;
  }
  wasm2c_temari_instantiate(&t->inst);
  t->instantiated = 1;
  u32 ptr = temari_alloc(t, json, len);
  if (!ptr) {
    wasm2c_temari_free(&t->inst);
    free(t);
    return NULL;
  }
  t->handle = w2c_temari_tmpl_from_json(&t->inst, ptr, len);
  if (!t->handle) {
    wasm2c_temari_free(&t->inst);
    free(t);
    return NULL;
  }
  t->bump = (t->bump + 15u) & ~15u;
  t->scratch = t->bump;
  return t;
}

API int32_t rengar_temari_decrypt(void* handle, uint8_t* data, uint32_t len) {
  RengarTemari* t = (RengarTemari*)handle;
  if (!t || (!data && len > 0)) return -1;
  u32 n = len & ~15u;
  if (n == 0) return 0;
  t->bump = t->scratch;
  if (wasm_rt_impl_try() != 0) {
    t->bump = t->scratch;
    return -2;
  }
  u32 in_ptr = temari_alloc(t, data, n);
  u32 out_ptr = temari_alloc(t, NULL, n);
  if (!in_ptr || !out_ptr) {
    t->bump = t->scratch;
    return -3;
  }
  u32 written =
      w2c_temari_decrypt_sample_ffi(&t->inst, t->handle, in_ptr, n, out_ptr);
  wasm_rt_memory_t* mem = w2c_temari_memory(&t->inst);
  if (written != n || (uint64_t)out_ptr + n > mem->size) {
    t->bump = t->scratch;
    return -4;
  }
  memcpy(data, mem->data + out_ptr, n);
  t->bump = t->scratch;
  return 0;
}

API void rengar_temari_destroy(void* handle) {
  RengarTemari* t = (RengarTemari*)handle;
  if (!t) return;
  if (t->instantiated) {
    if (t->handle && wasm_rt_impl_try() == 0) {
      w2c_temari_tmpl_destroy(&t->inst, t->handle);
    }
    wasm2c_temari_free(&t->inst);
  }
  free(t);
}

/* ---------------- LibreMPEG ALAC decoder FFI ---------------- */

typedef struct {
  struct w2c_wasi__snapshot__preview1 wasi;
  w2c_librempeg inst;
  u32 dec;
  u32 frame_length;
  u32 channels;
  u32 sample_rate;
  int instantiated;
} RengarAlac;

API void* rengar_alac_create(uint32_t frame_length,
                             uint32_t bit_depth,
                             uint32_t channels,
                             uint32_t sample_rate) {
  if (frame_length < 1 || frame_length > 65536 || channels < 1 ||
      channels > 8 || sample_rate < 1 || sample_rate > 384000 ||
      (bit_depth != 16 && bit_depth != 20 && bit_depth != 24 &&
       bit_depth != 32)) {
    return NULL;
  }
  wasm_rt_init();
  RengarAlac* a = (RengarAlac*)calloc(1, sizeof(RengarAlac));
  if (!a) return NULL;
  a->wasi.librempeg = &a->inst;
  a->frame_length = frame_length;
  a->channels = channels;
  a->sample_rate = sample_rate;
  if (wasm_rt_impl_try() != 0) {
    if (a->instantiated) wasm2c_librempeg_free(&a->inst);
    free(a);
    return NULL;
  }
  wasm2c_librempeg_instantiate(&a->inst, &a->wasi);
  a->instantiated = 1;
  w2c_librempeg_0x5Finitialize(&a->inst);
  a->dec = w2c_librempeg_dec_open(&a->inst, 2u, 0u, frame_length, bit_depth,
                                  channels, sample_rate);
  if (!a->dec) {
    wasm2c_librempeg_free(&a->inst);
    free(a);
    return NULL;
  }
  return a;
}

API int32_t rengar_alac_decode(void* handle,
                               const uint8_t* packet,
                               uint32_t packet_len,
                               float* out_pcm,
                               uint32_t max_floats) {
  RengarAlac* a = (RengarAlac*)handle;
  if (!a || !packet || packet_len == 0 || !out_pcm) return -1;
  if (wasm_rt_impl_try() != 0) return -2;
  u32 in_ptr = w2c_librempeg_dec_in_ptr(&a->inst, a->dec, packet_len);
  wasm_rt_memory_t* mem = w2c_librempeg_memory(&a->inst);
  if (!in_ptr || (uint64_t)in_ptr + packet_len > mem->size) return -3;
  memcpy(mem->data + in_ptr, packet, packet_len);
  s32 rc = (s32)w2c_librempeg_dec_packet(&a->inst, a->dec, packet_len);
  if (rc < 0) return -4;
  u32 frames = w2c_librempeg_dec_out_frames(&a->inst, a->dec);
  u32 ch = w2c_librempeg_dec_channels(&a->inst, a->dec);
  u32 sr = w2c_librempeg_dec_sample_rate(&a->inst, a->dec);
  if (!frames || frames > a->frame_length || ch != a->channels ||
      sr != a->sample_rate) {
    w2c_librempeg_dec_out_clear(&a->inst, a->dec);
    return -5;
  }
  uint64_t total_floats = (uint64_t)frames * (uint64_t)ch;
  u32 out_ptr = w2c_librempeg_dec_out_ptr(&a->inst, a->dec);
  mem = w2c_librempeg_memory(&a->inst);
  if (total_floats > max_floats ||
      (uint64_t)out_ptr + total_floats * sizeof(float) > mem->size) {
    w2c_librempeg_dec_out_clear(&a->inst, a->dec);
    return -6;
  }
  memcpy(out_pcm, mem->data + out_ptr, (size_t)(total_floats * sizeof(float)));
  w2c_librempeg_dec_out_clear(&a->inst, a->dec);
  return (int32_t)frames;
}

API void rengar_alac_destroy(void* handle) {
  RengarAlac* a = (RengarAlac*)handle;
  if (!a) return;
  if (a->instantiated) {
    if (a->dec && wasm_rt_impl_try() == 0) {
      w2c_librempeg_dec_close(&a->inst, a->dec);
    }
    wasm2c_librempeg_free(&a->inst);
  }
  free(a);
}
