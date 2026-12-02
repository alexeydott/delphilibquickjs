/// <summary>
///   RTTI bridge: exposes a Delphi object to JavaScript as a plain object
///   with native properties (get/set) and callable methods.
/// </summary>
/// <remarks>
///   Supported property and parameter types: integers including UInt64, floats, Boolean,
///   enums, Char and string.  Properties of class type are exposed lazily as
///   nested objects; wrappers are cached per context and keyed by the Delphi
///   instance, so a nested object keeps its JS identity across accesses and
///   across every exposure of the same instance.  A wrapper is an object of a
///   dedicated engine class whose native finalizer drops the cache record, so
///   the cache never pins a wrapper: when JavaScript collects it, the record
///   is freed with it.  Unsupported types are not exposed at all, so
///   JavaScript never sees a member that cannot round-trip.
///
///   Lifetime: TRttiProperty/TRttiMethod objects come from a TRttiPool that is
///   released together with the TRttiContext that created it.  Each closure
///   and each wrapper retains the RTTI scope. A supplied interface owner
///   survives until the last wrapper or detached function releases this scope.
///   The caller manages the lifetime of a borrowed TObject.
///   Release/ReleaseAll evict entries in the owning context's thread.
///   Existing wrappers and functions can still call the instance.
///
///   Methods inherited from TObject (Free, ClassName, ...) are never exposed,
///   and neither are methods with var/out parameters.  Overloaded methods
///   collapse to one JS function (the last one registered by name).
/// </remarks>
unit QuickJS.Internal.Rtti;

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  System.Rtti,
  System.TypInfo,
  QuickJS.Types,
  QuickJS.Internal.Api,
  QuickJS.Internal.Context;

type
  /// <summary>Builds and caches native JavaScript wrappers for Delphi objects with extended RTTI.</summary>
  TQJSRtti = record
  private
    class function SupportedType(AType: TRttiType): Boolean; static;
    class function ToJS(Ctx: TJSContext; const Value: TValue): TJSValue; static;
    class function FromJS(Ctx: TJSContext; const Value: TJSValue;
      AType: TRttiType): TValue; static;
  public
    /// <summary>Assigns a wrapper for Instance to the global Name in Ctx. An optional Owner is retained while a wrapper or detached member needs the instance.</summary>
    class procedure Expose(Ctx: TJSContext; Instance: TObject;
      const Name: string; const Owner: IInterface = nil); static;
    /// <summary>Returns an owned JavaScript reference to the wrapper for Instance in Ctx. Without Owner the caller must keep Instance alive.</summary>
    class function Build(Ctx: TJSContext; Instance: TObject;
      const Owner: IInterface = nil): TJSValue; static;
    /// <summary>drops the cached wrapper of Instance in Ctx so a later access builds a
    /// fresh one; the record would also disappear by itself once JavaScript
    /// collects the wrapper</summary>
    class procedure Release(Ctx: TJSContext; Instance: TObject); static;
    /// <summary>drops every cached wrapper of Ctx; JS objects already handed out stay
    /// alive while JavaScript references them</summary>
    class procedure ReleaseAll(Ctx: TJSContext); static;
  end;

implementation

uses
  System.Math, QuickJS.Internal.Platform;

type
  /// RTTI pool of one exposed instance; every JS accessor holds a reference,
  /// so the pool dies together with the last closure that uses it
  IQJSRttiScope = interface(IUnknown)
    ['{073F8F7E-70C1-479C-9F2E-E34E99C1600C}']
    /// RTTI pool the property and method descriptors belong to
    procedure Retain(const Owner: IInterface);
    function GetContext: TRttiContext;
    property Context: TRttiContext read GetContext;
  end;

  TQJSRttiScope = class(TInterfacedObject, IQJSRttiScope)
  private
    FOwner: IInterface;
    FContext: TRttiContext;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Retain(const Owner: IInterface);
    function GetContext: TRttiContext;
  end;

constructor TQJSRttiScope.Create;
begin
  inherited Create;
  FContext := TRttiContext.Create;
end;

destructor TQJSRttiScope.Destroy;
begin
  FContext.Free;
  inherited;
end;

