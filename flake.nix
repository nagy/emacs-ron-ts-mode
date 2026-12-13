{
  description = "Tree-sitter major mode for RON (Rusty Object Notation) (Emacs package)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    /**
      The house Emacs package build, ERT run, lint gate and formatter.
    */
    common.url = "github:nagy/common";
  };

  outputs =
    inputs@{
      flake-parts,
      treefmt-nix,
      common,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        treefmt-nix.flakeModule
        common.flakeModules.treefmt
        common.flakeModules.emacs
      ];

      /**
        Elisp is arch-independent, but the grammar is an ELF library, so
        the outputs stay tied to the platforms the package is built for.
        Declare only the systems the gate builds.
      */
      systems = [ "x86_64-linux" ];

      perSystem =
        { pkgs, ... }:
        let
          /**
            The aggregated form is the only one a wrapped Emacs can see: an
            individual `tree-sitter-*' derivation keeps its library in
            `parser/', and only the wrapper fills `treesit-extra-load-path'.
            `with-all-grammars' would link about 477 parsers (about 1.3 GiB).
          */
          grammar = pkgs.emacsPackages.treesit-grammars.with-grammars (grammars: [
            grammars.tree-sitter-ron
          ]);
        in
        {
          /**
            Everything the imported parts build hangs off this option:
            `packages.<name>`, `checks.<name>`, `checks.lint` and the
            dev shells.  The ERT suite runs inside the package build, and
            the package is also `checks.ron-ts-mode', which is what
            `nix flake check' gates.

            Version, description, licence, homepage and maintainers come
            from the header of `ron-ts-mode.el', and the Emacs floor from
            its `Package-Requires'.
          */
          nagy.emacs = {
            enable = true;
            src = ./.;
            name = "ron-ts-mode";

            /**
              The mode is useless without its parser, so the grammar travels
              with the package: a user's `emacsWithPackages' that installs
              ron-ts-mode links the library and adds it to
              `treesit-extra-load-path'.
            */
            packageRequires = [ grammar ];

            /**
              `packageRequires' reaches the byte-compile, but the ERT phase and
              the dev shell run in the wrapper this part builds from
              `buildRequires' alone, and a suite without the parser skips every
              treesit-dependent test.
            */
            buildRequires = [ grammar ];

            /**
              ERT loads a test file, it does not compile it, so a warning-only
              defect in the suite would only fire on the line that runs.
            */
            tests.byteCompile = true;

            /**
              The defgroup is `ron', shorter than the file name suggests, so
              package-lint cannot derive the prefix.
            */
            lint.prefixes = [ "ron" ];

            /**
              The header summary is one line, so the longer prose lives here.
            */
            meta.longDescription = ''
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
          };
        };
    };
}
