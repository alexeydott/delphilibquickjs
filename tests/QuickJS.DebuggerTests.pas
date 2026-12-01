unit QuickJS.DebuggerTests;

interface

uses
  DUnitX.TestFramework, QuickJS;

type
  TStopCheck = reference to procedure(const Sender: IJSDebuggerEx;
    const Stop: TJSDebugStop);
  TPositionCheck = reference to function(const Sender: IJSDebuggerEx;
    const Stop: TJSDebugStop): Boolean;
  TSourceCheck = reference to procedure(const Sender: IJSDebuggerEx;
    const Source: TJSDebugSource);

  [TestFixture]
  TQuickJSDebuggerTests = class
  private
    FContext: IJSContext;
    FLegacy: IJSDebugger;
    FDebugger: IJSDebuggerEx;
    FCallbackError: string;
    procedure Attach;
    procedure WatchStops(const Check: TStopCheck);
    procedure WatchPositions(const Check: TPositionCheck);
    procedure WatchSources(const Check: TSourceCheck);
    procedure CheckCallbacks;
    procedure Bind(const Source: TJSDebugSource; Line, Column: Integer);
  public
    [Setup] procedure CreateContext;
    [TearDown] procedure ReleaseContext;
    [Test] procedure ExactBreakpointsStopBeforeBothStatementsOnOneLine;
    [Test] procedure DebuggerStatementInOptimizedFunctionPreservesLegacyLines;
    [Test] procedure DisablingAtBreakpointSuppressesPauseAndSubsequentHooks;
    [Test] procedure StepOverStopsBeforeSecondStatementOnTheSameLine;
    [Test] procedure DebuggerStatementInspectsAndChangesBothLiveFrames;
    [Test] procedure AssignmentToCapturedConstRaisesTypeError;
    [Test] procedure WatchUsesBlockScopeReceiverAndLiveClosures;
    [Test] procedure LocationsUseUtf16AndIncludeUnexecutedNestedStatements;
    [Test] procedure BoundSourceIdentifiesOneCompilationAndRepeatsInLoops;
    [Test] procedure StepPolicyTracksRecursiveActivationsAndCrossesSources;
    [Test] procedure EvalPublishesSourceBeforeExecutingAndDeduplicatesStopReasons;
    [Test] procedure StackIndicesIncludeNativeFrames;
    [Test] procedure LiveInspectionRejectsForeignThreadAndExpiredStop;
    [Test] procedure CallbackCanReleaseDebuggerAndContextAndReattach;
    [Test] procedure ReattachRestoresSourceMapsAndBreakpointsForRetainedHandlers;
    [Test] procedure ReadsDataWrittenBeforeDebuggerBytecodeChange;
    [Test] procedure UnknownSerializedVersionFailsAndReaderRecovers;
  end;

implementation

uses
  System.Classes, System.SysUtils, Winapi.Windows;

const
  PositionsJS =
    'function read() {'#10 +
    '  let value = 0;'#10 +
    '  value += 1; value *= 10;'#10 +
    '  return value;'#10 +
    '}'#10 +
    'read();'#10;
  FramesJS =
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

procedure CheckPosition(const Position: TJSDebugPosition; SourceId: UInt64;
  Line, Column: Integer);
begin
  Assert.AreEqual<UInt64>(SourceId, Position.SourceId);
  Assert.AreEqual(Line, Position.Line);
  Assert.AreEqual(Column, Position.Column);
end;

procedure AppendLine(var Trace: string; Line: Integer);
begin
  if Trace <> '' then
    Trace := Trace + ',';
  Trace := Trace + IntToStr(Line);
end;

procedure CheckScriptError(const Debugger: IJSDebuggerEx; StopId: UInt64;
  const Expression, ExpectedType: string; const ExpectedText: string = '');
var
  MessageText: string;
begin
  try
    Debugger.EvaluateInFrame(StopId, 0, Expression);
  except
    on E: EQuickJSScript do MessageText := E.Message;
  end;
  Assert.IsTrue(MessageText.Contains(ExpectedType), MessageText);
  if ExpectedText <> '' then
    Assert.IsTrue(MessageText.Contains(ExpectedText), MessageText);
end;

procedure CheckBindingError(const Check: TProc);
var
  Rejected: Boolean;
begin
  Rejected := False;
  try
    Check();
  except
    on E: EQuickJS do
      Rejected := not (E is EQuickJSScript);
  end;
  Assert.IsTrue(Rejected, 'Expected an invalid debugger operation to be rejected');
end;

procedure TQuickJSDebuggerTests.CreateContext;
begin
  FCallbackError := '';
  FContext := QuickJSFactory.NewContext;
  Attach;
end;

procedure TQuickJSDebuggerTests.Attach;
begin
  FLegacy := QuickJSFactory.NewDebugger(FContext);
  Assert.IsTrue(Supports(FLegacy, IJSDebuggerEx, FDebugger));
  FLegacy.Enable;
end;

procedure TQuickJSDebuggerTests.ReleaseContext;
begin
  if FDebugger <> nil then
  begin
    FDebugger.OnSource := nil;
    FDebugger.OnPosition := nil;
    FDebugger.OnStop := nil;
  end;
  if FLegacy <> nil then
    FLegacy.OnLine := nil;
  FDebugger := nil;
  FLegacy := nil;
  FContext := nil;
  QuickJSFactory.Platform.Finalize;
end;

procedure TQuickJSDebuggerTests.WatchStops(const Check: TStopCheck);
begin
  FDebugger.OnStop :=
    procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      try
        Check(Sender, Stop);
      except
        on E: Exception do
          if FCallbackError = '' then
            FCallbackError := E.ClassName + ': ' + E.Message;
      end;
    end;
