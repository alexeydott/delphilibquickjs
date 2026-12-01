unit QuickJS.ThreadTests;

interface

uses
  DUnitX.TestFramework, System.SysUtils;

type
  [TestFixture]
  TQuickJSThreadTests = class
  public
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
    start := nil;
    allReady.Free;
  end;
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
