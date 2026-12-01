unit QuickJS.InterfaceTests;

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TQuickJSInterfaceTests = class
  public
    [TearDown] procedure CheckRuntimeOwnership;
    [Test] procedure BinaryCopiesOnlyTheVisibleBytes;
    [Test] procedure BinaryTracksResizeAndRejectsDetachedViews;
    [Test] procedure BigIntsPreserveAll64BitsAndRejectOverflow;
    [Test] procedure JsonModulesRespectAttributesAndCacheIdentity;
    [Test] procedure ModuleLoadErrorsLeaveLoaderUsable;
    [Test] procedure ReplacingSiblingLoaderReleasesItsCallback;
    [Test] procedure RejectionsReportOriginalReasonAndLateHandling;
    [Test] procedure RejectionQueuesAreBoundedAndContextLocal;
    [Test] procedure StrictJsonUsesIntrinsicsAndPreservesErrors;
    [Test] procedure PromiseInterfacesPreserveIdentityAndJobBudget;
    [Test] procedure JobBudgetAlternatesDeliveriesAndNativeReactions;
    [Test] procedure DeliveryFailureReleasesResourcesAndQueueRecovers;
    [Test] procedure EveryFactoryProductHasStableIUnknown;
    [Test] procedure ValuesRetainContextAndRuntime;
    [Test] procedure NativeJsxUsesGlobalFactoryAndLocalComponent;
    [Test] procedure NativeValuesSurviveCallbackRoundTrip;
    [Test] procedure ArgumentsCanBeReturnedAndRetained;
    [Test] procedure ContextsShareValuesOnlyOnTheSameHeap;
    [Test] procedure SiblingCallPreservesHostExceptionWhenOwnerIsReleased;
    [Test] procedure SerializationSurvivesTheOriginalRuntime;
    [Test] procedure ForeignFinalReleaseRunsCleanupOnce;
    [Test] procedure SharedValueSurvivesItsExecuteScope;
    [Test] procedure DebuggerCanReleaseLastClientInLineCallback;
    [Test] procedure ErrorInfoSurvivesExceptionHandler;
    [Test] procedure SharedSessionCanBeReleasedInsideExecute;
    [Test] procedure ContextCanBeReleasedInsideItsPromiseJob;
    [Test] procedure DebuggerInspectsRunningFrameThroughInterfaces;
    [Test] procedure ForeignDebuggerControlsWakePausedScript;
    [Test] procedure ManagedValuesAndRuntimeOperations;
    [Test] procedure EmbeddedNullKeysAreDistinctForGlobalsAndMethods;
    [Test] procedure UnsupportedEvalModesLeaveContextUsable;
    [Test] procedure RttiEvictionCreatesFreshIdentityAndOldMethodStillWorks;
    [Test] procedure RttiInterfaceUpgradeKeepsDetachedMethodOwnerAlive;
    [Test] procedure PortConsoleAndModuleHooksUsePublicInterfaces;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.SyncObjs, Winapi.Windows, QuickJS;

type
  THostModel = class
  public
    function Answer: Integer;
  end;

  IAnswer = interface(IUnknown)
    ['{617950B2-9E1D-41F2-867B-27F2D0486D17}']
    function Answer: Integer;
  end;

  TAnswer = class(TInterfacedObject, IAnswer)
  private
    FReleased: PInteger;
  public
    constructor Create(var Released: Integer);
    destructor Destroy; override;
    function Answer: Integer;
  end;

constructor TAnswer.Create(var Released: Integer);
begin
  inherited Create;
  FReleased := @Released;
end;

destructor TAnswer.Destroy;
begin
  Inc(FReleased^);
  inherited;
end;

function TAnswer.Answer: Integer;
begin
  Result := 42;
end;

function THostModel.Answer: Integer;
begin
  Result := 42;
end;

procedure CheckIdentity(const Item: IUnknown; const IID: TGUID);
var
  view, original, roundTrip, missing: IUnknown;
const
  Unsupported: TGUID = '{AA6353E3-A845-41E1-A057-BAB7290B9D5B}';
begin
  Assert.AreEqual(Integer(S_OK), Integer(Item.QueryInterface(IID, view)));
  Assert.AreEqual(Integer(S_OK), Integer(Item.QueryInterface(IUnknown, original)));
  Assert.AreEqual(Integer(S_OK), Integer(view.QueryInterface(IUnknown, roundTrip)));
  Assert.IsTrue(Pointer(original) = Pointer(roundTrip));
  Assert.AreEqual(Integer(E_NOINTERFACE), Integer(view.QueryInterface(Unsupported, missing)));
  Assert.IsTrue(missing = nil);
end;

procedure TQuickJSInterfaceTests.CheckRuntimeOwnership;
begin
  // The port refuses shutdown while a test still retains any native runtime.
  QuickJSFactory.Platform.Finalize;
end;

procedure TQuickJSInterfaceTests.BinaryCopiesOnlyTheVisibleBytes;
var
  ctx, sibling, foreign: IJSContext;
  binary: IJSBinary;
  input, output: TBytes;
  view: IJSValue;
begin
  ctx := QuickJSFactory.NewContext;
  sibling := ctx.Runtime.NewContext;
  foreign := QuickJSFactory.NewContext;
  binary := ctx as IJSBinary;
  CheckIdentity(ctx, IJSBinary);
  input := TBytes.Create(11, 22, 33, 44);
  ctx.SetGlobalProperty('data', binary.NewUint8Array(input));
  input[1] := 99;
  Assert.AreEqual('11,22,33,44', ctx.Eval('data.join(",")').AsString);
  view := ctx.Eval('data.subarray(1,3)');
  output := (sibling as IJSBinary).CopyBytes(view);
  ctx.Eval('data.fill(0)');
  Assert.AreEqual<NativeInt>(2, Length(output));
  Assert.AreEqual(22, Integer(output[0]));
  Assert.AreEqual(33, Integer(output[1]));
  output[0] := 88;
  Assert.AreEqual(0, ctx.Eval('data[1]').AsInteger);
  Assert.AreEqual<NativeInt>(4, Length(binary.CopyBytes(ctx.Eval('data.buffer'))));
  Assert.AreEqual<NativeInt>(0, Length(binary.CopyBytes(binary.NewUint8Array(nil))));
  Assert.AreEqual<NativeInt>(0, Length(binary.CopyBytes(ctx.Eval('data.subarray(4)'))));
  Assert.WillRaise(procedure begin (foreign as IJSBinary).CopyBytes(view); end, EQuickJS);
  Assert.WillRaise(procedure begin binary.CopyBytes(ctx.Eval('new Uint8ClampedArray(2)')); end, EQuickJSScript);
  Assert.WillRaise(procedure begin binary.CopyBytes(ctx.Eval('new DataView(data.buffer)')); end, EQuickJSScript);
