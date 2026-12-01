/// <summary>
///   Object model on top of the QuickJS FFI: runtime, context, values,
///   exceptions, Delphi callback registration and ES modules.
/// </summary>
/// <remarks>
///   TJSRuntime owns its contexts. Each owned JS value is released explicitly.
///   Delphi callback exceptions are translated to JavaScript Error objects.
/// </remarks>
unit QuickJS.Internal.Context;

{$M+}

interface

uses
  System.SysUtils,
  Winapi.Windows,
  System.Generics.Collections,
  QuickJS.Types,
  QuickJS.Internal.Api,
  QuickJS.Internal.Platform;

type
  /// <summary>Native execution environment exposing a global object, host functions and module loading.</summary>
  TJSContext = class;

  /// <summary>Internal interface used by the context to detach its debugger before teardown.</summary>
  IJSNativeDebugger = interface(IUnknown)
    ['{623BA343-5ABB-4250-9B90-E6E77FC51A13}']
    /// <summary>Removes the native debug hooks and severs the attachment to the context.</summary>
    procedure DetachFromContext;
  end;

  /// <summary>Internal interface that owns a Delphi runtime implementation and provides its C handle.</summary>
  IJSNativeRuntime = interface(IUnknown)
    ['{48AF418A-EA5A-4794-99AC-246C8647464E}']
    /// <summary>Returns the borrowed native handle after checking the current runtime thread.</summary>
    function GetHandle: PJSRuntime;
  end;

  /// <summary>Internal interface that owns a Delphi context implementation and provides its C handle.</summary>
  IJSNativeContext = interface(IUnknown)
    ['{0CA28BF2-B5A9-4C0C-A83C-41D22D1CF891}']
    /// <summary>Returns the borrowed native handle after checking the current runtime thread.</summary>
    function GetHandle: PJSContext;
  end;

  /// <summary>Base implementation for a debugger that a context can detach during destruction.</summary>
  TJSContextDebugger = class abstract(TInterfacedObject, IJSNativeDebugger)
  protected
    /// <summary>Removes the native debug hooks and severs the attachment to the context.</summary>
    procedure DetachFromContext; virtual; abstract;
  end;

  /// <summary>borrowed or owned 64 bit JS value; TJSContext.FreeValue releases owned ones</summary>
  TJSValue = record
  private
    FRaw: JSValue;
    FAssigned: Boolean;
    procedure SetRaw(Value: JSValue);
    function GetIsUndefined: Boolean;
  public
    /// <summary>an undefined value</summary>
    class function Undefined: TJSValue; static;
    /// <summary>a null value</summary>
    class function Null: TJSValue; static;
    /// <summary>a number from an Int64</summary>
    class function FromInteger(Value: Int64): TJSValue; static;
    /// <summary>a boolean value</summary>
    class function FromBoolean(Value: Boolean): TJSValue; static;
    /// <summary>a number from a Double</summary>
    class function FromDouble(Value: Double): TJSValue; static;
    /// <summary>Wraps the raw bits without changing their reference count. Ownership follows the source of Raw.</summary>
    class function Wrap(Raw: JSValue): TJSValue; static;

    /// <summary>raw engine value, ready for direct engine API calls</summary>
    property Raw: JSValue read FRaw write SetRaw;
    /// <summary>true for the undefined value</summary>
    property IsUndefined: Boolean read GetIsUndefined;
    /// <summary>true for null</summary>
    function IsNull: Boolean;
    /// <summary>true for a boolean</summary>
    function IsBoolean: Boolean;
    /// <summary>True for Number and BigInt, including compact integer representations.</summary>
    function IsNumber: Boolean;
    /// <summary>true for a string</summary>
    function IsString: Boolean;
    /// <summary>true for an object or a function</summary>
    function IsObject: Boolean;
    /// <summary>true for the exception tag a failed engine call leaves behind</summary>
    function IsException: Boolean;
    /// <summary>the engine tag as a value kind</summary>
    function Kind: TJSValueKind;
    /// <summary>releases an owned value through the engine</summary>
    procedure Release(ctx: TJSContext);
    /// <summary>creates an independent copy through the engine</summary>
    function Clone(ctx: TJSContext): TJSValue;
    /// <summary>text via JS_ToCString (any value); '' when there is no context</summary>
    function AsString(ctx: TJSContext): string;
    /// <summary>integer via JS_ToInt32; raises when not convertible</summary>
    function AsInteger(ctx: TJSContext): Integer;
    /// <summary>64 bit integer via JS_ToInt64; raises when not convertible</summary>
    function AsInt64(ctx: TJSContext): Int64;
    /// <summary>float via JS_ToFloat64; raises when not convertible</summary>
    function AsDouble(ctx: TJSContext): Double;
    /// <summary>boolean via JS_ToBool; raises when not convertible</summary>
    function AsBoolean(ctx: TJSContext): Boolean;
  end;

  /// <summary>host function body: This and Args are borrowed for the call duration</summary>
  TJSCallback = reference to function(const This: TJSValue;
    const Args: array of TJSValue): TJSValue;
  /// <summary>one host function registered with TJSContext.CreateFunction: the engine
  /// finalizer of the JS function object owns this record, the context table
  /// and the call bridge borrow it</summary>
  PQJSCallbackSlot = ^TQJSCallbackSlot;
  /// <summary>Host-function state retained by its JS function until the native finalizer releases it.</summary>
  TQJSCallbackSlot = record
    /// <summary>context that owns the slot; nil once the context started its teardown</summary>
    Context: TJSContext;
    /// <summary>1 based index in the owning context</summary>
    Index: Integer;
    /// <summary>host body, released when the JS function is collected</summary>
    Callback: TJSCallback;
    /// <summary>host object kept alive while the JS function exists</summary>
    Owner: IInterface;
  end;

  /// <summary>Native runtime wrapper managing one engine heap, its contexts and job queue.</summary>
  TJSRuntime = class(TInterfacedObject, IJSNativeRuntime)
  private
    FHandle: PJSRuntime;
    FPortAcquired: Boolean;
    FOwnerThread: TThreadID;
    FContexts: TObjectList<TJSContext>;
    FInterruptCallback: TJSInterruptEvent;
    FLoaderContext: TJSContext;
    FRunningJobs: Integer;
    /// <summary>Returns the borrowed native handle after checking the current runtime thread.</summary>
    function GetHandle: PJSRuntime;
    procedure RefreshInterruptHook;
  protected
    procedure Unregister(ACtx: TJSContext);
    procedure SetLoaderOwner(ACtx: TJSContext);
    procedure ClearLoaderOwner(ACtx: TJSContext);
    function FindContext(Handle: PJSContext): TJSContext;
    function GetContext(Index: Integer): TJSContext;
    function GetContextCount: Integer;
    function GetRunningJobs: Boolean;
  public
    /// <summary>creates an empty runtime with the engine default heap limits</summary>
    constructor Create;
    /// <summary>frees every context still alive, then the runtime itself</summary>
    destructor Destroy; override;
    /// <summary>Rebinds the native runtime under the managed API execution lock.</summary>
    procedure BindThread(Thread: TThreadID);
    /// <summary>JS heap limit in bytes (0 = engine default)</summary>
    procedure SetMemoryLimit(Bytes: NativeUInt);
    /// <summary>interpreter stack limit in bytes (0 = engine default)</summary>
    procedure SetMaxStackSize(Bytes: NativeUInt);
    /// <summary>runs one garbage collection pass over the heap</summary>
    procedure RunGC;
    /// <summary>Runs at most MaxJobs native jobs on this heap and returns the count.</summary>
    function RunJobs(MaxJobs: Integer = MaxInt): Integer;
    /// <summary>abort a long running script: the callback is polled by the engine</summary>
    procedure SetInterruptHandler(const Callback: TJSInterruptEvent);
    /// <summary>creates a context owned by this runtime</summary>
    function NewContext: TJSContext;
    /// <summary>raw JSRuntime handle for the engine API</summary>
    property Handle: PJSRuntime read GetHandle;
    /// <summary>Application callback polled alongside the attached debugger interrupt hooks.</summary>
    property InterruptHandler: TJSInterruptEvent read FInterruptCallback;
    /// <summary>true while this runtime executes promise jobs</summary>
    property RunningJobs: Boolean read GetRunningJobs;
    /// <summary>contexts created by this runtime, in creation order</summary>
    property Contexts[Index: Integer]: TJSContext read GetContext;
    /// <summary>Number of contexts currently registered with this runtime.</summary>
    property ContextCount: Integer read GetContextCount;
  end;

  /// <summary>Native execution environment exposing a global object, host functions and module loading.</summary>
  TJSContext = class(TInterfacedObject, IJSNativeContext)
  private
    FHandle: PJSContext;
    FRuntime: TJSRuntime;
    FOwnsRuntime: Boolean;
    FCallbacks: TList<PQJSCallbackSlot>;
    FFreeSlots: TList<Integer>;
    FFinalizers: TList<TQJSContextFinalizer>;
    FConsoleHandler: TJSConsoleEvent;
    FModuleLoader: TJSResourceLoader;
    FLastError: string;
    FDebugger: TJSContextDebugger;
    FLifetime: TFunc<IInterface>;
    FDebuggerInterrupt: TJSInterruptEvent;
    FRunId: Integer;
    FRunning: Integer;
    FActiveRunId: Integer;
    /// <summary>Returns the borrowed native handle after checking the current runtime thread.</summary>
    function GetHandle: PJSContext;
    function PropertyAtom(const Name: string): UInt32;
    procedure SetDebugger(Value: TJSContextDebugger);
    /// <summary>marks the context busy; a new run id starts when it was idle</summary>
    procedure EnterRun;
    /// <summary>leaves a nested or top level run</summary>
    procedure LeaveRun;
  public
    /// <summary>raises EQuickJSScript for the pending engine exception</summary>
    procedure CheckPending(const FileName: string = '');
    /// <summary>Consumes an owned JavaScript exception and raises EQuickJSScript with its details.</summary>
    procedure RaiseScriptException(ExceptionValue: JSValue; const FileName: string);
  protected
    /// <summary>takes a free table slot and binds it to this context</summary>
    function AllocCallbackSlot(const Callback: TJSCallback;
      const Owner: IInterface): PQJSCallbackSlot;
    /// <summary>returns a collected slot to the free list</summary>
    procedure ReleaseCallbackSlot(Slot: PQJSCallbackSlot);
    function InstallConsoleModule: TJSValue;
  public
    /// <summary>Serializes with the intrinsic JSON encoder and tracks JS callbacks as active execution.</summary>
    function Stringify(const Value: TJSValue; out Text: string): Boolean;
    /// <summary>attaches to an existing runtime (the caller keeps its ownership)</summary>
    constructor Create(ARuntime: TJSRuntime); overload;
    /// <summary>creates a private runtime owned by this context</summary>
    constructor Create; overload;
    /// <summary>frees the context (and its private runtime); detaches debuggers first</summary>
    destructor Destroy; override;
    /// <summary>evaluates script source and returns an owned result; raises
    /// EQuickJSScript when the script throws</summary>
    function Eval(const Source: string; const FileName: string = 'script.js';
      EvalFlags: Integer = JS_EVAL_TYPE_GLOBAL): TJSValue; overload;
    /// <summary>Weak owner lookup used to pin a managed context across a promise job.</summary>
    property AcquireLifetime: TFunc<IInterface> read FLifetime write FLifetime;
    /// <summary>Acquires the managed owner when one is configured. False means teardown has started and the callback must stop.</summary>
    function PinForCallback(out Keep: IInterface): Boolean;
    /// <summary>Borrowed debugger attachment. Only one debugger may attach to a live context.</summary>
    property Debugger: TJSContextDebugger read FDebugger write SetDebugger;
    /// <summary>interrupt poll for the debugger attached to this context</summary>
    procedure SetDebuggerInterrupt(const Callback: TJSInterruptEvent);
    /// <summary>registers a cleanup hook that runs when this context is destroyed</summary>
    procedure AddFinalizer(const AProc: TQJSContextFinalizer);
    /// <summary>evaluates an ES module (import/export allowed)</summary>
    function EvalModule(const Source: string;
      const FileName: string = 'module.mjs'): TJSValue;
    /// <summary>compiles only; the result is a bytecode object, run it with EvalCompiled</summary>
    function Compile(const Source, FileName: string; EvalFlags: Integer): TJSValue;
    /// <summary>runs a bytecode object produced by Compile (or read with JS_ReadObject)</summary>
    function EvalCompiled(const Fun: TJSValue): TJSValue;

    /// <summary>the global object of this context (owned)</summary>
    function GetGlobal: TJSValue;
    /// <summary>reads a global by name (owned); undefined when it does not exist</summary>
    function GetGlobalProperty(const Name: string): TJSValue;
    /// <summary>true while a script, compiled function or JS call is executing</summary>
    function GetRunning: Boolean;
    /// <summary>True while this context executes script code, a JS call or its own promise job.</summary>
    property Running: Boolean read GetRunning;
    /// <summary>current run, or zero while idle; sampled by cross-thread Abort</summary>
    property ActiveRunId: Integer read FActiveRunId;
    /// <summary>generation of the most recent outer call or job</summary>
    property RunId: Integer read FRunId;
    /// <summary>writes a global; the context keeps its own reference</summary>
    procedure SetGlobalProperty(const Name: string; const Value: TJSValue);
    /// <summary>writes a string global</summary>
    procedure SetGlobalString(const Name, Value: string);

    /// <summary>creates an empty object (owned)</summary>
    function NewObject: TJSValue;
    /// <summary>creates an empty array (owned)</summary>
    function NewArray: TJSValue;
    /// <summary>creates a string value (owned)</summary>
    function NewString(const Value: string): TJSValue;
    /// <summary>calls a JS function with args and this; the result is owned</summary>
    function Call(const FunctionValue: TJSValue; const Args: array of TJSValue;
      const ThisValue: TJSValue): TJSValue;
    /// <summary>releases an owned value and clears it to undefined</summary>
    procedure FreeValue(var Value: TJSValue);
    /// <summary>JS_ToCString text of a value</summary>
    function ToString(const Value: TJSValue): string; reintroduce;

    /// <summary>number of host functions whose JS object is still alive</summary>
    function LiveFunctionCount: Integer;
    /// <summary>registers a Delphi closure as a global JS function</summary>
    procedure RegisterFunction(const Name: string; Callback: TJSCallback;
      ArgCount: Integer = 0; const Owner: IInterface = nil); overload;
    /// <summary>registers a Delphi closure as a method on Parent</summary>
    procedure RegisterFunction(const Parent: TJSValue; const Name: string;
      Callback: TJSCallback; ArgCount: Integer = 0;
      const Owner: IInterface = nil); overload;
    /// <summary>creates an owned JS function backed by a Delphi closure; the engine
    /// releases Callback and Owner once the function object is collected</summary>
    function CreateFunction(Callback: TJSCallback; ArgCount: Integer = 0;
      const Owner: IInterface = nil): TJSValue;

    /// <summary>installs a `console` object; lines go to Handler (or to the log)</summary>
    procedure InstallConsole;
    /// <summary>replaces the console output callback</summary>
    procedure OverrideConsole(const Handler: TJSConsoleEvent);

    /// <summary>installs the ES module loader; the callback supplies the sources</summary>
    procedure SetModuleLoader(const Loader: TJSModuleLoader);
    /// <summary>Installs the runtime loader for JavaScript and strict JSON resources. The installing context owns the callback.</summary>
    procedure SetResourceLoader(const Loader: TJSResourceLoader);

    /// <summary>text of the last JavaScript exception</summary>
    property LastError: string read FLastError;
    /// <summary>raw JSContext handle for the engine API</summary>
    property Handle: PJSContext read GetHandle;
    /// <summary>the runtime this context belongs to</summary>
    property Runtime: TJSRuntime read FRuntime;
  end;


