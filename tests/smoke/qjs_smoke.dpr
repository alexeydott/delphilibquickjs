program qjs_smoke;
{ smoke test for the QuickJS Delphi binding: runs on Win32 and Win64 }
{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  QuickJS.Types,
  QuickJS.Internal.Api in '..\..\src\QuickJS.Internal.Api.pas',
  QuickJS.Internal.Platform in '..\..\src\QuickJS.Internal.Platform.pas',
  QuickJS.Internal.Context in '..\..\src\QuickJS.Internal.Context.pas';

var
  GFailed: Integer;

procedure Check(const Name: string; Cond: Boolean);
begin
  if Cond then
    Writeln('PASS ', Name)
  else
  begin
    Writeln('FAIL ', Name);
    Inc(GFailed);
  end;
end;

{ evaluates and drops the result, so no JSValue stays alive at shutdown }
procedure EvalVoid(ctx: TJSContext; const Source: string);
var
  v: TJSValue;
begin
  v := ctx.Eval(Source);
  ctx.FreeValue(v);
end;

function EvalInt(ctx: TJSContext; const Source: string): Integer;
var
  v: TJSValue;
begin
  v := ctx.Eval(Source);
  try
    Result := v.AsInteger(ctx);
  finally
    ctx.FreeValue(v);
  end;
end;

function EvalText(ctx: TJSContext; const Source: string): string;
var
  v: TJSValue;
begin
  v := ctx.Eval(Source);
  try
    Result := v.AsString(ctx);
  finally
    ctx.FreeValue(v);
  end;
end;

function EvalFloat(ctx: TJSContext; const Source: string): Double;
var
  v: TJSValue;
begin
  v := ctx.Eval(Source);
  try
    Result := v.AsDouble(ctx);
  finally
    ctx.FreeValue(v);
  end;
end;

procedure TestEval(ctx: TJSContext);
begin
  Check('eval 1+2 = 3', EvalInt(ctx, '1 + 2') = 3);
  Check('string concat', EvalText(ctx, '"Hello, " + "QuickJS!"') = 'Hello, QuickJS!');
  Check('JSON.stringify', EvalText(ctx, 'JSON.stringify({a:[1,2,3], b:"x"})') =
    '{"a":[1,2,3],"b":"x"}');
  Check('Math.sqrt', EvalFloat(ctx, 'Math.sqrt(1024)') = 32.0);
  Check('Math.floor of a huge value', EvalText(ctx, 'String(Math.floor(1e300) === 1e300)') = 'true');
  Check('Math.trunc of a huge negative', EvalText(ctx, 'String(Math.trunc(-1e300) === -1e300)') = 'true');
  Check('Math.ceil of a huge negative', EvalText(ctx, 'String(Math.ceil(-1e300) === -1e300)') = 'true');
  Check('Math.round just below .5', EvalInt(ctx, 'Math.round(0.49999999999999994)') = 0);
  Check('Math.abs keeps +0', EvalText(ctx, 'String(Object.is(Math.abs(-0), 0))') = 'true');
  Check('parseFloat', EvalFloat(ctx, 'parseFloat("3.25") + 0.75') = 4.0);
  Check('numbers format like C', EvalText(ctx, '(1234567.5).toString()') = '1234567.5');
  Check('bigint support', EvalText(ctx, '(2n ** 100n).toString()') =
    '1267650600228229401496703205376');
  // ASCII-safe unicode checks: JS escapes on one side, Delphi #$ code points
  // on the other, so the result does not depend on the .dpr text encoding
  Check('unicode literal length', EvalInt(ctx, '"\u043F\u0440\u0438\u0432\u0435\u0442".length') = 6);
  begin
    var cyr := #$043F#$0440#$0438#$0432#$0435#$0442;
    var round := ctx.NewString(cyr);
    try
      Check('unicode string round trip', round.AsString(ctx) = cyr);
    finally
      ctx.FreeValue(round);
    end;
  end;
  Check('regexp', EvalInt(ctx, '"a1b22".replace(/[0-9]+/g, "").length') = 2);
  Check('Date exists', EvalText(ctx, 'typeof Date.now()') = 'number');
end;

procedure TestExceptions(ctx: TJSContext);
var
  raised: Boolean;
  scriptName: string;
begin
  raised := False;
  scriptName := '';
  try
    EvalVoid(ctx, 'throw new TypeError("boom");');
  except
    on E: EQuickJSScript do
    begin
      raised := E.Message.Contains('boom');
      scriptName := E.ScriptName;
    end;
  end;
  Check('script exception surfaces as EQuickJSScript', raised);
  Check('exception keeps the script name', scriptName = 'script.js');

  raised := False;
  try
    EvalVoid(ctx, 'function f() { nope(); } f();');
  except
    on E: EQuickJSScript do
      raised := E.Stack <> '';
  end;
  Check('runtime error has a stack trace', raised);

  raised := False;
  try
    EvalVoid(ctx, 'this is not javascript');
  except
    on E: EQuickJSScript do
      raised := True;
  end;
  Check('syntax error is reported', raised);
end;

procedure TestCallbacks(ctx: TJSContext);
var
  logCount: Integer;
  logLevels: string;
  raised: Boolean;
begin
  logLevels := '';
  ctx.RegisterFunction('delphiAdd', function(const This: TJSValue;
    const Args: array of TJSValue): TJSValue
    begin
      Result := TJSValue.FromInteger(Args[0].AsInteger(ctx) + Args[1].AsInteger(ctx));
    end, 2);
  Check('Delphi callback from JS', EvalInt(ctx, 'delphiAdd(40, 2)') = 42);

  ctx.RegisterFunction('delphiFail', function(const This: TJSValue;
    const Args: array of TJSValue): TJSValue
    begin
      raise EArgumentException.Create('delphi says no');
    end, 0);
  raised := False;
  try
    EvalVoid(ctx, 'delphiFail();');
  except
    on E: EQuickJSScript do
      raised := E.Message.Contains('delphi says no');
  end;
  Check('Delphi exception becomes a JS error', raised);

  logCount := 0;
  ctx.InstallConsole;
  ctx.OverrideConsole(procedure(const Level, Text: string)
    begin
      Inc(logCount);
    end);
  EvalVoid(ctx, 'console.log("from js", 1 + 1);');
  Check('console.log routed to Delphi', logCount = 1);

  ctx.OverrideConsole(procedure(const Level, Text: string)
    begin
      logLevels := logLevels + Level + ';';
    end);
  EvalVoid(ctx, 'console.error("e"); console.warn("w"); console.log("i"); console.debug("d");');
  Check('console methods map to log levels', logLevels = 'error;warn;info;debug;');
end;

procedure TestModules(ctx: TJSContext);
var
  v: TJSValue;
begin
  ctx.SetModuleLoader(function(const ModuleName: string; out Source: string): Boolean
    begin
      Result := ModuleName = 'mathlib';
      if Result then
        Source := 'export function triple(x) { return x * 3; }';
    end);

  // a static import runs the module and binds its exports
  v := ctx.Eval('import { triple } from "mathlib"; globalThis.__triple = triple(14);',
    'app.js', JS_EVAL_TYPE_MODULE);
  ctx.FreeValue(v);
  Check('ES module static import', EvalInt(ctx, '__triple') = 42);

  // a dynamic import goes through the job queue
  EvalVoid(ctx, 'globalThis.__dyn = 0;' +
    ' import("mathlib").then(m => { globalThis.__dyn = m.triple(5); });');
  ctx.Runtime.RunJobs;
  Check('ES module dynamic import', EvalInt(ctx, '__dyn') = 15);

  // a module that cannot be loaded must surface as a script error
  begin
    var raised := False;
    try
      v := ctx.Eval('import { x } from "missing";', 'app2.js', JS_EVAL_TYPE_MODULE);
      ctx.FreeValue(v);
    except
      on E: EQuickJSScript do
        raised := True;
    end;
    Check('missing module is reported', raised);
  end;
end;

procedure TestJobs(ctx: TJSContext);
begin
  EvalVoid(ctx, 'var __probe = 0; Promise.resolve(41).then(v => { __probe = v + 1; });');
  Check('promise job executed', ctx.Runtime.RunJobs = 1);
  Check('promise result visible', EvalInt(ctx, '__probe') = 42);

  // a plain rejected promise schedules no job (the engine reports it to the
  // absent rejection tracker), while a catch handler runs on the queue
  EvalVoid(ctx, 'globalThis.__rej = "";' +
    ' Promise.reject(new Error("job failed")).catch(e => { __rej = e.message; });');
  Check('a rejection handler runs as a job', ctx.Runtime.RunJobs = 1);
  Check('the rejection handler saw the error', EvalText(ctx, '__rej') = 'job failed');
  Check('an empty job queue reports zero', ctx.Runtime.RunJobs = 0);
end;

procedure TestRAII;
var
  rt: TJSRuntime;
  ctx1, ctx2: TJSContext;
begin
  rt := TJSRuntime.Create;
  try
    ctx1 := rt.NewContext;
    ctx2 := rt.NewContext;
    Check('two contexts in one runtime', rt.ContextCount = 2);
    EvalVoid(ctx1, 'var shared = 11;');
    Check('contexts are isolated', EvalText(ctx2, 'typeof shared') = 'undefined');
    ctx1.Free;
    ctx2.Free;
  finally
    rt.Free;
  end;

  // a context that owns its runtime must not double free
  ctx1 := TJSContext.Create;
  EvalVoid(ctx1, '1+1');
  ctx1.Free;
  Check('standalone context owns its runtime', True);
end;

var
  rt: TJSRuntime;
  ctx: TJSContext;
begin
  try
    GFailed := 0;
    rt := TJSRuntime.Create;
    try
      ctx := rt.NewContext;
      try
        TestEval(ctx);
        TestExceptions(ctx);
        TestCallbacks(ctx);
        TestModules(ctx);
        TestJobs(ctx);
      finally
        ctx.Free;
      end;
    finally
      rt.Free;
    end;
    TestRAII;
    if GFailed = 0 then
      Writeln('ALL SMOKE TESTS PASSED')
    else
      Writeln(Format('%d SMOKE TEST(S) FAILED', [GFailed]));
    ExitCode := Ord(GFailed <> 0);
  except
    on E: Exception do
    begin
      Writeln('FATAL: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
