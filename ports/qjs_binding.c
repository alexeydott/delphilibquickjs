#include <string.h>
#include "quickjs.h"

/* Export header-only QuickJS operations across the Delphi C ABI. */
int qjs_tag(JSValue v) { return JS_VALUE_GET_NORM_TAG(v); }
void *qjs_ptr(JSValue v) { return JS_VALUE_GET_PTR(v); }
int qjs_has_refcount(JSValue v) { return JS_VALUE_HAS_REF_COUNT(v); }
int qjs_is_exception(JSValue v) { return JS_IsException(v); }
JSValue qjs_mkval(int tag, uint32_t value) { return JS_MKVAL(tag, value); }
JSValue qjs_new_int32(int value) { return JS_NewInt32(NULL, value); }
JSValue qjs_new_int64(JSContext *ctx, int64_t value) { return JS_NewInt64(ctx, value); }
JSValue qjs_new_bool(int value) { return JS_NewBool(NULL, value); }
JSValue qjs_new_float64(double value) { return JS_NewFloat64(NULL, value); }
double qjs_get_float64(JSValue v) { return JS_VALUE_GET_FLOAT64(v); }
JSValue qjs_dup_value(JSContext *ctx, JSValue v) { return JS_DupValue(ctx, v); }
void qjs_free_value(JSContext *ctx, JSValue v) { JS_FreeValue(ctx, v); }
void qjs_free_value_rt(JSRuntime *rt, JSValue v) { JS_FreeValueRT(rt, v); }
JSValue qjs_undefined(void) { return JS_UNDEFINED; }
JSValue qjs_null(void) { return JS_NULL; }

/* The Windows embedding uses module identifiers as supplied by the loader. */
int qjs_set_import_meta(JSContext *ctx, JSValue module, int is_main)
{
    JSModuleDef *m = JS_VALUE_GET_PTR(module);
    JSAtom atom = JS_GetModuleName(ctx, m);
    const char *name = JS_AtomToCString(ctx, atom);
    JS_FreeAtom(ctx, atom);
    if (!name)
        return -1;
    JSValue url;
    if (strchr(name, ':')) {
        url = JS_NewString(ctx, name);
    } else {
        size_t len = strlen(name);
        char *buf = js_malloc(ctx, len + sizeof("file://"));
        if (!buf) {
            JS_FreeCString(ctx, name);
            return -1;
        }
        memcpy(buf, "file://", 7);
        memcpy(buf + 7, name, len + 1);
        url = JS_NewStringLen(ctx, buf, len + 7);
        js_free(ctx, buf);
    }
    JS_FreeCString(ctx, name);
    if (JS_IsException(url))
        return -1;
    JSValue meta = JS_GetImportMeta(ctx, m);
    if (JS_IsException(meta)) {
        JS_FreeValue(ctx, url);
        return -1;
    }
    int rc = JS_DefinePropertyValueStr(ctx, meta, "url", url, JS_PROP_C_W_E);
    if (rc >= 0)
        rc = JS_DefinePropertyValueStr(ctx, meta, "main", JS_NewBool(ctx, is_main), JS_PROP_C_W_E);
    JS_FreeValue(ctx, meta);
    return rc < 0 ? -1 : 0;
}

JSValue qjs_new_string(JSContext *ctx, const char *s) { return JS_NewString(ctx, s); }
const char *qjs_atom_to_cstring(JSContext *ctx, JSAtom a) { return JS_AtomToCString(ctx, a); }
