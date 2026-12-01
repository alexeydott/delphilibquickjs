unit QuickJS.ThreadTests;

interface

uses
  DUnitX.TestFramework, System.SysUtils;

type
  [TestFixture]
  TQuickJSThreadTests = class
  public
    [Test] procedure SharedWorkersCanObserveRejectionsAndReadTypedPayloads;
    [Test] procedure WorkersCompeteForOneSettlementWithoutTakingTheEngineLock;
    [Test] procedure ClosingOneChannelDropsOnlyItsQueuedDeliveries;
    [Test] procedure QueuedValueAndWorkerTicketAllowFinalContextRelease;
    [Test] procedure LastChannelClosureWakesRuntimeWaiter;
    [Test] procedure SourceContextCanCloseBeforeSiblingReceivesValue;
    [Test] procedure SubmissionRacingCloseCannotDeliverOrRetainTheContext;
    [Test] procedure DeliveryInProgressSurvivesReentrantClose;
    [Test] procedure IndependentRuntimesReleaseCallbackOwners;
    [Test] procedure SharedContextSerializesWholeTransactions;
    [Test] procedure ForeignThreadIsRejectedAndRuntimeRemainsUsable;
    [Test] procedure JobsMarkOnlyTheirOwningContext;
    [Test] procedure PortStaysInstalledUntilLastRuntimeIsFreed;
    [Test] procedure UnmatchedPortReleasePreservesLifecycle;
  end;

implementation

uses
  System.Classes, System.SyncObjs, Winapi.Windows,
  QuickJS, QuickJS.Internal.Platform;

const
  WorkerCount = 4;
  Iterations = 20;

type
  TProbeOwner = class(TInterfacedObject)
  private
    FReleased: PInteger;
  public
    constructor Create(var Released: Integer);
    destructor Destroy; override;
  end;

  TThreadModel = class
  public
    function Answer: Integer;
  end;

constructor TProbeOwner.Create(var Released: Integer);
begin
  inherited Create;
  FReleased := @Released;
end;

destructor TProbeOwner.Destroy;
begin
  TInterlocked.Increment(FReleased^);
  inherited;
end;

function TThreadModel.Answer: Integer;
begin
  Result := 42;
end;

procedure RunTogether(const Action: TProc);
var
  workers: array[0..WorkerCount-1] of TThread;
  allReady, start: TEvent;
  ready, i: Integer;
begin
  FillChar(workers, SizeOf(workers), 0);
  ready := 0;
  allReady := TEvent.Create(nil, True, False, '');
  start := TEvent.Create(nil, True, False, '');
  try
    for i := 0 to High(workers) do
    begin
      workers[i] := TThread.CreateAnonymousThread(
        procedure
        begin
          if TInterlocked.Increment(ready) = WorkerCount then
            allReady.SetEvent;
          if start.WaitFor(10000) <> wrSignaled then
            raise Exception.Create('Timed out waiting for start');
          Action();
        end);
      workers[i].FreeOnTerminate := False;
      workers[i].Start;
    end;
    Assert.IsTrue(allReady.WaitFor(10000) = wrSignaled, 'workers reached the barrier');
    start.SetEvent;
    for i := 0 to High(workers) do
    begin
      Assert.AreEqual(Cardinal(WAIT_OBJECT_0),
        WaitForSingleObject(workers[i].Handle, 30000), 'worker completed');
      if workers[i].FatalException <> nil then
        Assert.Fail(Exception(workers[i].FatalException).Message);
    end;
  finally
    start.SetEvent;
    for i := 0 to High(workers) do
      workers[i].Free;
    start.Free;
    allReady.Free;
  end;
end;

procedure TQuickJSThreadTests.SharedWorkersCanObserveRejectionsAndReadTypedPayloads;
var
  session: IJSSharedContext;
  completed: Integer;
