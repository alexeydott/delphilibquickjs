# Storage integration tests

Build the engine with `python scripts/build.py` and the optional backend with
`python scripts/build_storage.py`. Run `python scripts/test.py --skip-build -k storage`.
Four workers create independent runtimes and databases, verify file exclusion,
commit and reopen indexed graphs, and exercise index page splits and removals.

To check a database from the original interpreter, build c-smile/quickjspp at
`aef8e4e763915c7d3a4046b8047124480c6416e6` with Storage enabled. Pass a fresh
path to the fixture generator. The reader verifies object fields, shared
identity through an array, and the persistent index using a read-only handle.

```powershell
quickjspp.exe -m tests/storage/quickjspp_fixture.mjs build/legacy.dbs
build/test/win32/qjs_storage.exe --legacy build/legacy.dbs
build/test/win64/qjs_storage.exe --legacy build/legacy.dbs
```
