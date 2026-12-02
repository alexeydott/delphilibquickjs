/// <summary>
///   Host layer for the static QuickJS build: memory, clock, time zone,
///   logging, fatal conditions and the C runtime resolver.
/// </summary>
/// <remarks>
///   ports/qjs_port.c is the only C file that talks to the outside world and
///   it does so through the callbacks declared here. The host uses the Delphi
///   RTL and the target operating system.
///
///   The port resolves number formatting, parsing and math functions in the
///   installed C and math libraries at initialization.
/// </remarks>
unit QuickJS.Internal.Platform;

interface

uses
  System.SysUtils,
  System.Classes,
  QuickJS.Types;

type
  {$IFDEF LINUX}
  /// <summary>Storage for the glibc x86-64 floating-point environment and Delphi's thread-local exception mask.</summary>
  TQJSFloatingPointState = record
    /// <summary>Opaque glibc fenv_t, with alignment for the native C ABI.</summary>
    Environment: array[0..3] of UInt64;
    /// <summary>Exception mask maintained separately by the Delphi Linux RTL.</summary>
    ExceptionMask: UInt32;
  end;
  {$ELSE}
  /// <summary>Complete SSE floating-point control and status word.</summary>
  TQJSFloatingPointState = UInt32;
  {$ENDIF}
  /// <summary>Address of the state saved by an active floating-point scope.</summary>
  PQJSFloatingPointState = ^TQJSFloatingPointState;

  /// <summary>Thread-local transition between Delphi and ECMAScript floating-point state. Pair each entry with Leave in finally.</summary>
  TQJSFloatingPointScope = record
  private
    FPreviousHost: PQJSFloatingPointState;
    FSaved: TQJSFloatingPointState;
    FChanged: Boolean;
  public
    /// <summary>Enters IEEE binary64 arithmetic and retains the caller's floating-point state for Delphi callbacks.</summary>
    procedure EnterEngine;
    /// <summary>Restores the calling Delphi thread's floating-point environment for a host callback.</summary>
    procedure EnterHost;
    /// <summary>Restores the environment active immediately before this scope, including its sticky flags.</summary>
    procedure Leave;
  end;

  /// <summary>Allocates size bytes for the engine and returns a suitably aligned pointer. Return nil on failure.</summary>
  TAllocFn = function(opaque: Pointer; size: NativeUInt): Pointer; cdecl;
  /// <summary>Resizes a block from the same allocator and preserves its prefix. On allocation failure return nil and leave the original block valid.</summary>
  TReallocFn = function(opaque, ptr: Pointer; size: NativeUInt): Pointer; cdecl;
  /// <summary>Releases a block obtained from alloc or realloc. No Delphi exception may cross the C callback boundary.</summary>
  TFreeFn = procedure(opaque, ptr: Pointer); cdecl;
  /// <summary>Returns the number of usable payload bytes in a live allocation. The engine may use the entire reported size.</summary>
  TUsableSizeFn = function(opaque, ptr: Pointer): NativeUInt; cdecl;
  /// <summary>Receives a fatal event. For an assertion, fileName and line identify the source. For an exit, line is the exit code and the process terminates even if the callback returns.</summary>
  TFatalFn = procedure(opaque: Pointer; kind: Integer; cond, fileName: PAnsiChar;
    line: Integer); cdecl;
  /// <summary>Receives a native severity code and a borrowed, null-terminated diagnostic message.</summary>
  TLogFn = procedure(opaque: Pointer; level: Integer; text: PAnsiChar); cdecl;
  /// <summary>Returns wall-clock time in microseconds since the Unix epoch (UTC).</summary>
  TNowUsFn = function(opaque: Pointer): Int64; cdecl;
  /// <summary>Returns local time minus UTC in seconds at the supplied Unix timestamp in seconds. Positive values are east of UTC.</summary>
  TTzOffsetFn = function(opaque: Pointer; unix_sec: Int64): Integer; cdecl;
  /// <summary>Resolves a null-terminated C runtime symbol name to a callable address. Return nil if unavailable.</summary>
  TSymbolFn = function(opaque: Pointer; name: PAnsiChar): Pointer; cdecl;

  /// <summary>C ABI callback table copied by qjs_port_init. Field order and native pointer widths must match ports/qjs_port.h.</summary>
  TQJSPortHost = record
    /// <summary>Set to QJS_PORT_ABI_VERSION before installing the table.</summary>
    abi_version: UInt32;
    /// <summary>Caller-owned state passed unchanged as the first argument to each callback. Keep it valid while the table is active.</summary>
    opaque: Pointer;
    /// <summary>Required allocator for engine blocks.</summary>
    alloc: TAllocFn;
    /// <summary>Required resize callback paired with alloc.</summary>
    realloc: TReallocFn;
    /// <summary>Required deallocator paired with alloc and realloc.</summary>
    free: TFreeFn;
    /// <summary>Optional size query. Leave nil to have the C port store the requested size in its own allocation header.</summary>
    usable_size: TUsableSizeFn;
    /// <summary>Optional handler for native assertions, abort and exit events.</summary>
    fatal: TFatalFn;
    /// <summary>Optional diagnostic sink receiving QJS_LOG_* severity values.</summary>
    log: TLogFn;
    /// <summary>Optional Unix clock used by the native gettimeofday implementation.</summary>
    now_us: TNowUsFn;
    /// <summary>Optional historical local-time offset used for JavaScript Date calculations.</summary>
    tz_offset: TTzOffsetFn;
    /// <summary>Optional resolver for functions from the C runtime used by the port.</summary>
    crt_symbol: TSymbolFn;
  end;

  /// <summary>Numeric event kinds shared by ports/qjs_port.h and the Delphi fatal callback.</summary>
  TQJSFatalKind = (
    /// <summary>A native engine assertion failed.</summary>
    fkAssert = 1,
    /// <summary>The engine called abort().</summary>
    fkAbort = 2,
    /// <summary>The engine requested process exit.</summary>
    fkExit = 3
  );

