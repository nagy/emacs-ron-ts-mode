# AGENTS.md — emacs-ron-ts-mode

## Purpose

`ron-ts-mode`: tree-sitter major mode for RON (Rusty Object Notation) files, built
on Emacs 31's `define-treesit-generic-mode`. Emacs 31 or newer. License:
AGPL-3.0-or-later, while the mirrored upstream queries stay MIT.

## Layout

| File | Ownership |
|---|---|
| `ron-ts-mode.el` | The mode: font-lock rules, indent rules, activation, Imenu. |
| `ron-ts-mode-tests.el` | ERT suite: faces, indentation, Imenu, activation. |
| `flake.nix` | `melpaBuild` package, grammar wiring, checks, devShell, treefmt. |

## Build and test

- `nix flake check` — the gate. It runs the suite against the installed package,
  so the check exercises the shipped artifact.
- `nix build` — the package. Run before done.
- `nix develop` — dev shell with the grammar-enabled Emacs. `nix-shell` no longer
  works.
- `nix fmt` — nixfmt through treefmt. Run it after touching `flake.nix`.
- Single run without Nix: `emacs --batch -L . -l ron-ts-mode-tests.el -f
  ert-run-tests-batch-and-exit`.

## Architecture

### Generic mode and supplements

`define-treesit-generic-mode` provides the base. It creates the `ron` parser, adds
`ron` to `treesit-language-source-alist` with `:copy-queries t`, and optionally
auto-installs the grammar. It only loads the grammar's bundled `highlights.scm`
from `~/.emacs.d/tree-sitter/queries/ron/`, a file missing in this build, so the
generic mode contributes no base font-lock settings. The font-lock base lives in
this package.

The supplemental layers:

- **Font-lock rules** (`ron-ts-mode--font-lock-rules`): a `defvar` holding
  `treesit-font-lock-rules`, kept as a top-level variable so batch
  byte-compilation works. Activation adds it through
  `treesit-add-font-lock-rules`. Three features:
  - `highlights`: the grammar's bundled `highlights.scm` transcribed as a real
    feature, with capture names converted to their `treesit-x` face
    counterparts. Covers enum variants to constant, struct names to type, unit
    structs to builtin, strings, numbers, floats, chars, escapes, comments,
    brackets, delimiters, operator `-`, and `ERROR` to warning.
  - `ron-keyword`: a deliberate deviation from upstream. `boolean` maps to
    keyword where upstream maps it to constant, and `negative` maps to
    negation-char. Applied with `:override t` so it wins over `highlights`.
  - `ron-field`: struct field names (the bare `identifier` child of
    `struct_entry`) and map keys (the `enum_variant`-wrapped identifier of
    `map_entry`) to property-name-face.
- **Indentation** (`ron-ts-mode--indent-rules`): `treesit-simple-indent-rules`
  for struct body, map body, array, tuple and map entries. Closing delimiters
  align to the opener column.
- **Imenu** (`ron-ts-mode--imenu-settings`): structs and enum variants.

### Grammar notes

Upstream: <https://github.com/tree-sitter-grammars/tree-sitter-ron>. Bundled
queries: `highlights.scm`, `indents.scm`, `injections.scm`, `folds.scm`,
`locals.scm`.

Structural detail, verified against the parser:

- `struct_entry` children: bare `identifier`, then the value (`tuple`, `boolean`,
  `string`, ...).
- `map_entry` keys are `enum_variant`-wrapped identifiers (`SomeVariant: 3`) or
  strings. A bare identifier in a map (`b: -2`) parses as an `ERROR` node.

The two font-lock patterns stay asymmetric: structs use
`(struct_entry (identifier) @cap)`, maps use
`(map_entry (enum_variant (identifier) @cap))`.

### Activation

- `define-treesit-generic-mode` handles `auto-mode-alist`,
  `treesit-language-source-alist` and parser creation.
- The mode body sets up comments, indentation, font-lock through
  `treesit-add-font-lock-rules` plus `font-lock-flush`, and Imenu.
- Font-lock guards on `(treesit-ready-p 'ron t)`, so `emacs -Q` without the
  grammar stays safe.
- `treesit-font-lock-feature-list` merges to
  `((highlights ron-keyword ron-field))`.

### Font-lock face assertions

Face assertion tests check `get-text-property` at known positions. Some face
results come back as lists when several rules apply, so a test handles both the
singleton and the list case.

## Rules

