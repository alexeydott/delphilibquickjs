unit Example.Workers;

interface

uses System.SysUtils;

procedure RunWorkers(Count: Integer; const Work: TProc<Integer>);

implementation

uses System.Classes;

procedure RunWorkers(Count: Integer; const Work: TProc<Integer>);
var
  threads: TArray<TThread>;
  worker: TThread;
  i: Integer;

  function NewWorker(Index: Integer): TThread;
  begin
    Result := TThread.CreateAnonymousThread(procedure begin Work(Index); end);
    Result.FreeOnTerminate := False;
  end;

begin
  SetLength(threads, Count);
  try
    for i := 0 to High(threads) do
    begin
      threads[i] := NewWorker(i);
      threads[i].Start;
    end;
    for worker in threads do
    begin
      worker.WaitFor;
      if worker.FatalException <> nil then
        raise Exception.Create(Exception(worker.FatalException).Message);
    end;
  finally
    for worker in threads do
      worker.Free;
  end;
end;

end.