end;

procedure TQuickJSDebuggerTests.WatchPositions(const Check: TPositionCheck);
begin
  FDebugger.OnPosition :=
    function(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop): Boolean
    begin
      Result := False;
      try
        Result := Check(Sender, Stop);
      except
        on E: Exception do
          if FCallbackError = '' then
            FCallbackError := E.ClassName + ': ' + E.Message;
      end;
    end;
end;

procedure TQuickJSDebuggerTests.WatchSources(const Check: TSourceCheck);
begin
  FDebugger.OnSource :=
    procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    begin
      try
        Check(Sender, Source);
      except
        on E: Exception do
          if FCallbackError = '' then
            FCallbackError := E.ClassName + ': ' + E.Message;
      end;
    end;
end;

procedure TQuickJSDebuggerTests.CheckCallbacks;
begin
  Assert.AreEqual('', FCallbackError);
end;

procedure TQuickJSDebuggerTests.Bind(const Source: TJSDebugSource; Line, Column: Integer);
var
  Bound: TJSDebugPosition;
begin
  Assert.IsTrue(FDebugger.AddBreakpoint(Source.Id, Line, Column, Bound),
    Format('Expected a statement at %s:%d:%d', [Source.FileName, Line, Column]));
  CheckPosition(Bound, Source.Id, Line, Column);
end;

procedure TQuickJSDebuggerTests.ExactBreakpointsStopBeforeBothStatementsOnOneLine;
var
  CompiledSource, Lookup: TJSDebugSource;
  Code: IJSValue;
  Publications, Stops, Answer: Integer;
  LegacyTrace: string;
begin
  Publications := 0;
  Stops := 0;
  WatchSources(procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    begin
      Inc(Publications);
      CompiledSource := Source;
    end);
  FLegacy.OnLine := procedure(const Sender: IJSDebugger; const FileName: string;
    Line: Integer; PC: Pointer)
    begin
      if FileName = 'positions.js' then
        AppendLine(LegacyTrace, Line);
    end;
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    var
      ExpectedColumn, CurrentValue: Integer;
    begin
      Inc(Stops);
      Assert.AreEqual('positions.js', Stop.FileName);
      Assert.AreEqual(Ord(jdrBreakpoint), Ord(Stop.Reason));
      ExpectedColumn := 3;
      if Stops = 2 then
        ExpectedColumn := 15;
      CheckPosition(Stop.Position, CompiledSource.Id, 3, ExpectedColumn);
      CurrentValue := Sender.EvaluateInFrame(Stop.Id, 0, 'value').AsInteger;
      Assert.AreEqual(Stops - 1, CurrentValue);
      System.Writeln(Format('positions.js breakpoint (%d,%d): value=%d',
        [Stop.Position.Line, Stop.Position.Column, CurrentValue]));
    end);

  Code := FContext.Compile(PositionsJS, 'positions.js');
  CheckCallbacks;
  Assert.AreEqual(1, Publications);
  Assert.AreEqual(0, Stops);
  Assert.AreEqual('', LegacyTrace);
  Assert.AreEqual('positions.js', CompiledSource.FileName);
  Assert.IsTrue(CompiledSource.Id <> 0);
  Assert.IsTrue(FDebugger.TryGetSource(CompiledSource.Id, Lookup));
  Assert.AreEqual(CompiledSource.FileName, Lookup.FileName);
  Assert.AreEqual<NativeInt>(Length(CompiledSource.Positions), Length(Lookup.Positions));
  Bind(CompiledSource, 3, 3);
  Bind(CompiledSource, 3, 15);

  Answer := FContext.EvalCompiled(Code).AsInteger;
  CheckCallbacks;
  Assert.AreEqual(10, Answer);
  Assert.AreEqual(2, Stops);
  Assert.AreEqual('1,6,1,2,3,4', LegacyTrace);
  System.Writeln(Format('positions.js result: %d', [Answer]));
end;

procedure TQuickJSDebuggerTests.DebuggerStatementInOptimizedFunctionPreservesLegacyLines;
const
  Script =
    'function f() {'#10 +
    '  1;'#10 +
    '  debugger;'#10 +
    '  2;'#10 +
    '}'#10 +
    'f();'#10;
var
  LegacyTrace: string;
  Stops: Integer;
begin
  Stops := 0;
  FLegacy.OnLine := procedure(const Sender: IJSDebugger; const FileName: string;
    Line: Integer; PC: Pointer)
    begin
      if FileName = 'optimized.js' then
        AppendLine(LegacyTrace, Line);
    end;
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(Stops);
      Assert.AreEqual(Ord(jdrDebuggerStatement), Ord(Stop.Reason));
      Assert.IsTrue(Stop.Position.SourceId <> 0);
      CheckPosition(Stop.Position, Stop.Position.SourceId, 3, 3);
    end);

  Assert.IsTrue(FContext.Eval(Script, 'optimized.js').IsUndefined);
  CheckCallbacks;
  Assert.AreEqual(1, Stops);
  Assert.AreEqual('1,6,4', LegacyTrace);
end;

procedure TQuickJSDebuggerTests.StepOverStopsBeforeSecondStatementOnTheSameLine;
var
  ScriptSource: TJSDebugSource;
  Code: IJSValue;
  Stops, Answer: Integer;
  StepInActivation: UInt64;