procedure TQJSRttiScope.Retain(const Owner: IInterface);
begin
  if FOwner = nil then FOwner := Owner;
end;

function TQJSRttiScope.GetContext: TRttiContext;
begin
  Result := FContext;
end;

/// one cache per JS context; every wrapper is an object of a dedicated engine
/// class whose native finalizer drops the cache record, so the cache never
/// pins a wrapper and a collected wrapper leaves no entry behind
type
  TQJSRttiCache = class;
  TQJSRttiEntry = record
    Instance: TObject;
    InstanceClass: TClass;
    Raw: JSValue;   // borrowed: the JS heap owns the wrapper object
    Scope: IQJSRttiScope;
    Cache: TQJSRttiCache; // nil after cache eviction
  end;
  PQJSRttiEntry = ^TQJSRttiEntry;

  IQJSRttiCache = interface(IUnknown)
    ['{5A647AB8-082E-482E-938E-C65B7C0AC343}']
    function Find(Instance: TObject; const Owner: IInterface; out Value: TJSValue): Boolean;
    procedure Add(Instance: TObject; const Value: TJSValue; const Scope: IQJSRttiScope);
    procedure Remove(Instance: TObject);
    procedure Clear;
  end;

  TQJSRttiCache = class(TInterfacedObject, IQJSRttiCache)
  private
    FContext: TJSContext;
    FEntries: TDictionary<TObject, PQJSRttiEntry>;
  public
    constructor Create(AContext: TJSContext);
    destructor Destroy; override;
    function Find(Instance: TObject; const Owner: IInterface; out Value: TJSValue): Boolean;
    procedure Add(Instance: TObject; const Value: TJSValue; const Scope: IQJSRttiScope);
    procedure Remove(Instance: TObject);
    procedure Clear;
    /// called from the engine finalizer, before the wrapper memory is freed
    procedure Drop(Entry: PQJSRttiEntry);
  end;

var
  Caches: TDictionary<TJSContext, IQJSRttiCache>;
  RttiClassId: JSClassID;

procedure RttiFinalizer(rt: PJSRuntime; val: JSValue); cdecl;
var
  entry: PQJSRttiEntry;
  fp: TQJSFloatingPointScope;
begin
  entry := JS_GetOpaque(val, RttiClassId);
  if entry = nil then
    Exit;
  if entry^.Cache <> nil then
    entry^.Cache.Drop(entry);
  try
    fp.EnterHost;
    try
      entry^.Scope := nil;
    finally
      fp.Leave;
    end;
  except
    // An application destructor cannot unwind through the engine's C finalizer.
  end;
  Dispose(entry);
end;

procedure RegisterRttiClass(Ctx: TJSContext);
var
  def: JSClassDef;
  obj, proto: TJSValue;
begin
  FillChar(def, SizeOf(def), 0);
  def.class_name := 'DelphiObject';
  def.finalizer := RttiFinalizer;
  if JS_IsRegisteredClass(Ctx.Runtime.Handle, RttiClassId) = 0 then
    if JS_NewClass(Ctx.Runtime.Handle, RttiClassId, @def) < 0 then
      raise EQuickJS.Create('Cannot register the DelphiObject class');
  obj := Ctx.NewObject;
  try
    proto := TJSValue.Wrap(JS_GetPrototype(Ctx.Handle, obj.Raw));
    if proto.IsException then
      Ctx.CheckPending;
    JS_SetClassProto(Ctx.Handle, RttiClassId, proto.Raw); // consumes proto
  finally
    obj.Release(Ctx);
  end;
end;

function ExistingCache(Ctx: TJSContext): IQJSRttiCache;
begin
  if Ctx = nil then
    Exit(nil);
  Ctx.Handle; // validate the runtime owner before accessing its weak cache
  TMonitor.Enter(Caches);
  try
    Caches.TryGetValue(Ctx, Result);
  finally
    TMonitor.Exit(Caches);
  end;
end;

procedure RemoveContextCache(Ctx: TJSContext);
begin
  TMonitor.Enter(Caches);
  try
    Caches.Remove(Ctx);
  finally
    TMonitor.Exit(Caches);
  end;
end;

