unit QuickJS.Tests;

/// <summary>
///   DUnitX fixture for the QuickJS Delphi binding: values, exceptions,
///   callbacks, console, ES modules, promises and lifetime rules.
/// </summary>

interface

uses
  DUnitX.TestFramework,
  QuickJS.Internal.Context,
  QuickJS.Types,
  QuickJS.Internal.Api,
  QuickJS.Internal.Debugger,
  QuickJS.Internal.Rtti;

type
  /// sample model for the RTTI bridge tests
  TDemo = class
  private
    FName: string;
    FCount: Integer;
    FScore: Double;
    FChild: TDemo;
  public
    function Greet(const Who: string): string;
    function Add(const A, B: Integer): Integer;
    property Name: string read FName write FName;
    property Count: Integer read FCount write FCount;
    property Score: Double read FScore write FScore;
    property Child: TDemo read FChild write FChild;
  end;

  TRttiMode = (rmFirst, rmSecond, rmThird);
  TRttiBase = class
  private
    FBase: Integer;
  public
    function LabelText: string;
    property Level: Integer read FBase write FBase;
  end;

  TRttiModel = class(TRttiBase)
  private
    FLevel: Integer;
    FSmall: Byte;
    FMode: TRttiMode;
    FSigned: Int64;
    FUnsigned: UInt64;
    FChar: Char;
  public
    function LabelText: string; reintroduce;
    function Required(const N: Integer): Integer;
    procedure FreeInstance; override;
    procedure BeforeDestruction; override;
    property Level: Integer read FLevel write FLevel;
    property Small: Byte read FSmall write FSmall;
    property Mode: TRttiMode read FMode write FMode;
    property SignedValue: Int64 read FSigned write FSigned;
    property UnsignedValue: UInt64 read FUnsigned write FUnsigned;
    property Letter: Char read FChar write FChar;
  end;

  /// owner probe: counts destructor runs made by the engine finalizer
  TProbe = class(TInterfacedObject)
  public
    class var Released: Integer;
    destructor Destroy; override;
  end;

  [TestFixture]
  TQuickJSTests = class
  private
    FRuntime: TJSRuntime;
    FCtx: TJSContext;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;

    function EvalInt(const Source: string): Integer;
    function EvalText(const Source: string): string;
    procedure EvalVoid(const Source: string);

    [Test]
    procedure Math_PreservesSignedZero;
    [Test]
    procedure Clock_UsesHostTimezone;
    [Test]
    procedure Finalizer_RejectsNonFunction;
    [Test]
    procedure Jobs_FreeContextPreservesSiblingQueue;
    [Test]
    procedure Runtime_LimitsTotalLiveBuffers;
    [Test]
    procedure Callback_SharedBetweenContextsUsesOriginalFunction;
    [Test]
    procedure Console_ConversionAndHostErrorsAreCatchable;
    [Test]
    procedure Debugger_DetachingKeepsCurrentHostHandler;
    [Test]
    procedure Rtti_PublishesDerivedMembers;
    [Test]
    procedure Rtti_HidesOverriddenLifecycleMethods;
    [Test]
    procedure Rtti_DefinesOwnMethodOverInheritedSetter;
    [Test]
    procedure Rtti_RejectsOutOfRangeOrdinals;
    [Test]
    procedure Rtti_ConvertsWideIntegersExactly;
    [Test]
    procedure Rtti_RejectsMissingRequiredArgument;
    [Test]
    procedure Rtti_RejectsForeignCacheMutation;
    [Test]
    procedure Rtti_UsesIntrinsicObjectPrototype;
    [Test]
    procedure Eval_ArithmeticAndStrings;
    [Test]
    procedure Eval_JsonBigIntAndNumbers;
    [Test]
    procedure Eval_UnicodeRoundTrip;
    [Test]
    procedure Exceptions_AreWrappedWithMessageAndStack;
    [Test]
    procedure Callback_ReceivesArguments;
    [Test]
    procedure Callback_ExceptionBecomesJsError;
    [Test]
    procedure Callback_FinalizerReleasesClosureAndOwner;
    [Test]
    procedure Callback_CollectedFunctionReleasesOwner;
    [Test]
    procedure Rtti_MethodOutlivesItsWrapper;
    [Test]
    procedure Console_RoutesToHost;
    [Test]
    procedure Modules_StaticImportRunsExports;
    [Test]
    procedure Modules_DynamicImportRunsThroughJobs;
    [Test]
    procedure Promises_RunJobsResolves;
    [Test]
    procedure Contexts_AreIsolatedInOneRuntime;
    [Test]
    procedure Context_StandaloneOwnsItsRuntime;
    [Test]
    procedure Context_FinalizerRunsOnDestroy;
    [Test]
    procedure Values_HelpersAndKinds;
    [Test]
    procedure Context_CreateFunctionAndPending;
    [Test]
    procedure Context_GlobalsObjectsAndCall;
    [Test]
    procedure Context_CompileAndEvalModule;
    [Test]
    procedure Runtime_LimitsGCAndInterrupt;
    [Test]
    procedure Context_ReportsRunningState;
    [Test]
    procedure Debugger_ReportsLinesStackAndLocals;
    [Test]
    procedure Debugger_DetachesWhenContextDiesFirst;
    [Test]
    procedure Debugger_RejectsSecondInstance;
    [Test]
    procedure Debugger_PausesOnBreakpointUntilResumed;
    [Test]
    procedure Debugger_AbortStopsRunningScript;
    [Test]
    procedure Debugger_KeepsHostInterruptHandler;
    [Test]
    procedure Debugger_LateAbortIsIgnored;
    [Test]
    procedure Rtti_ExposesPropertiesAndMethods;
    [Test]
    procedure Rtti_ExposesNestedObjects;
    [Test]
    procedure Rtti_NestedWrappersAreCached;
    [Test]
    procedure Rtti_ReleaseDropsCachedWrapper;
    [Test]
    procedure Rtti_CollectedWrapperDropsItsCacheEntry;
    [Test]
    procedure Rtti_HidesObjectMembersAndRejectsNil;
    [Test]
    procedure Storage_WriteObjectRoundTrips;
  end;

implementation

uses
  System.SysUtils,
  System.Classes, System.DateUtils, System.SyncObjs;

const
  MATHLIB_SOURCE = 'export function triple(x) { return x * 3; }';

type
  { waits for the debugger to pause, then resumes it from another thread }
  TResumeThread = class(TThread)
  private
    FDebugger: TQJSDebugger;
    FSawPause: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(ADebugger: TQJSDebugger);
    property SawPause: Boolean read FSawPause;
  end;

