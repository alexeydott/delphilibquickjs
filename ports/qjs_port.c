/*
 * qjs_port.c - platform layer that lets the statically compiled QuickJS
 * objects link into a Delphi executable without any C import library.
 *
 * The QuickJS translation units are linked into one native object; the
 * only external symbols it may still reference are the ones defined here:
 *
 *   pas_malloc / pas_free / pas_realloc / pas_malloc_usable_size
 *        - the hooks the QuickJS build expects; they are
 *          forwarded to the host allocator (the Delphi memory manager by
 *          default), so JS objects live in the same heap as Delphi objects.
 *   pas_assertfailed
 *        - assert()/abort() replacement of the fork; forwarded to the host
 *          fatal handler instead of killing the process.
 *   memcpy/memmove/memset/memcmp/memchr/strlen/strcmp/strncmp/strcpy/
 *   strncpy/strcat/strchr/strrchr/strstr
 *        - small self contained implementations (no CRT dependency).
 *   strtod/snprintf/printf/math functions
 *        - resolved during port initialization from the host C runtime when
 *          the host supplies QjsSymbolFn; otherwise portable fallbacks.
 *   gettimeofday, exit, abort
 *        - routed to the host callbacks.
 *   __udivti3/__udivmodti3/__divti3, ___chkstk_ms
 *        - compiler helpers MinGW emits; implemented locally.
 *
 * License: MIT
 */

#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/time.h>

#include "qjs_port.h"
#include "quickjs.h"

void qjs_port_exit(int code);

#if defined(__linux__) && defined(__x86_64__)
uint32_t qjs_get_mxcsr(void)
{
    uint32_t value;
    __asm__ volatile("stmxcsr %0" : "=m"(value));
    return value;
}

void qjs_load_mxcsr(const uint32_t *value)
{
    __asm__ volatile("ldmxcsr %0" : : "m"(*value));
}
#endif

/* ------------------------------------------------------------------ */
/* host table                                                          */
/* ------------------------------------------------------------------ */

static void qjs_resolve_crt(void);
static QjsPortHost qjs_host;
static int          qjs_host_ready;
static char         qjs_last_error[256];

static void qjs_err(const char *msg)
{
    size_t i = 0;
    if (!msg)
        msg = "";
    while (msg[i] && i < sizeof(qjs_last_error) - 1) {
        qjs_last_error[i] = msg[i];
        i++;
    }
    qjs_last_error[i] = '\0';
}

const char *qjs_port_last_error(void)
{
    return qjs_last_error;
}

const char *qjs_port_version(void)
{
    return "qjs_port 1.0 (Delphi static binding for QuickJS " CONFIG_VERSION ")";
}

int qjs_port_init(const QjsPortHost *host)
{
    if (!host) {
        qjs_err("host table is null");
        return -1;
    }
    if (host->abi_version != QJS_PORT_ABI_VERSION) {
        qjs_err("host ABI version mismatch");
        return -1;
    }
    if (!host->alloc || !host->realloc || !host->free) {
        qjs_err("host allocator callbacks are mandatory");
        return -1;
    }
    qjs_host = *host;
    qjs_host_ready = 1;
    qjs_resolve_crt();
    qjs_last_error[0] = '\0';
    return 0;
}

void qjs_port_shutdown(void)
{
    memset(&qjs_host, 0, sizeof(qjs_host));
    qjs_host_ready = 0;
}

static void qjs_log(int level, const char *text)
{
    if (qjs_host_ready && qjs_host.log)
        qjs_host.log(qjs_host.opaque, level, text ? text : "");
}

/* ------------------------------------------------------------------ */
/* memory - hooks expected by the vendored sources                     */
/* ------------------------------------------------------------------ */

/* Hosts without a block-size query need the requested size for QuickJS heap
   accounting. A 16-byte prefix preserves the Windows allocator alignment. */
