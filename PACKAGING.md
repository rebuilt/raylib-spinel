# Packaging and publishing `raylib-spinel`

What it takes to hand this package to somebody who does not have our directory
layout. Measured 2026-10-17 with `spinel 2026.09.12+10525`, `spin` (the
`~/.local/lib/spinel/spin` install), gcc 13.3.0, Ubuntu; **re-measured
2026-11-30, after this box moved to NixOS**, with `spin 2026.10.25+3429
(6c2faa359)` [gcc 16.2.0 (nix)], ruby 4.0.9 (nix), from inside hello_raylib's
devshell (`nix develop ../hello_raylib`) — that shell is now the environment
the gates assume: it supplies pkg-config, the raylib headers and library the
carried C needs, and the libOpenGL/X11 runtimes that raylib-bindings' prebuilt
library dlopens. Bare-shell runs on this box fail those three needs, which is
an environment fact, not a package defect; on a mainstream distro all three
come with the ordinary packages.

## The two channels are different distributions

| channel | what a consumer does | what they get | gate |
| --- | --- | --- | --- |
| **spin** (the package channel, what `require "raylib"` needs) | `spin add raylib --git https://github.com/<repo>/raylib-spinel`, or from the spin index once it is published | a `git clone` of this repo: `spin.toml` (carried C), `raylib.rb`, `lib/` — plus `tools/` and `reference/`, which ride along and are excluded from the C sweep | `spin publish` wants a clean tree, HEAD on a *remote* branch, matching `version`, and a passing `spin test`; it writes an entry to https://github.com/matz/spin-index under a name policy |
| **rubygems** (the MRI channel) | `gem install raylib-spinel` → `require "raylib-spinel"` | only `s.files`: `lib/**/*.{rb,h}`, `raylib.rb`, `raylib-spinel.rb`, `spin.toml`, `README.md`, `LICENSE*` — no `.c`, no `.o` | `gem push`, no test gate |

The spin channel reads **the repository**, the rubygems channel reads
**`s.files`**. Nothing today keeps the two lists honest with each other.

## Measured: the package works from an unrelated directory

A consumer app created in `/tmp`, depending on a clone in another `/tmp`
directory, installed into spin's own package cache:

```bash
git clone --no-hardlinks ~/workspace/ruby/spinel/raylib-spinel /tmp/pkg/raylib-spinel
mkdir -p /tmp/consumer/bin && cd /tmp/consumer && spin init
printf '...' > bin/app.rb          # the preamble from raylib-bindings' examples/template.rb
spin add raylib --git file:///tmp/pkg/raylib-spinel
spin build && ./build/bin/app      # 4 frames, clean shutdown
```

Results:

* `require "raylib"` resolved to our `raylib.rb` out of
  `~/.cache/spin/packages/raylib-0.1.0/`, the eight carried C files compiled from
  there, and the program ran. Nothing in the Ruby layer reaches outside its own
  directory (`__dir__` only). **No sibling-checkout assumption.**