constructor TResumeThread.Create(ADebugger: TQJSDebugger);
begin
  FDebugger := ADebugger;
  inherited Create(True);
end;

procedure TResumeThread.Execute;
var
  deadline: UInt64;
begin
  deadline := TThread.GetTickCount64 + 5000;
  while (not FDebugger.Paused) and (TThread.GetTickCount64 < deadline) do
    TThread.Sleep(1);
  FSawPause := FDebugger.Paused;
  FDebugger.Resume;
end;

procedure TQuickJSTests.Setup;
begin
  FRuntime := TJSRuntime.Create;
  FCtx := FRuntime.NewContext;
end;

procedure TQuickJSTests.TearDown;
begin
  FCtx.Free;
  FRuntime.Free;
end;

function TQuickJSTests.EvalInt(const Source: string): Integer;
var
  v: TJSValue;
begin
  v := FCtx.Eval(Source);
  try
    Result := v.AsInteger(FCtx);
  finally
    FCtx.FreeValue(v);
  end;
end;

function TQuickJSTests.EvalText(const Source: string): string;
var
  v: TJSValue;
begin
  v := FCtx.Eval(Source);
  try
    Result := v.AsString(FCtx);
  finally
    FCtx.FreeValue(v);
  end;
end;

procedure TQuickJSTests.EvalVoid(const Source: string);
var
  v: TJSValue;
begin
  v := FCtx.Eval(Source);
  FCtx.FreeValue(v);
end;

procedure TQuickJSTests.Clock_UsesHostTimezone;
var
  Month: Integer;
  UTC, Local: TDateTime;
begin
  for Month in [1, 7] do
  begin
    UTC := EncodeDate(2024, Month, 1);
    Local := TTimeZone.Local.ToLocalTime(UTC);
    Assert.AreEqual(Integer(Round((UTC - Local) * MinsPerDay)),
      EvalInt(Format('new Date(Date.UTC(2024,%d,1)).getTimezoneOffset()', [Month - 1])));
  end;
end;

procedure TQuickJSTests.Finalizer_RejectsNonFunction;
begin
  Assert.AreEqual(-1, JS_SetCFunctionFinalizer(FCtx.Handle, qjs_null, nil, nil));
  Assert.WillRaise(procedure begin FCtx.CheckPending; end, EQuickJSScript);
  Assert.AreEqual(3, EvalInt('1+2'));
end;

procedure TQuickJSTests.Jobs_FreeContextPreservesSiblingQueue;
var
  other: TJSContext;
  v: TJSValue;
begin
  other := FRuntime.NewContext;
  try
    v := other.Eval('Promise.resolve().then(() => 123)');
    v.Release(other);
    EvalVoid('Promise.resolve().then(() => globalThis.answer = 42)');
  finally
    other.Free;
  end;
  Assert.AreEqual(1, FRuntime.RunJobs);
  Assert.AreEqual(42, EvalInt('answer'));
end;

procedure TQuickJSTests.Math_PreservesSignedZero;
begin
  Assert.AreEqual('true,true,true', EvalText(
    '[Math.floor(-0), Math.ceil(-0.25), Math.trunc(-0.25)]' +
    '.map(x => Object.is(x, -0)).join(",")'));
end;

procedure TQuickJSTests.Runtime_LimitsTotalLiveBuffers;
begin
  FRuntime.SetMemoryLimit(4 * 1024 * 1024);
  Assert.AreEqual('limited', EvalText(
    '(() => { const keep = []; try {' +
    'for (let i=0; i<8; ++i) keep.push(new ArrayBuffer(1024*1024));' +
    'return "unlimited"; } catch (e) {return "limited";} })()'));
  Assert.AreEqual(42, EvalInt('6*7'));
end;

procedure TQuickJSTests.Callback_SharedBetweenContextsUsesOriginalFunction;
var
  other: TJSContext;
  fn, r: TJSValue;
begin
  other := FRuntime.NewContext;
  try
    other.RegisterFunction('local', function(const This: TJSValue;
      const Args: array of TJSValue): TJSValue
      begin Result := TJSValue.FromInteger(1); end);
    fn := FCtx.CreateFunction(function(const This: TJSValue;
      const Args: array of TJSValue): TJSValue
      begin Result := TJSValue.FromInteger(42); end);
    try
      r := other.Call(fn, [], TJSValue.Undefined);
      try
        Assert.AreEqual(42, r.AsInteger(other));
      finally
        r.Release(other);
      end;
    finally
      fn.Release(FCtx);
    end;
  finally
    other.Free;
  end;
end;

procedure TQuickJSTests.Console_ConversionAndHostErrorsAreCatchable;
begin
  FCtx.InstallConsole;
  FCtx.OverrideConsole(procedure(const Level, Text: string)
    begin
      raise Exception.Create('console handler failed');
    end);
  Assert.AreEqual('conversion failed', EvalText(
    'try { console.log({toString(){throw Error("conversion failed")}}); }' +
    'catch(e) { e.message }'));
  Assert.AreEqual('console handler failed', EvalText(
    'try { console.log(1); } catch(e) { e.message }'));
  Assert.AreEqual(42, EvalInt('40+2'));
end;

procedure TQuickJSTests.Debugger_DetachingKeepsCurrentHostHandler;
var
  other: TJSContext;
  dbg: TQJSDebugger;
  polls: Integer;
begin
  polls := 0;
  other := FRuntime.NewContext;
  dbg := TQJSDebugger.Create(other);
  try
    dbg.Enable;
    FRuntime.SetInterruptHandler(function: Boolean
      begin Inc(polls); Result := False; end);
    dbg.Disable;
    EvalVoid('for (let i=0; i<100000; i++) {}');
    Assert.IsTrue(polls > 0);
  finally
    other.Free;
    dbg.Free;
    FRuntime.SetInterruptHandler(nil);
  end;
end;

function TRttiBase.LabelText: string;
begin
  Result := 'base';
end;

function TRttiModel.LabelText: string;
begin
  Result := 'derived';
end;

function TRttiModel.Required(const N: Integer): Integer;
begin
  Result := N + 1;
end;

procedure TRttiModel.FreeInstance;
begin
  inherited;
end;

procedure TRttiModel.BeforeDestruction;
begin
  inherited;
end;

procedure TQuickJSTests.Rtti_HidesOverriddenLifecycleMethods;
var
  model: TRttiModel;
