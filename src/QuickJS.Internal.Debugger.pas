/// <summary>
///   Debugger for the QuickJS engine: per-line hook, breakpoints, stack
///   trace and variable inspection.
/// </summary>
/// <remarks>
///   The vendored engine is built with CONFIG_DEBUGGER.  While the debugger is
///   enabled every compiled script keeps OP_line_num bytecode and calls the
///   handler installed here on each executed line.  Because the bytecode is
///   emitted at compile time, Enable must be called *before* the script is
///   compiled (Eval/Compile) to see its lines.
///
///   The engine does not stop on its own, but the hook runs on the thread that
///   executes the script, so the debugger can block there: a breakpoint with
///   PauseOnBreakpoint, or an explicit Pause call from OnLine, suspends
///   execution until Resume is called from another thread (or the pause times
///   out).  While paused the script is still on the C stack, so
///   StackTrace/Locals/Closures describe the current stop.  Abort requests a
///   one-shot stop at the next interrupt check, which reaches the running
///   script even while it is paused.
///
///   One debugger may be attached to a context at a time.  The debugger
///   detaches itself when the context is destroyed first, so either order of
///   destruction is safe.
/// </remarks>
unit QuickJS.Internal.Debugger;

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  System.SysUtils,
  System.SyncObjs,
  System.Generics.Collections,
  QuickJS.Types,
  QuickJS.Internal.Api,
  QuickJS.Internal.Context;

const
  /// <summary>Pause with this timeout waits for Resume without a limit</summary>
  QJS_WAIT_FOREVER = Cardinal($FFFFFFFF);

type
  /// <summary>called for every executed line while the debugger is enabled</summary>
  TQJSLineEvent = reference to procedure(Sender: TObject;
    const FileName: string; Line: Integer; PC: Pointer);

  /// <summary>A source-line breakpoint matched against line events in a debug-enabled context.</summary>
  TQJSBreakpoint = record
    /// <summary>Case-insensitive source name. An empty name matches every file.</summary>
    FileName: string;
    /// <summary>Source line number matched against the engine line hook.</summary>
    Line: Integer;
  end;

  /// <summary>Native line-hook implementation for a single context. Enables stack inspection and breakpoint pauses.</summary>
  TQJSDebugger = class(TJSContextDebugger)
  private
    FLifetime: TFunc<IInterface>;
    FContext: TJSContext;
    FHandle: PJSContext;
    FEnabled: Boolean;
    FBreakpoints: TList<TQJSBreakpoint>;
    FOnLine: TQJSLineEvent;
    FLastFile: string;
    FLastLine: Integer;
    FLastPC: Pointer;
    FHitCount: Integer;
    FResume: TEvent;
    FPaused: Integer;
    FPauseOnBreakpoint: Boolean;
    FPauseTimeout: Cardinal;
    FPausedByTimeout: Boolean;
    FAbortRunId: Integer;
    function MatchesBreakpoint(const FileName: string; Line: Integer): Boolean;
    function DoLine(const FileName: string; Line: Integer; PC: Pointer): Boolean;
    procedure RequireContext;
    function GetPaused: Boolean;
  protected
    procedure DetachFromContext; override;
  public
    /// <summary>Pins the managed debugger for the duration of a native line callback.</summary>
    property AcquireLifetime: TFunc<IInterface> read FLifetime write FLifetime;
    /// <summary>the debugger attaches to the context and lives until it is freed</summary>
    constructor Create(AContext: TJSContext);
    /// <summary>Detaches this debugger and releases its breakpoints and synchronization event.</summary>
    destructor Destroy; override;
    /// <summary>Enables line information for code compiled subsequently and installs the debugger interrupt callback.</summary>
    procedure Enable;
    /// <summary>Stops collecting line information and removes this debugger’s interrupt callback.</summary>
    procedure Disable;
    /// <summary>Registers a source line. A matching line pauses automatically only when PauseOnBreakpoint is enabled.</summary>
    procedure AddBreakpoint(const FileName: string; Line: Integer);
    /// <summary>removes every breakpoint</summary>
    procedure ClearBreakpoints;
    /// <summary>true when the last line executed matched a breakpoint</summary>
    function BreakpointHit: Boolean;
    /// <summary>stack and variables of the current stop; call from OnLine only</summary>
    function StackDepth: Integer;
    /// <summary>JS array of {file, line, name} frames for the current stop</summary>
    function StackTrace: TJSValue;
    /// <summary>local variables of a frame as a JS object</summary>
    function Locals(StackIndex: Integer = 0): TJSValue;
    /// <summary>closure variables of a frame as a JS object</summary>
    function Closures(StackIndex: Integer = 0): TJSValue;
    /// <summary>blocks the script on the current thread until Resume is called from
    /// another thread (or the timeout expires); call from OnLine</summary>
    procedure Pause(Timeout: Cardinal = QJS_WAIT_FOREVER);
    /// <summary>wakes a paused script; safe to call from another thread</summary>
    procedure Resume;
    /// <summary>asks the running script to stop at the next interrupt check (a paused
    /// script is resumed first); one shot, safe to call from another thread,
    /// and ignored while nothing runs so it cannot hit the next script</summary>
    procedure Abort;
    /// <summary>nil once the context has been destroyed</summary>
    property Context: TJSContext read FContext;
    /// <summary>true between Enable and Disable</summary>
    property Enabled: Boolean read FEnabled;
    /// <summary>called for every executed line while enabled</summary>
    property OnLine: TQJSLineEvent read FOnLine write FOnLine;
    /// <summary>script name of the last executed line</summary>
    property LastFile: string read FLastFile;
    /// <summary>line number of the last executed line</summary>
    property LastLine: Integer read FLastLine;
    /// <summary>bytecode pointer of the last executed line</summary>
    property LastPC: Pointer read FLastPC;
    /// <summary>number of lines executed since the debugger was created</summary>
    property HitCount: Integer read FHitCount;
    /// <summary>true while the script is blocked inside the line hook</summary>
    property Paused: Boolean read GetPaused;
    /// <summary>a breakpoint hit suspends the script until Resume</summary>
    property PauseOnBreakpoint: Boolean read FPauseOnBreakpoint
      write FPauseOnBreakpoint;
    /// <summary>milliseconds a breakpoint pause waits before it resumes by itself;
    /// 0 waits forever</summary>
    property PauseTimeout: Cardinal read FPauseTimeout write FPauseTimeout;
    /// <summary>the last pause ended by timeout instead of Resume</summary>
    property PausedByTimeout: Boolean read FPausedByTimeout;
  end;