begin
  completed := 0;
  session := QuickJSFactory.NewSharedContext;
  session.Execute(procedure(ctx: IJSContext)
    begin (ctx as IJSRejectionEvents).TrackRejections(2); end);
  RunTogether(procedure
    var i: Integer;
    begin
      for i := 1 to Iterations do
        session.Execute(procedure(ctx: IJSContext)
          var
            event, reason: IJSValue;
            handled: Boolean;
            exact: UInt64;
            bytes: TBytes;
          begin
            ctx.SetGlobalProperty('id', (ctx as IJSBigIntFactory).NewBigUInt64(High(UInt64)));
            ctx.SetGlobalProperty('data', (ctx as IJSBinary).NewUint8Array(TBytes.Create(2, 42)));
            ctx.Eval('Promise.reject({id, data:data.subarray(1)})');
            if not (ctx as IJSRejectionEvents).TryReadRejection(event, reason, handled) or handled then
              raise Exception.Create('Missing rejection');
            ctx.SetGlobalProperty('reason', reason);
            bytes := (ctx as IJSBinary).CopyBytes(ctx.Eval('reason.data'));
            if (Length(bytes) <> 1) or (bytes[0] <> 42) then raise Exception.Create('Incorrect subview');
            if not (ctx.Eval('reason.id') as IJSBigInt).TryGetUInt64(exact) or (exact <> High(UInt64)) then
              raise Exception.Create('Incorrect rejection ID');
            Inc(completed);
          end);
    end);
  Assert.AreEqual(WorkerCount * Iterations, completed);
end;

procedure TQuickJSThreadTests.WorkersCompeteForOneSettlementWithoutTakingTheEngineLock;
var
  shared: IJSSharedContext;
  accepted, attempts: Integer;
begin
  accepted := 0;
  attempts := 0;
  shared := QuickJSFactory.NewSharedContext;
  shared.Execute(procedure(ctx: IJSContext)
    var
      ticket: IJSDeferred;
      jobs: IJSRuntimeJobs;
      promise, value, observed: IJSValue;
      view: IJSPromise;
    begin
      jobs := ctx.Runtime as IJSRuntimeJobs;
      ticket := (ctx as IJSPromiseContext).NewDeferred(promise);
      view := promise as IJSPromise;
      value := ctx.Eval('({answer:42})');
      RunTogether(procedure
        var won: Boolean;
        begin
          if Odd(TInterlocked.Increment(attempts)) then won := ticket.Resolve(value)
          else won := ticket.Reject(value);
          if won then TInterlocked.Increment(accepted);
        end);
      Assert.AreEqual(1, accepted);
      Assert.IsTrue(ticket.State = dsQueued);
      Assert.IsTrue(view.State = psPending);
      Assert.IsFalse(view.TryGetSettlement(observed));
      Assert.IsTrue(jobs.WaitForDelivery(0));
      Assert.AreEqual(0, jobs.RunJobs(0));
      Assert.AreEqual(1, jobs.RunJobs(1));
      Assert.IsTrue(ticket.State = dsDelivered);
      Assert.IsTrue(view.TryGetSettlement(observed));
      Assert.IsTrue(ctx.Call(ctx.Eval('(a,b)=>a===b'), [value, observed]).AsBoolean);
      Assert.IsFalse(jobs.WaitForDelivery(0));
      Assert.IsFalse(ticket.Resolve(99));
    end);
end;

procedure TQuickJSThreadTests.ClosingOneChannelDropsOnlyItsQueuedDeliveries;
var
  rt: IJSRuntime;
  first, second: IJSContext;
  a, b, pending: IJSDeferred;
  pa, pb, pc, settled: IJSValue;
  jobs: IJSRuntimeJobs;
begin
  rt := QuickJSFactory.NewRuntime;
  jobs := rt as IJSRuntimeJobs;
  first := rt.NewContext;
  second := rt.NewContext;
  a := (first as IJSPromiseContext).NewDeferred(pa);
  b := (second as IJSPromiseContext).NewDeferred(pb);
  pending := (first as IJSPromiseContext).NewDeferred(pc);
  Assert.IsTrue(a.Resolve(1));
  Assert.IsTrue(b.Reject('worker error'));
  (first as IJSPromiseContext).CloseDeliveries;
  (first as IJSPromiseContext).CloseDeliveries;
  Assert.IsTrue(a.State = dsClosed);
  Assert.IsTrue(pending.State = dsClosed);
  Assert.IsFalse(pending.Reject('late'));
  Assert.IsTrue((pa as IJSPromise).State = psPending);
  Assert.WillRaise(procedure begin (first as IJSPromiseContext).NewDeferred(pc); end, EQuickJS);
  Assert.AreEqual(1, rt.RunJobs);
  Assert.IsTrue((pb as IJSPromise).State = psRejected);
  Assert.IsTrue((pb as IJSPromise).TryGetSettlement(settled));
  Assert.AreEqual('worker error', settled.AsString);
  (second as IJSPromiseContext).CloseDeliveries;
  Assert.IsFalse(jobs.WaitForDelivery(5000));
