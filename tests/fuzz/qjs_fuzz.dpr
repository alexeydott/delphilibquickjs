program qjs_fuzz;
{$APPTYPE CONSOLE}
{$R+}{$Q+}

uses
  System.SysUtils, QuickJS in '..\..\src\QuickJS.pas',
  QuickJS.GuardedHeap in 'QuickJS.GuardedHeap.pas';

const
  DefaultSeed = 20261201;
  DefaultCases = 256;

function Next(var State: UInt32; Limit: Integer): Integer;
begin
  State := UInt32((UInt64(1664525) * State + 1013904223) and $FFFFFFFF);
  Result := Integer((State shr 8) mod UInt32(Limit));
end;

function SampleText(var State: UInt32): string;
const
  Tokens: array[0..8] of string = ('a', #0, '"', '\', #10, #$03C0, #$0301, #$732B, #$D83D#$DE80);
var
  I, N: Integer;
begin
  N := Next(State, 33);
  Result := '';
  for I := 1 to N do Result := Result + Tokens[Next(State, Length(Tokens))];
end;

procedure Check(Condition: Boolean; const Message: string);
begin
  if not Condition then raise Exception.Create(Message);
end;

function Echo(const Host: IJSContext; const This: IJSValue;
  const Args: array of IJSValue): IJSValue;
begin
  Check(Length(Args) = 1, 'Unexpected callback arity');
  Result := Args[0];
end;

procedure CheckCase(const Ctx, Reader: IJSContext; var State: UInt32);
var
  Key, Text: string;
  A, B: Integer;
  Bytes: TBytes;
  Fn: IJSValue;
begin
  Text := SampleText(State);
  case Next(State, 4) of
    0: Key := '';
    1: Key := #0 + Text;
    2: Key := 'field' + #0 + SampleText(State);
  else
    Key := 'key_' + Text;
  end;
  A := Next(State, 100001) - 50000;
  B := Next(State, 100001) - 50000;
  Ctx.SetGlobalString('field', 'original');
  Ctx.SetGlobalString('key', Key);
  Ctx.SetGlobalString(Key, Text);
  Check(Ctx.GetGlobalProperty('field').AsString = 'original', 'Distinct property names aliased');
  Check(Ctx.Eval('globalThis[key]').AsString = Text, 'JS lookup changed the text');
  Ctx.Eval('globalThis[key] = 73');
  Check(Ctx.GetGlobalProperty(Key).AsInteger = 73, 'Delphi lookup used the wrong property');
  Ctx.RegisterFunction(Key, Echo, 1);
  Fn := Ctx.Eval('globalThis[key]');
  Check(Ctx.Call(Fn, [Ctx.NewString(Text)]).AsString = Text, 'Callback changed the argument');
  Ctx.SetGlobalString('text', Text);
  Ctx.SetGlobalProperty('a', Ctx.NewInteger(A));
  Ctx.SetGlobalProperty('b', Ctx.NewInteger(B));
  Bytes := Ctx.Serialize(Ctx.Eval('({sum:a+b, text, size:text.length})'));
  Reader.SetGlobalProperty('item', Reader.Deserialize(Bytes));
  Check(Reader.Eval('item.sum').AsInteger = A + B, 'Serialized sum mismatch');
  Check(Reader.Eval('item.size').AsInteger = Length(Text), 'UTF-16 length mismatch');
  Check(Reader.Eval('item.text').AsString = Text, 'Serialized text mismatch');
  Ctx.Eval('delete globalThis[key]');
end;

procedure CheckTypedPayload(const Ctx: IJSContext; var State: UInt32);
var
  bytes, slice: TBytes;
  offset, count, i: Integer;
  value: UInt64;
  id: IJSValue;
begin
  SetLength(bytes, Next(State, 129));
  for i := 0 to High(bytes) do bytes[i] := Next(State, 256);
  offset := Next(State, Length(bytes) + 1);
  count := Next(State, Length(bytes) - offset + 1);
  Ctx.SetGlobalProperty('payload', (Ctx as IJSBinary).NewUint8Array(bytes));
  slice := (Ctx as IJSBinary).CopyBytes(Ctx.Eval(Format('payload.subarray(%d,%d)', [offset, offset + count])));
  Check(Length(slice) = count, 'Subview length mismatch');
  for i := 0 to count - 1 do Check(slice[i] = bytes[offset + i], 'Subview byte mismatch');
  value := UInt64(State) shl 32;
  Next(State, 1);
  value := value or State;
  id := (Ctx as IJSBigIntFactory).NewBigUInt64(value);
  Check(id.AsString = UIntToStr(value), 'Unsigned BigInt decimal mismatch');
end;

// The Delphi arrays are an independent model of what each live handle owns.
procedure CheckHandles(const Runtime: IJSRuntime; var State: UInt32);
const
  SlotCount = 6;
var
  Slots: array[0..SlotCount-1] of IJSValue;
  Expected: array[0..SlotCount-1] of string;
  Present: array[0..SlotCount-1] of Boolean;
  Local, Sibling: IJSContext;
  I, J, Source, Dest: Integer;
begin
  Local := Runtime.NewContext;
  Sibling := Runtime.NewContext;
  FillChar(Present, SizeOf(Present), 0);
  for I := 1 to 20 do
  begin
    Source := Next(State, SlotCount);
    Dest := Next(State, SlotCount);
    case Next(State, 5) of
      0, 1: begin
        Expected[Dest] := SampleText(State);
        Slots[Dest] := Local.NewString(Expected[Dest]);
        Present[Dest] := True;
      end;
      2: if Present[Source] then
      begin
        Slots[Dest] := Slots[Source].Clone;
        Expected[Dest] := Expected[Source];
        Present[Dest] := True;
      end;
      3: begin
        Slots[Dest] := nil;
        Present[Dest] := False;
        Runtime.RunGC;
      end;
      4: if Present[Source] then
      begin
        Sibling.SetGlobalProperty('saved', Slots[Source]);
        Slots[Dest] := Sibling.GetGlobalProperty('saved');
        Expected[Dest] := Expected[Source];
        Present[Dest] := True;
      end;
    end;
    for J := 0 to High(Slots) do
      if Present[J] then Check(Slots[J].AsString = Expected[J], 'Retained handle changed');
  end;
end;

procedure CheckBoundaries(const Ctx, Other: IJSContext);
var
  Rejected: Boolean;
begin
  Ctx.SetGlobalString('sentinel', 'original');
  Rejected := False;
  try
    Ctx.SetGlobalProperty('sentinel', Other.NewObject);
  except
    on E: EQuickJS do Rejected := True;
  end;
  Check(Rejected, 'Accepted a foreign heap value');
  Check(Ctx.GetGlobalProperty('sentinel').AsString = 'original', 'Failed write changed state');

  Rejected := False;
  try
    Ctx.Deserialize(nil);
  except
    on E: EQuickJS do Rejected := True;
  end;
  Check(Rejected, 'Accepted empty serialized input');
  Ctx.Runtime.SetMemoryLimit(4 * 1024 * 1024);
  Rejected := False;
  try
    Ctx.Eval('new ArrayBuffer(8 * 1024 * 1024)');
  except
    on E: EQuickJSScript do Rejected := True;
  end;
  Check(Rejected, 'Allocation exceeded configured heap limit');
  Check(Ctx.Eval('6*7').AsInteger = 42, 'Context did not recover');
end;

procedure Run;
var
  Seed, State: UInt32;
  Cases, I: Integer;
  Ctx, Reader: IJSContext;
begin
  Seed := DefaultSeed;
  Cases := DefaultCases;
  if ParamCount > 2 then raise Exception.Create('Usage: qjs_fuzz [seed] [cases]');
  if ParamCount >= 1 then Seed := StrToUInt(ParamStr(1));
  if ParamCount >= 2 then Cases := StrToInt(ParamStr(2));
  if (Cases < 1) or (Cases > 10000) then raise Exception.Create('Cases must be 1..10000');
  Writeln('seed=', Seed, ' cases=', Cases);
  Flush(Output);
  CheckEngineHeap(Seed, Cases);
  Ctx := QuickJSFactory.NewContext;
  Reader := QuickJSFactory.NewContext;
  CheckBoundaries(Ctx, Reader);
  State := Seed;
  for I := 1 to Cases do
  try
    CheckCase(Ctx, Reader, State);
    CheckTypedPayload(Ctx, State);
    CheckHandles(Ctx.Runtime, State);
  except
    on E: Exception do
      raise Exception.CreateFmt('seed=%u case=%d: %s: %s', [Seed, I, E.ClassName, E.Message]);
  end;
end;

begin
  try
    Run;
    QuickJSFactory.Platform.Finalize;
    Writeln('FUZZ CHECK PASSED');
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.Message);
      ExitCode := 1;
    end;
  end;
end.
