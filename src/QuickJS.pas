/// <summary>Reference-counted Delphi interfaces for QuickJS on Windows and Linux x86-64.</summary>
/// <remarks>Managed values retain their context. Contexts retain their runtime.
/// A shared runtime executes JavaScript only inside IJSSharedContext.Execute.</remarks>
unit QuickJS;

interface

uses
  System.SysUtils, QuickJS.Types;

type
  /// <summary>Immutable exception details that remain available after the Delphi exception handler returns.</summary>
  IJSErrorInfo = QuickJS.Types.IJSErrorInfo;
  /// <summary>Base exception for errors reported by the binding. Its Info property retains a diagnostic snapshot.</summary>
  EQuickJS = QuickJS.Types.EQuickJS;
  /// <summary>An uncaught JavaScript exception surfaced by a managed engine call.</summary>
  EQuickJSScript = QuickJS.Types.EQuickJSScript;
  /// <summary>Exception type reserved for fatal QuickJS conditions. The native port handles fatal events through TQJSFatalEvent.</summary>
  EQuickJSFatal = QuickJS.Types.EQuickJSFatal;
  /// <summary>QuickJS value categories reported by IJSValue.Kind, including internal engine tags.</summary>
  TJSValueKind = QuickJS.Types.TJSValueKind;
  /// <summary>Polled during execution. Return True to interrupt the active run.</summary>
  TJSInterruptEvent = QuickJS.Types.TJSInterruptEvent;
  /// <summary>Supplies ES module source for ModuleName. Set Source and return True on success.</summary>
  TJSModuleLoader = QuickJS.Types.TJSModuleLoader;
  /// <summary>Format requested by a module import.</summary>
  TJSModuleKind = QuickJS.Types.TJSModuleKind;
  /// <summary>Supplies text for a module name and requested format.</summary>
  TJSResourceLoader = QuickJS.Types.TJSResourceLoader;
  /// <summary>Receives a console level and the space-separated text of the arguments on the executing thread.</summary>
  TJSConsoleEvent = QuickJS.Types.TJSConsoleEvent;
  /// <summary>Called during context teardown, before the native context is freed. Avoid retaining the owning context.</summary>
  TQJSContextFinalizer = QuickJS.Types.TQJSContextFinalizer;
  /// <summary>Severity passed to the process-wide native log handler.</summary>
  TQJSLogLevel = QuickJS.Types.TQJSLogLevel;
  /// <summary>Receives a native port log message or console output forwarded to the port.</summary>
  TQJSLogEvent = QuickJS.Types.TQJSLogEvent;
  /// <summary>Receives a fatal event. Return False for default termination or True to acknowledge an assertion or abort. For an exit event, Line is the exit code and returning True still terminates the process.</summary>
  TQJSFatalEvent = QuickJS.Types.TQJSFatalEvent;

  IJSValue = interface;
  IJSRuntime = interface;
  IJSContext = interface;
  IJSDebugger = interface;
  IJSDebuggerEx = interface;
  IJSRtti = interface;
  IJSSharedContext = interface;
  IJSFactory = interface;
  IJSPlatform = interface;

  /// <summary>A Delphi function exposed to JavaScript.</summary>
  /// <remarks>The context, receiver and arguments can be retained. Return nil for
  /// undefined. Use the supplied Context to avoid retaining the registering context
  /// through the closure. Unregister callbacks that capture their own heap.</remarks>
  TJSCallback = reference to function(const Context: IJSContext;
    const This: IJSValue; const Args: array of IJSValue): IJSValue;
  /// <summary>Receives a source location on the thread executing JavaScript. Inspect the current frame through Sender during this call.</summary>
  TJSLineEvent = reference to procedure(const Sender: IJSDebugger;
    const FileName: string; Line: Integer; PC: Pointer);

  /// <summary>An executable position in one compilation.</summary>
  TJSDebugPosition = record
    /// <summary>Opaque compilation identifier in this runtime. Zero means unknown.</summary>
    SourceId: UInt64;
    /// <summary>One-based source line. CRLF advances one line. Zero means unknown.</summary>
    Line: Integer;
    /// <summary>One-based UTF-16 column. Tabs count once and a surrogate pair counts twice. Zero means unknown.</summary>
    Column: Integer;
    /// <summary>True if this position is the debugger keyword of a debugger statement.</summary>
    IsDebuggerStatement: Boolean;
  end;

  /// <summary>A copied source map published before executing the compilation.</summary>
  TJSDebugSource = record
    /// <summary>Opaque identifier of this compilation, even if its name repeats.</summary>
    Id: UInt64;
    /// <summary>Source name supplied when compiling or evaluating the script.</summary>
    FileName: string;
    /// <summary>Exact bindable positions, including those of functions that have yet to run.</summary>
    Positions: TArray<TJSDebugPosition>;
  end;

  /// <summary>Reason reported by the precise debugger.</summary>
  TJSDebugStopReason = (
    /// <summary>Reachable position sent to OnPosition for a stepping decision.</summary>
    jdrPosition,
    /// <summary>A debugger statement, which takes precedence over other reasons.</summary>
    jdrDebuggerStatement,
    /// <summary>An exact breakpoint, which takes precedence over a requested step.</summary>
    jdrBreakpoint,
    /// <summary>A stop requested by returning True from OnPosition.</summary>
    jdrStep
  );

  /// <summary>One visit to a position, before its statement executes.</summary>
  TJSDebugStop = record
    /// <summary>Token valid for inspection on the executing thread during this callback pair, until Resume, Abort, or Disable.</summary>
    Id: UInt64;
    /// <summary>The executable source position about to run.</summary>
    Position: TJSDebugPosition;
    /// <summary>The source name supplied at compilation.</summary>
    FileName: string;
    /// <summary>The reason for delivery to OnPosition or OnStop.</summary>
    Reason: TJSDebugStopReason;
  end;

  /// <summary>A copy of one stack frame's metadata at a stop.</summary>
  TJSDebugFrame = record
    /// <summary>Zero-based stack index, including native frames. Zero is the top.</summary>
    Index: Integer;
    /// <summary>Activation identifier stable during this invocation, including recursive calls.</summary>
    Id: UInt64;
    /// <summary>Function name, or empty if unavailable.</summary>
    Name: string;
    /// <summary>Source name, or empty if unavailable.</summary>
    FileName: string;
    /// <summary>Current statement for the top frame and call-site position for a suspended caller.</summary>
    Position: TJSDebugPosition;
    /// <summary>True for a native frame, which cannot evaluate JavaScript expressions.</summary>
    IsNative: Boolean;
  end;

  /// <summary>Receives a copied source map on the compilation thread. Exact breakpoints can be added here before Eval executes the script.</summary>
  TJSDebugSourceEvent = reference to procedure(const Sender: IJSDebuggerEx;
    const Source: TJSDebugSource);
  /// <summary>Receives every visit on the executing thread. Return True to request a step stop at this position.</summary>
  TJSDebugPositionEvent = reference to function(const Sender: IJSDebuggerEx;
    const Stop: TJSDebugStop): Boolean;
  /// <summary>Receives one synchronous stop on the executing thread. Returning continues execution.</summary>
  TJSDebugStopEvent = reference to procedure(const Sender: IJSDebuggerEx;
    const Stop: TJSDebugStop);

  /// <summary>A managed reference to a JavaScript value.</summary>
  IJSValue = interface(IUnknown)
    ['{C1615D4B-F08E-4B9F-B43D-6D95561C9F11}']
    /// <summary>Value kind reported by the engine.</summary>
    function Kind: TJSValueKind;
    /// <summary>Tests the undefined kind.</summary>
    function IsUndefined: Boolean;
    /// <summary>Tests the null kind.</summary>
    function IsNull: Boolean;
    /// <summary>Tests the boolean kind.</summary>
    function IsBoolean: Boolean;
    /// <summary>Accepts JavaScript numeric values including BigInt.</summary>
    function IsNumber: Boolean;
    /// <summary>Tests the string kind.</summary>
    function IsString: Boolean;
    /// <summary>Tests the object kind.</summary>
    function IsObject: Boolean;
    /// <summary>Tests the exception kind.</summary>
    function IsException: Boolean;
    /// <summary>Returns the JavaScript string conversion as Delphi Unicode text.</summary>
    function AsString: string;
    /// <summary>Applies the JavaScript signed 32-bit integer conversion.</summary>
    function AsInteger: Integer;
    /// <summary>Converts the value through JS_ToInt64.</summary>
    function AsInt64: Int64;
    /// <summary>Converts the value through JS_ToFloat64.</summary>
    function AsDouble: Double;
    /// <summary>Applies JavaScript truthiness.</summary>
    function AsBoolean: Boolean;
    /// <summary>Acquires another engine reference to the same value.</summary>
    function Clone: IJSValue;
  end;

  /// <summary>The state of a native JavaScript Promise.</summary>
  TJSPromiseState = (
    /// <summary>Waiting for settlement, possibly through an adopted thenable.</summary>
    psPending,
    /// <summary>The Promise has a fulfillment value.</summary>
    psFulfilled,
    /// <summary>The Promise has a rejection reason.</summary>
    psRejected);

  /// <summary>Progress of a Delphi request to invoke one of the JS resolving functions.</summary>
  TJSDeliveryState = (
    /// <summary>Accepting a first submission.</summary>
    dsPending,
    /// <summary>The owner can now dispatch this request.</summary>
    dsQueued,
    /// <summary>The pump has claimed the request.</summary>
    dsDelivering,
    /// <summary>The engine resolving function returned successfully.</summary>
    dsDelivered,
    /// <summary>Shutdown discarded the request before delivery.</summary>
    dsClosed,
    /// <summary>Dispatch raised an error on the pumping thread.</summary>
    dsFailed);

  /// <summary>Additional view of a native Promise value, obtained through QueryInterface.</summary>
  IJSPromise = interface(IUnknown)
    ['{01B3DA6E-EEA9-49E1-A3AD-2E96FACAD5A4}']
    /// <summary>Reads the native state in the owning execution scope.</summary>
    function State: TJSPromiseState;
    /// <summary>Returns an owned fulfillment value or rejection reason. Returns False and nil while pending.</summary>
    function TryGetSettlement(out Value: IJSValue): Boolean;
  end;

  /// <summary>A thread-safe producer ticket. Retaining the ticket alone allows the context to close.</summary>
  IJSDeferred = interface(IUnknown)
    ['{92E68B19-7E05-43DF-AE63-61FE4025DFE7}']
    /// <summary>Queues a same-runtime JS value from any thread. True means this submission won.</summary>
    function Resolve(const Value: IJSValue): Boolean; overload;
    /// <summary>Queues a Delphi string from any thread. The owner constructs the JS string.</summary>
    function Resolve(const Text: string): Boolean; overload;
    /// <summary>Queues a Delphi integer as a JavaScript Number, subject to binary64 precision.</summary>
    function Resolve(Value: Int64): Boolean; overload;
    /// <summary>Queues a same-runtime value as the rejection reason.</summary>
    function Reject(const Reason: IJSValue): Boolean; overload;
    /// <summary>Queues a string rejection reason from any thread.</summary>
    function Reject(const Reason: string): Boolean; overload;
    /// <summary>Reads delivery progress from any thread, including after context destruction.</summary>
    function State: TJSDeliveryState;
  end;

  /// <summary>Context service for creating and shutting down worker deliveries.</summary>
  IJSPromiseContext = interface(IUnknown)
    ['{37B99783-A563-43FA-8243-1534F7B2CDCD}']
    /// <summary>Returns a worker ticket and a separate managed JS Promise. The Promise retains the context.</summary>
    function NewDeferred(out Promise: IJSValue): IJSDeferred;
    /// <summary>Closes this context's delivery channel in its execution scope. Pending and queued requests become closed.</summary>
    procedure CloseDeliveries;
  end;

  /// <summary>Runtime-wide service for pumping worker deliveries and JavaScript jobs.</summary>
  IJSRuntimeJobs = interface(IUnknown)
    ['{A955E33F-B63E-4DEB-B167-6F0117E20D43}']
    /// <summary>Dispatches at most MaxJobs host requests and JS jobs combined. Zero and nested pumps perform no work.</summary>
    function RunJobs(MaxJobs: Integer): Integer;
    /// <summary>Waits up to TimeoutMs for host work. Returns False at timeout or when all delivery channels have closed.</summary>
    function WaitForDelivery(TimeoutMs: Cardinal): Boolean;
  end;

  /// <summary>Queries runtime work that can be dispatched by the next jobs pump.</summary>
  IJSRuntimeJobState = interface(IUnknown)
    ['{91282456-2AC6-408D-83BD-F485762D2B24}']
    /// <summary>Reports queued JavaScript jobs or worker deliveries without executing any.</summary>
    /// <returns>True when a job or delivery is ready at the instant of the check.</returns>
    /// <remarks>Observe from the runtime execution scope. A producer can enqueue work after the check.</remarks>
    function HasPendingJobs: Boolean;
  end;

  /// <summary>Context service for strict JSON text interchange.</summary>
  IJSJson = interface(IUnknown)
    ['{E45F8F55-8FAA-4D2B-B683-636B93269A75}']
    /// <summary>Parses a JSON document and includes SourceName in syntax diagnostics.</summary>
    function Parse(const Text: string; const SourceName: string = 'input.json'): IJSValue;
    /// <summary>Returns False and empty text for a top-level undefined result. Serialization errors raise EQuickJSScript.</summary>
    function TryStringify(const Value: IJSValue; out Text: string): Boolean;
  end;

  /// <summary>Copies bytes between Delphi and ordinary JavaScript buffers in the context execution scope.</summary>
  IJSBinary = interface(IUnknown)
    ['{37B272F9-6837-4A06-BF43-33036F63427C}']
    /// <summary>Creates an independent Uint8Array holding a copy of Bytes.</summary>
    function NewUint8Array(const Bytes: TBytes): IJSValue;
    /// <summary>Copies an ArrayBuffer or the visible bytes of a Uint8Array. Invalid, detached or out-of-bounds inputs raise EQuickJSScript.</summary>
    function CopyBytes(const Value: IJSValue): TBytes;
  end;

  /// <summary>Context constructors for exact signed and unsigned 64-bit JavaScript BigInts.</summary>
  IJSBigIntFactory = interface(IUnknown)
    ['{82B3FAB2-4C4E-4E94-9AD2-334038D61971}']
    /// <summary>Creates a primitive BigInt for the full signed range.</summary>
    function NewBigInt64(Value: Int64): IJSValue;
    /// <summary>Creates a primitive BigInt for the full unsigned range.</summary>
    function NewBigUInt64(Value: UInt64): IJSValue;
  end;

  /// <summary>Checked conversions available on primitive BigInt values through QueryInterface.</summary>
  IJSBigInt = interface(IUnknown)
    ['{16727403-586A-4D5C-8B20-251505538DCD}']
    /// <summary>Returns False and zero if the BigInt falls outside the signed 64-bit range.</summary>
    function TryGetInt64(out Value: Int64): Boolean;
    /// <summary>Returns False and zero if the BigInt falls outside the unsigned 64-bit range.</summary>
    function TryGetUInt64(out Value: UInt64): Boolean;
  end;

  /// <summary>Optional file-backed DyBase storage for trusted scripts in this context.</summary>
  IJSStorage = interface(IUnknown)
    ['{7F737BF8-9407-4B8D-9F7C-636637D14847}']
    /// <summary>Loads the platform's DyBase library beside the executable and enables import from "storage". Repeated calls are safe.</summary>
    procedure Install;
  end;

  /// <summary>Installs the runtime's attribute-aware ES module loader from this context.</summary>
  IJSModules = interface(IUnknown)
    ['{0A25E21B-4C1C-4DB9-8993-5552B92D33DA}']
    /// <summary>Replaces the current loader. Pass nil to uninstall. The installing context owns the registration.</summary>
    procedure SetResourceLoader(const Loader: TJSResourceLoader);
  end;

  /// <summary>FIFO notifications for Promise rejection transitions observed in this context.</summary>
  IJSRejectionEvents = interface(IUnknown)
    ['{6BF24FC4-DD27-47DD-8F81-84DD136B9D4E}']
    /// <summary>Starts a fresh bounded queue. Zero disables tracking and discards queued events.</summary>
    procedure TrackRejections(Capacity: Integer);
    /// <summary>Reads the oldest observed rejection or late-handler transition and its original reason. False means the queue is empty.</summary>
    function TryReadRejection(out Promise, Reason: IJSValue; out Handled: Boolean): Boolean;
    /// <summary>Counts new transitions dropped while the queue was full since the last TrackRejections call.</summary>
    function DroppedRejections: UInt64;
  end;

  /// <summary>An engine heap and its promise job queue.</summary>
  IJSRuntime = interface(IUnknown)
    ['{0A67969A-2D38-4A3A-9B3E-59DE77448D2D}']
    /// <summary>Creates an isolated global environment on this heap.</summary>
    function NewContext: IJSContext;
    /// <summary>Sets the runtime heap limit in bytes. Zero restores an unlimited budget.</summary>
    procedure SetMemoryLimit(Bytes: NativeUInt);
    /// <summary>Sets the interpreter stack limit in bytes. Zero restores the 256 KiB default.</summary>
    procedure SetMaxStackSize(Bytes: NativeUInt);
    /// <summary>Sets the callback polled by the interpreter.</summary>
    procedure SetInterruptHandler(const Handler: TJSInterruptEvent);
    /// <summary>Collects unreferenced JavaScript cycles.</summary>
    procedure RunGC;
    /// <summary>Drains queued host deliveries and JavaScript jobs and returns their combined count.</summary>
    function RunJobs: Integer;
    /// <summary>Reports whether this runtime is draining jobs.</summary>
    function GetRunningJobs: Boolean;
    /// <summary>Returns the current application interrupt handler.</summary>
    function GetInterruptHandler: TJSInterruptEvent;
    /// <summary>Number of live contexts on this heap.</summary>
    function GetContextCount: Integer;
    /// <summary>Acquires a live context by zero-based index. An invalid index raises EArgumentOutOfRangeException.</summary>
    function GetContext(Index: Integer): IJSContext;
    /// <summary>Application interrupt callback currently installed on this runtime.</summary>
    property InterruptHandler: TJSInterruptEvent read GetInterruptHandler;
    /// <summary>True while the runtime is draining its job queue.</summary>
    property RunningJobs: Boolean read GetRunningJobs;
    /// <summary>Number of live managed contexts on this heap.</summary>
    property ContextCount: Integer read GetContextCount;
    /// <summary>Live managed contexts in creation order, indexed from zero.</summary>
    property Contexts[Index: Integer]: IJSContext read GetContext;
  end;

  /// <summary>A global environment that retains its owning runtime.</summary>
  IJSContext = interface(IUnknown)
    ['{3142295C-A343-47DB-A71E-BB46D6F7C06D}']
    /// <summary>Evaluates source and returns a managed value. Script errors raise EQuickJSScript.</summary>
    /// <param name="Source">JavaScript source text.</param>
    /// <param name="FileName">Source name used in diagnostics and line callbacks.</param>
    /// <param name="Flags">QuickJS evaluation flags. Use global (0) or module (1) mode.
    /// Internal eval modes raise EQuickJS before the source runs.</param>
    function Eval(const Source: string; const FileName: string = 'script.js'; Flags: Integer = 0): IJSValue;
    /// <summary>Evaluates Source as an ES module. FileName identifies the module in diagnostics and imports.</summary>
    function EvalModule(const Source: string; const FileName: string = 'module.mjs'): IJSValue;
    /// <summary>Compiles source for a later EvalCompiled call.</summary>
    /// <remarks>Flags use the same global and module modes as Eval. Compile adds
    /// the engine's compile-only flag and reports syntax errors immediately.</remarks>
    function Compile(const Source, FileName: string; Flags: Integer = 0): IJSValue;
    /// <summary>Executes the result of Compile on the same runtime and returns the managed evaluation result.</summary>
    function EvalCompiled(const Code: IJSValue): IJSValue;
    /// <summary>Returns the global object.</summary>
    function GetGlobal: IJSValue;
    /// <summary>Reads the global property named by the full string, including embedded nulls. A missing property yields undefined.</summary>
    function GetGlobalProperty(const Name: string): IJSValue;
    /// <summary>Stores a shared reference to a value on the same heap.</summary>
    procedure SetGlobalProperty(const Name: string; const Value: IJSValue);
    /// <summary>Assigns a JavaScript string to the named global property. Embedded nulls in either string are preserved.</summary>
    procedure SetGlobalString(const Name, Value: string);
    /// <summary>Returns a managed JavaScript object.</summary>
    function NewObject: IJSValue;
    /// <summary>Returns a managed JavaScript array.</summary>
    function NewArray: IJSValue;
    /// <summary>Returns a managed JavaScript undefined.</summary>
    function Undefined: IJSValue;
    /// <summary>Returns a managed JavaScript null.</summary>
    function Null: IJSValue;
    /// <summary>Creates a managed JavaScript string from Delphi Unicode text, preserving embedded nulls.</summary>
    function NewString(Value: string): IJSValue;
    /// <summary>Creates a JavaScript Number. Use BigInt for exact large integers.</summary>
    function NewInteger(Value: Int64): IJSValue;
    /// <summary>Returns the managed JavaScript Boolean for Value.</summary>
    function NewBoolean(Value: Boolean): IJSValue;
    /// <summary>Creates a JavaScript Number from the IEEE 754 double.</summary>
    function NewDouble(Value: Double): IJSValue;
    /// <summary>Calls Fn with managed arguments. An omitted receiver is undefined.</summary>
    function Call(const Fn: IJSValue; const Args: array of IJSValue; const ThisValue: IJSValue = nil): IJSValue;
    /// <summary>Creates a host function retaining Callback and optional Owner until collection. ArgCount (0..255) sets the JS length property. The callback receives the actual arguments supplied by its caller.</summary>
    function CreateFunction(const Callback: TJSCallback; ArgCount: Integer = 0; const Owner: IInterface = nil): IJSValue;
    /// <summary>Assigns a host function to a global property. Callback receives the actual arguments; ArgCount sets the advertised arity. Owner is retained while the function lives.</summary>
    procedure RegisterFunction(const Name: string; const Callback: TJSCallback; ArgCount: Integer = 0; const Owner: IInterface = nil); overload;
    /// <summary>Assigns a host function to the named property of Parent on the same runtime. The callback receives the receiver as This.</summary>
    procedure RegisterFunction(const Parent: IJSValue; const Name: string; const Callback: TJSCallback; ArgCount: Integer = 0; const Owner: IInterface = nil); overload;
    /// <summary>Number of host functions still retained by JavaScript.</summary>
    function LiveFunctionCount: Integer;
    /// <summary>Installs the global JavaScript console.</summary>
    procedure InstallConsole;
    /// <summary>Replaces the console output handler.</summary>
    procedure OverrideConsole(const Handler: TJSConsoleEvent);
    /// <summary>Installs this context as the runtime-wide module source provider. A later installation on a sibling context supersedes it.</summary>
    procedure SetModuleLoader(const Loader: TJSModuleLoader);
    /// <summary>Runs Handler during teardown. A handler must not retain its own context.</summary>
    procedure AddFinalizer(const Handler: TQJSContextFinalizer);
    /// <summary>Most recent JavaScript error message.</summary>
    function GetLastError: string;
    /// <summary>True during a current script, function call or job.</summary>
    function GetRunning: Boolean;
    /// <summary>Generation of the most recent run.</summary>
    function GetRunId: Integer;
    /// <summary>Generation of the current run, zero when idle.</summary>
    function GetActiveRunId: Integer;
    /// <summary>Acquires the parent runtime.</summary>
    function GetRuntime: IJSRuntime;
    /// <summary>Copies a same-runtime data value to Delphi-owned bytes using the QuickJS object writer. Functions and compiled bytecode are outside this data format.</summary>
    function Serialize(const Value: IJSValue): TBytes;
    /// <summary>Reads QuickJS data produced by Serialize with a compatible engine build. Empty input raises EQuickJS and reader errors raise EQuickJSScript.</summary>
    function Deserialize(const Data: TBytes): IJSValue;
    /// <summary>Parent runtime shared by this context and its siblings.</summary>
    property Runtime: IJSRuntime read GetRuntime;
    /// <summary>Text of the most recent JavaScript exception.</summary>
    property LastError: string read GetLastError;
    /// <summary>True while this context is executing a script, call or promise job.</summary>
    property Running: Boolean read GetRunning;
    /// <summary>Generation number of the most recent outer execution.</summary>
    property RunId: Integer read GetRunId;
    /// <summary>Generation of the executing script, or zero when idle.</summary>
    property ActiveRunId: Integer read GetActiveRunId;
  end;

  /// <summary>Debugger attached to one managed context.</summary>
  IJSDebugger = interface(IUnknown)
    ['{AAD06461-5DC6-4D8A-A41A-A1553ED98BBA}']
    /// <summary>Enables line recording for subsequently compiled code.</summary>
    procedure Enable;
    /// <summary>Suppresses line and statement events until Enable. Calling Disable from OnLine also cancels that visit's automatic breakpoint pause.</summary>
    procedure Disable;
    /// <summary>Removes all breakpoints.</summary>
    procedure ClearBreakpoints;
    /// <summary>Resumes a paused script from any thread.</summary>
    procedure Resume;
    /// <summary>Requests interruption of the active run from any thread.</summary>
    procedure Abort;
    /// <summary>Adds a breakpoint at Line. File names match without case sensitivity. An empty FileName matches any file.</summary>
    procedure AddBreakpoint(const FileName: string; Line: Integer);
    /// <summary>Whether the last executed line matched a breakpoint.</summary>
    function BreakpointHit: Boolean;
    /// <summary>Blocks the calling script thread until Resume, Abort or timeout. Timeout is in milliseconds and defaults to an indefinite wait.</summary>
    procedure Pause(Timeout: Cardinal = $FFFFFFFF);
    /// <summary>Call during a line callback to inspect the current stack.</summary>
    function StackDepth: Integer;
    /// <summary>Returns the current stack as an array of frames.</summary>
    function StackTrace: IJSValue;
    /// <summary>Returns locals for a frame during a line callback.</summary>
    function Locals(StackIndex: Integer = 0): IJSValue;
    /// <summary>Returns closures for a frame during a line callback.</summary>
    function Closures(StackIndex: Integer = 0): IJSValue;
    /// <summary>Context kept alive by this debugger.</summary>
    function GetContext: IJSContext;
    /// <summary>True while line instrumentation is enabled.</summary>
    function GetEnabled: Boolean;
    /// <summary>Source name recorded by the most recent line hook.</summary>
    function GetLastFile: string;
    /// <summary>Source line recorded by the most recent line hook.</summary>
    function GetLastLine: Integer;
    /// <summary>Program counter for the most recent line hook. Inspect only during the callback.</summary>
    function GetLastPC: Pointer;
    /// <summary>Number of instrumented line events observed.</summary>
    function GetHitCount: Integer;
    /// <summary>Thread-safe indication that the script is waiting for Resume.</summary>
    function GetPaused: Boolean;
    /// <summary>Whether a matching breakpoint automatically pauses execution.</summary>
    function GetPauseOnBreakpoint: Boolean;
    /// <summary>Automatic breakpoint timeout in milliseconds. Zero waits indefinitely.</summary>
    function GetPauseTimeout: Cardinal;
    /// <summary>True if the last pause ended because its timeout expired.</summary>
    function GetPausedByTimeout: Boolean;
    /// <summary>Called on the executing thread. Use Sender to inspect the live frame.</summary>
    function GetOnLine: TJSLineEvent;
    /// <summary>Called on the executing thread. Use Sender to inspect the live frame.</summary>
    procedure SetOnLine(const Value: TJSLineEvent);
    /// <summary>Whether a matching breakpoint automatically pauses execution.</summary>
    procedure SetPauseOnBreakpoint(const Value: Boolean);
    /// <summary>Automatic breakpoint timeout in milliseconds. Zero waits indefinitely.</summary>
    procedure SetPauseTimeout(const Value: Cardinal);
    /// <summary>Context kept alive by this debugger.</summary>
    property Context: IJSContext read GetContext;
    /// <summary>True while line instrumentation is enabled.</summary>
    property Enabled: Boolean read GetEnabled;
    /// <summary>Source name recorded by the most recent line hook.</summary>
    property LastFile: string read GetLastFile;
    /// <summary>Source line recorded by the most recent line hook.</summary>
    property LastLine: Integer read GetLastLine;
    /// <summary>Program counter for the most recent line hook. Inspect only during the callback.</summary>
    property LastPC: Pointer read GetLastPC;
    /// <summary>Number of instrumented line events observed.</summary>
    property HitCount: Integer read GetHitCount;
    /// <summary>Thread-safe indication that the script is waiting for Resume.</summary>
    property Paused: Boolean read GetPaused;
    /// <summary>Whether a matching breakpoint automatically pauses execution.</summary>
    property PauseOnBreakpoint: Boolean read GetPauseOnBreakpoint write SetPauseOnBreakpoint;
    /// <summary>Automatic breakpoint timeout in milliseconds. Zero waits indefinitely.</summary>
    property PauseTimeout: Cardinal read GetPauseTimeout write SetPauseTimeout;
    /// <summary>True if the last pause ended because its timeout expired.</summary>
    property PausedByTimeout: Boolean read GetPausedByTimeout;
    /// <summary>Called on the executing thread. Use Sender to inspect the live frame.</summary>
    property OnLine: TJSLineEvent read GetOnLine write SetOnLine;
  end;

  /// <summary>Precise source positions and live-frame inspection. Query via Supports on the factory's IJSDebugger.</summary>
  /// <remarks>Enable the legacy debugger before compiling. Use the context's executing thread for
  /// callbacks and inspection. Returning from a callback continues the same invocation. As with OnLine,
  /// the native callback boundary contains uncaught Delphi exceptions. Handle watch errors within the callback.</remarks>
  IJSDebuggerEx = interface(IUnknown)
    ['{8D3A3ACF-F3F0-48E5-884F-48EFB734E454}']
    /// <summary>Copies the source map previously published to this debugger. Returns False for an unknown SourceId.</summary>
    function TryGetSource(SourceId: UInt64; out Source: TJSDebugSource): Boolean;
    /// <summary>Binds an exact one-based Line and UTF-16 Column in SourceId. Returns False and an empty BoundPosition for missing positions, including whitespace and comments.</summary>
    function AddBreakpoint(SourceId: UInt64; Line, Column: Integer;
      out BoundPosition: TJSDebugPosition): Boolean;
    /// <summary>Removes precise and legacy line breakpoints.</summary>
    procedure ClearBreakpoints;
    /// <summary>Copies the stack with index zero at the top. An expired StopId or a call outside the executing thread raises EQuickJS.</summary>
    function Frames(StopId: UInt64): TArray<TJSDebugFrame>;
    /// <summary>Evaluates Expression in FrameIndex of StopId, including live assignments. The result retains its context. Invalid stops or frames raise EQuickJS, and JavaScript errors raise EQuickJSScript.</summary>
    function EvaluateInFrame(StopId: UInt64; FrameIndex: Integer;
      const Expression: string): IJSValue;
    /// <summary>Gets the callback for successful instrumented compilations.</summary>
    function GetOnSource: TJSDebugSourceEvent;
    /// <summary>Sets the callback for successful instrumented compilations.</summary>
    procedure SetOnSource(const Value: TJSDebugSourceEvent);
    /// <summary>Gets the callback that observes every executable position for stepping.</summary>
    function GetOnPosition: TJSDebugPositionEvent;
    /// <summary>Sets the callback that observes every executable position for stepping.</summary>
    procedure SetOnPosition(const Value: TJSDebugPositionEvent);
    /// <summary>Gets the callback for debugger statements, breakpoints and requested steps.</summary>
    function GetOnStop: TJSDebugStopEvent;
    /// <summary>Sets the callback for debugger statements, breakpoints and requested steps.</summary>
    procedure SetOnStop(const Value: TJSDebugStopEvent);
    /// <summary>Runs before any code from the compilation. The source map is retained for the lifetime of this debugger.</summary>
    property OnSource: TJSDebugSourceEvent read GetOnSource write SetOnSource;
    /// <summary>Runs before OnStop at a visit and may request a step stop. Live frames can be inspected in both callbacks.</summary>
    property OnPosition: TJSDebugPositionEvent read GetOnPosition write SetOnPosition;
    /// <summary>Runs at most once per visit. Priority is debugger statement, exact breakpoint, then step.</summary>
    property OnStop: TJSDebugStopEvent read GetOnStop write SetOnStop;
  end;

  /// <summary>Publishes Delphi objects with extended RTTI.</summary>
  /// <remarks>Call from the context owner or inside shared Execute. The application
  /// owns a borrowed TObject. Passing IUnknown retains its implementing Delphi object.</remarks>
  IJSRtti = interface(IUnknown)
    ['{AABD4712-F2FE-46E5-9C40-A79CB751FD58}']
    /// <summary>Publishes the host instance as a global. The host owns its lifetime.</summary>
    procedure Expose(const Context: IJSContext; Instance: TObject; const Name: string); overload;
    /// <summary>Publishes a Delphi interface and retains its implementation for live JS wrappers and methods.</summary>
    procedure Expose(const Context: IJSContext; const Instance: IUnknown; const Name: string); overload;
    /// <summary>Returns the cached wrapper or creates one.</summary>
    function Build(const Context: IJSContext; Instance: TObject): IJSValue; overload;
    /// <summary>Returns a wrapper that retains the Delphi interface, including when an existing borrowed wrapper is reused.</summary>
    function Build(const Context: IJSContext; const Instance: IUnknown): IJSValue; overload;
    /// <summary>Evicts the cached identity. Existing wrappers and methods still refer to Instance.</summary>
    procedure Release(const Context: IJSContext; Instance: TObject); overload;
    /// <summary>Evicts the cached wrapper for a Delphi interface. Existing JS functions retain their owner.</summary>
    procedure Release(const Context: IJSContext; const Instance: IUnknown); overload;
    /// <summary>Evicts every cached identity in this context.</summary>
    procedure ReleaseAll(const Context: IJSContext);
  end;

  /// <summary>Serializes transactions on one persistent context.</summary>
  /// <remarks>Use the supplied context and its values inside Execute. Their final
  /// references may be released on other threads. Concurrent callers must hold
  /// independent interface references.</remarks>
  IJSSharedContext = interface(IUnknown)
    ['{FE48C353-4C28-4909-BE92-44596B8D8EC0}']
    /// <summary>Serializes a complete operation. Nested calls on the same thread are allowed.</summary>
    procedure Execute(const Work: TProc<IJSContext>);
  end;

  /// <summary>Creates independent managed interfaces; QueryInterface returns only supported views.</summary>
  IJSFactory = interface(IUnknown)
    ['{CA25340B-6E67-4CD5-8423-FFE96E180F62}']
    /// <summary>Creates a runtime for the calling thread.</summary>
    function NewRuntime: IJSRuntime;
    /// <summary>Creates a context with a private runtime.</summary>
    function NewContext: IJSContext;
    /// <summary>Creates a persistent context accessible through Execute.</summary>
    function NewSharedContext: IJSSharedContext;
    /// <summary>Attaches a debugger that keeps its context alive.</summary>
    function NewDebugger(const Context: IJSContext): IJSDebugger;
    /// <summary>Returns the RTTI bridge service.</summary>
    function Rtti: IJSRtti;
    /// <summary>Returns the process-wide port service.</summary>
    function Platform: IJSPlatform;
  end;

  /// <summary>Process-wide native port configuration.</summary>
  IJSPlatform = interface(IUnknown)
    ['{66BE5A8D-776B-4C92-9617-0168DAD9773C}']
    /// <summary>Initializes the native port. Runtime creation also initializes it.</summary>
    function Initialize: Boolean;
    /// <summary>Shuts down the process-wide port. Raises EInvalidOp while a runtime is alive.</summary>
    procedure Finalize;
    /// <summary>Returns the native port version string, including the engine build description.</summary>
    function Version: string;
    /// <summary>Returns the most recent port initialization error.</summary>
    function LastError: string;
    /// <summary>Reports whether the port is initialized.</summary>
    function IsInitialized: Boolean;
    /// <summary>Replaces the process-wide log callback.</summary>
    procedure SetLogHandler(const Handler: TQJSLogEvent);
    /// <summary>Replaces the process-wide fatal callback.</summary>
    procedure SetFatalHandler(const Handler: TQJSFatalEvent);
  end;

