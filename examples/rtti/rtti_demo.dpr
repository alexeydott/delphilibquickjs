program rtti_demo;
{$APPTYPE CONSOLE}

uses
  System.SysUtils, QuickJS in '..\..\src\QuickJS.pas';

type
  IGreeting = interface(IUnknown)
    ['{D338FB26-A52F-4A5B-BE4B-B2F5166F5548}']
    function Greet(const Name: string): string;
  end;

  TGreeting = class(TInterfacedObject, IGreeting)
  public
    function Greet(const Name: string): string;
  end;

function TGreeting.Greet(const Name: string): string;
begin
  Result := 'Hello, ' + Name;
end;

procedure Publish(const Context: IJSContext);
var
  service: IGreeting;
begin
  service := TGreeting.Create;
  QuickJSFactory.Rtti.Expose(Context, service, 'service');
end;

procedure Run;
var
  ctx: IJSContext;
  greeting: string;
begin
  ctx := QuickJSFactory.NewContext;
  Publish(ctx);
  greeting := ctx.Eval('const greet=service.Greet; service=null; greet("Delphi")').AsString;
  if greeting <> 'Hello, Delphi' then
    raise Exception.Create('Unexpected greeting');
  Writeln(greeting);
end;

begin
  try
    Run;
  except
    on E: Exception do
    begin
      Writeln(E.Message);
      ExitCode := 1;
    end;
  end;
end.