begin
  Stops := 0;
  StepInActivation := 0;
  WatchSources(procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    begin ScriptSource := Source; end);
  WatchPositions(function(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop): Boolean
    begin
      Result := (StepInActivation <> 0) and
        (Sender.Frames(Stop.Id)[0].Id = StepInActivation);
    end);
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(Stops);
      if Stops = 1 then
      begin
        Assert.AreEqual(Ord(jdrBreakpoint), Ord(Stop.Reason));
        CheckPosition(Stop.Position, ScriptSource.Id, 3, 3);
        Assert.AreEqual(0, Sender.EvaluateInFrame(Stop.Id, 0, 'value').AsInteger);
        StepInActivation := Sender.Frames(Stop.Id)[0].Id;
        Assert.IsTrue(StepInActivation <> 0);
      end
      else
      begin
        Assert.AreEqual(Ord(jdrStep), Ord(Stop.Reason));
        CheckPosition(Stop.Position, ScriptSource.Id, 3, 15);
        Assert.AreEqual(1, Sender.EvaluateInFrame(Stop.Id, 0, 'value').AsInteger);
        StepInActivation := 0;
        System.Writeln('positions.js Step Over (3,15): value=1');
      end;
    end);

  Code := FContext.Compile(PositionsJS, 'positions.js');
  Bind(ScriptSource, 3, 3);
  Answer := FContext.EvalCompiled(Code).AsInteger;
  CheckCallbacks;
  Assert.AreEqual(10, Answer);
  Assert.AreEqual(2, Stops);
end;

procedure TQuickJSDebuggerTests.DebuggerStatementInspectsAndChangesBothLiveFrames;
var
  PlainContext: IJSContext;
  Stops, Answer: Integer;
begin
  Stops := 0;
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    var
      Stack: TArray<TJSDebugFrame>;
    begin
      Inc(Stops);
      Assert.AreEqual('frames.js', Stop.FileName);
      Assert.AreEqual(Ord(jdrDebuggerStatement), Ord(Stop.Reason));
      CheckPosition(Stop.Position, Stop.Position.SourceId, 6, 5);
      Assert.IsTrue(Stop.Position.IsDebuggerStatement);
      Stack := Sender.Frames(Stop.Id);
      Assert.IsTrue(Length(Stack) >= 2);
      Assert.AreEqual(0, Stack[0].Index);
      Assert.AreEqual('inner', Stack[0].Name);
      CheckPosition(Stack[0].Position, Stop.Position.SourceId, 6, 5);
      Assert.AreEqual(1, Stack[1].Index);
      Assert.AreEqual('outer', Stack[1].Name);
      Assert.AreEqual(9, Stack[1].Position.Line);
      Assert.AreEqual(2, Sender.EvaluateInFrame(Stop.Id, 0, 'x').AsInteger);
      Assert.AreEqual(2, Sender.EvaluateInFrame(Stop.Id, 0, 'delta').AsInteger);
      Assert.AreEqual(5, Sender.EvaluateInFrame(Stop.Id, 0, 'constant').AsInteger);
      Assert.AreEqual(10, Sender.EvaluateInFrame(Stop.Id, 1, 'x').AsInteger);
      Assert.AreEqual(10, Sender.EvaluateInFrame(Stop.Id, 1, 'seed').AsInteger);
      CheckScriptError(Sender, Stop.Id, '(()=>{throw new TypeError("watch-check")})()',
        'TypeError', 'watch-check');
      Assert.AreEqual(5, Sender.EvaluateInFrame(Stop.Id, 0, 'constant').AsInteger);
      Assert.AreEqual(3, Sender.EvaluateInFrame(Stop.Id, 0, 'x = 3').AsInteger);
      Assert.AreEqual(11, Sender.EvaluateInFrame(Stop.Id, 1, 'x = 11').AsInteger);
      Assert.AreEqual(3, Sender.EvaluateInFrame(Stop.Id, 0, 'x').AsInteger);
      Assert.AreEqual(11, Sender.EvaluateInFrame(Stop.Id, 1, 'x').AsInteger);
      System.Writeln('frames.js debugger (6,5): inner x=2 delta=2 constant=5, outer x=10 seed=10');
      System.Writeln('frames.js watch: TypeError(watch-check), constant=5, inner x=3, outer x=11');
    end);

  Answer := FContext.Eval(FramesJS, 'frames.js').AsInteger;
  CheckCallbacks;
  Assert.AreEqual(1, Stops);
  Assert.AreEqual(1108, Answer);

  PlainContext := QuickJSFactory.NewContext;
  Assert.AreEqual(1007, PlainContext.Eval(FramesJS, 'frames.js').AsInteger);
  System.Writeln(Format('frames.js result: %d, debugger disabled: 1007', [Answer]));
end;

procedure TQuickJSDebuggerTests.AssignmentToCapturedConstRaisesTypeError;
var
  Stops, Answer: Integer;
begin
  Stops := 0;
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(Stops);
      CheckScriptError(Sender, Stop.Id, 'constant = 6', 'TypeError');
      Assert.AreEqual(5, Sender.EvaluateInFrame(Stop.Id, 0, 'constant').AsInteger);
    end);

  Answer := FContext.Eval(FramesJS, 'frames.js').AsInteger;
  CheckCallbacks;
  Assert.AreEqual(1007, Answer);
  Assert.AreEqual(1, Stops);
end;

procedure TQuickJSDebuggerTests.WatchUsesBlockScopeReceiverAndLiveClosures;
const
  Script =
    'function make() {'#10 +
    '  let captured = 1;'#10 +
    '  const watchHelper = () => { debugger; return ++captured; };'#10 +
    '  return {'#10 +
    '    bonus: 10,'#10 +
    '    run(a, b) {'#10 +
    '      let x = a;'#10 +
    '      {'#10 +
    '        debugger;'#10 +
    '        let x = a + b;'#10 +
    '        debugger;'#10 +
    '        this.total = x + captured;'#10 +
    '      }'#10 +
    '      { let x = b; debugger; this.total += x; }'#10 +
    '      return x + this.total + captured;'#10 +
    '    }'#10 +
    '  };'#10 +
    '}'#10 +
    'make().run(2, 3);'#10;
