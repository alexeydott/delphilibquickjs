program qjs_heap;
{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.SyncObjs,
  QuickJS in '..\..\src\QuickJS.pas';

type
  IModel = interface(IUnknown)
    ['{DC819673-0CE8-4FD2-AC78-0DD25EB1788B}']
    function Answer: Integer;
  end;

  TModel = class(TInterfacedObject, IModel)
  public
    function Answer: Integer;
  end;

function TModel.Answer: Integer;
begin
  Result := 42;
end;

{$IFDEF LINUX}
var
  OriginalManager: TMemoryManagerEx;
  BlockBalance: Int64;

function CountedGetMem(Size: NativeInt): Pointer;
begin
  Result := OriginalManager.GetMem(Size);
  if Result <> nil then
    TInterlocked.Increment(BlockBalance);
end;

function CountedAllocMem(Size: NativeInt): Pointer;
begin
  Result := OriginalManager.AllocMem(Size);
  if Result <> nil then
    TInterlocked.Increment(BlockBalance);
end;

function CountedFreeMem(P: Pointer): Integer;
begin
  Result := OriginalManager.FreeMem(P);
  if (Result = 0) and (P <> nil) then
    TInterlocked.Decrement(BlockBalance);
end;
{$ENDIF}

function LiveBlocks: Int64;
{$IFDEF LINUX}
begin
  Result := TInterlocked.Read(BlockBalance);
end;
{$ELSE}
var
  state: TMemoryManagerState;
  item: TSmallBlockTypeState;
begin
  GetMemoryManagerState(state);
  Result := Int64(state.AllocatedMediumBlockCount) + state.AllocatedLargeBlockCount;
  for item in state.SmallBlockTypeStates do
    Inc(Result, item.AllocatedBlockCount);
end;
{$ENDIF}

procedure DeliveryCycle(const Ctx: IJSContext);
var
  channel: IJSPromiseContext;
  ticket, queued: IJSDeferred;
  promise, argument: IJSValue;
begin
  channel := Ctx as IJSPromiseContext;
  ticket := channel.NewDeferred(promise);
  argument := Ctx.NewObject;
  if not ticket.Resolve(argument) then raise Exception.Create('First delivery refused');
  if Ctx.Runtime.RunJobs <> 1 then raise Exception.Create('Missing delivery');
  queued := channel.NewDeferred(promise);
  queued.Reject(argument);
  ticket := channel.NewDeferred(promise);
  ticket := nil; // queue cleanup for an abandoned capability
  channel.CloseDeliveries;
  if queued.State <> dsClosed then raise Exception.Create('Delivery survived shutdown');
end;

procedure Cycle;
var
  ctx: IJSContext;
  dbg: IJSDebugger;
  inspector: IJSDebuggerEx;
  model: IModel;
begin
  ctx := QuickJSFactory.NewContext;
  (ctx as IJSRejectionEvents).TrackRejections(2);
  ctx.Eval('const p=Promise.reject(new Uint8Array(64)); p.catch(()=>{})');
  // Leave the queued Promise references for context teardown on each worker.
  ctx.Runtime.RunJobs;
  DeliveryCycle(ctx);
  dbg := QuickJSFactory.NewDebugger(ctx);
  dbg.Enable;
  inspector := dbg as IJSDebuggerEx;
  inspector.OnStop :=
    procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      Sender.EvaluateInFrame(Stop.Id, 0, '++answer');
    end;
  model := TModel.Create;
  QuickJSFactory.Rtti.Expose(ctx, model, 'model');
  model := nil;
  if ctx.Eval('globalThis.a = new ArrayBuffer(65536);' +
    'function run(){let answer=model.Answer(); debugger; return answer;} run();').AsInteger <> 43 then
    raise Exception.Create('RTTI call or debugger watch failed');
end;

procedure AttachAndRelease(const Context: IJSContext);
var
  debugger: IJSDebugger;
begin
  debugger := QuickJSFactory.NewDebugger(Context);
  debugger.Enable;
end;

procedure SharedCycle(const Session: IJSSharedContext);
begin
  Session.Execute(procedure(ctx: IJSContext)
    begin
      if ctx.Eval('++total').AsInteger < 1 then
        raise Exception.Create('Invalid shared counter');
    end);
end;

{$IFDEF LINUX}
function GetMXCSR: UInt32; cdecl; external object 'qjs_port.o' name 'qjs_get_mxcsr';
procedure WriteThreadMXCSR(Value: PCardinal); cdecl;
  external object 'qjs_port.o' name 'qjs_load_mxcsr';
{$ELSE}
// System.SetMXCSR also changes DefaultMXCSR for other threads.
procedure WriteThreadMXCSR(Value: PCardinal);
asm
  {$IFDEF CPUX64} LDMXCSR [RCX].DWORD {$ELSE} LDMXCSR [EAX].DWORD {$ENDIF}
end;
{$ENDIF}

function ProcessDefaultFP: UInt32;
begin
  {$IFDEF LINUX}
  Result := DefaultFPEnv;
  {$ELSE}
  Result := DefaultMXCSR;
  {$ENDIF}
end;

procedure CheckHostMXCSR(Host, ProcessDefault: UInt32);
begin
  if (GetMXCSR <> Host) or (ProcessDefaultFP <> ProcessDefault) then
    raise Exception.Create('Engine changed the caller floating-point environment');
end;

procedure CheckEngineFloatingPoint(Rounding: UInt32);
const
  // Testing both signs distinguishes round-to-nearest from either directed mode.
  Nearest = '((x) => (1+x === 1) && (-1-x === -1))(Number.EPSILON/2)';
var
  saved, host, nested, processDefault: UInt32;
  ctx: IJSContext;
  shared: IJSSharedContext;
  callback: TJSCallback;
  stack: string;

begin
  saved := GetMXCSR;
  processDefault := ProcessDefaultFP;
  // Set flush-to-zero and sticky flags, preserving the caller's exception masks.
  host := (saved and $1F80) or $8022 or Rounding;
  nested := host xor $6000; // opposite rounding direction
  WriteThreadMXCSR(@host);
  try
    ctx := QuickJSFactory.NewContext;
    CheckHostMXCSR(host, processDefault);
    if ctx.Eval('((z,x) => [1/z,z/z,x*1,1+Number.EPSILON/2,Math.cbrt(8)]' +
      '.join(" "))(0,5e-324)').AsString <> 'Infinity NaN 5e-324 1 2' then
      raise Exception.Create('Engine IEEE arithmetic or CRT math failed');
    CheckHostMXCSR(host, processDefault);
    try
      ctx.Eval('let n = 1;' + #10 + 'throw new Error("marker");', 'fp-test.js');
    except
      on E: EQuickJSScript do stack := E.Stack;
    end;
    CheckHostMXCSR(host, processDefault);
    if Pos('fp-test.js:2:', stack) = 0 then
      raise Exception.Create('Missing CRT-formatted script location');

    shared := QuickJSFactory.NewSharedContext;
    shared.Execute(procedure(context: IJSContext)
      begin
        CheckHostMXCSR(host, processDefault);
        WriteThreadMXCSR(@nested);
        if not context.Eval(Nearest).AsBoolean or (GetMXCSR <> nested) then
          raise Exception.Create('Shared transaction lost its floating-point state');
      end);
    CheckHostMXCSR(host, processDefault);
    callback := function(const context: IJSContext; const This: IJSValue;
      const Args: array of IJSValue): IJSValue
      begin
        CheckHostMXCSR(host, processDefault);
        WriteThreadMXCSR(@nested);
        if not context.Eval(Nearest).AsBoolean or (GetMXCSR <> nested) then
          raise Exception.Create('Nested eval lost the callback floating-point state');
        Result := nil;
      end;
    ctx.RegisterFunction('hostProbe', callback);
    ctx.Eval('Promise.resolve().then(() => { hostProbe(); globalThis.resumed = ' + Nearest + '; });');
    if (ctx.Runtime.RunJobs <> 1) or not ctx.Eval('globalThis.resumed').AsBoolean then
      raise Exception.Create('Promise callback did not resume JS in IEEE mode');
    CheckHostMXCSR(host, processDefault);
    callback := nil;
    shared := nil;
    ctx := nil;
    CheckHostMXCSR(host, processDefault);
  finally
    WriteThreadMXCSR(@saved);
  end;
end;

{$IFDEF LINUX}
procedure CheckLinuxFloatingPoint;
const
  HostRound = ferTOWARDZERO;
  HostMask = femALLEXCEPT and not femINVALID;
  CallbackRound = ferUPWARD;
  CallbackMask = femALLEXCEPT and not femDIVBYZERO;
var
  ctx: IJSContext;
  callback: TJSCallback;
  savedRound, savedMask: UInt32;
begin
  ctx := QuickJSFactory.NewContext;
  savedRound := FSetRound(HostRound);
  savedMask := FSetExceptMask(HostMask);
  try
    callback :=
      function(const context: IJSContext; const This: IJSValue;
        const Args: array of IJSValue): IJSValue
      begin
        if (FGetRound <> HostRound) or (FGetExceptMask <> HostMask) then
          raise Exception.Create('Callback lost x87 rounding or Delphi exception masks');
        FSetRound(CallbackRound);
        FSetExceptMask(CallbackMask);
        if context.Eval('18').AsInteger <> 18 then
          raise Exception.Create('Nested evaluation returned an unexpected result');
        if (FGetRound <> CallbackRound) or (FGetExceptMask <> CallbackMask) then
          raise Exception.Create('Nested evaluation changed the callback environment');
        Result := nil;
      end;
    ctx.RegisterFunction('hostProbe', callback);
    ctx.Eval('hostProbe()');
    if (FGetRound <> HostRound) or (FGetExceptMask <> HostMask) then
      raise Exception.Create('Engine did not restore x87 rounding and Delphi exception masks');
  finally
    FSetExceptMask(savedMask);
    FSetRound(savedRound);
  end;
end;
{$ENDIF}

procedure Run;
const
  WorkerCount = 4;
var
  start, done: TEvent;
  ready, finished: TCountdownEvent;
  threads: array[0..WorkerCount-1] of TThread;
  thread: TThread;
  i: Integer;
  before, after: Int64;
  keepContext: IJSContext;
  shared: IJSSharedContext;
  control: Pointer;
begin
  CheckEngineFloatingPoint($4000); // round upward on the calling thread
  {$IFDEF LINUX}
  CheckLinuxFloatingPoint;
  {$ENDIF}
  FillChar(threads, SizeOf(threads), 0);
  start := TEvent.Create(nil, True, False, '');
  done := TEvent.Create(nil, True, False, '');
  ready := TCountdownEvent.Create(WorkerCount);
  finished := TCountdownEvent.Create(WorkerCount);
  try
    // A debugger repeatedly attached to a long-lived context must release
    // its registration immediately, even while that context stays alive.
    keepContext := QuickJSFactory.NewContext;
    try
      AttachAndRelease(keepContext);
      before := LiveBlocks;
      for i := 1 to 64 do
        AttachAndRelease(keepContext);
      after := LiveBlocks;
      if after > before then
        raise Exception.CreateFmt('Debugger detach retained %d blocks', [after - before]);
    finally
      keepContext := nil;
    end;
    shared := QuickJSFactory.NewSharedContext;
    shared.Execute(procedure(ctx: IJSContext)
      begin ctx.SetGlobalProperty('total', ctx.NewInteger(0)); end);
    for i := 0 to High(threads) do
    begin
      threads[i] := TThread.CreateAnonymousThread(procedure
        var n: Integer;
        begin
          try
            try
              CheckEngineFloatingPoint($2000); // round downward on each worker
              for n := 1 to 16 do
              begin
                Cycle;
                SharedCycle(shared);
              end;
            finally
              ready.Signal;
            end;
            if start.WaitFor(30000) <> wrSignaled then
              raise Exception.Create('Start timed out');
            for n := 1 to 64 do
            begin
              Cycle;
              SharedCycle(shared);
            end;
          finally
            finished.Signal;
            done.WaitFor(30000);
          end;
        end);
      threads[i].FreeOnTerminate := False;
      threads[i].Start;
    end;
    if ready.WaitFor(30000) <> wrSignaled then
      raise Exception.Create('Warm-up timed out');
    before := LiveBlocks;
    GetMem(control, 2 * 1024 * 1024);
    try
      if LiveBlocks <> before + 1 then
        raise Exception.Create('Heap counter missed a live control allocation');
    finally
      FreeMem(control);
    end;
    before := LiveBlocks;
    start.SetEvent;
    if finished.WaitFor(60000) <> wrSignaled then
      raise Exception.Create('Measurement timed out');
    after := LiveBlocks;
    done.SetEvent;
    for thread in threads do
    begin
      thread.WaitFor;
      if thread.FatalException <> nil then
        raise Exception.Create(Exception(thread.FatalException).Message);
    end;
    shared.Execute(procedure(ctx: IJSContext)
      begin
        if ctx.GetGlobalProperty('total').AsInteger <> WorkerCount * (16 + 64) then
          raise Exception.Create('Shared context lost an update');
      end);
    Writeln('workers=4 measured_cycles=256 shared_updates=256 live_blocks_before=', before,
      ' live_blocks_after=', after, ' delta=', after - before);
    if after > before then
      raise Exception.Create('Live block count grew');
    Writeln('HEAP CHECK PASSED');
  finally
    start.SetEvent;
    done.SetEvent;
    for thread in threads do thread.Free;
    finished.Free;
    ready.Free;
    done.Free;
    start.Free;
  end;
end;

{$IFDEF LINUX}
procedure RunWithHeapCounter;
var
  manager: TMemoryManagerEx;
begin
  GetMemoryManager(OriginalManager);
  manager := OriginalManager;
  // The Linux RTL reallocates existing blocks here. Allocation and release
  // through ReallocMem are dispatched to GetMem and FreeMem by System.
  manager.GetMem := CountedGetMem;
  manager.AllocMem := CountedAllocMem;
  manager.FreeMem := CountedFreeMem;
  SetMemoryManager(manager);
  try
    Run;
  finally
    SetMemoryManager(OriginalManager);
  end;
end;
{$ENDIF}

begin
  try
    {$IFDEF LINUX}
    RunWithHeapCounter;
    {$ELSE}
    Run;
    {$ENDIF}
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