end;

procedure TQuickJSThreadTests.QueuedValueAndWorkerTicketAllowFinalContextRelease;
var
  rt: IJSRuntime;
  ticket: IJSDeferred;
  finalized: Integer;
  procedure Post;
  var ctx: IJSContext; promise, obj: IJSValue;
  begin
    ctx := rt.NewContext;
    ctx.AddFinalizer(procedure begin Inc(finalized); end);
    ticket := (ctx as IJSPromiseContext).NewDeferred(promise);
    obj := ctx.Eval('({keep:1})');
    Assert.IsTrue(ticket.Resolve(obj));
  end;
begin
  finalized := 0;
  rt := QuickJSFactory.NewRuntime;
  Post;
  Assert.AreEqual(1, finalized);
  Assert.AreEqual(0, rt.ContextCount);
  Assert.AreEqual(0, rt.RunJobs);
  rt := nil;
  RunTogether(procedure
    begin
      if ticket.Resolve(2) or (ticket.State <> dsClosed) then
        raise Exception.Create('Late submission accepted');
    end);
end;

procedure TQuickJSThreadTests.LastChannelClosureWakesRuntimeWaiter;
var
  ctx: IJSContext;
  jobs: IJSRuntimeJobs;
  ready: TEvent;
  waiter: TThread;
  signaled: Boolean;
begin
  ctx := QuickJSFactory.NewContext;
  jobs := ctx.Runtime as IJSRuntimeJobs;
  ready := TEvent.Create(nil, True, False, '');
  try
    waiter := TThread.CreateAnonymousThread(procedure
      begin
        ready.SetEvent;
        signaled := jobs.WaitForDelivery(30000);
      end);
    waiter.FreeOnTerminate := False;
    waiter.Start;
    try
      Assert.IsTrue(ready.WaitFor(5000) = wrSignaled);
      (ctx as IJSPromiseContext).CloseDeliveries;
      Assert.AreEqual(Cardinal(WAIT_OBJECT_0), WaitForSingleObject(waiter.Handle, 5000));
      Assert.IsFalse(signaled);
      Assert.IsTrue(waiter.FatalException = nil);
    finally
      waiter.Free;
    end;
  finally
    ready.Free;
  end;
end;

procedure TQuickJSThreadTests.SourceContextCanCloseBeforeSiblingReceivesValue;
var
  runtime: IJSRuntime;
  target: IJSContext;
  promise, resultValue: IJSValue;
  ticket: IJSDeferred;
  procedure Send;
  var source: IJSContext; value: IJSValue;
  begin
    source := runtime.NewContext;
    value := source.Eval('({n:42})');
    Assert.IsTrue(ticket.Resolve(value));
  end;
begin
  runtime := QuickJSFactory.NewRuntime;
  target := runtime.NewContext;
  ticket := (target as IJSPromiseContext).NewDeferred(promise);
  Send;
  Assert.AreEqual(1, runtime.ContextCount);
  Assert.AreEqual(1, runtime.RunJobs);
  Assert.IsTrue((promise as IJSPromise).TryGetSettlement(resultValue));
  target.SetGlobalProperty('received', resultValue);
  Assert.AreEqual(42, target.Eval('received.n').AsInteger);
end;

procedure TQuickJSThreadTests.SubmissionRacingCloseCannotDeliverOrRetainTheContext;
var
  shared: IJSSharedContext;
  ticket: IJSDeferred;
  promise: IJSValue;
  index, accepted: Integer;