end;

procedure TQuickJSInterfaceTests.BinaryTracksResizeAndRejectsDetachedViews;
var
  ctx: IJSContext;
  binary: IJSBinary;
  fixedView, tracking, buf: IJSValue;
begin
  ctx := QuickJSFactory.NewContext;
  binary := ctx as IJSBinary;
  buf := ctx.Eval('globalThis.b = new ArrayBuffer(6,{maxByteLength:16})');
  fixedView := ctx.Eval('new Uint8Array(b,2,3)');
  tracking := ctx.Eval('new Uint8Array(b,2)');
  ctx.Eval('b.resize(3)');
  Assert.AreEqual<NativeInt>(1, Length(binary.CopyBytes(tracking)));
  Assert.WillRaise(procedure begin binary.CopyBytes(fixedView); end, EQuickJSScript);
  ctx.Eval('b.resize(9)');
  Assert.AreEqual<NativeInt>(3, Length(binary.CopyBytes(fixedView)));
  Assert.AreEqual<NativeInt>(7, Length(binary.CopyBytes(tracking)));
  ctx.Eval('globalThis.transferred = b.transfer(0)');
  Assert.WillRaise(procedure begin binary.CopyBytes(buf); end, EQuickJSScript);
  Assert.WillRaise(procedure begin binary.CopyBytes(tracking); end, EQuickJSScript);
  Assert.AreEqual<NativeInt>(0, Length(binary.CopyBytes(ctx.GetGlobalProperty('transferred'))));
end;

procedure TQuickJSInterfaceTests.BigIntsPreserveAll64BitsAndRejectOverflow;
var
  ctx: IJSContext;
  factory: IJSBigIntFactory;
  view: IJSBigInt;
  value: IJSValue;
  signed: Int64;
  unsigned: UInt64;
begin
  ctx := QuickJSFactory.NewContext;
  factory := ctx as IJSBigIntFactory;
  CheckIdentity(ctx, IJSBigIntFactory);
  value := factory.NewBigUInt64(High(UInt64));
  CheckIdentity(value, IJSBigInt);
  Assert.AreEqual('18446744073709551615', value.AsString);
  Assert.AreEqual('-9223372036854775808', factory.NewBigInt64(Low(Int64)).AsString);
  Assert.AreEqual('9007199254740993', factory.NewBigInt64(9007199254740993).AsString);
  Assert.IsFalse(Supports(ctx.NewInteger(42), IJSBigInt));
  Assert.IsFalse(Supports(ctx.Eval('Object(1n)'), IJSBigInt));
  view := ctx.Eval('0n') as IJSBigInt;
  Assert.IsTrue(view.TryGetUInt64(unsigned));
  Assert.IsTrue(unsigned = 0);
  view := ctx.Eval('9223372036854775807n') as IJSBigInt;
  Assert.IsTrue(view.TryGetInt64(signed));
  Assert.AreEqual(High(Int64), signed);
  view := ctx.Eval('-9223372036854775808n') as IJSBigInt;
  Assert.IsTrue(view.TryGetInt64(signed));
  Assert.AreEqual(Low(Int64), signed);
  Assert.IsFalse(view.TryGetUInt64(unsigned));
  Assert.IsTrue(unsigned = 0);
  view := ctx.Eval('18446744073709551615n') as IJSBigInt;
  Assert.IsTrue(view.TryGetUInt64(unsigned));
  Assert.IsTrue(unsigned = High(UInt64));
  view := ctx.Eval('9223372036854775808n') as IJSBigInt;
  Assert.IsFalse(view.TryGetInt64(signed));
  Assert.AreEqual(Int64(0), signed);
  Assert.IsFalse((ctx.Eval('-9223372036854775809n') as IJSBigInt).TryGetInt64(signed));
  Assert.IsFalse((ctx.Eval('18446744073709551616n') as IJSBigInt).TryGetUInt64(unsigned));
  Assert.IsFalse((ctx.Eval('(1n << 400n) + 42n') as IJSBigInt).TryGetInt64(signed));
  Assert.IsFalse((ctx.Eval('-1n') as IJSBigInt).TryGetUInt64(unsigned));
end;

procedure TQuickJSInterfaceTests.JsonModulesRespectAttributesAndCacheIdentity;
var
  ctx: IJSContext;
  jsCalls, jsonCalls: Integer;
  done, resultValue: IJSValue;
begin
  ctx := QuickJSFactory.NewContext;
  CheckIdentity(ctx, IJSModules);
  jsCalls := 0;
  jsonCalls := 0;
  (ctx as IJSModules).SetResourceLoader(
    function(const Name: string; Kind: TJSModuleKind; out Source: string): Boolean
    begin
      if Name <> 'data' then Exit(False);
      if Kind = mkJson then
      begin
        Inc(jsonCalls);
        Source := '{"__proto__":3,"text":"\u0000","answer":42}';
      end
      else
      begin
        Inc(jsCalls);
        Source := 'export default 7';
      end;
      Result := True;
    end);
  ctx.Eval('globalThis.JSON = null');
  ctx.EvalModule('import x from "data" with {type:"json"}; import n from "data";' +
    'globalThis.x=x; globalThis.n=n', 'static.mjs');
  done := ctx.Eval('import("data",{with:{type:"json"}}).then(m => ' +
    'm.default === x && Object.keys(m).join() === "default" && x.__proto__ === 3 && ' +
    'x.text.charCodeAt(0) === 0 && n === 7 && x.answer === 42)');
  ctx.Runtime.RunJobs;
  Assert.AreEqual(Ord(psFulfilled), Ord((done as IJSPromise).State));
  Assert.IsTrue((done as IJSPromise).TryGetSettlement(resultValue));
  Assert.IsTrue(resultValue.AsBoolean);
  Assert.AreEqual(1, jsCalls);
  Assert.AreEqual(1, jsonCalls);