const
  /// <summary>A request for ordinary ES module source.</summary>
  mkJavaScript = QuickJS.Types.mkJavaScript;
  /// <summary>A request for a strict JSON module.</summary>
  mkJson = QuickJS.Types.mkJson;
  /// <summary>The JavaScript undefined value.</summary>
  jvUndefined = QuickJS.Types.jvUndefined;
  /// <summary>The JavaScript null value.</summary>
  jvNull = QuickJS.Types.jvNull;
  /// <summary>A JavaScript Boolean.</summary>
  jvBoolean = QuickJS.Types.jvBoolean;
  /// <summary>A JavaScript Number, including integer-tagged numbers.</summary>
  jvNumber = QuickJS.Types.jvNumber;
  /// <summary>A JavaScript string.</summary>
  jvString = QuickJS.Types.jvString;
  /// <summary>A JavaScript Symbol.</summary>
  jvSymbol = QuickJS.Types.jvSymbol;
  /// <summary>A JavaScript object, including arrays and callable objects.</summary>
  jvObject = QuickJS.Types.jvObject;
  /// <summary>An arbitrary-precision JavaScript integer.</summary>
  jvBigInt = QuickJS.Types.jvBigInt;
  /// <summary>Reserved kind for the historical BigFloat extension.</summary>
  jvBigFloat = QuickJS.Types.jvBigFloat;
  /// <summary>Reserved kind for the historical BigDecimal extension.</summary>
  jvBigDecimal = QuickJS.Types.jvBigDecimal;
  /// <summary>The native exception sentinel for a pending engine error.</summary>
  jvException = QuickJS.Types.jvException;
  /// <summary>An internal tag without a public value kind, such as compiled function bytecode.</summary>
  jvInternal = QuickJS.Types.jvInternal;
  /// <summary>Diagnostic output at debug level.</summary>
  llDebug = QuickJS.Types.llDebug;
  /// <summary>Informational output, including console.log.</summary>
  llInfo = QuickJS.Types.llInfo;
  /// <summary>A warning from the port or console.warn.</summary>
  llWarn = QuickJS.Types.llWarn;
  /// <summary>An error from the port or console.error.</summary>
  llError = QuickJS.Types.llError;