begin
  model := TRttiModel.Create;
  try
    TQJSRtti.Expose(FCtx, model, 'model');
    Assert.AreEqual('undefined,undefined', EvalText(
      '[typeof model.FreeInstance, typeof model.BeforeDestruction].join(",")'));
  finally
    model.Free;
  end;
end;

procedure TQuickJSTests.Rtti_PublishesDerivedMembers;
var
  model: TRttiModel;
begin
  model := TRttiModel.Create;
  try
    TQJSRtti.Expose(FCtx, model, 'model');
    EvalVoid('model.Level = 17');
    Assert.AreEqual(17, model.Level);
    Assert.AreEqual(0, TRttiBase(model).Level);
    Assert.AreEqual('derived', EvalText('model.LabelText()'));
  finally
    model.Free;
  end;
end;

procedure TQuickJSTests.Rtti_DefinesOwnMethodOverInheritedSetter;
var
  model: TRttiModel;
begin
  model := TRttiModel.Create;
  try
    EvalVoid('Object.defineProperty(Object.prototype, "Required", ' +
      '{set(){throw Error("unexpected prototype setter")}, configurable:true})');
    TQJSRtti.Expose(FCtx, model, 'model');
    Assert.AreEqual(42, EvalInt('model.Required(41)'));
    Assert.AreEqual('true', EvalText('Object.hasOwnProperty.call(model,"Required")'));
  finally
    model.Free;
  end;
end;

procedure TQuickJSTests.Rtti_RejectsOutOfRangeOrdinals;
var
  model: TRttiModel;
begin
  model := TRttiModel.Create;
  try
    model.Small := 11;
    model.Mode := rmSecond;
    TQJSRtti.Expose(FCtx, model, 'model');
    Assert.AreEqual('true,true,true,true,true', EvalText(
      '[()=>model.Small=256,()=>model.Small=-1,()=>model.Mode=3,' +
      '()=>model.Small=1.5,()=>model.Small=NaN].map(f=>{try {f(); return false}' +
      'catch(e){return true}}).join(",")'));
    Assert.AreEqual(11, Integer(model.Small));
    Assert.IsTrue(model.Mode = rmSecond);
    EvalVoid('model.Small=255;model.Mode=2;model.Letter="Z"');
    Assert.AreEqual(255, Integer(model.Small));
    Assert.IsTrue(model.Mode = rmThird);
    Assert.AreEqual('Z', EvalText('model.Letter'));
  finally
    model.Free;
  end;
end;

procedure TQuickJSTests.Rtti_ConvertsWideIntegersExactly;
var
  model: TRttiModel;
begin
  model := TRttiModel.Create;
  try
    model.SignedValue := Low(Int64);
    model.UnsignedValue := High(UInt64);
    TQJSRtti.Expose(FCtx, model, 'model');
    Assert.AreEqual('true,true', EvalText(
      '[model.SignedValue===-9223372036854775808n,' +
      'model.UnsignedValue===18446744073709551615n].join(",")'));
    EvalVoid('model.SignedValue=9223372036854775807n; model.UnsignedValue=9007199254740993n');
    Assert.AreEqual<Int64>(High(Int64), model.SignedValue);
    Assert.AreEqual<UInt64>(9007199254740993, model.UnsignedValue);
    Assert.AreEqual('true,true,true', EvalText(
      '[()=>model.UnsignedValue=-1n,()=>model.SignedValue=9223372036854775808n,' +
      '()=>model.UnsignedValue=18446744073709551616n].map(f=>{try{f();return false}' +
      'catch(e){return true}}).join(",")'));
    Assert.AreEqual<Int64>(High(Int64), model.SignedValue);
    Assert.AreEqual<UInt64>(9007199254740993, model.UnsignedValue);
    EvalVoid('model.SignedValue=-42; model.UnsignedValue=42');
    Assert.AreEqual('true,true', EvalText('[model.SignedValue===-42, model.UnsignedValue===42].join(",")'));
  finally
    model.Free;
  end;
end;

procedure TQuickJSTests.Rtti_RejectsMissingRequiredArgument;
var
  model: TRttiModel;
begin
  model := TRttiModel.Create;
  try
    TQJSRtti.Expose(FCtx, model, 'model');
    Assert.AreEqual('true', EvalText(
      'try {model.Required(); false} catch(e) { e.message.includes("Required") }'));
    Assert.AreEqual(42, EvalInt('model.Required(41, 99)'));
  finally
    model.Free;
  end;
end;

procedure TQuickJSTests.Rtti_RejectsForeignCacheMutation;
var
  model: TRttiModel;
  worker: TThread;
  refused: Integer;
begin
  model := TRttiModel.Create;
  try
    TQJSRtti.Expose(FCtx, model, 'model');
    refused := 0;
    worker := TThread.CreateAnonymousThread(procedure
      begin
        try TQJSRtti.Release(FCtx, model); except on E: EQuickJS do Inc(refused); end;
        try TQJSRtti.ReleaseAll(FCtx); except on E: EQuickJS do Inc(refused); end;
      end);
    worker.FreeOnTerminate := False;
    try
      worker.Start;
      worker.WaitFor;
      Assert.IsTrue(worker.FatalException = nil);
    finally
      worker.Free;
    end;
    Assert.AreEqual(2, refused);
    TQJSRtti.Expose(FCtx, model, 'alias');
    Assert.AreEqual('true', EvalText('model === alias'));
  finally
    model.Free;
  end;
end;

procedure TQuickJSTests.Rtti_UsesIntrinsicObjectPrototype;
var
  demo: TDemo;
begin
  demo := TDemo.Create;
  try
    EvalVoid('globalThis.origProto = Object.prototype; globalThis.Object = null');
    TQJSRtti.Expose(FCtx, demo, 'demo');
    Assert.AreEqual('true', EvalText('origProto.isPrototypeOf(demo)'));
  finally
    demo.Free;
  end;
end;

procedure TQuickJSTests.Eval_ArithmeticAndStrings;
begin
  Assert.AreEqual(3, EvalInt('1 + 2'));
  Assert.AreEqual('Hello, QuickJS!', EvalText('"Hello, " + "QuickJS!"'));
  Assert.AreEqual('32', EvalText('Math.sqrt(1024).toString()'), 'sqrt formats');
  Assert.AreEqual(2, EvalInt('"a1b22".replace(/[0-9]+/g, "").length'), 'regexp replace');
end;