implementation

function LineTrampoline(ctx: PJSContext; fileNameAtom: UInt32;
  lineNo: UInt32; pc: PByte): JS_BOOL; cdecl;
var
  host: TJSContext;
  dbg: TQJSDebugger;
  keep: IInterface;
  name: PAnsiChar;
  text: string;
begin
  Result := 0;
  try
    host := TJSContext(JS_GetContextOpaque(ctx));
    if (host = nil) or not (host.Debugger is TQJSDebugger) then
      Exit;
    dbg := TQJSDebugger(host.Debugger);
    if Assigned(dbg.AcquireLifetime) then
    begin
      keep := dbg.AcquireLifetime();
      if keep = nil then Exit;
    end;
    text := '';
    name := JS_AtomToCString(ctx, fileNameAtom);
    if name <> nil then
    try
      text := UTF8ToUnicodeString(RawByteString(name));
    finally
      JS_FreeCString(ctx, name);
    end;
    if dbg.DoLine(text, lineNo, pc) then
      Result := 1;
  except
    // never let a Delphi exception unwind through the C interpreter
    Result := 0;
  end;
end;

constructor TQJSDebugger.Create(AContext: TJSContext);
begin
  inherited Create;
  if AContext = nil then
    raise EQuickJS.Create('TQJSDebugger.Create: context is nil');
  FBreakpoints := TList<TQJSBreakpoint>.Create;
  FResume := TEvent.Create(nil, False, False, '');
  FPauseTimeout := 60000;
  AContext.Debugger := Self;
  FContext := AContext;
  FHandle := AContext.Handle;
  JS_SetBreakpointHandler(FHandle, @LineTrampoline);
  JS_SetDebuggerMode(FHandle, 0);
end;

destructor TQJSDebugger.Destroy;
begin
  DetachFromContext;
  FBreakpoints.Free;
  FResume.Free;
  inherited;
end;

procedure TQJSDebugger.DetachFromContext;
begin
  if FContext = nil then
    Exit;
  if FEnabled then
    FContext.SetDebuggerInterrupt(nil);
  JS_SetDebuggerMode(FHandle, 0);
  JS_SetBreakpointHandler(FHandle, nil);
  FContext.Debugger := nil;
  FContext := nil;
  FHandle := nil;
  FEnabled := False;
end;

procedure TQJSDebugger.RequireContext;
begin
  if FContext = nil then
    raise EQuickJS.Create('TQJSDebugger: the context was destroyed');
end;