/// <summary>Creates an owned JavaScript Error for E with message and delphiError properties. Pass the result to JS_Throw or release it.</summary>
function QuickJSErrorFromException(ctx: PJSContext; E: Exception): JSValue;

implementation

{ ---------------------------------------------------------------------------
  helpers
  --------------------------------------------------------------------------- }

function Utf8Text(const Value: string): UTF8String;
begin
  Result := UTF8Encode(Value);
end;

/// <summary>Converts the Delphi exception to an owned Error. Returns the exception sentinel if constructing the Error fails.</summary>
function QuickJSErrorFromException(ctx: PJSContext; E: Exception): JSValue;
var
  err, prop: JSValue;
  text, msg: UTF8String;
begin
  text := Utf8Text(Format('%s: %s', [E.ClassName, E.Message]));
  msg := Utf8Text(E.Message);
  err := JS_NewError(ctx);
  if qjs_is_exception(err) then
    Exit(err);
  Result := qjs_mkval(JS_TAG_EXCEPTION, 0);
  try
    prop := JS_NewStringLen(ctx, PAnsiChar(msg), Length(msg));
    if qjs_is_exception(prop) then Exit;
    if JS_DefinePropertyValueStr(ctx, err, 'message', prop,
      JS_PROP_WRITABLE or JS_PROP_CONFIGURABLE) < 0 then Exit;
    prop := JS_NewStringLen(ctx, PAnsiChar(text), Length(text));
    if qjs_is_exception(prop) then Exit;
    if JS_DefinePropertyValueStr(ctx, err, 'delphiError', prop,
      JS_PROP_WRITABLE or JS_PROP_CONFIGURABLE or JS_PROP_ENUMERABLE) < 0 then Exit;
    Result := err;
    err := qjs_undefined;
  finally
    qjs_free_value(ctx, err);
  end;
