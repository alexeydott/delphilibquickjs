/*
 * qjs_port_prefix.h - force-included (-include) into every vendored QuickJS
 * translation unit before it is compiled.
 *
 * Its single job is to make the C sources call *our* libc entry points
 * instead of the ones that would require an import library at link time.
 *
 * License: MIT
 */

#ifndef QJS_PORT_PREFIX_H
#define QJS_PORT_PREFIX_H

/* Pull in the real declarations first, so that the #undef below removes   */
/* the MinGW aliases (snprintf -> __mingw_snprintf and friends) and not a  */
/* function that was never declared.                                      */
#include <stddef.h>
#include <stdint.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <time.h>
#include <sys/types.h>

#include <malloc.h>
#include <sys/time.h>

void *pas_malloc(size_t size);
void *pas_realloc(void *ptr, size_t size);
void pas_free(void *ptr);
size_t pas_malloc_usable_size(void *ptr);
static inline int qjs_port_abs(int n) { return n < 0 ? -n : n; }
#define abs qjs_port_abs
#define malloc pas_malloc
#define realloc pas_realloc
#define free pas_free
#define QJS_HOST_MALLOC_USABLE_SIZE pas_malloc_usable_size
#define QJS_HOST_TIMEZONE qjs_port_timezone_minutes
/* ---- formatted output ---------------------------------------------- */
#undef printf
#undef fprintf
#undef sprintf
#undef snprintf
#undef vprintf
#undef vfprintf
#undef vsprintf
#undef vsnprintf
#undef putchar
#undef puts

int  qjs_port_printf(const char *fmt, ...);
int  qjs_port_fprintf(void *stream, const char *fmt, ...);
int  qjs_port_sprintf(char *buf, const char *fmt, ...);
int  qjs_port_snprintf(char *buf, size_t size, const char *fmt, ...);
int  qjs_port_vsnprintf(char *buf, size_t size, const char *fmt, va_list ap);
int  qjs_port_putchar(int c);
int  qjs_port_puts(const char *s);

#define printf   qjs_port_printf
#define fprintf  qjs_port_fprintf
#define sprintf  qjs_port_sprintf
#define snprintf qjs_port_snprintf
#define vsnprintf qjs_port_vsnprintf
#define putchar  qjs_port_putchar
#define puts     qjs_port_puts

/* ---- number parsing and process control ----------------------------- */
#undef strtod
#undef strtof
#undef atoi
#undef exit
#undef abort

double qjs_port_strtod(const char *s, char **endptr);
float  qjs_port_strtof(const char *s, char **endptr);
int    qjs_port_atoi(const char *s);
void   qjs_port_exit(int code);
void   qjs_port_abort(void);

#define strtod qjs_port_strtod
#define strtof qjs_port_strtof
#define atoi   qjs_port_atoi
#define exit   qjs_port_exit
#define abort  qjs_port_abort

/* ---- libm renaming -------------------------------------------------- */
/* Delphi's RTL exports Trunc/Round/Sqrt/Sin/Cos/Exp/...; a COFF object that
 * references those names is rejected by the Delphi linker, so the engine is
 * compiled against the qjs_c_* implementations in ports/qjs_port.c. */
#undef acos
#undef acosh
#undef asin
#undef asinh
#undef atan
#undef atanh
#undef cbrt
#undef cos
#undef cosh
#undef exp
#undef expm1
#undef log
#undef log10
#undef log1p
#undef log2
#undef sin
#undef sinh
#undef tan
#undef tanh
#undef atan2
#undef fmod
#undef hypot
#undef pow
#undef fabs
#undef sqrt
#undef fmin
#undef fmax
#undef floor
#undef ceil
#undef trunc
#undef round
#undef lrint

#define acos    qjs_c_acos
#define acosh   qjs_c_acosh
#define asin    qjs_c_asin
#define asinh   qjs_c_asinh
#define atan    qjs_c_atan
#define atanh   qjs_c_atanh
#define cbrt    qjs_c_cbrt
#define cos     qjs_c_cos
#define cosh    qjs_c_cosh
#define exp     qjs_c_exp
#define expm1   qjs_c_expm1
#define log     qjs_c_log
#define log10   qjs_c_log10
#define log1p   qjs_c_log1p
#define log2    qjs_c_log2
#define sin     qjs_c_sin
#define sinh    qjs_c_sinh
#define tan     qjs_c_tan
#define tanh    qjs_c_tanh
#define atan2   qjs_c_atan2
#define fmod    qjs_c_fmod
#define hypot   qjs_c_hypot
#define pow     qjs_c_pow
#define fabs    qjs_c_fabs
#define sqrt    qjs_c_sqrt
#define fmin    qjs_c_fmin
#define fmax    qjs_c_fmax
#define floor   qjs_c_floor
#define ceil    qjs_c_ceil
#define trunc   qjs_c_trunc
#define round   qjs_c_round
#define lrint   qjs_c_lrint

/* the renamed implementations, declared for the engine's benefit */
double qjs_c_acos(double x);
double qjs_c_acosh(double x);
double qjs_c_asin(double x);
double qjs_c_asinh(double x);
double qjs_c_atan(double x);
double qjs_c_atanh(double x);
double qjs_c_cbrt(double x);
double qjs_c_ceil(double x);
double qjs_c_cos(double x);
double qjs_c_cosh(double x);
double qjs_c_exp(double x);
double qjs_c_expm1(double x);
double qjs_c_fabs(double x);
double qjs_c_floor(double x);
double qjs_c_fmax(double x, double y);
double qjs_c_fmin(double x, double y);
double qjs_c_log(double x);
double qjs_c_log10(double x);
double qjs_c_log1p(double x);
double qjs_c_log2(double x);
double qjs_c_round(double x);
double qjs_c_sin(double x);
double qjs_c_sinh(double x);
double qjs_c_sqrt(double x);
double qjs_c_tan(double x);
double qjs_c_tanh(double x);
double qjs_c_trunc(double x);
double qjs_c_atan2(double y, double x);
double qjs_c_fmod(double x, double y);
double qjs_c_hypot(double x, double y);
double qjs_c_pow(double x, double y);
long qjs_c_lrint(double x);

/* ---- time ------------------------------------------------------------ */
int qjs_port_timezone_minutes(int64_t unix_ms);
struct timeval;
int qjs_port_gettimeofday(struct timeval *tv, void *tz);
#define gettimeofday qjs_port_gettimeofday

#endif /* QJS_PORT_PREFIX_H */
