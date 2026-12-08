# Contributing

This is the developer guide for `disbuf-pivot`.  It covers the
repository layout, the commands, verification, dependency boundaries,
commits and history, and changelog entries.  Terms, prose, and
documentation rules are in `docs/DOCUMENTATION_CONVENTION.md`; intended
behavior is in `docs/DESIGN_RULESET.md`.

## The repository

`disbuf-pivot.el` is the package main file and carries the only
`Package-Requires`.  It holds the package's `display-buffer-alist`
entry, its options, the tab prompt and frame prompt, and the mode.

`disbuf-pivot-window-utility.el` holds the window predicates, the
cannot-prompt context checks, the window label overlays and split
functions, the synchronous dispatch prompt menu, and the post-command
selection.

`disbuf-pivot-prefix.el` holds the package prefix commands and the
global minor mode (`disbuf-pivot-prefix-mode`) that remaps the built-in
prefix commands.  The mode uses a keymap; it does not advise
`display-buffer`.

`disbuf-pivot-tab-bar.el` holds the tab candidates, history, tab
selection, and the plain tab reader.

`disbuf-pivot-tab-bar-consult.el` holds the consult tab reader and the
mode that installs it.

`test/` holds the Buttercup tests.  `README.md` describes use;
`CHANGELOG.md` records the incremental changes.  `Makefile`, `Eldev`,
and `.github/workflows/test.yml` hold the checks.

The internal dependency directions are:

```text
disbuf-pivot.el (feature disbuf-pivot)
├── disbuf-pivot-window-utility.el (dp-window-utility)
├── disbuf-pivot-tab-bar.el (dp-tab-bar)
└── tab-bar

disbuf-pivot-tab-bar.el (dp-tab-bar)
├── disbuf-pivot-window-utility.el (dp-window-utility)
└── tab-bar

disbuf-pivot-prefix.el (dp-prefix)
├── disbuf-pivot.el
└── disbuf-pivot-window-utility.el

disbuf-pivot-tab-bar-consult.el (dp-tab-bar-consult, optional)
├── disbuf-pivot-tab-bar.el
└── consult
```

## Commands

```sh
make check           # byte-compile CHECK_FILES, then eldev test
make test            # eldev test only
make checkdoc        # checkdoc each CHECK_FILES entry
make check-consult   # compile, checkdoc, and test disbuf-pivot-tab-bar-consult
make test-consult    # run the disbuf-pivot-tab-bar-consult Buttercup tests
```

- Core checks (`make check` and `make checkdoc`) have no external
  runtime dependency beyond Emacs 31.1 (`eldev` supplies `buttercup` for
  tests); `make check-consult` and `make test-consult` look for
  `consult` under `ELPA`.
- `eldev` must be on `PATH`; the checks call it directly.
- The test files are `core-test.el`, `dispatch-prompt-test.el`,
  `intent-rules-test.el`, `order-test.el`, `display-ask-test.el`,
  `prefix-test.el`, and `tab-frame-test.el`.
- One test file: `eldev test -f order-test.el`.
- One spec:
  `eldev test -f order-test.el "disbuf-pivot display-buffer-alist entry ordering"`.
- CI runs `make check`, `make checkdoc`, and `make check-consult` on
  Emacs 31.1.

## Verifying work

Run `make check`, `make checkdoc`, and `make check-consult` for a code
change.  Report what was verified and what was not.

- Interactive prompts need a pty.  Reproduce with `emacs -Q` and a
  minimal file under `/tmp`.  Never load the user's init or desktop: it
  restores private buffers, and keystrokes can reach them.
- Cite the file and line for a mechanism you read.  Mark a statement
  you have not checked as unverified.
- The tests are under `test/` (including `disbuf-pivot-tab-bar-consult`
  unit tests run by `make check-consult`); live interactive
  `consult--read` preview has no full preview test.

## Dependency boundaries

`disbuf-pivot` does not require `emacs-utils` or `column-popup`;
`emacs-utils` consumes the optional `disbuf-pivot-tab-bar-consult`
library.  `consult` is optional and only `disbuf-pivot-tab-bar-consult`
requires it.  `Package-Requires` in `disbuf-pivot.el` is
`((emacs "31.1"))`; `disbuf-pivot-window-utility.el` implements its own
window label overlays and split functions without `ace-window` or `avy`.
`tab-bar-mode` is needed for tab targets.

Keep that direction.  This repository is separate from `emacs-utils`; do
not make one require the other.

## Commits and history

Commit messages use the terms in `docs/DOCUMENTATION_CONVENTION.md`.

### Atomic commits

- One atomic commit per logical change: the code and the documentation
  of that change in the same commit, so a checkout of any commit shows
  the code and the documentation that describe it.
- A change that touches only documentation is its own commit; unrelated
  changes are separate commits even when they touch one file.