end;

procedure TQuickJSInterfaceTests.ModuleLoadErrorsLeaveLoaderUsable;
var
  ctx, owner: IJSContext;
  jsCalls: Integer;
  procedure InstallResourceLoader(const LoaderOwner: IJSContext);
  begin
    (LoaderOwner as IJSModules).SetResourceLoader(
      function(const Name: string; Kind: TJSModuleKind; out Source: string): Boolean
      begin
        Inc(jsCalls);
        Result := Kind = mkJson;
        if Name = 'syntax' then Source := '1 + 1'
        else if Name = 'empty' then Source := ''
        else if Name = 'nul' then Source := 'null' + #0 + 'true'
        else Source := 'null';
      end);
  end;
  procedure CheckImportError(const Expr, Expected: string);
  var
    promise, reason: IJSValue;
  begin
    promise := ctx.Eval(Expr);
    ctx.Runtime.RunJobs;
    Assert.AreEqual(Ord(psRejected), Ord((promise as IJSPromise).State), Expr);
    Assert.IsTrue((promise as IJSPromise).TryGetSettlement(reason));
    Assert.Contains(reason.AsString, Expected, Expr);
  end;
begin
  ctx := QuickJSFactory.NewContext;
  owner := ctx.Runtime.NewContext;
  jsCalls := 0;
  owner.SetModuleLoader(function(const Name: string; out Source: string): Boolean
    begin Inc(jsCalls); Source := 'export default 1'; Result := True; end);
  CheckImportError('import("data",{with:{type:"json"}})', 'module not found');
  Assert.AreEqual(0, jsCalls);
  InstallResourceLoader(owner);
  CheckImportError('import("bad",{with:{mode:"json"}})', 'unsupported import attribute');
  CheckImportError('import("bad",{with:{type:"json5"}})', 'unsupported module type');
  Assert.AreEqual(0, jsCalls);
  CheckImportError('import("syntax",{with:{type:"json"}})', 'SyntaxError');
  CheckImportError('import("empty",{with:{type:"json"}})', 'SyntaxError');
  CheckImportError('import("nul",{with:{type:"json"}})', 'SyntaxError');
  ctx.EvalModule('import value from "ok" with {type:"json"}; globalThis.ok=value===null');
  Assert.IsTrue(ctx.GetGlobalProperty('ok').AsBoolean);
  owner := nil;
  Assert.AreEqual(1, ctx.Runtime.ContextCount);
  CheckImportError('import("after-close")', 'could not load module');
end;

procedure TQuickJSInterfaceTests.ReplacingSiblingLoaderReleasesItsCallback;
var
  first, second: IJSContext;
  released: Integer;
  procedure Install(const Target: IJSContext);
  var
    lifetime: IAnswer;
  begin
    lifetime := TAnswer.Create(released);
    Target.SetModuleLoader(function(const Name: string; out Source: string): Boolean
      begin
        Source := 'export default ' + IntToStr(lifetime.Answer);
        Result := True;
      end);
  end;
begin
  released := 0;
  first := QuickJSFactory.NewContext;
  second := first.Runtime.NewContext;
  Install(first);
  Assert.AreEqual(0, released);
  Install(second);
  Assert.AreEqual(1, released);
  first := nil;
  second.EvalModule('import x from "answer"; globalThis.answer=x');
  Assert.AreEqual(42, second.GetGlobalProperty('answer').AsInteger);
  (second as IJSModules).SetResourceLoader(nil);
  Assert.AreEqual(2, released);
end;

procedure TQuickJSInterfaceTests.RejectionsReportOriginalReasonAndLateHandling;
var
  ctx: IJSContext;
  events: IJSRejectionEvents;
  promise, reason: IJSValue;
  handled: Boolean;
begin
  ctx := QuickJSFactory.NewContext;
  events := ctx as IJSRejectionEvents;
  CheckIdentity(ctx, IJSRejectionEvents);
  ctx.Eval('Promise.reject(0)');
  events.TrackRejections(4);
  Assert.IsFalse(events.TryReadRejection(promise, reason, handled));
  ctx.Eval('globalThis.r={id:42}; globalThis.p=Promise.reject(r); p.catch(()=>{})');
  Assert.IsTrue(events.TryReadRejection(promise, reason, handled));
  Assert.IsFalse(handled);
  ctx.SetGlobalProperty('first', promise);
  ctx.SetGlobalProperty('why', reason);
  Assert.IsTrue(ctx.Eval('first===p && why===r').AsBoolean);
  Assert.IsTrue(events.TryReadRejection(promise, reason, handled));
  Assert.IsTrue(handled);
  ctx.SetGlobalProperty('late', promise);
  ctx.SetGlobalProperty('why', reason);
  Assert.IsTrue(ctx.Eval('late===first && why===r').AsBoolean);
  Assert.IsFalse(events.TryReadRejection(promise, reason, handled));
  Assert.IsTrue((promise = nil) and (reason = nil));
  ctx.Eval('Promise.resolve().then(()=>{throw undefined})');
  Assert.IsFalse(events.TryReadRejection(promise, reason, handled));
  ctx.Runtime.RunJobs;
  Assert.IsTrue(events.TryReadRejection(promise, reason, handled));
  Assert.IsFalse(handled);
  Assert.IsTrue(reason.IsUndefined);
end;

procedure TQuickJSInterfaceTests.RejectionQueuesAreBoundedAndContextLocal;
var
  ctx, sibling: IJSContext;
  events: IJSRejectionEvents;
  promise, reason: IJSValue;
  handled: Boolean;
