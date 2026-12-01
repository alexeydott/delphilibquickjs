/*
 * qjs_port.h - embedding platform layer for the QuickJS static build.
 *
 * This header defines the *only* contract between the compiled QuickJS
 * objects and the Delphi host. Every hook required by the patched engine
 * (pas_malloc / pas_free / pas_realloc /
 * pas_malloc_usable_size / pas_assertfailed) is implemented in qjs_port.c,
 * alongside the libc services used by the engine.
 *
 * No Delphi RTL symbol or C runtime import library is
 * required at link time: the produced object files reference only what is
 * implemented in this translation unit.
 *
 * License: MIT
 */

#ifndef QJS_PORT_H
#define QJS_PORT_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ABI version of the callback table; bumped on any incompatible change.   */
#define QJS_PORT_ABI_VERSION 1

/* kind values passed to QjsFatalFn                                    */
#define QJS_FATAL_ASSERT  1   /* QuickJS internal invariant was violated */
#define QJS_FATAL_ABORT   2   /* abort() was reached                     */
#define QJS_FATAL_EXIT    3   /* exit() was called by the engine         */

/* log levels passed to QjsLogFn                                       */
#define QJS_LOG_DEBUG  0
#define QJS_LOG_INFO   1
#define QJS_LOG_WARN   2
#define QJS_LOG_ERROR  3

typedef void *(*QjsAllocFn)(void *opaque, size_t size);
typedef void *(*QjsReallocFn)(void *opaque, void *ptr, size_t size);
typedef void  (*QjsFreeFn)(void *opaque, void *ptr);
typedef size_t(*QjsUsableSizeFn)(void *opaque, void *ptr);
typedef void  (*QjsFatalFn)(void *opaque, int kind,
                            const char *cond, const char *file, int line);
typedef void  (*QjsLogFn)(void *opaque, int level, const char *text);
typedef int64_t (*QjsNowUsFn)(void *opaque);
/* offset of local time from UTC, in seconds, for the given unix time    */
typedef int32_t (*QjsTzOffsetFn)(void *opaque, int64_t unix_sec);
/* resolves a C runtime symbol (printf/strtod/pow/...) by name           */
typedef void *(*QjsSymbolFn)(void *opaque, const char *name);

typedef struct QjsPortHost {
    uint32_t abi_version;
    void *opaque;

    /* Memory: mandatory.  Every JS allocation goes through these.       */
    QjsAllocFn      alloc;
    QjsReallocFn    realloc;
    QjsFreeFn       free;

    /* Optional: real usable size of a block (QuickJS uses it to shrink  */
    /* allocations); when NULL the port records each requested size.    */
    QjsUsableSizeFn usable_size;

    /* Optional: report a fatal engine condition (assert/abort/exit).    */
    /* Fatal exit passes its status in line and terminates on return.   */
    /* Without a fatal callback all three event kinds terminate.        */
    QjsFatalFn      fatal;

    /* Optional: engine diagnostics.                                     */
    QjsLogFn        log;

    /* Optional: wall clock in microseconds since the unix epoch.        */
    QjsNowUsFn      now_us;

    /* Optional: local time zone offset.                                 */
    QjsTzOffsetFn   tz_offset;

    /* Optional: C runtime symbol resolver, used for strtod/snprintf and */
    /* the libm functions.  When NULL, portable fallbacks are used.      */
    QjsSymbolFn     crt_symbol;
} QjsPortHost;

/*
 * Installs the host callback table.  Must be called once, before the first
 * JSRuntime is created.  Returns 0 on success, -1 on a null/unsupported
 * table (see qjs_port_last_error).
 */
int qjs_port_init(const QjsPortHost *host);

/* Removes the host table (the engine must not be running any more).      */
void qjs_port_shutdown(void);

/* Human readable description of the last qjs_port_init failure.          */
const char *qjs_port_last_error(void);

/* Version of the port layer, mostly for diagnostics.                     */
const char *qjs_port_version(void);

/* Engine helper normally supplied by quickjs-libc.c, which is not part   */
/* of the static library: prints the pending exception to the log hook.   */
struct JSContext;
void js_std_dump_error(struct JSContext *ctx);

#ifdef __cplusplus
}
#endif

#endif /* QJS_PORT_H */