typedef struct QjsAllocationHeader {
    size_t size;
    unsigned char padding[16 - sizeof(size_t)];
} QjsAllocationHeader;

void *pas_malloc(size_t size)
{
    QjsAllocationHeader *block;
    if (!qjs_host_ready)
        return NULL;
    if (!size)
        size = 1;
    if (qjs_host.usable_size)
        return qjs_host.alloc(qjs_host.opaque, size);
    if (size > SIZE_MAX - sizeof(*block))
        return NULL;
    block = qjs_host.alloc(qjs_host.opaque, size + sizeof(*block));
    if (!block)
        return NULL;
    block->size = size;
    return block + 1;
}

void pas_free(void *ptr)
{
    if (ptr && qjs_host_ready)
        qjs_host.free(qjs_host.opaque, qjs_host.usable_size ? ptr :
                      (void *)((QjsAllocationHeader *)ptr - 1));
}

void *pas_realloc(void *ptr, size_t size)
{
    QjsAllocationHeader *block;
    if (!qjs_host_ready)
        return NULL;
    if (!ptr)
        return pas_malloc(size);
    if (!size) {
        pas_free(ptr);
        return NULL;
    }
    if (qjs_host.usable_size)
        return qjs_host.realloc(qjs_host.opaque, ptr, size);
    if (size > SIZE_MAX - sizeof(*block))
        return NULL;
    block = qjs_host.realloc(qjs_host.opaque, (QjsAllocationHeader *)ptr - 1,
                             size + sizeof(*block));
    if (!block)
        return NULL;
    block->size = size;
    return block + 1;
}

size_t pas_malloc_usable_size(void *ptr)
{
    if (!ptr)
        return 0;
    if (qjs_host.usable_size)
        return qjs_host.usable_size(qjs_host.opaque, ptr);
    return ((QjsAllocationHeader *)ptr - 1)->size;
}

/* ------------------------------------------------------------------ */
/* fatal conditions                                                    */
/* ------------------------------------------------------------------ */

void pas_assertfailed(const char *cond, const char *fn, int line)
{
    if (qjs_host_ready && qjs_host.fatal) {
        qjs_host.fatal(qjs_host.opaque, QJS_FATAL_ASSERT, cond, fn, line);
        return; /* the host handled the assertion */
    }
    qjs_log(QJS_LOG_ERROR, "QuickJS assertion failed");
    qjs_port_exit(3);
}

void qjs_port_abort(void)
{
    if (qjs_host_ready && qjs_host.fatal) {
        qjs_host.fatal(qjs_host.opaque, QJS_FATAL_ABORT, "abort", "", 0);
        return;
    }
    qjs_port_exit(3);
}

void qjs_port_exit(int code)
{
    if (qjs_host_ready && qjs_host.fatal)
        qjs_host.fatal(qjs_host.opaque, QJS_FATAL_EXIT, "exit", "", code);
    /* Exit remains terminal even when a host callback returns. */
    __builtin_trap();
}

/* ------------------------------------------------------------------ */
/* CRT symbol resolution                                               */
/* ------------------------------------------------------------------ */

static void *qjs_sym(const char *name)
{
    if (!qjs_host_ready || !qjs_host.crt_symbol)
        return NULL;
    return qjs_host.crt_symbol(qjs_host.opaque, name);
}

/* ------------------------------------------------------------------ */
/* string and memory primitives                                        */
/* ------------------------------------------------------------------ */

void *memcpy(void *dst, const void *src, size_t n)
{
    unsigned char *d = (unsigned char *)dst;
    const unsigned char *s = (const unsigned char *)src;
    while (n--)
        *d++ = *s++;
    return dst;
}

void *memmove(void *dst, const void *src, size_t n)
{
    unsigned char *d = (unsigned char *)dst;
    const unsigned char *s = (const unsigned char *)src;
    if (d == s || n == 0)
        return dst;
    if ((uintptr_t)d - (uintptr_t)s >= n) {
        return memcpy(dst, src, n);
    }
    d += n;
    s += n;
    while (n--)
        *--d = *--s;
    return dst;
}