/// <summary>Acquires a factory. No explicit initialization or shutdown is required.</summary>
function QuickJSFactory: IJSFactory;

implementation

uses
  System.Classes, System.SyncObjs, System.Generics.Collections,
  {$IFDEF MSWINDOWS}
  Winapi.Windows,
  {$ELSE}
  Posix.Dlfcn, Posix.Limits, Posix.Unistd,
  {$ENDIF}
  QuickJS.Internal.Api,
  QuickJS.Internal.Context, QuickJS.Internal.Platform,
  QuickJS.Internal.Debugger, QuickJS.Internal.Rtti;

type
  // Acquires a temporary strong reference under a native registry's lifetime lock.
  TWeakTarget = class abstract(TInterfacedObject)
  protected
    function PinUnknown: IInterface;
  end;

  TManagedRuntime = class;
  TManagedContext = class;

  TAccessMode = (amCall, amExecute, amCleanup);
  TEngineGuardState = record
  private
    FRuntime: TManagedRuntime;
    FKeep: IInterface;
    FFloat: TQJSFloatingPointScope;
    procedure Enter(Runtime: TManagedRuntime; Mode: TAccessMode; const Keep: IInterface);
    procedure Leave;
  end;

  {$IF CompilerVersion < 34.0}
  // Older compilers finalize interface fields automatically on scope exit.
  TEngineGuardOwner = class(TInterfacedObject)
    State: TEngineGuardState;
    destructor Destroy; override;
  end;
  {$IFEND}

  // A local guard serializes native calls and restores an idle runtime on exit.
  TEngineGuard = record
  private
    {$IF CompilerVersion >= 34.0}
    FState: TEngineGuardState;
    {$ELSE}
    FOwner: IInterface;
    {$IFEND}
  public
    {$IF CompilerVersion >= 34.0}
    class operator Initialize(out Guard: TEngineGuard);
    class operator Finalize(var Guard: TEngineGuard);
    {$IFEND}
    procedure Enter(Runtime: TManagedRuntime; Mode: TAccessMode = amCall;
      const Keep: IInterface = nil);
  end;

  TDelivery = class;
  TDeliveryPort = class(TInterfacedObject)
  private
    FFirst, FLast: TDelivery;
    FReady: TEvent;
    FOpenChannels: Integer;
    procedure Append(Item: TDelivery);
    procedure Unlink(Item: TDelivery);
  public
    constructor Create;
    destructor Destroy; override;
    function DispatchOne: Boolean;
  end;

  // A lazily shared native reference can cross the mailbox without retaining
  // its originating Delphi context. The runtime guard protects its final release.
  TValueLease = class(TInterfacedObject)
    Runtime: TManagedRuntime;
    KeepRuntime: IJSRuntime;
    Raw: JSValue;
    destructor Destroy; override;
  end;

  TDeliveryAction = (daRelease, daResolve, daReject);
  TPayloadKind = (pkText, pkInteger, pkValue);
  TDelivery = class(TInterfacedObject)
    Prev, Next: TDelivery;
    Context: TManagedContext; // valid under the runtime guard until detached
    Status: TJSDeliveryState;
    Action: TDeliveryAction;
    Kind: TPayloadKind;
    Text: string;
    Number: Int64;
    Lease: IInterface;
    Raw: JSValue;
    Functions: array[0..1] of JSValue;
    procedure ClearResources(Ctx: TManagedContext);
    procedure Invoke(Ctx: TManagedContext);
  end;

  TDeferred = class(TInterfacedObject, IJSDeferred)
    Port: TDeliveryPort;
    Item: TDelivery;
    KeepPort, KeepItem: IInterface;
    function Submit(Action: TDeliveryAction; Kind: TPayloadKind;
      const Text: string; Number: Int64; const Value: IJSValue): Boolean;
    destructor Destroy; override;
    function Resolve(const Value: IJSValue): Boolean; overload;
    function Resolve(const Text: string): Boolean; overload;
    function Resolve(Value: Int64): Boolean; overload;
    function Reject(const Reason: IJSValue): Boolean; overload;
    function Reject(const Reason: string): Boolean; overload;
    function State: TJSDeliveryState;
  end;

  TManagedValue = class(TInterfacedObject, IJSValue)
  private
    FCtx: TManagedContext;
    FKeepContext: IJSContext;
    FRaw: TJSValue;
    FLease: IInterface;
    function ShareRaw: IInterface;
    constructor Create(Context: TManagedContext; const Raw: TJSValue);
    destructor Destroy; override;
  public
    function Kind: TJSValueKind;
    function IsUndefined: Boolean;
    function IsNull: Boolean;
    function IsBoolean: Boolean;
    function IsNumber: Boolean;
    function IsString: Boolean;
    function IsObject: Boolean;
    function IsException: Boolean;
    function AsString: string;
    function AsInteger: Integer;
    function AsInt64: Int64;
    function AsDouble: Double;
    function AsBoolean: Boolean;
    function Clone: IJSValue;
  end;

  TManagedBigInt = class(TManagedValue, IJSBigInt)
    function ReadBits(Unsigned: Boolean; out Bits: UInt64): Boolean;
    function TryGetInt64(out Value: Int64): Boolean;
    function TryGetUInt64(out Value: UInt64): Boolean;
  end;

  TRejectionEntry = record
    Promise: JSValue;
    Handled: Boolean;
  end;

  TManagedPromise = class(TManagedValue, IJSPromise)
    function State: TJSPromiseState;
    function TryGetSettlement(out Value: IJSValue): Boolean;
  end;

  TManagedRuntime = class(TInterfacedObject, IJSRuntime, IJSRuntimeJobs, IJSRuntimeJobState)
  private
    FNative: TJSRuntime;
    FNativeOwner: IJSNativeRuntime;
    FContexts: TList<TManagedContext>;
    FTrackingContexts: Integer;
    FPort: TDeliveryPort;
    FKeepPort: IInterface;
    FPumping, FPreferNative: Boolean;
    FOwner: TThreadID;
    FActive: TThreadID;
    FDepth: Integer;
    FShared: Boolean;
    constructor Create(Shared: Boolean);
    destructor Destroy; override;
  public
    function NewContext: IJSContext;
    procedure SetMemoryLimit(Bytes: NativeUInt);
    procedure SetMaxStackSize(Bytes: NativeUInt);
    procedure SetInterruptHandler(const Handler: TJSInterruptEvent);
    procedure RunGC;
    function RunJobs: Integer; overload;
    function RunJobs(MaxJobs: Integer): Integer; overload;
    function WaitForDelivery(TimeoutMs: Cardinal): Boolean;
    function HasPendingJobs: Boolean;
    function GetRunningJobs: Boolean;
    function GetInterruptHandler: TJSInterruptEvent;
    function GetContextCount: Integer;
    function GetContext(Index: Integer): IJSContext;
  end;

  TManagedContext = class(TWeakTarget, IJSContext, IJSPromiseContext, IJSJson,
    IJSBinary, IJSBigIntFactory, IJSModules, IJSRejectionEvents, IJSStorage)
  private
    FNative: TJSContext;
    FNativeOwner: IJSNativeContext;
    FRuntime: TManagedRuntime;
    FKeepRuntime: IJSRuntime;
    FDeliveries: TDictionary<TDelivery, IInterface>;
    FDeliveryClosed, FChannelRegistered: Boolean;
    FRejections: TQueue<TRejectionEntry>;
    FDroppedRejections: UInt64;
    procedure Install;
    procedure ReplaceRejectionQueue(Capacity: Integer);
    procedure TrackRejections(Capacity: Integer);
    function TryReadRejection(out Promise, Reason: IJSValue; out Handled: Boolean): Boolean;
    function DroppedRejections: UInt64;
    procedure SetResourceLoader(const Loader: TJSResourceLoader);
    function NewUint8Array(const Bytes: TBytes): IJSValue;
    function CopyBytes(const Value: IJSValue): TBytes;
    function NewBigInt64(Value: Int64): IJSValue;
    function NewBigUInt64(Value: UInt64): IJSValue;
    function OwnChecked(Raw: JSValue): IJSValue;
    procedure ShutdownDeliveries;
    function NewDeferred(out Promise: IJSValue): IJSDeferred;
    procedure CloseDeliveries;
    function Parse(const Text: string; const SourceName: string): IJSValue;
    function TryStringify(const Value: IJSValue; out Text: string): Boolean;
    constructor Create(Runtime: TManagedRuntime);
    destructor Destroy; override;
    function Pin: IJSContext;
    function Own(const Raw: TJSValue): IJSValue;
    function Unwrap(const Value: IJSValue): TJSValue;
    function Adapt(const Callback: TJSCallback): QuickJS.Internal.Context.TJSCallback;
  public
    function Eval(const Source: string; const FileName: string = 'script.js'; Flags: Integer = 0): IJSValue;
    function EvalModule(const Source: string; const FileName: string = 'module.mjs'): IJSValue;
    function Compile(const Source, FileName: string; Flags: Integer = 0): IJSValue;
    function EvalCompiled(const Code: IJSValue): IJSValue;
    function GetGlobal: IJSValue;
    function GetGlobalProperty(const Name: string): IJSValue;
    procedure SetGlobalProperty(const Name: string; const Value: IJSValue);
    procedure SetGlobalString(const Name, Value: string);
    function NewObject: IJSValue;
    function NewArray: IJSValue;
    function Undefined: IJSValue;
    function Null: IJSValue;
    function NewString(Value: string): IJSValue;
    function NewInteger(Value: Int64): IJSValue;
    function NewBoolean(Value: Boolean): IJSValue;
    function NewDouble(Value: Double): IJSValue;
    function Call(const Fn: IJSValue; const Args: array of IJSValue; const ThisValue: IJSValue = nil): IJSValue;
    function CreateFunction(const Callback: TJSCallback; ArgCount: Integer = 0; const Owner: IInterface = nil): IJSValue;
    procedure RegisterFunction(const Name: string; const Callback: TJSCallback; ArgCount: Integer = 0; const Owner: IInterface = nil); overload;
    procedure RegisterFunction(const Parent: IJSValue; const Name: string; const Callback: TJSCallback; ArgCount: Integer = 0; const Owner: IInterface = nil); overload;
    function LiveFunctionCount: Integer;
    procedure InstallConsole;
    procedure OverrideConsole(const Handler: TJSConsoleEvent);
    procedure SetModuleLoader(const Loader: TJSModuleLoader);
    procedure AddFinalizer(const Handler: TQJSContextFinalizer);
    function GetLastError: string;
    function GetRunning: Boolean;
    function GetRunId: Integer;
    function GetActiveRunId: Integer;
    function GetRuntime: IJSRuntime;
    function Serialize(const Value: IJSValue): TBytes;
    function Deserialize(const Data: TBytes): IJSValue;
  end;

  TManagedDebugger = class(TWeakTarget, IJSDebugger, IJSDebuggerEx)
  private
    FCtx: TManagedContext;
    FKeepContext: IJSContext;
    FNative: TQJSDebugger;
    FNativeOwner: IJSNativeDebugger;
    FOnLine: TJSLineEvent;
    FSources: TDictionary<UInt64, TJSDebugSource>;
    FPositions: TList<TJSDebugPosition>;
    FOnSource: TJSDebugSourceEvent;
    FOnPosition: TJSDebugPositionEvent;
    FOnStop: TJSDebugStopEvent;
    FStopId: UInt64;
    FStopThread: TThreadID;
    FDispatchingPosition: Boolean;
    FCurrentPosition: TJSDebugPosition;
    procedure SourceCompiled(SourceId: UInt64; const FileName: string;
      Points: PJSDebuggerPoint; Count: UInt32);
    procedure PositionReached(SourceId: UInt64; const FileName: string;
      Line, Column: Integer; IsDebuggerStatement: Boolean);
    function MatchesPosition(const Position: TJSDebugPosition): Boolean;
    procedure RequireStop(StopId: UInt64);
    constructor Create(Context: TManagedContext);
    destructor Destroy; override;
  public
    procedure Enable;
    procedure Disable;
    procedure ClearBreakpoints;
    procedure Resume;
    procedure Abort;
    procedure AddBreakpoint(const FileName: string; Line: Integer); overload;
    function AddBreakpoint(SourceId: UInt64; Line, Column: Integer;
      out BoundPosition: TJSDebugPosition): Boolean; overload;
    function TryGetSource(SourceId: UInt64; out Source: TJSDebugSource): Boolean;
    function Frames(StopId: UInt64): TArray<TJSDebugFrame>;
    function EvaluateInFrame(StopId: UInt64; FrameIndex: Integer;
      const Expression: string): IJSValue;
    function GetOnSource: TJSDebugSourceEvent;
    procedure SetOnSource(const Value: TJSDebugSourceEvent);
    function GetOnPosition: TJSDebugPositionEvent;
    procedure SetOnPosition(const Value: TJSDebugPositionEvent);
    function GetOnStop: TJSDebugStopEvent;
    procedure SetOnStop(const Value: TJSDebugStopEvent);
    function BreakpointHit: Boolean;
    procedure Pause(Timeout: Cardinal = $FFFFFFFF);
    function StackDepth: Integer;
    function StackTrace: IJSValue;
    function Locals(StackIndex: Integer = 0): IJSValue;
    function Closures(StackIndex: Integer = 0): IJSValue;
    function GetContext: IJSContext;
    function GetEnabled: Boolean;
    function GetLastFile: string;
    function GetLastLine: Integer;
    function GetLastPC: Pointer;
    function GetHitCount: Integer;
    function GetPaused: Boolean;
    function GetPauseOnBreakpoint: Boolean;
    function GetPauseTimeout: Cardinal;
    function GetPausedByTimeout: Boolean;
    function GetOnLine: TJSLineEvent;
    procedure SetOnLine(const Value: TJSLineEvent);
    procedure SetPauseOnBreakpoint(const Value: Boolean);
    procedure SetPauseTimeout(const Value: Cardinal);
  end;

  TManagedRtti = class(TInterfacedObject, IJSRtti)
  public
    procedure Expose(const Context: IJSContext; Instance: TObject; const Name: string); overload;
    procedure Expose(const Context: IJSContext; const Instance: IUnknown; const Name: string); overload;
    function Build(const Context: IJSContext; Instance: TObject): IJSValue; overload;
    function Build(const Context: IJSContext; const Instance: IUnknown): IJSValue; overload;
    procedure Release(const Context: IJSContext; Instance: TObject); overload;
    procedure Release(const Context: IJSContext; const Instance: IUnknown); overload;
    procedure ReleaseAll(const Context: IJSContext);
  end;

  TManagedSharedContext = class(TInterfacedObject, IJSSharedContext)
  private
    FRuntime: TManagedRuntime;
    FContext: IJSContext;
    constructor Create;
  public
    procedure Execute(const Work: TProc<IJSContext>);
  end;

  TManagedFactory = class(TInterfacedObject, IJSFactory)
  public
    function NewRuntime: IJSRuntime;
    function NewContext: IJSContext;
    function NewSharedContext: IJSSharedContext;
    function NewDebugger(const Context: IJSContext): IJSDebugger;
    function Rtti: IJSRtti;
    function Platform: IJSPlatform;
  end;

  TManagedPlatform = class(TInterfacedObject, IJSPlatform)
  public
    function Initialize: Boolean;
    procedure Finalize;
    function Version: string;
    function LastError: string;
    function IsInitialized: Boolean;
    procedure SetLogHandler(const Handler: TQJSLogEvent);
    procedure SetFatalHandler(const Handler: TQJSFatalEvent);
  end;

