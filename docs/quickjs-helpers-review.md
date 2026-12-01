# Delphi helper review for QuickJS 2026-06-04

Reviewed on 1 December 2026 against the pinned QuickJS fork at `0ba79d5`.
The original host baseline was `27aaf6e`. Commit `827acc4` added strict JSON,
native Promise inspection, deferred worker delivery and bounded job pumping.
The subsequent implementation covers byte buffers, checked BigInts, JSON
module imports and rejection notifications. [Public API and ownership rules](../README.md)

## What changed since the March 2021 baseline

| Engine release | Changes relevant to the Delphi embedding | Consequence for the host |
| --- | --- | --- |
| December 2023 | BigInt in the standard build, `Object.hasOwn`, `at`, `findLast`, Unicode update | Preserve exact integers at the Delphi boundary. The collection and string operations are already callable from scripts. |
| January 2024 | Top-level await in modules, `Promise.withResolvers`, array copying methods, grouping, Unicode string helpers, RegExp match indices | A Delphi caller needs a way to observe when module evaluation settles. `EvalModule` and the runtime job queue already supply most of the machinery. |
| April 2025 | WeakRef and FinalizationRegistry, compact BigInt, string ropes, column information, removal of legacy bignum extensions | The upgraded binding already recognizes both BigInt and string representations. Columns can improve diagnostics. Delphi resource ownership still needs deterministic release. |
| September 2025 | JSON modules and import attributes, extended JSON in the CLI, `Promise.try`, `Float16Array`, `RegExp.escape`, `Error.isError`, value printing and property enumeration helpers | Split strict document parsing from module loading. The Delphi host supplies its own module loader and console. |
| June 2026 | Resizable and transferable buffers, Uint8Array Base64/hex, iterator helpers, Set methods, Map/WeakMap upsert, `Math.sumPrecise`, allocation and interpreter optimizations | Copy bytes across the Delphi boundary. Buffer offsets and validity can change after another JS call. Engine performance improvements apply automatically. |

Promises, strict JSON, typed arrays and the rejection-tracker hook already existed in the earlier engine. The recent releases increase their utility. The missing piece in several cases is the managed Delphi API. [Pinned changelog](https://github.com/alexeydott/quickjs/blob/0ba79d5865e0aedacb53679aaba58c85d498c442/Changelog) · [QuickJS embedding manual](https://bellard.org/quickjs/quickjs.html)

## Decisions and trade-offs

| Requirement | Delivered API | Choice and trade-off |
| --- | --- | --- |
| Strict JSON | `IJSJson.Parse`, `TryStringify` | Native parsing and serialization work with replaced globals. Top-level `undefined` has no JSON text. The value `null` serializes to the four-character document. Parse and `toJSON` exceptions reach Delphi. JSON numbers use JavaScript Number precision. |
| Promise inspection and submission | `IJSPromise`, `IJSPromiseContext.NewDeferred`, `IJSDeferred.Resolve/Reject` | The value retains the consumer context. A separate producer ticket accepts the first submission on any worker. The runtime delivers under the execution guard. Closing a channel cancels queued submissions. A native Promise can stay pending through thenable adoption. |
| Job budget | `IJSRuntimeJobs.RunJobs(MaxJobs)` | Host deliveries and JS jobs share a budget across the heap. Zero and nested pumps return zero. A single dispatched job can run arbitrary script. |
| Byte buffers | `IJSBinary.NewUint8Array`, `CopyBytes` | One copy per direction gives each side independent ownership. Reading a view uses its current offset and length and reports detachment or out-of-bounds access. |
| Exact 64-bit integers | `IJSBigIntFactory`, `IJSBigInt.TryGetInt64/TryGetUInt64` | BigInts support the full signed and unsigned Delphi ranges. The C bridge reconstructs a BigInt from the low word and compares it with the original before reporting success. RTTI now uses the same check. Large conversions may allocate a temporary BigInt. |
| JSON modules | `IJSModules.SetResourceLoader` | The host accepts specific name and kind pairs. Strict native JSON parsing preserves data keys such as `__proto__`. The engine handles module identity. The source-only loader still serves JavaScript. |
| Unhandled rejections | `IJSRejectionEvents.TrackRejections/TryReadRejection` | A runtime hook records transitions in bounded per-context queues. Applications read them at chosen points after engine calls. This avoids reentrant Delphi notifications during Promise settlement. Later handlers and FIFO overflow are observable. |

All services are GUID-bearing interfaces available through the factory's
existing contexts and values. [Worker delivery example](../examples/promises/worker_promise.dpr) · [Interchange example](../examples/interchange/interchange.dpr)

## Verification

RAD Studio 12 Release builds and executable checks cover Win32 and Win64.
Regression cases check ownership across copied subviews, resize and transfer,
empty buffers, exact BigInt boundaries, both directions of range overflow,
static and dynamic JSON imports, cache identity, loader replacement, a late
Promise handler, FIFO overflow and sibling-context teardown. A shared-context
worker test passes copied bytes and the maximum UInt64 through rejection
reasons. The heap runner leaves queued notifications for context teardown on
four workers. Seeded fuzz cases compare subviews with independent Delphi byte
slices and unsigned BigInt text with Delphi decimal formatting.

| Check | Result on Win32 and Win64 |
| --- | --- |
| `python scripts/build.py --repro` | Four engine and port objects matched byte for byte across two builds. The symbol check found no unresolved imports. |
| `python scripts/test.py --skip-build` | All eight architecture/suite combinations passed. The compiler emitted summaries for 680 of 680 XMLDoc declaration entries per target. |
| DUnitX built with delphi-compiler-mcp, Release | Each architecture passed 100 of 100 tests in 20 consecutive runs, with zero skipped. |
| `qjs_heap.exe` | Five additional runs per architecture, each with four workers and 256 measured context cycles. Every run ended at the initial live-block count. |
| `qjs_fuzz.exe <seed> 1024` | Seeds 1, 42, 120315 and 20261201 passed on both architectures. The guarded allocator reported zero live allocations at teardown. |
| Examples built with `dcc32` and `dcc64` | All nine console examples ran on both targets. The interchange example preserved packet ID 18446744073709551615 and returned the two expected bytes. |

The original probe on both architectures observed JSON Number input
`9007199254740993` rounding to `9007199254740992`. Promise chains and
top-level await each produced 42 after running jobs. Built-in Uint8Array
Base64 and iterator helpers were callable directly from JS. The Win32 and
Win64 builds exposed `Promise.try`, resizable buffers, `Float16Array`,
`RegExp.escape`, `WeakRef` and `FinalizationRegistry`.

## Other candidates

| Candidate | Assessment |
| --- | --- |
| Base64, hex, Float16Array, iterator and collection methods | Callable from JS today. A separate Delphi method per operation would add conversion costs. The byte helper already addresses the host ownership boundary. |
| Own property keys, debugger columns and diagnostic value formatting | Independent extensions with separate contracts for symbol keys, source offsets and output bounds. |
| WeakRef and FinalizationRegistry | Available to scripts. Delphi resources continue to use reference counting and explicit cleanup. |
| CLI `os` and `std` modules, shared memory, Intl and Temporal | Each would need a host or build policy. The selected changes use the existing Windows engine configuration. |
| Legacy BigFloat and BigDecimal | Upstream removed these extensions. Native BigInt covers the exact integer use case. |