function RttiCacheFor(Ctx: TJSContext): IQJSRttiCache;
begin
  Result := ExistingCache(Ctx);
  if Result <> nil then
    Exit;
  // Only the owner can initialize this context. Other runtimes may enter
  // QuickJS concurrently, including while this runtime allocates its prototype.
  RegisterRttiClass(Ctx);
  Result := TQJSRttiCache.Create(Ctx);
  TMonitor.Enter(Caches);
  try
    Caches.Add(Ctx, Result);
  finally
    TMonitor.Exit(Caches);
  end;
  try
    Ctx.AddFinalizer(procedure begin RemoveContextCache(Ctx); end);
  except
    RemoveContextCache(Ctx);
    raise;
  end;
end;

constructor TQJSRttiCache.Create(AContext: TJSContext);
begin
  inherited Create;
  FContext := AContext;
  FEntries := TDictionary<TObject, PQJSRttiEntry>.Create;
end;

destructor TQJSRttiCache.Destroy;
begin
  if FEntries <> nil then
    Clear; // the heap still owns the wrappers, their finalizers free the records
  FEntries.Free;
  inherited;
end;

function TQJSRttiCache.Find(Instance: TObject; const Owner: IInterface; out Value: TJSValue): Boolean;
var
  entry: PQJSRttiEntry;
begin
  Result := FEntries.TryGetValue(Instance, entry);
  if Result and (entry^.InstanceClass <> Instance.ClassType) then
  begin
    // the address came back as another class: the cached wrapper is stale
    Remove(Instance);
    Result := False;
  end;
  if Result then
  begin
    entry^.Scope.Retain(Owner);
    Value := TJSValue.Wrap(qjs_dup_value(FContext.Handle, entry^.Raw));
  end;
end;

procedure TQJSRttiCache.Add(Instance: TObject; const Value: TJSValue; const Scope: IQJSRttiScope);
var
  entry: PQJSRttiEntry;
begin
  New(entry);
  entry^.Scope := Scope;
  entry^.Instance := Instance;
  entry^.InstanceClass := Instance.ClassType;
  entry^.Raw := Value.Raw;
  entry^.Cache := Self;
  JS_SetOpaque(Value.Raw, entry);
  Remove(Instance);
  FEntries.Add(Instance, entry);
end;

procedure TQJSRttiCache.Remove(Instance: TObject);
var
  entry: PQJSRttiEntry;
begin
  if FEntries.TryGetValue(Instance, entry) then
  begin
    FEntries.Remove(Instance);
    entry^.Cache := nil; // the wrapper may still live in the JS heap
  end;
end;

procedure TQJSRttiCache.Clear;
var
  entry: PQJSRttiEntry;
begin
  for entry in FEntries.Values do
    entry^.Cache := nil;
  FEntries.Clear;
end;

procedure TQJSRttiCache.Drop(Entry: PQJSRttiEntry);
var
  current: PQJSRttiEntry;
begin
  if FEntries.TryGetValue(Entry^.Instance, current) and (current = Entry) then
    FEntries.Remove(Entry^.Instance);
end;

class procedure TQJSRtti.Release(Ctx: TJSContext; Instance: TObject);
var
  cache: IQJSRttiCache;
begin
  cache := ExistingCache(Ctx);
  if cache <> nil then
    cache.Remove(Instance);
end;

class procedure TQJSRtti.ReleaseAll(Ctx: TJSContext);
var
  cache: IQJSRttiCache;
begin
  cache := ExistingCache(Ctx);
  if cache <> nil then
    cache.Clear;
end;

class function TQJSRtti.SupportedType(AType: TRttiType): Boolean;
begin
  if AType = nil then
    Exit(False);
  case AType.TypeKind of
    tkInteger, tkInt64, tkFloat, tkEnumeration, tkChar, tkWChar,
    tkString, tkLString, tkWString, tkUString, tkClass:
      Result := True;
  else
    Result := False;
  end;
end;

const
  MaxSafeInteger = Int64(9007199254740991); // Number.MAX_SAFE_INTEGER

function WideIntegerToJS(Ctx: TJSContext; const Value: TValue): TJSValue;
var
  bits: Int64;
