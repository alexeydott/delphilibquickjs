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
  /// <summary>Receives a borrowed source map before the script first executes.</summary>
  TQJSSourceEvent = reference to procedure(SourceId: UInt64; const FileName: string;
    Points: PJSDebuggerPoint; Count: UInt32);
  /// <summary>Receives an executable position before the corresponding statement.</summary>
  TQJSPositionEvent = reference to procedure(SourceId: UInt64; const FileName: string;
    Line, Column: Integer; IsDebuggerStatement: Boolean);
  /// <summary>Native data copied from a live frame.</summary>
  TQJSFrame = record
    /// <summary>Activation identifier.</summary>
    Id: UInt64;
    /// <summary>Compilation identifier, or zero if unavailable.</summary>
    SourceId: UInt64;
    /// <summary>Source name, or empty when unavailable.</summary>
    FileName: string;
    /// <summary>Function name, or empty when unavailable.</summary>
    Name: string;
    /// <summary>One-based source line, or zero if unavailable.</summary>
    Line: Integer;
    /// <summary>One-based UTF-16 column, or zero if unavailable.</summary>
    Column: Integer;
    /// <summary>True for native frames.</summary>
    IsNative: Boolean;
  end;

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
    FOnSource: TQJSSourceEvent;
    FOnPosition: TQJSPositionEvent;
    FPositionPC: PByte;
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
    /// <summary>Returns one frame by zero-based index during a position event.</summary>
    function Frame(StackIndex: Integer): TQJSFrame;
    /// <summary>Evaluates expression text in a live JavaScript frame and returns an owned value.</summary>
    function EvaluateInFrame(StackIndex: Integer; const Expression: string): TJSValue;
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
    /// <summary>Called before a debug-enabled compilation first executes.</summary>
    property OnSource: TQJSSourceEvent read FOnSource write FOnSource;
    /// <summary>Called before executing an instrumented statement.</summary>
    property OnPosition: TQJSPositionEvent read FOnPosition write FOnPosition;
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

function AtomText(ctx: PJSContext; atom: UInt32): string;
var
  name: PAnsiChar;
begin
  Result := '';
  if atom = 0 then Exit;
  name := JS_AtomToCString(ctx, atom);
  if name <> nil then
  try
    Result := UTF8ToUnicodeString(RawByteString(name));
  finally
    JS_FreeCString(ctx, name);
  end;
end;

function AcquireDebugger(ctx: PJSContext; out Keep: IInterface): TQJSDebugger;
var
  host: TJSContext;
begin
  Result := nil;
  host := TJSContext(JS_GetContextOpaque(ctx));
  if (host = nil) or not (host.Debugger is TQJSDebugger) then Exit;
  Result := TQJSDebugger(host.Debugger);
  if Assigned(Result.AcquireLifetime) then
  begin
    Keep := Result.AcquireLifetime();
    if Keep = nil then Result := nil;
  end;
end;

function LineTrampoline(ctx: PJSContext; fileNameAtom: UInt32;
  lineNo: UInt32; pc: PByte): JS_BOOL; cdecl;
var
  dbg: TQJSDebugger;
  keep: IInterface;
begin
  Result := 0;
  try
    dbg := AcquireDebugger(ctx, keep);
    if (dbg <> nil) and dbg.DoLine(AtomText(ctx, fileNameAtom), lineNo, pc) then
      Result := 1;
  except
    // never let a Delphi exception unwind through the C interpreter
    Result := 0;
  end;
end;

procedure SourceTrampoline(ctx: PJSContext; SourceId: UInt64;
  FileName: UInt32; Points: PJSDebuggerPoint; Count: UInt32); cdecl;
var
  dbg: TQJSDebugger;
  keep: IInterface;
begin
  try
    dbg := AcquireDebugger(ctx, keep);
    if (dbg <> nil) and Assigned(dbg.FOnSource) then
      dbg.FOnSource(SourceId, AtomText(ctx, FileName), Points, Count);
  except
    // Delphi exceptions cannot unwind C stack frames.
  end;
end;

procedure PositionTrampoline(ctx: PJSContext; SourceId: UInt64;
  FileName, Line, Column, Kind: UInt32; PC: PByte); cdecl;
var
  dbg: TQJSDebugger;
  keep: IInterface;
  previousPC: PByte;
begin
  try
    dbg := AcquireDebugger(ctx, keep);
    if (dbg = nil) or not Assigned(dbg.FOnPosition) then Exit;
    previousPC := dbg.FPositionPC;
    dbg.FPositionPC := PC;
    try
      dbg.FOnPosition(SourceId, AtomText(ctx, FileName), Line, Column, Kind = 1);
    finally
      dbg.FPositionPC := previousPC;
    end;
  except
    // Delphi exceptions cannot unwind C stack frames.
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
  JS_SetDebuggerHandlers(FHandle, @SourceTrampoline, @PositionTrampoline);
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
  JS_SetDebuggerHandlers(FHandle, nil, nil);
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
var
  pc: PByte;
begin
  RequireContext;
  pc := FPositionPC;
  if pc = nil then pc := FLastPC;
  Result := TJSValue.Wrap(js_debugger_build_backtrace(FHandle, pc));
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

function TQJSDebugger.Frame(StackIndex: Integer): TQJSFrame;
var
  fileName, functionName: UInt32;
  isNative: Integer;
begin
  RequireContext;
  if JS_DebuggerGetFrame(FHandle, StackIndex, Result.Id, Result.SourceId,
    fileName, functionName, Result.Line, Result.Column, isNative) <> 0 then
    raise EQuickJS.Create('The debugger frame is unavailable');
  Result.FileName := AtomText(FHandle, fileName);
  Result.Name := AtomText(FHandle, functionName);
  Result.IsNative := isNative <> 0;
end;

function TQJSDebugger.EvaluateInFrame(StackIndex: Integer;
  const Expression: string): TJSValue;
var
  text: UTF8String;
  input: PAnsiChar;
  raw, error, saved: JSValue;
  depth: UInt32;
  uncatchable: Integer;
begin
  RequireContext;
  text := UTF8String(Expression);
  input := PAnsiChar(text);
  if input = nil then input := '';
  if JS_DebuggerEvalInFrame(FHandle, StackIndex, input, Length(text), raw, error) <> 0 then
  begin
    depth := JS_DebuggerPushInspection(FHandle, saved, uncatchable);
    try
      FContext.RaiseScriptException(error, '<watch>');
    finally
      JS_DebuggerPopInspection(FHandle, depth, @saved, uncatchable);
    end;
  end;
  Result := TJSValue.Wrap(raw);
end;

end.
