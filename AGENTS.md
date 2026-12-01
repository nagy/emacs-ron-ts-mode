# AGENTS.md — emacs-ron-ts-mode

## Purpose

`ron-ts-mode`: a tree-sitter major mode for RON (Rusty Object Notation) files,
built on Emacs 31.1's `define-treesit-generic-mode`. Emacs Lisp. Runtime floor:
Emacs 31.1, the release that carries `treesit-x.el`. License: AGPL-3.0-or-later,
while the transcribed upstream queries stay MIT.

## Layout

- `ron-ts-mode.el` — the mode: font-lock rules, indent rules, activation, Imenu.
- `test/ron-ts-mode-test.el` — ERT suite: faces, indentation, Imenu, activation.
- `flake.nix` — the `ron-ts-mode` block of the house `common` input: grammar
  wiring, package build, ERT check, package-lint, checkdoc, devShell, treefmt.

## Build and test

- `nix flake check` — the gate. Run it before done. The package build
  byte-compiles with warnings as errors, byte-compiles the suite and runs the
  ERT tests; `checks.lint` gates package-lint and checkdoc.
- `nix build` — the package.
- `nix develop` — shell with the grammar-enabled Emacs. `nix-shell` no longer
  works.
- `nix fmt` — the house treefmt settings; only nixfmt matches a file here.
- `emacs --batch -L . -l test/ron-ts-mode-test.el -f
  ert-run-tests-batch-and-exit` — fast loop. Run it inside `nix develop`: under a
  plain `emacs -Q` the grammar is missing and every test skips silently.
- One suite per source file, `test/<unit>-test.el`. The ERT phase globs
  `test/*-test.el`, so a new suite needs no flake edit.

## Architecture

File → `define-treesit-generic-mode` (`ron` parser, `auto-mode-alist`, comment
syntax) → the mode body's supplements → font-lock, indent, Imenu.

### Font-lock

The base lives in this package, not in the grammar: the generic mode reads
`highlights.scm` only from `~/.emacs.d/tree-sitter/queries/ron/`, which is empty
here. `ron-ts-mode--font-lock-rules` is a top-level `defvar` so batch
byte-compilation works, and activation adds it through
`treesit-add-font-lock-rules`. Three features:

- `highlights` — the grammar's bundled `highlights.scm` transcribed, its capture
  names mapped to their `treesit-x` faces. No override.
- `ron-keyword` — deliberate deviation: `boolean` to keyword where upstream uses
  constant, `negative` to negation-char. `:override t`.
- `ron-field` — struct field names and map keys to property-name. `:override t`.

### Indentation and Imenu

`ron-ts-mode--indent-rules` covers struct body, map body, array, tuple and map
entries; closing delimiters align to the opener column.
`ron-ts-mode--imenu-settings` lists structs and enum variants, filtering out the
nameless nodes that `treesit-induce-sparse-tree` would otherwise keep.

### Grammar

Upstream: <https://github.com/tree-sitter-grammars/tree-sitter-ron>, 0.2.0.
Bundled queries: `highlights.scm`, `indents.scm`, `injections.scm`, `folds.scm`,
`locals.scm`. Structural facts, verified against the parser:

- `struct_entry` children: bare `identifier`, then the value.
- `map_entry` keys are `enum_variant`-wrapped identifiers (`SomeVariant: 3`) or
  strings. A bare identifier in a map (`b: -2`) parses as `ERROR`, so
  `{ "a": 1, b: -2 }` keeps the second entry a syntax error and paints it with
  the warning face. Grammar behaviour, not a mode bug.

## Rules

- Hold the indent offset slots as the symbol `ron-ts-mode-indent-offset`, never a
  number. The engine resolves the slot with `symbol-value` at indent time; a
  backquote splice freezes the load-time value and silently kills the defcustom.
  Pinned by `ron-ts-mode-indent-offset-is-not-frozen`.
- Apply `:override t` only to `ron-keyword` and `ron-field`, the deviations.
  `highlights` stays without it.
- Keep the two font-lock patterns asymmetric: structs match
  `(struct_entry (identifier) @cap)`, maps match
  `(map_entry (enum_variant (identifier) @cap))`.
- Never silence a byte-compile warning. Fix it. The gate passes a silence.
- The ERT phase runs inside the package build against the byte-compiled
  sources, so `checks.ron-ts-mode` gates exactly the artifact the flake ships.
  There is no separate `checks.default`.
- Use `treesit-grammars.with-grammars` with the single `ron` grammar, never
  `with-all-grammars`: that one links about 477 parsers (about 1.3 GiB).
- Keep the grammar in both `packageRequires` and `buildRequires`. The mode is
  useless without its parser, so it travels with the package; the ERT phase and
  the devShell wrapper are built from `buildRequires` alone, and a suite without
  the parser skips every treesit-dependent test.
- Keep `src = ./.`. The `common` module applies `lib.cleanSource` itself, so a
  second filter here can hide a new file from the checks.
- Do not set `HOME` by hand. `pkgs.writableTmpDirAsHomeHook` gives Emacs a
  per-derivation one.

## Conventions

- Prefix user-facing names `ron-ts-mode-`, internal helpers `ron-ts-mode--`.
- Name font-lock features `highlights`, `ron-keyword`, `ron-field`.
- Name tests `ron-ts-mode-<area>-<behavior>` and helpers
  `ron-ts-mode-test--<name>`, following `toml-ts-cargo-mode`.
- Open every test with `(skip-unless (treesit-ready-p 'ron))`.
- Docstrings: imperative summary for functions, noun phrase for variables.
- Commit messages: imperative subject, no trailing period.

## Open work

- Re-verify mode-activation ordering after any change to how `highlights.scm`
  loads. The mode body runs before `treesit-major-mode-setup`, which builds
  `font-lock-keywords` from `treesit-font-lock-feature-list` at that point.
- Close the `:source`/`:copy-queries` wiring in `ron-ts-mode.el`, or drop the
  `:source` argument. The queries never land where the generic mode looks, which
  is why the transcription exists. (Audit 2026-08, tree-sitter-ron 0.2.0.)