begin
  bits := Value.AsOrdinal;
  if Value.TypeData.MinInt64Value > Value.TypeData.MaxInt64Value then
  begin
    if UInt64(bits) <= UInt64(MaxSafeInteger) then
      Exit(TJSValue.FromInteger(bits));
    Result := TJSValue.Wrap(JS_NewBigUint64(Ctx.Handle, UInt64(bits)));
  end
  else
  begin
    if (bits >= -MaxSafeInteger) and (bits <= MaxSafeInteger) then
      Exit(TJSValue.FromInteger(bits));
    Result := TJSValue.Wrap(JS_NewBigInt64(Ctx.Handle, bits));
  end;
  if Result.IsException then
    Ctx.CheckPending;
end;

function IntegerFromJS(Ctx: TJSContext; const Value: TJSValue;
  AType: TRttiType): TValue;
var
  min, max, number: Int64;
  u: UInt64;
  d: Double;
  converted: Integer;
  unsigned64: Boolean;
begin
  if AType.TypeKind = tkInt64 then
  begin
    min := TRttiInt64Type(AType).MinValue;
    max := TRttiInt64Type(AType).MaxValue;
  end
  else
  begin
    min := TRttiOrdinalType(AType).MinValue;
    max := TRttiOrdinalType(AType).MaxValue;
    if TRttiOrdinalType(AType).OrdType = otULong then
    begin
      min := UInt32(min);
      max := UInt32(max);
    end;
  end;
  unsigned64 := (AType.TypeKind = tkInt64) and (min > max);
  if Value.Kind = jvBigInt then
  begin
    converted := qjs_try_bigint64(Ctx.Handle, Value.Raw, Ord(unsigned64), u);
    if converted < 0 then Ctx.CheckPending;
    if converted = 0 then
      raise EQuickJS.CreateFmt('Integer outside the range of %s', [AType.Name]);
    number := Int64(u);
  end
  else
  begin
    d := Value.AsDouble(Ctx);
    if IsNan(d) or (d < -MaxSafeInteger) or (d > MaxSafeInteger) then
      raise EQuickJS.CreateFmt('Expected a safe integer for %s; use BigInt for larger values', [AType.Name]);
    number := Trunc(d);
    if d <> number then
      raise EQuickJS.CreateFmt('Expected an integer for %s', [AType.Name]);
  end;
  if unsigned64 then
  begin
    if (UInt64(number) < UInt64(min)) or (UInt64(number) > UInt64(max)) or
       ((Value.Kind <> jvBigInt) and (number < 0)) then
      raise EQuickJS.CreateFmt('Integer outside the range of %s', [AType.Name]);
  end
  else if (number < min) or (number > max) then
    raise EQuickJS.CreateFmt('Integer outside the range of %s', [AType.Name]);
  Result := TValue.FromOrdinal(AType.Handle, number);
end;

function MarshalToJS(Ctx: TJSContext; const Value: TValue): TJSValue;
begin
  case Value.Kind of
    tkInteger:
      Result := TJSValue.FromInteger(Value.AsOrdinal);
    tkInt64:
      Result := WideIntegerToJS(Ctx, Value);
    tkFloat:
      Result := TJSValue.FromDouble(Value.AsExtended);
    tkEnumeration:
      if Value.TypeInfo = TypeInfo(Boolean) then
        Result := TJSValue.FromBoolean(Value.AsBoolean)
      else
        Result := TJSValue.FromInteger(Value.AsOrdinal);
    tkChar, tkWChar, tkString, tkLString, tkWString, tkUString:
      Result := Ctx.NewString(Value.AsString);
    tkClass:
      if Value.AsObject = nil then
        Result := TJSValue.Null
      else
        Result := TQJSRtti.Build(Ctx, Value.AsObject);
  else
    Result := TJSValue.Undefined;
  end;
end;

function MarshalFromJS(Ctx: TJSContext; const Value: TJSValue;
  AType: TRttiType): TValue;
var
  entry: PQJSRttiEntry;
  obj: TObject;
