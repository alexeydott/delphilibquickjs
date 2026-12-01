program storage;
{$APPTYPE CONSOLE}

uses
  System.SysUtils, QuickJS in '..\..\src\QuickJS.pas';

procedure Run(const FileName: string);
var
  ctx: IJSContext;
begin
  ctx := QuickJSFactory.NewRuntime.NewContext;
  (ctx as IJSStorage).Install;
  ctx.SetGlobalString('fileName', ExpandFileName(FileName));
  ctx.EvalModule('import * as s from "storage"; globalThis.openDatabase=s.open;');
  Writeln(ctx.Eval('const db=openDatabase(fileName); if (!db) throw Error("open failed");' +
    'if (!db.root) db.root={customers:db.createIndex("string")};' +
    'const customers=db.root.customers;' +
    'if (!customers.get("ada")) customers.set("ada",{name:"Ada", visits:0});' +
    'const customer=customers.get("ada"); ++customer.visits;' +
    'db.close(); customer.name+" visits="+customer.visits').AsString);
end;

begin
  try
    if ParamCount <> 1 then raise Exception.Create('Usage: storage.exe <database path>');
    Run(ParamStr(1));
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.Message);
      ExitCode := 1;
    end;
  end;
end.