procedure TQuickJSTests.Eval_JsonBigIntAndNumbers;
begin
  Assert.AreEqual('{"a":[1,2,3],"b":"x"}',
    EvalText('JSON.stringify({a:[1,2,3], b:"x"})'));
  Assert.AreEqual('1267650600228229401496703205376',
    EvalText('(2n ** 100n).toString()'));
  Assert.AreEqual('1234567.5', EvalText('(1234567.5).toString()'));
  Assert.AreEqual('3.25', EvalText('parseFloat("3.25").toString()'));
end;

procedure TQuickJSTests.Eval_UnicodeRoundTrip;
const
  CYRILLIC: string = #$043F#$0440#$0438#$0432#$0435#$0442;
var
  v: TJSValue;
begin
  v := FCtx.NewString(CYRILLIC);
  try
    Assert.AreEqual(CYRILLIC, v.AsString(FCtx), 'Delphi string survives JS');
  finally
    FCtx.FreeValue(v);
  end;
  Assert.AreEqual(6, EvalInt('"\u043F\u0440\u0438\u0432\u0435\u0442".length'),
    'utf-16 length of the literal');
end;

procedure TQuickJSTests.Exceptions_AreWrappedWithMessageAndStack;
var
  msg, stack, script: string;
begin
  msg := '';
  stack := '';
  script := '';
  try
    EvalVoid('throw new TypeError("boom");');
    Assert.Fail('no exception was raised');
  except
    on E: EQuickJSScript do
    begin
      msg := E.Message;
      stack := E.Stack;
      script := E.ScriptName;
    end;
  end;
  Assert.IsTrue(msg.Contains('boom'), 'message keeps the JS text, got: ' + msg);
  Assert.IsTrue(msg.Contains('TypeError'), 'message keeps the error type');
  Assert.IsTrue(stack <> '', 'stack is captured');
  Assert.IsTrue(script <> '', 'the script name is captured');
  Assert.IsTrue(FCtx.LastError <> '', 'LastError keeps the engine text');
end;

procedure TQuickJSTests.Callback_ReceivesArguments;
begin
  FCtx.RegisterFunction('delphiAdd', function(const This: TJSValue;
    const Args: array of TJSValue): TJSValue
    begin
      Result := TJSValue.FromInteger(Args[0].AsInteger(FCtx) + Args[1].AsInteger(FCtx));
    end, 2);
  Assert.AreEqual(42, EvalInt('delphiAdd(40, 2)'));
  Assert.AreEqual(7, EvalInt('delphiAdd(delphiAdd(1, 2), 4)'), 'nested call');
end;

procedure TQuickJSTests.Callback_ExceptionBecomesJsError;
var
  msg: string;
begin
  msg := '';
  FCtx.RegisterFunction('delphiFail', function(const This: TJSValue;
    const Args: array of TJSValue): TJSValue
    begin
      raise EArgumentException.Create('delphi says no');
    end, 0);
  try
    EvalVoid('delphiFail();');
    Assert.Fail('no exception was raised');
  except
    on E: EQuickJSScript do
      msg := E.Message;
  end;
  Assert.IsTrue(msg.Contains('delphi says no'), 'Delphi text reaches JS, got: ' + msg);
end;

destructor TProbe.Destroy;
begin
  Inc(Released);
  inherited;
end;

procedure TQuickJSTests.Callback_FinalizerReleasesClosureAndOwner;
var
  fn: TJSValue;
begin
  TProbe.Released := 0;
  fn := FCtx.CreateFunction(
    function(const This: TJSValue;
      const Args: array of TJSValue): TJSValue
    begin
      Result := TJSValue.FromInteger(7);
    end, 0, TProbe.Create);
  Assert.AreEqual(1, FCtx.LiveFunctionCount, 'the slot is registered');
  Assert.AreEqual(0, TProbe.Released, 'owner is alive with the function');
  FCtx.FreeValue(fn);
  Assert.AreEqual(0, FCtx.LiveFunctionCount, 'the slot is free again');
  Assert.AreEqual(1, TProbe.Released, 'the finalizer released the owner');
end;

procedure TQuickJSTests.Callback_CollectedFunctionReleasesOwner;
begin
  TProbe.Released := 0;
  FCtx.RegisterFunction('held',
    function(const This: TJSValue;
      const Args: array of TJSValue): TJSValue
    begin
      Result := TJSValue.FromInteger(1);
    end, 0, TProbe.Create);
  Assert.AreEqual(1, EvalInt('held()'), 'the host function works');
  EvalVoid('held = undefined;');
  FRuntime.RunGC;
  Assert.AreEqual(0, FCtx.LiveFunctionCount, 'the collector returned the slot');
  Assert.AreEqual(1, TProbe.Released, 'the finalizer released the owner');
end;

procedure TQuickJSTests.Rtti_MethodOutlivesItsWrapper;
var
  d: TDemo;
begin
  d := TDemo.Create;
  try
    d.Name := 'Delphi';
    TQJSRtti.Expose(FCtx, d, 'demo');
    EvalVoid('globalThis.keep = demo.Greet; demo = undefined;');
    FRuntime.RunGC;
    Assert.AreEqual('hi JS from Delphi', EvalText('keep("JS")'),
      'the closure keeps the RTTI pool of the collected wrapper');
  finally
    d.Free;
  end;
  EvalVoid('keep = undefined;');
  FRuntime.RunGC;
end;

procedure TQuickJSTests.Console_RoutesToHost;
var
  logCount: Integer;
  lastText: string;
begin
  logCount := 0;
  lastText := '';
  FCtx.InstallConsole;
  FCtx.OverrideConsole(procedure(const Level, Text: string)
    begin
      Inc(logCount);
      lastText := Text;
    end);
  EvalVoid('console.log("from js", 1 + 1);');
  Assert.AreEqual(1, logCount);
  Assert.IsTrue(lastText.Contains('from js'), 'arguments are joined');
  Assert.IsTrue(lastText.Contains('2'), 'numbers are formatted');
end;

procedure TQuickJSTests.Modules_StaticImportRunsExports;
var
  v: TJSValue;
begin
  FCtx.SetModuleLoader(function(const ModuleName: string; out Source: string): Boolean
    begin
      Result := ModuleName = 'mathlib';
      if Result then
        Source := MATHLIB_SOURCE;
    end);
  v := FCtx.Eval('import { triple } from "mathlib"; globalThis.__triple = triple(14);',
    'app.js', JS_EVAL_TYPE_MODULE);
  FCtx.FreeValue(v);
  Assert.AreEqual(42, EvalInt('__triple'));
end;