- Hold the indent offset slots as the symbol `ron-ts-mode-indent-offset`, never
  as a number. The indent engine calls `symbol-value` at indent time. Never
  splice the value with a backquote (`treesit.el`,
  `treesit--simple-indent-eval`), because splicing freezes the offset at load
  time and turns the defcustom into a silent no-op.
- Apply `:override t` only to `ron-keyword` and `ron-field`, the deliberate
  deviations. Leave `highlights` without it.
- Keep `(require 'treesit-x)`. The macro lives there.
- Keep `Package-Requires: ((emacs "31"))`. That matches where
  `define-treesit-generic-mode` landed in treesit-x.el.
- Do not use `treesit-grammars.with-all-grammars`. It links about 477 parsers
  (about 1.3 GiB). Use `treesit-grammars.with-grammars` with the single `ron`
  grammar, so `treesit-ready-p 'ron` succeeds inside the sandbox. `melpaBuild`
  propagates its Emacs, so the installed closure carries the grammar.
- Do not set `HOME` by hand. `pkgs.writableTmpDirAsHomeHook` gives Emacs a
  writable `$HOME`.
- Keep `src = self` (the filtered flake source) rather than `lib.cleanSource`.
- Do not hand-bump `version`. The flake derives `0-unstable-<YYYY-MM-DD>` from
  `self.lastModifiedDate`, and `melpaBuild` converts it to `YYYYMMDD.0` for the
  installed directory name.
- Note that `treesit-ready-p` reports nil under plain `emacs -Q`. The nixpkgs
  wrapper adds the grammar path to `treesit-extra-load-path`.

## Conventions

- Name font-lock features `highlights`, `ron-keyword` and `ron-field`.
- Name test helpers `ron-ts-mode-test--with-ron-buffer`, following
  `toml-ts-cargo-mode`.
- Call `skip-unless (treesit-ready-p 'ron)` in every test.
- Keep the ERT suite green. It carries 20 tests.

## Open work

Audited 2026-08 against Emacs 31.0.91 and tree-sitter-ron 0.2.0. Items 1, 3, 4 and
6 of the original audit are fixed: the bundled highlights transcription, the dead
font-lock patterns, the boolean to keyword deviation, and Imenu. All 20 tests
pass.

- `:source` stays a no-op in this build. The generic mode appends
  `(ron . ("URL" :copy-queries t))` to `treesit-language-source-alist`, but with
  `:copy-queries` unset the queries never land where
  `treesit-generic-mode-font-lock-query` looks. The font-lock base now comes from
  the `highlights` feature in `ron-ts-mode--font-lock-rules`, so the assumption
  that the grammar ships the queries does not hold.
- Mode-activation ordering stays fragile. The body runs after
  `(treesit-generic-mode-setup lang)`, which only sets up
  `treesit-font-lock-settings` from the never-loaded query, and
  `treesit-add-font-lock-rules` plus `font-lock-flush` run before
  `treesit-major-mode-setup`. This works today. Re-verify after any change to how
  `highlights.scm` loads, because `treesit-major-mode-setup` builds
  `font-lock-keywords` from `treesit-font-lock-feature-list` at that point.
- `map_entry` matches only `enum_variant`-wrapped keys. In `{ "a": 1, b: -2 }`
  the grammar emits `map_entry ("a" : 1)` and `ERROR (b: -2)`, so a bare
  identifier in an inline map stays a syntax error. Quoted keys parse. The `b`
  renders as `font-lock-warning-face` through the `ERROR` to warning rule. This
  is grammar behaviour, not a mode bug, and the code documents it.
- Indent-offset coverage stays closed. `ron-ts-mode-custom-indent-offset` sets the
  offset with `setq-local` after activation and runs `indent-region` on column-0
  input, and `ron-ts-mode-indent-offset-is-not-frozen` re-indents after a second
  `setq-local`. Both fail against the old load-time-spliced rules.
- Decide whether the AGPL-3-or-later license matters for redistribution, since the
  code mirrors upstream tree-sitter-ron's MIT queries.

Priority order:

1. Wrapped-value and engine-driven indent tests. Done.
2. `negative` sign colouring. Resolved, kept negation-char, pinned by
   `ron-ts-mode-font-lock-negative-number`.
3. `:source` and `:copy-queries` Nix wiring. Build-level work, slow to iterate,
   lower priority now that `highlights` is embedded.
4. Re-verify mode-activation ordering if `highlights.scm` loading ever changes.