var
  Publications, Stops, Answer: Integer;
begin
  Publications := 0;
  Stops := 0;
  WatchSources(procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    begin Inc(Publications); end);
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(Stops);
      Assert.AreEqual(Ord(jdrDebuggerStatement), Ord(Stop.Reason));
      Assert.AreEqual(2, Sender.EvaluateInFrame(Stop.Id, 0, 'a').AsInteger);
      Assert.AreEqual(3, Sender.EvaluateInFrame(Stop.Id, 0, 'b').AsInteger);
      Assert.AreEqual(10, Sender.EvaluateInFrame(Stop.Id, 0, 'this.bonus').AsInteger);
      case Stops of
        1:
          begin
            Assert.AreEqual(9, Stop.Position.Line);
            CheckScriptError(Sender, Stop.Id, 'x', 'ReferenceError');
            Assert.AreEqual(1, Sender.EvaluateInFrame(Stop.Id, 0, 'captured').AsInteger);
          end;
        2:
          begin
            Assert.AreEqual(11, Stop.Position.Line);
            Assert.AreEqual(5, Sender.EvaluateInFrame(Stop.Id, 0, 'x').AsInteger);
            Assert.AreEqual(2, Sender.EvaluateInFrame(Stop.Id, 0, 'watchHelper()').AsInteger);
            CheckScriptError(Sender, Stop.Id,
              '(()=>{captured = 7; throw new RangeError("keep side effect")})()',
              'RangeError', 'keep side effect');
            Assert.AreEqual(7, Sender.EvaluateInFrame(Stop.Id, 0, 'captured').AsInteger);
            Assert.AreEqual(8, Sender.EvaluateInFrame(Stop.Id, 0, 'x = 8').AsInteger);
          end;
        3:
          begin
            Assert.AreEqual(14, Stop.Position.Line);
            Assert.AreEqual(3, Sender.EvaluateInFrame(Stop.Id, 0, 'x').AsInteger);
            Assert.AreEqual(4, Sender.EvaluateInFrame(Stop.Id, 0, 'x = 4').AsInteger);
          end;
      else
        Assert.Fail('Unexpected recursive stop from a watch');
      end;
    end);

  // The two inner values contribute 8 + 7 and 4 to this.total.
  // The outer x stays 2 and the captured value stays 7.
  Answer := FContext.Eval(Script, 'scopes.js').AsInteger;
  CheckCallbacks;
  Assert.AreEqual(28, Answer);
  Assert.AreEqual(3, Stops);
  Assert.AreEqual(1, Publications);
end;

procedure TQuickJSDebuggerTests.LocationsUseUtf16AndIncludeUnexecutedNestedStatements;
const
  UnicodeLine = #9'/*'#$0416#$D83D#$DE00'*/ value += 1; value *= 10;';
  BranchLine = '  if (flag) { value += 100; }';
  Script =
    'function coords(flag) {'#13#10 +
    '  // debugger; comment only'#13#10 +
    '  let value = 0;'#13#10 +
    UnicodeLine + #13#10 +
    BranchLine + #13#10 +
    '  return value;'#13#10 +
    '}'#13#10 +
    'coords(false);'#13#10;
var
  ScriptSource: TJSDebugSource;
  Code: IJSValue;
  Unused: TJSDebugPosition;
  FirstColumn, SecondColumn, BranchColumn, Stops, Answer: Integer;
begin
  FirstColumn := Pos('value +=', UnicodeLine);
  SecondColumn := Pos('value *=', UnicodeLine);
  BranchColumn := Pos('value +=', BranchLine);
  Stops := 0;
  WatchSources(procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    begin ScriptSource := Source; end);
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(Stops);
      if Stops = 1 then
        CheckPosition(Stop.Position, ScriptSource.Id, 4, FirstColumn)
      else
        CheckPosition(Stop.Position, ScriptSource.Id, 4, SecondColumn);
      Assert.AreEqual(Stops - 1, Sender.EvaluateInFrame(Stop.Id, 0, 'value').AsInteger);
    end);

  Code := FContext.Compile(Script, 'unicode.js');
  Assert.IsFalse(FDebugger.AddBreakpoint(ScriptSource.Id, 2, 3, Unused));
  Assert.IsFalse(FDebugger.AddBreakpoint(ScriptSource.Id, 3, 2, Unused));
  Bind(ScriptSource, 4, FirstColumn);
  Bind(ScriptSource, 4, SecondColumn);
  Bind(ScriptSource, 5, BranchColumn);

  Answer := FContext.EvalCompiled(Code).AsInteger;
  CheckCallbacks;
  Assert.AreEqual(10, Answer);
  Assert.AreEqual(2, Stops);
end;

procedure TQuickJSDebuggerTests.BoundSourceIdentifiesOneCompilationAndRepeatsInLoops;
const
  Script =
    'function count() {'#10 +
    '  let n = 0;'#10 +
    '  for (let i = 0; i < 3; ++i) {'#10 +
    '    n += 2;'#10 +
    '  }'#10 +
    '  return n;'#10 +
    '}'#10 +
    'count();'#10;
var
  FirstSource, LatestSource: TJSDebugSource;
  FirstCode, ReplacementCode, OtherCode: IJSValue;
  Stops: Integer;
