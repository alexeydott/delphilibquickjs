# Delphi helpers for QuickJS 2026-06-04

**Design for review · 1 December 2026.** Based on DelphiLIBQuickJS `27aaf6e` and QuickJS `0ba79d5`. The first release should expose strict JSON, Promise inspection, a host-owned Promise resolver, and a bounded job pump. A second release can add byte buffers and exact 64-bit BigInt conversion. These operations avoid application-specific JavaScript glue and give Delphi callers ownership and failure contracts they can test.

### Implemented decision

The first increment includes strict JSON, native Promise inspection, a bounded
runtime job pump and direct submission from arbitrary Delphi worker threads.
`IJSPromiseContext.NewDeferred(out Promise)` separates the producer ticket from
the Promise that retains the context. Closing the channel cancels queued work.
The approved worker scenario therefore needs no producer-side `Execute`.
The tables below record the initial proposal. The [public contract](../README.md#promises-and-worker-delivery)
and [working example](../examples/promises/worker_promise.dpr) describe the delivered API.

## What changed since the March 2021 baseline

| Engine release | Changes relevant to the Delphi embedding | Consequence for the host |
| --- | --- | --- |
| December 2023 | BigInt in the standard build, `Object.hasOwn`, `at`, `findLast`, Unicode update | Preserve exact integers at the Delphi boundary. The collection and string operations are already callable from scripts. |
| January 2024 | Top-level await in modules, `Promise.withResolvers`, array copying methods, grouping, Unicode string helpers, RegExp match indices | A Delphi caller needs a way to observe when module evaluation settles. `EvalModule` and the runtime job queue already supply most of the machinery. |
| April 2025 | WeakRef and FinalizationRegistry, compact BigInt, string ropes, column information, removal of legacy bignum extensions | The upgraded binding already recognizes both BigInt and string representations. Columns can improve diagnostics. Delphi resource ownership still needs deterministic release. |
| September 2025 | JSON modules and import attributes, extended JSON in the CLI, `Promise.try`, `Float16Array`, `RegExp.escape`, `Error.isError`, value printing and property enumeration helpers | Split strict document parsing from module loading. The Delphi host supplies its own module loader and console. |
| June 2026 | Resizable and transferable buffers, Uint8Array Base64/hex, iterator helpers, Set methods, Map/WeakMap upsert, `Math.sumPrecise`, allocation and interpreter optimizations | Copy bytes across the Delphi boundary. Buffer offsets and validity can change after another JS call. Engine performance improvements apply automatically. |

Promises, strict JSON, typed arrays and the rejection-tracker hook already existed in the earlier engine. The recent releases increase their utility. The missing piece in several cases is the managed Delphi API. [Pinned changelog](https://github.com/alexeydott/quickjs/blob/0ba79d5865e0aedacb53679aaba58c85d498c442/Changelog) · [QuickJS embedding manual](https://bellard.org/quickjs/quickjs.html)

## Proposed public surface

These are proposed signatures. Each new service is an `IUnknown` interface with its own GUID. Context and runtime services are obtained by `Supports` or `QueryInterface` on the existing factory products. Every view of the same object must return the same controlling `IUnknown`. A factory-created context remains sufficient to use the helpers.

| Priority | Delphi contract | Benefit | Cost or observable limit |
| --- | --- | --- | --- |
| First | `IJSJson.Parse(const Text, SourceName: string): IJSValue` and `TryStringify(const Value: IJSValue; out Text: string): Boolean` | Read documents with source-labelled errors and write standard JSON without building source strings or changing globals. | JS numbers use binary64. A top-level `undefined` has no JSON text. Accessors and `toJSON` can execute JS. Cycles and native BigInt can raise. |
| First | `IJSPromise.State` and `TryGetSettlement(out Value: IJSValue): Boolean` | Inspect the actual native Promise returned by `Eval`, `Call` or `EvalModule`. Preserve the original rejection reason, including primitive values. | Pending, fulfilled with `undefined`, and rejected with `undefined` are distinct. A thenable is an ordinary object until JS explicitly assimilates it. |
| First | `IJSRuntimeJobs.RunJobs(MaxJobs: Integer): Integer` | Process a bounded slice of the existing runtime-wide queue in an application loop. Share its context-pinning, error and shutdown logic. | A single job can run arbitrary script. The job count bounds dispatches only. Interrupt policy controls work within a job. An empty queue can coexist with a pending Promise. |
| First | `IJSPromiseFactory.NewDeferred: IJSDeferred` with `Promise`, `Resolve(Value)` and `Reject(Reason)` | Complete a Delphi operation through the native resolving functions. JS callers can use ordinary `await`. | The native pair and context must stay alive until settlement or release. Resolving with another Promise can leave the JS result pending after the resolver has been consumed. |
| Second | `IJSBinary.NewUint8Array(const Bytes: TBytes): IJSValue` and `CopyBytes(const Value: IJSValue): TBytes` | Pass file contents, network payloads and subarrays without JSON, Base64 or per-byte Delphi calls. | One data copy per direction. Define accepted inputs as ArrayBuffer and Uint8Array. Copy a subview's byte range and distinguish zero length from detached storage. |
| Second | Signed and unsigned 64-bit BigInt constructors and checked `TryGetInt64` / `TryGetUInt64` on a BigInt view | Preserve database IDs, counters and bit masks above the Number safe-integer range. `NewInteger` keeps its existing Number semantics. | The native narrowing conversion can wrap. Check type and range explicitly, including negative-to-unsigned and the first values beyond both limits. |

### JSON and Promise semantics for approval

1. **JSON** uses `JS_ParseJSON` with a length-counted, NUL-terminated UTF-8 buffer and `JS_JSONStringify` with default JS semantics. `TryStringify` returns false and clears `Text` only when JS produces `undefined`. A native parsing or serialization exception becomes `EQuickJSScript`. The valid JSON text `null` succeeds. Keep the existing binary `Serialize` and `Deserialize` contracts. Extended JSON and `System.JSON` conversions would require separate format, number and ownership contracts.
2. **Promise identity** is exposed through `Supports(Value, IJSPromise, P)` only for native Promise values. Classify objects using `JS_PromiseState` and test its signed return before converting to a Delphi enum. `JS_PromiseResult` already returns an owned reference. Wrap that reference once. The settlement API returns the fulfillment value or rejection reason according to `State`. Reading it leaves the queue untouched.
3. **Scheduling and ownership** follow the existing runtime guard. An isolated worker sends completion data to the owner thread. With a shared context, a worker enters `IJSSharedContext.Execute` to resolve or reject. Native settlement and microtask execution remain separate. Repeated settlement is idempotent. Clear both resolver references after the first call and cover partial construction, early release and context teardown. External I/O can keep a Promise pending. A blocking `Await` has no sound default scheduling policy for this library.
4. **Job budgets** use zero as a no-op and reject negative values. Budget one must dispatch at most one job across sibling contexts. Keep `IJSRuntime.RunJobs` for existing callers. Prevent a nested pump from bypassing the caller's budget, or document nested pumping as a separate run before exposing this operation.

The binding already offers `EvalModule`, `Compile`, `EvalCompiled`, `RunJobs`, `Serialize` and `Deserialize`. Its current module callback supplies JavaScript source by name. [Public Delphi API](https://github.com/alexeydott/delphilibquickjs/blob/27aaf6ef7bc9a027e8da433afc5a9607b0e9f20e/src/QuickJS.pas) · [Job pump and loader](https://github.com/alexeydott/delphilibquickjs/blob/27aaf6ef7bc9a027e8da433afc5a9607b0e9f20e/src/QuickJS.Internal.Context.pas) · [Pinned native API](https://github.com/alexeydott/quickjs/blob/0ba79d5865e0aedacb53679aaba58c85d498c442/quickjs.h)

## Other candidates

| Candidate | Decision and reason |
| --- | --- |
| JSON modules and import attributes | A useful follow-up for configuration files. Introduce an attribute-aware loader using `JS_SetModuleLoaderFunc2` with an explicit resource kind. Validate the requested type, return the parsed value as the default export, preserve module identity across repeated imports and retain the existing source loader. The CLI also makes filesystem and JSON5 policy choices that belong to each host. |
| Unhandled rejection notifications | Useful for diagnostics. Offer an opt-in runtime observer after the job contract is established. Distinguish newly unhandled and subsequently handled events. Copy or retain the reason if it must outlive the callback. Reporting it as fatal immediately would break scripts that install a handler later. |
| Property keys, debugger columns and value formatting | Small independent follow-ups. Own-key enumeration should define treatment of symbols and enumerability and free the native enumeration table on errors. A debugger column needs an explicit base and verification with multibyte source. Pretty printing should bound output and expose a diagnostic operation separate from program data. |
| Base64, hex, Float16Array, iterators, Set/Map methods, regexp and string utilities | Provide short JS examples. Expose bytes first. Per-method Delphi forwarding would duplicate ordinary JS calls and introduce conversion and callback costs without improving host ownership. |
| WeakRef and FinalizationRegistry | Available to scripts. A JS finalizer cannot promise when a Delphi resource will be released. Preserve the existing RTTI cache and interface ownership. |
| `os`, `std`, Atomics, Intl and Temporal | The Windows build and loader determine availability. Adding OS services or JavaScript shared-memory concurrency would require explicit host and synchronization policy. Optional Intl and Temporal require build and size decisions. |
| BigFloat, BigDecimal, allocator and interpreter changes | BigFloat and BigDecimal were removed upstream. Compact BigInt, the allocator and interpreter optimizations already benefit callers. A legacy numeric implementation would introduce a separate maintenance commitment. |

## Evidence and acceptance tests

A temporary Delphi console probe ran against both published object configurations with RAD Studio 12 (23.0). A Promise chain and a module using top-level await each produced **42** after `RunJobs`. `new Uint8Array([1,2,3]).toBase64()` returned `AQID` and an iterator transform returned `2,3`. Both targets exposed `Promise.try`, `Promise.withResolvers`, resizable buffers, `Float16Array`, `RegExp.escape`, `WeakRef` and `FinalizationRegistry`. The global names `Atomics`, `Intl`, `Temporal` and `std` were undefined. Parsing the JSON number `9007199254740993` produced `9007199254740992` on both targets. These measurements exercise existing JS capabilities. The following tests belong to the proposed Delphi implementation.

- JSON should round-trip Unicode and embedded NUL in a JSON string, reject malformed input with its source name, distinguish top-level `undefined` from `null`, and propagate a throwing `toJSON` or cycle. Test a changed global `JSON` object to verify that the helper still uses the native entry points.
- Promise tests should cover all three states, arbitrary rejection reasons, fulfilled `undefined`, thenable adoption, repeated settlement, an empty job queue with a pending Promise, reentrant callbacks and independent sibling contexts. Assert `IUnknown` identity and rejection of incompatible runtimes. Drive cross-thread tests with events and bounded waits.
- Binary tests should exercise empty, detached, resized and offset subviews. Mutating the source after a copy must preserve the returned bytes. BigInt tests should cover both signed and unsigned limits, one past each boundary, and lossless conversion of an integer above 2^53.
- Run these through the existing Win32 and Win64 DUnitX, XMLDoc, heap and guarded allocation checks. Add one native Promise completion example and one JSON document example using only public interfaces.

**Decision recorded.** Strict JSON, nonblocking Promise inspection and a bounded job pump form the first increment. The dispatcher also accepts direct worker settlement. Buffer copying, checked BigInt conversion, JSON module imports and rejection logging remain candidates for a later increment.