procedure TEngineGuardState.Enter(Runtime: TManagedRuntime; Mode: TAccessMode; const Keep: IInterface);
var
  thread: TThreadID;
begin
  thread := QuickJSThreadId;
  if Mode = amCall then
    if (Runtime.FShared and (TInterlocked.CompareExchange(Runtime.FActive, 0, 0) <> thread)) or
       (not Runtime.FShared and (Runtime.FOwner <> thread)) then
      raise EQuickJS.Create('QuickJS call outside its owning thread or shared Execute');
  TMonitor.Enter(Runtime);
  if Runtime.FDepth = 0 then
  begin
    Runtime.FNative.BindThread(thread);
    TInterlocked.Exchange(Runtime.FActive, thread);
  end;
  FKeep := Keep;
  Inc(Runtime.FDepth);
  FRuntime := Runtime;
  if Mode = amExecute then FFloat.EnterHost else FFloat.EnterEngine;
end;

procedure TEngineGuardState.Leave;
var
  rt: TManagedRuntime;
begin
  rt := FRuntime;
  if rt = nil then Exit;
  Dec(rt.FDepth);
  if rt.FDepth = 0 then
  begin
    TInterlocked.Exchange(rt.FActive, 0);
    rt.FNative.BindThread(0);
  end;
  FFloat.Leave;
  TMonitor.Exit(rt);