begin
  Stops := 0;
  WatchSources(procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    begin LatestSource := Source; end);
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      CheckPosition(Stop.Position, FirstSource.Id, 4, 5);
      Assert.AreEqual(Stops, Sender.EvaluateInFrame(Stop.Id, 0, 'i').AsInteger);
      Assert.AreEqual(2 * Stops, Sender.EvaluateInFrame(Stop.Id, 0, 'n').AsInteger);
      Inc(Stops);
    end);

  FirstCode := FContext.Compile(Script, 'loop.js');
  FirstSource := LatestSource;
  Bind(FirstSource, 4, 5);
  ReplacementCode := FContext.Compile(Script, 'loop.js');
  Assert.IsTrue(FirstSource.Id <> LatestSource.Id);
  OtherCode := FContext.Compile(Script, 'other.js');
  Assert.IsTrue(FirstSource.Id <> LatestSource.Id);

  Assert.AreEqual(6, FContext.EvalCompiled(ReplacementCode).AsInteger);
  Assert.AreEqual(6, FContext.EvalCompiled(OtherCode).AsInteger);
  CheckCallbacks;
  Assert.AreEqual(0, Stops);
  Assert.AreEqual(6, FContext.EvalCompiled(FirstCode).AsInteger);
  CheckCallbacks;
  Assert.AreEqual(3, Stops);
  FLegacy.ClearBreakpoints;
  Assert.AreEqual(6, FContext.EvalCompiled(FirstCode).AsInteger);
  CheckCallbacks;
  Assert.AreEqual(3, Stops);
end;

procedure TQuickJSDebuggerTests.StepPolicyTracksRecursiveActivationsAndCrossesSources;
const
  WorkerScript =
    'function recur(n) {'#10 +
    '  if (n === 0) { return 40; }'#10 +
    '  const result = recur(n - 1);'#10 +
    '  return result + 1;'#10 +
    '}'#10 +
    'function start() {'#10 +
    '  let result = recur(2);'#10 +
    '  return result;'#10 +
    '}'#10;
  MainScript =
    'let result = start();'#10 +
    'result;'#10;
var
  LatestSource, WorkerSource, MainSource: TJSDebugSource;
  MainCode: IJSValue;
  Stage: Integer;
  ParentId: UInt64;
begin
  Stage := 0;
  ParentId := 0;
  WatchSources(procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    begin LatestSource := Source; end);
  FContext.Eval(WorkerScript, 'worker.js');
  WorkerSource := LatestSource;
  MainCode := FContext.Compile(MainScript, 'main.js');
  MainSource := LatestSource;
  Bind(MainSource, 1, 1);

  WatchPositions(function(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop): Boolean
    begin
      case Stage of
        1, 2, 4: Result := True; // Trace Into ignores frame identity.
        3, 5: Result := Sender.Frames(Stop.Id)[0].Id = ParentId;
        6: Result := (Stop.Position.SourceId = MainSource.Id) and
            (Stop.Position.Line = 2) and (Stop.Position.Column = 1);
      else
        Result := False;
      end;
    end);
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    var
      Stack: TArray<TJSDebugFrame>;
    begin
      Stack := Sender.Frames(Stop.Id);
      if Stage > 0 then
        Assert.AreEqual(Ord(jdrStep), Ord(Stop.Reason));
      case Stage of
        0:
          begin
            CheckPosition(Stop.Position, MainSource.Id, 1, 1);
            Assert.AreEqual(Ord(jdrBreakpoint), Ord(Stop.Reason));
          end;
        1:
          begin
            CheckPosition(Stop.Position, WorkerSource.Id, 7, 3);
            Assert.AreEqual('start', Stack[0].Name);
          end;
        2:
          begin
            CheckPosition(Stop.Position, WorkerSource.Id, 2, 3);
            Assert.AreEqual('recur', Stack[0].Name);
            Assert.AreEqual(2, Sender.EvaluateInFrame(Stop.Id, 0, 'n').AsInteger);
            ParentId := Stack[0].Id;
          end;
        3:
          begin
            CheckPosition(Stop.Position, WorkerSource.Id, 3, 3);
            Assert.AreEqual<UInt64>(ParentId, Stack[0].Id);
          end;
        4:
          begin
            CheckPosition(Stop.Position, WorkerSource.Id, 2, 3);
            Assert.AreEqual('recur', Stack[0].Name);
            Assert.IsTrue(ParentId <> Stack[0].Id);
            Assert.AreEqual<UInt64>(ParentId, Stack[1].Id);
            Assert.AreEqual(1, Sender.EvaluateInFrame(Stop.Id, 0, 'n').AsInteger);
          end;
        5:
          begin
            CheckPosition(Stop.Position, WorkerSource.Id, 4, 3);
            Assert.AreEqual<UInt64>(ParentId, Stack[0].Id);
            Assert.AreEqual(41, Sender.EvaluateInFrame(Stop.Id, 0, 'result').AsInteger);
          end;
        6:
          begin
            CheckPosition(Stop.Position, MainSource.Id, 2, 1);
            Assert.AreEqual(42, Sender.EvaluateInFrame(Stop.Id, 0, 'result').AsInteger);
          end;
      else
        Assert.Fail('Unexpected additional step');
      end;
      Inc(Stage);
    end);

  Assert.AreEqual(42, FContext.EvalCompiled(MainCode).AsInteger);
  CheckCallbacks;
  Assert.AreEqual(7, Stage);
end;

procedure TQuickJSDebuggerTests.EvalPublishesSourceBeforeExecutingAndDeduplicatesStopReasons;
const
  Script =
    'tick();'#10 +
    'const text = "debugger;";'#10 +
    'const pattern = /debugger;/;'#10 +
    '/* debugger; */'#10 +
    'function endOfFunction() {'#10 +
    '  debugger;'#10 +
    '}'#10 +
    'endOfFunction(); 42;'#10;
var
  Publications, Stops, SideEffects, DebuggerPoints, Answer: Integer;
  SourceId: UInt64;
  Tick: TJSCallback;