begin
  case AType.TypeKind of
    tkClass:
      begin
        obj := nil;
        if not Value.IsNull then
        begin
          entry := JS_GetOpaque(Value.Raw, RttiClassId);
          if (entry = nil) or not entry^.InstanceClass.InheritsFrom(
            TRttiInstanceType(AType).MetaclassType) then
            raise EQuickJS.CreateFmt('Expected an instance of %s', [AType.Name]);
          obj := entry^.Instance;
        end;
        TValue.Make(@obj, AType.Handle, Result);
      end;
    tkInteger, tkInt64:
      Result := IntegerFromJS(Ctx, Value, AType);
    tkFloat:
      Result := TValue.From<Double>(Value.AsDouble(Ctx));
    tkEnumeration:
      if AType.Handle = TypeInfo(Boolean) then
        Result := TValue.From<Boolean>(Value.AsBoolean(Ctx))
      else
        Result := IntegerFromJS(Ctx, Value, AType);
    tkChar, tkWChar, tkString, tkLString, tkWString, tkUString:
      Result := TValue.From<string>(Value.AsString(Ctx));
  else
    Result := TValue.Empty;
  end;
end;

// Member callbacks run in Delphi's environment. Coercion may execute JS
// valueOf/toString methods, so marshal in the engine's environment.
class function TQJSRtti.ToJS(Ctx: TJSContext; const Value: TValue): TJSValue;
var
  fp: TQJSFloatingPointScope;
begin
  fp.EnterEngine;
  try
    Result := MarshalToJS(Ctx, Value);
  finally
    fp.Leave;
  end;
end;

class function TQJSRtti.FromJS(Ctx: TJSContext; const Value: TJSValue;
  AType: TRttiType): TValue;
var
  fp: TQJSFloatingPointScope;
begin
  fp.EnterEngine;
  try
    Result := MarshalFromJS(Ctx, Value, AType);
  finally
    fp.Leave;
  end;
end;

class function TQJSRtti.Build(Ctx: TJSContext; Instance: TObject;
  const Owner: IInterface): TJSValue;