procedure TQuickJSTests.Modules_DynamicImportRunsThroughJobs;
begin
  FCtx.SetModuleLoader(function(const ModuleName: string; out Source: string): Boolean
    begin
      Result := ModuleName = 'mathlib';
      if Result then
        Source := MATHLIB_SOURCE;
    end);
  EvalVoid('globalThis.__dyn = 0;' +
    ' import("mathlib").then(m => { globalThis.__dyn = m.triple(5); });');
  FCtx.Runtime.RunJobs;
  Assert.AreEqual(15, EvalInt('__dyn'));
end;

procedure TQuickJSTests.Promises_RunJobsResolves;
begin
  EvalVoid('var __probe = 0;' +
    ' Promise.resolve(41).then(v => { __probe = v + 1; });');
  Assert.AreEqual(1, FCtx.Runtime.RunJobs, 'one job was queued');
  Assert.AreEqual(42, EvalInt('__probe'));
end;

procedure TQuickJSTests.Contexts_AreIsolatedInOneRuntime;
var
  other: TJSContext;
  v: TJSValue;
begin
  other := FRuntime.NewContext;
  try
    EvalVoid('var shared = 11;');
    v := other.Eval('typeof shared');
    try
      Assert.AreEqual('undefined', v.AsString(other));
    finally
      other.FreeValue(v);
    end;
    Assert.AreEqual(2, FRuntime.ContextCount);
  finally
    other.Free;
  end;
end;

procedure TQuickJSTests.Context_StandaloneOwnsItsRuntime;
var
  ctx: TJSContext;
  v: TJSValue;
begin
  ctx := TJSContext.Create;
  try
    v := ctx.Eval('6 * 7');
    try
      Assert.AreEqual(42, v.AsInteger(ctx));
    finally
      ctx.FreeValue(v);
    end;
  finally
    ctx.Free;
  end;
end;

function TDemo.Greet(const Who: string): string;
begin
  Result := 'hi ' + Who + ' from ' + FName;
end;

function TDemo.Add(const A, B: Integer): Integer;
begin
  Result := A + B;
end;

procedure TQuickJSTests.Context_FinalizerRunsOnDestroy;
var
  ctx: TJSContext;
  ran: Boolean;
begin
  ran := False;
  ctx := FRuntime.NewContext;
  ctx.AddFinalizer(
    procedure
    begin
      ran := True;
    end);
  ctx.Free;
  Assert.IsTrue(ran, 'the finalizer ran with the context');
end;

procedure TQuickJSTests.Values_HelpersAndKinds;
var
  v: TJSValue;
begin
  Assert.AreEqual(42, TJSValue.FromInteger(42).AsInteger(FCtx));
  Assert.AreEqual(Int64(1 shl 40), TJSValue.FromInteger(1 shl 40).AsInt64(FCtx));
  Assert.AreEqual(1.5, TJSValue.FromDouble(1.5).AsDouble(FCtx), 0.0001);
  Assert.IsTrue(TJSValue.FromBoolean(True).AsBoolean(FCtx));
  Assert.IsTrue(TJSValue.Undefined.IsUndefined);
  Assert.IsTrue(TJSValue.Null.IsNull);
  Assert.AreEqual(jvNumber, TJSValue.FromDouble(2).Kind);
  v := TJSValue.FromInteger(7);
  Assert.IsTrue(v.IsNumber);
  Assert.IsFalse(v.IsString);
  Assert.IsFalse(v.IsObject);
  Assert.IsTrue(TJSValue.FromBoolean(True).IsBoolean);
  Assert.IsFalse(TJSValue.FromInteger(0).IsBoolean);
  v := FCtx.NewString('text');
  try
    Assert.IsTrue(v.IsString);
    Assert.AreEqual('text', FCtx.ToString(v));
    Assert.AreEqual(jvString, v.Kind);
  finally
    FCtx.FreeValue(v);
  end;
  v := FCtx.NewObject;
  try
    Assert.IsTrue(v.IsObject);
    Assert.AreEqual('{}', EvalText('JSON.stringify(JSON.parse("{}"))'), 'sanity');
  finally
    v.Release(FCtx); // clears the reference without the context helper
  end;
  Assert.IsTrue(v.Raw = 0, 'Release clears the value');
end;

procedure TQuickJSTests.Context_CreateFunctionAndPending;
var
  fn, r, v: TJSValue;
  raised: Boolean;
  source: AnsiString;
  exc: Exception;
begin
  fn := FCtx.CreateFunction(
    function(const This: TJSValue;
      const Args: array of TJSValue): TJSValue
    begin
      Result := TJSValue.FromInteger(Args[0].AsInteger(FCtx) * 2);
    end, 1);
  try
    r := FCtx.Call(fn, [TJSValue.FromInteger(21)], TJSValue.Undefined);
    try
      Assert.AreEqual(42, r.AsInteger(FCtx));
    finally
      FCtx.FreeValue(r);
    end;
  finally
    FCtx.FreeValue(fn);
  end;
  source := 'throw new Error("pending")';
  v := TJSValue.Wrap(JS_Eval(FCtx.Handle, PAnsiChar(source), Length(source),
    'pending.js', JS_EVAL_TYPE_GLOBAL));
  Assert.IsTrue(v.IsException, 'the engine left a pending exception');
  raised := False;
  try
    FCtx.CheckPending('pending.js');
  except
    on E: EQuickJSScript do
    begin
      raised := True;
      Assert.AreEqual('pending.js', E.ScriptName);
      Assert.IsTrue(E.Stack <> '');
    end;
  end;
  Assert.IsTrue(raised, 'CheckPending raises EQuickJSScript');
  exc := EQuickJSScript.CreateScript('message', 'file.js', 'at frame');
  try
    Assert.AreEqual('message', exc.Message);
    Assert.AreEqual('file.js', EQuickJSScript(exc).ScriptName);
    Assert.AreEqual('at frame', EQuickJSScript(exc).Stack);
  finally
    exc.Free;
  end;
  exc := EArgumentException.Create('bad argument');
  try
    v := TJSValue.Wrap(QuickJSErrorFromException(FCtx.Handle, exc));
    try
      Assert.AreNotEqual(0, JS_IsError(FCtx.Handle, v.Raw),
        'a Delphi exception becomes a JS Error');
    finally
      FCtx.FreeValue(v);
    end;
  finally
    exc.Free;
  end;
end;

procedure TQuickJSTests.Context_GlobalsObjectsAndCall;
var
  v, fn, r, global: TJSValue;