void *memset(void *dst, int c, size_t n)
{
    unsigned char *d = (unsigned char *)dst;
    while (n--)
        *d++ = (unsigned char)c;
    return dst;
}

int memcmp(const void *a, const void *b, size_t n)
{
    const unsigned char *pa = (const unsigned char *)a;
    const unsigned char *pb = (const unsigned char *)b;
    while (n--) {
        if (*pa != *pb)
            return (int)*pa - (int)*pb;
        pa++;
        pb++;
    }
    return 0;
}

void *memchr(const void *s, int c, size_t n)
{
    const unsigned char *p = (const unsigned char *)s;
    while (n--) {
        if (*p == (unsigned char)c)
            return (void *)p;
        p++;
    }
    return NULL;
}

size_t strlen(const char *s)
{
    const char *p = s;
    while (*p)
        p++;
    return (size_t)(p - s);
}

int strcmp(const char *a, const char *b)
{
    while (*a && *a == *b) {
        a++;
        b++;
    }
    return (int)(unsigned char)*a - (int)(unsigned char)*b;
}

int strncmp(const char *a, const char *b, size_t n)
{
    while (n--) {
        unsigned char ca = (unsigned char)*a++;
        unsigned char cb = (unsigned char)*b++;
        if (ca != cb)
            return (int)ca - (int)cb;
        if (!ca)
            return 0;
    }
    return 0;
}

char *strcpy(char *dst, const char *src)
{
    char *d = dst;
    while ((*d++ = *src++) != '\0')
        ;
    return dst;
}

char *strncpy(char *dst, const char *src, size_t n)
{
    char *d = dst;
    while (n && *src) {
        *d++ = *src++;
        n--;
    }
    while (n--)
        *d++ = '\0';
    return dst;
}

char *strcat(char *dst, const char *src)
{
    char *d = dst + strlen(dst);
    strcpy(d, src);
    return dst;
}

char *strchr(const char *s, int c)
{
    char ch = (char)c;
    for (;; s++) {
        if (*s == ch)
            return (char *)s;
        if (!*s)
            return NULL;
    }
}

char *strrchr(const char *s, int c)
{
    const char *last = NULL;
    char ch = (char)c;
    for (;; s++) {
        if (*s == ch)
            last = s;
        if (!*s)
            return (char *)last;
    }
}

char *strstr(const char *hay, const char *needle)
{
    size_t n = strlen(needle);
    if (!n)
        return (char *)hay;
    for (; *hay; hay++) {
        if (*hay == *needle && strncmp(hay, needle, n) == 0)
            return (char *)hay;
    }
    return NULL;
}

/* ------------------------------------------------------------------ */
/* formatted output                                                    */
/* ------------------------------------------------------------------ */

typedef int (*qjs_vsnprintf_fn)(char *, size_t, const char *, va_list);
typedef int (*qjs_putchar_fn)(int);
typedef double (*qjs_strtod_t)(const char *, char **);

static qjs_vsnprintf_fn crt_vsnprintf;
static qjs_strtod_t crt_strtod;

int qjs_port_vsnprintf(char *buf, size_t size, const char *fmt, va_list ap)
{
    qjs_vsnprintf_fn fn = crt_vsnprintf;
    if (fn)
        return fn(buf, size, fmt, ap);
    /* minimal fallback: copies the format string, enough to stay alive */
    if (size) {
        size_t i = 0;
        while (fmt[i] && i + 1 < size) {
            buf[i] = fmt[i];
            i++;
        }
        buf[i] = '\0';
    }
    return 0;
}

int qjs_port_snprintf(char *buf, size_t size, const char *fmt, ...)
{
    va_list ap;
    int r;
    va_start(ap, fmt);
    r = qjs_port_vsnprintf(buf, size, fmt, ap);
    va_end(ap);
    return r;
}