end;

function ThrowHostException(ctx: PJSContext; E: Exception): JSValue;
begin
  Result := QuickJSErrorFromException(ctx, E);
  if not qjs_is_exception(Result) then
    Result := JS_Throw(ctx, Result);
end;

{ ---------------------------------------------------------------------------
  TJSValue
  --------------------------------------------------------------------------- }

procedure TJSValue.SetRaw(Value: JSValue);
begin
  FRaw := Value;
  FAssigned := True;
end;

class function TJSValue.Wrap(Raw: JSValue): TJSValue;
begin
  Result.Raw := Raw;
end;

class function TJSValue.Undefined: TJSValue;
begin
  Result.Raw := qjs_undefined;
end;

class function TJSValue.Null: TJSValue;
begin
  Result.Raw := qjs_null;
end;

class function TJSValue.FromInteger(Value: Int64): TJSValue;
begin
  Result.Raw := qjs_new_int64(nil, Value);
end;

class function TJSValue.FromBoolean(Value: Boolean): TJSValue;
begin
  Result.Raw := qjs_new_bool(Value);
end;

class function TJSValue.FromDouble(Value: Double): TJSValue;
begin
  Result.Raw := qjs_new_float64(Value);
end;

function TJSValue.GetIsUndefined: Boolean;
begin
  Result := FRaw = qjs_undefined;
end;

function TJSValue.IsNull: Boolean;
begin
  Result := FRaw = qjs_null;
end;

function TJSValue.IsBoolean: Boolean;
begin
  Result := qjs_tag(FRaw) = JS_TAG_BOOL;
end;

function TJSValue.IsNumber: Boolean;
begin
  case qjs_tag(FRaw) of
    JS_TAG_INT, JS_TAG_FLOAT64, JS_TAG_BIG_INT, JS_TAG_SHORT_BIG_INT: Result := True;
  else
    Result := False;
  end;
end;

function TJSValue.IsString: Boolean;
begin
  Result := Kind = jvString;
end;

function TJSValue.IsObject: Boolean;
begin
  Result := qjs_tag(FRaw) = JS_TAG_OBJECT;
end;

function TJSValue.IsException: Boolean;
begin
  Result := qjs_is_exception(FRaw);
end;

function TJSValue.Kind: TJSValueKind;
begin
  case qjs_tag(FRaw) of
    JS_TAG_UNDEFINED: Result := jvUndefined;
    JS_TAG_NULL: Result := jvNull;
    JS_TAG_BOOL: Result := jvBoolean;
    JS_TAG_INT, JS_TAG_FLOAT64: Result := jvNumber;
    JS_TAG_STRING, JS_TAG_STRING_ROPE: Result := jvString;
    JS_TAG_SYMBOL: Result := jvSymbol;
    JS_TAG_OBJECT: Result := jvObject;
    JS_TAG_BIG_INT, JS_TAG_SHORT_BIG_INT: Result := jvBigInt;
    JS_TAG_EXCEPTION: Result := jvException;
  else
    Result := jvInternal;
  end;
end;

procedure TJSValue.Release(ctx: TJSContext);
begin
  if (FRaw <> 0) and (ctx <> nil) then
    qjs_free_value(ctx.Handle, FRaw);
  FRaw := 0;
  FAssigned := False;
