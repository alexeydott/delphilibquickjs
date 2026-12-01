program interchange;
{$APPTYPE CONSOLE}

uses
  System.SysUtils, QuickJS in '..\..\src\QuickJS.pas';

function LoadResource(const Name: string; Kind: TJSModuleKind; out Source: string): Boolean;
begin
  Result := (Name = 'packet-config') and (Kind = mkJson);
  if Result then Source := '{"offset":1,"count":2}';
end;

procedure Run;
var
  ctx: IJSContext;
  binary: IJSBinary;
  events: IJSRejectionEvents;
  promise, reason: IJSValue;
  handled: Boolean;
  bytes: TBytes;
  id: UInt64;
begin
  ctx := QuickJSFactory.NewContext;
  binary := ctx as IJSBinary;
  events := ctx as IJSRejectionEvents;
  events.TrackRejections(8);
  (ctx as IJSModules).SetResourceLoader(LoadResource);
  ctx.SetGlobalProperty('packet', binary.NewUint8Array(TBytes.Create(0, 4, 2, 0)));
  ctx.SetGlobalProperty('packetId', (ctx as IJSBigIntFactory).NewBigUInt64(High(UInt64)));
  ctx.EvalModule('import cfg from "packet-config" with {type:"json"};' +
    'globalThis.body=packet.subarray(cfg.offset,cfg.offset+cfg.count);' +
    'globalThis.failed=Promise.reject(packetId);', 'packet.mjs');
  bytes := binary.CopyBytes(ctx.GetGlobalProperty('body'));
  if (Length(bytes) <> 2) or (bytes[0] <> 4) or (bytes[1] <> 2) then
    raise Exception.Create('Unexpected packet body');
  if not events.TryReadRejection(promise, reason, handled) or handled then
    raise Exception.Create('Missing rejection');
  if not (reason as IJSBigInt).TryGetUInt64(id) or (id <> High(UInt64)) then
    raise Exception.Create('Incorrect packet ID');
  ctx.Eval('failed.catch(() => {})');
  ctx.Runtime.RunJobs;
  if not events.TryReadRejection(promise, reason, handled) or not handled then
    raise Exception.Create('Missing late-handler notification');
  Writeln('Packet ', UIntToStr(id), ' body ', bytes[0], ',', bytes[1], ' handled');
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.Message);
      ExitCode := 1;
    end;
  end;
end.