const
  /// <summary>Callback table layout version accepted by this build of the C port.</summary>
  QJS_PORT_ABI_VERSION = 1;
  /// <summary>Native debug severity, corresponding to llDebug.</summary>
  QJS_LOG_DEBUG = 0;
  /// <summary>Native informational severity, corresponding to llInfo.</summary>
  QJS_LOG_INFO = 1;
  /// <summary>Native warning severity, corresponding to llWarn.</summary>
  QJS_LOG_WARN = 2;
  /// <summary>Native error severity, corresponding to llError.</summary>
  QJS_LOG_ERROR = 3;

/// <summary>Returns the native identifier of the calling thread at its platform width.</summary>
function QuickJSThreadId: TThreadID;
/// <summary>Atomically replaces the process-wide Delphi log handler. Pass nil to remove it. An invocation already in progress retains its handler.</summary>
procedure SetPortLog(const Handler: TQJSLogEvent);
/// <summary>Atomically replaces the process-wide Delphi fatal handler. Passing nil restores default fatal-event handling.</summary>
procedure SetPortFatal(const Handler: TQJSFatalEvent);
/// <summary>Returns a retained snapshot of the current Delphi log handler, or nil. Call the handler outside the port lock.</summary>
function PortLog: TQJSLogEvent;
/// <summary>Returns a retained snapshot of the current Delphi fatal handler, or nil if none is installed.</summary>
function PortFatal: TQJSFatalEvent;