* The preamble real games copy — `Gem::Specification.find_by_name('raylib-bindings').full_gem_path + '/lib/'`
  plus `Raylib.load_lib(...)` (the only `Gem.` idiom in the gem's own examples) —
  died at startup with `uninitialized constant Gem::Specification (NameError)`.
  Under Spinel `Gem` is a module, `Gem::Specification` does not exist, and
  `require "rubygems"` is refused by `--require-gate` (that half is filed
  upstream as matz/spinel#9441). Fixed here: `lib/raylib_compat.rb` answers
  `find_by_name` with an object whose `full_gem_path` is empty, which is safe
  because the path is only ever handed to `Raylib.load_lib`, our no-op. Re-measured:
  the preamble now runs (`consumer preamble: ran 4 frames`).
* `raylib-spinel-0.1.0.gem` built and installed into a scratch `GEM_HOME`
  works for `require "raylib-spinel"` under MRI (loads `raylib-bindings` by
  absolute path, 1005 `Raylib` constants, `Raylib.InitWindow` attached —
  re-measured 2026-11-30 against `raylib-bindings-0.8.5-x86_64-linux`). With
  both gems installed, `require "raylib"` answers **`raylib-bindings`** even
  when ours is the gem being activated: activating ours activates the
  dependency first, so its `lib/` sits ahead of our `.` on `$LOAD_PATH`. That
  is the right outcome — an MRI game gets the untouched gem API
  (`Raylib.load_lib` present, the functions attached by the game's own
  `load_lib` call), and our helper layer loads only through
  `require "raylib-spinel"`. It also means shipping `raylib.rb` in the gem
  changes nothing for MRI users; that file matters where name-based loading
  has no RubyGems competition (a checkout on the load path, or spin's
  package dir), and there the delegation is the point. `listen` is no longer
  a runtime dependency (only the opt-in live-reload branch wants it), and the
  probe needs raylib-bindings present in `GEM_PATH` plus the devshell's
  `LD_LIBRARY_PATH` for the gem's prebuilt library — on a distro those are a
  stock `gem install` and the stock OpenGL packages.
* Re-run against the committed state on 2026-11-30 (post-NixOS migration; the
  2026-10-17 state `afbeec4` was rewritten away when the repo's history was
  recreated, so the GitHub mirror carries a pre-rewrite snapshot — see the
  runbook), from a clone with no build output: the clone carries **zero
  `lib/*.o`** (so the carried C demonstrably compiles from `.c` alone), the
  build prints **zero** "not named by [package] sources" warnings, the app
  runs, and after `spin vendor` a rebuild from `vendor/packages/raylib-0.1.0/`
  builds and runs identically. All three consumption modes — git URL, spin's
  cache, `vendor/` — are green. The carried C now resolves `<raylib.h>` the
  portable way: `[native] pkg_config = ["raylib"]` feeds `pkg-config
  --cflags raylib` into spin's carried-C compile (measured 2026-11-30: the
  compile fails without it on a cc that does not search /usr/local/include —
  the nix gcc does not, which is how the 2026-10-17 "the -I is inert"
  conclusion below turned out to be one-box luck).
* One consumer run in ten hung at 100% CPU through `timeout`'s TERM and
  wedged the matrix on its pipe read (twice on 2026-11-30, different
  sections, unreproducible when the same binary is run by hand; a GL/X
  interaction on the live display is the unproven suspect). The matrix now
  bounds a hung run with `timeout -k` and quotes the run output in the
  failure note.
* The carried C compiles under **bare gcc 16**: with the devshell's
  `-Wno-error=incompatible-pointer-types` patch dropped
  (`CC=cc`), the 2026-11-30 consumer build has no pointer-type errors —
  commit `8f36b06` ("Fix the adapter's view return types and weak-symbol
  externs", 2026-11-16) closed that divergence, and hello_raylib's flake
  `CC` workaround is stale debt in that repo. The remaining diagnostics are
  upstream raygui.h `-Wunused-result` warnings and the adapter's
  intentional null-byte string literals; the program builds and runs.
* `tools/repro/upstream/native_subclass_header_workaround/` was likewise
  re-verified *as an installed dependency* (see "Does this touch draft E?"
  below): pristine fails, workaround works, from `~/.cache/spin/packages/`.

## Run it again: `tools/publish_readiness.rb`

Every measurement above is scripted, so "does the package work for someone
else" is a command, not a memory:

```bash
ruby tools/publish_readiness.rb          # static checks + consumer matrix (~4 min)
ruby tools/publish_readiness.rb --fast   # static checks only (seconds)
ruby tools/publish_readiness.rb --keep   # leave the scratch tree for poking
```

Static gates: the two channels agree on the version; `s.files` ships both
entry points and no build output or dev tree; every `.c` in the tree is
declared carried C or excluded (the invariant behind the consumer-build
warnings); the manifest declares `[native] pkg_config` for the carried C's
headers; no shipped `ffi_cflags` names a machine-local include while the
`$ORIGIN/../raylib` rpath stays. Matrix gates: fresh clone over a git URL
builds and runs the gem-preamble game, `spin vendor` builds and runs from
`vendor/`, and the installed gem answers `require "raylib-spinel"` under
MRI while `require "raylib"` still resolves to `raylib-bindings`. Notes,
never failures: no `origin`, a dirty tree, no xvfb. Wired into
`tools/full_validation.sh` as its last section.

## Publishing runbook

Every step is an external write and needs Nelson's explicit go (`AGENTS.md`
§0). **Routes 1 and 2 were executed on 2026-11-30 with that go**; route 3
(the spin index) remains planned. State after execution: this checkout has
`origin` (git@github.com:rebuilt/raylib-spinel.git), the rewritten `main`
is force-pushed over the mirror's pre-rewrite snapshot, tag `v0.1.0` points
at the tree the gem was built from, and `raylib-spinel 0.1.0` is on
rubygems. `hello_raylib` still has no remote of its own. The `file://`
URLs the matrix uses are what only `spin publish` refuses.

**Step 0 — prerequisites (local, safe, run whenever):**

```bash
ruby tools/publish_readiness.rb   # must be all-PASS (run inside nix develop ../hello_raylib on this box)
spin test                         # the package's own gate, also spin publish's
git status --porcelain            # must be empty; spin publish refuses a dirty tree
```

**Route 1 — own GitHub repo (the other two sit on it):** *executed
2026-11-30.*

```bash
git remote add origin git@github.com:rebuilt/raylib-spinel.git
git push --force origin main      # overwrite the pre-rewrite snapshot (Nelson's repo; the rewrite is local truth)
git tag v0.1.0 && git push origin v0.1.0   # tag the tree the gem is built from
# verify the published channel from a third directory:
mkdir -p /tmp/v/bin && cd /tmp/v && spin init
spin add raylib --git https://github.com/rebuilt/raylib-spinel
spin build && ./build/bin/<app>   # on a headless box: xvfb-run -a
```

The repo is already public, so the 2026-10-17 "cost" note is moot: the tree
it mirrors is WIP material (`tools/repro/` is in it; dependency-free C, but
development scaffolding), and `spin.toml`'s `exclude` already keeps that out
of consumer builds. Verified end to end: the consumer matrix ran from a
clone over a git URL (all three consumption modes green, above), and a
third-directory consumer over the real
`https://github.com/rebuilt/raylib-spinel` URL built and ran after the
force-push.

**Route 2 — rubygems (the MRI channel):** *executed 2026-11-30.*

```bash
gem build raylib_spinel.gemspec
gem push raylib-spinel-0.1.0.gem       # claims the name raylib-spinel; needs rubygems session/OTP
# verify, clean GEM_HOME:
GEM_PATH=/tmp/gh:$(gem env path) ruby -e 'gem "raylib-spinel"; require "raylib-spinel"; p Raylib.respond_to?(:InitWindow)'
```

Executed as planned, under the `dreamthingstrue` rubygems account:
`Successfully registered gem: raylib-spinel (0.1.0)`. The verification
above was run in its strongest form — `gem install raylib-spinel` from
rubygems into a clean `GEM_HOME` (nothing else on `GEM_PATH`), which
resolved and fetched the dependencies the way a stranger's install does
(ffi 1.17.4, raylib-bindings 0.8.5), then `gem "raylib-spinel"` +
`require "raylib-spinel"` attached the surface (`InitWindow` present, 1005
constants) and `require "raylib"` still answered **raylib-bindings**.
A pushed version is burned: retraction (`gem yank raylib-spinel -v 0.1.0`)
hides but does not free it, so 0.1.0 is permanent.

**Route 3 — spin index (claims the name `raylib` in matz's index):**

Needs route 1 (origin + HEAD pushed), `version` in `spin.toml` matching what
publish expects, `spin test` green, clean tree. Then `spin publish`. The name
`raylib` was free in the index when checked — claiming it for an unofficial
binding is a naming decision matz's policy governs and Nelson's call, not
ours by default; opening a `raylib`-named entry is functionally an upstream
interaction (`AGENTS.md` §0). Retraction means asking matz to remove the entry.

**Version bump ritual for any route:** bump `s.version` and `spin.toml`'s
`version` together (the readiness script now gates on their agreement), tag,
push, then push/publish the artifact.

## Open before a real release

1. **~~`s.files` was not the package~~ (fixed).** `raylib.rb` — the entry point
   the README tells games to require — and `spin.toml` were absent from
   `s.files`, and the eight `lib/*.o` build artifacts were in it. The gemspec
   now names `lib/**/*.{rb,h}` plus the entry points, and describes what each
   channel consumes.
2. **~~`lib/*.o` are tracked in git~~ (fixed).** Build output of the committed
   `.c` files: 8 stale binaries on every clone, and they were about to ship in
   the gem. Untracked — `git ls-files 'lib/*.o'` is empty, and the 2026-11-30
   clone measure above carries the zero-object check. The Makefile and spin
   both compile them.
3. **~~`tools/` and `reference/` ride with every clone~~ (fixed).** spin walks
   the package for carried C and warned about the repro programs it found —
   `spin: raylib/tools/repro/upstream/native_subclass_header/thing.c is not
   named by [package] sources and was NOT compiled.` five times, once per
   consumer build. `spin.toml` now declares `[package] exclude = ["tools",
   "reference"]` (globs pruned before the sweep, `spinel/tools/spin.rb`,
   `native_excludes`); re-measured with the older installed spin (+9071): zero
   warnings, program still builds and runs.
4. **~~`-I/usr/local/include` in the generated `*_ffi.rb` files'
   `ffi_cflags`~~ (fixed 2026-11-30).** The 2026-10-17 story was half right:
   spin compiles carried C *itself* (`tools/spin.rb`, `native_objs_for`:
   `cc -O2 <pkg-config flags> -c x.c -I<package dir> -I<spinel headers>`), so
   `ffi_cflags` reaches only the *program's* compile+link, and the `-I` did
   nothing there (the generated TU includes no raylib header). What it hid:
   the carried-C compile had **no declared raylib.h path at all**, and passed
   only because gcc 13 searched `/usr/local/include` by default. This box's
   nix gcc searches no such path, and the 2026-11-30 consumer matrix died at
   `fatal error: raylib.h: No such file or directory` — the package was never
   portable, only lucky. Fixed both ways: `[native] pkg_config = ["raylib"]`
   declares the headers for the carried-C compile (the 2026-10-17 objection
   — two `raylib.pc` files disagreeing on the Ubuntu box — died with that
   box; a consumer's own pkg-config answers, and spin warns and continues
   where pkg-config does not know raylib), and the `-I` is gone from all six
   generated `*_ffi.rb` files while the load-bearing
   `-Wl,-rpath,'$ORIGIN/../raylib'` stays (`AGENTS.md` §K: spin cannot pass
   link flags, so that rpath is how `spin run` finds the vendored libraylib).
   The empty `ffi_cflags ""` lines stay because the generators anchor their
   splice on one being present, and `publish_readiness` gates both halves
   (pkg_config declared; no machine-local `-I`; rpath intact).
5. **~~libraylib at runtime~~ (documented; the measurement stays).** The first
   thing a new consumer hits, and the rule is narrower than "install raylib":
   `ffi_lib "raylib"` (spinel's `packages/ffi/ffi.rb`) dlopens the candidates
   `raylib` and `libraylib.so` — the *unversioned* name, which a runtime-only
   install does not ship (`libraylib.so.600` alone is never found) — and only
   then falls back to probing `libraylib.so` in `/usr/lib`, `/usr/local/lib`,
   `/opt/local/lib`, `/opt/homebrew/lib`. So: a source `make install` works
   (it puts `libraylib.so` into `/usr/local/lib`), a runtime-only package does
   not, and the rpath above is the vendoring hook — put a `libraylib.so` in a
   `raylib/` sibling of the binary's directory, which is how `hello_raylib`
   ships the `raylib-bindings` gem's known-good build. (2026-11-30: the
   `~/.local` and `/usr/local` installs are gone with the Ubuntu box; nix's
   raylib ships the unversioned `libraylib.so`, and the devshell's
   `LD_LIBRARY_PATH` carries it — `hello_raylib/tools/raylib_versions.rb`
   still reports which file wins per build path.) **The README now documents
   the story**: the MRI quickstart (the gem's bundled binaries auto-load via
   raylib_ruby.rb's absolute-path `load_lib`, so no system raylib at all) and
   the Spinel channel's unversioned-name rule above.
6. **~~Publish gates~~ (routes 1 and 2 executed 2026-11-30, with Nelson's
   go).** The GitHub mirror is reconciled (origin configured, rewritten
   `main` force-pushed, `v0.1.0` tagged and pushed), `spin test` is green on
   the current toolchain (7/7, after item 7's adaptation),
   `publish_readiness` is all-PASS inside the devshell, and
   **`raylib-spinel 0.1.0` is on rubygems** (pushed under the
   `dreamthingstrue` account; verified from a clean `GEM_HOME` install, see
   the runbook). What remains open is route 3: `spin publish` for the index
   name `raylib` — free in the index when checked, and claiming it in
   matz's index is a naming decision and Nelson's call (`AGENTS.md` §0);
   retraction means asking matz to remove the entry.
7. **spin 2026.10.25+3429 refuses a bare call through a top-level include.**
   Measured 2026-11-30: every receiverless call through `include Raylib` at
   top level refuses at analyze (`unsupported call ... recv=-`, any arity),
   while the same include inside a class dispatches and the receiver forms
   work; plain self-contained top-level includes (one module, two levels,
   module-method-plus-instance-method) all still compile, so the trigger
   needs this package's surface scale. Green on `2026.09.12+10525`
   (`build/test/gem_entry_test.out`, 2026-10-21). `test/gem_entry_test.rb` now
   exercises its bare-call shapes through a class include (same printed
   output, so the differential oracle is unchanged) and the divergence draft
   is `tools/repro/upstream/issue-g-top-level-include.md` — not filed, per
   §0. Fallout beyond this package: every top-level `include Raylib` scene in
   `../hello_raylib/bin/scenes/` will not compile on this toolchain, and the
   corpus/full-validation runs that compile them are blocked on the same
   upstream fix (or a scene-side move to class includes).

## Does this touch draft E?

The point of the exercise. `native_subclass` from a package installed as a spin
dependency, i.e. in exactly this layout:

```bash
# /tmp/pkg/thing_{pristine,workaround}: the repro as its own package, git init'd
cd /tmp/consumer_thing_workaround && spin build && ./build/bin/app
# methods from a block param -> [7, 8]
# sub.is_a?(Thing)  -> true
# case/when Thing   -> Thing arm
cd /tmp/consumer_thing_pristine && spin build
# fatal error: ../thing.h: No such file or directory
```

The bug reproduces from the cache-installed dependency, and the two-part
workaround (`ffi_cflags "-I" + __dir__ + "/include"`, plus the `sp_<Class>_init`
twin) works there too, with correct `is_a?` / `case` semantics. So the subclass
design `tools/repro/upstream/issue-e-native-subclass-header.md` is written
around is reachable for a published package — which is what makes the
`is_a?`/`case` divergence of the wrapper design (plan item b) worth closing.
Draft E is still not filed.