end;

{$IF CompilerVersion >= 34.0}
class operator TEngineGuard.Initialize(out Guard: TEngineGuard);
begin
  Guard.FState.FRuntime := nil;
end;

class operator TEngineGuard.Finalize(var Guard: TEngineGuard);
begin
  Guard.FState.Leave;
end;
{$ELSE}
destructor TEngineGuardOwner.Destroy;
begin
  State.Leave;
  inherited;
end;
{$IFEND}

procedure TEngineGuard.Enter(Runtime: TManagedRuntime; Mode: TAccessMode; const Keep: IInterface);
{$IF CompilerVersion < 34.0}
var
  Owner: TEngineGuardOwner;
{$IFEND}
begin
  {$IF CompilerVersion >= 34.0}
  FState.Enter(Runtime, Mode, Keep);
  {$ELSE}
  Owner := TEngineGuardOwner.Create;
  FOwner := Owner;
  Owner.State.Enter(Runtime, Mode, Keep);
  {$IFEND}
end;

constructor TManagedRuntime.Create(Shared: Boolean);
var
  fp: TQJSFloatingPointScope;
begin
  inherited Create;
  FOwner := QuickJSThreadId;
  FShared := Shared;
  FPort := TDeliveryPort.Create;
  FKeepPort := FPort;
  FContexts := TList<TManagedContext>.Create;
  fp.EnterEngine;
  try
    FNative := TJSRuntime.Create;
  finally
    fp.Leave;
  end;
  FNativeOwner := FNative;
end;

destructor TManagedRuntime.Destroy;
var
  fp: TQJSFloatingPointScope;
begin
  fp.EnterEngine;
  try
    if FNative <> nil then FNative.BindThread(QuickJSThreadId);
    FNativeOwner := nil;
  finally
    fp.Leave;
  end;
  FContexts.Free;
  inherited;
end;

constructor TManagedContext.Create(Runtime: TManagedRuntime);
begin
  inherited Create;
  FKeepRuntime := Runtime;
  FRuntime := Runtime;
  FNative := Runtime.FNative.NewContext;
  FNativeOwner := FNative;
  FNative.AcquireLifetime := PinUnknown;
  Runtime.FContexts.Add(Self);
  TMonitor.Enter(Runtime.FPort);
  try
    if Runtime.FPort.FOpenChannels = 0 then Runtime.FPort.FReady.ResetEvent;
    Inc(Runtime.FPort.FOpenChannels);
    FChannelRegistered := True;
  finally
    TMonitor.Exit(Runtime.FPort);
  end;
end;

destructor TManagedContext.Destroy;
var
  guard: TEngineGuard;
begin
  if FRuntime <> nil then
  begin
    guard.Enter(FRuntime, amCleanup);
    ShutdownDeliveries;
    FRuntime.FContexts.Remove(Self);
    if FRejections <> nil then ReplaceRejectionQueue(0);
    FNativeOwner := nil;
  end;
  inherited;
end;

// Called only while the runtime monitor protects the non-owning registry.
// Skip an object whose final release already started on another thread.
function TWeakTarget.PinUnknown: IInterface;
var
  count: Integer;
begin
  repeat
    count := TInterlocked.CompareExchange(FRefCount, 0, 0);
    if count <= 0 then Exit(nil);
  until TInterlocked.CompareExchange(FRefCount, count + 1, count) = count;
  Result := Self;
  _Release;
end;

constructor TDeliveryPort.Create;
begin
  inherited;
  FReady := TEvent.Create(nil, True, True, '');
end;

destructor TDeliveryPort.Destroy;
begin
  FReady.Free;
  inherited;
end;

// The runtime monitor may acquire the mailbox monitor. Producers acquire
// only the mailbox. No JS call or native release runs under that monitor.
procedure TDeliveryPort.Append(Item: TDelivery);
begin
  Item.Prev := FLast;
  if FLast = nil then FFirst := Item else FLast.Next := Item;
  FLast := Item;
  Item.Status := dsQueued;
  FReady.SetEvent;
end;

procedure TDeliveryPort.Unlink(Item: TDelivery);
begin
  if Item.Next = nil then FLast := Item.Prev else Item.Next.Prev := Item.Prev;
  if Item.Prev = nil then FFirst := Item.Next else Item.Prev.Next := Item.Next;
  Item.Prev := nil;
  Item.Next := nil;
  if FFirst = nil then FReady.ResetEvent;
end;

function TDeliveryPort.DispatchOne: Boolean;
var
  item: TDelivery;
  keep: IInterface;
  ctx: TManagedContext;
  keepCtx: IJSContext;
  outcome: TJSDeliveryState;
begin
  TMonitor.Enter(Self);
  try
    item := FFirst;
    if item = nil then Exit(False);
    keep := item;
    ctx := item.Context;
    keepCtx := ctx.Pin;
    Unlink(item);
    if keepCtx = nil then
    begin
      // The destructor already owns cleanup and is waiting for the runtime.
      item.Status := dsClosed;
      Exit(True);
    end;
    item.Status := dsDelivering;
  finally
    TMonitor.Exit(Self);
  end;
  ctx.FDeliveries.Remove(item);
  outcome := dsFailed;
  try
    item.Invoke(ctx);
    outcome := dsDelivered;
  finally
    TMonitor.Enter(Self);
    try
      item.Status := outcome;
    finally
      TMonitor.Exit(Self);
    end;
    item.ClearResources(ctx);
  end;
  Result := True;
end;

procedure TDelivery.ClearResources(Ctx: TManagedContext);
begin
  qjs_free_value(Ctx.FNative.Handle, Functions[0]);
  qjs_free_value(Ctx.FNative.Handle, Functions[1]);
  Lease := nil;
  Text := '';
  Context := nil;
end;

procedure TDelivery.Invoke(Ctx: TManagedContext);
var
  arg, returned: TJSValue;
begin
  if Action = daRelease then Exit;
  case Kind of
    pkText: arg := Ctx.FNative.NewString(Text);
    pkInteger: arg := TJSValue.FromInteger(Number);
    pkValue: arg := TJSValue.Wrap(Raw);
  end;
  try
    returned := Ctx.FNative.Call(TJSValue.Wrap(Functions[Ord(Action = daReject)]),
      [arg], TJSValue.Undefined);
    returned.Release(Ctx.FNative);
  finally
    if Kind = pkText then arg.Release(Ctx.FNative);
  end;
end;

function TDeferred.Submit(Action: TDeliveryAction; Kind: TPayloadKind;
  const Text: string; Number: Int64; const Value: IJSValue): Boolean;
var
  v: TManagedValue;
begin
  v := nil;
  if Kind = pkValue then
  begin
    if State <> dsPending then Exit(False);
    if Value = nil then raise EArgumentNilException.Create('Value');
    v := Value as TManagedValue;
    if v.FCtx.FRuntime.FPort <> Port then
      raise EQuickJS.Create('Value belongs to a different QuickJS runtime');
  end;
  TMonitor.Enter(Port);
  try
    if Item.Status <> dsPending then Exit(False);
    if v <> nil then
    begin
      Item.Lease := v.ShareRaw;
      Item.Raw := v.FRaw.Raw;
    end;
    Item.Action := Action;
    Item.Kind := Kind;
    Item.Text := Text;
    Item.Number := Number;
    Port.Append(Item);
    Result := True;
  finally
    TMonitor.Exit(Port);
  end;
end;

function TDeferred.Resolve(const Value: IJSValue): Boolean;
begin
  Result := Submit(daResolve, pkValue, '', 0, Value);
end;

function TDeferred.Resolve(const Text: string): Boolean;
begin
  Result := Submit(daResolve, pkText, Text, 0, nil);
end;

function TDeferred.Resolve(Value: Int64): Boolean;
begin
  Result := Submit(daResolve, pkInteger, '', Value, nil);
end;

function TDeferred.Reject(const Reason: IJSValue): Boolean;
begin
  Result := Submit(daReject, pkValue, '', 0, Reason);
end;

function TDeferred.Reject(const Reason: string): Boolean;
begin
  Result := Submit(daReject, pkText, Reason, 0, nil);
end;

function TDeferred.State: TJSDeliveryState;
begin
  TMonitor.Enter(Port);
  try
    Result := Item.Status;
  finally
    TMonitor.Exit(Port);
  end;
end;

destructor TDeferred.Destroy;
begin
  // Dropping the last unsubmitted ticket schedules cleanup on the owner.
  if Item <> nil then Submit(daRelease, pkInteger, '', 0, nil);
  inherited;
end;

function TManagedValue.ShareRaw: IInterface;
var
  lease: TValueLease;
begin
  // Caller holds this runtime's mailbox lock and a live value interface.
  if FLease = nil then
  begin
    lease := TValueLease.Create;
    lease.KeepRuntime := FCtx.FKeepRuntime;
    lease.Runtime := FCtx.FRuntime;
    lease.Raw := FRaw.Raw;
    FLease := lease;
  end;
  Result := FLease;
end;

destructor TValueLease.Destroy;
var
  guard: TEngineGuard;
begin
  guard.Enter(Runtime, amCleanup, KeepRuntime);
  qjs_free_value_rt(Runtime.FNative.Handle, Raw);
  inherited;
end;

function TManagedContext.NewDeferred(out Promise: IJSValue): IJSDeferred;
var
  guard: TEngineGuard;
  item: TDelivery;
  keep: IInterface;
  ticket: TDeferred;
  raw: TJSValue;
begin
  guard.Enter(FRuntime, amCall, Self);
  if FDeliveryClosed then raise EQuickJS.Create('Promise delivery channel is closed');
  if FDeliveries = nil then FDeliveries := TDictionary<TDelivery,IInterface>.Create;
  item := TDelivery.Create;
  keep := item;
  item.Context := Self;
  raw := TJSValue.Wrap(JS_NewPromiseCapability(FNative.Handle, @item.Functions[0]));
  if raw.IsException then FNative.CheckPending('NewDeferred');
  try
    Promise := Own(raw);
    FDeliveries.Add(item, keep);
    try
      ticket := TDeferred.Create;
      Result := ticket;
      ticket.Port := FRuntime.FPort;
      ticket.KeepPort := ticket.Port;
      ticket.KeepItem := item;
      ticket.Item := item;
    except
      FDeliveries.Remove(item);
      raise;
    end;
  except
    item.ClearResources(Self);
    Promise := nil;
    raise;
  end;
end;