end;

function TJSValue.Clone(ctx: TJSContext): TJSValue;
begin
  Result.Raw := qjs_dup_value(ctx.Handle, FRaw);
end;

function TryValueText(ctx: PJSContext; value: JSValue; out Text: string): Boolean;
var
  p: PAnsiChar;
  len: NativeUInt;
  bytes: UTF8String;
begin
  p := JS_ToCStringLen2(ctx, @len, value, 0);
  Result := p <> nil;
  if Result then
    try
      SetString(bytes, p, len);
      Text := string(bytes);
    finally
      JS_FreeCString(ctx, p);
    end;
end;

function TJSValue.AsString(ctx: TJSContext): string;
begin
  Result := '';
  if (ctx <> nil) and FAssigned then
    if not TryValueText(ctx.Handle, FRaw, Result) then
      ctx.CheckPending;
end;

function TJSValue.AsInteger(ctx: TJSContext): Integer;
var
  v: Integer;
begin
  v := 0;
  if JS_ToInt32(ctx.Handle, @v, FRaw) < 0 then
    ctx.CheckPending;
  Result := v;
end;

function TJSValue.AsInt64(ctx: TJSContext): Int64;
var
  v: Int64;
begin
  v := 0;
  if JS_ToInt64(ctx.Handle, @v, FRaw) < 0 then
    ctx.CheckPending;
  Result := v;
end;

function TJSValue.AsDouble(ctx: TJSContext): Double;
begin
  if qjs_tag(FRaw) = JS_TAG_FLOAT64 then
    Result := qjs_get_float64(FRaw)
  else if JS_ToFloat64(ctx.Handle, @Result, FRaw) < 0 then
    ctx.CheckPending;
end;

function TJSValue.AsBoolean(ctx: TJSContext): Boolean;
var
  r: Integer;
begin
  r := JS_ToBool(ctx.Handle, FRaw);
  if r < 0 then
    ctx.CheckPending;
  Result := r <> 0;
end;

{ ---------------------------------------------------------------------------
  bridge callbacks (plain C linkage)
  --------------------------------------------------------------------------- }

function ArgAt(argv: PJSValueConst; Index: Integer): TJSValue;
begin
  Result := TJSValue.Wrap(PJSValueConst(NativeUInt(argv) +
    NativeUInt(Index) * SizeOf(JSValue))^);
end;

function CFunctionBridge(ctx: PJSContext; this_val: JSValueConst; argc: Integer;
  argv: PJSValueConst; magic: Integer;
  data: PJSValueConst): JSValue; cdecl;
var
  slot: PQJSCallbackSlot;
  cb: TJSCallback;
  keep: IInterface;
  args: TArray<TJSValue>;
  i: Integer;
  r: TJSValue;
  fp: TQJSFloatingPointScope;
begin
  Result := qjs_undefined;
  // Two integer payloads preserve the native address on either architecture.
  // The JS function owns the slot until its finalizer runs.
  slot := PQJSCallbackSlot(NativeUInt(UInt32(data^)) or
    NativeUInt(UInt64(UInt32(ArgAt(data, 1).Raw)) shl 32));
  if slot^.Context = nil then
    Exit(JS_ThrowTypeError(ctx, 'host function context has been released'));
  try
    if not slot^.Context.PinForCallback(keep) then
      Exit(JS_ThrowTypeError(ctx, 'host function context is closing'));
    cb := slot^.Callback;
    if not Assigned(cb) then
      Exit;
    SetLength(args, argc);
    for i := 0 to argc - 1 do
      args[i] := ArgAt(argv, i);
    fp.EnterHost;
    try
      r := cb(TJSValue.Wrap(this_val), args);
    finally
      fp.Leave;
    end;
    if not r.FAssigned then
      Result := qjs_undefined
    else
      Result := r.Raw;
  except
    on E: Exception do
    begin
      slot^.Context.FLastError := E.Message;
      Result := ThrowHostException(ctx, E);
    end;
  end;
end;

/// engine finalizer of a host function object: releases the Delphi closure and
/// the owner object and returns the table slot of its context
procedure QJSCallbackFinalizer(opaque: Pointer); cdecl;
var
  slot: PQJSCallbackSlot;
  ctx: TJSContext;
  fp: TQJSFloatingPointScope;
begin
  slot := PQJSCallbackSlot(opaque);
  if slot = nil then
    Exit;
  ctx := slot^.Context;
  slot^.Context := nil;
  if ctx <> nil then
    ctx.ReleaseCallbackSlot(slot);
  try
    fp.EnterHost;
    try
      slot^.Callback := nil;
      slot^.Owner := nil;
    finally
      fp.Leave;
    end;
  except
    // this runs inside the collector: a host destructor that raises here has
    // nowhere to go, so the slot is reclaimed regardless
  end;
  FreeMem(slot);
end;

function ModuleLoaderBridge(ctx: PJSContext; module_name: PAnsiChar;
  opaque: Pointer; attrs: JSValue): PJSModuleDef; cdecl;
var
  C: TJSContext;
  name, source: string;
  keep: IInterface;
  loader: TJSResourceLoader;
  kind: Integer;
  text: UTF8String;
  moduleValue: JSValue;
  fp: TQJSFloatingPointScope;
begin
  Result := nil; // nil: the engine reports a module load failure
  C := TJSContext(opaque);
  if C = nil then
    Exit;
  try
    name := UTF8ToUnicodeString(RawByteString(module_name));
    if not C.PinForCallback(keep) then raise EQuickJS.Create('module loader context is closing');
    loader := C.FModuleLoader;
    if not Assigned(loader) then
      raise EQuickJS.CreateFmt('no module loader installed for "%s"', [name]);
    kind := qjs_module_kind(ctx, attrs);
    if kind < 0 then Exit;
    fp.EnterHost;
    try
      if not loader(name, TJSModuleKind(kind), source) then
        raise EQuickJS.CreateFmt('module not found: "%s"', [name]);
    finally
      fp.Leave;
    end;
    text := Utf8Text(source) + #0;
    if kind = Ord(mkJson) then
      Exit(qjs_parse_json_module(ctx, module_name, PAnsiChar(text), Length(text) - 1));
    moduleValue := JS_Eval(ctx, PAnsiChar(text), Length(text) - 1, module_name,
      JS_EVAL_TYPE_MODULE or JS_EVAL_FLAG_COMPILE_ONLY);
    if qjs_is_exception(moduleValue) then
      Exit;
    try
      if qjs_set_import_meta(ctx, moduleValue, 0) >= 0 then
        Result := qjs_ptr(moduleValue);
    finally
      qjs_free_value(ctx, moduleValue);
    end;
  except
    on E: Exception do
    begin
      ThrowHostException(ctx, E);
      Result := nil; // NULL: the engine reports the load failure
    end;
  end;
end;

function ConsoleBridge(ctx: PJSContext; this_val: JSValueConst; argc: Integer;
  argv: PJSValueConst; magic: Integer): JSValue; cdecl;