/// <summary>Installs the host table and resolves runtime services. Returns True if already initialized or successfully installed, False if the C port rejects the table.</summary>
function PortInitialize: Boolean;
/// <summary>Ensures the port is installed and reserves a runtime slot under the process-wide lock. Raises EInvalidOp if installation fails.</summary>
procedure AcquireRuntimePort;
/// <summary>Releases one reservation after the native runtime is freed. Raises EInvalidOp if no reservation is active. A balanced release leaves the port installed.</summary>
procedure ReleaseRuntimePort;
/// <summary>Shuts down the port and releases the loaded CRT modules. Raises EInvalidOp while any runtime reservation is active.</summary>
procedure PortFinalize;
/// <summary>Returns a Delphi copy of the native port identification string. Available before initialization.</summary>
function PortVersion: string;
/// <summary>Returns a Delphi copy of the most recent native port initialization error. A successful native installation clears it.</summary>
function PortLastError: string;
/// <summary>Reads the installed state under the port lock. Use AcquireRuntimePort when a runtime needs to keep the port installed.</summary>
function PortIsInitialized: Boolean;

implementation

uses
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ELSE}
  Posix.Dlfcn, Posix.Pthread, Posix.SysTime, Posix.Time,
  {$ENDIF}
  QuickJS.Internal.Api;

const
  {$IFDEF MSWINDOWS}
  FILETIME_UNIX_EPOCH = Int64(116444736000000000);
  {$ELSE}
  FE_DFL_ENV = Pointer(NativeInt(-1));
  {$ENDIF}

var
  OnLog: TQJSLogEvent;
  OnFatal: TQJSFatalEvent;
  GHost: TQJSPortHost;
  GInitialized: Boolean;
  GPortLock: TObject;
  GRuntimeCount: Integer;
  {$IFDEF MSWINDOWS}
  GCrtModules: array[0..2] of HMODULE;
  {$ELSE}
  GCrtModules: array[0..1] of HMODULE;
  {$ENDIF}
  GCrtModuleCount: Integer;

// Non-nil only when this thread is executing the engine. Its address belongs
// to the outermost active EnterEngine scope on this thread.
threadvar
  CurrentHostFPState: PQJSFloatingPointState;

function QuickJSThreadId: TThreadID;
begin
  {$IFDEF MSWINDOWS}
  Result := GetCurrentThreadId;
  {$ELSE}
  Result := TThreadID(pthread_self);
  {$ENDIF}
end;

{$IFDEF MSWINDOWS}
procedure LoadThreadMXCSR(Value: PQJSFloatingPointState);
asm
  {$IFDEF CPUX64} LDMXCSR [RCX].DWORD {$ELSE} LDMXCSR [EAX].DWORD {$ENDIF}
end;
{$ELSE}
function fegetenv(Env: Pointer): Integer; cdecl; external 'libm.so' name 'fegetenv';
function fesetenv(Env: Pointer): Integer; cdecl; external 'libm.so' name 'fesetenv';
{$ENDIF}

procedure SaveFPState(out State: TQJSFloatingPointState);
begin
  {$IFDEF MSWINDOWS}
  State := GetMXCSR;
  {$ELSE}
  fegetenv(@State.Environment);
  State.ExceptionMask := FGetExceptMask;
  {$ENDIF}
end;

procedure RestoreFPState(State: PQJSFloatingPointState);
begin
  {$IFDEF MSWINDOWS}
  LoadThreadMXCSR(State);
  {$ELSE}
  fesetenv(@State^.Environment);
  FSetExceptMask(State^.ExceptionMask);
  {$ENDIF}
end;

procedure SetEngineFPState;
{$IFDEF MSWINDOWS}
const
  JSMXCSR: UInt32 = $1F80; // nearest even, gradual underflow, masked exceptions
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  // System.SetMXCSR changes the process-wide DefaultMXCSR.
  LoadThreadMXCSR(@JSMXCSR);
  {$ELSE}
  fesetenv(FE_DFL_ENV);
  FSetExceptMask(femALLEXCEPT);
  {$ENDIF}
end;

procedure TQJSFloatingPointScope.EnterEngine;
begin
  FPreviousHost := CurrentHostFPState;
  FChanged := FPreviousHost = nil;
  if FChanged then
  begin
    SaveFPState(FSaved);
    CurrentHostFPState := @FSaved;
    SetEngineFPState;
  end;
