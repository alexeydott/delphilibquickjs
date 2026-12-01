program qjs_debugger;

{$APPTYPE CONSOLE}

uses
  System.SysUtils, QuickJS;

const
  ScriptName = 'example.js';
  Script = 'function run() {' + #10 +
           '  let value = 21;' + #10 +
           '  value *= 2;' + #10 +
           '  return value;' + #10 +
           '}' + #10 +
           'run();';

procedure Run;
var
  context: IJSContext;
  debugger: IJSDebugger;
  precise: IJSDebuggerEx;
  stops, beforeValue, afterValue, resultValue: Integer;
  bound: Boolean;
begin
  context := QuickJSFactory.NewRuntime.NewContext;
  debugger := QuickJSFactory.NewDebugger(context);
  if not Supports(debugger, IJSDebuggerEx, precise) then
    raise EQuickJS.Create('Precise debugger unavailable');

  stops := 0;
  beforeValue := 0;
  afterValue := 0;
  bound := False;
  precise.OnSource :=
    procedure(const Sender: IJSDebuggerEx; const Source: TJSDebugSource)
    var
      position: TJSDebugPosition;
    begin
      if Source.FileName = ScriptName then
        bound := Sender.AddBreakpoint(Source.Id, 3, 3, position);
    end;
  precise.OnStop :=
    procedure(const Sender: IJSDebuggerEx; const Stop: TJSDebugStop)
    begin
      if Stop.Reason <> jdrBreakpoint then Exit;
      Inc(stops);
      beforeValue := Sender.EvaluateInFrame(Stop.Id, 0, 'value').AsInteger;
      afterValue := Sender.EvaluateInFrame(Stop.Id, 0, 'value = 10').AsInteger;
      Writeln(Stop.FileName, ':', Stop.Position.Line, ':', Stop.Position.Column,
        ' value=', beforeValue, ' -> ', afterValue);
    end;

  debugger.Enable;
  resultValue := context.Eval(Script, ScriptName).AsInteger;
  Writeln('Result=', resultValue);
  if not bound or (stops <> 1) or (beforeValue <> 21) or
     (afterValue <> 10) or (resultValue <> 20) then
    raise EQuickJS.Create('The breakpoint or live-frame evaluation failed');
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