begin
  Publications := 0;
  Stops := 0;
  SideEffects := 0;
  DebuggerPoints := 0;
  SourceId := 0;
  Tick := function(const Context: IJSContext;
    const This: IJSValue; const Args: array of IJSValue): IJSValue
    begin
      Inc(SideEffects);
      Result := nil;
    end;
  FContext.RegisterFunction('tick', Tick);
  WatchSources(procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    var
      Point, Bound: TJSDebugPosition;
    begin
      Inc(Publications);
      Assert.AreEqual(0, SideEffects);
      Assert.AreEqual('coincident.js', Source.FileName);
      SourceId := Source.Id;
      for Point in Source.Positions do
        if Point.IsDebuggerStatement then
        begin
          Inc(DebuggerPoints);
          CheckPosition(Point, SourceId, 6, 3);
        end;
      Assert.IsTrue(Sender.AddBreakpoint(Source.Id, 6, 3, Bound));
      CheckPosition(Bound, SourceId, 6, 3);
      Assert.IsTrue(Sender.AddBreakpoint(Source.Id, 1, 1, Bound));
      CheckPosition(Bound, SourceId, 1, 1);
    end);
  WatchPositions(function(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop): Boolean
    begin Result := Stop.Position.IsDebuggerStatement; end);
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(Stops);
      if Stops = 1 then
      begin
        Assert.AreEqual(0, SideEffects);
        Assert.AreEqual(Ord(jdrBreakpoint), Ord(Stop.Reason));
        CheckPosition(Stop.Position, SourceId, 1, 1);
      end
      else
      begin
        Assert.AreEqual(1, SideEffects);
        Assert.AreEqual(Ord(jdrDebuggerStatement), Ord(Stop.Reason));
        CheckPosition(Stop.Position, SourceId, 6, 3);
      end;
    end);

  Answer := FContext.Eval(Script, 'coincident.js').AsInteger;
  CheckCallbacks;
  Assert.AreEqual(42, Answer);
  Assert.AreEqual(1, Publications);
  Assert.AreEqual(2, Stops);
  Assert.AreEqual(1, DebuggerPoints);
end;

procedure TQuickJSDebuggerTests.StackIndicesIncludeNativeFrames;
const
  Script =
    'function outer(seed) {'#10 +
    '  return [seed].map(function visit(item) {'#10 +
    '    debugger;'#10 +
    '    return item + seed;'#10 +
    '  })[0];'#10 +
    '}'#10 +
    'outer(6);'#10;
var
  Stops, Answer: Integer;
begin
  Stops := 0;
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    var
      Stack: TArray<TJSDebugFrame>;
      NativeIndex, OuterIndex, I: Integer;
      StopId: UInt64;
    begin
      Inc(Stops);
      Stack := Sender.Frames(Stop.Id);
      Assert.IsTrue(Length(Stack) >= 3);
      Assert.AreEqual('visit', Stack[0].Name);
      Assert.AreEqual(6, Sender.EvaluateInFrame(Stop.Id, 0, 'item').AsInteger);
      NativeIndex := -1;
      OuterIndex := -1;
      for I := 1 to High(Stack) do
      begin
        Assert.AreEqual(I, Stack[I].Index);
        if Stack[I].IsNative then
          NativeIndex := I;
        if Stack[I].Name = 'outer' then
        begin
          OuterIndex := I;
          Break;
        end;
      end;
      Assert.IsTrue(NativeIndex > 0);
      Assert.IsTrue(OuterIndex > NativeIndex);
      StopId := Stop.Id;
      CheckBindingError(procedure
        begin FDebugger.EvaluateInFrame(StopId, NativeIndex, '1'); end);
      Assert.AreEqual(7, Sender.EvaluateInFrame(Stop.Id, OuterIndex, 'seed = 7').AsInteger);
    end);

  Answer := FContext.Eval(Script, 'native-stack.js').AsInteger;
  CheckCallbacks;
  Assert.AreEqual(13, Answer);
  Assert.AreEqual(1, Stops);
end;

procedure TQuickJSDebuggerTests.LiveInspectionRejectsForeignThreadAndExpiredStop;
var
  Worker: TThread;
  FirstStop, CheckedStop: UInt64;
  ForeignError: string;
  ForeignWait: Cardinal;
  Stops: Integer;
  Started: Boolean;
  Value: IJSValue;
begin
  FirstStop := 0;
  Stops := 0;
  Started := False;
  ForeignWait := WAIT_FAILED;
  Worker := TThread.CreateAnonymousThread(procedure
    begin
      try
        FDebugger.EvaluateInFrame(FirstStop, 0, 'x');
      except
        on E: EQuickJS do ForeignError := E.Message;
      end;
    end);
  Worker.FreeOnTerminate := False;
  try
    WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
      begin
        Inc(Stops);
        CheckedStop := Stop.Id;
        if Stops = 1 then
        begin
          FirstStop := Stop.Id;
          Worker.Start;
          Started := True;
          ForeignWait := WaitForSingleObject(Worker.Handle, 5000);
          Value := Sender.EvaluateInFrame(Stop.Id, 0, 'x');
          CheckBindingError(procedure
            begin FDebugger.EvaluateInFrame(FirstStop, -1, 'x'); end);
          FLegacy.Resume;
          CheckBindingError(procedure
            begin FDebugger.EvaluateInFrame(FirstStop, 0, 'x'); end);
        end
        else
        begin
          Assert.IsTrue(FirstStop <> Stop.Id);
          CheckBindingError(procedure
            begin FDebugger.Frames(FirstStop); end);
          Assert.AreEqual(7, Sender.EvaluateInFrame(Stop.Id, 0, 'x').AsInteger);
        end;
      end);

    Assert.AreEqual(7, FContext.Eval(
      'function run() { let x = 6; debugger; ++x; debugger; return x; } run();',
      'lifecycle.js').AsInteger);
    CheckCallbacks;
    Assert.AreEqual(2, Stops);
    Assert.AreEqual(Cardinal(WAIT_OBJECT_0), ForeignWait);
    Assert.IsTrue(Worker.FatalException = nil);
    Assert.IsTrue(ForeignError <> '');
    CheckBindingError(procedure
      begin FDebugger.EvaluateInFrame(CheckedStop, 0, 'x'); end);
    Assert.AreEqual(6, Value.AsInteger);
  finally
    if not Started then
      Worker.Start;
    Worker.Free;
  end;
