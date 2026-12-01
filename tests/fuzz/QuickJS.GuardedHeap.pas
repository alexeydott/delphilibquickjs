unit QuickJS.GuardedHeap;

interface

procedure CheckEngineHeap(Seed: UInt32; Cases: Integer);

implementation

uses
  System.SysUtils, System.Generics.Collections, QuickJS.Internal.Api,
  QuickJS.Internal.Platform;

const
  GuardSize = 16;
  LeftMark = $A9;
  RightMark = $53;

var
  Blocks: TDictionary<Pointer, NativeUInt>;
  Allocations, Reallocations: Integer;

procedure FailGuard(const Reason: string);
begin
  Writeln(ErrOutput, 'Engine allocation check failed: ', Reason);
  Halt(3); // Stop this isolated runner; never unwind Delphi through a C allocator call.
end;

function GuardsIntact(P: PByte; Size: NativeUInt): Boolean;
var
  I: Integer;
begin
  for I := 0 to GuardSize - 1 do
    if ((P - GuardSize + I)^ <> LeftMark) or ((P + Size + I)^ <> RightMark) then
      Exit(False);
  Result := True;
end;

function CheckedSize(Opaque, P: Pointer): NativeUInt; cdecl;
begin
  if P = nil then Exit(0);
  if not Blocks.TryGetValue(P, Result) then FailGuard('unknown block');
  if not GuardsIntact(P, Result) then FailGuard('guard bytes changed');
end;

function Allocate(Opaque: Pointer; Size: NativeUInt): Pointer; cdecl;
var
  Base: PByte;
begin
  if Size > NativeUInt(High(NativeInt)) - 2 * GuardSize then Exit(nil);
  Base := nil;
  try
    GetMem(Base, Size + 2 * GuardSize);
    Result := Base + GuardSize;
    FillChar(Base^, GuardSize, LeftMark);
    FillChar((PByte(Result) + Size)^, GuardSize, RightMark);
    Blocks.Add(Result, Size);
    Inc(Allocations);
  except
    on E: EOutOfMemory do
    begin
      FreeMem(Base);
      Result := nil;
    end;
  end;
end;

procedure Deallocate(Opaque, P: Pointer); cdecl;
begin
  if P = nil then Exit;
  CheckedSize(nil, P);
  Blocks.Remove(P);
  FreeMem(PByte(P) - GuardSize);
end;

function Resize(Opaque, P: Pointer; Size: NativeUInt): Pointer; cdecl;
var
  OldSize: NativeUInt;
begin
  if P = nil then Exit(Allocate(nil, Size));
  OldSize := CheckedSize(nil, P);
  if Size = 0 then
  begin
    Deallocate(nil, P);
    Exit(nil);
  end;
  Result := Allocate(nil, Size);
  if Result = nil then Exit;
  if OldSize > Size then OldSize := Size;
  if OldSize > 0 then Move(P^, Result^, OldSize);
  Deallocate(nil, P);
  Inc(Reallocations);
end;

procedure CheckDetector;
var
  Buffer: array[0..2 * GuardSize] of Byte;
  P: PByte;
begin
  P := @Buffer[GuardSize];
  FillChar(Buffer[0], GuardSize, LeftMark);
  FillChar(Buffer[GuardSize + 1], GuardSize, RightMark);
  if not GuardsIntact(P, 1) then FailGuard('invalid control');
  Buffer[0] := 0;
  if GuardsIntact(P, 1) then FailGuard('missed left control');
  Buffer[0] := LeftMark;
  Buffer[High(Buffer)] := 0;
  if GuardsIntact(P, 1) then FailGuard('missed right control');
end;

procedure CheckByteSubview(Ctx: PJSContext; Size: Integer; Seed: UInt32);
var
  source: UTF8String;
  view: JSValue;
  data: PByte;
  count: NativeUInt;
  offset, i: Integer;
begin
  offset := Integer(Seed mod UInt32(Size + 1));
  source := UTF8String(Format('Uint8Array.from({length:%d},(_,i)=>i & 255).subarray(%d)', [Size, offset]));
  view := JS_Eval(Ctx, PAnsiChar(source), Length(source), 'subview.js', JS_EVAL_TYPE_GLOBAL);
  try
    if qjs_is_exception(view) or (qjs_byte_span(Ctx, view, data, count) < 0) then
      raise Exception.Create('Could not acquire a Uint8Array span');
    if count <> NativeUInt(Size - offset) then raise Exception.Create('Incorrect guarded span length');
    for i := 0 to Integer(count) - 1 do
      if data[i] <> Byte((offset + i) and 255) then raise Exception.Create('Incorrect guarded span byte');
  finally
    qjs_free_value(Ctx, view);
  end;
end;

procedure Exercise(Ctx: PJSContext; Seed: UInt32; Cases: Integer);
var
  I, N, Actual: Integer;
  Source: UTF8String;
  Value: JSValue;
begin
  for I := 1 to Cases do
  begin
    Seed := UInt32((UInt64(1664525) * Seed + 1013904223) and $FFFFFFFF);
    N := 1 + Integer((Seed shr 12) mod 513);
    CheckByteSubview(Ctx, N, Seed);
    Source := UTF8String(Format('(() => {let a=[], b=new Uint16Array(%d);' +
      'for(let i=0;i<b.length;i++){b[i]=i; a.push(b[i])} return a.pop()})()', [N]));
    Value := JS_Eval(Ctx, PAnsiChar(Source), Length(Source), 'buffers.js', JS_EVAL_TYPE_GLOBAL);
    try
      if qjs_is_exception(Value) or (JS_ToInt32(Ctx, @Actual, Value) < 0) then
        raise Exception.CreateFmt('Could not evaluate buffer case %d', [I]);
      if Actual <> N - 1 then raise Exception.CreateFmt('Buffer mismatch at case %d', [I]);
    finally
      qjs_free_value(Ctx, Value);
    end;
  end;
end;

procedure CheckEngineHeap(Seed: UInt32; Cases: Integer);
var
  Host: TQJSPortHost;
  Runtime: PJSRuntime;
  Ctx: PJSContext;
begin
  CheckDetector;
  Host := Default(TQJSPortHost);
  Host.abi_version := QJS_PORT_ABI_VERSION;
  Host.alloc := Allocate;
  Host.realloc := Resize;
  Host.free := Deallocate;
  Host.usable_size := CheckedSize;
  Blocks := TDictionary<Pointer, NativeUInt>.Create;
  try
    if qjs_port_init(@Host) <> 0 then raise Exception.Create('Guarded port initialization failed');
    try
      Runtime := JS_NewRuntime;
      if Runtime = nil then raise Exception.Create('Could not allocate guarded runtime');
      try
        Ctx := JS_NewContext(Runtime);
        if Ctx = nil then raise Exception.Create('Could not allocate guarded context');
        try
          Exercise(Ctx, Seed, Cases);
        finally
          JS_FreeContext(Ctx);
        end;
      finally
        JS_FreeRuntime(Runtime);
      end;
    finally
      qjs_port_shutdown;
    end;
    if (Allocations = 0) or (Reallocations = 0) or (Blocks.Count <> 0) then
      raise Exception.CreateFmt('allocations=%d reallocations=%d live=%d',
        [Allocations, Reallocations, Blocks.Count]);
    Writeln('Guarded engine allocations=', Allocations, ' reallocations=', Reallocations,
      ' live=', Blocks.Count);
  finally
    Blocks.Free;
  end;
end;

end.
