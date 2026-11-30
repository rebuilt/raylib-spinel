# Draft: a bare call through a top-level include of the raylib surface refuses at analyze

**Not filed.** Nothing is submitted without Nelson's go-ahead
(`AGENTS.md` §0).

**Toolchain:** `spin 2026.10.25+3429 (6c2faa359) [gcc 16.2.0 (nix)]`,
installed 2026-11-07.
**Before:** `spinel 2026.09.12+10525 (8a51e2822)` compiled and ran the same
program — this repository's `build/test/gem_entry_test.out` (and its
`.cruby` oracle, byte-identical) is dated 2026-10-21.

## Summary

A bare — receiverless — call that resolves through a **top-level `include`**
is refused at analyze as an unsupported call, whatever the arity:

```
spinel: test/gem_entry_test.rb:12: unsupported call: node 77499 (CallNode `GetRandomValue`) recv=-/ty-1 argc=2 arg0ty3
spinel: 1 refusal, nothing written
```

`GetRandomValue(0, 100)` (argc 2), `GetFPS()` (argc 0), `is_window_ready`,
`GuiIsLocked`, `rl_get_version` — the same refusal for each, always
`recv=-`. This is the shape every raylib-bindings-style example writes:

```ruby
require "raylib"
include Raylib
InitWindow(1280, 720, "title")     # refused: unsupported call ... recv=-
```

and the shape the corpus actually uses: every scene under hello_raylib's
`bin/scenes/*.rb` opens with a top-level `include Raylib`.

Three controls narrow the trigger:

| shape | 2026.10.25+3429 |
| --- | --- |
| the same bare calls, `include Raylib` inside a class | compiles, dispatches correctly |
| the receiver form (`Raylib.GetRandomValue`) | compiles, runs |
| self-contained toys: one module / a two-level include / a module whose method exists as both a module method and an included instance method, each with a top-level include and a bare call | all compile and run |

So the plain language shape is fine, and the class-include dispatch of the
same surface is fine; the refusal needs the raylib package's *scale*: the
entry splices thousands of defs across reopened bodies of `module Raylib`
(ffi_func-generated module methods, Ruby snake-case aliases, handle-class
`native_method` accessors) plus a ~600-method instance module
(`RaylibInstanceMethods`) included into `Raylib`, which the program then
includes at top level. A minimal self-contained repro of that scale has not
been narrowed yet; the package repro below is exact and small to run.

## Reproduction — the raylib-spinel package

```bash
mkdir app && cd app && spin init
spin add raylib --git https://github.com/rebuilt/raylib-spinel
printf 'require "raylib"\ninclude Raylib\nv = GetRandomValue(0, 100)\nputs v\n' > bin/probe.rb
spin run probe      # spinel: <file>:3: unsupported call ... recv=-/ty-1 argc=2
```

and the controls, same package, one line changed each:

```bash
# control A — the include inside a class: compiles, prints a number
printf 'require "raylib"\nclass G\n  include Raylib\n  def go\n    GetRandomValue(0, 10)\n  end\nend\nputs G.new.go\n' > bin/probe.rb
spin run probe

# control B — the receiver form: compiles, prints a number
printf 'require "raylib"\ninclude Raylib\nputs Raylib.GetRandomValue(0, 100)\n' > bin/probe.rb
spin run probe
```

Under CRuby all three print a number in range; under
`spinel 2026.09.12+10525` all three compiled and ran (the differential test
`test/gem_entry_test.rb` was green, with its oracle output committed in
`build/test/` on 2026-10-21).

## Mechanism candidates

The refusal is a call-plan refusal (the generic "unsupported %s" printer
with `what="call"`, `recv=-`), i.e. the plan ended with no target for the
call. The 2026-09-12 → 2026-10-25 window contains a rework of what a call
*by name* reaches:

- `b6b2e6aed` — *A call by name reaches only the defs that can take its
  argument count* (2026-10-31): `cr_collect_calls` hands
  `compute_reachable` a counted name, and scopes of the name that cannot
  take the count stop being reached.
- `d4bfe9094` — *Codegen asks call_target for a call's target*
  (2026-10-27).

A by-name call at top level whose counted reachability no longer covers the
include'd scope would end with no target and be refused exactly like this;
the class-include path resolves through the mixin rule on a traced class and
is unaffected. The `cr_name_reaches` guard ("not a replaced version, and for
a call on an instance not a class method") is where a raylib-scale name —
defined as a module method by `ffi_func`, as a snake alias, and as an
included instance method — could fall out of the counted set.

## Expected

- A bare call through a top-level include dispatches exactly as the same
  include inside a class does, and as CRuby does. On `2026.09.12+10525` it
  did; every self-contained spelling of the shape still does.
- If something about the surface's scale is genuinely unsupported, the
  refusal should say what and where — `unsupported call: node 77499 ...`
  names no scope, and a TU where 6 other tests compile the same package
  gives no hint of which of the thousands of defs was the one that did not
  answer.

## Fallout on this side (already handled)

`test/gem_entry_test.rb` exercises its bare-call shapes through a class
include (same printed output, so the differential oracle is unchanged); the
top-level shape this draft carries is the one that stopped working.