begin
  shared := QuickJSFactory.NewSharedContext;
  shared.Execute(procedure(ctx: IJSContext)
    begin ticket := (ctx as IJSPromiseContext).NewDeferred(promise); end);
  index := 0;
  accepted := 0;
  RunTogether(procedure
    begin
      if TInterlocked.Increment(index) = 1 then
        shared.Execute(procedure(ctx: IJSContext)
          begin (ctx as IJSPromiseContext).CloseDeliveries; end)
      else if ticket.Resolve('result') then TInterlocked.Increment(accepted);
    end);
  Assert.IsTrue(accepted <= 1);
  Assert.IsTrue(ticket.State = dsClosed);
  shared.Execute(procedure(ctx: IJSContext)
    begin
      Assert.AreEqual(0, ctx.Runtime.RunJobs);
      Assert.IsTrue((promise as IJSPromise).State = psPending);
    end);
end;

procedure TQuickJSThreadTests.DeliveryInProgressSurvivesReentrantClose;
var
  ctx: IJSContext;
  first, second: IJSDeferred;
  pa, pb, resultValue: IJSValue;
  nested: Integer;
begin
  ctx := QuickJSFactory.NewContext;
  nested := -1;
  first := (ctx as IJSPromiseContext).NewDeferred(pa);
  second := (ctx as IJSPromiseContext).NewDeferred(pb);
  ctx.RegisterFunction('closeChannel', function(const host: IJSContext; const this: IJSValue;
    const args: array of IJSValue): IJSValue
    begin
      nested := host.Runtime.RunJobs;
      (host as IJSPromiseContext).CloseDeliveries;
      Result := nil;
    end);
  Assert.IsTrue(first.Resolve(ctx.Eval('({get then(){closeChannel(); return r => r(42)}})')));
  Assert.IsTrue(second.Resolve(99));
  Assert.AreEqual(1, (ctx.Runtime as IJSRuntimeJobs).RunJobs(1));
  Assert.AreEqual(0, nested);
  Assert.IsTrue(first.State = dsDelivered);
  Assert.IsTrue(second.State = dsClosed);
  Assert.IsTrue((pa as IJSPromise).State = psPending);
  ctx.Runtime.RunJobs;
  Assert.IsTrue((pa as IJSPromise).TryGetSettlement(resultValue));
  Assert.AreEqual(42, resultValue.AsInteger);
end;

procedure TQuickJSThreadTests.IndependentRuntimesReleaseCallbackOwners;
var
  released: Integer;
begin
  released := 0;
  RunTogether(procedure
    var
      i: Integer;
      ctx: IJSContext;
      model: TThreadModel;
      dbg: IJSDebugger;
      value: IJSValue;
    begin
      for i := 1 to Iterations do
      begin
        model := TThreadModel.Create;
        try
          ctx := QuickJSFactory.NewContext;
          try
            dbg := QuickJSFactory.NewDebugger(ctx);
            try
              dbg.Enable;
              QuickJSFactory.Rtti.Expose(ctx, model, 'model');
              ctx.RegisterFunction('one', function(const Host: IJSContext; const This: IJSValue;
                const Args: array of IJSValue): IJSValue
                begin Result := Host.NewInteger(1); end, 0, TProbeOwner.Create(released));
              value := ctx.Eval('model.Answer() + Math.sqrt(9) + one()');
              try
                if value.AsInteger <> 46 then
                  raise Exception.Create('Incorrect result in isolated runtime');
              finally
                value := nil;
              end;
            finally
              dbg := nil;
            end;
          finally
            ctx := nil;
          end;
        finally
          model.Free;
        end;
      end;
    end);
  Assert.AreEqual(WorkerCount * Iterations, released, 'all JS callback owners released');
end;

procedure TQuickJSThreadTests.SharedContextSerializesWholeTransactions;
var
  shared: IJSSharedContext;
  total: Integer;