var
  C: TJSContext;
  i: Integer;
  parts: TArray<string>;
  level: string;
  logLevel: TQJSLogLevel;
  keep: IInterface;
  handler: TJSConsoleEvent;
  log: TQJSLogEvent;
  fp: TQJSFloatingPointScope;
begin
  Result := qjs_undefined;
  C := TJSContext(JS_GetContextOpaque(ctx));
  if C = nil then
    Exit;
  try
    if not C.PinForCallback(keep) then raise EQuickJS.Create('console context is closing');
    SetLength(parts, argc);
    for i := 0 to argc - 1 do
      if not TryValueText(ctx, ArgAt(argv, i).Raw, parts[i]) then
        Exit(qjs_mkval(JS_TAG_EXCEPTION, 0));
    case magic of
      1:
        begin
          level := 'error';
          logLevel := llError;
        end;
      2:
        begin
          level := 'warn';
          logLevel := llWarn;
        end;
      3:
        begin
          level := 'debug';
          logLevel := llDebug;
        end;
    else
      level := 'info';
      logLevel := llInfo;
    end;
    handler := C.FConsoleHandler;
    fp.EnterHost;
    try
      if Assigned(handler) then
        handler(level, string.Join(' ', parts))
      else
      begin
        log := PortLog();
        if Assigned(log) then log(logLevel, string.Join(' ', parts));
      end;
    finally
      fp.Leave;
    end;
  except
    on E: Exception do
      Result := ThrowHostException(ctx, E);
  end;
end;

{ ---------------------------------------------------------------------------
  EQuickJSScript
  --------------------------------------------------------------------------- }

{ ---------------------------------------------------------------------------
  TJSRuntime
  --------------------------------------------------------------------------- }

constructor TJSRuntime.Create;
begin
  inherited Create;
  FOwnerThread := GetCurrentThreadId;
  AcquireRuntimePort;
  FPortAcquired := True;
  FHandle := JS_NewRuntime;
  if FHandle = nil then
    raise EQuickJS.Create('JS_NewRuntime failed');
  FContexts := TObjectList<TJSContext>.Create(False);
end;

destructor TJSRuntime.Destroy;
var
  ctx: TJSContext;
begin
  FInterruptCallback := nil;
  FLoaderContext := nil;
  // the engine requires every context to be released before the runtime;
  // free the ones the caller left behind so Free is always safe
  if FContexts <> nil then
    while FContexts.Count > 0 do
    begin
      ctx := FContexts[FContexts.Count - 1];
      ctx.FOwnsRuntime := False;
      ctx.Free;
    end;
  FContexts.Free;
  if FHandle <> nil then
    JS_FreeRuntime(FHandle);
  if FPortAcquired then
    ReleaseRuntimePort;
  inherited;
end;

procedure TJSRuntime.BindThread(Thread: TThreadID);
begin
  FOwnerThread := Thread;
  if Thread <> 0 then
    JS_UpdateStackTop(FHandle);
end;

function TJSRuntime.GetHandle: PJSRuntime;
begin
  if FOwnerThread <> GetCurrentThreadId then
    raise EQuickJS.Create('QuickJS runtime accessed from another thread');
  Result := FHandle;
end;

function TJSContext.GetHandle: PJSContext;
begin
  FRuntime.GetHandle;
  Result := FHandle;
end;

procedure TJSRuntime.Unregister(ACtx: TJSContext);
begin
  if FContexts <> nil then
    FContexts.Remove(ACtx);
end;

procedure TJSRuntime.SetLoaderOwner(ACtx: TJSContext);
var
  previous: TJSContext;
begin
  previous := FLoaderContext;
  FLoaderContext := ACtx;
  if Assigned(ACtx.FModuleLoader) then
    JS_SetModuleLoaderFunc2(Handle, nil, @ModuleLoaderBridge, @qjs_check_import_keys, ACtx)
  else
    ClearLoaderOwner(ACtx);
  if (previous <> nil) and (previous <> ACtx) then previous.FModuleLoader := nil;
end;

procedure TJSRuntime.ClearLoaderOwner(ACtx: TJSContext);
begin
  if FLoaderContext = ACtx then
  begin
    FLoaderContext := nil;
    if FHandle <> nil then
      JS_SetModuleLoaderFunc(FHandle, nil, nil, nil);
  end;
end;

function TJSRuntime.FindContext(Handle: PJSContext): TJSContext;
var
  i: Integer;
begin
  if FContexts <> nil then
    for i := 0 to FContexts.Count - 1 do
      if FContexts[i].Handle = Handle then
        Exit(FContexts[i]);
  Result := nil;
end;

function TJSRuntime.NewContext: TJSContext;
begin
  Result := TJSContext.Create(Self);
end;

procedure TJSRuntime.SetMemoryLimit(Bytes: NativeUInt);
begin
  if Bytes = 0 then
    Bytes := High(NativeUInt);
  JS_SetMemoryLimit(Handle, Bytes);
end;

procedure TJSRuntime.SetMaxStackSize(Bytes: NativeUInt);
begin
  if Bytes = 0 then
    Bytes := 256 * 1024; // JS_DEFAULT_STACK_SIZE in quickjs.h
  JS_SetMaxStackSize(Handle, Bytes);
end;

procedure TJSRuntime.RunGC;
var
  ctx: TJSContext;
begin
  JS_RunGC(Handle);
  for ctx in FContexts do
    if not ctx.GetRunning and (JS_StorageCheckpoint(ctx.Handle, 0) < 0) then
      ctx.CheckPending('storage');
end;

function TJSRuntime.GetRunningJobs: Boolean;
begin
  Result := FRunningJobs > 0;
end;

function TJSRuntime.RunJobs(MaxJobs: Integer): Integer;
var
  ctx: PJSContext;
  status: Integer;
  jobContext: TJSContext;
  keep: IInterface;
begin
  GetHandle;
  Result := 0;
  Inc(FRunningJobs);
  try
    while Result < MaxJobs do
    begin
      ctx := JS_PeekPendingJobContext(FHandle);
      if ctx = nil then
        Break;
      jobContext := FindContext(ctx);
      if (jobContext <> nil) and not jobContext.PinForCallback(keep) then
      begin
        JS_CancelPendingJobs(ctx);
        Continue;
      end;
      if jobContext <> nil then
        jobContext.EnterRun;
      try
        status := JS_ExecutePendingJob(FHandle, @ctx);
        if status < 0 then
        begin
          if jobContext <> nil then
            jobContext.CheckPending('job');
          qjs_free_value(ctx, JS_GetException(ctx));
          raise EQuickJSScript.CreateScript('exception in a promise job', 'job', '');
        end;
        if (jobContext <> nil) and (jobContext.FRunning = 1) and
           (JS_StorageCheckpoint(ctx, 0) < 0) then jobContext.CheckPending('storage');
        Inc(Result);
      finally
        if jobContext <> nil then
          jobContext.LeaveRun;
        keep := nil;
      end;
    end;
  finally
    Dec(FRunningJobs);
  end;
end;

