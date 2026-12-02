/// <summary>
///   Low level bindings to the statically linked QuickJS engine.
/// </summary>
/// <remarks>
///   This unit is deliberately thin: types, constants and static links to
///   lib/&lt;arch&gt;/*.o. Applications use the managed interfaces declared in QuickJS.
///
///   On all supported targets the engine passes JSValue as an eight-byte scalar.
///   The C bridge in ports/qjs_binding.c uses QuickJS header operations to
///   inspect tags, construct values and manage native references.
///
/// </remarks>
unit QuickJS.Internal.Api;

{$M+}

interface

uses
  System.SysUtils;

type
  /// <summary>Opaque handle to a QuickJS heap and job queue.</summary>
  PJSRuntime = Pointer;
  /// <summary>Opaque handle to a global execution environment within a runtime.</summary>
  PJSContext = Pointer;
  /// <summary>Output location for a native context handle, for example the context of a pending job.</summary>
  PPJSContext = ^PJSContext;

  /// <summary>64 bit NaN boxed value; JS_TAG_* tells what is inside</summary>
  JSValue = UInt64;
  /// <summary>Pointer to a native JS value or the start of a contiguous value array.</summary>
  PJSValue = ^JSValue;
  /// <summary>Borrowed JS value passed by value across the C ABI.</summary>
  JSValueConst = JSValue;
  /// <summary>Pointer to borrowed JS values, commonly the arguments to a native callback.</summary>
  PJSValueConst = ^JSValueConst;

  /// <summary>C int used as a QuickJS boolean.</summary>
  JS_BOOL = Integer;
  /// <summary>Pointer to a native QuickJS boolean.</summary>
  PJS_BOOL = ^JS_BOOL;
  /// <summary>Output pointer for a signed 32-bit conversion.</summary>
  Pint32 = ^Integer;
  /// <summary>Output pointer for an IEEE 754 double conversion.</summary>
  Pdouble = ^Double;

  /// <summary>callback used by JS_NewCFunctionData based host functions</summary>
  TJSCFunctionData = function(ctx: PJSContext; this_val: JSValueConst;
    argc: Integer; argv: PJSValueConst; magic: Integer;
    data: PJSValueConst): JSValue; cdecl;

  /// <summary>plain C function signature, used with JS_NewCFunction2</summary>
  TJSCFunction = function(ctx: PJSContext; this_val: JSValueConst;
    argc: Integer; argv: PJSValueConst; magic: Integer): JSValue; cdecl;

  /// <summary>host cleanup hook of a JS_NewCFunctionData object: called once, with the
  /// opaque value, when the function object is collected or the runtime dies;
  /// it runs inside the collector and must not call back into the engine</summary>
  TJSCFunctionFinalizer = procedure(opaque: Pointer); cdecl;

  /// <summary>Resolves a module specifier relative to the importing module and returns an engine-allocated name, or nil on failure.</summary>
  JSModuleNormalizeFunc = function(ctx: PJSContext;
    module_base_name: PAnsiChar; module_name: PAnsiChar;
    opaque: Pointer): PAnsiChar; cdecl;

  /// <summary>Opaque native module definition associated with a context.</summary>
  PJSModuleDef = Pointer;
  /// <summary>Loads a normalized module name for ctx. Return its module definition, or nil with a pending exception.</summary>
  JSModuleLoaderFunc = function(ctx: PJSContext; module_name: PAnsiChar;
    opaque: Pointer): PJSModuleDef; cdecl;

  /// <summary>Loads a module with the import attributes supplied by QuickJS.</summary>
  JSModuleLoaderFunc2 = function(ctx: PJSContext; name: PAnsiChar; opaque: Pointer;
    attrs: JSValue): PJSModuleDef; cdecl;
  /// <summary>Validates the property names of an import attributes object.</summary>
  JSModuleCheckAttributes = function(ctx: PJSContext; opaque: Pointer; attrs: JSValue): Integer; cdecl;
  /// <summary>Receives borrowed Promise and reason values on a rejection or a late handler.</summary>
  JSRejectionTracker = procedure(ctx: PJSContext; promise, reason: JSValue;
    handled: Integer; opaque: Pointer); cdecl;

  /// <summary>Called periodically by the runtime. Return nonzero to interrupt execution.</summary>
  JSInterruptHandler = function(rt: PJSRuntime; opaque: Pointer): Integer; cdecl;

  /// <summary>Native job executed with borrowed arguments from the runtime job queue.</summary>
  JSJobFunc = function(ctx: PJSContext; argc: Integer;
    argv: PJSValueConst): JSValue; cdecl;

  /// <summary>opaque class identity; allocated once per class with JS_NewClassID</summary>
  JSClassID = UInt32;
  /// <summary>Pointer to a native class identifier assigned by JS_NewClassID.</summary>
  PJSClassID = ^JSClassID;

  /// <summary>called by the engine when an object of the class is freed</summary>
  JSClassFinalizer = procedure(rt: PJSRuntime; val: JSValue); cdecl;
  /// <summary>called by the engine while marking an object of the class</summary>
  JSClassGCMark = procedure(rt: PJSRuntime; val: JSValue;
    mark_func: Pointer); cdecl;

  /// <summary>JSClassDef, quickjs.h; unused hooks are left nil</summary>
  JSClassDef = record
    /// <summary>Null-terminated name used when registering this engine class.</summary>
    class_name: PAnsiChar;
    /// <summary>Optional callback that releases the object's host resources during collection.</summary>
    finalizer: JSClassFinalizer;
    /// <summary>Optional callback that marks JS values reachable through native class data.</summary>
    gc_mark: JSClassGCMark;
    /// <summary>Optional native call hook for callable instances of the class.</summary>
    call: Pointer;
    /// <summary>Optional pointer to the native exotic-property methods table.</summary>
    exotic: Pointer;
  end;
  /// <summary>Pointer to the C-compatible class descriptor.</summary>
  PJSClassDef = ^JSClassDef;

