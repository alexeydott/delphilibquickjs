/// <summary>Shared value kinds, callback signatures and interface-backed error diagnostics.</summary>
unit QuickJS.Types;

interface

uses
  System.SysUtils;

type
  /// <summary>Immutable exception details that remain available after the Delphi exception handler returns.</summary>
  IJSErrorInfo = interface(IUnknown)
    ['{245637E9-26B0-4A2C-A6F5-D2F832659F4D}']
    /// <summary>Returns the original exception message.</summary>
    function GetMessage: string;
    /// <summary>Returns the source name associated with a script exception, otherwise an empty string.</summary>
    function GetScriptName: string;
    /// <summary>Returns the JavaScript stack if present, otherwise an empty string.</summary>
    function GetStack: string;
    /// <summary>Original exception message.</summary>
    property Message: string read GetMessage;
    /// <summary>Source name for a script error, otherwise empty.</summary>
    property ScriptName: string read GetScriptName;
    /// <summary>JavaScript stack trace, when provided by the engine.</summary>
    property Stack: string read GetStack;
  end;

  /// <summary>Base exception for errors reported by the binding. Its Info property retains a diagnostic snapshot.</summary>
  EQuickJS = class(Exception, IUnknown, IJSErrorInfo)
  private
    FInfo: IJSErrorInfo;
    function GetInfo: IJSErrorInfo;
  public
    /// <summary>Returns the same reference-counted snapshot used for IJSErrorInfo queries.</summary>
    property Info: IJSErrorInfo read GetInfo implements IUnknown, IJSErrorInfo;
  end;
  /// <summary>An uncaught JavaScript exception surfaced by a managed engine call.</summary>
  EQuickJSScript = class(EQuickJS)
  private
    FScriptName: string;
    FStack: string;
  public
    /// <summary>Creates a script exception with the supplied message, source name and stack.</summary>
    constructor CreateScript(const Message, ScriptName, Stack: string);
    /// <summary>Source name recorded when the script exception was raised.</summary>
    property ScriptName: string read FScriptName;
    /// <summary>JavaScript stack recorded at the error site, when available.</summary>
    property Stack: string read FStack;
  end;
  /// <summary>Exception type reserved for fatal QuickJS conditions. The native port handles fatal events through TQJSFatalEvent.</summary>
  EQuickJSFatal = class(EQuickJS);

  /// <summary>QuickJS value categories reported by IJSValue.Kind, including internal engine tags.</summary>
  TJSValueKind = (
    /// <summary>The JavaScript undefined value.</summary>
    jvUndefined,
    /// <summary>The JavaScript null value.</summary>
    jvNull,
    /// <summary>A JavaScript Boolean.</summary>
    jvBoolean,
    /// <summary>A JavaScript Number, including integer-tagged numbers.</summary>
    jvNumber,
    /// <summary>A JavaScript string.</summary>
    jvString,
    /// <summary>A JavaScript Symbol.</summary>
    jvSymbol,
    /// <summary>A JavaScript object, including arrays and callable objects.</summary>
    jvObject,
    /// <summary>An arbitrary-precision JavaScript integer.</summary>
    jvBigInt,
    /// <summary>Reserved kind for the historical BigFloat extension.</summary>
    jvBigFloat,
    /// <summary>Reserved kind for the historical BigDecimal extension.</summary>
    jvBigDecimal,
    /// <summary>The native exception sentinel for a pending engine error.</summary>
    jvException,
    /// <summary>An internal tag without a public value kind, such as compiled function bytecode.</summary>
    jvInternal
  );

  /// <summary>Receives a console level and the space-separated text of the arguments on the executing thread.</summary>
  TJSConsoleEvent = reference to procedure(const Level, Text: string);
  /// <summary>Supplies ES module source for ModuleName. Set Source and return True on success.</summary>
  TJSModuleLoader = reference to function(const ModuleName: string;
    out Source: string): Boolean;
  /// <summary>The format requested by an ES module import.</summary>
  TJSModuleKind = (
    /// <summary>ECMAScript source requested without an import type.</summary>
    mkJavaScript,
    /// <summary>A strict JSON document requested with type "json".</summary>
    mkJson
  );
  /// <summary>Supplies source for a matching module name and format. Return False to refuse the request.</summary>
  TJSResourceLoader = reference to function(const ModuleName: string; Kind: TJSModuleKind;
    out Source: string): Boolean;
  /// <summary>Polled during execution. Return True to interrupt the active run.</summary>
  TJSInterruptEvent = reference to function: Boolean;
  /// <summary>Called during context teardown, before the native context is freed. Avoid retaining the owning context.</summary>
  TQJSContextFinalizer = reference to procedure;

  /// <summary>Severity passed to the process-wide native log handler.</summary>
  TQJSLogLevel = (
    /// <summary>Diagnostic output at debug level.</summary>
    llDebug,
    /// <summary>Informational output, including console.log.</summary>
    llInfo,
    /// <summary>A warning from the port or console.warn.</summary>
    llWarn,
    /// <summary>An error from the port or console.error.</summary>
    llError
  );

  /// <summary>Receives a native port log message or console output forwarded to the port.</summary>
  TQJSLogEvent = reference to procedure(Level: TQJSLogLevel; const Text: string);
  /// <summary>Receives a fatal event. Return False for default termination or True to acknowledge an assertion or abort. For an exit event, Line is the exit code and returning True still terminates the process.</summary>
  TQJSFatalEvent = reference to function(Kind: Integer; const Condition,
    FileName: string; Line: Integer): Boolean;

implementation

type
  TJSErrorInfo = class(TInterfacedObject, IJSErrorInfo)
  private
    FMessage, FScriptName, FStack: string;
  public
    constructor Create(Error: EQuickJS);
    function GetMessage: string;
    function GetScriptName: string;
    function GetStack: string;
  end;

constructor TJSErrorInfo.Create(Error: EQuickJS);
begin
  inherited Create;
  FMessage := Error.Message;
  if Error is EQuickJSScript then
  begin
    FScriptName := EQuickJSScript(Error).ScriptName;
    FStack := EQuickJSScript(Error).Stack;
  end;
end;

function TJSErrorInfo.GetMessage: string;
begin
  Result := FMessage;
end;

function TJSErrorInfo.GetScriptName: string;
begin
  Result := FScriptName;
end;

function TJSErrorInfo.GetStack: string;
begin
  Result := FStack;
end;

function EQuickJS.GetInfo: IJSErrorInfo;
begin
  TMonitor.Enter(Self);
  try
    if FInfo = nil then FInfo := TJSErrorInfo.Create(Self);
    Result := FInfo;
  finally
    TMonitor.Exit(Self);
  end;
end;

constructor EQuickJSScript.CreateScript(const Message, ScriptName, Stack: string);
begin
  inherited Create(Message);
  FScriptName := ScriptName;
  FStack := Stack;
end;

end.
