unit QuickJS.TestThreads;

interface

uses
  System.Classes;

function WaitForTestThread(Thread: TThread; Timeout: Cardinal): Boolean;

implementation

{$IFDEF MSWINDOWS}
uses
  Winapi.Windows;
{$ENDIF}

function WaitForTestThread(Thread: TThread; Timeout: Cardinal): Boolean;
{$IFDEF MSWINDOWS}
begin
  Result := WaitForSingleObject(Thread.Handle, Timeout) = WAIT_OBJECT_0;
end;
{$ELSE}
var
  Deadline: UInt64;
begin
  Deadline := TThread.GetTickCount64 + Timeout;
  while not Thread.Finished do
  begin
    if TThread.GetTickCount64 >= Deadline then
      Exit(False);
    TThread.Sleep(1);
  end;
  Thread.WaitFor;
  Result := True;
end;
{$ENDIF}

end.