function InterruptTrampoline(rt: PJSRuntime; opaque: Pointer): Integer; cdecl;
var
  R: TJSRuntime;
  C: TJSContext;
  handler: TJSInterruptEvent;
  fp: TQJSFloatingPointScope;
begin
  Result := 0;
  R := TJSRuntime(opaque);
  if R = nil then
    Exit;
  try
    for C in R.FContexts do
      if Assigned(C.FDebuggerInterrupt) and C.FDebuggerInterrupt() then
        Exit(1);
    handler := R.FInterruptCallback;
    if Assigned(handler) then
    begin
      fp.EnterHost;
      try
        if handler() then Result := 1;
      finally
        fp.Leave;
      end;
    end;
  except
    // a failing callback must not unwind through the C engine; treat it as
    // a request to stop the script
    Result := 1;
  end;
end;

procedure TJSRuntime.SetInterruptHandler(const Callback: TJSInterruptEvent);
begin
  GetHandle;
  FInterruptCallback := Callback;
  RefreshInterruptHook;
end;

procedure TJSContext.SetDebugger(Value: TJSContextDebugger);
begin
  GetHandle;
  if (Value <> nil) and (FDebugger <> nil) then
    raise EQuickJS.Create('The context already has a debugger');
  FDebugger := Value;
end;

procedure TJSContext.SetDebuggerInterrupt(const Callback: TJSInterruptEvent);
begin
  GetHandle;
  FDebuggerInterrupt := Callback;
  FRuntime.RefreshInterruptHook;
end;

procedure TJSRuntime.RefreshInterruptHook;
var
  C: TJSContext;
  active: Boolean;
begin
  active := Assigned(FInterruptCallback);
  for C in FContexts do
    if Assigned(C.FDebuggerInterrupt) then
    begin
      active := True;
      Break;
    end;
  if active then
    JS_SetInterruptHandler(FHandle, @InterruptTrampoline, Self)
  else
    JS_SetInterruptHandler(FHandle, nil, nil);
end;

function TJSRuntime.GetContext(Index: Integer): TJSContext;
begin
  GetHandle;
  Result := FContexts[Index];
end;

function TJSRuntime.GetContextCount: Integer;
begin
  GetHandle;
  Result := FContexts.Count;
end;

{ ---------------------------------------------------------------------------
  TJSContext
  --------------------------------------------------------------------------- }

constructor TJSContext.Create(ARuntime: TJSRuntime);
begin
  inherited Create;
  FOwnsRuntime := False;
  if ARuntime = nil then
    raise EQuickJS.Create('TJSContext.Create: runtime is nil');
  ARuntime.GetHandle;
  FRuntime := ARuntime;
  FCallbacks := TList<PQJSCallbackSlot>.Create;
  FFreeSlots := TList<Integer>.Create;
  FFinalizers := TList<TQJSContextFinalizer>.Create;
  FHandle := JS_NewContext(ARuntime.Handle);
  if FHandle = nil then
  begin
    FFinalizers.Free;
    FFinalizers := nil;
    FCallbacks.Free;
    FCallbacks := nil;
    FFreeSlots.Free;
    FFreeSlots := nil;
    raise EQuickJS.Create('JS_NewContext failed');
  end;
  ARuntime.FContexts.Add(Self);
  JS_SetContextOpaque(FHandle, Self);
end;

constructor TJSContext.Create;
var
  rt: TJSRuntime;
begin
  rt := TJSRuntime.Create;
  try
    Create(rt);
    FOwnsRuntime := True;
  except
    FRuntime := nil;
    rt.Free;
    raise;
  end;
end;

destructor TJSContext.Destroy;
var
  rt: TJSRuntime;
  i: Integer;
  fp: TQJSFloatingPointScope;
begin
  rt := FRuntime;
  if FDebugger <> nil then
    FDebugger.DetachFromContext;
  if FFinalizers <> nil then
  begin
    // the engine context is still alive here, so hooks may still call the API
    for i := 0 to FFinalizers.Count - 1 do
      try
        fp.EnterHost;
        try
          FFinalizers[i]();
        finally
          fp.Leave;
        end;
      except
        // a hook must never break the teardown of the context
      end;
    FFinalizers.Free;
    FFinalizers := nil;
  end;
  if rt <> nil then
  begin
    rt.ClearLoaderOwner(Self);
    rt.Unregister(Self);
  end;
  FRuntime := nil;
  FModuleLoader := nil;
  FConsoleHandler := nil;
  if FCallbacks <> nil then
  begin
    // the engine collects the functions below and calls QJSCallbackFinalizer
    // for each one: a dying context must not see its table any more
    for i := 0 to FCallbacks.Count - 1 do
      if FCallbacks[i] <> nil then
        FCallbacks[i]^.Context := nil;
    FCallbacks.Free;
    FCallbacks := nil;
  end;
  FFreeSlots.Free;
  FFreeSlots := nil;
  if FHandle <> nil then
  begin
    JS_SetContextOpaque(FHandle, nil);
    JS_CancelPendingJobs(FHandle);
    if JS_StorageCheckpoint(FHandle, 1) < 0 then
      qjs_free_value(FHandle, JS_GetException(FHandle));
    JS_FreeContext(FHandle);
  end;
  FHandle := nil;
  if FOwnsRuntime and (rt <> nil) then
    rt.Free;
  inherited;
end;

function TJSContext.PinForCallback(out Keep: IInterface): Boolean;
begin
  Keep := nil;
  if not Assigned(FLifetime) then Exit(True);
  Keep := FLifetime();
  Result := Keep <> nil;
end;

procedure TJSContext.AddFinalizer(const AProc: TQJSContextFinalizer);
begin
  GetHandle;
  if Assigned(AProc) and (FFinalizers <> nil) then
    FFinalizers.Add(AProc);
end;

function TJSContext.LiveFunctionCount: Integer;
var
  i: Integer;
begin
  GetHandle;
  Result := 0;
  if FCallbacks = nil then
    Exit;
  for i := 0 to FCallbacks.Count - 1 do
    if FCallbacks[i] <> nil then
      Inc(Result);
end;

function TJSContext.AllocCallbackSlot(const Callback: TJSCallback;
  const Owner: IInterface): PQJSCallbackSlot;
var
  index: Integer;
begin
  New(Result);
  try
    Result^.Context := Self;
    Result^.Callback := Callback;
    Result^.Owner := Owner;
    if FFreeSlots.Count > 0 then
    begin
      index := FFreeSlots[FFreeSlots.Count - 1];
      FFreeSlots.Delete(FFreeSlots.Count - 1);
      FCallbacks[index] := Result;
      Result^.Index := index + 1;
    end
    else
    begin
      if FCallbacks.Count = FFreeSlots.Capacity then
        FFreeSlots.Capacity := FCallbacks.Capacity + 1;
      Result^.Index := FCallbacks.Add(Result) + 1;
    end;
  except
    Dispose(Result);
    raise;
  end;
end;