const
  /// <summary>Native tag for an uninitialized binding.</summary>
  JS_TAG_UNINITIALIZED   = 4;
  /// <summary>Native tag for an inline signed integer.</summary>
  JS_TAG_INT             = 0;
  /// <summary>Native tag for a Boolean.</summary>
  JS_TAG_BOOL            = 1;
  /// <summary>Native tag for null.</summary>
  JS_TAG_NULL            = 2;
  /// <summary>Native tag for undefined.</summary>
  JS_TAG_UNDEFINED       = 3;
  /// <summary>Native tag for an internal catch target.</summary>
  JS_TAG_CATCH_OFFSET    = 5;
  /// <summary>Native tag for the pending-exception sentinel.</summary>
  JS_TAG_EXCEPTION       = 6;
  /// <summary>Native tag for a floating-point Number.</summary>
  JS_TAG_FLOAT64         = 8;
  /// <summary>Native tag for an object.</summary>
  JS_TAG_OBJECT          = -1;
  /// <summary>Native tag for compiled function bytecode.</summary>
  JS_TAG_FUNCTION_BYTECODE = -2;
  /// <summary>Native tag for a compiled module.</summary>
  JS_TAG_MODULE          = -3;
  /// <summary>Native tag for a string.</summary>
  JS_TAG_STRING          = -5;
  /// <summary>Native tag for a symbol.</summary>
  JS_TAG_SYMBOL          = -6;
  /// <summary>Native tag for a short inline BigInt.</summary>
  JS_TAG_SHORT_BIG_INT   = 7;
  /// <summary>Native tag for a BigInt.</summary>
  JS_TAG_BIG_INT         = -7;
  /// <summary>Native tag for a string rope.</summary>
  JS_TAG_STRING_ROPE     = -4;

  /// <summary>Evaluate top-level script code in the global environment.</summary>
  JS_EVAL_TYPE_GLOBAL   = 0;
  /// <summary>Evaluate the source as an ES module.</summary>
  JS_EVAL_TYPE_MODULE   = 1;
  /// <summary>Internal interpreter mode for a direct eval call.</summary>
  JS_EVAL_TYPE_DIRECT   = 2;
  /// <summary>Internal interpreter mode for an indirect eval call.</summary>
  JS_EVAL_TYPE_INDIRECT = 3;
  /// <summary>Mask selecting the evaluation mode from an engine flags word.</summary>
  JS_EVAL_TYPE_MASK     = 3;

  /// <summary>Force strict evaluation semantics.</summary>
  JS_EVAL_FLAG_STRICT            = 1 shl 3;
  /// <summary>Compile in the engine's strip mode, omitting debug information.</summary>
  JS_EVAL_FLAG_STRIP             = 1 shl 4;
  /// <summary>Return compiled code or a compiled module without executing it.</summary>
  JS_EVAL_FLAG_COMPILE_ONLY      = 1 shl 5;
  /// <summary>Omit stack frames preceding this evaluation from error backtraces.</summary>
  JS_EVAL_FLAG_BACKTRACE_BARRIER = 1 shl 6;

  /// <summary>Permit serialization of engine-specific bytecode.</summary>
  JS_WRITE_OBJ_BYTECODE = 1 shl 0;
  /// <summary>Write serialized data in the opposite byte order.</summary>
  JS_WRITE_OBJ_BSWAP    = 1 shl 1;
  /// <summary>allows SharedArrayBuffer in the serialised graph</summary>
  JS_WRITE_OBJ_SAB      = 1 shl 2;
  /// <summary>allows object references (shared/cyclic objects)</summary>
  JS_WRITE_OBJ_REFERENCE = 1 shl 3;

  /// <summary>Permit the reader to load engine-specific bytecode.</summary>
  JS_READ_OBJ_BYTECODE  = 1 shl 0;
  /// <summary>avoids duplicating the buffer; the caller keeps the data alive</summary>
  JS_READ_OBJ_ROM_DATA  = 1 shl 1;
  /// <summary>Permit the reader to restore shared array buffers.</summary>
  JS_READ_OBJ_SAB       = 1 shl 2;
  /// <summary>Permit references to objects already read from the same graph.</summary>
  JS_READ_OBJ_REFERENCE = 1 shl 3;

  /// <summary>Generic native callback convention with receiver, argument count and arguments.</summary>
  JS_CFUNC_generic   = 0;
  /// <summary>Native callback convention with an additional integer discriminator.</summary>
  JS_CFUNC_generic_magic = 1;

  /// <summary>Allow deletion or redefinition of the property.</summary>
  JS_PROP_CONFIGURABLE = 1 shl 0;
  /// <summary>Request a pending exception when a property assignment is rejected.</summary>
  JS_PROP_THROW        = 1 shl 14;
  /// <summary>Allow assignment to the data property.</summary>
  JS_PROP_WRITABLE     = 1 shl 1;
  /// <summary>Include the property in enumerable property traversal.</summary>
  JS_PROP_ENUMERABLE   = 1 shl 2;