procedure TManagedContext.ShutdownDeliveries;
var
  item: TDelivery;
  port: TDeliveryPort;
  registered: TDictionary<TDelivery,IInterface>;
begin
  if FDeliveryClosed then Exit;
  FDeliveryClosed := True;
  registered := FDeliveries;
  FDeliveries := nil;
  if not FChannelRegistered then Exit;
  port := FRuntime.FPort;
  try
    TMonitor.Enter(port);
    try
      if registered <> nil then
        for item in registered.Keys do
        begin
          if item.Status = dsQueued then port.Unlink(item);
          item.Status := dsClosed;
        end;
      Dec(port.FOpenChannels);
      if port.FOpenChannels = 0 then port.FReady.SetEvent;
    finally
      TMonitor.Exit(port);
    end;
    if registered <> nil then
      for item in registered.Keys do item.ClearResources(Self);
  finally
    registered.Free;
  end;
end;

procedure TManagedContext.CloseDeliveries;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  ShutdownDeliveries;
end;

function TManagedRuntime.HasPendingJobs: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(Self, amCall, Self);
  Result := (JS_IsJobPending(FNative.Handle) <> 0) or WaitForDelivery(0);
end;

function TManagedRuntime.WaitForDelivery(TimeoutMs: Cardinal): Boolean;
var
  started, elapsed: UInt64;
  remaining: Cardinal;
begin
  started := TThread.GetTickCount64;
  remaining := TimeoutMs;
  repeat
    TMonitor.Enter(FPort);
    try
      if FPort.FFirst <> nil then Exit(True);
      if FPort.FOpenChannels = 0 then Exit(False);
    finally
      TMonitor.Exit(FPort);
    end;
    if TimeoutMs <> System.INFINITE then
    begin
      elapsed := TThread.GetTickCount64 - started;
      if elapsed >= TimeoutMs then Exit(False);
      remaining := TimeoutMs - Cardinal(elapsed);
    end;
    // Another consumer may claim the work between the wake and our check.
  until FPort.FReady.WaitFor(remaining) <> wrSignaled;
  Result := False;
end;

function TManagedRuntime.RunJobs(MaxJobs: Integer): Integer;
var
  guard: TEngineGuard;
begin
  guard.Enter(Self, amCall, Self);
  if MaxJobs < 0 then raise EArgumentOutOfRangeException.Create('MaxJobs');
  Result := 0;
  if FPumping then Exit;
  FPumping := True;
  try
    while Result < MaxJobs do
    begin
      if FPreferNative and (FNative.RunJobs(1) <> 0) then
        FPreferNative := False
      else if FPort.DispatchOne then
        FPreferNative := True
      else if FNative.RunJobs(1) = 0 then
        Break
      else
        FPreferNative := False;
      Inc(Result);
    end;
  finally
    FPumping := False;
  end;
end;

function TManagedPromise.State: TJSPromiseState;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall);
  Result := TJSPromiseState(JS_PromiseState(FCtx.FNative.Handle, FRaw.Raw));
end;

function TManagedPromise.TryGetSettlement(out Value: IJSValue): Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall);
  Result := JS_PromiseState(FCtx.FNative.Handle, FRaw.Raw) <> Ord(psPending);
  if Result then Value := FCtx.Own(TJSValue.Wrap(JS_PromiseResult(FCtx.FNative.Handle, FRaw.Raw)))
  else Value := nil;
end;

function TManagedContext.Parse(const Text: string; const SourceName: string): IJSValue;
var
  guard: TEngineGuard;
  data, name: UTF8String;
  raw: TJSValue;
begin
  guard.Enter(FRuntime, amCall, Self);
  data := UTF8String(Text) + #0;
  name := UTF8String(SourceName) + #0;
  raw := TJSValue.Wrap(JS_ParseJSON(FNative.Handle, PAnsiChar(data), Length(data)-1, PAnsiChar(name)));
  if raw.IsException then FNative.CheckPending(SourceName);
  Result := Own(raw);
end;

function TManagedContext.TryStringify(const Value: IJSValue; out Text: string): Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := FNative.Stringify(Unwrap(Value), Text);
end;

function TManagedContext.OwnChecked(Raw: JSValue): IJSValue;
begin
  if qjs_is_exception(Raw) then FNative.CheckPending;
  Result := Own(TJSValue.Wrap(Raw));
end;

function TManagedContext.NewUint8Array(const Bytes: TBytes): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := OwnChecked(JS_NewUint8ArrayCopy(FNative.Handle, Pointer(Bytes), Length(Bytes)));
end;

function TManagedContext.CopyBytes(const Value: IJSValue): TBytes;
var
  guard: TEngineGuard;
  data: PByte;
  size: NativeUInt;
begin
  guard.Enter(FRuntime, amCall, Self);
  if qjs_byte_span(FNative.Handle, Unwrap(Value).Raw, data, size) < 0 then FNative.CheckPending;
  if size > NativeUInt(High(NativeInt)) then raise ERangeError.Create('Buffer exceeds Delphi array limit');
  SetLength(Result, NativeInt(size));
  if size <> 0 then Move(data^, Result[0], NativeInt(size));
end;

function TManagedContext.NewBigInt64(Value: Int64): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := OwnChecked(JS_NewBigInt64(FNative.Handle, Value));
end;

function TManagedContext.NewBigUInt64(Value: UInt64): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := OwnChecked(JS_NewBigUint64(FNative.Handle, Value));
end;

function TManagedBigInt.ReadBits(Unsigned: Boolean; out Bits: UInt64): Boolean;
var
  guard: TEngineGuard;
  status: Integer;
begin
  guard.Enter(FCtx.FRuntime, amCall);
  status := qjs_try_bigint64(FCtx.FNative.Handle, FRaw.Raw, Ord(Unsigned), Bits);
  if status < 0 then FCtx.FNative.CheckPending;
  Result := status <> 0;
end;

function TManagedBigInt.TryGetInt64(out Value: Int64): Boolean;
var
  bits: UInt64;
begin
  Result := ReadBits(False, bits);
  Value := Int64(bits);
end;

function TManagedBigInt.TryGetUInt64(out Value: UInt64): Boolean;
begin
  Result := ReadBits(True, Value);
end;

var
  StorageLoaderLock: TObject;
  StorageLibrary: NativeUInt;

function StorageExport(Module: NativeUInt; Symbol: PAnsiChar): Pointer; cdecl;
begin
  {$IFDEF MSWINDOWS}
  Result := GetProcAddress(Module, Symbol);
  {$ELSE}
  Result := dlsym(Module, Symbol);
  {$ENDIF}
end;

procedure UnloadStorageLibrary(Module: NativeUInt);
begin
  {$IFDEF MSWINDOWS}
  FreeLibrary(Module);
  {$ELSE}
  dlclose(Module);
  {$ENDIF}
end;

{$IFDEF LINUX}
function StorageBackendPath: UTF8String;
var
  buffer: array[0..PATH_MAX - 1] of AnsiChar;
  len: NativeInt;
begin
  // Use the kernel's executable path, preserving the actual path bytes.
  len := readlink('/proc/self/exe', @buffer[0], SizeOf(buffer));
  if (len <= 0) or (len >= SizeOf(buffer)) or (buffer[0] <> '/') then
    raise EQuickJS.Create('Cannot locate the executable directory for QuickJS Storage');
  while buffer[len - 1] <> '/' do
    Dec(len);
  SetString(Result, PAnsiChar(@buffer[0]), len);
  Result := Result + 'libdybase.so';
end;
{$ENDIF}

procedure TManagedContext.Install;
{$IFDEF MSWINDOWS}
const
  LoadLibrarySearchSystem32 = $00000800;
{$ENDIF}
var
  guard: TEngineGuard;
  module: NativeUInt;
  path: string;
  {$IFDEF LINUX}
  pathUtf8: UTF8String;
  {$ENDIF}
begin
  guard.Enter(FRuntime, amCall, Self);
  TMonitor.Enter(StorageLoaderLock);
  try
    if StorageLibrary = 0 then
    begin
      {$IFDEF MSWINDOWS}
      path := ExtractFilePath(ParamStr(0)) + 'dybase.dll';
      module := LoadLibraryEx(PChar(path), 0, LoadLibrarySearchSystem32);
      if module = 0 then RaiseLastOSError;
      {$ELSE}
      pathUtf8 := StorageBackendPath;
      path := UTF8ToString(pathUtf8);
      module := dlopen(PAnsiChar(pathUtf8), RTLD_NOW or RTLD_LOCAL);
      if module = 0 then
        raise EQuickJS.CreateFmt('Cannot load QuickJS Storage backend %s: %s',
          [path, UTF8ToString(dlerror)]);
      {$ENDIF}
      if JS_BindStorageBackend(module, StorageExport) < 0 then
      begin
        UnloadStorageLibrary(module);
        raise EQuickJS.Create('Incompatible QuickJS Storage backend: ' + path);
      end;
      StorageLibrary := module;
    end;
  finally
    TMonitor.Exit(StorageLoaderLock);
  end;
  if JS_InstallStorage(FNative.Handle) < 0 then FNative.CheckPending('storage');
end;

procedure TManagedContext.SetResourceLoader(const Loader: TJSResourceLoader);
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  FNative.SetResourceLoader(Loader);
end;

// The engine calls this while mutating a Promise. Capture only a native
// reference in the preallocated ring. No application callback runs here.
procedure CaptureRejection(ctx: PJSContext; promise, reason: JSValue;
  handled: Integer; opaque: Pointer); cdecl;
var
  rt: TManagedRuntime;
  target: TManagedContext;
  native: Pointer;
  i: Integer;
  entry: TRejectionEntry;
begin
  rt := TManagedRuntime(opaque);
  native := JS_GetContextOpaque(ctx);
  for i := 0 to rt.FContexts.Count - 1 do
  begin
    target := rt.FContexts[i];
    if Pointer(target.FNative) <> native then Continue;
    if target.FRejections = nil then Exit;
    if target.FRejections.Count = target.FRejections.Capacity then
    begin
      if target.FDroppedRejections < High(UInt64) then Inc(target.FDroppedRejections);
      Exit;
    end;
    entry.Promise := qjs_dup_value(ctx, promise);
    entry.Handled := handled <> 0;
    target.FRejections.Enqueue(entry);
    Exit;
  end;
end;

procedure TManagedContext.ReplaceRejectionQueue(Capacity: Integer);
var
  old, queue: TQueue<TRejectionEntry>;
begin
  queue := nil;
  if Capacity > 0 then
  begin
    queue := TQueue<TRejectionEntry>.Create;
    try
      queue.Capacity := Capacity;
    except
      queue.Free;
      raise;
    end;
  end;
  old := FRejections;
  FRejections := queue;
  FDroppedRejections := 0;
  if (old = nil) and (queue <> nil) then
  begin
    Inc(FRuntime.FTrackingContexts);
    if FRuntime.FTrackingContexts = 1 then
      JS_SetHostPromiseRejectionTracker(FRuntime.FNative.Handle, @CaptureRejection, FRuntime);
  end
  else if (old <> nil) and (queue = nil) then
  begin
    Dec(FRuntime.FTrackingContexts);
    if FRuntime.FTrackingContexts = 0 then
      JS_SetHostPromiseRejectionTracker(FRuntime.FNative.Handle, nil, nil);
  end;
  if old <> nil then
  try
    while old.Count > 0 do qjs_free_value(FNative.Handle, old.Dequeue.Promise);
  finally
    old.Free;
  end;
end;

procedure TManagedContext.TrackRejections(Capacity: Integer);
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  if Capacity < 0 then raise EArgumentOutOfRangeException.Create('Capacity');
  ReplaceRejectionQueue(Capacity);
end;

function TManagedContext.TryReadRejection(out Promise, Reason: IJSValue; out Handled: Boolean): Boolean;
var
  guard: TEngineGuard;
  entry: TRejectionEntry;
begin
  guard.Enter(FRuntime, amCall, Self);
  Handled := False;
  Promise := nil;
  Reason := nil;
  if (FRejections = nil) or (FRejections.Count = 0) then Exit(False);
  entry := FRejections.Dequeue;
  Promise := Own(TJSValue.Wrap(entry.Promise));
  Reason := Own(TJSValue.Wrap(JS_PromiseResult(FNative.Handle, entry.Promise)));
  Handled := entry.Handled;
  Result := True;
end;

function TManagedContext.DroppedRejections: UInt64;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall);
  Result := FDroppedRejections;
end;

function TManagedContext.Pin: IJSContext;
var
  keep: IInterface;
begin
  keep := PinUnknown;
  if keep = nil then Exit(nil);
  Result := Self;
end;

function TManagedRuntime.GetContext(Index: Integer): IJSContext;
var
  guard: TEngineGuard;
  ctx: TManagedContext;
begin
  guard.Enter(Self, amCall, Self);
  for ctx in FContexts do
  begin
    if ctx.RefCount <= 0 then Continue;
    if Index = 0 then
    begin
      Result := ctx.Pin;
      if Result <> nil then Exit;
    end
    else
      Dec(Index);
  end;
  raise EArgumentOutOfRangeException.Create('Context index out of range');
end;

function TManagedRuntime.GetContextCount: Integer;
var
  guard: TEngineGuard;
  ctx: TManagedContext;