end;

procedure TQuickJSDebuggerTests.CallbackCanReleaseDebuggerAndContextAndReattach;
var
  Stops, Polls: Integer;
begin
  Stops := 0;
  Polls := 0;
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(Stops);
      FDebugger := nil;
      FLegacy := nil;
      FContext := nil;
      Assert.AreEqual(40, Sender.EvaluateInFrame(Stop.Id, 0, 'x').AsInteger);
    end);

  Assert.AreEqual(42, FContext.Eval('let x = 40; debugger; x + 2;', 'release.js').AsInteger);
  CheckCallbacks;
  Assert.AreEqual(1, Stops);
  Assert.IsTrue(FContext = nil);

  FContext := QuickJSFactory.NewContext;
  FContext.Runtime.SetInterruptHandler(function: Boolean
    begin
      Inc(Polls);
      Result := False;
    end);
  Attach;
  FLegacy.Disable;
  FContext.Eval('debugger; for (let i = 0; i < 100000; ++i) {}');
  Assert.AreEqual(1, Stops);
  Assert.IsTrue(Polls > 0);

  FDebugger := nil;
  FLegacy := nil;
  Attach;
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(Stops);
      Assert.AreEqual('reattach.js', Stop.FileName);
    end);
  Assert.AreEqual(42, FContext.Eval('debugger; 42;', 'reattach.js').AsInteger);
  CheckCallbacks;
  Assert.AreEqual(2, Stops);
end;

function SourceIndex(const Maps: array of TJSDebugSource; SourceId: UInt64): Integer;
var
  MapIndex: Integer;
begin
  for MapIndex := Low(Maps) to High(Maps) do
    if Maps[MapIndex].Id = SourceId then Exit(MapIndex);
  Assert.Fail('The retained function reported a different compilation ID');
  Result := -1;
end;

procedure TQuickJSDebuggerTests.ReattachRestoresSourceMapsAndBreakpointsForRetainedHandlers;
const
  PageName = 'page.js';
  Scripts: array[0..1] of string = (
    'globalThis.firstInit = (globalThis.firstInit || 0) + 1;'#10 +
    '(function onClick() {'#10 +
    '  debugger;'#10 +
    '  return 17;'#10 +
    '});',
    'globalThis.secondInit = (globalThis.secondInit || 0) + 1;'#10 +
    '(function onClick() {'#10 +
    '  return 23;'#10 +
    '});');
  ReturnLines: array[0..1] of Integer = (4, 3);
  ReturnValues: array[0..1] of Integer = (17, 23);
var
  Handlers: array[0..1] of IJSValue;
  OriginalMaps: array[0..1] of TJSDebugSource;
  Publications, BreakpointHits: array[0..1] of Integer;
  Compilations, StatementHits, Index, CallNumber: Integer;

  function RetainHandler(const Source: string): IJSValue;
  var
    Code: IJSValue;
  begin
    Code := FContext.Compile(Source, PageName);
    Result := FContext.EvalCompiled(Code);
  end;