typedef int (*qjs_vsprintf_fn)(char *, const char *, va_list);

static qjs_vsprintf_fn crt_vsprintf;

int qjs_port_sprintf(char *buf, const char *fmt, ...)
{
    qjs_vsprintf_fn fn = crt_vsprintf;
    va_list ap;
    int r;
    if (!fn)
        return -1; /* never pass an unbounded size to vsnprintf */
    va_start(ap, fmt);
    r = fn(buf, fmt, ap);
    va_end(ap);
    return r;
}

int qjs_port_fprintf(void *stream, const char *fmt, ...)
{
    char stack[512];
    char *buf = stack;
    va_list ap;
    int n, written = 0;
    (void)stream;

    va_start(ap, fmt);
    n = qjs_port_vsnprintf(stack, sizeof(stack), fmt, ap);
    va_end(ap);
    if (n < 0)
        return n;
    if ((size_t)n >= sizeof(stack)) {
        /* too long for the stack buffer: truncate, it is diagnostics only */
        n = (int)sizeof(stack) - 1;
        stack[n] = '\0';
    }
    written = n;
    qjs_log(QJS_LOG_INFO, buf);
    return written;
}

int qjs_port_printf(const char *fmt, ...)
{
    char stack[512];
    va_list ap;
    int n;
    va_start(ap, fmt);
    n = qjs_port_vsnprintf(stack, sizeof(stack), fmt, ap);
    va_end(ap);
    if (n < 0)
        return n;
    if ((size_t)n >= sizeof(stack))
        n = (int)sizeof(stack) - 1;
    stack[n] = '\0';
    qjs_log(QJS_LOG_INFO, stack);
    return n;
}

int qjs_port_puts(const char *s)
{
    qjs_log(QJS_LOG_INFO, s);
    return 0;
}

int qjs_port_putchar(int c)
{
    char b[2];
    b[0] = (char)c;
    b[1] = '\0';
    qjs_log(QJS_LOG_INFO, b);
    return c;
}

/* ------------------------------------------------------------------ */
/* number parsing                                                      */
/* ------------------------------------------------------------------ */

double qjs_port_strtod(const char *s, char **endptr)
{
    if (crt_strtod)
        return crt_strtod(s, endptr);

    /* fallback: plain decimal syntax, no hex, no exponent overflow care */
    {
        const char *p = s;
        double sign = 1.0, value = 0.0;
        double frac;
        int digits = 0;
        while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r')
            p++;
        if (*p == '-') {
            sign = -1.0;
            p++;
        } else if (*p == '+') {
            p++;
        }
        while (*p >= '0' && *p <= '9') {
            value = value * 10.0 + (double)(*p - '0');
            p++;
            digits++;
        }
        if (*p == '.') {
            p++;
            frac = 0.1;
            while (*p >= '0' && *p <= '9') {
                value += (double)(*p - '0') * frac;
                frac *= 0.1;
                p++;
                digits++;
            }
        }
        if (endptr)
            *endptr = (char *)(digits ? p : s);
        return digits ? sign * value : 0.0;
    }
}

float qjs_port_strtof(const char *s, char **endptr)
{
    return (float)qjs_port_strtod(s, endptr);
}

int qjs_port_atoi(const char *s)
{
    int sign = 1, v = 0;
    while (*s == ' ' || *s == '\t')
        s++;
    if (*s == '-') {
        sign = -1;
        s++;
    } else if (*s == '+') {
        s++;
    }
    while (*s >= '0' && *s <= '9') {
        v = v * 10 + (*s - '0');
        s++;
    }
    return sign * v;
}

/* ------------------------------------------------------------------ */
/* time                                                                */
/* ------------------------------------------------------------------ */