procedure TQJSDebugger.Enable;
begin
  RequireContext;
  if FEnabled then
    Exit;
  JS_SetDebuggerMode(FHandle, 1);
  FContext.SetDebuggerInterrupt(
    function: Boolean
    var
      run: Integer;
    begin
      run := FContext.ActiveRunId;
      Result := (run <> 0) and
        (TInterlocked.CompareExchange(FAbortRunId, 0, run) = run);
    end);
  FEnabled := True;
end;

procedure TQJSDebugger.Disable;
begin
  RequireContext;
  JS_SetDebuggerMode(FHandle, 0);
  FContext.SetDebuggerInterrupt(nil);
  TInterlocked.Exchange(FAbortRunId, 0);
  FEnabled := False;
end;

procedure TQJSDebugger.Abort;
var
  run: Integer;
begin
  // a request only belongs to the run that is executing right now: a late
  // call is ignored, and the run id keeps a racing one from hitting the
  // script that starts next
  if FContext = nil then
    Exit;
  run := FContext.ActiveRunId;
  if run = 0 then
    Exit;
  TInterlocked.Exchange(FAbortRunId, run);
  // a paused script holds the interpreter, resume it so the next poll runs
  Resume;
end;

procedure TQJSDebugger.AddBreakpoint(const FileName: string; Line: Integer);
var
  bp: TQJSBreakpoint;
  i: Integer;
begin
  for i := 0 to FBreakpoints.Count - 1 do
    if (FBreakpoints[i].Line = Line) and
       SameText(FBreakpoints[i].FileName, FileName) then
      Exit;
  bp.FileName := FileName;
  bp.Line := Line;
  FBreakpoints.Add(bp);
end;

procedure TQJSDebugger.ClearBreakpoints;
begin
  FBreakpoints.Clear;
end;

function TQJSDebugger.MatchesBreakpoint(const FileName: string;
  Line: Integer): Boolean;
var
  i: Integer;
begin
  for i := 0 to FBreakpoints.Count - 1 do
    if (FBreakpoints[i].Line = Line) and
       ((FBreakpoints[i].FileName = '') or
        SameText(FBreakpoints[i].FileName, FileName)) then
      Exit(True);
  Result := False;
end;

function TQJSDebugger.BreakpointHit: Boolean;
begin
  Result := (FBreakpoints.Count > 0) and MatchesBreakpoint(FLastFile, FLastLine);
end;

function TQJSDebugger.DoLine(const FileName: string; Line: Integer;
  PC: Pointer): Boolean;
begin
  FLastFile := FileName;
  FLastLine := Line;
  FLastPC := PC;
  Inc(FHitCount);
  Result := BreakpointHit;
  if Assigned(FOnLine) then
    FOnLine(Self, FileName, Line, PC);
  if Result and FPauseOnBreakpoint then
    if FPauseTimeout = 0 then
      Pause(QJS_WAIT_FOREVER)
    else
      Pause(FPauseTimeout);
end;

procedure TQJSDebugger.Pause(Timeout: Cardinal);
begin
  if FResume = nil then
    Exit;
  // the resumer waits for Paused, so reset before the flag becomes visible
  FResume.ResetEvent;
  FPausedByTimeout := False;
  TInterlocked.Exchange(FPaused, 1);
  try
    if (FContext <> nil) and (FAbortRunId <> 0) and
       (FAbortRunId = FContext.ActiveRunId) then
      Exit;
    if FResume.WaitFor(Timeout) = wrTimeout then
      FPausedByTimeout := True;
  finally
    TInterlocked.Exchange(FPaused, 0);
  end;
end;

function TQJSDebugger.GetPaused: Boolean;
begin
  Result := TInterlocked.CompareExchange(FPaused, 0, 0) <> 0;
end;

procedure TQJSDebugger.Resume;
begin
  if FResume <> nil then
    FResume.SetEvent;
end;

function TQJSDebugger.StackDepth: Integer;
begin
  RequireContext;
  Result := js_debugger_stack_depth(FHandle);
end;

function TQJSDebugger.StackTrace: TJSValue;
begin
  RequireContext;
  Result := TJSValue.Wrap(js_debugger_build_backtrace(FHandle, FLastPC));
  if Result.IsException then
    FContext.CheckPending('debugger');
end;

function TQJSDebugger.Locals(StackIndex: Integer): TJSValue;
begin
  RequireContext;
  Result := TJSValue.Wrap(js_debugger_local_variables(FHandle, StackIndex));
  if Result.IsException then
    FContext.CheckPending('debugger');
end;

function TQJSDebugger.Closures(StackIndex: Integer): TJSValue;
begin
  RequireContext;
  Result := TJSValue.Wrap(js_debugger_closure_variables(FHandle, StackIndex));
  if Result.IsException then
    FContext.CheckPending('debugger');
end;

end.