begin
  global := FCtx.GetGlobal;
  try
    Assert.IsTrue(global.IsObject, 'global object is an object');
  finally
    FCtx.FreeValue(global);
  end;
  FCtx.SetGlobalString('greeting', 'hello');
  Assert.AreEqual('hello', EvalText('greeting'));
  v := FCtx.NewArray;
  try
    FCtx.SetGlobalProperty('empty', v);
  finally
    FCtx.FreeValue(v);
  end;
  Assert.AreEqual(0, EvalInt('empty.length'));
  Assert.AreEqual('hello', EvalText('JSON.stringify(greeting).replace(/"/g, "")'));
  v := FCtx.GetGlobalProperty('greeting');
  try
    Assert.AreEqual('hello', v.AsString(FCtx));
  finally
    FCtx.FreeValue(v);
  end;
  fn := FCtx.Eval('(function (a, b) { return a * b; })');
  try
    r := FCtx.Call(fn, [TJSValue.FromInteger(6), TJSValue.FromInteger(7)],
      TJSValue.Undefined);
    try
      Assert.AreEqual(42, r.AsInteger(FCtx));
    finally
      FCtx.FreeValue(r);
    end;
  finally
    FCtx.FreeValue(fn);
  end;
  Assert.AreEqual('42', FCtx.ToString(TJSValue.FromInteger(42)));
  v := FCtx.NewString('clone me');
  try
    r := v.Clone(FCtx);
    try
      Assert.AreEqual('clone me', r.AsString(FCtx));
    finally
      r.Release(FCtx);
    end;
  finally
    v.Release(FCtx);
  end;
end;

procedure TQuickJSTests.Context_CompileAndEvalModule;
var
  v, r: TJSValue;
begin
  v := FCtx.Compile('1 + 1', 'expr.js', JS_EVAL_TYPE_GLOBAL);
  try
    r := FCtx.EvalCompiled(v);
    try
      Assert.AreEqual(2, r.AsInteger(FCtx), 'compiled script runs');
    finally
      FCtx.FreeValue(r);
    end;
  finally
    FCtx.FreeValue(v);
  end;
  v := FCtx.EvalModule('export const five = 5; globalThis.modx = five;');
  FCtx.FreeValue(v);
  Assert.AreEqual(5, EvalInt('modx'));
end;

procedure TQuickJSTests.Runtime_LimitsGCAndInterrupt;
var
  raised: Boolean;
begin
  FRuntime.SetMemoryLimit(64 * 1024 * 1024);
  FRuntime.SetMaxStackSize(1024 * 1024);
  FRuntime.RunGC;
  Assert.AreEqual(2, EvalInt('1 + 1'), 'the context still works');
  raised := False;
  FRuntime.SetInterruptHandler(
    function: Boolean
    begin
      Result := True; // abort immediately
    end);
  try
    Assert.IsTrue(Assigned(FRuntime.InterruptHandler),
      'the runtime exposes the installed hook');
    EvalVoid('while (true) { }');
  except
    on E: EQuickJSScript do
      raised := True;
  end;
  FRuntime.SetInterruptHandler(nil);
  Assert.IsFalse(Assigned(FRuntime.InterruptHandler), 'the hook is cleared');
  Assert.IsTrue(raised, 'the interrupt handler aborted the script');
  Assert.AreEqual(3, EvalInt('1 + 2'), 'the context recovers');
end;

procedure TQuickJSTests.Debugger_ReportsLinesStackAndLocals;
var
  dbg: TQJSDebugger;
  v: TJSValue;
  hits, depth, traceLen, localA, lastReported: Integer;
  broke: Boolean;
begin
  dbg := TQJSDebugger.Create(FCtx);
  try
    dbg.AddBreakpoint('dbg.js', 2);
    hits := 0;
    lastReported := 0;
    depth := -1;
    traceLen := -1;
    localA := -1;
    broke := False;
    dbg.OnLine :=
      procedure(Sender: TObject; const FileName: string; Line: Integer;
        PC: Pointer)
      var
        t, l, n, c: TJSValue;
      begin
        Inc(hits);
        lastReported := Line;
        if (FileName = 'dbg.js') and (Line = 2) then
        begin
          broke := dbg.BreakpointHit;
          depth := dbg.StackDepth;
          t := dbg.StackTrace;
          try
            n := TJSValue.Wrap(JS_GetPropertyStr(FCtx.Handle, t.Raw, 'length'));
            try
              traceLen := n.AsInteger(FCtx);
            finally
              FCtx.FreeValue(n);
            end;
          finally
            FCtx.FreeValue(t);
          end;
          l := dbg.Locals(0);
          try
            n := TJSValue.Wrap(JS_GetPropertyStr(FCtx.Handle, l.Raw, 'a'));
            try
              localA := n.AsInteger(FCtx);
            finally
              FCtx.FreeValue(n);
            end;
          finally
            FCtx.FreeValue(l);
          end;
          c := dbg.Closures(0); // no closures in this frame, but must not fail
          FCtx.FreeValue(c);
        end;
      end;
    dbg.Enable;
    v := FCtx.Eval('function f(a) {' + sLineBreak + '  var b = a + 3;' + sLineBreak +
      '  return b;' + sLineBreak + '}' + sLineBreak + 'f(1);', 'dbg.js');
    FCtx.FreeValue(v);
    Assert.IsTrue(hits >= 2, 'several line events');
    Assert.AreEqual('dbg.js', dbg.LastFile);
    Assert.AreEqual(1, localA, 'local parameter a');
    Assert.IsTrue(depth >= 2, 'stack depth includes global frame');
    Assert.IsTrue(traceLen >= 2, 'stack trace has frames');
    Assert.IsTrue(broke, 'the breakpoint matched the stop line');
    Assert.IsTrue(dbg.HitCount >= 2);
    Assert.AreEqual(lastReported, dbg.LastLine, 'LastLine follows the last delivered event');
    Assert.IsTrue(dbg.LastPC <> nil, 'the program counter is reported');
    dbg.ClearBreakpoints;
    Assert.IsFalse(dbg.BreakpointHit, 'no breakpoints left after ClearBreakpoints');
    dbg.Disable;
    dbg.Disable;
    Assert.IsFalse(dbg.Enabled);
  finally
    dbg.Free;
  end;
end;

procedure TQuickJSTests.Debugger_DetachesWhenContextDiesFirst;
var
  rt: TJSRuntime;
  ctx: TJSContext;
  dbg: TQJSDebugger;
  raised: Boolean;
