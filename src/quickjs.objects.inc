// Object files linked into the QuickJS binding.
//
// {$L} paths are resolved against the *project* (.dpr/.dproj) directory,
// not against this unit, and the linker requires the objects in the unit
// that declares the externals - so they must be listed here, inside
// QuickJS.Internal.Api.pas.
//
// The default paths assume the layout of this repository: a project two
// levels below the binding root (tests\smoke, tests\dunitx) and lib\ next
// to src\.  When the binding is vendored into another tree with a different
// layout, adjust the two lines for the target architecture - this file is
// part of your copy of the binding.
//
// Keep in sync with lib/ produced by scripts/build.py.

{$IFDEF WIN32}
  {$L '..\..\lib\win32\quickjs2.o'}
  {$L '..\..\lib\win32\qjs_port.o'}
{$ENDIF}
{$IFDEF WIN64}
  {$L '..\..\lib\win64\quickjs2.o'}
  {$L '..\..\lib\win64\qjs_port.o'}
{$ENDIF}