begin
  guard.Enter(Self, amCall, Self);
  Result := 0;
  for ctx in FContexts do
    if ctx.RefCount > 0 then Inc(Result);
end;

constructor TManagedValue.Create(Context: TManagedContext; const Raw: TJSValue);
begin
  inherited Create;
  FKeepContext := Context;
  FCtx := Context;
  FRaw := Raw;
end;

destructor TManagedValue.Destroy;
var
  guard: TEngineGuard;
begin
  if FCtx <> nil then
  begin
    guard.Enter(FCtx.FRuntime, amCleanup);
    if FLease = nil then FRaw.Release(FCtx.FNative);
    FLease := nil;
  end;
  inherited;
end;

function TManagedContext.Own(const Raw: TJSValue): IJSValue;
var
  value: TJSValue;
begin
  try
    if Raw.IsObject and (JS_PromiseState(FNative.Handle, Raw.Raw) >= 0) then
      Result := TManagedPromise.Create(Self, Raw)
    else if Raw.Kind = jvBigInt then
      Result := TManagedBigInt.Create(Self, Raw)
    else
      Result := TManagedValue.Create(Self, Raw);
  except
    value := Raw;
    value.Release(FNative);
    raise;
  end;
end;

function TManagedContext.Unwrap(const Value: IJSValue): TJSValue;
var
  item: TManagedValue;
begin
  if Value = nil then raise EArgumentNilException.Create('Value');
  item := Value as TManagedValue;
  if item.FCtx.FRuntime <> FRuntime then
    raise EQuickJS.Create('Value belongs to a different QuickJS runtime');
  Result := item.FRaw;
end;

function TManagedContext.Call(const Fn: IJSValue; const Args: array of IJSValue;
  const ThisValue: IJSValue): IJSValue;
var
  guard: TEngineGuard;
  raw: TArray<TJSValue>;
  receiver: TJSValue;
  i: Integer;
begin
  guard.Enter(FRuntime, amCall, Self);
  SetLength(raw, Length(Args));
  for i := 0 to High(Args) do raw[i] := Unwrap(Args[i]);
  if ThisValue = nil then receiver := TJSValue.Undefined
  else receiver := Unwrap(ThisValue);
  Result := Own(FNative.Call(Unwrap(Fn), raw, receiver));
end;

function TManagedContext.Adapt(const Callback: TJSCallback): QuickJS.Internal.Context.TJSCallback;
begin
  if not Assigned(Callback) then raise EArgumentNilException.Create('Callback');
  // Self is borrowed. The internal context invalidates every slot before teardown.
  Result := function(const This: TJSValue; const Args: array of TJSValue): TJSValue
    var
      argsOwned: TArray<IJSValue>;
      returned: IJSValue;
      i: Integer;
    begin
      SetLength(argsOwned, Length(Args));
      for i := 0 to High(Args) do argsOwned[i] := Own(Args[i].Clone(FNative));
      returned := Callback(Self, Own(This.Clone(FNative)), argsOwned);
      if returned = nil then Exit(TJSValue.Undefined);
      Result := Unwrap(returned).Clone(FNative);
    end;
end;

function TManagedContext.Serialize(const Value: IJSValue): TBytes;
var
  guard: TEngineGuard;
  buf: PByte;
  size: NativeUInt;
begin
  guard.Enter(FRuntime, amCall, Self);
  buf := JS_WriteObject(FNative.Handle, @size, Unwrap(Value).Raw, 0);
  if buf = nil then FNative.CheckPending('Serialize');
  try
    if size > NativeUInt(High(NativeInt)) then raise ERangeError.Create('Serialized value too large');
    SetLength(Result, size);
    if size > 0 then Move(buf^, Result[0], size);
  finally
    js_free(FNative.Handle, buf);
  end;
end;

function TManagedContext.Deserialize(const Data: TBytes): IJSValue;
var
  guard: TEngineGuard;
  raw: TJSValue;
begin
  guard.Enter(FRuntime, amCall, Self);
  if Length(Data) = 0 then raise EQuickJS.Create('Empty serialized value');
  raw := TJSValue.Wrap(JS_ReadObject(FNative.Handle, @Data[0], Length(Data), 0));
  if raw.IsException then FNative.CheckPending('Deserialize');
  Result := Own(raw);
end;

constructor TManagedSharedContext.Create;
var
  rt: IJSRuntime;
  guard: TEngineGuard;
begin
  inherited Create;
  FRuntime := TManagedRuntime.Create(True);
  rt := FRuntime;
  guard.Enter(FRuntime, amExecute);
  FContext := rt.NewContext;
end;

procedure TManagedSharedContext.Execute(const Work: TProc<IJSContext>);
var
  guard: TEngineGuard;
begin
  if not Assigned(Work) then raise EArgumentNilException.Create('Work');
  guard.Enter(FRuntime, amExecute, Self);
  Work(FContext);
end;

function RequireContext(const Context: IJSContext): TManagedContext;
begin
  if Context = nil then raise EArgumentNilException.Create('Context');
  Result := Context as TManagedContext;
end;

constructor TManagedDebugger.Create(Context: TManagedContext);
var
  guard: TEngineGuard;
begin
  inherited Create;
  FKeepContext := Context;
  FCtx := Context;
  guard.Enter(Context.FRuntime);
  FSources := TDictionary<UInt64, TJSDebugSource>.Create;
  FPositions := TList<TJSDebugPosition>.Create;
  FNative := TQJSDebugger.Create(Context.FNative);
  FNativeOwner := FNative;
  FNative.AcquireLifetime := PinUnknown;
  FNative.OnLine := procedure(Sender: TObject; const FileName: string; Line: Integer; PC: Pointer)
    var handler: TJSLineEvent; fp: TQJSFloatingPointScope;
    begin
      handler := FOnLine;
      if not Assigned(handler) then Exit;
      fp.EnterHost;
      try
        handler(Self, FileName, Line, PC);
      finally
        fp.Leave;
      end;
    end;
  FNative.OnSource := procedure(SourceId: UInt64; const FileName: string;
    Points: PJSDebuggerPoint; Count: UInt32)
    begin
      SourceCompiled(SourceId, FileName, Points, Count);
    end;
  FNative.OnPosition := procedure(SourceId: UInt64; const FileName: string;
    Line, Column: Integer; IsDebuggerStatement: Boolean)
    begin
      PositionReached(SourceId, FileName, Line, Column, IsDebuggerStatement);
    end;
end;

destructor TManagedDebugger.Destroy;
var
  guard: TEngineGuard;
begin
  if FNative <> nil then
  begin
    guard.Enter(FCtx.FRuntime, amCleanup);
    FNativeOwner := nil;
  end;
  FPositions.Free;
  FSources.Free;
  inherited;
end;

function TManagedFactory.NewDebugger(const Context: IJSContext): IJSDebugger;
begin
  Result := TManagedDebugger.Create(RequireContext(Context));
end;

function QuickJSFactory: IJSFactory;
begin
  Result := TManagedFactory.Create;
end;

procedure TManagedRtti.Expose(const Context: IJSContext; Instance: TObject; const Name: string);
var
  ctx: TManagedContext;
  guard: TEngineGuard;
begin
  ctx := RequireContext(Context);
  guard.Enter(ctx.FRuntime, amCall, Context);
  TQJSRtti.Expose(ctx.FNative, Instance, Name);
end;

procedure TManagedRtti.Expose(const Context: IJSContext; const Instance: IUnknown; const Name: string);
var
  ctx: TManagedContext;
  guard: TEngineGuard;
begin
  ctx := RequireContext(Context);
  guard.Enter(ctx.FRuntime, amCall, Context);
  TQJSRtti.Expose(ctx.FNative, Instance as TObject, Name, Instance);
end;

function TManagedRtti.Build(const Context: IJSContext; Instance: TObject): IJSValue;
var
  ctx: TManagedContext;
  guard: TEngineGuard;
begin
  ctx := RequireContext(Context);
  guard.Enter(ctx.FRuntime, amCall, Context);
  Result := ctx.Own(TQJSRtti.Build(ctx.FNative, Instance));
end;

function TManagedRtti.Build(const Context: IJSContext; const Instance: IUnknown): IJSValue;
var
  ctx: TManagedContext;
  guard: TEngineGuard;
begin
  ctx := RequireContext(Context);
  guard.Enter(ctx.FRuntime, amCall, Context);
  Result := ctx.Own(TQJSRtti.Build(ctx.FNative, Instance as TObject, Instance));
end;

procedure TManagedRtti.Release(const Context: IJSContext; Instance: TObject);
var
  ctx: TManagedContext;
  guard: TEngineGuard;
begin
  ctx := RequireContext(Context);
  guard.Enter(ctx.FRuntime, amCall, Context);
  TQJSRtti.Release(ctx.FNative, Instance);
end;

procedure TManagedRtti.Release(const Context: IJSContext; const Instance: IUnknown);
var
  ctx: TManagedContext;
  guard: TEngineGuard;
begin
  ctx := RequireContext(Context);
  guard.Enter(ctx.FRuntime, amCall, Context);
  TQJSRtti.Release(ctx.FNative, Instance as TObject);
end;

procedure TManagedRtti.ReleaseAll(const Context: IJSContext);
var
  ctx: TManagedContext;
  guard: TEngineGuard;
begin
  ctx := RequireContext(Context);
  guard.Enter(ctx.FRuntime, amCall, Context);
  TQJSRtti.ReleaseAll(ctx.FNative);
end;

function TManagedValue.Kind: TJSValueKind;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.Kind;
end;

function TManagedValue.IsUndefined: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.IsUndefined;
end;

function TManagedValue.IsNull: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.IsNull;
end;

function TManagedValue.IsBoolean: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.IsBoolean;
end;

function TManagedValue.IsNumber: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.IsNumber;
end;

function TManagedValue.IsString: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.IsString;
end;

function TManagedValue.IsObject: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.IsObject;
end;

function TManagedValue.IsException: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.IsException;
end;

function TManagedValue.AsString: string;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.AsString(FCtx.FNative);
end;

function TManagedValue.AsInteger: Integer;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.AsInteger(FCtx.FNative);
end;

function TManagedValue.AsInt64: Int64;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.AsInt64(FCtx.FNative);
end;

function TManagedValue.AsDouble: Double;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.AsDouble(FCtx.FNative);
end;

function TManagedValue.AsBoolean: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FRaw.AsBoolean(FCtx.FNative);
end;

function TManagedValue.Clone: IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FCtx.Own(FRaw.Clone(FCtx.FNative));
end;

function TManagedRuntime.NewContext: IJSContext;
var
  guard: TEngineGuard;
begin
  guard.Enter(Self, amCall, Self);
  Result := TManagedContext.Create(Self);
end;

procedure TManagedRuntime.SetMemoryLimit(Bytes: NativeUInt);
var
  guard: TEngineGuard;
begin
  guard.Enter(Self, amCall, Self);
  FNative.SetMemoryLimit(Bytes);
end;

procedure TManagedRuntime.SetMaxStackSize(Bytes: NativeUInt);
var
  guard: TEngineGuard;
begin
  guard.Enter(Self, amCall, Self);
  FNative.SetMaxStackSize(Bytes);
end;

procedure TManagedRuntime.SetInterruptHandler(const Handler: TJSInterruptEvent);
var
  guard: TEngineGuard;
begin
  guard.Enter(Self, amCall, Self);
  FNative.SetInterruptHandler(Handler);
end;

procedure TManagedRuntime.RunGC;
var
  guard: TEngineGuard;
begin
  guard.Enter(Self, amCall, Self);
  FNative.RunGC;
end;

function TManagedRuntime.RunJobs: Integer;
begin
  Result := RunJobs(MaxInt);
end;

function TManagedRuntime.GetRunningJobs: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(Self, amCall, Self);
  Result := FPumping or FNative.RunningJobs;
end;

function TManagedRuntime.GetInterruptHandler: TJSInterruptEvent;
var
  guard: TEngineGuard;
begin
  guard.Enter(Self, amCall, Self);
  Result := FNative.InterruptHandler;
end;

function TManagedContext.Eval(const Source: string; const FileName: string; Flags: Integer): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.Eval(Source, FileName, Flags));
end;

function TManagedContext.EvalModule(const Source: string; const FileName: string): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.EvalModule(Source, FileName));
end;

function TManagedContext.Compile(const Source, FileName: string; Flags: Integer): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.Compile(Source, FileName, Flags));
end;

function TManagedContext.EvalCompiled(const Code: IJSValue): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.EvalCompiled(Unwrap(Code)));
end;

function TManagedContext.GetGlobal: IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.GetGlobal);
end;

function TManagedContext.GetGlobalProperty(const Name: string): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.GetGlobalProperty(Name));
end;

procedure TManagedContext.SetGlobalProperty(const Name: string; const Value: IJSValue);
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  FNative.SetGlobalProperty(Name, Unwrap(Value));
end;

procedure TManagedContext.SetGlobalString(const Name, Value: string);
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  FNative.SetGlobalString(Name, Value);
end;

function TManagedContext.NewObject: IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.NewObject);
end;

function TManagedContext.NewArray: IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.NewArray);
end;

function TManagedContext.Undefined: IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(TJSValue.Undefined);
end;

function TManagedContext.Null: IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(TJSValue.Null);
end;

function TManagedContext.NewString(Value: string): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.NewString(Value));
end;