begin
  rt := TJSRuntime.Create;
  ctx := rt.NewContext;
  dbg := TQJSDebugger.Create(ctx);
  ctx.Free;
  Assert.IsTrue(dbg.Context = nil, 'the debugger detached itself');
  raised := False;
  try
    dbg.Enable;
  except
    on E: EQuickJS do
      raised := True;
  end;
  Assert.IsTrue(raised, 'Enable on a detached debugger raises');
  dbg.Free;
  rt.Free;
end;

procedure TQuickJSTests.Debugger_RejectsSecondInstance;
var
  first: TQJSDebugger;
  action: TProc;
begin
  first := TQJSDebugger.Create(FCtx);
  try
    action :=
      procedure
      begin
        TQJSDebugger.Create(FCtx).Free;
      end;
    Assert.WillRaise(action, EQuickJS);
  finally
    first.Free;
  end;
end;

procedure TQuickJSTests.Debugger_PausesOnBreakpointUntilResumed;
var
  dbg: TQJSDebugger;
  worker: TResumeThread;
  sawPause: Boolean;
  v: TJSValue;
begin
  dbg := TQJSDebugger.Create(FCtx);
  try
    dbg.PauseTimeout := 5000;
    dbg.PauseOnBreakpoint := True;
    dbg.AddBreakpoint('pause.js', 2);
    dbg.Enable;
    worker := TResumeThread.Create(dbg);
    worker.Start;
    try
      v := FCtx.Eval('var a = 1;' + sLineBreak + 'var b = a + 2;' + sLineBreak +
        'b * 2;', 'pause.js');
      try
        Assert.AreEqual(6, v.AsInteger(FCtx));
      finally
        FCtx.FreeValue(v);
      end;
    finally
      worker.WaitFor;
      sawPause := worker.SawPause;
      worker.Free;
    end;
    Assert.IsTrue(sawPause, 'the script was suspended on the breakpoint');
    Assert.IsTrue(dbg.HitCount >= 1, 'the breakpoint hit was counted');
    Assert.IsFalse(dbg.Paused, 'the script was resumed');
    Assert.IsFalse(dbg.PausedByTimeout, 'Resume ended the pause, not a timeout');
  finally
    dbg.Free;
  end;
end;

procedure TQuickJSTests.Debugger_AbortStopsRunningScript;
var
  dbg: TQJSDebugger;
  worker: TThread;
  entered, requested: TEvent;
  message: string;
begin
  entered := TEvent.Create(nil, True, False, '');
  requested := TEvent.Create(nil, True, False, '');
  dbg := TQJSDebugger.Create(FCtx);
  try
    dbg.Enable;
    FCtx.RegisterFunction('started', function(const This: TJSValue;
      const Args: array of TJSValue): TJSValue
      begin
        entered.SetEvent;
        if requested.WaitFor(5000) <> wrSignaled then
          raise Exception.Create('Abort request timed out');
        Result := TJSValue.Undefined;
      end);
    worker := TThread.CreateAnonymousThread(procedure
      begin
        if entered.WaitFor(5000) = wrSignaled then
          dbg.Abort;
        requested.SetEvent;
      end);
    worker.FreeOnTerminate := False;
    worker.Start;
    try
      try
        EvalVoid('started(); for(let i=0; i<100000; ++i) {}');
      except
        on E: EQuickJSScript do message := E.Message;
      end;
    finally
      worker.WaitFor;
      worker.Free;
    end;
    Assert.IsTrue(message.Contains('interrupted'), 'one-shot abort: ' + message);
    Assert.AreEqual(3, EvalInt('1 + 2'), 'the next run succeeds');
  finally
    dbg.Free;
    requested.Free;
    entered.Free;
  end;
end;

procedure TQuickJSTests.Debugger_KeepsHostInterruptHandler;
var
  dbg: TQJSDebugger;
  host: TJSInterruptEvent;
  seen: Integer;
begin
  seen := 0;
  host :=
    function: Boolean
    begin
      Inc(seen);
      Result := False;
    end;
  FRuntime.SetInterruptHandler(host);
  dbg := TQJSDebugger.Create(FCtx);
  try
    dbg.Enable;
    dbg.Enable;
    EvalText('var i = 0; while (i < 100000) { i++; } "done"');
    Assert.IsTrue(seen > 0, 'the host handler is polled while the debugger is on');
    dbg.Disable;
    seen := 0;
    EvalText('var j = 0; while (j < 100000) { j++; } "done"');
    Assert.IsTrue(seen > 0,
      'Disable restores the handler it replaced, even after a repeated Enable');
  finally
    dbg.Free;
    FRuntime.SetInterruptHandler(nil);
  end;
end;

procedure TQuickJSTests.Debugger_LateAbortIsIgnored;
var
  dbg: TQJSDebugger;
  raised: Boolean;
begin
  dbg := TQJSDebugger.Create(FCtx);
  try
    dbg.Enable;
    dbg.Abort; // nothing is running, so this request must expire
    raised := False;
    try
      EvalText('var i = 0; while (i < 50000) { i++; } "done"');
    except
      on E: EQuickJSScript do
        raised := True;
    end;
    Assert.IsFalse(raised, 'an abort requested from idle does not hit the next script');
  finally
    dbg.Free;
  end;
end;

procedure TQuickJSTests.Context_ReportsRunningState;
var
  fn, job: TJSValue;
  sawRunning, sawJobs: Boolean;
  runId: Integer;
begin
  Assert.IsFalse(FCtx.GetRunning, 'an idle context is not running');
  Assert.IsFalse(FCtx.Running, 'Running mirrors the evaluation counter');
  runId := FCtx.RunId;
  Assert.AreEqual(2, EvalInt('1 + 1'));
  Assert.AreNotEqual(runId, FCtx.RunId, 'RunId advances when a new run starts');
  sawRunning := False;
  sawJobs := False;
  fn := FCtx.CreateFunction(
    function(const This: TJSValue;
      const Args: array of TJSValue): TJSValue
    begin
      sawRunning := FCtx.Running;
      Result := TJSValue.Undefined;
    end, 0);
  job := FCtx.CreateFunction(
    function(const This: TJSValue;
      const Args: array of TJSValue): TJSValue
    begin
      sawJobs := FCtx.Running and FRuntime.RunningJobs;
      Result := TJSValue.Undefined;
    end, 0);
  try
    FCtx.SetGlobalProperty('probe', fn);
    FCtx.SetGlobalProperty('probeJob', job);
    EvalVoid('probe()');
    Assert.IsTrue(sawRunning, 'a host call from a running script sees Running');
    EvalVoid('Promise.resolve().then(function () { probeJob(); });');
    FRuntime.RunJobs;
    Assert.IsTrue(sawJobs, 'a promise job reports the context and the runtime as running');
    Assert.IsFalse(FCtx.Running, 'the flags drop when the job queue is drained');
  finally
    FCtx.FreeValue(job);
    FCtx.FreeValue(fn);
  end;