- Stage explicit paths, never a directory.  The user's uncommitted files
  are not yours; leave a file you were not asked to change alone.

### Commit messages

- Wrap commit-message lines at about 72 columns.
- A title describes the current behavior; a body paragraph labels the
  change: a fix uses `Symptom:`, `Root cause:`, and `Fix:`; a feature
  uses `Add:`; a documentation-only change is `docs:` and can label
  `Doc:`.
- Subject type prefixes:
  - `feat:` for a new behavior or option.
  - `fix:` for a correction.
  - `refactor:` for a change that keeps behavior.
  - `docs:` for documentation only.
  - `test:` for a change that only adds or changes tests.
  - `build:` for the build system or dependencies.
  - `ci:` for continuous integration.
  - `perf:` for a performance change that keeps behavior.
  - `style:` for formatting or whitespace only.
  - `chore:` for routine maintenance.
  - `revert:` for a revert of an earlier commit.
- Do not rewrite an existing commit.  A message that violates a rule
  written after it keeps its form.
- An assistant-authored commit ends with a `Co-Authored-By:` trailer
  naming the assistant.

## Changelog

`CHANGELOG.md` entries use the terms in
`docs/DOCUMENTATION_CONVENTION.md`.

- Update `CHANGELOG.md` at the top of `## [Unreleased]` for a
  user-visible or internal change.
- Write one top-level bullet per logical change.  This usually matches
  one atomic commit.  Split a commit containing unrelated changes into
  separate bullets, and combine related incremental commits when
  curating a release.  Leave exhaustive symbol or test inventories to
  `git log`.
- Separate top-level entries with a blank line.  Start each entry with a
  bold label and headline sentence (`- **Label: Summary.**`).  A brief
  top-level entry may omit sub-bullets and place its details directly
  after the bold headline in the same paragraph.  When an entry covers
  several parts of that logical change or grows beyond a short
  paragraph, put those details in 2-space indented sub-bullets under the
  headline (for example, separate sub-bullets for prior symptom, root
  cause, and new behavior).
- Put `### User-visible Changes` first (for package users: observable
  behavior, commands, options, faces, public API, packaging, and
  user-facing docs such as `README.md`).  Put `### Internal Changes`
  last (for developers and contributors: internal helpers and variables,
  refactors, tests, build, CI, and developer docs such as
  `CONTRIBUTING.md` and files under `docs/`).  Omit an empty section.
- User-visible entries use `Add:`, `Change:`, `Remove:`, `Fix:`, or
  `Doc:` as the label.  For incompatible changes (removed or renamed
  public symbols, changed defaults, or a raised Emacs requirement), add
  `(Breaking)` inside the bold label before the colon (for example,
  `- **Remove (Breaking): Summary.**`).
- A user-visible `Fix:` entry leads with the user-visible symptom before
  stating the fix; `Add:`, `Change:`, and `Remove:` entries lead with
  the user-visible behavior before any underlying details.
- The entry names the change, not a commit hash.
- An internal entry may use the subject type name as its label
  (`Refactor:`, `Build:`, `CI:`, `Test:`, `Docs:`); use `Internal:` when
  one type does not fit.
- A pure refactor with no observable effect may be omitted or
  summarized under `### Internal Changes`.
- When one logical change adds entries to both sections, state the
  user-visible effect in `### User-visible Changes` and do not repeat it
  in `### Internal Changes`.  Pair the entries with the same lowercase
  `[tag]` matching `[a-z0-9-]+` directly after the bold headline (for
  example, `- **Fix: Summary.** [tab-frame-transitions]` and
  `- **Internal: Summary.** [tab-frame-transitions]`).  Standalone
  entries omit the tag.  Use a distinct `[tag]` per logical change
  within each `##` version section (check `## [Unreleased]` with a
  search rather than reading past releases).
- When a change corresponds to a GitHub issue or pull request, append a
  Markdown link such as
  `([#12](https://github.com/IceAsteroid/disbuf-pivot/issues/12))` at
  the end of the entry (plain `(#12)` does not auto-link in
  `CHANGELOG.md`).
- Keep clickable reference links at the bottom of `CHANGELOG.md` for
  `## [Unreleased]` and each released `## [X.Y.Z] - YYYY-MM-DD` heading
  (comparing against the previous release tag).

## Documents

- `README.md` -- the user guide.
- `CHANGELOG.md` -- user-visible and internal changes.
- `CONTRIBUTING.md` -- commands, verification, dependencies, commits,
  and changelog conventions.
- `docs/DOCUMENTATION_CONVENTION.md` -- terms, prose, and documentation
  conventions.
- `docs/DESIGN_RULESET.md` -- intended behavior.
- `docs/DISPLAY_BUFFER_MATRIX.md` -- Emacs 31.1 action matrix
  (reference, not normative).
- `AGENTS.md` -- the coding-agent index.
