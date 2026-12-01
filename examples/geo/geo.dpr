program geo;
{$APPTYPE CONSOLE}
{ A geodesy scenario: proj4js (with wkt-parser, both genuine npm packages)
  runs inside QuickJS.  A WKT definition is parsed by wkt-parser standalone,
  the same WKT is registered as a proj4 projection, and Delphi reprojects a
  point between EPSG:4326, UTM 37N and web mercator, checking the numbers.
  The last section replays reference cases with expected values taken from the
  upstream proj4js test suite (test/proj4.test.mjs): sweref99tm -> rt90,
  albers defaults and the +lon_wrap behaviour. }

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
    if TFile.Exists(TPath.Combine(candidate, 'proj4.umd.js')) then
      Exit(TPath.GetFullPath(candidate));
  raise Exception.Create('examples/lib not found (run from examples/geo)');
end;

var
  rt: IJSRuntime;
  ctx: IJSContext;

procedure LoadScript(const FileName: string);
begin
  ctx.Eval(TFile.ReadAllText(FileName), ExtractFileName(FileName));
end;

{ CommonJS module shims are tiny here: wrap the bundle in a module object and
  publish its exports as a global. }
procedure LoadCommonJS(const FileName, GlobalName: string);
begin
  ctx.Eval(
    'globalThis.__cjs = { exports: {} };' +
    '(function (module, exports) {' + TFile.ReadAllText(FileName) +
    '})(__cjs);' +
    'globalThis.' + GlobalName + ' = __cjs.exports;' +
    'globalThis.__cjs = undefined;', ExtractFileName(FileName));
end;

function EvalText(const Source: string): string;
begin
  Result := ctx.Eval(Source, 'geo.js').AsString;
end;

const
  { ESRI-style WKT of EPSG:32637 (WGS 84 / UTM zone 37N). }
  Utm37Wkt = 'PROJCS["WGS 84 / UTM zone 37N",GEOGCS["WGS 84",DATUM["WGS_1984",' +
    'SPHEROID["WGS 84",6378137,298.257223563,AUTHORITY["EPSG","7030"]],' +
    'AUTHORITY["EPSG","6326"]],PRIMEM["Greenwich",0,AUTHORITY["EPSG","8901"]],' +
    'UNIT["degree",0.0174532925199433,AUTHORITY["EPSG","9122"]],' +
    'AUTHORITY["EPSG","4326"]],PROJECTION["Transverse_Mercator"],' +
    'PARAMETER["latitude_of_origin",0],PARAMETER["central_meridian",39],' +
    'PARAMETER["scale_factor",0.9996],PARAMETER["false_easting",500000],' +
    'PARAMETER["false_northing",0],UNIT["metre",1,AUTHORITY["EPSG","9001"]],' +
    'AXIS["Easting",EAST],AXIS["Northing",NORTH],AUTHORITY["EPSG","32637"]]';

  { Proj4 strings and reference values below come from the upstream proj4js
    test suite, test/proj4.test.mjs (MIT). }
  SwerefProj = '+proj=utm +zone=33 +ellps=GRS80 +towgs84=0,0,0,0,0,0,0 ' +
    '+units=m +no_defs';
  Rt90Proj = '+lon_0=15.808277777799999 +lat_0=0.0 +k=1.0 +x_0=1500000.0 ' +
    '+y_0=0.0 +proj=tmerc +ellps=bessel +units=m ' +
    '+towgs84=414.1,41.3,603.1,-0.855,2.141,-7.023,0 +no_defs';
  Wgs84Proj = '+proj=longlat +ellps=WGS84 +datum=WGS84 +no_defs';
  WrappedProj = '+proj=longlat +ellps=WGS84 +datum=WGS84 +lon_wrap=180 +no_defs';

  GeoScript =
    'const parsed = wkt(UTM37_WKT);' + sLineBreak +
    'proj4.defs("EPSG:32637", UTM37_WKT);' + sLineBreak +
    'const kremlin = [37.617635, 55.755814];' + sLineBreak +
    'const utm = proj4("EPSG:4326", "EPSG:32637").forward(kremlin);' + sLineBreak +
    'const back = proj4("EPSG:4326", "EPSG:32637").inverse(utm);' + sLineBreak +
    'const merc = proj4("EPSG:4326", "EPSG:3857").forward(kremlin);' + sLineBreak +
    'const roundtrip = Math.abs(back[0] - kremlin[0]) + Math.abs(back[1] - kremlin[1]);' + sLineBreak +
    // reference cases replayed from test/proj4.test.mjs
    'function close(a, b, tol) { return Math.abs(a - b) <= tol ? "pass" : "fail"; }' + sLineBreak +
    'function all() {' + sLineBreak +
    '  for (let i = 0; i < arguments.length; i++)' + sLineBreak +
    '    if (arguments[i] !== "pass") return "fail";' + sLineBreak +
    '  return "pass";' + sLineBreak +
    '}' + sLineBreak +
    'const sweref = proj4(SWEREF_PROJ, RT90_PROJ);' + sLineBreak +
    'const swerefXy = sweref.forward([319180, 6399862]);' + sLineBreak +
    'const aea = proj4("+proj=aea +lat_1=30 +lat_2=60 +ellps=WGS84", [11, 47]);' + sLineBreak +
    'const wrappedX = proj4(WGS84_PROJ, WRAPPED_PROJ).forward([-170, 40])[0];' + sLineBreak +
    'const plainX = proj4(WGS84_PROJ).forward([-170, 40])[0];' + sLineBreak +
    'const c1 = all(close(swerefXy[0], 1271137.927561178, 1e-6),' + sLineBreak +
    '  close(swerefXy[1], 6404230.291456626, 1e-6));' + sLineBreak +
    'const c2 = all(close(aea[0], 805886.990474, 1e-6),' + sLineBreak +
    '  close(aea[1], 5057500.013063, 1e-6));' + sLineBreak +
    'const c3 = all(close(wrappedX, 190, 1e-6), close(plainX, -170, 1e-6));' + sLineBreak +
    'globalThis.report = [' + sLineBreak +
    '  parsed.name,' + sLineBreak +
    '  parsed.GEOGCS.DATUM.SPHEROID.name,' + sLineBreak +
    '  parsed.GEOGCS.DATUM.SPHEROID.a,' + sLineBreak +
    '  utm[0].toFixed(0), utm[1].toFixed(0),' + sLineBreak +
    '  merc[0].toFixed(0), merc[1].toFixed(0),' + sLineBreak +
    '  roundtrip < 1e-6 ? "ok" : "fail",' + sLineBreak +
    '  proj4.version,' + sLineBreak +
    '  c1, c2, c3,' + sLineBreak +
    '  swerefXy[0].toFixed(6), swerefXy[1].toFixed(6),' + sLineBreak +
    '  aea[0].toFixed(6), aea[1].toFixed(6),' + sLineBreak +
    '  wrappedX.toFixed(6), plainX.toFixed(6)' + sLineBreak +
    '].join("|");';