end;

procedure TQuickJSTests.Rtti_ExposesPropertiesAndMethods;
var
  d: TDemo;
begin
  d := TDemo.Create;
  try
    d.Name := 'Delphi';
    TQJSRtti.Expose(FCtx, d, 'demo');
    Assert.AreEqual('Delphi', EvalText('demo.Name'));
    EvalVoid('demo.Name = "JS";');
    Assert.AreEqual('JS', d.Name, 'setter writes back');
    Assert.AreEqual('hi JS from JS', EvalText('demo.Greet("JS")'));
    Assert.AreEqual(5, EvalInt('demo.Add(2, 3)'));
    EvalVoid('demo.Count = 7;');
    Assert.AreEqual(7, d.Count);
    EvalVoid('demo.Score = 2.5;');
    Assert.AreEqual(2.5, d.Score, 0.001);
  finally
    d.Free;
  end;
end;

procedure TQuickJSTests.Rtti_ExposesNestedObjects;
var
  d, child: TDemo;
begin
  d := TDemo.Create;
  child := TDemo.Create;
  try
    child.Name := 'kid';
    d.Child := child;
    TQJSRtti.Expose(FCtx, d, 'demo');
    Assert.AreEqual('kid', EvalText('demo.Child.Name'));
    EvalVoid('demo.Child.Count = 9;');
    Assert.AreEqual(9, child.Count);
  finally
    child.Free;
    d.Free;
  end;
end;

procedure TQuickJSTests.Rtti_NestedWrappersAreCached;
var
  d, child, other: TDemo;
begin
  d := TDemo.Create;
  child := TDemo.Create;
  other := TDemo.Create;
  try
    child.Name := 'kid';
    d.Child := child;
    other.Child := child;
    TQJSRtti.Expose(FCtx, d, 'demo');
    Assert.AreEqual('same',
      EvalText('demo.Child === demo.Child ? "same" : "new"'),
      'repeated access returns one JS object');
    TQJSRtti.Expose(FCtx, other, 'other');
    Assert.AreEqual('same',
      EvalText('demo.Child === other.Child ? "same" : "new"'),
      'the cache is shared by every exposure of the instance');
    TQJSRtti.Expose(FCtx, d, 'alias');
    Assert.AreEqual('same', EvalText('demo === alias ? "same" : "new"'),
      'exposing the root twice reuses its wrapper');
    child.Name := 'grown';
    Assert.AreEqual('grown', EvalText('demo.Child.Name'),
      'the cached wrapper reads live data');
  finally
    child.Free;
    other.Free;
    d.Free;
  end;
end;

procedure TQuickJSTests.Rtti_ReleaseDropsCachedWrapper;
var
  d, child: TDemo;
begin
  d := TDemo.Create;
  child := TDemo.Create;
  try
    child.Name := 'kid';
    d.Child := child;
    TQJSRtti.Expose(FCtx, d, 'demo');
    EvalText('globalThis.first = demo.Child; "ok"');
    TQJSRtti.Release(FCtx, child);
    Assert.AreEqual('new', EvalText('first === demo.Child ? "same" : "new"'),
      'Release invalidates the cached nested wrapper');
    TQJSRtti.ReleaseAll(FCtx);
    TQJSRtti.Expose(FCtx, d, 'again');
    Assert.AreEqual('new', EvalText('demo === again ? "same" : "new"'),
      'ReleaseAll drops the root wrapper too');
  finally
    child.Free;
    d.Free;
  end;
end;

procedure TQuickJSTests.Rtti_CollectedWrapperDropsItsCacheEntry;
var
  d: TDemo;
begin
  d := TDemo.Create;
  try
    TQJSRtti.Expose(FCtx, d, 'demo');
    EvalText('demo.__mark = 1; globalThis.hold = demo; undefined');
    EvalText('delete globalThis.demo; globalThis.hold = undefined; undefined');
    FRuntime.RunGC;
    TQJSRtti.Expose(FCtx, d, 'fresh');
    Assert.AreEqual('new', EvalText('fresh.__mark === undefined ? "new" : "stale"'),
      'a wrapper collected by the engine leaves no cache entry behind');
  finally
    d.Free;
  end;
end;

procedure TQuickJSTests.Rtti_HidesObjectMembersAndRejectsNil;
var
  d: TDemo;
  action: TProc;
begin
  d := TDemo.Create;
  try
    TQJSRtti.Expose(FCtx, d, 'demo');
    Assert.AreEqual('undefined', EvalText('typeof demo.Free'));
    Assert.AreEqual('undefined', EvalText('typeof demo.ClassName'));
  finally
    d.Free;
  end;
  action :=
    procedure
    begin
      TQJSRtti.Build(FCtx, nil);
    end;
  Assert.WillRaise(action, EQuickJS);
end;

procedure TQuickJSTests.Storage_WriteObjectRoundTrips;
var
  v, restored: TJSValue;
  buf: PByte;
  size: NativeUInt;
  payload: TBytes;
begin
  v := FCtx.Eval('({ a: 1, b: "two", c: [3, 4], nested: { ok: true } })');
  try
    buf := JS_WriteObject(FCtx.Handle, @size, v.Raw, 0);
  finally
    FCtx.FreeValue(v);
  end;
  Assert.IsTrue((buf <> nil) and (size > 0), 'the graph was serialised');
  try
    SetLength(payload, size);
    Move(buf^, payload[0], size);
  finally
    js_free(FCtx.Handle, buf);
  end;
  restored := TJSValue.Wrap(JS_ReadObject(FCtx.Handle, @payload[0],
    Length(payload), 0));
  Assert.IsFalse(restored.IsException, 'the graph was read back');
  try
    FCtx.SetGlobalProperty('restored', restored);
  finally
    FCtx.FreeValue(restored);
  end;
  Assert.AreEqual(1, EvalInt('restored.a'));
  Assert.AreEqual('two', EvalText('restored.b'));
  Assert.AreEqual(4, EvalInt('restored.c[1]'));
  Assert.AreEqual('true', EvalText('String(restored.nested.ok)'));
end;

initialization
  TDUnitX.RegisterTestFixture(TQuickJSTests);

end.