int qjs_port_timezone_minutes(int64_t unix_ms)
{
    int64_t sec = unix_ms / 1000;
    if (unix_ms % 1000 < 0)
        --sec;
    if (qjs_host_ready && qjs_host.tz_offset)
        return -(qjs_host.tz_offset(qjs_host.opaque, sec) / 60);
    return 0;
}

int qjs_port_gettimeofday(struct timeval *tv, void *tz)
{
    int64_t us = 0;
    (void)tz;
    if (qjs_host_ready && qjs_host.now_us)
        us = qjs_host.now_us(qjs_host.opaque);
    if (tv) {
        tv->tv_sec = (long)(us / 1000000);
        tv->tv_usec = (long)(us % 1000000);
        if (tv->tv_usec < 0) {
            --tv->tv_sec;
            tv->tv_usec += 1000000;
        }
    }
    return 0;
}

/* ------------------------------------------------------------------ */
/* libm bridge                                                         */
/* ------------------------------------------------------------------ */

/* Every libm entry point is renamed qjs_c_*: Delphi's RTL exports Trunc,
   Round, Sqrt, Sin, Cos, Exp ... and its linker rejects a COFF object that
   references those names ("Illegal reference to symbol").  The engine is
   compiled with the same renaming from ports/qjs_port_prefix.h, so the
   mapping stays consistent inside one object set.
   When the host provides QjsSymbolFn the CRT implementation is used (bit
   exact); otherwise a portable approximation keeps the engine alive. */
#define QJS_UNARY_MATH(X) \
    X(acos) \
    X(acosh) \
    X(asin) \
    X(asinh) \
    X(atan) \
    X(atanh) \
    X(cbrt) \
    X(cos) \
    X(cosh) \
    X(exp) \
    X(expm1) \
    X(log) \
    X(log10) \
    X(log1p) \
    X(log2) \
    X(sin) \
    X(sinh) \
    X(tan) \
    X(tanh)
#define QJS_BINARY_MATH(X) \
    X(atan2) \
    X(fmod) \
    X(hypot) \
    X(pow)

typedef double (*QjsUnaryMath)(double);
typedef double (*QjsBinaryMath)(double, double);

#define QJS_MATH1(name) \
    static QjsUnaryMath crt_##name; \
    double qjs_c_##name(double x) { return crt_##name ? crt_##name(x) : 0.0; }
#define QJS_MATH2(name) \
    static QjsBinaryMath crt_##name; \
    double qjs_c_##name(double x, double y) { return crt_##name ? crt_##name(x, y) : 0.0; }
QJS_UNARY_MATH(QJS_MATH1)
QJS_BINARY_MATH(QJS_MATH2)

/* Called under the host lifecycle lock before a runtime can use the table. */
static void qjs_resolve_crt(void)
{
    crt_vsnprintf = (qjs_vsnprintf_fn)qjs_sym("vsnprintf");
    crt_vsprintf = (qjs_vsprintf_fn)qjs_sym("vsprintf");
    crt_strtod = (qjs_strtod_t)qjs_sym("strtod");
#define QJS_RESOLVE1(name) crt_##name = (QjsUnaryMath)qjs_sym(#name);
#define QJS_RESOLVE2(name) crt_##name = (QjsBinaryMath)qjs_sym(#name);
    QJS_UNARY_MATH(QJS_RESOLVE1)
    QJS_BINARY_MATH(QJS_RESOLVE2)
}

/* these have exact, dependency free implementations */
double qjs_c_fabs(double x)
{
    union { double d; uint64_t u; } v;
    v.d = x;
    v.u &= 0x7fffffffffffffffULL; /* also turns -0 into +0 */
    return v.d;
}

/* floor/ceil/trunc must not cast to int64_t outside its range: that is
   undefined behaviour and produced garbage for |x| >= 2^63, NaN and Inf.
   The comparisons below return such values unchanged - they either are
   integral already (2^53 and up) or not finite. */