end;

procedure TQJSFloatingPointScope.EnterHost;
begin
  FPreviousHost := CurrentHostFPState;
  // Even Delphi-to-Delphi Work may change rounding inside shared.Execute.
  // Preserve its caller's bits until the entire transaction returns.
  FChanged := True;
  SaveFPState(FSaved);
  if FPreviousHost <> nil then
  begin
    CurrentHostFPState := nil;
    RestoreFPState(FPreviousHost);
  end;
end;

procedure TQJSFloatingPointScope.Leave;
begin
  if FChanged then
  begin
    CurrentHostFPState := FPreviousHost;
    RestoreFPState(@FSaved);
  end;
end;

{ ---------------------------------------------------------------------------
  CRT resolver
  --------------------------------------------------------------------------- }

procedure EnsureCrtModules;
const
  {$IFDEF MSWINDOWS}
  CRT_DLLS: array[0..2] of PWideChar =
    ('ucrtbase.dll', 'msvcrt.dll', 'api-ms-win-crt-stdio-l1-1-0.dll');
  {$ELSE}
  CRT_DLLS: array[0..1] of PAnsiChar = ('libc.so.6', 'libm.so.6');
  {$ENDIF}
var
  i: Integer;
  h: HMODULE;
begin
  if GCrtModuleCount > 0 then
    Exit;
  for i := 0 to High(CRT_DLLS) do
  begin
    {$IFDEF MSWINDOWS}
    h := LoadLibraryW(CRT_DLLS[i]);
    {$ELSE}
    h := dlopen(CRT_DLLS[i], RTLD_NOW or RTLD_LOCAL);
    {$ENDIF}
    if h <> 0 then
    begin
      GCrtModules[GCrtModuleCount] := h;
      Inc(GCrtModuleCount);
    end;
  end;
end;

