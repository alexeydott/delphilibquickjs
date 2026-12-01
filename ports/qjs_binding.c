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

/* Return a borrowed span valid until the next engine call. */
int qjs_byte_span(JSContext *ctx, JSValue value, const uint8_t **data, size_t *length)
{
    JSValue buffer = value;
    size_t offset = 0, size, view_length = 0;
    int view = JS_GetTypedArrayType(value) == JS_TYPED_ARRAY_UINT8;
    if (view) {
        buffer = JS_GetTypedArrayBuffer(ctx, value, &offset, &view_length, NULL);
        if (JS_IsException(buffer))
            return -1;
    }
    int rc = -1;
    if (!JS_IsArrayBuffer(buffer)) {
        JS_ThrowTypeError(ctx, "expected an ArrayBuffer or Uint8Array backed by an ArrayBuffer");
    } else {
        const uint8_t *base = JS_GetArrayBuffer(ctx, &size, buffer);
        if (base || !JS_HasException(ctx)) {
            if (view && (offset > size || view_length > size - offset)) {
                JS_ThrowRangeError(ctx, "byte view outside its buffer");
            } else {
                *length = view ? view_length : size;
                *data = *length ? base + offset : NULL;
                rc = 0;
            }
        }
    }
    if (view)
        JS_FreeValue(ctx, buffer);
    return rc;
}

/* JS_ToBigInt64 returns the low word. Verify it against the original BigInt. */
int qjs_try_bigint64(JSContext *ctx, JSValue value, int is_unsigned, uint64_t *out)
{
    int64_t low;
    *out = 0;
    if (!JS_IsBigInt(ctx, value))
        return 0;
    if (JS_ToBigInt64(ctx, &low, value) < 0)
        return -1;
    JSValue candidate = is_unsigned ? JS_NewBigUint64(ctx, (uint64_t)low)
                                    : JS_NewBigInt64(ctx, low);
    if (JS_IsException(candidate))
        return -1;
    int equal = JS_SameValue(ctx, candidate, value);
    JS_FreeValue(ctx, candidate);
    if (equal)
        *out = (uint64_t)low;
    return equal;
}

/* Both static and dynamic imports accept just the type attribute. QuickJS
   supplies a plain object with own string keys and string values. */
int qjs_check_import_keys(JSContext *ctx, void *opaque, JSValue attrs)
{
    JSPropertyEnum *keys;
    uint32_t count;
    if (JS_IsUndefined(attrs))
        return 0;
    if (JS_GetOwnPropertyNames(ctx, &keys, &count, attrs, JS_GPN_STRING_MASK) < 0)
        return -1;
    JSAtom type = JS_NewAtom(ctx, "type");
    int rc = type == JS_ATOM_NULL ? -1 : 0;
    for (uint32_t i = 0; rc == 0 && i < count; ++i) {
        if (keys[i].atom != type) {
            JS_ThrowTypeError(ctx, "unsupported import attribute");
            rc = -1;
        }
    }
    JS_FreeAtom(ctx, type);
    JS_FreePropertyEnum(ctx, keys, count);
    return rc;
}

int qjs_module_kind(JSContext *ctx, JSValue attrs)
{
    if (JS_IsUndefined(attrs))
        return 0;
    JSValue type = JS_GetPropertyStr(ctx, attrs, "type");
    if (JS_IsUndefined(type))
        return 0;
    if (JS_IsException(type))
        return -1;
    size_t len;
    const char *name = JS_ToCStringLen(ctx, &len, type);
    JS_FreeValue(ctx, type);
    if (!name)
        return -1;
    int json = len == 4 && !memcmp(name, "json", 4);
    JS_FreeCString(ctx, name);
    if (!json)
        JS_ThrowTypeError(ctx, "unsupported module type");
    return json ? 1 : -1;
}

static int init_json_module(JSContext *ctx, JSModuleDef *m)
{
    return JS_SetModuleExport(ctx, m, "default", JS_GetModulePrivateValue(ctx, m));
}

JSModuleDef *qjs_parse_json_module(JSContext *ctx, const char *name,
                                   const char *source, size_t length)
{
    JSValue value = JS_ParseJSON(ctx, source, length, name);
    if (JS_IsException(value))
        return NULL;
    JSModuleDef *m = JS_NewCModule(ctx, name, init_json_module);
    if (m && JS_AddModuleExport(ctx, m, "default") < 0) {
        JS_FreeValue(ctx, JS_MKPTR(JS_TAG_MODULE, m));
        m = NULL;
    }
    if (m)
        JS_SetModulePrivateValue(ctx, m, value);
    else
        JS_FreeValue(ctx, value);
    return m;
}
