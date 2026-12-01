program jsx;
{$APPTYPE CONSOLE}
{ A real-world "component" scenario: preact + htm + preact-render-to-string
  run inside QuickJS and render a JSX-like template to an HTML string that
  Delphi prints.  All three libraries are genuine npm packages, see lib/. }

uses
  System.SysUtils,
  System.IOUtils,
  QuickJS in '..\..\src\QuickJS.pas';

function LibDir: string;
var
  candidate: string;
begin
  for candidate in [GetCurrentDir + '\..\lib', GetCurrentDir + '\lib',
    ExtractFilePath(ParamStr(0)) + '..\..\examples\lib'] do
    if TFile.Exists(TPath.Combine(candidate, 'preact.umd.js')) then
      Exit(TPath.GetFullPath(candidate));
  raise Exception.Create('examples/lib not found (run from examples/jsx)');
end;

var
  rt: IJSRuntime;
  ctx: IJSContext;

procedure LoadScript(const FileName: string);
var
  source: string;
begin
  source := TFile.ReadAllText(FileName);
  ctx.Eval(source, ExtractFileName(FileName));
end;

function EvalText(const Source: string): string;
begin
  Result := ctx.Eval(Source, 'render.js').AsString;
end;

const
  RenderScript =
    'const html = htm.bind(preact.h);' + sLineBreak +
    'function App(props) {' + sLineBreak +
    '  return html`<div class="app"><h1>${props.title}</h1><ul>${props.items.map(' +
    'i => html`<li key=${i}>item ${i}</li>`)}</ul></div>`;' + sLineBreak +
    '}' + sLineBreak +
    'globalThis.html = preactRenderToString.render(html`<${App} ' +
    'title="QuickJS + JSX" items=${[1, 2, 3]} />`);';

var
  html: string;
begin
  rt := QuickJSFactory.NewRuntime;
  ctx := rt.NewContext;
  LoadScript(TPath.Combine(LibDir, 'preact.umd.js'));
  LoadScript(TPath.Combine(LibDir, 'htm.umd.js'));
  LoadScript(TPath.Combine(LibDir, 'preact-render-to-string.umd.js'));
  html := EvalText(RenderScript);

  Writeln(html);
  // The native parser passes a tag, an attribute object and a child array.
  ctx.Eval('globalThis.JSX = (tag, attrs, kids) => preact.h(tag, attrs, ...kids)');
  if EvalText('preactRenderToString.render(<p data-id="7">native JSX</p>)') <>
    '<p data-id="7">native JSX</p>' then
    raise Exception.Create('Native JSX rendering failed');
  if html = '<div class="app"><h1>QuickJS + JSX</h1><ul><li>item 1</li>' +
    '<li>item 2</li><li>item 3</li></ul></div>' then
    Writeln('jsx example finished')
  else
  begin
    Writeln('jsx example FAILED: unexpected markup');
    ExitCode := 1;
  end;
end.
