program persistence;
{$APPTYPE CONSOLE}
{ Persistence with a real library: dayjs formats the date, and the whole JS
  state object is serialised by the engine itself (JS_WriteObject /
  JS_ReadObject) into state.qjs, then restored by a second runtime. }

uses
  System.SysUtils,
  System.IOUtils,
  QuickJS in '..\..\src\QuickJS.pas';

const
  StateFile = 'state.qjs';

function LibDir: string;
var
  candidate: string;
begin
  for candidate in [GetCurrentDir + '\..\lib', GetCurrentDir + '\lib',
    ExtractFilePath(ParamStr(0)) + '..\..\examples\lib'] do
    if TFile.Exists(TPath.Combine(candidate, 'dayjs.min.js')) then
      Exit(TPath.GetFullPath(candidate));
  raise Exception.Create('examples/lib not found (run from examples/persistence)');
end;

procedure LoadScript(ctx: IJSContext; const FileName: string);
var
  source: string;
begin
  source := TFile.ReadAllText(FileName);
  ctx.Eval(source, ExtractFileName(FileName));
end;

function EvalInt(ctx: IJSContext; const Source: string): Integer;
begin
  Result := ctx.Eval(Source).AsInteger;
end;

function EvalText(ctx: IJSContext; const Source: string): string;
begin
  Result := ctx.Eval(Source).AsString;
end;

function SaveState: Integer;
var
  rt: IJSRuntime;
  ctx: IJSContext;
  state: IJSValue;
  saved: TBytes;
begin
  rt := QuickJSFactory.NewRuntime;
  ctx := rt.NewContext;
  LoadScript(ctx, TPath.Combine(LibDir, 'dayjs.min.js'));
  state := ctx.Eval(
    '({ name: "orders",' +
    '   day: dayjs("2026-11-30T09:00:00").format("YYYY-MM-DD"),' +
    '   items: [{ id: 1, total: 19.9 }, { id: 2, total: 5.5 }],' +
    '   nested: { ok: true } })');
  saved := ctx.Serialize(state);
  TFile.WriteAllBytes(TPath.Combine(GetCurrentDir, StateFile), saved);
  Result := Length(saved);
end;

function RestoreState: string;
var
  rt: IJSRuntime;
  ctx: IJSContext;
  data: TBytes;
  state: IJSValue;
begin
  data := TFile.ReadAllBytes(TPath.Combine(GetCurrentDir, StateFile));
  rt := QuickJSFactory.NewRuntime;
  ctx := rt.NewContext;
  LoadScript(ctx, TPath.Combine(LibDir, 'dayjs.min.js'));
  state := ctx.Deserialize(data);
  ctx.SetGlobalProperty('state', state);
  Result := ctx.Eval(
    'state.name + " " + state.day +' +
    ' " items=" + state.items.length +' +
    ' " total=" + state.items.reduce((a, b) => a + b.total, 0).toFixed(2) +' +
    ' " next=" + dayjs(state.day).add(1, "month").format("YYYY-MM-DD")').AsString;
  Writeln('restored flags: nested.ok=', EvalInt(ctx, 'state.nested.ok ? 1 : 0'));
end;

var
  bytes: Integer;
  summary: string;
begin
  bytes := SaveState;
  Writeln('saved ', bytes, ' bytes to ', StateFile);
  summary := RestoreState;
  Writeln(summary);
  if summary = 'orders 2026-11-30 items=2 total=25.40 next=2026-12-30' then
    Writeln('persistence example finished')
  else
  begin
    Writeln('persistence example FAILED');
    ExitCode := 1;
  end;
end.