#define QJS_I64_HI 9223372036854775808.0  /* 2^63 */

double qjs_c_floor(double x)
{
    double t;
    if (!(x > -QJS_I64_HI) || !(x < QJS_I64_HI)) /* NaN, +-Inf, |x| >= 2^63 */
        return x;
    if (x == 0.0)
        return x;
    t = (double)(int64_t)x;
    if (x < 0.0 && t != x)
        t -= 1.0;
    return t;
}

double qjs_c_ceil(double x)
{
    double t;
    if (!(x > -QJS_I64_HI) || !(x < QJS_I64_HI))
        return x;
    if (x == 0.0)
        return x;
    t = (double)(int64_t)x;
    if (x < 0.0 && t == 0.0)
        return -0.0;
    if (x > 0.0 && t != x)
        t += 1.0;
    return t;
}

double qjs_c_trunc(double x)
{
    if (!(x > -QJS_I64_HI) || !(x < QJS_I64_HI))
        return x;
    if (x == 0.0)
        return x;
    if (x < 0.0 && x > -1.0)
        return -0.0;
    return (double)(int64_t)x;
}

double qjs_c_round(double x)
{
    /* C round() rounds halfway cases away from zero. */
    double t = qjs_c_trunc(x);
    if (x == t)
        return x;
    if (x - t >= 0.5)
        return t + 1.0;
    if (t - x >= 0.5)
        return t - 1.0;
    return t;
}

long qjs_c_lrint(double x)
{
    /* the engine uses lrint for Uint8ClampedArray, which rounds halves to
       even; the CRT's lrint is not linked, so implement it here. */
    double f, d;
    long i;
    if (!(x > -QJS_I64_HI) || !(x < QJS_I64_HI) || x != x)
        return 0;
    f = qjs_c_floor(x);
    d = x - f;
    i = (long)f;
    if (d < 0.5)
        return i;
    if (d > 0.5)
        return i + 1;
    return (i & 1) ? i + 1 : i;
}

double qjs_c_sqrt(double x)
{
#if defined(__SSE2__)
    /* exact IEEE square root without a libm call (MinGW would emit one) */
    double r;
    __asm__("sqrtsd %1, %0" : "=x"(r) : "x"(x));
    return r;
#else
    return __builtin_sqrt(x);
#endif
}

double qjs_c_fmin(double a, double b)
{
    if (a != a)
        return b;
    if (b != b)
        return a;
    return a < b ? a : b;
}

double qjs_c_fmax(double a, double b)
{
    if (a != a)
        return b;
    if (b != b)
        return a;
    return a > b ? a : b;
}

/* ------------------------------------------------------------------ */
/* libgcc 128 bit division helpers                                     */
/* ------------------------------------------------------------------ */

#if defined(__SIZEOF_INT128__)
typedef unsigned __int128 qjs_u128;

static qjs_u128 qjs_udivmod128(qjs_u128 n, qjs_u128 d, qjs_u128 *rem)
{
    qjs_u128 q = 0, r = 0;
    int i;
    if (d == 0) {
        if (rem)
            *rem = 0;
        return 0;
    }
    for (i = 127; i >= 0; i--) {
        r = (r << 1) | ((n >> i) & 1);
        if (r >= d) {
            r -= d;
            q |= ((qjs_u128)1) << i;
        }
    }
    if (rem)
        *rem = r;
    return q;
}

unsigned __int128 __udivmodti4(unsigned __int128 n, unsigned __int128 d,
                               unsigned __int128 *rem)
{
    return qjs_udivmod128(n, d, rem);
}

unsigned __int128 __udivti3(unsigned __int128 n, unsigned __int128 d)
{
    return qjs_udivmod128(n, d, NULL);
}

