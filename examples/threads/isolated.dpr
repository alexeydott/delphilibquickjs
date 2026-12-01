program isolated;
{$APPTYPE CONSOLE}

uses
  System.SysUtils, Example.Workers,
  QuickJS in '..\..\src\QuickJS.pas';

var
  answers: array[0..3] of Integer;
  i: Integer;
begin
  try
    RunWorkers(Length(answers), procedure(index: Integer)
      var
        ctx: IJSContext;
        value: IJSValue;
      begin
        ctx := QuickJSFactory.NewContext;
        ctx.SetGlobalProperty('input', ctx.NewInteger(index + 1));
        value := ctx.Eval('input * input');
        answers[index] := value.AsInteger;
      end);
    for i := 0 to High(answers) do
    begin
      Writeln('worker ', i, ' = ', answers[i]);
      if answers[i] <> Sqr(i + 1) then
        raise Exception.Create('Incorrect result');
    end;
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
