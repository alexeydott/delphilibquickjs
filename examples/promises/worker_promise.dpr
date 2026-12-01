program worker_promise;
{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, QuickJS in '..\..\src\QuickJS.pas';

procedure Run;
var
  ctx: IJSContext;
  channel: IJSPromiseContext;
  jobs: IJSRuntimeJobs;
  ticket: IJSDeferred;
  promise, completion, value: IJSValue;
  worker: TThread;
begin
  ctx := QuickJSFactory.NewContext;
  channel := ctx as IJSPromiseContext;
  jobs := ctx.Runtime as IJSRuntimeJobs;
  ticket := channel.NewDeferred(promise);
  ctx.SetGlobalProperty('document', promise);
  completion := ctx.Eval('document.then(text => JSON.parse(text).answer)');
  worker := TThread.CreateAnonymousThread(procedure
    begin
      if not ticket.Resolve('{"answer":42}') then
        raise Exception.Create('The request was closed or already completed');
    end);
  worker.FreeOnTerminate := False;
  worker.Start;
  try
    if not jobs.WaitForDelivery(5000) then raise Exception.Create('Worker timed out');
    ctx.Runtime.RunJobs;
    if not (completion as IJSPromise).TryGetSettlement(value) then
      raise Exception.Create('Promise still pending');
    if (completion as IJSPromise).State = psRejected then
      raise Exception.Create(value.AsString);
    if value.AsInteger <> 42 then raise Exception.Create('Unexpected answer');
    Writeln('Worker Promise returned ', value.AsInteger);
  finally
    channel.CloseDeliveries;
    worker.WaitFor;
    worker.Free;
  end;
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
