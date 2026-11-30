# raylib-spinel

`require "raylib"` for games built with the
[Spinel AOT compiler](https://github.com/rebuilt/spinel-crystalizer), and an
MRI gem that runs the same game under CRuby unchanged.

One game, two engines:

- **Spinel (AOT):** this package provides the whole raylib-bindings API
  surface — raylib, raymath, rlgl, rcamera, raygui, physac — as FFI
  declarations plus C adapters that `spin` compiles into your binary.
- **CRuby (MRI):** the gem delegates to the
  [raylib-bindings](https://rubygems.org/gems/raylib-bindings) gem, so the
  same source runs interpreted with no changes.

## Quick start (CRuby)

```bash
gem install raylib-spinel
```

```ruby
require "raylib-spinel"

include Raylib

Raylib.InitWindow(1280, 720, "raylib [text] example - Hello World")
Raylib.EnableCursor()
WHITE_TEXT_COLOR = Color.from_u8(255, 255, 255, 255)
BLACK_TEXT_COLOR = Color.from_u8(0, 0, 0, 255)
until Raylib.WindowShouldClose
  Raylib.BeginDrawing
    Raylib.ClearBackground(BLACK_TEXT_COLOR)
    Raylib.DrawFPS(10, 90)

    Raylib.DrawText("Hello World", 10, 10, 20, WHITE_TEXT_COLOR)
  Raylib.EndDrawing

  # Break instead of CloseWindow here: closing mid-frame leaves update/draw
  # running against a dead GL context; teardown happens after the loop.
  break if Raylib.IsKeyDown(Raylib::KEY_Q)
end

Raylib.CloseWindow()
```

`Raylib.WindowShouldClose` answers a real boolean on both engines — write
`until Raylib.WindowShouldClose`, not `== 1` (a Spinel `:bool` and an FFI
`:bool` both give `true`/`false`, never an Integer).

No system raylib is needed: raylib-bindings ships prebuilt binaries, and
raylib-spinel's loader calls `Raylib.load_lib` on them by absolute path.
The prebuilt library dlopens OpenGL/GLX/X11 from the operating system
(stock packages everywhere; on NixOS, from a shell like the sibling
hello_raylib checkout's flake). Bundler users: add `gem "raylib-spinel"`
to the Gemfile.

## Quick start (Spinel)

```bash
spin new myapp        # scaffold: spin.toml, bin/myapp.rb, test/, .gitignore
cd myapp
spin add raylib --git https://github.com/rebuilt/raylib-spinel
# or a local checkout: spin add raylib --path ../raylib-spinel

spin run              # compile bin/myapp.rb and run it
```

`spin` compiles the eight carried C adapters against the raylib headers
`pkg-config --cflags raylib` names (`[native] pkg_config` in spin.toml),
then links `-lraylib`.

## Existing raylib-bindings projects

Projects written against the MRI `raylib-bindings` gem need no source
changes: point spin at this package and keep `require "raylib"`. That entry
loads the full gem surface (raylib, raymath, rlgl, rcamera, raygui, physac),
the bundled `ffi` package, and the include-able instance methods, and the
gem's `Raylib.load_lib` / `Raylib.setup_symbols` calls are accepted as
no-ops.

```bash
cd my_existing_game
spin add raylib --git https://github.com/rebuilt/raylib-spinel
spin run bin/my_game.rb   # `require "raylib"` resolves to this package
```

## Where libraylib comes from at run time

- **CRuby:** raylib-bindings' bundled binaries, loaded by absolute path
  (see the quick start above).
- **Spinel:** the link needs a `libraylib` the linker can find
  (pkg-config's `-L`, or a system install), and the produced binary needs
  the library again at run time. The program link carries
  `-Wl,-rpath,'$ORIGIN/../raylib'` (lib/raylib_ffi.rb), so a known-good
  `libraylib.so` vendored into a `raylib/` sibling of the binary always
  wins — that is how the sibling hello_raylib checkout ships the gem's
  build. A distro's runtime-only raylib package is often not enough on its
  own: the loader probes the *unversioned* `libraylib.so`, which
  runtime-only packages frequently do not ship. A source `make install`
  does put one in /usr/local/lib, and nixpkgs' raylib does too.

## Development: generators, audits, corpus

The Spinel surface is generated from the gem's API JSON; the generators keep
the shim layer honest:

```bash
python3 tools/gen_raylib_ffi.py          # ffi_func/wrapper surface + rl_* shims
python3 tools/gen_handle_class_c.py      # handle-class views + Class.size (sizeof)
python3 tools/gen_raylib_include.py      # include-able instance delegators
python3 tools/wrap_handle_producers.py   # wrap Load*/Gen* into view objects
```

Handle classes are GC views (`rl_<X>`: cls_id / payload pointer / owner). Every
shim parameter naming a handle class, by value or by pointer, must unwrap it
(`*RL_TEX(t)`, `RL_IMG(i)`); only flat buffers stay raw. Two audits enforce
that and are safe to run any time:

```bash
python3 tools/check_shim_unwraps.py                # shims + direct decls + undefined symbols
python3 tools/fix_pointer_handle_shims.py --check  # single-struct pointer params unwrapped
ruby tools/check_duplicate_methods.rb              # one definition per module function
```

Verification: `spin test` (headless, MRI-differential expectations) and
`python3 tools/run_gem_corpus.py` (synthetic programs run under CRuby +
raylib-bindings and under Spinel, then diffed; the raylib-bindings examples
with the loader line replaced are compiled to record coverage). The runner
links the gem's libraylib under its SONAME: the system build creates incomplete
FBOs, which shows up as all-zero render-texture readbacks.

Packaging (what each channel ships, and the consumer matrix that proves a
stranger's install works) is measured in `PACKAGING.md`; `ruby
tools/publish_readiness.rb` re-runs the measurement.
