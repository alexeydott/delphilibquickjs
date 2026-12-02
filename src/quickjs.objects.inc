// Windows object files linked into the QuickJS binding.
//
// {$L} paths are resolved against the *project* (.dpr/.dproj) directory,
// not against this unit, and the linker requires the objects in the unit
// that declares the externals - so they must be listed here, inside
// QuickJS.Internal.Api.pas.
//
// The default paths assume the layout of this repository: a project two
// levels below the binding root (tests\smoke, tests\dunitx) and lib\ next
// to src\. For an external project, add the absolute lib\<target> directory
// to the compiler's object search path (-O or DCC_ObjPath).
//
// Keep in sync with lib/ produced by scripts/build.py.

{$IF defined(WIN32)}
  {$L '..\..\lib\win32\quickjs2.o'}
  {$L '..\..\lib\win32\qjs_port.o'}
{$ELSEIF defined(WIN64)}
  {$L '..\..\lib\win64\quickjs2.o'}
  {$L '..\..\lib\win64\qjs_port.o'}
{$IFEND}
