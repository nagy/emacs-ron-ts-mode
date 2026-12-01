;;; ron-ts-mode.el --- Tree-sitter major mode for RON (Rusty Object Notation) -*- lexical-binding: t; -*-

;; Copyright (C) 2026  Daniel Nagy

;; This file is free software: you can redistribute it and/or modify
;; it under the terms of the GNU Affero General Public License as
;; published by the Free Software Foundation, either version 3 of the
;; License, or (at your option) any later version.

;; This file is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU Affero General Public License for more details.

;; You should have received a copy of the GNU Affero General Public
;; License along with this file.  If not, see
;; <https://www.gnu.org/licenses/>.

;; Author: Daniel Nagy <danielnagy@posteo.de>
;; Version: 0.1.0
;; Keywords: languages, tools
;; Package-Requires: ((emacs "31.1"))
;; URL: https://github.com/nagy/ron-ts-mode
;; SPDX-License-Identifier: AGPL-3.0-or-later

;;; Commentary:

;; `ron-ts-mode' is a major mode for editing RON (Rusty Object Notation)
;; files using tree-sitter.
;;
;; RON is a data format that closely mirrors Rust's type system.
;; See <https://github.com/ron-rs/ron> for the specification.
;;
;; The tree-sitter grammar is at:
;;   <https://github.com/tree-sitter-grammars/tree-sitter-ron>
;;
;; The grammar ships standard query files (highlights.scm, indents.scm,
;; injections.scm, folds.scm, locals.scm).  Emacs 31's
;; `define-treesit-generic-mode' supplies the parser, the auto-mode
;; entry and the comment syntax, but it loads query files only from
;; ~/.emacs.d/tree-sitter/queries/ron/, which is empty in a normal
;; install.  The font-lock base is therefore the transcription of the
;; grammar's highlights.scm that lives in this file, next to Elisp-level
;; indentation rules and Imenu settings.
;;
;; Setup:
;;
;;   (require 'ron-ts-mode)
;;
;; The mode auto-registers for .ron files.  The grammar is installed on
;; first use only when `treesit-auto-install-grammar' is non-nil (its
;; default asks the user first), so in batch or Nix builds the grammar
;; must already be on `treesit-extra-load-path' or in
;; ~/.emacs.d/tree-sitter/.  Without it the buffer still opens, but
;; font-lock and indentation stay off.

;;; Code:

(require 'treesit)
(require 'treesit-x)

;; ── Customization ──────────────────────────────────────────────────

(defgroup ron nil
  "Support for RON (Rusty Object Notation) files."
  :group 'languages)

(defcustom ron-ts-mode-indent-offset 4
  "Number of spaces for each indentation step."
  :type 'integer
  :safe 'integerp)

;; ── Font-lock ──────────────────────────────────────────────────────

(defvar ron-ts-mode--font-lock-rules
  ;; The grammar's bundled highlights.scm, transcribed as a real feature.
  ;; The transcription comes from tree-sitter-ron
  ;; <https://github.com/tree-sitter-grammars/tree-sitter-ron>, which is
  ;; published under the MIT license; that notice is preserved here while
  ;; the package as a whole stays AGPL-3.0-or-later.
  ;; We do NOT rely on `define-treesit-generic-mode' loading it: that only
  ;; looks in ~/.emacs.d/tree-sitter/queries/<lang>/, which is empty in
  ;; typical installs (see AGENTS.md).  Capture names are converted to their
  ;; treesit-x face counterparts (@constant → font-lock-constant-face, etc.).
  (treesit-font-lock-rules
   :language 'ron
   :feature 'highlights
   '((enum_variant) @font-lock-constant-face
     (struct_entry (enum_variant (identifier) @font-lock-constant-face))
     (struct_name (identifier)) @font-lock-type-face
     (unit_struct) @font-lock-builtin-face
     (string) @font-lock-string-face
     (boolean) @font-lock-constant-face
     (integer) @font-lock-number-face
     (float) @font-lock-number-face
     (char) @font-lock-constant-face
     (escape_sequence) @font-lock-escape-face
     ([ (line_comment) (block_comment) ] @font-lock-comment-face)
     ([ "{" "}" ] @font-lock-bracket-face)
     ([ "(" ")" ] @font-lock-bracket-face)
     ([ "[" "]" ] @font-lock-bracket-face)
     ([ "," ":" ] @font-lock-delimiter-face)
     ([ "-" ] @font-lock-operator-face)
     (ERROR) @font-lock-warning-face)

   ;; Deliberate deviation from upstream: upstream maps boolean → constant;
   ;; we prefer keyword-face.  Applied later with :override t so it wins.
   :language 'ron
   :override t
   :feature 'ron-keyword
   '((boolean) @font-lock-keyword-face
     (negative) @font-lock-negation-char-face)

   ;; Field names: struct fields use a bare identifier child; map keys are
   ;; wrapped in enum_variant (bare identifiers in maps are parse errors).
   :language 'ron
   :override t
   :feature 'ron-field
   '((struct_entry (identifier) @font-lock-property-name-face)
     (map_entry (enum_variant (identifier) @font-lock-property-name-face))))
  "Tree-sitter font-lock rules for RON.
The first feature transcribes the grammar's bundled highlights.scm; the
other two are mode-specific supplements and deviations.")

;; ── Indentation ────────────────────────────────────────────────────

(defvar ron-ts-mode--indent-rules
  '((ron
     ((parent-is "source_file") column-0 0)
     ((node-is "}") parent-bol 0)
     ((node-is ")") parent-bol 0)
     ((node-is "]") parent-bol 0)
     ((parent-is "struct") parent-bol ron-ts-mode-indent-offset)
     ((parent-is "struct_entry") parent-bol ron-ts-mode-indent-offset)
     ((parent-is "map") parent-bol ron-ts-mode-indent-offset)
     ((parent-is "array") parent-bol ron-ts-mode-indent-offset)
     ((parent-is "tuple") parent-bol ron-ts-mode-indent-offset)
     ((and (parent-is "map_entry")
           (not (or (node-is ":") (node-is ","))))
      parent-bol ron-ts-mode-indent-offset)
     (no-node parent-bol 0)))
  "Tree-sitter indentation rules for RON.

The offset slots name the variable `ron-ts-mode-indent-offset' instead of
holding a number.  The indent engine calls `symbol-value' on a symbol in
that slot each time it indents, so the defcustom stays live for buffers,
for `setq-local', for directory-local values, and for `customize'.  Do not
splice the value here: a backquote splice freezes it at load time.")

;; ── Imenu ──────────────────────────────────────────────────────────

(defun ron-ts-mode--imenu-struct-name (node)
  "Return the name of a `struct' NODE (its struct_name), or nil."
  (when (string= (treesit-node-type node) "struct")
    (let ((c (treesit-node-child node 0 t)))
      (when (and c (string= (treesit-node-type c) "struct_name"))
        (treesit-node-text c t)))))

(defun ron-ts-mode--imenu-enum-name (node)
  "Return the name of an `enum_variant' NODE (its identifier), or nil."
  (when (string= (treesit-node-type node) "enum_variant")
    (let ((c (treesit-node-child node 0 t)))
      (when c (treesit-node-text c t)))))

(defvar ron-ts-mode--imenu-settings
  `(("Structs" "struct"
     ron-ts-mode--imenu-struct-name ron-ts-mode--imenu-struct-name)
    ("Enums" "enum_variant"
     ron-ts-mode--imenu-enum-name ron-ts-mode--imenu-enum-name))
  "Imenu settings for RON.
Uses node-type regexes without anchors: `treesit-induce-sparse-tree'
matches them against node types, and the preds filter out nodes without
a name (every RON value is a `struct', so the pred keeps only named ones).
The sparse tree naturally nests nested structs under their parents.")

;; ── Mode definition ────────────────────────────────────────────────

;;;###autoload
(define-treesit-generic-mode ron-ts-mode
  "Major mode for editing RON (Rusty Object Notation) files.

RON is a data format that closely mirrors Rust's type system.
See <https://github.com/ron-rs/ron> for the specification.

This mode provides:
  - Tree-sitter syntax highlighting (the transcribed grammar queries)
  - Scope-based indentation
  - Imenu structural navigation

\\{ron-ts-mode-map}"
  :lang 'ron
  :source "https://github.com/tree-sitter-grammars/tree-sitter-ron"
  :auto-mode "\\.ron\\'"

  ;; Comments
  (setq-local comment-start "// ")
  (setq-local comment-end "")
  (setq-local comment-use-syntax nil)

  ;; Indentation
  (setq-local indent-tabs-mode nil)
  (setq-local standard-indent ron-ts-mode-indent-offset)
  (setq-local treesit-simple-indent-rules
              ron-ts-mode--indent-rules)

  ;; Font-lock
  (when (treesit-ready-p 'ron t)
    (treesit-add-font-lock-rules ron-ts-mode--font-lock-rules)
    (setq-local treesit-font-lock-feature-list
                (treesit-merge-font-lock-feature-list
                 treesit-font-lock-feature-list
                 '((highlights ron-keyword ron-field))))
    (font-lock-flush))

  ;; Imenu
  (setq-local treesit-simple-imenu-settings
              ron-ts-mode--imenu-settings))

;; ── Provide ────────────────────────────────────────────────────────

(provide 'ron-ts-mode)
;;; ron-ts-mode.el ends here