begin
  ctx := QuickJSFactory.NewContext;
  sibling := ctx.Runtime.NewContext;
  events := ctx as IJSRejectionEvents;
  events.TrackRejections(2);
  (sibling as IJSRejectionEvents).TrackRejections(1);
  sibling.Eval('Promise.reject(99)');
  ctx.Eval('Promise.reject(1); Promise.reject(2); Promise.reject(3)');
  Assert.IsTrue(events.DroppedRejections = 1);
  Assert.IsTrue(events.TryReadRejection(promise, reason, handled));
  Assert.AreEqual(1, reason.AsInteger);
  ctx.Eval('Promise.reject(4)');
  sibling := nil;
  Assert.IsTrue(events.TryReadRejection(promise, reason, handled));
  Assert.AreEqual(2, reason.AsInteger);
  Assert.IsTrue(events.TryReadRejection(promise, reason, handled));
  Assert.AreEqual(4, reason.AsInteger);
  ctx.Eval('Promise.reject(5)');
  Assert.WillRaise(procedure begin events.TrackRejections(-1); end, EArgumentOutOfRangeException);
  Assert.IsTrue(events.TryReadRejection(promise, reason, handled));
  Assert.AreEqual(5, reason.AsInteger);
  events.TrackRejections(0);
  ctx.Eval('Promise.reject(6)');
  Assert.IsFalse(events.TryReadRejection(promise, reason, handled));
  Assert.IsTrue(events.DroppedRejections = 0);
end;

procedure TQuickJSInterfaceTests.StrictJsonUsesIntrinsicsAndPreservesErrors;
var
  ctx: IJSContext;
  json: IJSJson;
  v: IJSValue;
  txt: string;
