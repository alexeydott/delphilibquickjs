program qjs_tests;
{ DUnitX console runner for the QuickJS Delphi binding }
{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  DUnitX.Loggers.Console,
  DUnitX.TestFramework,
  QuickJS.Internal.Api in '..\..\src\QuickJS.Internal.Api.pas',
  QuickJS.Internal.Platform in '..\..\src\QuickJS.Internal.Platform.pas',
  QuickJS.Internal.Context in '..\..\src\QuickJS.Internal.Context.pas',
  QuickJS in '..\..\src\QuickJS.pas',
  QuickJS.DebuggerTests in '..\QuickJS.DebuggerTests.pas',
  QuickJS.InterfaceTests in '..\QuickJS.InterfaceTests.pas',
  QuickJS.TestThreads in '..\QuickJS.TestThreads.pas',
  QuickJS.ThreadTests in '..\QuickJS.ThreadTests.pas',
  QuickJS.Tests in '..\QuickJS.Tests.pas';

var
  Runner: ITestRunner;
  Results: IRunResults;
  Logger: ITestLogger;
  ExitCode: Integer;
begin
  ExitCode := 0;
  try
    TDUnitX.CheckCommandLine;
    Runner := TDUnitX.CreateRunner;
    Runner.UseRTTI := True;
    Logger := TDUnitXConsoleLogger.Create(True);
    Runner.AddLogger(Logger);
    Results := Runner.Execute;
    if (Results.TestCount = 0) or not Results.AllPassed then
      ExitCode := 1;
    Writeln(Format('DUnitX: %d run, %d passed, %d failed, %d ignored',
      [Results.TestCount, Results.PassCount, Results.FailureCount, Results.IgnoredCount]));
  except
    on E: Exception do
    begin
      Writeln('FATAL: ', E.ClassName, ': ', E.Message);
      ExitCode := 2;
    end;
  end;
  System.ExitCode := ExitCode;
end.
