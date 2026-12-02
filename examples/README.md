# Examples

These programs link the static QuickJS engine and use the Delphi interface API
from `QuickJS.pas`. The Windows object paths in `src/quickjs.objects.inc` match
the layout of these projects. On Linux64, set the compiler's object search
path to `lib/linux64`. See the [debugger example](debugger/) for the Linux build.

## Build and run

```powershell
cd examples\simple
New-Item -ItemType Directory -Force ..\..\build\examples | Out-Null
dcc64 -Q -U..\..\src -E..\..\build\examples simple.dpr
..\..\build\examples\simple.exe
```

Use `dcc32` instead of `dcc64` for a 32-bit build; the object files for both
architectures are produced by `scripts/build.py`.

## simple

Factory creation, an IUnknown round trip using Supports, evaluation, a Delphi callback, console capture, script errors, the promise job
queue and an ES module supplied by a Delphi loader.

## promises

`promises/worker_promise.dpr` resolves a native Promise directly from a Delphi
worker. The owner waits on the runtime mailbox, runs the jobs, and checks that
the JS reaction produced 42. The example closes its delivery channel before
releasing the worker and context.

## interchange

`interchange/interchange.dpr` loads packet metadata through a JSON import,
copies a two-byte view and reports a rejected packet ID of 18446744073709551615.
It also reads the second notification after JavaScript attaches a handler.

## rtti

`rtti/rtti_demo.dpr` publishes an `IGreeting` backed by Delphi's
`TInterfacedObject`. JavaScript keeps the extracted method and calls it after
the procedure that created the service has returned.

## jsx

`preact` 10 + `htm` + `preact-render-to-string` (real npm packages, MIT) run
inside QuickJS. Both native JSX and an htm tagged template are exercised. The component tree is rendered to an HTML string and
checked by the program.

## storage

The storage example keeps a visit count in a DyBase string index. Build the
engine and optional DLL from the repository root, then compile the Delphi
example. Run it twice to see the count advance across process restarts.

```powershell
python scripts/build.py -a win64
python scripts/build_storage.py -a win64
cd examples/storage
dcc64 -B -Q -U..\..\src storage.dpr
Copy-Item ..\..\lib\win64\dybase.dll .
.\storage.exe "$env:TEMP\quickjs-customers.dbs"
.\storage.exe "$env:TEMP\quickjs-customers.dbs"
```

## persistence

`dayjs` (MIT) formats dates while the whole JS object graph is serialised by
the engine itself through IJSContext.Serialize and IJSContext.Deserialize into `state.qjs`, then
restored by a second runtime in the same process.

## geo

`proj4` 2 + `wkt-parser` 1 (real npm packages, MIT) run inside QuickJS.  The
WKT of EPSG:32637 is parsed twice: standalone by `wkt-parser` (the program
prints its name and spheroid) and by `proj4.defs` to register the projection.
A point is then reprojected EPSG:4326 -> UTM 37N and back (round-trip error is
checked in JS), plus EPSG:4326 -> EPSG:3857; Delphi verifies the numbers.
The last section replays reference cases taken from the upstream proj4js suite
(`test/proj4.test.mjs`): sweref99tm -> rt90, the albers defaults and `+lon_wrap`,
with the upstream tolerances (1e-6); the program fails if any case disagrees.

## Libraries

`lib/` holds the unmodified builds as published on npm:
`preact@10`, `htm@3`, `preact-render-to-string@6`, `dayjs@1`, `proj4@2`
(UMD) and `wkt-parser@1` (CommonJS, loaded through a small module shim).
Their licences are in `lib/licenses/`.  The examples read them from disk, so
run the programs from their own directory (the programs also fall back to a
path relative to the executable).

## threads

`threads/isolated.dpr` creates four independent runtimes on four worker threads.
Each thread sets its own input and returns a Delphi integer. The main thread
checks the four squares after joining the workers.

`threads/shared.dpr` keeps one persistent JavaScript counter in an
`IJSSharedContext`. Four callers make 100 updates each through `Execute`.
The final value must be 400. Each update and the final read run inside Execute.

Run these commands from `examples\threads` with the selected Delphi toolchain on PATH.

```powershell
dcc64 -B -Q -U..\..\src isolated.dpr
.\isolated.exe
dcc64 -B -Q -U..\..\src shared.dpr
.\shared.exe
```
