# QuickJS for Delphi

DelphiLIBQuickJS embeds QuickJS in Win32, Win64 and Linux x86-64 applications. The Delphi API
provides reference-counted interfaces for evaluating JavaScript, registering host
functions, exposing Delphi objects through RTTI and debugging scripts. The engine
is linked statically into the executable. The engine is based on Bellard QuickJS
2026-06-04. The [QuickJS fork](https://github.com/alexeydott/quickjs/tree/delphi)
carries the embedding and debugging extensions and the native JSX parser and optional Storage module
adapted from [quickjspp](https://github.com/c-smile/quickjspp).
Each DelphiLIBQuickJS commit pins its exact engine revision in Git.

## Build

### Prebuilt objects

The checkout includes `quickjs2.o` and `qjs_port.o` for each target.

- Win32 uses x86 COFF objects in `lib/win32`.
- Win64 uses x86-64 COFF objects in `lib/win64`.
- Linux64 uses x86-64 ELF objects in `lib/linux64`.

The earlier [first_public_version release](https://github.com/alexeydott/delphilibquickjs/releases/tag/first_public_version)
includes a ZIP for Win32 and Win64.

### Build from source

#### Windows

Use Python 3.10 or later, MinGW-w64 GCC with 32-bit and 64-bit support, and Delphi
with `dcc32.exe` and `dcc64.exe`. The GCC distributed with Strawberry Perl works
for both targets. To rebuild the engine objects, create the local Python
environment and run the build script.

```powershell
git submodule update --init --checkout -- vendor/quickjs
python -m venv .venv
.\.venv\Scripts\python.exe scripts/build.py             # Build both architectures
.\.venv\Scripts\python.exe scripts/build.py -a win64 -v # Verbose Win64 build
.\.venv\Scripts\python.exe scripts/build.py --repro     # Compare two builds byte for byte
```

The build writes `quickjs2.o` and `qjs_port.o` to `lib/win32` and `lib/win64`.
The toolchain, flags and input hashes are recorded in
`build/report/build-report.json`. Bash users can pass the same options to
`scripts/build.sh`.

#### Linux x86-64

Use Python 3.10 or later, GCC and GNU binutils on Linux x86-64 or in WSL.
With the submodule initialized, run from the checkout root.

```bash
python3 scripts/build.py -a linux64 --repro
```

From Windows PowerShell, run the same command in the default WSL distribution.

```powershell
wsl.exe --exec python3 scripts/build.py -a linux64 --repro
```

The output is `lib/linux64/{quickjs2.o,qjs_port.o}`. The build report with
compiler flags and SHA-256 hashes is `build/report/build-report-linux64.json`.
Use the same GCC and binutils versions when comparing binary hashes.

### Reproducing and updating the engine

Run `python scripts/sync_vendor.py --check` to verify the pinned revision and a
clean engine tree. Running the script without arguments initializes or restores
the pin. `--offline` uses locally available Git objects. Cloning the parent with
`--recurse-submodules` also initializes the engine. Use the same MinGW-w64 GCC
and binutils versions to compare a rebuild with the checked-in objects.

To integrate a release, start the fork's `delphi` branch at the tested pin and
merge the desired Bellard commit. Reconcile the embedding hooks with the new
engine API. In the fork run `make -j4 CONFIG_JSX=y CONFIG_DEBUGGER=y all` and
`make CONFIG_JSX=y CONFIG_DEBUGGER=y test` on Linux. In the parent run
`python scripts/build.py --repro` on Windows and
`python3 scripts/build.py -a linux64 --repro` on Linux. Run the Delphi suites
for all three targets before publishing.
Push the tested engine commit first, then record it with `git add vendor/quickjs`
and commit the gitlink in the parent.

Bytecode is tied to the engine version and build options. Recompile stored scripts
from their sources after an upgrade. For data that must survive engine changes,
use a versioned interchange format.

## Use from Delphi

Add `src` to the project's unit search path and include `QuickJS` in the
`uses` clause. Supply the absolute `lib/<target>` directory in the compiler's
object search path (`-O` or `DCC_ObjPath`). Windows projects two directories
below the binding root, such as `examples/simple`, can also use the relative
paths in `src/quickjs.objects.inc`. Linux64 uses `dcclinux64.exe` with the
Linux SDK library paths. See the [external debugger example](examples/debugger/).

```pascal
uses System.SysUtils, QuickJS;

procedure Run;
var
  factory: IJSFactory;
  ctx, queried: IJSContext;
  identity: IUnknown;
begin
  factory := QuickJSFactory;
  ctx := factory.NewContext;
  identity := ctx;
  if not Supports(identity, IJSContext, queried) then
    raise Exception.Create('IJSContext unavailable');
  queried.RegisterFunction('add',
    function(const Host: IJSContext; const This: IJSValue;
      const Args: array of IJSValue): IJSValue
    begin
      if Length(Args) <> 2 then
        raise EArgumentException.Create('add expects two arguments');
      Result := Host.NewInteger(Args[0].AsInteger + Args[1].AsInteger);
    end, 2);
  Writeln(ctx.Eval('add(40, 2)').AsInteger);  // 42
end;
```

Each public interface has its own IID. Successful `QueryInterface` and
`Supports` calls preserve the object's `IUnknown` identity. An unsupported IID
returns `E_NOINTERFACE` from `QueryInterface`. Catch script errors with
`on E: EQuickJSScript`. To keep the message, script name and stack after the
`except` block, obtain a diagnostic snapshot with `Supports(E, IJSErrorInfo, Info)`.

The public API and internal binding units include English XMLDoc. To generate
one XML file per unit, create an output directory and pass `--doc` and
`-NX<directory>` to the Delphi compiler. RAD Studio 12 omits comments on simple aliases of
RTL types from its XML. Run `scripts/check_xmldoc.py --restore-rtl-aliases <directory>`
to include their source comments. The test runner does this automatically.

## Ownership and lifetime

- An `IJSValue` retains its context, and an `IJSContext` retains its runtime.
  Assigning an interface to another variable keeps the same object alive.
  Setting a variable to `nil` or letting it go out of scope releases that reference.
  Use `Clone` when you need a separate native reference to the same JS value.
- The receiver and arguments in a Delphi callback are owning `IJSValue`
  references. You can retain an argument or return `Args[i]` directly.
  Returning `nil` produces JavaScript `undefined`.
- A registered JS function retains its Delphi closure and optional `Owner`.
  Use the context passed to the callback (`Host` above) and the `Sender` passed
  to a debugger callback. Capturing the owning context or one of its values can
  form a reference cycle. Delphi anonymous methods declared in the same routine
  can share a frame containing captured variables. If a capture is necessary,
  remove the handler or clear the captured reference at shutdown.
- QuickJS releases a host function's callback slot when it collects the function.
  Its finalizer and the destructor of an `Owner` released there run inside the
  collector. Calling back into the engine from either is unsafe.

## RTTI bridge

`IJSRtti` exposes public and published properties and methods for which Delphi
emits extended RTTI. For example, given a service with a `Name` property and a
`Greet` method:

```pascal
var bridge := QuickJSFactory.Rtti;
bridge.Expose(ctx, myService, 'service');
Writeln(ctx.Eval('service.Name = "new"; service.Greet("JS")').AsString);
```

**Who owns the service depends on the argument to `Build` or `Expose`.** Passing
a Delphi object's `IUnknown` retains that interface while JS keeps the wrapper
or an extracted method. Passing a `TObject` borrows the instance. The application
must keep it alive for every call from JS. A nested object returned by a
class-typed property is also borrowed.

Each context has a weak wrapper cache. Repeated exposure of the same instance
returns the same live JS wrapper. `Release(ctx, Obj)` evicts one entry and
`ReleaseAll(ctx)` evicts all entries in that context. Existing wrappers and
extracted methods remain callable. Cache operations follow the context's thread
rules.

A derived member takes precedence over an inherited member of the same name.
For overloads declared in one class, the last method registered under the name
is exposed. Calls require all declared parameters and ignore extra JS arguments.
The bridge skips constructors, destructors, lifecycle methods, methods with
`var` or `out` parameters, and members with unsupported types.

The bridge converts strings, characters, Booleans, ordinal types and
floating-point values. It checks integer and enumeration bounds and rejects
fractional inputs for those types. Reading an `Int64` or `UInt64` yields a JS
`number` in the safe integer range (±(2⁵³ − 1)) and a `bigint` outside it. Use
a BigInt literal such as `9007199254740993n` to write a large integer exactly.

## Threads and promise jobs

For parallel execution, call `QuickJSFactory.NewContext` in each worker. Each
call creates a private runtime on the calling thread. Contexts created with
`rt.NewContext` share that runtime's heap and promise job queue. Values can pass
directly between those contexts. To transfer data between runtimes, serialize
the value in the source context and deserialize the bytes in the destination.

For one persistent JS environment accessed by several threads, create an
`IJSSharedContext` and put each complete operation inside `Execute`:

```pascal
var session := QuickJSFactory.NewSharedContext;
session.Execute(procedure(ctx: IJSContext)
  begin
    ctx.SetGlobalProperty('counter', ctx.NewInteger(0));
  end);

// Each worker can now perform an increment and read its result in one call.
session.Execute(procedure(ctx: IJSContext)
  begin
    answer := ctx.Eval('++counter').AsInteger;
  end);
```

`Execute` serializes callers and allows nested calls on the same thread. Read a
retained shared-context value inside another `Execute`. Calling JS from a thread
that does not own the runtime, or outside `Execute` on a shared context, raises
`EQuickJS`.

Each thread should hold its own interface reference. Releasing the last reference
from another thread is supported. Native cleanup is synchronized with execution.
Synchronize access to any Delphi interface **variable** that multiple threads
read and write. Waiting inside `Execute` for a worker that needs the same
context can deadlock.

`rt.RunJobs` drains the runtime's queue, including jobs belonging to sibling
contexts. Destroying a context cancels its remaining jobs. Call `RunJobs` before
releasing that context if the jobs need to finish.

## Promises and worker delivery

Use `IJSPromiseContext` on a context to create a native Promise. `NewDeferred`
returns an `IJSDeferred` ticket and writes the JS value to a separate `out`
parameter. Keep the JS value on the consumer side. Hand the ticket to a worker.
`Resolve` accepts a Delphi string, an `Int64` as a JavaScript Number, or a
same-runtime `IJSValue`. `Reject` accepts text or a same-runtime JS value.
Retain an existing value in the worker's own interface variable when passing it.
The queue preserves JS object identity across contexts on the same heap.
A queued JS payload retains its native value. Keep its originating Delphi
context alive separately if its callbacks or pending jobs must still run.

```pascal
Ticket := (Ctx as IJSPromiseContext).NewDeferred(Promise);
Ctx.SetGlobalProperty('answer', Promise);
// Worker thread, with its own reference to Ticket
Accepted := Ticket.Resolve(42);
// Owning thread, or inside Shared.Execute
Ctx.Runtime.RunJobs;
```

**Submission and delivery.** The first successful submission returns `True`
and sets the ticket to `dsQueued`. Subsequent calls return `False`. Producers
use a mailbox lock independent of the engine and return immediately after
enqueueing. The runtime pump invokes the resolving function in the destination
context, then JS runs its reactions as microtasks. A delivered resolver can
adopt a still-pending thenable. Inspect `IJSPromise.State` and
`TryGetSettlement` for the actual JS result, including a rejection reason
or a fulfilled `undefined`. A native error during delivery sets `dsFailed`
and propagates on the pumping thread.

**Integrating the pump.** Obtain `IJSRuntimeJobs` from the runtime.
`WaitForDelivery(TimeoutMs)` waits for host work and returns false at timeout
or when all context delivery channels are closed. A context with no deferred
operations still has an open channel until closure. Native JS jobs do not signal
this wait. Call `RunJobs(Budget)` regularly from the owning thread or a shared
`Execute` transaction. It alternates host FIFO deliveries and native jobs
when both are ready. Cleanup of an abandoned ticket counts as one delivery.
Zero and nested pumps return zero. A budget counts dispatches, and the runtime
interrupt handler can limit a long individual script. For shared contexts, wait
outside `Execute` so another thread can run the pump or initiate shutdown.

**Closing a context.** `IJSPromiseContext.CloseDeliveries` is idempotent and
runs in the context's execution scope. Final release of the context performs
the same shutdown automatically. The close operation discards unclaimed
requests, releases their payloads and resolver references, and sets their
tickets to `dsClosed`. A late submission returns `False` and `NewDeferred`
raises `EQuickJS`. A call already claimed by the pump completes, including
when its thenable getter closes the channel. Discarding a delivery leaves
its still-observable JS Promise pending and executes no rejection handler.
To report cancellation to JS, explicitly reject and pump before closing.
Sibling contexts keep their own channels. The ticket can outlive both context
and runtime. Ordinary managed JS values, including the separate Promise
returned by `NewDeferred`, retain their context as usual. Dropping an
unsubmitted ticket schedules release of its resolving functions at the next
pump or shutdown.

The [worker example](examples/promises/worker_promise.dpr) sends JSON text
from a worker and reads the fulfilled value on the owner.

## Strict JSON

Query the context for `IJSJson`. `Parse(Text, SourceName)` accepts a complete
JSON document. `TryStringify(Value, Text)` returns true for valid JSON text,
including `null`, or false with empty output when the top-level value has no
JSON representation. Parsing errors, cycles and throwing JS hooks propagate
as `EQuickJSScript`. Both methods use the native intrinsics and preserve JS
number precision rules. Use `Serialize` and `Deserialize` for QuickJS binary
data.

## Byte buffers and exact integers

Obtain `IJSBinary` from the context. `NewUint8Array(Bytes)` copies the Delphi
array into independent JavaScript storage. `CopyBytes(Value)` returns an
independent `TBytes` containing the current bytes of an `ArrayBuffer` or the
visible range of a `Uint8Array` backed by an ordinary `ArrayBuffer`. A valid
empty buffer or view yields an empty array. A detached buffer, an out-of-bounds
view or an unsupported type raises `EQuickJSScript`. Resizing or transferring
the JS buffer after the call leaves the Delphi copy intact. Run each copy on the
owner thread or inside `Execute`. The resulting `TBytes` has normal Delphi
ownership and can be passed to a worker.

`IJSBigIntFactory.NewBigInt64` and `NewBigUInt64` construct primitive BigInts.
Use `Supports(Value, IJSBigInt, Big)` for a value received from JavaScript.
`TryGetInt64` and `TryGetUInt64` return false and write zero for out-of-range
values, including a negative integer requested as unsigned. A JS Number has
already been rounded to its representable precision. To receive an exact ID
from a JSON document, agree on its decimal string representation with the sender.

```pascal
Id := (Ctx as IJSBigIntFactory).NewBigUInt64(High(UInt64));
Ctx.SetGlobalProperty('id', Id);
Writeln(Ctx.Eval('id.toString()').AsString);  // 18446744073709551615
```

## DyBase object storage

Deploy the matching DyBase library beside the executable when the application
uses `IJSStorage`. The Windows build uses the Visual Studio C++ tools and Windows
SDK, and produces `lib/win32/dybase.dll` and `lib/win64/dybase.dll`. The DLL
includes its C++ runtime. The Linux build uses GCC in Linux or WSL and produces
`lib/linux64/libdybase.so`. The supplied binary requires glibc 2.34 or later,
libstdc++ and libgcc_s.

```powershell
python scripts/build_storage.py
python scripts/test.py --skip-build -k storage
wsl.exe --exec python3 scripts/build_storage.py -a linux64
python scripts/test.py --skip-build -a linux64 -k storage
```

Enable file access explicitly for each trusted context.

```pascal
(ctx as IJSStorage).Install;
ctx.EvalModule('import * as s from "storage"; globalThis.openDatabase = s.open;');
```

`openDatabase(path, allowWrite = true)` returns a database handle or `null`
when the file cannot be opened. A writer exclusively owns its file. Multiple
readers can open a clean database. The context owns its open handles. A new
database has `root === null`. Assign an object or array to `root`, then use
ordinary JavaScript properties to edit it. Shared references and cycles retain
their identity. Child records load as accessed. Globally named classes recover
their prototype when the constructor is visible in the reading context.

`db.createIndex(type, unique = true)` creates a B-tree with `integer`, `long`
(signed 64-bit BigInt), `float`, `string`, or `date` keys. Keep the index in the
root graph to reopen it. `set(key, obj, replace = false)` reports success.
`get(key)` returns an object or `null` for a unique index and an array for a
non-unique index. `delete(key, obj)` accepts an omitted object on a unique index.
`clear()`, `length`, `type`, `unique` and `for...of` are available.
`select(min, max, ascending = true, includeMin = true, includeMax = true)`
iterates a snapshot of matching record IDs. Pass `null` for an open boundary.

The storage format covers enumerable own string-keyed data properties, array
elements, booleans, numbers, signed 64-bit BigInts, representable dates and
ArrayBuffers. Functions and enumerable accessors raise a script exception on
commit. Array holes reopen as `undefined`. Legacy quickjspp files encode a
zero-length string field as `null`. New records distinguish empty strings,
`undefined` and `null`.

`db.commit()` persists pending edits synchronously and reports errors. A
collection requests a checkpoint at the next successful outer evaluation, call
or job boundary. `IJSRuntime.RunGC` also checkpoints idle contexts. `db.close()`
commits edits and detaches materialized objects. Index operations and iterators
require an open database. Context teardown attempts a final commit and rolls
back a database if that attempt fails. Use explicit `commit()` or `close()` when
the application needs to observe a write failure. Keep database files under
application control. Storage uses the native DyBase file reader.

The optional backend uses the DyBase variant shipped by quickjspp at
`aef8e4e763915c7d3a4046b8047124480c6416e6`. The original Garret 0.21 release
uses a three-argument `dybase_open` and different field type codes. Build its
standalone reference DLLs from the original archive with the command below.
The script verifies the ZIP SHA-256, compiles the five source files and runs an
indexed write and reopen in separate native processes on each architecture.
The DLLs are written to `build/dybase-021/{win32,win64}/dybasedll.dll`.
[DyBase 0.21 source archive](http://www.garret.ru/dybase-021.zip)

```powershell
python scripts/build_storage.py --reference-archive build/dybase-021.zip
```

## JSON modules

Install a host callback with `(Ctx as IJSModules).SetResourceLoader(Loader)`.
It receives the normalized module name and the requested `TJSModuleKind`.

| Import | Kind | Source supplied by the loader |
| --- | --- | --- |
| `import { x } from "mod"` | `mkJavaScript` | ES module source |
| `import cfg from "mod" with { type: "json" }` | `mkJson` | Strict JSON text exported as `default` |
| `import("mod", { with: { type: "json" } })` | `mkJson` | The same JSON resource, resolved asynchronously |

Return true only for name and kind combinations your application serves.
The binding uses the import attributes to select the format. File extensions
have no special meaning. Unsupported attributes and type values fail. QuickJS
caches by normalized name and attributes within each importing context. Static
and dynamic JSON imports share the same exported object there. Pump
`Runtime.RunJobs` to finish a dynamic import and inspect its Promise for errors.

The runtime has one active loader. Installing another releases its predecessor.
Setting the loader to `nil` uninstalls it. Releasing the installing context also
removes its active registration. Avoid capturing that context in the callback.
Existing `IJSContext.SetModuleLoader` callbacks continue to supply JavaScript.

## Promise rejection notifications

Obtain `IJSRejectionEvents` from the context whose transitions you want to
observe. Tracking is off by default. `TrackRejections(Capacity)` starts an
empty bounded FIFO. Reconfiguring it discards pending entries and resets
`DroppedRejections`. A capacity of zero disables it.

After evaluation or a job-pump slice, call
`TryReadRejection(out Promise, Reason, Handled)` in the context execution scope.
`Handled = False` records a rejection that had no handler at that instant.
Attaching a handler later produces a second event with `Handled = True`. Both
carry the same native Promise and original JS reason, including `undefined`.
A handler already attached before rejection produces no unhandled event.
Applications choose when to log, correlate the two transitions or ignore them.
Reading the queue leaves the job queue and Promise state untouched.

The native runtime hook records transitions in the context QuickJS supplies for
each notification. Sibling contexts have independent queues. The queue holds
native Promise references until read, reset or context destruction. Returned
values follow normal `IJSValue` ownership. When the queue is full it keeps the
oldest entries and increments `DroppedRejections` for each newly missed event.
A nonzero count means the observed history may contain an unpaired transition.

The [interchange example](examples/interchange/interchange.dpr) imports JSON
packet metadata, copies a byte subview and observes a rejected 64-bit packet ID.

## Debugger

Attach one debugger per context. The debugger retains the context. Enable it
before compiling or evaluating the script so that the engine records source lines.

```pascal
var dbg := QuickJSFactory.NewDebugger(ctx);
dbg.AddBreakpoint('app.js', 3);
dbg.OnLine :=
  procedure(const Sender: IJSDebugger; const FileName: string; Line: Integer; PC: Pointer)
  begin
    if Sender.BreakpointHit then
      Writeln(FileName, ':', Line, ' depth=', Sender.StackDepth);
  end;
dbg.Enable;
ctx.Eval(source, 'app.js');
```

Inspect `StackTrace`, `Locals` and `Closures` inside `OnLine`. With
`PauseOnBreakpoint` enabled, a matching breakpoint blocks the script thread
until it resumes or `PauseTimeout` expires. The default is 60,000 ms. Zero
waits indefinitely. Another thread holding an `IJSDebugger` reference can read
`Paused` and call `Resume` or `Abort`. An abort wakes a paused script and
interrupts the active run at the next engine check. The request is scoped to
that run. The application's runtime interrupt handler can operate alongside the
debugger.

### Statement breakpoints and live expressions

Query `IJSDebuggerEx` with `Supports` on the interface returned by
`QuickJSFactory.NewDebugger`. Enable the debugger before compiling. `OnSource`
runs after a successful instrumented compilation, before any of its code runs,
including when `Eval` compiles and executes in a single call. The copied map
includes positions inside functions that have yet to run. `TryGetSource`
retrieves a map already published to this debugger. Each compilation gets its
own ID, even if the same name is used again. Deserializing compiled code gets
a new ID. After reattaching to an instrumented context, `EvalCompiled` or the
first precise position reached in a surviving handler republishes the full map
with its existing ID. `OnSource` can bind breakpoints before the first precise
position is delivered, even after the top-level compiled value has been freed.

The engine writes executable bytecode version 7 and can load version 6 from
the previous build. Recompile scripts from source to apply the updated class
and declaration semantics. Version 5 executable bytecode requires recompilation.
For plain data, `IJSContext.Deserialize` reads versions 5 and 6, and
`IJSContext.Serialize` writes version 6.

`AddBreakpoint` binds an exact position in the map. Lines and columns start at
one. Columns count UTF-16 code units, so a tab counts once, a Cyrillic letter
in the BMP counts once and a surrogate pair counts twice. CRLF advances one
line. A position with no statement returns `False`. Whitespace, comments,
empty statements, block braces and hoisted function declaration headers have
no position of their own. Optimized-away code can lack a position as well.

`OnPosition` runs before every visit, including repeat visits in a loop. Its
return value requests a step stop. `OnStop` runs once per visit, in priority
order `debugger;`, exact breakpoint, then step. Use `Frames(Stop.Id)` to compare
the top activation ID and the stack between visits. For Step Into, request
the next visit. For Step Over, request the next visit in the same activation
or a caller after it returns. For Step Out, request the next visit with the
original activation absent. For Run to Cursor, compare the source ID and
coordinates. Breakpoints always stop before the statement.

`EvaluateInFrame(Stop.Id, FrameIndex, Expression)` evaluates in the frame's
lexical scope. Frame indices start at zero and include native calls. Native
frames reject evaluation. An assignment changes the running frame. A thrown
watch error becomes `EQuickJSScript` and the callback can catch it, evaluate
another watch, then return to continue. Side effects completed before an
error still apply. Watch execution suppresses debug callbacks. Stop tokens
expire when the position callback pair returns or the debugger is resumed,
aborted or disabled. Read frames and evaluate watches on the thread executing
the callback. A returned `IJSValue` retains its context normally.

Debug compilation retains lexical bindings for inspection, including bindings
that regular compilation can optimize out. This can extend the lifetime of
objects reachable through those bindings and affect `WeakRef` observations.

The [standalone debugger example](examples/debugger/qjs_debugger.dpr) binds a
point in `OnSource`, reads and writes a local in `OnStop`, then checks the
result of the continued invocation. The [example build commands](examples/debugger/README.md)
cover direct DCC for all three targets and MSBuild for Windows.

## Tests

The engine fork documents its 17 Test262 fixes, the two conflicting staging
expectations and the commands for reproducing the full run.
[QuickJS conformance notes](https://github.com/alexeydott/quickjs/blob/7344073048a93d21e25c03c4562e6026165d59b2/doc/test262-conformance.md)

```powershell
.\.venv\Scripts\python.exe scripts/test.py             # Build the engine and run four suites per architecture
.\.venv\Scripts\python.exe scripts/test.py --skip-build # Reuse the existing C objects
.\.venv\Scripts\python.exe scripts/test.py -a win64 -k smoke
.\.venv\Scripts\python.exe scripts/api_coverage.py
```

`test.py` searches the installed RAD Studio toolchains. Set `QJS_DCC32` and
`QJS_DCC64` to compiler executable paths to select a particular installation.
Executables and DCUs go into `build/test/<arch>/`. A successful exit requires every
selected suite to pass. The DUnitX build also emits XMLDoc to
`build/test/<arch>/xmldoc/`. The runner checks the summaries of public types,
members, record fields, overloads and enum values in every Delphi unit in
`src/`, including the native ABI and the port callbacks. To check existing XML:

```powershell
.\.venv\Scripts\python.exe scripts/check_xmldoc.py build/test/win64/xmldoc
```

The Linux64 runner cross-compiles on Windows and executes the binaries in WSL.
Set `QJS_DCCLINUX64` to select the compiler and `QJS_LINUX_LIBPATH` to the
Windows paths of the Linux SDK's library directories, separated by semicolons.
When the SDK requires a sysroot, set `QJS_LINUX_SYSROOT`. Set `QJS_WSL_DISTRO`
to select a distribution other than the WSL default.

```powershell
$env:QJS_DCCLINUX64 = 'D:\Embarcadero RAD Studio\23.0\bin\dcclinux64.exe'
$env:QJS_LINUX_LIBPATH = 'D:\SDKs\Linux\lib\x86_64-linux-gnu'
.\.venv\Scripts\python.exe scripts/test.py -a linux64 --skip-build
```

- **Smoke** exercises the C ABI and native binding.
- **DUnitX** exercises the interfaces, RTTI, debugger, host callbacks, modules,
  promise jobs and serialization. Thread tests cover both independent runtimes
  and concurrent updates to one shared counter.
- **Storage** opens a separate database on each of four workers. A debugger
  watch edits a persistent record in a live frame. The script resumes and
  commits, and a fresh context verifies the value on disk. Build the matching
  DyBase library with `scripts/build_storage.py` and include `storage` in the suite list
  to run these checks.
- **Heap** runs in a separate process. Four workers stay alive across both
  measurements. After warm-up they complete 256 independent runtime lifecycles
  with an RTTI call, a live debugger assignment and a JS buffer, and perform
  256 shared-context updates.
  A control allocation checks that the Delphi live-block counter responds. The
  measurement covers allocations tracked by the Delphi memory manager. Process
  RSS and third-party allocators are outside its scope.

`api_coverage.py` checks which public interface member names occur in managed
API test sources. The threshold is 90%. This source-level check groups overloads
and cannot distinguish same-named members or measure executed lines.

### Reproduce a fuzz run

The `fuzz` suite uses a deterministic generator. Each case exercises property
keys, Unicode text (including embedded nulls), host callbacks and data
serialization across runtimes. A separate sequence models ownership in Delphi
while JS handles are cloned, released, shared between sibling contexts and
collected. The boundary checks cover rejected cross-runtime writes, empty
serialization input, a configured heap limit and recovery after an error.

In the same test process, a native runtime first uses an instrumented port
allocator. It checks both ends of each host allocation on size queries, reallocation
and release, and verifies that the runtime releases all its blocks. Independent
controls check that the detector recognizes a changed byte on either side.
This detects changes to guard bytes in the exercised workloads. It does not
detect every out-of-bounds read or every use after free.

```powershell
.\.venv\Scripts\python.exe scripts/test.py --skip-build -k fuzz
.\build\test\win64\qjs_fuzz.exe 20261201 256
```

The arguments are an unsigned 32-bit seed and a case count from 1 to 10,000.
Both are printed at startup. A managed-case failure also reports its one-based
case number. Use the same executable, seed and count to replay the sequence.

## Examples

The examples include a Delphi callback and module loader, a retained RTTI
service method, isolated and shared worker contexts, JSX rendering with Preact
and htm, persistence with dayjs, and coordinate transformations with proj4 and
wkt-parser. The bundled JS libraries and their MIT licenses are in
`examples/lib/`. See the [examples guide](examples/README.md) for build and run
instructions.

## Source layout and platform details

| Path | Contents |
| --- | --- |
| `src/QuickJS.pas`, `src/QuickJS.Types.pas` | Public interfaces, factory, callback types and exception diagnostics |
| `src/QuickJS.Internal.*` | C ABI declarations, Delphi host, context, debugger and RTTI implementation |
| `ports/qjs_port.c`, `ports/qjs_port.h` | Interface between the patched engine and the Delphi host |
| `vendor/quickjs/` | QuickJS Git submodule pinned by the parent commit |
| `lib/win32/`, `lib/win64/`, `lib/linux64/` | Linkable engine and port objects and the optional DyBase library for each target |
| `build/` | Intermediate files, test executables and build reports |

The C99 engine and its C ABI adapters are partially linked into `quickjs2.o`. The
port object, `qjs_port.o`, supplies the allocation and assertion hooks, libc
wrappers and the `QjsPortHost` callback table. The Delphi host uses
`GetMem`/`FreeMem`, supplies time, time zone, logging and fatal-error handling,
and resolves CRT functions through `GetProcAddress` on Windows and `dlsym`
from glibc and libm on Linux.

All runtimes in a process use one port, and
`IJSPlatform.Initialize` is idempotent. The build enables native JSX and the
line debugger. JavaScript has native BigInt, WeakRef and FinalizationRegistry.
BigFloat, BigDecimal and Atomics are unavailable in this embedding.
The RTTI cache uses the native class finalizer to remove collected wrappers.