begin
  Compilations := 0;
  StatementHits := 0;
  for Index := Low(Handlers) to High(Handlers) do
  begin
    Publications[Index] := 0;
    BreakpointHits[Index] := 0;
  end;
  WatchSources(procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    begin
      Assert.AreEqual(PageName, Source.FileName);
      Assert.IsTrue(Compilations <= High(OriginalMaps));
      OriginalMaps[Compilations] := Source;
      Inc(Compilations);
    end);
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Assert.AreEqual(Ord(jdrDebuggerStatement), Ord(Stop.Reason));
      CheckPosition(Stop.Position, OriginalMaps[0].Id, 3, 3);
      Inc(StatementHits);
    end);
  for Index := Low(Handlers) to High(Handlers) do
  begin
    Handlers[Index] := RetainHandler(Scripts[Index]);
    Assert.AreEqual(ReturnValues[Index], FContext.Call(Handlers[Index], []).AsInteger);
  end;
  CheckCallbacks;
  Assert.AreEqual(2, Compilations);
  Assert.IsTrue(OriginalMaps[0].Id <> OriginalMaps[1].Id);
  Assert.AreEqual(1, StatementHits);

  FDebugger.OnSource := nil;
  FDebugger.OnStop := nil;
  FDebugger := nil;
  FLegacy := nil;
  FContext.Runtime.RunGC;

  StatementHits := 0;
  FLegacy := QuickJSFactory.NewDebugger(FContext);
  Assert.IsTrue(Supports(FLegacy, IJSDebuggerEx, FDebugger));
  WatchSources(procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    var
      MapIndex, Point: Integer;
      Expected: TJSDebugPosition;
    begin
      MapIndex := SourceIndex(OriginalMaps, Source.Id);
      Inc(Publications[MapIndex]);
      Assert.AreEqual(PageName, Source.FileName);
      Assert.AreEqual(Length(OriginalMaps[MapIndex].Positions), Length(Source.Positions),
        'Reattachment must publish the whole map, including the top-level code');
      for Point := 0 to High(Source.Positions) do
      begin
        Expected := OriginalMaps[MapIndex].Positions[Point];
        CheckPosition(Source.Positions[Point], Expected.SourceId, Expected.Line, Expected.Column);
        Assert.IsTrue(Source.Positions[Point].IsDebuggerStatement = Expected.IsDebuggerStatement);
      end;
      Bind(Source, ReturnLines[MapIndex], 3);
    end);
  WatchPositions(function(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop): Boolean
    var
      Source: TJSDebugSource;
    begin
      Assert.IsTrue(Sender.TryGetSource(Stop.Position.SourceId, Source),
        'The source map must be available before delivering the first retained handler position');
      Assert.AreEqual(1, Publications[SourceIndex(OriginalMaps, Source.Id)]);
      Result := False;
    end);
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    var
      MapIndex: Integer;
    begin
      MapIndex := SourceIndex(OriginalMaps, Stop.Position.SourceId);
      Assert.AreEqual(PageName, Stop.FileName);
      if Stop.Reason = jdrDebuggerStatement then
      begin
        CheckPosition(Stop.Position, OriginalMaps[0].Id, 3, 3);
        Inc(StatementHits);
      end
      else
      begin
        Assert.AreEqual(Ord(jdrBreakpoint), Ord(Stop.Reason));
        CheckPosition(Stop.Position, OriginalMaps[MapIndex].Id, ReturnLines[MapIndex], 3);
        Inc(BreakpointHits[MapIndex]);
      end;
    end);
  FLegacy.Enable;
  for CallNumber := 1 to 2 do
    for Index := Low(Handlers) to High(Handlers) do
      Assert.AreEqual(ReturnValues[Index], FContext.Call(Handlers[Index], []).AsInteger);

  CheckCallbacks;
  Assert.AreEqual(2, StatementHits);
  for Index := Low(Handlers) to High(Handlers) do
  begin
    Assert.AreEqual(1, Publications[Index], 'Each live source must be published once per attachment');
    Assert.AreEqual(2, BreakpointHits[Index], 'Both calls must hit the exact bound position');
  end;
  Assert.AreEqual(1, FContext.GetGlobalProperty('firstInit').AsInteger);
  Assert.AreEqual(1, FContext.GetGlobalProperty('secondInit').AsInteger);
end;

procedure TQuickJSDebuggerTests.DisablingAtBreakpointSuppressesPauseAndSubsequentHooks;
var
  Code: IJSValue;
  DisabledHits, BreakpointHits, Stops: Integer;
begin
  DisabledHits := 0;
  BreakpointHits := 0;
  Stops := 0;
  Code := FContext.Compile(StringReplace(PositionsJS, 'return value;',
    'debugger; return value;', []), 'toggle.js');
  FLegacy.AddBreakpoint('toggle.js', 3);
  FLegacy.PauseTimeout := 5;
  FLegacy.PauseOnBreakpoint := True;
  FLegacy.OnLine :=
    procedure(const Sender: IJSDebugger; const FileName: string; Line: Integer; PC: Pointer)
    begin
      if not Sender.Enabled then
        Inc(DisabledHits)
      else if (FileName = 'toggle.js') and (Line = 3) then
      begin
        Inc(BreakpointHits);
        if BreakpointHits = 1 then Sender.Disable;
      end;
    end;
  WatchStops(procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Inc(Stops);
    end);
  Assert.AreEqual(10, FContext.EvalCompiled(Code).AsInteger);
  Assert.IsFalse(FLegacy.Enabled);
  Assert.IsFalse(FLegacy.PausedByTimeout, 'A disabled breakpoint still paused');
  Assert.AreEqual(10, FContext.EvalCompiled(Code).AsInteger);
  Assert.AreEqual(0, DisabledHits, 'Legacy line hook ran while disabled');
  Assert.AreEqual(0, Stops);
  FLegacy.PauseOnBreakpoint := False;
  FLegacy.Enable;
  Assert.AreEqual(10, FContext.EvalCompiled(Code).AsInteger);
  Assert.AreEqual(2, BreakpointHits, 'Previously compiled code should resume sending line events');
  Assert.AreEqual(1, Stops);
end;

procedure TQuickJSDebuggerTests.ReadsDataWrittenBeforeDebuggerBytecodeChange;
var
  Data: TBytes;
begin
  // Serialized by c65af5f6 from ({item:"old",values:[42,null]}).
  Data := TBytes.Create($05,$02,$08,$69,$74,$65,$6D,$0C,$76,$61,$6C,
    $75,$65,$73,$08,$02,$02,$07,$06,$6F,$6C,$64,$04,$09,$02,$05,$54,$01);
  FContext.SetGlobalProperty('restored', FContext.Deserialize(Data));
  Assert.AreEqual('{"item":"old","values":[42,null]}',
    FContext.Eval('JSON.stringify(restored)').AsString);
end;

procedure TQuickJSDebuggerTests.UnknownSerializedVersionFailsAndReaderRecovers;
var
  Data, UnknownFormat: TBytes;
  ErrorText: string;
begin
  Data := FContext.Serialize(FContext.NewInteger(42));
  Assert.IsTrue(Length(Data) > 1);
  UnknownFormat := Copy(Data);
  UnknownFormat[0] := $FF;

  try
    FContext.Deserialize(UnknownFormat);
  except
    on E: EQuickJSScript do ErrorText := E.Message;
  end;
  Assert.IsTrue(ErrorText.Contains('invalid version'), ErrorText);
  Assert.AreEqual(42, FContext.Deserialize(Data).AsInteger);
end;

initialization
  TDUnitX.RegisterTestFixture(TQuickJSDebuggerTests);

end.