begin
  ctx := QuickJSFactory.NewContext;
  json := ctx as IJSJson;
  ctx.Eval('globalThis.JSON = null');
  v := json.Parse('"\u0000\u03a9"');
  Assert.AreEqual(#0 + Char($03A9), v.AsString);
  Assert.IsTrue(json.TryStringify(json.Parse('null'), txt));
  Assert.AreEqual('null', txt);
  Assert.IsFalse(json.TryStringify(ctx.Undefined, txt));
  Assert.AreEqual('', txt);
  Assert.WillRaise(procedure begin json.Parse('{"a":}', 'bad.json'); end, EQuickJSScript);
  Assert.WillRaise(procedure begin json.Parse('null' + #0 + 'true'); end, EQuickJSScript);
  Assert.WillRaise(procedure begin json.TryStringify(ctx.Eval('({toJSON(){throw Error("bad")}})'), txt); end, EQuickJSScript);
  Assert.IsTrue(json.TryStringify(json.Parse('"' + Char($03A9) + '"'), txt));
  Assert.AreEqual('"' + Char($03A9) + '"', txt);
end;

procedure TQuickJSInterfaceTests.JobBudgetAlternatesDeliveriesAndNativeReactions;
var
  ctx: IJSContext;
  a, b: IJSDeferred;
  p, q: IJSValue;
  jobs: IJSRuntimeJobs;
begin
  ctx := QuickJSFactory.NewContext;
  a := (ctx as IJSPromiseContext).NewDeferred(p);
  b := (ctx as IJSPromiseContext).NewDeferred(q);
  ctx.SetGlobalProperty('p', p);
  ctx.SetGlobalProperty('q', q);
  ctx.Eval('globalThis.log=[]; p.then(v=>log.push(v)); q.then(v=>log.push(v))');
  Assert.IsTrue(a.Resolve('a'));
  Assert.IsTrue(b.Resolve('b'));
  jobs := ctx.Runtime as IJSRuntimeJobs;
  Assert.AreEqual(1, jobs.RunJobs(1));
  Assert.IsTrue(a.State = dsDelivered);
  Assert.IsTrue(b.State = dsQueued);
  Assert.AreEqual(1, jobs.RunJobs(1));
  Assert.AreEqual('a', ctx.Eval('log.join("")').AsString);
  Assert.IsTrue(b.State = dsQueued);
  Assert.AreEqual(2, ctx.Runtime.RunJobs);
  Assert.AreEqual('ab', ctx.Eval('log.join("")').AsString);
end;

procedure TQuickJSInterfaceTests.DeliveryFailureReleasesResourcesAndQueueRecovers;
var
  ctx: IJSContext;
  failed, next: IJSDeferred;
  p, q, value: IJSValue;
begin
  ctx := QuickJSFactory.NewContext;
  failed := (ctx as IJSPromiseContext).NewDeferred(p);
  next := (ctx as IJSPromiseContext).NewDeferred(q);
  Assert.IsTrue(failed.Resolve(StringOfChar('x', 1024 * 1024)));
  Assert.IsTrue(next.Resolve(42));
  ctx.Runtime.SetMemoryLimit(1);
  try
    Assert.WillRaise(procedure begin ctx.Runtime.RunJobs; end, EQuickJSScript);
  finally
    ctx.Runtime.SetMemoryLimit(0);
  end;
  Assert.IsTrue(failed.State = dsFailed);
  Assert.IsTrue((p as IJSPromise).State = psPending);
  Assert.AreEqual(1, ctx.Runtime.RunJobs);
  Assert.IsTrue((q as IJSPromise).TryGetSettlement(value));
  Assert.AreEqual(42, value.AsInteger);
end;

procedure TQuickJSInterfaceTests.PromiseInterfacesPreserveIdentityAndJobBudget;
var
  ctx, foreign: IJSContext;
  v, reason, pending: IJSValue;
  ticket: IJSDeferred;
  promise: IJSPromise;
  jobs: IJSRuntimeJobs;
begin
  ctx := QuickJSFactory.NewContext;
  foreign := QuickJSFactory.NewContext;
  jobs := ctx.Runtime as IJSRuntimeJobs;
  CheckIdentity(jobs, IJSRuntimeJobs);
  CheckIdentity(ctx.Runtime as IJSRuntimeJobState, IJSRuntime);
  Assert.IsFalse((ctx.Runtime as IJSRuntimeJobState).HasPendingJobs);
  CheckIdentity(ctx as IJSJson, IJSContext);
  CheckIdentity(ctx as IJSPromiseContext, IJSContext);
  ticket := (ctx as IJSPromiseContext).NewDeferred(v);
  CheckIdentity(ticket, IJSDeferred);
  CheckIdentity(v, IJSPromise);
  Assert.IsFalse(Supports(ctx.NewObject, IJSPromise));
  Assert.WillRaise(procedure begin ticket.Resolve(foreign.Null); end, EQuickJS);
  Assert.IsTrue(ticket.State = dsPending);
  Assert.IsTrue(ticket.Reject(ctx.Undefined));
  Assert.IsTrue((ctx.Runtime as IJSRuntimeJobState).HasPendingJobs);
  Assert.IsFalse(ticket.Resolve('late'));
  promise := v as IJSPromise;
  Assert.IsFalse(promise.TryGetSettlement(reason));
  Assert.WillRaise(procedure begin jobs.RunJobs(-1); end, EArgumentOutOfRangeException);
  Assert.AreEqual(1, jobs.RunJobs(1));
  Assert.IsTrue(promise.State = psRejected);
  Assert.IsTrue(promise.TryGetSettlement(reason));
  Assert.IsTrue(reason.IsUndefined);
  pending := ctx.Eval('new Promise(()=>{})');
  Assert.AreEqual(0, jobs.RunJobs(8));
  Assert.IsTrue((pending as IJSPromise).State = psPending);
  Assert.IsFalse((ctx.Runtime as IJSRuntimeJobState).HasPendingJobs);
  ctx.Eval('globalThis.seen = 0; Promise.resolve().then(() => seen++).then(() => seen++)');
  Assert.IsTrue((ctx.Runtime as IJSRuntimeJobState).HasPendingJobs, 'Native Promise job is ready');
  Assert.AreEqual(0, ctx.GetGlobalProperty('seen').AsInteger);
  Assert.AreEqual(1, jobs.RunJobs(1));
  Assert.IsTrue((ctx.Runtime as IJSRuntimeJobState).HasPendingJobs);
  Assert.AreEqual(1, jobs.RunJobs(1));
  Assert.IsFalse((ctx.Runtime as IJSRuntimeJobState).HasPendingJobs);
  Assert.AreEqual(2, ctx.GetGlobalProperty('seen').AsInteger);
end;

procedure TQuickJSInterfaceTests.EveryFactoryProductHasStableIUnknown;
var
  factory: IJSFactory;
  rt: IJSRuntime;
  ctx: IJSContext;
  dbg: IJSDebugger;
begin
  factory := QuickJSFactory;
  rt := factory.NewRuntime;
  ctx := rt.NewContext;
  dbg := factory.NewDebugger(ctx);
  CheckIdentity(factory, IJSFactory);
  CheckIdentity(rt, IJSRuntime);
  CheckIdentity(ctx, IJSContext);
  CheckIdentity(ctx.Undefined, IJSValue);
  CheckIdentity(dbg, IJSDebugger);
  CheckIdentity(factory.Rtti, IJSRtti);
  CheckIdentity(factory.Platform, IJSPlatform);
  CheckIdentity(factory.NewSharedContext, IJSSharedContext);
  Assert.IsTrue(ctx.Runtime = rt);
  Assert.IsTrue(dbg.Context = ctx);
  Assert.IsTrue(rt.Contexts[0] = ctx);
  Assert.IsFalse(Supports(ctx, IJSDebugger));
end;

procedure TQuickJSInterfaceTests.ValuesRetainContextAndRuntime;
var
  ctx: IJSContext;
  value: IJSValue;
  finalized: Integer;
  procedure CreateValue;
  var rt: IJSRuntime;
  begin
    rt := QuickJSFactory.NewRuntime;
    ctx := rt.NewContext;
    ctx.AddFinalizer(procedure begin Inc(finalized); end);
    value := ctx.Eval('"after release"');
  end;
begin
  finalized := 0;
  CreateValue;
  ctx := nil;
  Assert.AreEqual(0, finalized);
  Assert.AreEqual('after release', value.AsString);
  value := nil;
  Assert.AreEqual(1, finalized);
end;

procedure TQuickJSInterfaceTests.NativeJsxUsesGlobalFactoryAndLocalComponent;
var
  ctx: IJSContext;
begin
  ctx := QuickJSFactory.NewContext;
  ctx.Eval('globalThis.JSX = (tag, attrs, children) => [tag, attrs, children]');
  Assert.AreEqual('["component",{"data-id":"v"},[["kid",{},[]],7," hello"]]',
    ctx.Eval('JSON.stringify((function(JSX) { const Box = "component";' +
      ' return <Box data-id="v"><kid/>{7} hello</Box> })(null))').AsString);
  Assert.WillRaise(procedure begin ctx.Eval('<a></b>'); end, EQuickJSScript);
  Assert.AreEqual(42, ctx.Eval('40 + 2').AsInteger);
end;

procedure TQuickJSInterfaceTests.NativeValuesSurviveCallbackRoundTrip;
var
  ctx: IJSContext;
begin
  ctx := QuickJSFactory.NewContext;
  ctx.RegisterFunction('echo', function(const Host: IJSContext; const This: IJSValue;
    const Args: array of IJSValue): IJSValue
    begin Result := Args[0]; end, 1);
  Assert.IsTrue(ctx.Eval('Object.is(echo(0), 0) && Object.is(echo(-0), -0)').AsBoolean);
  Assert.IsTrue(ctx.Eval('echo(7n)').Kind = jvBigInt);
  Assert.IsTrue(ctx.Eval('echo(1n << 80n)').Kind = jvBigInt);
  Assert.IsTrue(ctx.Eval('echo("a".repeat(60) + "b".repeat(60))').Kind = jvString);
  Assert.AreEqual('3,2,1', ctx.Eval('[1,2,3].toReversed().join(",")').AsString);
end;

procedure TQuickJSInterfaceTests.ArgumentsCanBeReturnedAndRetained;
var
  ctx: IJSContext;
  saved, resultValue: IJSValue;
begin
  ctx := QuickJSFactory.NewContext;
  ctx.RegisterFunction('echo', function(const Host: IJSContext; const This: IJSValue;
    const Args: array of IJSValue): IJSValue
    begin saved := Args[0]; Result := saved; end, 1);
  resultValue := ctx.Eval('let obj = {name:"kept"}; echo(obj) === obj');
  Assert.IsTrue(resultValue.AsBoolean);
  ctx.SetGlobalProperty('saved', saved);
  Assert.AreEqual('kept', ctx.Eval('saved.name').AsString);
  // Release the captured value before releasing the context that owns the function.
  saved := nil;
end;

procedure TQuickJSInterfaceTests.ContextsShareValuesOnlyOnTheSameHeap;
var
  rt: IJSRuntime;
  a, b, unrelated: IJSContext;
  fn, obj: IJSValue;
begin
  rt := QuickJSFactory.NewRuntime;
  a := rt.NewContext;
  b := rt.NewContext;
  unrelated := QuickJSFactory.NewContext;
  fn := a.Eval('(x => x + 1)');
  Assert.AreEqual(42, b.Call(fn, [b.NewInteger(41)]).AsInteger);
  obj := a.NewObject;
  Assert.WillRaise(procedure begin unrelated.SetGlobalProperty('bad', obj); end, EQuickJS);
  Assert.IsTrue(unrelated.GetGlobalProperty('bad').IsUndefined);
  Assert.AreEqual(2, rt.ContextCount);
end;

procedure TQuickJSInterfaceTests.SiblingCallPreservesHostExceptionWhenOwnerIsReleased;
var
  runtime: IJSRuntime;
  original, sibling: IJSContext;
  procedure Install;
  var fn: IJSValue;
  begin
    original := runtime.NewContext;
    fn := original.CreateFunction(function(const Host: IJSContext; const This: IJSValue;
      const Args: array of IJSValue): IJSValue
      begin
        original := nil;
        raise EAbort.Create('host finished');
      end);
    sibling.SetGlobalProperty('finish', fn);
  end;
begin
  runtime := QuickJSFactory.NewRuntime;
  sibling := runtime.NewContext;
  Install;
  Assert.AreEqual('host finished', sibling.Eval(
    'try {finish()} catch (e) {e.message}').AsString);
  Assert.AreEqual(1, runtime.ContextCount);
end;

procedure TQuickJSInterfaceTests.SerializationSurvivesTheOriginalRuntime;
var
  data: TBytes;
  ctx: IJSContext;
  function Save: TBytes;
  var writer: IJSContext;
  begin
    writer := QuickJSFactory.NewContext;
    Result := writer.Serialize(writer.Eval('({a:[19,23]})'));
  end;
begin
  data := Save;
  ctx := QuickJSFactory.NewContext;
  ctx.SetGlobalProperty('state', ctx.Deserialize(data));
  Assert.AreEqual(42, ctx.Eval('state.a[0]+state.a[1]').AsInteger);
  Assert.WillRaise(procedure begin ctx.Deserialize(nil); end, EQuickJS);
end;

procedure TQuickJSInterfaceTests.ForeignFinalReleaseRunsCleanupOnce;
var
  handoff: IJSValue;
  released: Integer;
  worker: TThread;
  procedure Prepare;
  var ctx: IJSContext;
  begin
    ctx := QuickJSFactory.NewContext;
    ctx.AddFinalizer(procedure begin TInterlocked.Increment(released); end);
    handoff := ctx.Eval('({n:42})');
  end;
begin
  released := 0;
  Prepare;
  worker := TThread.CreateAnonymousThread(procedure begin handoff := nil; end);
  worker.FreeOnTerminate := False;
  try
    worker.Start;
    Assert.AreEqual(Cardinal(WAIT_OBJECT_0), WaitForSingleObject(worker.Handle, 10000));
    Assert.IsTrue(worker.FatalException = nil);
    Assert.AreEqual(1, released);
  finally
    worker.Free;
  end;
end;

procedure TQuickJSInterfaceTests.SharedValueSurvivesItsExecuteScope;
var
  session: IJSSharedContext;
  value: IJSValue;
  resultNumber: Integer;
begin
  session := QuickJSFactory.NewSharedContext;
  session.Execute(procedure(ctx: IJSContext) begin value := ctx.Eval('42'); end);
  Assert.WillRaise(procedure begin value.AsInteger; end, EQuickJS);
  session.Execute(procedure(ctx: IJSContext) begin resultNumber := value.AsInteger; end);
  Assert.AreEqual(42, resultNumber);
  session := nil;
  value := nil;
end;

procedure TQuickJSInterfaceTests.DebuggerCanReleaseLastClientInLineCallback;
var
  ctx: IJSContext;
  dbg: IJSDebugger;
  count: Integer;
  procedure Attach;
  begin
    dbg := QuickJSFactory.NewDebugger(ctx);
  end;
begin
  count := 0;
  ctx := QuickJSFactory.NewContext;
  Attach;
  dbg.OnLine := procedure(const Sender: IJSDebugger; const FileName: string;
    Line: Integer; PC: Pointer)
    begin
      Inc(count);
      dbg := nil;
    end;
  dbg.Enable;
  Assert.AreEqual(42, ctx.Eval('let x=40;' + sLineBreak + 'x+2').AsInteger);
  Assert.AreEqual(1, count);
  dbg := QuickJSFactory.NewDebugger(ctx);
  Assert.IsFalse(dbg.Enabled);
end;

procedure TQuickJSInterfaceTests.ErrorInfoSurvivesExceptionHandler;
var
  ctx: IJSContext;
  error: IJSErrorInfo;
begin
  ctx := QuickJSFactory.NewContext;
  try
    ctx.Eval('throw Error("broken")', 'info.js');
  except
    on E: EQuickJSScript do Assert.IsTrue(Supports(E, IJSErrorInfo, error));
  end;
  Assert.IsTrue(error <> nil);
  CheckIdentity(error, IJSErrorInfo);
  Assert.AreEqual('info.js', error.ScriptName);
  Assert.IsTrue(error.Message.Contains('broken'));
  Assert.IsTrue(error.Stack.Contains('info.js'));
end;

procedure TQuickJSInterfaceTests.SharedSessionCanBeReleasedInsideExecute;
var
  session: IJSSharedContext;
  answer: Integer;
begin
  session := QuickJSFactory.NewSharedContext;
  session.Execute(procedure(ctx: IJSContext)
    begin session := nil; answer := ctx.Eval('42').AsInteger; end);
  Assert.AreEqual(42, answer);
end;

procedure TQuickJSInterfaceTests.ContextCanBeReleasedInsideItsPromiseJob;
var
  ctx: IJSContext;
  rt: IJSRuntime;
  calls: Integer;
  procedure Schedule;
  begin
    ctx := rt.NewContext;
    ctx.RegisterFunction('drop', function(const Host: IJSContext; const This: IJSValue;
      const Args: array of IJSValue): IJSValue
      begin Inc(calls); ctx := nil; Result := nil; end);
    ctx.Eval('Promise.resolve().then(drop)');
  end;
begin
  calls := 0;
  rt := QuickJSFactory.NewRuntime;
  Schedule;
  Assert.AreEqual(1, rt.RunJobs);
  Assert.AreEqual(1, calls);
  Assert.AreEqual(0, rt.ContextCount);
end;

procedure TQuickJSInterfaceTests.DebuggerInspectsRunningFrameThroughInterfaces;
var
  ctx: IJSContext;
  dbg: IJSDebugger;
  seen: Boolean;
begin
  ctx := QuickJSFactory.NewContext;
  dbg := QuickJSFactory.NewDebugger(ctx);
  dbg.AddBreakpoint('frames.js', 2);
  dbg.PauseTimeout := 10;
  dbg.PauseOnBreakpoint := False;
  seen := False;
  dbg.OnLine := procedure(const Sender: IJSDebugger; const FileName: string; Line: Integer; PC: Pointer)
    begin
      if Sender.BreakpointHit then
        seen := Sender.Enabled and (Sender.StackDepth > 0) and Sender.StackTrace.IsObject and
          Sender.Locals.IsObject and Sender.Closures.IsObject and (Sender.LastPC = PC) and
          (Sender.LastFile = FileName) and (Sender.LastLine = Line);
    end;
  dbg.Enable;
  ctx.Eval('let x=1;' + sLineBreak + 'x+1', 'frames.js');
  Assert.IsTrue(seen);
  Assert.IsTrue(dbg.HitCount > 0);
  Assert.IsFalse(dbg.Paused);
  Assert.IsFalse(dbg.PausedByTimeout);
  dbg.Disable;
  dbg.ClearBreakpoints;
end;

procedure TQuickJSInterfaceTests.ForeignDebuggerControlsWakePausedScript;
  procedure RunControl(Interrupt: Boolean);
  var
    ctx: IJSContext;
    debugger: IJSDebugger;
    reachedLine: TEvent;
    worker: TThread;
    reason: string;
  begin
    ctx := QuickJSFactory.NewContext;
    debugger := QuickJSFactory.NewDebugger(ctx);
    reachedLine := TEvent.Create(nil, True, False, '');
    try
      debugger.OnLine := procedure(const Sender: IJSDebugger; const FileName: string;
        Line: Integer; PC: Pointer)
        begin
          if Sender.HitCount = 1 then
          begin
            reachedLine.SetEvent;
            Sender.Pause(5000);
          end;
        end;
      debugger.Enable;
      worker := TThread.CreateAnonymousThread(procedure
        var deadline: UInt64;
        begin
          if reachedLine.WaitFor(5000) <> wrSignaled then
            raise Exception.Create('Line hook timed out');
          deadline := GetTickCount64 + 5000;
          while not debugger.Paused do
          begin
            if GetTickCount64 >= deadline then raise Exception.Create('Pause timed out');
            TThread.Yield;
          end;
          if Interrupt then debugger.Abort else debugger.Resume;
        end);
      worker.FreeOnTerminate := False;
      try
        worker.Start;
        reason := '';
        try
          ctx.Eval('for (let i=0; i<10000; i++) {}');
        except
          on E: EQuickJSScript do reason := E.Message;
        end;
        Assert.AreEqual(Cardinal(WAIT_OBJECT_0), WaitForSingleObject(worker.Handle, 10000));
        Assert.IsTrue(worker.FatalException = nil);
        Assert.IsFalse(debugger.PausedByTimeout);
        if Interrupt then Assert.IsTrue(reason.Contains('interrupted'))
        else Assert.AreEqual('', reason);
        Assert.AreEqual(42, ctx.Eval('42').AsInteger);
      finally
        worker.Free;
      end;
    finally
      debugger.OnLine := nil;
      reachedLine.Free;
    end;
  end;
begin
  RunControl(False);
  RunControl(True);
end;

procedure TQuickJSInterfaceTests.EmbeddedNullKeysAreDistinctForGlobalsAndMethods;
const
  Key = 'name' + #0 + 'suffix';
var
  Ctx: IJSContext;
  Parent: IJSValue;
begin
  Ctx := QuickJSFactory.NewContext;
  Ctx.SetGlobalString('name', 'prefix');
  Ctx.SetGlobalString(Key, 'whole');
  Assert.AreEqual('prefix', Ctx.GetGlobalProperty('name').AsString);
  Assert.AreEqual('whole', Ctx.Eval('globalThis["name\u0000suffix"]').AsString);
  Ctx.Eval('globalThis["name\u0000suffix"] = 17');
  Assert.AreEqual(17, Ctx.GetGlobalProperty(Key).AsInteger);
  Parent := Ctx.NewObject;
  Ctx.SetGlobalProperty('obj', Parent);
  Ctx.RegisterFunction(Parent, Key,
    function(const Host: IJSContext; const This: IJSValue;
      const Args: array of IJSValue): IJSValue
    begin
      Result := Host.NewInteger(42);
    end);
  Assert.AreEqual(42, Ctx.Eval('obj["name\u0000suffix"]()').AsInteger);
  Assert.IsTrue(Ctx.Eval('obj.name === undefined').AsBoolean);
end;

procedure TQuickJSInterfaceTests.UnsupportedEvalModesLeaveContextUsable;
var
  Ctx: IJSContext;
begin
  Ctx := QuickJSFactory.NewContext;
  Ctx.SetGlobalProperty('counter', Ctx.NewInteger(0));
  Assert.WillRaise(procedure begin Ctx.Eval('++counter', 'mode.js', 2); end, EQuickJS);
  Assert.WillRaise(procedure begin Ctx.Compile('++counter', 'mode.js', 3); end, EQuickJS);
  Assert.AreEqual(0, Ctx.GetGlobalProperty('counter').AsInteger);
  Assert.AreEqual(1, Ctx.EvalCompiled(Ctx.Compile('++counter', 'ok.js')).AsInteger);
end;

procedure TQuickJSInterfaceTests.ManagedValuesAndRuntimeOperations;
var
  ctx: IJSContext;
  rt: IJSRuntime;
  fn, obj: IJSValue;
  messages, error: string;
begin
  ctx := QuickJSFactory.NewContext;
  rt := ctx.Runtime;
  rt.SetMemoryLimit(8 * 1024 * 1024);
  rt.SetMaxStackSize(256 * 1024);
  rt.SetInterruptHandler(nil);
  Assert.IsFalse(Assigned(rt.InterruptHandler));
  Assert.IsFalse(rt.RunningJobs);
  Assert.IsTrue(ctx.Null.IsNull);
  Assert.IsTrue(ctx.Undefined.IsUndefined);
  Assert.IsTrue(ctx.NewBoolean(True).IsBoolean);
  Assert.IsTrue(ctx.NewDouble(1.5).IsNumber);
  Assert.AreEqual(1.5, ctx.NewDouble(1.5).AsDouble, 0.0);
  Assert.IsTrue(ctx.NewInteger(7).Kind = jvNumber);
  Assert.AreEqual(Int64(7), ctx.NewInteger(7).AsInt64);
  Assert.IsTrue(ctx.NewString('x').Clone.IsString);
  Assert.IsFalse(ctx.NewArray.IsException);
  Assert.IsTrue(ctx.GetGlobal.IsObject);
  ctx.SetGlobalString('word','test');
  fn := ctx.Compile('word.length','value.js');
  Assert.AreEqual(4, ctx.EvalCompiled(fn).AsInteger);
  obj := ctx.NewObject;
  ctx.RegisterFunction(obj, 'id', function(const Host: IJSContext; const This: IJSValue;
    const Args: array of IJSValue): IJSValue begin Result := This; end);
  ctx.SetGlobalProperty('obj', obj);
  Assert.IsTrue(ctx.Eval('obj.id()===obj').AsBoolean);
  Assert.AreEqual(1, ctx.LiveFunctionCount);
  fn := ctx.CreateFunction(function(const Host: IJSContext; const This: IJSValue;
    const Args: array of IJSValue): IJSValue begin Result := Host.NewInteger(42); end);
  Assert.AreEqual(42, ctx.Call(fn, []).AsInteger);
  error := '';
  try
    ctx.Eval('throw Error("expected error")');
  except
    on E: EQuickJSScript do error := E.Message;
  end;
  Assert.IsTrue(error.Contains('expected error'));
  Assert.AreEqual(error, ctx.LastError);
  ctx.OverrideConsole(procedure(const Level, Text: string) begin messages := Level+Text; end);
  try
    ctx.InstallConsole;
    ctx.Eval('console.log("ok")');
    Assert.AreEqual('infook', messages);
  finally
    ctx.OverrideConsole(nil);
  end;
  rt.RunGC;
end;

procedure TQuickJSInterfaceTests.RttiEvictionCreatesFreshIdentityAndOldMethodStillWorks;
var
  model: THostModel;
  procedure Exercise;
  var
    ctx: IJSContext;
    bridge: IJSRtti;
  begin
    ctx := QuickJSFactory.NewContext;
    bridge := QuickJSFactory.Rtti;
    bridge.Expose(ctx, model, 'original');
    ctx.SetGlobalProperty('again', bridge.Build(ctx, model));
    Assert.IsTrue(ctx.Eval('original===again').AsBoolean);
    bridge.Release(ctx, model);
    ctx.SetGlobalProperty('fresh', bridge.Build(ctx, model));
    Assert.IsTrue(ctx.Eval('original!==fresh').AsBoolean);
    bridge.ReleaseAll(ctx);
    Assert.AreEqual(42, ctx.Eval('original.Answer()').AsInteger);
  end;
begin
  model := THostModel.Create;
  try
    Exercise;
  finally
    model.Free;
  end;
end;

procedure TQuickJSInterfaceTests.RttiInterfaceUpgradeKeepsDetachedMethodOwnerAlive;
var
  ctx: IJSContext;
  released: Integer;
  procedure Publish;
  var
    service: IAnswer;
    bridge: IJSRtti;
  begin
    service := TAnswer.Create(released);
    bridge := QuickJSFactory.Rtti;
    bridge.Expose(ctx, service as TObject, 'borrowed');
    bridge.Expose(ctx, service, 'owned');
    ctx.SetGlobalProperty('alias', bridge.Build(ctx, service));
    Assert.IsTrue(ctx.Eval('borrowed===owned && alias===owned').AsBoolean);
    Assert.IsTrue(ctx.Eval('typeof owned._Release==="undefined" && ' +
      'typeof owned._AddRef==="undefined"').AsBoolean);
    bridge.Release(ctx, service);
    ctx.Eval('globalThis.call = owned.Answer; borrowed = owned = alias = null');
  end;
begin
  released := 0;
  ctx := QuickJSFactory.NewContext;
  Publish;
  Assert.AreEqual(0, released);
  Assert.AreEqual(42, ctx.Eval('call()').AsInteger);
  ctx.Eval('call=null');
  ctx.Runtime.RunGC;
  Assert.AreEqual(1, released);
end;

procedure TQuickJSInterfaceTests.PortConsoleAndModuleHooksUsePublicInterfaces;
var
  platform: IJSPlatform;
  ctx: IJSContext;
  logged: string;
begin
  platform := QuickJSFactory.Platform;
  Assert.IsTrue(platform.Initialize);
  Assert.AreEqual('', platform.LastError);
  Assert.IsTrue(platform.Version <> '');
  platform.SetFatalHandler(nil);
  platform.SetLogHandler(procedure(Level: TQJSLogLevel; const Text: string)
    begin
      if Level = llWarn then logged := Text;
    end);
  try
    ctx := QuickJSFactory.NewContext;
    ctx.InstallConsole;
    ctx.Eval('console.warn("public log")');
    Assert.AreEqual('public log', logged);
    ctx.SetModuleLoader(function(const ModuleName: string; out Source: string): Boolean
      begin
        Result := ModuleName = 'answer';
        Source := 'export const answer = 42';
      end);
    ctx.EvalModule('import {answer} from "answer"; globalThis.observed=answer');
    Assert.AreEqual(42, ctx.GetGlobalProperty('observed').AsInteger);
  finally
    platform.SetLogHandler(nil);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TQuickJSInterfaceTests);

end.