function CrtLookup(const Name: AnsiString): Pointer;
var
  i: Integer;
  {$IFDEF MSWINDOWS}
  underscored: AnsiString;
  {$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  // Windows CRTs can export the same function with different spellings.
  underscored := '_' + Name;
  {$ENDIF}
  for i := 0 to GCrtModuleCount - 1 do
  begin
    {$IFDEF MSWINDOWS}
    Result := GetProcAddress(GCrtModules[i], PAnsiChar(Name));
    if Result <> nil then
      Exit;
    Result := GetProcAddress(GCrtModules[i], PAnsiChar(underscored));
    {$ELSE}
    Result := dlsym(GCrtModules[i], PAnsiChar(Name));
    {$ENDIF}
    if Result <> nil then
      Exit;
  end;
  Result := nil;
end;

function HostSymbol(opaque: Pointer; name: PAnsiChar): Pointer; cdecl;
begin
  Result := CrtLookup(AnsiString(name));
end;

{ ---------------------------------------------------------------------------
  memory: the Delphi memory manager is the JS heap
  --------------------------------------------------------------------------- }

function HostAlloc(opaque: Pointer; size: NativeUInt): Pointer; cdecl;
begin
  if size = 0 then
    size := 1;
  try
    GetMem(Result, size);
  except
    Result := nil; // out of memory must reach the engine as a null block
  end;
end;

function HostRealloc(opaque, ptr: Pointer; size: NativeUInt): Pointer; cdecl;
begin
  if size = 0 then
  begin
    FreeMem(ptr);
    Result := nil;
    Exit;
  end;
  try
    ReallocMem(ptr, size);
    Result := ptr;
  except
    Result := nil; // the old block stays valid, as realloc promises
  end;
end;

procedure HostFree(opaque, ptr: Pointer); cdecl;
begin
  if ptr = nil then
    Exit;
  try
    FreeMem(ptr);
  except
    // never unwind into C
  end;
end;

{ ---------------------------------------------------------------------------
  diagnostics
  --------------------------------------------------------------------------- }

procedure SetPortLog(const Handler: TQJSLogEvent);
var
  previous: TQJSLogEvent;
begin
  TMonitor.Enter(GPortLock);
  try
    previous := OnLog;
    OnLog := Handler;
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

procedure SetPortFatal(const Handler: TQJSFatalEvent);
var
  previous: TQJSFatalEvent;
begin
  TMonitor.Enter(GPortLock);
  try
    previous := OnFatal;
    OnFatal := Handler;
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

function PortLog: TQJSLogEvent;
begin
  TMonitor.Enter(GPortLock);
  try
    Result := OnLog;
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

function PortFatal: TQJSFatalEvent;
begin
  TMonitor.Enter(GPortLock);
  try
    Result := OnFatal;
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

procedure HostLog(opaque: Pointer; level: Integer; text: PAnsiChar); cdecl;
var
  log: TQJSLogEvent;
  fp: TQJSFloatingPointScope;
begin
  log := PortLog();
  if Assigned(log) then
    try
      fp.EnterHost;
      try
        log(TQJSLogLevel(level), string(AnsiString(text)));
      finally
        fp.Leave;
      end;
    except
      // a failing log handler must never break the engine
    end;
end;

procedure HostFatal(opaque: Pointer; kind: Integer; cond, fileName: PAnsiChar;
  line: Integer); cdecl;
var
  fatal: TQJSFatalEvent;
  log: TQJSLogEvent;
  handled: Boolean;
  text: string;
  fp: TQJSFloatingPointScope;
begin
  text := string(AnsiString(cond));
  handled := False;
  fatal := PortFatal();
  if Assigned(fatal) then
    try
      fp.EnterHost;
      try
        handled := fatal(kind, text, string(AnsiString(fileName)), line);
      finally
        fp.Leave;
      end;
    except
      handled := False;
    end;
  if not handled then
  begin
    log := PortLog();
    if Assigned(log) then
      try
        fp.EnterHost;
        try
          log(llError, Format('QuickJS fatal condition (kind %d): %s at %s:%d',
            [kind, text, string(AnsiString(fileName)), line]));
        finally
          fp.Leave;
        end;
      except
        // the process is about to die: a log handler must not change that
      end;
    // no safe way back into the engine: leave the process
    Halt(255);
  end;
end;

{ ---------------------------------------------------------------------------
  clock
  --------------------------------------------------------------------------- }

{$IFDEF MSWINDOWS}
function HostNowUs(opaque: Pointer): Int64; cdecl;
var
  ft: TFileTime;
  raw: UInt64;
begin
  GetSystemTimeAsFileTime(ft);
  raw := (UInt64(ft.dwHighDateTime) shl 32) or ft.dwLowDateTime;
  Result := Int64((raw - UInt64(FILETIME_UNIX_EPOCH)) div 10);
end;

type
  TLocalTimeEx = function(zone: Pointer; const utcTime: TSystemTime;
    var localTime: TSystemTime): BOOL; stdcall;
var
  LocalTimeEx: TLocalTimeEx;

function HostTzOffset(opaque: Pointer; unix_sec: Int64): Integer; cdecl;
var
  utcFile, localFile: TFileTime;
  utcTime, localTime: TSystemTime;
  ticks, localTicks: Int64;
begin
  Result := 0;
  // Windows SYSTEMTIME covers fewer years than a JavaScript Date.
  if (unix_sec < -11644473600) or
     (unix_sec > (High(Int64) - FILETIME_UNIX_EPOCH) div 10000000) then
    Exit;
  ticks := unix_sec * 10000000 + FILETIME_UNIX_EPOCH;
  Move(ticks, utcFile, SizeOf(utcFile));
  if not FileTimeToSystemTime(utcFile, utcTime) then
    Exit;
  if Assigned(LocalTimeEx) then
  begin
    if not LocalTimeEx(nil, utcTime, localTime) then
      Exit;
  end
  else if not SystemTimeToTzSpecificLocalTime(nil, utcTime, localTime) then
    Exit;
  if SystemTimeToFileTime(localTime, localFile) then
  begin
    Move(localFile, localTicks, SizeOf(localTicks));
    Result := (localTicks - ticks) div 10000000;
  end;
end;
{$ELSE}
function HostNowUs(opaque: Pointer): Int64; cdecl;
var
  tv: timeval;
begin
  if gettimeofday(tv, nil) = 0 then
    Result := Int64(tv.tv_sec) * 1000000 + tv.tv_usec
  else
    Result := 0;
end;

function HostTzOffset(opaque: Pointer; unix_sec: Int64): Integer; cdecl;
var
  seconds: time_t;
  localTime: tm;
begin
  seconds := unix_sec;
  if localtime_r(seconds, localTime) <> nil then
    Result := localTime.tm_gmtoff
  else
    Result := 0;
end;
{$ENDIF}

{ ---------------------------------------------------------------------------
  lifecycle
  --------------------------------------------------------------------------- }

function InitializeLocked: Boolean;
begin
  if GInitialized then
    Exit(True);
  EnsureCrtModules;
  {$IFDEF MSWINDOWS}
  Pointer(@LocalTimeEx) := GetProcAddress(GetModuleHandle(kernel32), 'SystemTimeToTzSpecificLocalTimeEx');
  {$ENDIF}
  FillChar(GHost, SizeOf(GHost), 0);
  GHost.abi_version := QJS_PORT_ABI_VERSION;
  GHost.alloc := HostAlloc;
  GHost.realloc := HostRealloc;
  GHost.free := HostFree;
  GHost.usable_size := nil;
  GHost.fatal := HostFatal;
  GHost.log := HostLog;
  GHost.now_us := HostNowUs;
  GHost.tz_offset := HostTzOffset;
  GHost.crt_symbol := HostSymbol;
  if qjs_port_init(@GHost) <> 0 then
    Exit(False);
  GInitialized := True;
  Result := True;
end;

function PortInitialize: Boolean;
begin
  TMonitor.Enter(GPortLock);
  try
    Result := InitializeLocked;
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

procedure AcquireRuntimePort;
begin
  TMonitor.Enter(GPortLock);
  try
    if not InitializeLocked then
      raise EInvalidOp.Create('Cannot initialize the QuickJS port');
    Inc(GRuntimeCount);
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

procedure ReleaseRuntimePort;
begin
  TMonitor.Enter(GPortLock);
  try
    if GRuntimeCount = 0 then
      raise EInvalidOp.Create('Cannot release the QuickJS port without a runtime reservation');
    Dec(GRuntimeCount);
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

procedure PortFinalize;
begin
  TMonitor.Enter(GPortLock);
  try
    if GRuntimeCount <> 0 then
      raise EInvalidOp.Create('Cannot finalize the QuickJS port while a runtime is alive');
    if GInitialized then
      qjs_port_shutdown;
    GInitialized := False;
    while GCrtModuleCount > 0 do
    begin
      Dec(GCrtModuleCount);
      {$IFDEF MSWINDOWS}
      FreeLibrary(GCrtModules[GCrtModuleCount]);
      {$ELSE}
      dlclose(GCrtModules[GCrtModuleCount]);
      {$ENDIF}
    end;
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

function PortIsInitialized: Boolean;
begin
  TMonitor.Enter(GPortLock);
  try
    Result := GInitialized;
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

function PortVersion: string;
begin
  Result := string(AnsiString(qjs_port_version));
end;

function PortLastError: string;
begin
  TMonitor.Enter(GPortLock);
  try
    Result := string(AnsiString(qjs_port_last_error));
  finally
    TMonitor.Exit(GPortLock);
  end;
end;

initialization
  GPortLock := TObject.Create;
finalization
  if GRuntimeCount = 0 then
    PortFinalize;
  GPortLock.Free;

end.
