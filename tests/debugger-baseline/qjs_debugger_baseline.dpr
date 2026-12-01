program qjs_debugger_baseline;

{ Records the legacy debugger contract against the revisions listed in PLAN.md. }
{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  QuickJS;

const
  Positions =
    'function read() {'#10 +
    '  let value = 0;'#10 +
    '  value += 1; value *= 10;'#10 +
    '  return value;'#10 +
    '}'#10 +
    'read();'#10;
  Frames =
    'function outer(seed) {'#10 +
    '  let x = seed;'#10 +
    '  const constant = 5;'#10 +
    '  function inner(delta) {'#10 +
    '    let x = delta;'#10 +
    '    debugger;'#10 +
    '    return x + constant;'#10 +
    '  }'#10 +
    '  const innerResult = inner(2);'#10 +
    '  return x * 100 + innerResult;'#10 +
    '}'#10 +
    'outer(10);'#10;

procedure Probe;
var
  Context: IJSContext;
  Debugger: IJSDebugger;
  Code, ReadValue, ReadX, WriteX: IJSValue;
  Count, BeforeRun, PositionHits, SingleFunctionHits, DebuggerLineHits, Answer: Integer;
  PositionValue, SnapshotBefore, SnapshotAfter: Integer;
  CallbackError: string;
begin
  Context := QuickJSFactory.NewContext;
  ReadValue := Context.Eval('(o) => o.value');
  ReadX := Context.Eval('(o) => o.x');
  WriteX := Context.Eval('(o) => o.x = 99');
  Debugger := QuickJSFactory.NewDebugger(Context);
  Debugger.AddBreakpoint('positions.js', 3);
  Debugger.AddBreakpoint('single-line.js', 1);
  Debugger.Enable;
  PositionHits := 0;
  SingleFunctionHits := 0;
  DebuggerLineHits := 0;
  Count := 0;
  SnapshotBefore := -1;
  SnapshotAfter := -1;
  PositionValue := -1;
  Debugger.OnLine :=
    procedure(const Sender: IJSDebugger; const FileName: string;
      Line: Integer; PC: Pointer)
    var
      Snapshot: IJSValue;
    begin
      try
        Inc(Count);
        Writeln('line ', FileName, ':', Line);
        if (FileName = 'positions.js') and Sender.BreakpointHit then
        begin
          Inc(PositionHits);
          PositionValue := Context.Call(ReadValue, [Sender.Locals]).AsInteger;
        end;
        if (FileName = 'single-line.js') and Sender.BreakpointHit and
           (Sender.StackDepth > 1) then
          Inc(SingleFunctionHits);
        if (FileName = 'frames.js') and (Line = 6) then
          Inc(DebuggerLineHits);
        if (FileName = 'frames.js') and (Line = 7) then
        begin
          Snapshot := Sender.Locals;
          SnapshotBefore := Context.Call(ReadX, [Snapshot]).AsInteger;
          Context.Call(WriteX, [Snapshot]);
          SnapshotAfter := Context.Call(ReadX, [Snapshot]).AsInteger;
        end;
      except
        on E: Exception do
          CallbackError := E.ClassName + ': ' + E.Message;
      end;
    end;
  try
    Code := Context.Compile(Positions, 'positions.js');
    BeforeRun := Count;
    Writeln('positions.js after compile: line events=', BeforeRun);
    Answer := Context.EvalCompiled(Code).AsInteger;
    Writeln('positions.js line 3: hits=', PositionHits, ' value=', PositionValue,
      ' result=', Answer);
    if (BeforeRun <> 0) or (PositionHits <> 1) or (PositionValue <> 0) or
       (Answer <> 10) then
      raise Exception.Create('Unexpected legacy line breakpoint trace');

    Answer := Context.Eval(
      'function single() { let n = 1; n += 2; return n; } single();',
      'single-line.js').AsInteger;
    Writeln('single-line.js: nested function hits=', SingleFunctionHits,
      ' result=', Answer);
    if (SingleFunctionHits <> 1) or (Answer <> 3) then
      raise Exception.Create('Unexpected single-line function trace');

    Answer := Context.Eval(Frames, 'frames.js').AsInteger;
    Writeln('frames.js line 6: line events=', DebuggerLineHits);
    Writeln('frames.js line 7: snapshot x=', SnapshotBefore, ' -> ', SnapshotAfter,
      ' result=', Answer);
    if (SnapshotBefore <> 2) or (SnapshotAfter <> 99) or (Answer <> 1007) then
      raise Exception.Create('Unexpected legacy locals snapshot trace');
    if CallbackError <> '' then
      raise Exception.Create(CallbackError);
  finally
    Debugger.OnLine := nil;
  end;
end;

begin
  try
    Probe;
    QuickJSFactory.Platform.Finalize;
  except
    on E: Exception do
    begin
      Writeln('FAIL: ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