procedure TJSContext.ReleaseCallbackSlot(Slot: PQJSCallbackSlot);
begin
  if (Slot = nil) or (FCallbacks = nil) then
    Exit;
  if (Slot^.Index >= 1) and (Slot^.Index <= FCallbacks.Count) and
     (FCallbacks[Slot^.Index - 1] = Slot) then
  begin
    FCallbacks[Slot^.Index - 1] := nil;
    FFreeSlots.Add(Slot^.Index - 1);
  end;
end;

procedure TJSContext.CheckPending(const FileName: string);
begin
  GetHandle;
  RaiseScriptException(JS_GetException(FHandle), FileName);
end;

procedure TJSContext.RaiseScriptException(ExceptionValue: JSValue; const FileName: string);
var
  text, stack, scriptName: string;
  function ErrorProperty(const Name: PAnsiChar): string;
  var
    v: JSValue;
  begin
    Result := '';
    v := JS_GetPropertyStr(FHandle, ExceptionValue, Name);
    try
      if qjs_is_exception(v) then
        qjs_free_value(FHandle, JS_GetException(FHandle))
      else if (v <> qjs_undefined) and not TryValueText(FHandle, v, Result) then
        qjs_free_value(FHandle, JS_GetException(FHandle));
    finally
      qjs_free_value(FHandle, v);
    end;
  end;

begin
  try
    if not TryValueText(FHandle, ExceptionValue, text) then
    begin
      qjs_free_value(FHandle, JS_GetException(FHandle));
      text := 'unknown JavaScript exception';
    end;
    scriptName := FileName;
    if JS_IsError(FHandle, ExceptionValue) <> 0 then
    begin
      if scriptName = '' then
        scriptName := ErrorProperty('fileName');
      stack := ErrorProperty('stack');
    end;
  finally
    qjs_free_value(FHandle, ExceptionValue);
  end;
  if scriptName = '' then
    scriptName := 'script';
  FLastError := text;
  raise EQuickJSScript.CreateScript(text, scriptName, stack);
end;

procedure CheckPublicEvalMode(Flags: Integer);
begin
  if not ((Flags and JS_EVAL_TYPE_MASK) in [JS_EVAL_TYPE_GLOBAL, JS_EVAL_TYPE_MODULE]) then
    raise EQuickJS.Create('Expected global script or module evaluation mode');
end;

function TJSContext.Compile(const Source, FileName: string;
  EvalFlags: Integer): TJSValue;
var
  text, name: UTF8String;
begin
  GetHandle;
  CheckPublicEvalMode(EvalFlags);
  text := Utf8Text(Source);
  name := Utf8Text(FileName);
  Result := TJSValue.Wrap(JS_Eval(FHandle, PAnsiChar(text), Length(text),
    PAnsiChar(name), EvalFlags or JS_EVAL_FLAG_COMPILE_ONLY));
  if Result.IsException then
    CheckPending(FileName);
end;

function TJSContext.EvalCompiled(const Fun: TJSValue): TJSValue;
begin
  EnterRun;
  try
    // JS_EvalFunction consumes its argument, so hand it a duplicate and keep
    // the caller's reference intact
    Result := TJSValue.Wrap(JS_EvalFunction(FHandle, qjs_dup_value(FHandle, Fun.Raw)));
    if Result.IsException then
      CheckPending('compiled');
    if (FRunning = 1) and (JS_StorageCheckpoint(FHandle, 0) < 0) then
    begin
      FreeValue(Result);
      CheckPending('storage');
    end;
  finally
    LeaveRun;
  end;
end;

function TJSContext.Eval(const Source: string;
  const FileName: string; EvalFlags: Integer): TJSValue;
var
  text, name: UTF8String;
begin
  CheckPublicEvalMode(EvalFlags);
  text := Utf8Text(Source);
  name := Utf8Text(FileName);
  EnterRun;
  try
    Result := TJSValue.Wrap(JS_Eval(FHandle, PAnsiChar(text), Length(text),
      PAnsiChar(name), EvalFlags));
    if Result.IsException then
      CheckPending(FileName);
    if (FRunning = 1) and (JS_StorageCheckpoint(FHandle, 0) < 0) then
    begin
      FreeValue(Result);
      CheckPending('storage');
    end;
  finally
    LeaveRun;
  end;
end;

function TJSContext.EvalModule(const Source, FileName: string): TJSValue;
begin
  Result := Eval(Source, FileName, JS_EVAL_TYPE_MODULE);
end;

function TJSContext.GetRunning: Boolean;
begin
  Result := FActiveRunId <> 0;
end;

procedure TJSContext.EnterRun;
begin
  GetHandle;
  Inc(FRunning);
  if FRunning = 1 then
  begin
    if AtomicIncrement(FRunId) = 0 then
      AtomicIncrement(FRunId);
    AtomicExchange(FActiveRunId, FRunId);
  end;
end;

procedure TJSContext.LeaveRun;
begin
  Dec(FRunning);
  if FRunning = 0 then
    AtomicExchange(FActiveRunId, 0);
end;

function TJSContext.GetGlobal: TJSValue;
begin
  GetHandle;
  Result := TJSValue.Wrap(JS_GetGlobalObject(FHandle));
end;

function TJSContext.PropertyAtom(const Name: string): UInt32;
var
  key: UTF8String;
begin
  key := Utf8Text(Name);
  Result := JS_NewAtomLen(GetHandle, PAnsiChar(key), Length(key));
  if Result = 0 then CheckPending(Name);
end;

function TJSContext.GetGlobalProperty(const Name: string): TJSValue;
var
  glob: JSValue;
  atom: UInt32;
begin
  atom := PropertyAtom(Name);
  glob := JS_GetGlobalObject(FHandle);
  try
    Result := TJSValue.Wrap(JS_GetPropertyInternal(FHandle, glob, atom, glob, 0));
    if Result.IsException then CheckPending;
  finally
    qjs_free_value(FHandle, glob);
    JS_FreeAtom(FHandle, atom);
  end;
end;

procedure TJSContext.SetGlobalProperty(const Name: string; const Value: TJSValue);
var
  glob: JSValue;
  atom: UInt32;
begin
  atom := PropertyAtom(Name);
  glob := JS_GetGlobalObject(FHandle);
  try
    if JS_SetPropertyInternal(FHandle, glob, atom, qjs_dup_value(FHandle, Value.Raw),
      glob, JS_PROP_THROW) < 0 then CheckPending;
  finally
    qjs_free_value(FHandle, glob);
    JS_FreeAtom(FHandle, atom);
  end;
end;

procedure TJSContext.SetGlobalString(const Name, Value: string);
var
  v: TJSValue;
begin
  v := NewString(Value);
  try
    SetGlobalProperty(Name, v);
  finally
    FreeValue(v);
  end;
end;

function TJSContext.NewObject: TJSValue;
begin
  GetHandle;
  Result := TJSValue.Wrap(JS_NewObject(FHandle));
  if Result.IsException then
    CheckPending;
end;

function TJSContext.NewArray: TJSValue;
begin
  GetHandle;
  Result := TJSValue.Wrap(JS_NewArray(FHandle));
  if Result.IsException then
    CheckPending;
