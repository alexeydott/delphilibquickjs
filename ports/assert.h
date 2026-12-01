/* Private assert.h for the freestanding engine build. */
#ifndef QJS_PORT_ASSERT_H
#define QJS_PORT_ASSERT_H
void pas_assertfailed(const char *condition, const char *file, int line);
#ifdef NDEBUG
#define assert(condition) ((void)0)
#else
#define assert(condition) ((condition) ? (void)0 : pas_assertfailed(#condition, __FILE__, __LINE__))
#endif
#endif