begin
  shared := QuickJSFactory.NewSharedContext;
  try
    shared.Execute(procedure(ctx: IJSContext)
      begin ctx.SetGlobalProperty('n', ctx.NewInteger(0)); end);
    RunTogether(procedure
      var i: Integer;
      begin
        for i := 1 to Iterations do
          shared.Execute(procedure(ctx: IJSContext)
            var value: IJSValue;
            begin
              value := ctx.Eval('n');
              try
                ctx.SetGlobalProperty('n', ctx.NewInteger(value.AsInteger + 1));
              finally
                value := nil;
              end;
            end);
      end);
    Assert.WillRaise(procedure
      begin
        shared.Execute(procedure(ctx: IJSContext)
          begin ctx.Eval('throw Error("test")'); end);
      end, EQuickJSScript);
    shared.Execute(procedure(outer: IJSContext)
      begin
        shared.Execute(procedure(inner: IJSContext)
          var v: IJSValue;
          begin
            v := inner.GetGlobalProperty('n');
            try total := v.AsInteger; finally v := nil; end;
          end);
      end);
    Assert.AreEqual(WorkerCount * Iterations, total);
  finally
    shared := nil;
  end;
end;

procedure TQuickJSThreadTests.ForeignThreadIsRejectedAndRuntimeRemainsUsable;
var
  ctx: IJSContext;
  refused: Integer;
  v: IJSValue;
begin
  refused := 0;
  ctx := QuickJSFactory.NewContext;
  try
    RunTogether(procedure
      var value: IJSValue;
      begin
        try
          value := ctx.Eval('123');
          value := nil;
        except
          on E: EQuickJS do
            TInterlocked.Increment(refused);
        end;
      end);
    Assert.AreEqual(WorkerCount, refused);
    v := ctx.Eval('42');
    try Assert.AreEqual(42, v.AsInteger); finally v := nil; end;
  finally
    ctx := nil;
  end;
end;

procedure TQuickJSThreadTests.JobsMarkOnlyTheirOwningContext;
var
  rt: IJSRuntime;
  a, b: IJSContext;
  observed: Boolean;
  v: IJSValue;
begin
  rt := QuickJSFactory.NewRuntime;
  try
    a := rt.NewContext;
    b := rt.NewContext;
    observed := False;
    a.RegisterFunction('observe', function(const Host: IJSContext; const This: IJSValue;
      const Args: array of IJSValue): IJSValue
      begin
        observed := Host.Running and (Host.ActiveRunId = Host.RunId) and not b.Running;
        Result := nil;
      end);
    v := a.Eval('Promise.resolve().then(observe)');
    v := nil;
    Assert.AreEqual(1, rt.RunJobs);
    Assert.IsTrue(observed);
    Assert.AreEqual(0, a.ActiveRunId);
  finally
    a := nil;
    b := nil;
    rt := nil;
  end;
end;

procedure TQuickJSThreadTests.PortStaysInstalledUntilLastRuntimeIsFreed;
var
  rt: IJSRuntime;
begin
  rt := QuickJSFactory.NewRuntime;
  try
    Assert.WillRaise(procedure begin QuickJSFactory.Platform.Finalize; end, EInvalidOp);
    Assert.IsTrue(QuickJSFactory.Platform.IsInitialized);
  finally
    rt := nil;
  end;
  QuickJSFactory.Platform.Finalize;
  Assert.IsFalse(QuickJSFactory.Platform.IsInitialized);
  RunTogether(procedure
    var ctx: IJSContext;
    begin
      ctx := QuickJSFactory.NewContext;
      ctx := nil;
    end);
  Assert.IsTrue(QuickJSFactory.Platform.IsInitialized);
end;

procedure TQuickJSThreadTests.UnmatchedPortReleasePreservesLifecycle;
begin
  PortFinalize;
  Assert.WillRaise(procedure begin ReleaseRuntimePort; end, EInvalidOp);
  Assert.IsFalse(PortIsInitialized);
  AcquireRuntimePort;
  try
    Assert.IsTrue(PortIsInitialized);
    Assert.WillRaise(procedure begin PortFinalize; end, EInvalidOp);
  finally
    ReleaseRuntimePort;
  end;
  PortFinalize;
  Assert.IsFalse(PortIsInitialized);
end;

initialization
  TDUnitX.RegisterTestFixture(TQuickJSThreadTests);

end.