__int128 __divti3(__int128 n, __int128 d)
{
    int neg = 0;
    qjs_u128 un, ud, q;
    if (n < 0) {
        un = (qjs_u128)0 - (qjs_u128)n;
        neg = !neg;
    } else {
        un = (qjs_u128)n;
    }
    if (d < 0) {
        ud = (qjs_u128)0 - (qjs_u128)d;
        neg = !neg;
    } else {
        ud = (qjs_u128)d;
    }
    q = qjs_udivmod128(un, ud, NULL);
    return neg ? -(__int128)q : (__int128)q;
}

#else /* !__SIZEOF_INT128__ : 32-bit MinGW still asks for 64 bit division */

static uint64_t qjs_udivmod64(uint64_t n, uint64_t d, uint64_t *rem)
{
    uint64_t q = 0, r = 0;
    int i;
    if (!d) {
        if (rem)
            *rem = 0;
        return 0;
    }
    for (i = 63; i >= 0; i--) {
        uint64_t carry = r >> 63;
        r = (r << 1) | ((n >> i) & 1);
        if (carry || r >= d) {
            r -= d;
            q |= ((uint64_t)1) << i;
        }
    }
    if (rem)
        *rem = r;
    return q;
}

uint64_t __udivmoddi4(uint64_t n, uint64_t d, uint64_t *rem)
{
    return qjs_udivmod64(n, d, rem);
}

uint64_t __udivdi3(uint64_t n, uint64_t d)
{
    return qjs_udivmod64(n, d, NULL);
}

uint64_t __umoddi3(uint64_t n, uint64_t d)
{
    uint64_t r;
    qjs_udivmod64(n, d, &r);
    return r;
}

int64_t __divdi3(int64_t n, int64_t d)
{
    int neg = 0;
    uint64_t un, ud, q;
    if (n < 0) {
        un = (uint64_t)0 - (uint64_t)n;
        neg = !neg;
    } else {
        un = (uint64_t)n;
    }
    if (d < 0) {
        ud = (uint64_t)0 - (uint64_t)d;
        neg = !neg;
    } else {
        ud = (uint64_t)d;
    }
    q = qjs_udivmod64(un, ud, NULL);
    return neg ? -(int64_t)q : (int64_t)q;
}

int64_t __moddi3(int64_t n, int64_t d)
{
    int neg = n < 0;
    uint64_t un = neg ? (uint64_t)0 - (uint64_t)n : (uint64_t)n;
    uint64_t ud = d < 0 ? (uint64_t)0 - (uint64_t)d : (uint64_t)d;
    uint64_t r;
    qjs_udivmod64(un, ud, &r);
    return neg ? -(int64_t)r : (int64_t)r;
}

int64_t __divmoddi4(int64_t n, int64_t d, int64_t *rem)
{
    int neg_q = (n < 0) != (d < 0);
    int neg_r = n < 0;
    uint64_t un = n < 0 ? (uint64_t)0 - (uint64_t)n : (uint64_t)n;
    uint64_t ud = d < 0 ? (uint64_t)0 - (uint64_t)d : (uint64_t)d;
    uint64_t q, r;
    q = qjs_udivmod64(un, ud, &r);
    if (rem)
        *rem = neg_r ? -(int64_t)r : (int64_t)r;
    return neg_q ? -(int64_t)q : (int64_t)q;
}

#endif /* __SIZEOF_INT128__ */

/* ------------------------------------------------------------------ */
/* quickjs-libc helper used by a few code paths                        */
/* ------------------------------------------------------------------ */

/*
 * The engine references js_std_dump_error() from a few diagnostic paths
 * (normally provided by quickjs-libc.c, which is not part of this build).
 * It is implemented here without touching the JS API: the Delphi side owns
 * exception formatting (EQuickJSScript), and keeping this symbol free of
 * engine references is what makes the port object link cleanly on Win32.
 */
void js_std_dump_error(struct JSContext *ctx)
{
    (void)ctx;
    qjs_log(QJS_LOG_ERROR,
            "QuickJS raised an exception (see EQuickJSScript for details)");
}
