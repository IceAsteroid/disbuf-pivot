# Instructions for coding agents

## Read first

- Commands, verification, dependencies, commits, and changelog:
  `CONTRIBUTING.md`
- Terms, prose, and documentation: `docs/DOCUMENTATION_CONVENTION.md`
- Intended behavior: `docs/DESIGN_RULESET.md`
- Emacs action matrix (reference, not normative):
  `docs/DISPLAY_BUFFER_MATRIX.md`

A bare path is a pointer.  Read the matching file before the task.

## Term enforcement

- `docs/DOCUMENTATION_CONVENTION.md` overrides term wording in every
  other file (including `docs/DESIGN_RULESET.md`, `TODO.md`, and source
  files).  Never copy non-conforming wording from another file; flag or
  fix it instead.
- Before finishing any edit to prose, Commentary, docstrings, or commit
  messages, check the diff against `docs/DOCUMENTATION_CONVENTION.md`
  (Core terms, Emacs terms, and Terms not used) and ask the maintainer
  before repeating an unlisted domain noun phrase or long non-term
  phrase, or before introducing a new term.