{$IFDEF WIN32}
  /// <summary>Architecture-specific prefix used when linking C symbols.</summary>
  JS_SYM_PREFIX = '_';
{$ELSE}
  /// <summary>Architecture-specific prefix used when linking C symbols.</summary>
  JS_SYM_PREFIX = '';
{$ENDIF}

{$IF defined(WIN32) or defined(WIN64)}
  {$I quickjs.objects.inc}
{$ELSEIF defined(LINUX) and defined(CPUX64)}
  /// <summary>Linux ELF object containing the engine and flat C bindings.</summary>
  JS_ENGINE_OBJECT = 'quickjs2.o';
  /// <summary>Linux ELF object containing the host port.</summary>
  JS_PORT_OBJECT = 'qjs_port.o';
{$ELSE}
  {$MESSAGE ERROR 'QuickJS.Internal.Api supports Win32, Win64 and Linux x86-64'}
{$IFEND}

/// <summary>tag of a JSValue, normalised like JS_VALUE_GET_TAG</summary>
function qjs_tag(v: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_tag';
/// <summary>pointer stored in a JSValue (JS_VALUE_GET_PTR)</summary>
function qjs_ptr(v: JSValue): Pointer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_ptr';
/// <summary>true when the value carries a reference count</summary>
function qjs_has_refcount(v: JSValue): LongBool; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_has_refcount';
/// <summary>true when the tag is JS_TAG_EXCEPTION</summary>
function qjs_is_exception(v: JSValue): LongBool; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_is_exception';
/// <summary>JS_MKVAL: builds a value from a tag and a 32 bit payload</summary>
function qjs_mkval(tag: Integer; value: UInt32): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_mkval';
/// <summary>JS_NewInt32 replacement (static inline in quickjs.h)</summary>
function qjs_new_int32(value: Integer): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_new_int32';
/// <summary>JS_NewBool replacement</summary>
function qjs_new_bool(value: LongBool): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_new_bool';
/// <summary>JS_NewFloat64 replacement, including NaN/Infinity normalisation</summary>
function qjs_new_float64(value: Double): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_new_float64';
/// <summary>JS_VALUE_GET_FLOAT64 replacement</summary>
function qjs_get_float64(v: JSValue): Double; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_get_float64';
/// <summary>JS_DupValue replacement (no linkable symbol in the engine)</summary>
function qjs_dup_value(ctx: PJSContext; v: JSValue): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_dup_value';
/// <summary>the undefined value</summary>
function qjs_undefined: JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_undefined';
/// <summary>the null value</summary>
function qjs_null: JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_null';

// ---------------------------------------------------------------------------
// engine entry points used by this binding
// ---------------------------------------------------------------------------

/// <summary>Creates a native runtime. Returns nil on allocation failure.</summary>
function JS_NewRuntime: PJSRuntime; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewRuntime';
/// <summary>Destroys the runtime after its outstanding native context and value references have been released.</summary>
procedure JS_FreeRuntime(rt: PJSRuntime); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_FreeRuntime';
/// <summary>Creates a context in rt and returns its owned handle, or nil on failure.</summary>
function JS_NewContext(rt: PJSRuntime): PJSContext; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewContext';
/// <summary>Releases the caller's native context reference.</summary>
procedure JS_FreeContext(ctx: PJSContext); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_FreeContext';
/// <summary>Resolves a C ABI export from a host-owned optional DyBase module.</summary>
type TJSStorageLookup = function(Module: NativeUInt; Symbol: PAnsiChar): Pointer; cdecl;
/// <summary>Validates and binds the optional storage backend. Serialize first-time binding across runtimes.</summary>
function JS_BindStorageBackend(Module: NativeUInt; Lookup: TJSStorageLookup): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_BindStorageBackend';
/// <summary>Registers the storage ES module in a single native context.</summary>
function JS_InstallStorage(ctx: PJSContext): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_InstallStorage';
/// <summary>Flushes storage after a collection or commits and closes every file when Closing is one. A negative result sets a JS exception.</summary>
function JS_StorageCheckpoint(ctx: PJSContext; Closing: Integer): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_StorageCheckpoint';
/// <summary>Sets the maximum number of bytes the runtime allocator may use.</summary>
procedure JS_SetMemoryLimit(rt: PJSRuntime; limit: NativeUInt); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetMemoryLimit';
/// <summary>Records the current thread's stack top for runtime stack-limit checks.</summary>
procedure JS_UpdateStackTop(rt: PJSRuntime); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_UpdateStackTop';
/// <summary>Sets the runtime's interpreter stack budget in bytes.</summary>
procedure JS_SetMaxStackSize(rt: PJSRuntime; stack_size: NativeUInt); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetMaxStackSize';
/// <summary>Installs or clears the runtime interrupt callback and its host state.</summary>
procedure JS_SetInterruptHandler(rt: PJSRuntime; cb: JSInterruptHandler; opaque: Pointer); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetInterruptHandler';
/// <summary>Runs cycle collection for the native runtime.</summary>
procedure JS_RunGC(rt: PJSRuntime); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_RunGC';
/// <summary>Writes engine memory statistics to caller-provided JSMemoryUsage storage.</summary>
procedure JS_ComputeMemoryUsage(rt: PJSRuntime; usage: Pointer); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ComputeMemoryUsage';

/// <summary>Returns an owned reference to the global object.</summary>
function JS_GetGlobalObject(ctx: PJSContext): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetGlobalObject';
/// <summary>Evaluates input_len bytes of terminated source as a script or module. Returns an owned value or the exception sentinel.</summary>
function JS_Eval(ctx: PJSContext; input: PAnsiChar; input_len: NativeUInt;
  filename: PAnsiChar; eval_flags: Integer): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_Eval';
/// <summary>Evaluates script or module source with the supplied receiver.</summary>
function JS_EvalThis(ctx: PJSContext; this_obj: JSValue; input: PAnsiChar;
  input_len: NativeUInt; filename: PAnsiChar; eval_flags: Integer): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_EvalThis';
/// <summary>Consumes a compiled function or module and returns the owned result or an exception.</summary>
function JS_EvalFunction(ctx: PJSContext; fun_obj: JSValue): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_EvalFunction';
/// <summary>Takes the pending exception from the context. Release the returned value after inspection.</summary>
function JS_GetException(ctx: PJSContext): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetException';
/// <summary>Transfers obj to the engine as the pending exception and returns the exception sentinel.</summary>
function JS_Throw(ctx: PJSContext; obj: JSValue): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_Throw';
/// <summary>Creates a pending TypeError from a C format string and returns the exception sentinel.</summary>
function JS_ThrowTypeError(ctx: PJSContext; fmt: PAnsiChar): JSValue; cdecl; varargs; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ThrowTypeError';
/// <summary>Creates an owned JavaScript Error object or returns the exception sentinel.</summary>
function JS_NewError(ctx: PJSContext): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewError';
/// <summary>Tests whether val is a native Error object.</summary>
function JS_IsError(ctx: PJSContext; val: JSValue): JS_BOOL; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_IsError';

/// <summary>Returns an allocated UTF-8 or CESU-8 representation and optionally its byte length. Release it with JS_FreeCString.</summary>
function JS_ToCStringLen2(ctx: PJSContext; plen: PNativeUInt; val: JSValue;
  cesu8: JS_BOOL): PAnsiChar; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ToCStringLen2';
/// <summary>Releases a string buffer obtained from QuickJS string or atom conversion.</summary>
procedure JS_FreeCString(ctx: PJSContext; ptr: PAnsiChar); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_FreeCString';
/// <summary>Releases one owned native value using the engine reference-counting API.</summary>
procedure qjs_free_value(ctx: PJSContext; v: JSValue); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_free_value';

/// <summary>Releases an owned reference on its heap independently of the originating context.</summary>
procedure qjs_free_value_rt(rt: PJSRuntime; v: JSValue); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_free_value_rt';
/// <summary>Creates a native Promise and writes two owned resolving functions on success.</summary>
function JS_NewPromiseCapability(ctx: PJSContext; functions: PJSValue): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewPromiseCapability';
/// <summary>Returns -1 for a non-Promise or the native pending, fulfilled or rejected state.</summary>
function JS_PromiseState(ctx: PJSContext; v: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_PromiseState';
/// <summary>Returns an owned reference to a Promise's fulfillment value or rejection reason.</summary>
function JS_PromiseResult(ctx: PJSContext; v: JSValue): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_PromiseResult';
/// <summary>Parses strict JSON from a NUL-terminated UTF-8 buffer with explicit byte length.</summary>
function JS_ParseJSON(ctx: PJSContext; buf: PAnsiChar; len: NativeUInt; filename: PAnsiChar): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ParseJSON';
/// <summary>Returns JSON text, undefined or an exception, using the intrinsic serializer.</summary>
function JS_JSONStringify(ctx: PJSContext; v, replacer, space: JSValue): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_JSONStringify';

// --- host port ABI (ports/qjs_port.h), the object is linked above -----------
/// <summary>installs the host callbacks; 0 on success, -1 on a bad table</summary>
function qjs_port_init(host: Pointer): Integer; cdecl; external
  {$IFDEF LINUX} object JS_PORT_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_port_init';
/// <summary>clears the host callbacks (no JS allocations may follow)</summary>
procedure qjs_port_shutdown; cdecl; external
  {$IFDEF LINUX} object JS_PORT_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_port_shutdown';
/// <summary>text of the last port-level error</summary>
function qjs_port_last_error: PAnsiChar; cdecl; external
  {$IFDEF LINUX} object JS_PORT_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_port_last_error';
/// <summary>identification string of the port layer</summary>
function qjs_port_version: PAnsiChar; cdecl; external
  {$IFDEF LINUX} object JS_PORT_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_port_version';

/// <summary>Converts val to a signed 32-bit integer in pres. Negative status indicates an exception.</summary>
function JS_ToInt32(ctx: PJSContext; pres: Pint32; val: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ToInt32';
/// <summary>Converts val to a signed 64-bit integer in pres. Negative status indicates an exception.</summary>
function JS_ToInt64(ctx: PJSContext; pres: PInt64; val: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ToInt64';
/// <summary>Converts val to double in pres. Negative status indicates an exception.</summary>
function JS_ToFloat64(ctx: PJSContext; pres: Pdouble; val: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ToFloat64';
/// <summary>Returns zero or one for JavaScript truthiness, or a negative value on error.</summary>
function JS_ToBool(ctx: PJSContext; val: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ToBool';
/// <summary>Applies JavaScript string conversion and returns an owned JS string or exception.</summary>
function JS_ToString(ctx: PJSContext; val: JSValue): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ToString';

/// <summary>Creates an owned ordinary object with the context's default object prototype.</summary>
function JS_NewObject(ctx: PJSContext): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewObject';
/// <summary>Creates an owned object of a registered native class.</summary>
function JS_NewObjectClass(ctx: PJSContext; class_id: Integer): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewObjectClass';
/// <summary>Allocates a class identifier if the supplied slot is zero. Returns the identifier in the slot.</summary>
function JS_NewClassID(pclass_id: PJSClassID): JSClassID; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewClassID';
/// <summary>Tests whether class_id is registered in rt.</summary>
function JS_IsRegisteredClass(rt: PJSRuntime; class_id: JSClassID): JS_BOOL; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_IsRegisteredClass';
/// <summary>Returns the object's prototype as an owned JS value or an exception.</summary>
function JS_GetPrototype(ctx: PJSContext; obj: JSValueConst): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetPrototype';
/// <summary>Registers a class definition on this runtime. A negative result indicates failure.</summary>
function JS_NewClass(rt: PJSRuntime; class_id: JSClassID; class_def: PJSClassDef): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewClass';
/// <summary>Transfers obj to the context as the prototype for this class.</summary>
procedure JS_SetClassProto(ctx: PJSContext; class_id: JSClassID; obj: JSValue); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetClassProto';
/// <summary>Associates a borrowed host pointer with a native object.</summary>
procedure JS_SetOpaque(obj: JSValue; opaque: Pointer); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetOpaque';
/// <summary>Returns the host pointer for a matching class, otherwise nil.</summary>
function JS_GetOpaque(obj: JSValue; class_id: JSClassID): Pointer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetOpaque';
/// <summary>Creates an owned empty JavaScript array.</summary>
function JS_NewArray(ctx: PJSContext): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewArray';
/// <summary>Copies len bytes of UTF-8 text into an owned JavaScript string, preserving embedded nulls.</summary>
function JS_NewStringLen(ctx: PJSContext; str: PAnsiChar; len: NativeUInt): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewStringLen';
/// <summary>Copies a null-terminated UTF-8 string into an owned JavaScript string.</summary>
function JS_NewString(ctx: PJSContext; str: PAnsiChar): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_new_string';
/// <summary>Constructs a native JavaScript Number from a signed 64-bit integer.</summary>
function qjs_new_int64(ctx: PJSContext; value: Int64): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_new_int64';
/// <summary>Creates a JavaScript BigInt from the complete unsigned 64-bit value.</summary>
function JS_NewBigUint64(ctx: PJSContext; value: UInt64): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewBigUint64';
/// <summary>Creates a JavaScript BigInt from the signed 64-bit value.</summary>
function JS_NewBigInt64(ctx: PJSContext; value: Int64): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewBigInt64';

/// <summary>Reads a property using a null-terminated UTF-8 key. Returns an owned value or exception.</summary>
function JS_GetPropertyStr(ctx: PJSContext; this_obj: JSValue; prop: PAnsiChar): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetPropertyStr';
/// <summary>Assigns val under a null-terminated UTF-8 key and consumes val, including on failure.</summary>
function JS_SetPropertyStr(ctx: PJSContext; this_obj: JSValue; prop: PAnsiChar; val: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetPropertyStr';
/// <summary>Reads an unsigned integer property index. Returns an owned value or exception.</summary>
function JS_GetPropertyUint32(ctx: PJSContext; this_obj: JSValue; idx: UInt32): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetPropertyUint32';
/// <summary>Tests for a property identified by an atom, including inherited properties. Negative status indicates an exception.</summary>
function JS_HasProperty(ctx: PJSContext; this_obj: JSValue; prop: UInt32): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_HasProperty';
/// <summary>Tests whether the value is an array. A negative result indicates an exception.</summary>
function JS_IsArray(ctx: PJSContext; val: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_IsArray';
/// <summary>Tests whether the engine can call the supplied value.</summary>
function JS_IsFunction(ctx: PJSContext; val: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_IsFunction';

/// <summary>Calls func_obj with a borrowed receiver and arguments. Returns an owned result or exception.</summary>
function JS_Call(ctx: PJSContext; func_obj: JSValue; this_obj: JSValue;
  argc: Integer; argv: PJSValueConst): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_Call';
/// <summary>Calls the method named by atom with this_val as its receiver.</summary>
function JS_Invoke(ctx: PJSContext; this_val: JSValue; atom: Integer;
  argc: Integer; argv: PJSValueConst): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_Invoke';

/// <summary>Creates a native JS function with the supplied name, advertised arity, calling convention and magic value.</summary>
function JS_NewCFunction2(ctx: PJSContext; func: TJSCFunction; name: PAnsiChar;
  length: Integer; cproto: Integer; magic: Integer): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewCFunction2';
/// <summary>Creates a host function and retains the supplied JS data values for its callbacks.</summary>
function JS_NewCFunctionData(ctx: PJSContext; func: TJSCFunctionData;
  length: Integer; magic: Integer; data_len: Integer;
  data: PJSValueConst): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewCFunctionData';
/// <summary>host finalizer of a JS_NewCFunctionData object; 0 on success,
/// -1 with a pending TypeError for any other object</summary>
function JS_SetCFunctionFinalizer(ctx: PJSContext; func_obj: JSValueConst;
  finalizer: TJSCFunctionFinalizer; opaque: Pointer): Integer; cdecl;
  external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetCFunctionFinalizer';

/// <summary>Queues a native job and retains its arguments until execution or cancellation.</summary>
function JS_EnqueueJob(ctx: PJSContext; job_func: JSJobFunc; argc: Integer;
  argv: PJSValueConst): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_EnqueueJob';
/// <summary>Runs the next job and reports its context. Returns one for success, zero for an empty queue or a negative value for an exception.</summary>
function JS_ExecutePendingJob(rt: PJSRuntime; pctx: PPJSContext): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ExecutePendingJob';
/// <summary>Removes queued jobs belonging to ctx and releases their arguments.</summary>
procedure JS_CancelPendingJobs(ctx: PJSContext); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_CancelPendingJobs';
/// <summary>Borrows the context of the next job, or returns nil for an empty queue.</summary>
function JS_PeekPendingJobContext(rt: PJSRuntime): PJSContext; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_PeekPendingJobContext';
/// <summary>Returns nonzero while the runtime has a job waiting to execute.</summary>
function JS_IsJobPending(rt: PJSRuntime): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_IsJobPending';

/// <summary>Installs the module normalizer, loader and shared host pointer for the runtime.</summary>
procedure JS_SetModuleLoaderFunc(rt: PJSRuntime; module_normalize: JSModuleNormalizeFunc;
  module_loader: JSModuleLoaderFunc; opaque: Pointer); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetModuleLoaderFunc';
/// <summary>Installs the attribute-aware loader and key validator for this heap.</summary>
procedure JS_SetModuleLoaderFunc2(rt: PJSRuntime; normalize: JSModuleNormalizeFunc;
  loader: JSModuleLoaderFunc2; check: JSModuleCheckAttributes; opaque: Pointer); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetModuleLoaderFunc2';
/// <summary>Accepts the type attribute and rejects other keys with a pending exception.</summary>
function qjs_check_import_keys(ctx: PJSContext; opaque: Pointer; attrs: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_check_import_keys';
/// <summary>Returns zero for JavaScript, one for strict JSON and minus one on error.</summary>
function qjs_module_kind(ctx: PJSContext; attrs: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_module_kind';
/// <summary>Parses a strict JSON document as a default-only module, or returns nil on error.</summary>
function qjs_parse_json_module(ctx: PJSContext; name, source: PAnsiChar; length: NativeUInt): PJSModuleDef; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_parse_json_module';
/// <summary>Installs a native Promise transition hook, or nil to turn tracking off.</summary>
procedure JS_SetHostPromiseRejectionTracker(rt: PJSRuntime; callback: JSRejectionTracker; opaque: Pointer); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetHostPromiseRejectionTracker';
/// <summary>Creates a Uint8Array whose storage is a copy of the supplied bytes.</summary>
function JS_NewUint8ArrayCopy(ctx: PJSContext; data: PByte; length: NativeUInt): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewUint8ArrayCopy';
/// <summary>Borrows the visible bytes of an ordinary ArrayBuffer or Uint8Array until the next engine call.</summary>
function qjs_byte_span(ctx: PJSContext; value: JSValue; out data: PByte; out length: NativeUInt): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_byte_span';
/// <summary>Returns one for an exact conversion, zero for a type or range mismatch and minus one for an engine exception.</summary>
function qjs_try_bigint64(ctx: PJSContext; value: JSValue; is_unsigned: Integer; out bits: UInt64): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_try_bigint64';
/// <summary>Resolves dependencies of a compiled module. A negative result indicates an exception.</summary>
function JS_ResolveModule(ctx: PJSContext; obj: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ResolveModule';
/// <summary>Returns an owned reference to the module's import.meta object.</summary>
function JS_GetImportMeta(ctx: PJSContext; module_obj: PJSModuleDef): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetImportMeta';
/// <summary>Initializes the compiled module's import.meta URL and main flag.</summary>
function qjs_set_import_meta(ctx: PJSContext; func_val: JSValue; is_main: Integer): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_set_import_meta';
/// <summary>Checks source text for module syntax using the engine's module detection heuristic.</summary>
function JS_DetectModule(input: PAnsiChar; input_len: NativeUInt): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_DetectModule';
/// <summary>Borrows the runtime handle associated with ctx.</summary>
function JS_GetRuntime(ctx: PJSContext): PJSRuntime; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetRuntime';
/// <summary>Reads the host pointer attached to ctx.</summary>
function JS_GetContextOpaque(ctx: PJSContext): Pointer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetContextOpaque';
/// <summary>Sets the host pointer attached to ctx without transferring ownership.</summary>
procedure JS_SetContextOpaque(ctx: PJSContext; opaque: Pointer); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetContextOpaque';

/// <summary>Defines an own data property named by an atom and consumes val.</summary>
function JS_DefinePropertyValue(ctx: PJSContext; this_obj: JSValue; prop: UInt32;
  val: JSValue; flags: Integer): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_DefinePropertyValue';
/// <summary>Defines an own data property using a null-terminated name and consumes val.</summary>
function JS_DefinePropertyValueStr(ctx: PJSContext; obj: JSValueConst; name: PAnsiChar;
  val: JSValue; flags: Integer): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_DefinePropertyValueStr';
/// <summary>Defines an accessor property named by an atom and consumes the getter and setter values.</summary>
function JS_DefinePropertyGetSet(ctx: PJSContext; this_obj: JSValue; prop: UInt32;
  getter: JSValue; setter: JSValue; flags: Integer): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_DefinePropertyGetSet';
/// <summary>Reads the atom-named property using receiver for accessor calls. Returns an owned value or an exception.</summary>
function JS_GetPropertyInternal(ctx: PJSContext; obj: JSValue; atom: UInt32;
  receiver: JSValue; throw_ref_error: JS_BOOL): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetPropertyInternal';
/// <summary>Assigns the atom-named property using the supplied flags and consumes value.</summary>
function JS_SetPropertyInternal(ctx: PJSContext; obj: JSValue; atom: UInt32;
  value, receiver: JSValue; flags: Integer): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetPropertyInternal';
/// <summary>Interns len bytes of UTF-8 and returns an owned atom, or zero on failure.</summary>
function JS_NewAtomLen(ctx: PJSContext; name: PAnsiChar; len: NativeUInt): UInt32; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewAtomLen';
/// <summary>Interns a null-terminated UTF-8 name and returns an owned atom, or zero on failure.</summary>
function JS_NewAtom(ctx: PJSContext; name: PAnsiChar): UInt32; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_NewAtom';
/// <summary>Releases a reference obtained by interning a name.</summary>
procedure JS_FreeAtom(ctx: PJSContext; atom: UInt32); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_FreeAtom';

// --- debugger (CONFIG_DEBUGGER in the vendored fork) ------------------------
type
  /// <summary>Native per-line debugger callback receiving the source file atom, line and program counter.</summary>
  TJSDebuggerLineEvent = function(ctx: PJSContext; fileName: UInt32;
    lineNo: UInt32; pc: PByte): JS_BOOL; cdecl;
  /// <summary>One entry of a borrowed compilation map. Fields are 32-bit C values.</summary>
  TJSDebuggerPoint = record
    /// <summary>One-based source line.</summary>
    Line: UInt32;
    /// <summary>One-based UTF-16 column.</summary>
    Column: UInt32;
    /// <summary>Zero for an ordinary position, one for a debugger statement.</summary>
    Kind: UInt32;
  end;
  /// <summary>Pointer to the first entry of a borrowed map.</summary>
  PJSDebuggerPoint = ^TJSDebuggerPoint;
  /// <summary>Receives a successful compilation and its map before any of its code executes.</summary>
  TJSDebuggerSourceEvent = procedure(ctx: PJSContext; SourceId: UInt64;
    FileName: UInt32; Points: PJSDebuggerPoint; Count: UInt32); cdecl;
  /// <summary>Receives a reached position before executing the corresponding statement.</summary>
  TJSDebuggerPositionEvent = procedure(ctx: PJSContext; SourceId: UInt64;
    FileName, Line, Column, Kind: UInt32; PC: PByte); cdecl;

/// <summary>Enables or disables line instrumentation for code compiled by the context.</summary>
procedure JS_SetDebuggerMode(ctx: PJSContext; onoff: JS_BOOL); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetDebuggerMode';
/// <summary>Installs or clears the native line callback for a context.</summary>
procedure JS_SetBreakpointHandler(ctx: PJSContext; handler: TJSDebuggerLineEvent); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetBreakpointHandler';
/// <summary>Installs or clears the precise debugger callbacks for a context.</summary>
procedure JS_SetDebuggerHandlers(ctx: PJSContext; Source: TJSDebuggerSourceEvent;
  Position: TJSDebuggerPositionEvent); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_SetDebuggerHandlers';
/// <summary>Reads frame metadata during a position callback. Returned atoms are borrowed.</summary>
function JS_DebuggerGetFrame(ctx: PJSContext; StackIndex: Integer;
  out FrameId, SourceId: UInt64; out FileName, FunctionName: UInt32;
  out Line, Column, IsNative: Integer): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_DebuggerGetFrame';
/// <summary>Evaluates UTF-8 text in a live frame. Returns zero with an owned ResultValue, or minus one with an owned ExceptionValue.</summary>
function JS_DebuggerEvalInFrame(ctx: PJSContext; StackIndex: Integer;
  Input: PAnsiChar; InputLength: NativeUInt; out ResultValue,
  ExceptionValue: JSValue): Integer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_DebuggerEvalInFrame';
/// <summary>Suspends debugger hooks and transfers the pending exception state to the caller until PopInspection.</summary>
function JS_DebuggerPushInspection(ctx: PJSContext; out SavedException: JSValue;
  out Uncatchable: Integer): UInt32; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_DebuggerPushInspection';
/// <summary>Restores the hook depth and consumes the exception state returned by PushInspection.</summary>
procedure JS_DebuggerPopInspection(ctx: PJSContext; PreviousDepth: UInt32;
  SavedException: PJSValueConst; Uncatchable: Integer); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_DebuggerPopInspection';
/// <summary>Converts an atom to a string buffer released with JS_FreeCString.</summary>
function JS_AtomToCString(ctx: PJSContext; atom: UInt32): PAnsiChar; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'qjs_atom_to_cstring';
/// <summary>Returns the number of frames in the current native JS call stack.</summary>
function js_debugger_stack_depth(ctx: PJSContext): UInt32; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'js_debugger_stack_depth';
/// <summary>Builds an owned array of stack frames using the current program counter.</summary>
function js_debugger_build_backtrace(ctx: PJSContext; cur_pc: PByte): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'js_debugger_build_backtrace';
/// <summary>Builds an owned JS object with local variables from the requested stack frame.</summary>
function js_debugger_local_variables(ctx: PJSContext; stack_index: Integer): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'js_debugger_local_variables';
/// <summary>Builds an owned JS object with captured variables from the requested stack frame.</summary>
function js_debugger_closure_variables(ctx: PJSContext; stack_index: Integer): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'js_debugger_closure_variables';
/// <summary>Borrows the native identity pointer of an object value for debugger inspection.</summary>
function js_debugger_get_object_id(val: JSValue): Pointer; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'js_debugger_get_object_id';

// --- object serialisation (JS_WriteObject/JS_ReadObject) -------------------

/// <summary>Serializes obj to an engine-allocated buffer and stores the size in psize. Release the buffer with js_free.</summary>
function JS_WriteObject(ctx: PJSContext; psize: PNativeUInt; obj: JSValue;
  flags: Integer): PByte; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_WriteObject';
/// <summary>Reads buf_len bytes in the QuickJS object format under the specified reader flags.</summary>
function JS_ReadObject(ctx: PJSContext; buf: PByte; buf_len: NativeUInt;
  flags: Integer): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_ReadObject';
/// <summary>Frees memory allocated by this engine context, including buffers returned by JS_WriteObject.</summary>
procedure js_free(ctx: PJSContext; ptr: Pointer); cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'js_free';
/// <summary>Returns an owned reference to the backing buffer and writes the view's byte offset, byte length and element size.</summary>
function JS_GetTypedArrayBuffer(ctx: PJSContext; obj: JSValue; pbyte_offset,
  pbyte_length, pbytes_per_element: PNativeUInt): JSValue; cdecl; external
  {$IFDEF LINUX} object JS_ENGINE_OBJECT {$ENDIF} name JS_SYM_PREFIX + 'JS_GetTypedArrayBuffer';

implementation

end.
