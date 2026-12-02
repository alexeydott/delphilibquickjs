# Build the debugger example outside the repository

Build the engine objects first with `scripts/build.py`. Copy this directory's
`qjs_debugger.dpr` and `qjs_debugger.dproj` into an arbitrary directory such as
`D:\Client Work\QuickJS Debugger`. In the commands below, set `$quickjs` to the
binding checkout and `$project` to the directory containing the copied files.

## Delphi command line

From PowerShell, use the matching compiler and object directory for each Windows target.

```powershell
$quickjs = 'D:\projects\externals\DelphiLIBQuickJS'
$project = 'D:\Client Work\QuickJS Debugger'
$bds = 'D:\Embarcadero RAD Studio\23.0'
Push-Location -LiteralPath $project
try {
  foreach ($bits in 32, 64) {
    $out = Join-Path $project "dcc$bits"
    $dcu = Join-Path $out 'dcu'
    New-Item -ItemType Directory -Force $dcu | Out-Null
    & "$bds\bin\dcc$bits.exe" -B "-U$quickjs\src" "-O$quickjs\lib\win$bits" `
      "-E$out" "-N$dcu" qjs_debugger.dpr
    if ($LASTEXITCODE -ne 0) { throw "Win$bits compile failed" }
  }
} finally { Pop-Location }
```

For Linux x86-64, use `dcclinux64.exe` with the Linux SDK library directories.
Set `$sdkLib` to their Windows paths separated by semicolons.

```powershell
$sdkLib = 'D:\SDKs\Linux\lib\x86_64-linux-gnu'
Push-Location -LiteralPath $project
try {
  $out = Join-Path $project 'dcclinux64'
  $dcu = Join-Path $out 'dcu'
  New-Item -ItemType Directory -Force $dcu | Out-Null
  & "$bds\bin\dcclinux64.exe" -B "-U$quickjs\src" "-O$quickjs\lib\linux64" `
    "-E$out" "-N$dcu" "--libpath:${sdkLib};$bds\lib\linux64\release" qjs_debugger.dpr
  if ($LASTEXITCODE -ne 0) { throw 'Linux64 compile failed' }
  wsl.exe --cd "$out" --exec ./qjs_debugger
  if ($LASTEXITCODE -ne 0) { throw 'Linux64 execution failed' }
} finally { Pop-Location }
```

## MSBuild

From a RAD Studio command prompt initialized by `bin\rsvars.bat`, run the
following commands. Substitute the same project and binding directories.
The project uses `DCC_UnitSearchPath` and `DCC_ObjPath`. No conditional define
is needed for the object paths.

```bat
MSBuild.exe "D:\Client Work\QuickJS Debugger\qjs_debugger.dproj" /t:Build /p:Platform=Win32 /p:Config=Release "/p:QuickJSRoot=D:\projects\externals\DelphiLIBQuickJS"
MSBuild.exe "D:\Client Work\QuickJS Debugger\qjs_debugger.dproj" /t:Build /p:Platform=Win64 /p:Config=Release "/p:QuickJSRoot=D:\projects\externals\DelphiLIBQuickJS"
```

The DCC outputs are in `dcc32` and `dcc64`. The MSBuild outputs are in
`Win32\Release` and `Win64\Release`. Run `qjs_debugger.exe` from any directory.
The program should print these lines and exit with code zero.

```text
example.js:3:3 value=21 -> 10
Result=20
```