end;

function TJSContext.NewString(const Value: string): TJSValue;
var
  text: UTF8String;
begin
  GetHandle;
  text := Utf8Text(Value);
  Result := TJSValue.Wrap(JS_NewStringLen(FHandle, PAnsiChar(text), Length(text)));
  if Result.IsException then
    CheckPending;
end;

function TJSContext.Stringify(const Value: TJSValue; out Text: string): Boolean;
var
  encoded: TJSValue;
begin
  GetHandle;
  EnterRun;
  try
    encoded := TJSValue.Wrap(JS_JSONStringify(FHandle, Value.Raw, qjs_undefined, qjs_undefined));
    if encoded.IsException then CheckPending('JSON.stringify');
    try
      Result := not encoded.IsUndefined;
      if Result then Text := encoded.AsString(Self) else Text := '';
    finally
      encoded.Release(Self);
    end;
  finally
    LeaveRun;
  end;
end;

function TJSContext.Call(const FunctionValue: TJSValue;
  const Args: array of TJSValue; const ThisValue: TJSValue): TJSValue;
var
  raw: TArray<JSValue>;
  i: Integer;
begin
  SetLength(raw, Length(Args));
  for i := 0 to High(Args) do
    raw[i] := Args[i].Raw;
  EnterRun;
  try
    if Length(raw) = 0 then
      Result := TJSValue.Wrap(JS_Call(FHandle, FunctionValue.Raw, ThisValue.Raw, 0, nil))
    else
      Result := TJSValue.Wrap(JS_Call(FHandle, FunctionValue.Raw, ThisValue.Raw,
        Length(raw), @raw[0]));
    if Result.IsException then
      CheckPending;
    if (FRunning = 1) and (JS_StorageCheckpoint(FHandle, 0) < 0) then
    begin
      FreeValue(Result);
      CheckPending('storage');
    end;
  finally
    LeaveRun;
  end;
end;

procedure TJSContext.FreeValue(var Value: TJSValue);
begin
  Value.Release(Self);
end;

function TJSContext.ToString(const Value: TJSValue): string;
begin
  Result := Value.AsString(Self);
end;

function TJSContext.CreateFunction(Callback: TJSCallback;
  ArgCount: Integer; const Owner: IInterface): TJSValue;
var
  slot: PQJSCallbackSlot;
  fn: JSValue;
  data: array[0..1] of JSValue;
begin
  GetHandle;
  if (ArgCount < 0) or (ArgCount > High(Byte)) then
    raise EQuickJS.Create('host function length must be between 0 and 255');
  slot := AllocCallbackSlot(Callback, Owner);
  data[0] := qjs_mkval(JS_TAG_INT, UInt32(NativeUInt(slot)));
  data[1] := qjs_mkval(JS_TAG_INT, UInt32(UInt64(NativeUInt(slot)) shr 32));
  fn := JS_NewCFunctionData(FHandle, @CFunctionBridge, ArgCount, 0, Length(data), @data[0]);
  if not qjs_is_exception(fn) and
     (JS_SetCFunctionFinalizer(FHandle, fn, @QJSCallbackFinalizer, slot) = 0)
  then
  begin
    Result := TJSValue.Wrap(fn);
    Exit;
  end;
  // the function never reached the heap: take the slot back, free the value
  if not qjs_is_exception(fn) then
    qjs_free_value(FHandle, fn);
  ReleaseCallbackSlot(slot);
  slot^.Context := nil;
  slot^.Callback := nil;
  slot^.Owner := nil;
  FreeMem(slot);
  CheckPending('callback');
  Result := TJSValue.Wrap(fn);
end;

procedure TJSContext.RegisterFunction(const Name: string;
  Callback: TJSCallback; ArgCount: Integer; const Owner: IInterface);
var
  glob: JSValue;
begin
  GetHandle;
  glob := JS_GetGlobalObject(FHandle);
  try
    RegisterFunction(TJSValue.Wrap(glob), Name, Callback, ArgCount, Owner);
  finally
    qjs_free_value(FHandle, glob);
  end;
end;

procedure TJSContext.RegisterFunction(const Parent: TJSValue;
  const Name: string; Callback: TJSCallback; ArgCount: Integer;
  const Owner: IInterface);
var
  atom: UInt32;
  fn: TJSValue;
begin
  atom := PropertyAtom(Name);
  try
    fn := CreateFunction(Callback, ArgCount, Owner);
    // The engine consumes fn on success and on failure.
    if JS_SetPropertyInternal(FHandle, Parent.Raw, atom, fn.Raw, Parent.Raw, JS_PROP_THROW) < 0 then
      CheckPending(Name);
  finally
    JS_FreeAtom(FHandle, atom);
  end;
end;

function TJSContext.InstallConsoleModule: TJSValue;
const
  Names: array[0..4] of string = ('log', 'error', 'warn', 'debug', 'info');
  Magics: array[0..4] of Integer = (0, 1, 2, 3, 0);
var
  obj, fn: JSValue;
  i: Integer;
  key: UTF8String;
begin
  GetHandle;
  obj := JS_NewObject(FHandle);
  if qjs_is_exception(obj) then
    CheckPending('console');
  try
    for i := 0 to High(Names) do
    begin
      key := Utf8Text(Names[i]);
      fn := JS_NewCFunction2(FHandle, @ConsoleBridge, PAnsiChar(key), 1,
        JS_CFUNC_generic_magic, Magics[i]);
      if qjs_is_exception(fn) then
        CheckPending('console');
      if JS_SetPropertyStr(FHandle, obj, PAnsiChar(key), fn) < 0 then
        CheckPending('console');
    end;
  except
    qjs_free_value(FHandle, obj);
    raise;
  end;
  Result := TJSValue.Wrap(obj);
end;

procedure TJSContext.InstallConsole;
var
  console: TJSValue;
  glob: JSValue;
begin
  console := InstallConsoleModule;
  glob := JS_GetGlobalObject(FHandle);
  try
    if JS_SetPropertyStr(FHandle, glob, 'console', console.Raw) < 0 then
      CheckPending('console'); // the engine already released the object
  finally
    qjs_free_value(FHandle, glob);
  end;
end;

procedure TJSContext.OverrideConsole(const Handler: TJSConsoleEvent);
begin
  GetHandle;
  FConsoleHandler := Handler;
end;

procedure TJSContext.SetModuleLoader(const Loader: TJSModuleLoader);
var
  sourceLoader: TJSModuleLoader;
begin
  if not Assigned(Loader) then
  begin
    SetResourceLoader(nil);
    Exit;
  end;
  sourceLoader := Loader;
  SetResourceLoader(
    function(const Name: string; Kind: TJSModuleKind; out Source: string): Boolean
    begin
      if Kind <> mkJavaScript then Exit(False);
      Result := sourceLoader(Name, Source);
    end);
end;

procedure TJSContext.SetResourceLoader(const Loader: TJSResourceLoader);
begin
  GetHandle;
  FModuleLoader := Loader;
  FRuntime.SetLoaderOwner(Self);
end;

end.
