program shared;
{$APPTYPE CONSOLE}

uses
  System.SysUtils, Example.Workers,
  QuickJS in '..\..\src\QuickJS.pas';

var
  session: IJSSharedContext;
  total: Integer;
begin
  try
    session := QuickJSFactory.NewSharedContext;
    session.Execute(procedure(ctx: IJSContext)
      begin ctx.SetGlobalProperty('total', ctx.NewInteger(0)); end);
    RunWorkers(4, procedure(index: Integer)
      var i: Integer;
      begin
        for i := 1 to 100 do
          session.Execute(procedure(ctx: IJSContext)
            begin
              ctx.Eval('++total');
            end);
      end);
    session.Execute(procedure(ctx: IJSContext)
      begin
        total := ctx.GetGlobalProperty('total').AsInteger;
      end);
    Writeln('shared total = ', total);
    if total <> 400 then
      raise Exception.Create('Lost an update');
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