var
  scope: IQJSRttiScope;
  cache: IQJSRttiCache;
  typ: TRttiType;

  // one frame per property: the closures below capture *their own* p, so a
  // getter never reads a property of another iteration
  procedure AddProperty(const Obj: TJSValue; const Prop: TRttiProperty);
  var
    p: TRttiProperty;
    atom: UInt32;
    key: UTF8String;
    getter, setter: TJSValue;
    flags: Integer;
  begin
    p := Prop;
    key := UTF8Encode(p.Name);
    atom := JS_NewAtom(Ctx.Handle, PAnsiChar(key));
    if atom = 0 then
      Ctx.CheckPending(p.Name);
    try
      getter := TJSValue.Undefined;
      setter := TJSValue.Undefined;
      if p.IsReadable then
      begin
        getter := Ctx.CreateFunction(
          function(const This: TJSValue;
            const Args: array of TJSValue): TJSValue
          begin
            Result := ToJS(Ctx, p.GetValue(Instance));
          end, 0, scope);
      end;
      try
        if p.IsWritable then
        begin
          setter := Ctx.CreateFunction(
            function(const This: TJSValue;
              const Args: array of TJSValue): TJSValue
            begin
              if System.Length(Args) = 0 then
                Exit(TJSValue.Undefined);
              p.SetValue(Instance, FromJS(Ctx, Args[0], p.PropertyType));
              Result := TJSValue.Undefined;
            end, 1, scope);
        end;
      except
        getter.Release(Ctx);
        raise;
      end;
      flags := JS_PROP_ENUMERABLE or JS_PROP_CONFIGURABLE;
      // the engine takes ownership of getter/setter, even on failure
      if JS_DefinePropertyGetSet(Ctx.Handle, Obj.Raw, atom,
        getter.Raw, setter.Raw, flags) < 0 then
        Ctx.CheckPending(p.Name);
    finally
      JS_FreeAtom(Ctx.Handle, atom);
    end;
  end;

  procedure AddMethod(const Obj: TJSValue; const Method: TRttiMethod);
  var
    m: TRttiMethod;
    params: TArray<TRttiParameter>;
    i: Integer;
    fn: TJSValue;
    name: UTF8String;
  begin
    m := Method;
    if m.IsConstructor or m.IsDestructor or m.IsStatic then
      Exit;
    // Descendants can publish RTTI for their overrides of TObject lifecycle hooks.
    if SameText(m.Name, 'Free') or SameText(m.Name, 'FreeInstance') or
       SameText(m.Name, 'NewInstance') or SameText(m.Name, 'AfterConstruction') or
       SameText(m.Name, 'BeforeDestruction') or SameText(m.Name, '_AddRef') or
       SameText(m.Name, '_Release') or SameText(m.Name, 'QueryInterface') then
      Exit;
    if (m.ReturnType <> nil) and not SupportedType(m.ReturnType) then
      Exit;
    params := m.GetParameters;
    for i := 0 to High(params) do
      if (params[i].Flags * [pfVar, pfOut, pfArray] <> []) or
         not SupportedType(params[i].ParamType) then
        Exit;
    name := UTF8Encode(m.Name);
    fn := Ctx.CreateFunction(
      function(const This: TJSValue;
        const Args: array of TJSValue): TJSValue
      var
        values: TArray<TValue>;
        n: Integer;
        ret: TValue;
      begin
        if Length(Args) < Length(params) then
          raise EQuickJS.CreateFmt('%s expects %d arguments, received %d',
            [m.Name, Length(params), Length(Args)]);
        SetLength(values, Length(params));
        for n := 0 to High(params) do
          values[n] := FromJS(Ctx, Args[n], params[n].ParamType);
        ret := m.Invoke(Instance, values);
        if m.ReturnType = nil then
          Result := TJSValue.Undefined
        else
          Result := ToJS(Ctx, ret);
      end, Length(params), scope);
    // Defining an own data property also works with inherited accessors.
    if JS_DefinePropertyValueStr(Ctx.Handle, Obj.Raw, PAnsiChar(name), fn.Raw,
      JS_PROP_WRITABLE or JS_PROP_ENUMERABLE or JS_PROP_CONFIGURABLE) < 0 then
      Ctx.CheckPending(m.Name);
  end;

  procedure AddMembers(AType: TRttiType; const Obj: TJSValue);
  var
    prop: TRttiProperty;
    meth: TRttiMethod;
  begin
    if (AType = nil) or (AType.Handle = TypeInfo(TObject)) or
       (AType.Handle = TypeInfo(TInterfacedObject)) then
      Exit;
    AddMembers(AType.BaseType, Obj);
    for prop in AType.GetDeclaredProperties do
      if (prop.Visibility in [mvPublic, mvPublished]) and
         SupportedType(prop.PropertyType) then
        AddProperty(Obj, prop);
    for meth in AType.GetDeclaredMethods do
      if meth.Visibility in [mvPublic, mvPublished] then
        AddMethod(Obj, meth);
  end;

begin
  if Ctx = nil then
    raise EQuickJS.Create('TQJSRtti.Build: context is nil');
  if Instance = nil then
    raise EQuickJS.Create('TQJSRtti.Build: instance is nil');
  cache := RttiCacheFor(Ctx);
  if cache.Find(Instance, Owner, Result) then
    Exit;
  Result := TJSValue.Wrap(JS_NewObjectClass(Ctx.Handle, RttiClassId));
  if Result.IsException then
    Ctx.CheckPending;
  try
    scope := TQJSRttiScope.Create;
    scope.Retain(Owner);
    typ := scope.Context.GetType(Instance.ClassInfo);
    AddMembers(typ, Result);
    cache.Add(Instance, Result, scope);
  except
    // a half-built wrapper is still an owned object: never leak it
    Result.Release(Ctx);
    raise;
  end;
end;

class procedure TQJSRtti.Expose(Ctx: TJSContext; Instance: TObject;
  const Name: string; const Owner: IInterface);
var
  obj: TJSValue;
begin
  obj := Build(Ctx, Instance, Owner);
  try
    Ctx.SetGlobalProperty(Name, obj);
  finally
    obj.Release(Ctx);
  end;
end;

initialization
  JS_NewClassID(@RttiClassId);
  Caches := TDictionary<TJSContext, IQJSRttiCache>.Create;
finalization
  FreeAndNil(Caches);

end.