function TManagedContext.NewInteger(Value: Int64): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(TJSValue.FromInteger(Value));
end;

function TManagedContext.NewBoolean(Value: Boolean): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(TJSValue.FromBoolean(Value));
end;

function TManagedContext.NewDouble(Value: Double): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(TJSValue.FromDouble(Value));
end;

function TManagedContext.CreateFunction(const Callback: TJSCallback; ArgCount: Integer; const Owner: IInterface): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := Own(FNative.CreateFunction(Adapt(Callback), ArgCount, Owner));
end;

procedure TManagedContext.RegisterFunction(const Name: string; const Callback: TJSCallback; ArgCount: Integer; const Owner: IInterface);
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  FNative.RegisterFunction(Name, Adapt(Callback), ArgCount, Owner);
end;

procedure TManagedContext.RegisterFunction(const Parent: IJSValue; const Name: string; const Callback: TJSCallback; ArgCount: Integer; const Owner: IInterface);
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  FNative.RegisterFunction(Unwrap(Parent), Name, Adapt(Callback), ArgCount, Owner);
end;

function TManagedContext.LiveFunctionCount: Integer;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := FNative.LiveFunctionCount;
end;

procedure TManagedContext.InstallConsole;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  FNative.InstallConsole;
end;

procedure TManagedContext.OverrideConsole(const Handler: TJSConsoleEvent);
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  FNative.OverrideConsole(Handler);
end;

procedure TManagedContext.SetModuleLoader(const Loader: TJSModuleLoader);
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  FNative.SetModuleLoader(Loader);
end;

procedure TManagedContext.AddFinalizer(const Handler: TQJSContextFinalizer);
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  FNative.AddFinalizer(Handler);
end;

function TManagedContext.GetLastError: string;
var
  guard: TEngineGuard;
begin
  guard.Enter(FRuntime, amCall, Self);
  Result := FNative.LastError;
end;

function TManagedContext.GetRunning: Boolean;
begin
  Result := FNative.Running;
end;

function TManagedContext.GetRunId: Integer;
begin
  Result := FNative.RunId;
end;

function TManagedContext.GetActiveRunId: Integer;
begin
  Result := FNative.ActiveRunId;
end;

function TManagedContext.GetRuntime: IJSRuntime;
begin
  Result := FRuntime;
end;

procedure TManagedDebugger.Enable;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FNative.Enable;
end;

procedure TManagedDebugger.Disable;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  TInterlocked.Exchange(FStopThread, 0);
  FNative.Disable;
end;

procedure TManagedDebugger.ClearBreakpoints;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FNative.ClearBreakpoints;
  FPositions.Clear;
end;

procedure TManagedDebugger.Resume;
begin
  TInterlocked.Exchange(FStopThread, 0);
  FNative.Resume;
end;

procedure TManagedDebugger.Abort;
begin
  TInterlocked.Exchange(FStopThread, 0);
  FNative.Abort;
end;

procedure TManagedDebugger.AddBreakpoint(const FileName: string; Line: Integer);
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FNative.AddBreakpoint(FileName, Line);
end;

function TManagedDebugger.MatchesPosition(const Position: TJSDebugPosition): Boolean;
var
  breakpoint: TJSDebugPosition;
begin
  for breakpoint in FPositions do
    if (breakpoint.SourceId = Position.SourceId) and (breakpoint.Line = Position.Line) and
       (breakpoint.Column = Position.Column) then Exit(True);
  Result := False;
end;

function TManagedDebugger.AddBreakpoint(SourceId: UInt64; Line, Column: Integer;
  out BoundPosition: TJSDebugPosition): Boolean;
var
  guard: TEngineGuard;
  source: TJSDebugSource;
  position: TJSDebugPosition;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  BoundPosition := Default(TJSDebugPosition);
  if not FSources.TryGetValue(SourceId, source) then Exit(False);
  for position in source.Positions do
    if (position.Line = Line) and (position.Column = Column) then
    begin
      BoundPosition := position;
      if not MatchesPosition(position) then FPositions.Add(position);
      Exit(True);
    end;
  Result := False;
end;

function TManagedDebugger.TryGetSource(SourceId: UInt64; out Source: TJSDebugSource): Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FSources.TryGetValue(SourceId, Source);
  if Result then
    Source.Positions := Copy(Source.Positions)
  else
    Source := Default(TJSDebugSource);
end;

procedure TManagedDebugger.SourceCompiled(SourceId: UInt64; const FileName: string;
  Points: PJSDebuggerPoint; Count: UInt32);
var
  source: TJSDebugSource;
  i: Integer;
  handler: TJSDebugSourceEvent;
  fp: TQJSFloatingPointScope;
begin
  source.Id := SourceId;
  source.FileName := FileName;
  SetLength(source.Positions, Count);
  for i := 0 to High(source.Positions) do
  begin
    source.Positions[i].SourceId := SourceId;
    source.Positions[i].Line := Points^.Line;
    source.Positions[i].Column := Points^.Column;
    source.Positions[i].IsDebuggerStatement := Points^.Kind = 1;
    Inc(Points);
  end;
  FSources.AddOrSetValue(SourceId, source);
  handler := FOnSource;
  if Assigned(handler) then
  begin
    source.Positions := Copy(source.Positions);
    fp.EnterHost;
    try
      handler(Self, source);
    finally
      fp.Leave;
    end;
  end;
end;

procedure TManagedDebugger.PositionReached(SourceId: UInt64; const FileName: string;
  Line, Column: Integer; IsDebuggerStatement: Boolean);
var
  stop: TJSDebugStop;
  onPosition: TJSDebugPositionEvent;
  onStop: TJSDebugStopEvent;
  step: Boolean;
  fp: TQJSFloatingPointScope;
begin
  if FDispatchingPosition then Exit;
  onPosition := FOnPosition;
  onStop := FOnStop;
  if not (Assigned(onPosition) or Assigned(onStop)) then Exit;

  Inc(FStopId);
  stop.Id := FStopId;
  stop.FileName := FileName;
  stop.Position.SourceId := SourceId;
  stop.Position.Line := Line;
  stop.Position.Column := Column;
  stop.Position.IsDebuggerStatement := IsDebuggerStatement;
  stop.Reason := jdrPosition;
  FCurrentPosition := stop.Position;
  FDispatchingPosition := True;
  TInterlocked.Exchange(FStopThread, QuickJSThreadId);
  try
    step := False;
    if Assigned(onPosition) then
    begin
      fp.EnterHost;
      try
        step := onPosition(Self, stop);
      finally
        fp.Leave;
      end;
    end;
    if not Assigned(onStop) or (TInterlocked.CompareExchange(FStopThread, 0, 0) = 0) then Exit;
    if IsDebuggerStatement then
      stop.Reason := jdrDebuggerStatement
    else if MatchesPosition(stop.Position) then
      stop.Reason := jdrBreakpoint
    else if step then
      stop.Reason := jdrStep
    else
      Exit;
    fp.EnterHost;
    try
      onStop(Self, stop);
    finally
      fp.Leave;
    end;
  finally
    TInterlocked.Exchange(FStopThread, 0);
    FDispatchingPosition := False;
  end;
end;

procedure TManagedDebugger.RequireStop(StopId: UInt64);
begin
  if (TInterlocked.CompareExchange(FStopThread, 0, 0) <> QuickJSThreadId) or
     (StopId = 0) or (StopId <> FStopId) then
    raise EQuickJS.Create('The debugger stop is unavailable on this thread');
end;

function TManagedDebugger.Frames(StopId: UInt64): TArray<TJSDebugFrame>;
var
  guard: TEngineGuard;
  i: Integer;
  frame: TQJSFrame;
begin
  RequireStop(StopId);
  guard.Enter(FCtx.FRuntime, amCall, Self);
  SetLength(Result, FNative.StackDepth);
  for i := 0 to High(Result) do
  begin
    frame := FNative.Frame(i);
    Result[i].Index := i;
    Result[i].Id := frame.Id;
    Result[i].FileName := frame.FileName;
    Result[i].Name := frame.Name;
    Result[i].Position.SourceId := frame.SourceId;
    Result[i].Position.Line := frame.Line;
    Result[i].Position.Column := frame.Column;
    if i = 0 then Result[i].Position := FCurrentPosition;
    Result[i].IsNative := frame.IsNative;
  end;
end;

function TManagedDebugger.EvaluateInFrame(StopId: UInt64; FrameIndex: Integer;
  const Expression: string): IJSValue;
var
  guard: TEngineGuard;
begin
  RequireStop(StopId);
  guard.Enter(FCtx.FRuntime, amCall, Self);
  if (FrameIndex < 0) or (FrameIndex >= FNative.StackDepth) then
    raise EQuickJS.Create('The debugger frame index is out of range');
  if FNative.Frame(FrameIndex).IsNative then
    raise EQuickJS.Create('Cannot evaluate JavaScript in a native debugger frame');
  Result := FCtx.Own(FNative.EvaluateInFrame(FrameIndex, Expression));
end;

function TManagedDebugger.GetOnSource: TJSDebugSourceEvent;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FOnSource;
end;

procedure TManagedDebugger.SetOnSource(const Value: TJSDebugSourceEvent);
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FOnSource := Value;
end;

function TManagedDebugger.GetOnPosition: TJSDebugPositionEvent;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FOnPosition;
end;

procedure TManagedDebugger.SetOnPosition(const Value: TJSDebugPositionEvent);
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FOnPosition := Value;
end;

function TManagedDebugger.GetOnStop: TJSDebugStopEvent;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FOnStop;
end;

procedure TManagedDebugger.SetOnStop(const Value: TJSDebugStopEvent);
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FOnStop := Value;
end;

function TManagedDebugger.BreakpointHit: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.BreakpointHit;
end;

procedure TManagedDebugger.Pause(Timeout: Cardinal);
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FNative.Pause(Timeout);
end;

function TManagedDebugger.StackDepth: Integer;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.StackDepth;
end;

function TManagedDebugger.StackTrace: IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FCtx.Own(FNative.StackTrace);
end;

function TManagedDebugger.Locals(StackIndex: Integer): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FCtx.Own(FNative.Locals(StackIndex));
end;

function TManagedDebugger.Closures(StackIndex: Integer): IJSValue;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FCtx.Own(FNative.Closures(StackIndex));
end;

function TManagedDebugger.GetContext: IJSContext;
begin
  Result := FCtx;
end;

function TManagedDebugger.GetEnabled: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.Enabled;
end;

function TManagedDebugger.GetLastFile: string;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.LastFile;
end;

function TManagedDebugger.GetLastLine: Integer;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.LastLine;
end;

function TManagedDebugger.GetLastPC: Pointer;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.LastPC;
end;

function TManagedDebugger.GetHitCount: Integer;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.HitCount;
end;

function TManagedDebugger.GetPaused: Boolean;
begin
  Result := FNative.Paused;
end;

function TManagedDebugger.GetPauseOnBreakpoint: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.PauseOnBreakpoint;
end;

function TManagedDebugger.GetPauseTimeout: Cardinal;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.PauseTimeout;
end;

function TManagedDebugger.GetPausedByTimeout: Boolean;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FNative.PausedByTimeout;
end;

function TManagedDebugger.GetOnLine: TJSLineEvent;
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  Result := FOnLine;
end;

procedure TManagedDebugger.SetOnLine(const Value: TJSLineEvent);
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FOnLine := Value;
end;

procedure TManagedDebugger.SetPauseOnBreakpoint(const Value: Boolean);
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FNative.PauseOnBreakpoint := Value;
end;

procedure TManagedDebugger.SetPauseTimeout(const Value: Cardinal);
var
  guard: TEngineGuard;
begin
  guard.Enter(FCtx.FRuntime, amCall, Self);
  FNative.PauseTimeout := Value;
end;

function TManagedFactory.NewRuntime: IJSRuntime;
begin
  Result := TManagedRuntime.Create(False);
end;

function TManagedFactory.NewContext: IJSContext;
begin
  Result := NewRuntime.NewContext;
end;

function TManagedFactory.NewSharedContext: IJSSharedContext;
begin
  Result := TManagedSharedContext.Create;
end;

function TManagedFactory.Rtti: IJSRtti;
begin
  Result := TManagedRtti.Create;
end;

function TManagedFactory.Platform: IJSPlatform;
begin
  Result := TManagedPlatform.Create;
end;

function TManagedPlatform.Initialize: Boolean;
begin
  Result := PortInitialize;
end;

procedure TManagedPlatform.Finalize;
begin
  PortFinalize;
end;

function TManagedPlatform.Version: string;
begin
  Result := PortVersion;
end;

function TManagedPlatform.LastError: string;
begin
  Result := PortLastError;
end;

function TManagedPlatform.IsInitialized: Boolean;
begin
  Result := PortIsInitialized;
end;

procedure TManagedPlatform.SetLogHandler(const Handler: TQJSLogEvent);
begin
  SetPortLog(Handler);
end;

procedure TManagedPlatform.SetFatalHandler(const Handler: TQJSFatalEvent);
begin
  SetPortFatal(Handler);
end;

initialization
  StorageLoaderLock := TObject.Create;

finalization
  StorageLoaderLock.Free;
  if StorageLibrary <> 0 then UnloadStorageLibrary(StorageLibrary);

end.
