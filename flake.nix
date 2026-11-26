{
  description = "Tree-sitter major mode for RON (Rusty Object Notation) (Emacs package)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      flake-parts,
      nixpkgs,
      treefmt-nix,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      # Emacs packages are pure Elisp: no ELF binaries, so evaluate on
      # every Linux arch (the grammar is built per-arch by nixpkgs).
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      imports = [ treefmt-nix.flakeModule ];

      perSystem =
        {
          system,
          pkgs,
          lib,
          config,
          ...
        }:
        let

          # Nix sets `lastModifiedDate` for git checkouts, so the version
          # tracks commits.  melpaBuild wants `<version>-unstable-YYYY-MM-DD`.
          stamp = self.lastModifiedDate or "19700101000000";
          date =
            "${builtins.substring 0 4 stamp}-"
            + "${builtins.substring 4 2 stamp}-"
            + builtins.substring 6 2 stamp;

          # Grammar in the Emacs closure, so `treesit-ready-p 'ron` succeeds
          # offline.  `with-all-grammars` would link ~477 parsers (~1.3 GiB).
          emacsPkgs = pkgs.emacs31.pkgs;
          emacsWithGrammars = emacsPkgs.withPackages (epkgs: [
            (epkgs.treesit-grammars.with-grammars (grammars: [ grammars.tree-sitter-ron ]))
          ]);

          src = self; # Nix filters `.git` and untracked paths.

          # Overridable, so a consumer can swap the Emacs or the package
          # set: inputs.emacs-ron-ts-mode.packages.${system}.ron-ts-mode.override
          # { emacs = pkgs.emacs31-nox; }
          ron-ts-mode = lib.makeOverridable (
            {
              # The grammar rides in the Emacs, so this is the argument that
              # moves both.
              emacs ? emacsWithGrammars,
              emacsPackages ? pkgs.emacsPackagesFor emacs,
              melpaBuild ? emacsPackages.melpaBuild,
              # The flake passes this, so a plain import stays explicit.
              version,
            }:
            melpaBuild {
              pname = "ron-ts-mode";
              preferLocalBuild = true;
              inherit src version;

              # melpaBuild propagates this Emacs, so the grammar ships too.
              inherit emacs;

              turnCompilationWarningToError = true;

              meta = {
                description = "Tree-sitter major mode for RON (Rusty Object Notation)";
                longDescription = ''
                  ron-ts-mode provides syntax highlighting, indentation, and
                  Imenu navigation for RON (Rusty Object Notation) files using
                  tree-sitter.

                  Built on Emacs 31's `define-treesit-generic-mode', it supplies
                  Elisp-level font-lock rules (a transcription of the grammar's
                  bundled highlights.scm plus deliberate deviations), simple
                  indent rules, and Imenu settings.  Comment support, parser
                  creation, and `auto-mode-alist` registration come from the
                  generic mode.
                '';
                license = lib.licenses.agpl3Plus;
                homepage = "https://github.com/nagy/ron-ts-mode";
                maintainers = with lib.maintainers; [ nagy ];
                platforms = lib.platforms.linux;
              };
            }
          ) { version = "0-unstable-${date}"; };
        in
        {
          packages.ron-ts-mode = ron-ts-mode;
          packages.default = config.packages.ron-ts-mode;

          # Runs the ERT suite against the *installed* package, not the
          # checkout.  The package build already byte-compiles.
          checks.default =
            pkgs.runCommandLocal "ron-ts-mode-ert"
              {
                nativeBuildInputs = [
                  emacsWithGrammars
                  pkgs.writableTmpDirAsHomeHook
                ];
                # The store copy of test/ is what the glob below expands.
                testDir = ./test;
              }
              ''
                # printf repeats "-l %s" per match.  failglob makes an empty
                # glob a shell error, so the || guard fires even without
                # `set -e'.  Restore the default right after: later commands
                # must keep default glob semantics.  The unquoted $test_args
                # is intentional: the words must split into -l <file> pairs,
                # which is safe because test file names never contain spaces.
                shopt -s failglob
                test_args=$(printf -- "-l %s " "$testDir"/*-test.el) || {
                  echo 'no tests matched test/*-test.el' >&2
                  exit 1
                }
                shopt -u failglob
                emacs --batch \
                  -L ${config.packages.ron-ts-mode}/share/emacs/site-lisp/elpa/ron-ts-mode-* \
                  $test_args \
                  -f ert-run-tests-batch-and-exit
                touch $out
              '';

          # checkdoc and package-lint catch what byte-compilation cannot.
          # They lint test/ too, so tests keep the same header and prefix rules
          # as the code under test.  package-lint needs `ron' registered as a
          # sane prefix: the defgroup is shorter than the file name suggests.
          checks.lint =
            pkgs.runCommand "ron-ts-mode-lint"
              {
                nativeBuildInputs = [
                  (emacsPkgs.withPackages (epkgs: [ epkgs.package-lint ]))
                  pkgs.writableTmpDirAsHomeHook
                ];
                src = self;
              }
              ''
                # The flake source already carries test/, but copy it instead
                # of linting the read-only store tree in place.
                cp -r "$src"/. .
                emacs --batch -l package-lint \
                  --eval '(setq package-lint-main-file "ron-ts-mode.el")' \
                  --eval '(setq package-lint--sane-prefixes (concat package-lint--sane-prefixes "\\|ron"))' \
                  -f package-lint-batch-and-exit \
                  *.el test/*.el
                # checkdoc exits 0 on findings, so gate on non-empty output.
                lint_log=$(emacs --batch -l checkdoc \
                  --eval '(setq checkdoc-arguments-in-order-flag t)' \
                  --eval '(mapc (lambda (f) (checkdoc-file f)) command-line-args-left)' \
                  *.el test/*.el 2>&1)
                if [ -n "$lint_log" ]; then printf '%s\n' "$lint_log"; exit 1; fi
                touch $out
              '';

          # No network-based grammar install needed.
          devShells.default = pkgs.mkShell {
            packages = [ emacsWithGrammars ];
          };

          # The Elisp has no house-style formatter.
          treefmt.programs.nixfmt.enable = true;
        };
    };
}