var
  report: string;
  parts: TArray<string>;
  ok: Boolean;

  procedure Fail(const why: string);
  begin
    Writeln('geo example FAILED: ', why);
    ExitCode := 1;
  end;

begin
  report := '';
  rt := QuickJSFactory.NewRuntime;
  ctx := rt.NewContext;
  LoadCommonJS(TPath.Combine(LibDir, 'wkt-parser.cjs'), 'wkt');
  LoadScript(TPath.Combine(LibDir, 'proj4.umd.js'));
  ctx.SetGlobalString('UTM37_WKT', Utm37Wkt);
  ctx.SetGlobalString('SWEREF_PROJ', SwerefProj);
  ctx.SetGlobalString('RT90_PROJ', Rt90Proj);
  ctx.SetGlobalString('WGS84_PROJ', Wgs84Proj);
  ctx.SetGlobalString('WRAPPED_PROJ', WrappedProj);
  report := EvalText(GeoScript);

  parts := report.Split(['|']);
  if Length(parts) < 18 then
  begin
    Fail('unexpected report: ' + report);
    Exit;
  end;

  Writeln('== 1. WKT parsed by wkt-parser ==');
  Writeln(Format('name:     %s', [parts[0]]));
  Writeln(Format('spheroid: %s (a = %s m)', [parts[1], parts[2]]));
  Writeln;
  Writeln('== 2. projection defined from WKT: EPSG:4326 -> EPSG:32637 ==');
  Writeln(Format('Kremlin 37.617635, 55.755814 -> E %s N %s (UTM 37N, metres)',
    [parts[3], parts[4]]));
  Writeln(Format('round-trip error: %s', [parts[7]]));
  Writeln;
  Writeln('== 3. EPSG:4326 -> EPSG:3857 web mercator ==');
  Writeln(Format('x %s, y %s', [parts[5], parts[6]]));
  Writeln;
  Writeln('== 4. reference cases from proj4.test.mjs ==');
  Writeln(Format('sweref99tm -> rt90: %s, %s  [%s]',
    [parts[12], parts[13], parts[9]]));
  Writeln(Format('aea 11,47:          %s, %s  [%s]',
    [parts[14], parts[15], parts[10]]));
  Writeln(Format('lon_wrap=180:       %s, plain: %s  [%s]',
    [parts[16], parts[17], parts[11]]));
  Writeln;
  Writeln(Format('proj4 %s + wkt-parser running on QuickJS from Delphi', [parts[8]]));

  ok := (parts[0] = 'WGS 84 / UTM zone 37N') and
    (parts[1] = 'WGS 84') and (parts[2] = '6378137') and
    (parts[3] = '413245') and (parts[4] = '6179768') and
    (parts[5] = '4187576') and (parts[6] = '7509958') and
    (parts[7] = 'ok') and parts[8].StartsWith('2.') and
    (parts[9] = 'pass') and (parts[10] = 'pass') and (parts[11] = 'pass');
  if ok then
    Writeln('geo example finished')
  else
    Fail('numbers disagree with the reference values');
end.
