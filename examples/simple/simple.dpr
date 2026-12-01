program simple;
{$APPTYPE CONSOLE}
{ The smallest useful tour of the binding: evaluation, Delphi callbacks,
  console capture, error reporting, promise jobs and ES modules. }

uses
  System.SysUtils,
  QuickJS in '..\..\src\QuickJS.pas';

procedure Title(const Text: string);
begin
  Writeln;
  Writeln('== ', Text, ' ==');
end;

var
  rt: IJSRuntime;
  ctx: IJSContext;
  unknown: IUnknown;
  queried: IJSContext;

function EvalText(const Source: string): string;
begin
  Result := ctx.Eval(Source).AsString;
end;

function EvalInt(const Source: string): Integer;
begin
  Result := ctx.Eval(Source).AsInteger;
end;

procedure EvalVoid(const Source: string);
begin
  ctx.Eval(Source);
end;

begin
  rt := QuickJSFactory.NewRuntime;
  ctx := rt.NewContext;
  unknown := ctx;
  if not Supports(unknown, IJSContext, queried) then
    raise Exception.Create('IJSContext lookup failed');
  Writeln('QueryInterface retained the context: ', queried = ctx);
  Title('1. evaluating JavaScript');
  Writeln(EvalText('JSON.stringify({ answer: 6 * 7, engine: "QuickJS" })'));

  Title('2. a Delphi function called from JavaScript');
  ctx.RegisterFunction('hostName',
    function(const Host: IJSContext; const This: IJSValue;
      const Args: array of IJSValue): IJSValue
    begin
      Result := Host.NewString('Delphi ' + Args[0].AsString);
    end, 1);
  Writeln(EvalText('hostName("host") + " drives QuickJS"'));

  Title('3. console output from JavaScript');
  ctx.OverrideConsole(
    procedure(const Level, Text: string)
    begin
      Writeln('[js:', Level, '] ', Text);
    end);
  ctx.InstallConsole;
  EvalVoid('console.log("hello from JS", 1 + 1); console.warn("careful");');

  Title('4. a script error surfaces as an exception');
  try
    EvalVoid('function fail() { throw new Error("boom"); } fail();');
  except
    on E: EQuickJSScript do
      Writeln('caught ', E.ClassName, ' in ', E.ScriptName, ': ', E.Message);
  end;

  Title('5. promises and the job queue');
  EvalVoid('var done = 0; Promise.resolve(41).then(v => done = v + 1);');
  Writeln('jobs run: ', rt.RunJobs, ', done = ', EvalInt('done'));

  Title('6. an ES module supplied by Delphi');
  ctx.SetModuleLoader(
    function(const ModuleName: string; out Source: string): Boolean
    begin
      Result := ModuleName = 'greet';
      if Result then
        Source := 'export const hello = (n) => `hello, ${n}`;';
    end);
  ctx.EvalModule('import { hello } from "greet"; globalThis.msg = hello("module");');
  Writeln(EvalText('msg'));
  Writeln;
  Writeln('simple example finished');
end.
