# Changelog

## [Unreleased]

### User-visible Changes

- Fix: [tab-frame-transitions] stop opening the dispatch prompt when
  making a new tab outside the pivot (for example with `tab-switch` or
  `tab-new`) while `disbuf-pivot-same-window` is `ask` and
  `switch-to-buffer-obey-display-actions` is non-nil.  Previously,
  `tab-bar-new-tab-to`'s intermediate `switch-to-buffer` call for
  `tab-bar-new-tab-choice` triggered the dispatch prompt (and consumed
  an armed package prefix command even when
  `switch-to-buffer-obey-display-actions` was `nil`), and aborting with
  `C-g` discarded the previous tab's window configuration.  Treat
  in-flight tab or frame transitions (`tab-bar-new-tab-to`,
  `tab-bar-select-tab`, `tab-bar-close-tab`, `tab-bar-close-other-tabs`,
  `tab-bar-undo-close-tab`, `make-frame`, and `delete-frame`) as
  cannot-prompt contexts; package prefix commands also skip those
  incidental displays and remain armed for a subsequent display in the
  same command (or disarm on `post-command-hook`).
- Doc: refactor `README.md` into a concise, user-facing guide with seven
  sections (title and tagline, UI at a glance with the inline ASCII
  dispatch prompt illustration, features, installation and setup
  covering `package-vc-install`, `use-package`, `load-path`, and
  optional `disbuf-pivot-tab-bar-consult-mode`, behavior and UI overview
  with tables for effective intent, dispatch prompt keys, and package
  prefix commands plus tab prompt, frame prompt, and pop-up window
  manager pairing, option and face tables with configuration examples,
  and further documentation, checks, naming, and license).  Remove
  internal specification details already documented in
  `docs/DESIGN_RULESET.md` and `CONTRIBUTING.md`.
- Fix: Milestone 6 behavioral fixes and packaging cleanup.  Quote
  `"Reuse window \"<buf>\""` on `[M-c]` when `disbuf-pivot-reuse` asks
  or `inhibit-same-window` with an empty caller's function list finds a
  reusable window on the selected frame that is ineligible in the
  dispatch prompt (and remove the unreachable copy in
  `disbuf-pivot-action--handle-previous-window`).  Mark `[M-c]` inactive
  (`disbuf-pivot-inactive-key`, echo-area rationale `"selected window is
  dedicated"`) for lone `display-buffer-same-window` on a
  dedicated-to-self selected window when `disbuf-pivot-same-window`
  resolves to `ask`, while keeping `[KEY]`, `Default:`, and caller's
  fallback chains active.  Return `nil` (Respect, without prompting and
  without consulting `disbuf-pivot-same-window`) for explicit
  `display-buffer-same-window` when `inhibit-same-window` is nil and the
  selected window is a live non-dedicated side window, leaving dedicated
  side windows undisplayable so they open the dispatch prompt.  Match
  Emacs 31.1's `(or (not (window-dedicated-p win)) (eq buffer
  (window-buffer win)))` predicate in `display-buffer-reuse-mode-window`
  rather than excluding `window-side`, protecting dedicated side windows
  showing another buffer while governing same-buffer or non-dedicated
  side windows under `disbuf-pivot-reuse`.  Remove the unused
  `ace-window` dependency from `Package-Requires` in `disbuf-pivot.el`
  (`((emacs "31.1"))`), rename the Customize `state` tag of
  `disbuf-pivot-tab-bar-show-extra-states` to `"State (index and
  annotations)"`, and make enabling `disbuf-pivot-tab-bar-consult-mode`
  idempotent so re-enabling while active does not overwrite the saved
  `disbuf-pivot-tab-bar-read-function`.
- Doc: add a compact inline ASCII dispatch prompt illustration near the
  top of `README.md` with relative links to `docs/DESIGN_RULESET.md`
  sections 3, 5, and 6; update `README.md` for the Milestone 6 rules and
  zero-dependency packaging; and align wording in `README.md`,
  Commentary, and docstrings with `docs/DOCUMENTATION_CONVENTION.md`
  (including `fixed-place action functions`, `split function`, `window
  configuration`, and full `display-buffer-overriding-action`,
  `display-buffer-base-action`, and `display-buffer-fallback-action`
  variable names outside the dispatch prompt menu).
- Add: Milestone 5c window label annotations and faces.  Append
  informational window label annotations — `(current)` on the selected
  window (including when ineligible or inhibited), `(reuse)` on any
  window in the window label scope displaying the buffer directly or
  matching a non-nil `reuse-indirect` entry (regardless of eligibility
  or `inhibit-same-window`) as well as any window in the scope matched
  by `display-buffer-reuse-mode-window`, and `(current, reuse)` when
  both apply — in the Windows group of the dispatch prompt menu only
  (leaving each window's `[KEY]` overlay clean and omitting `(side)`,
  `(dedicated)`, `(excluded)`, and `(previous)`).  Add the shared face
  `disbuf-pivot-annotation` (`:inherit font-lock-type-face`,
  `:group 'disbuf-pivot`) in `disbuf-pivot-window-utility.el`, have
  `disbuf-pivot-tab-bar.el` require `dp-window-utility`, and style
  `(current)`, `(reuse)`, and `(current, reuse)` with
  `disbuf-pivot-annotation` across frame candidate annotations, the
  state column of a tab candidate annotation, and window label
  annotations.  Drop the `-face` suffix from all seven
  `disbuf-pivot-tab-bar-*` faces (`disbuf-pivot-tab-bar-index`,
  `disbuf-pivot-tab-bar-closed`, `disbuf-pivot-tab-bar-frame`,
  `disbuf-pivot-tab-bar-new`, `disbuf-pivot-tab-bar-buffer`,
  `disbuf-pivot-tab-bar-window`, and `disbuf-pivot-tab-bar-group`),
  with `disbuf-pivot-tab-bar-index` styling `[N]` only in the state
  column of a tab candidate annotation.
- Add: Milestone 5b conditional reuse and same-window options, caller
  buffer info in dispatch prompts, tab prompts, and frame prompts,
  quoted `(frame "NAME")` scope suffixes, and
  `disbuf-pivot-action-functions` customization rules.  Widen
  `disbuf-pivot-reuse` (default `auto`) to also accept
  `(auto . CONDITIONS)` and `(ask . CONDITIONS)` (evaluating
  `buffer-match-p` conditions with the caller's ACTION as the third
  argument so `category` matches; does not apply to package prefix
  commands).  Add `disbuf-pivot-same-window` (default `auto`) accepting
  the same four values (`auto`, `ask`, `(auto . CONDITIONS)`,
  `(ask . CONDITIONS)`), governing both explicit
  `display-buffer-same-window` callers (with `(same window)` dispatch
  prompt default when asking) and the regulated
  `display-buffer-same-window` step in `disbuf-pivot-action-functions`
  (with `(selected window)` dispatch prompt default when asking), while
  `disbuf-pivot-same-window-prefix` remains unprompted when the selected
  window is displayable and `disbuf-pivot-same-window-conflict`
  continues to govern same-window conflicts.  Add `caller-buffer` as the
  first part of `disbuf-pivot-header-info`, rendering
  `Caller buffer: "<name>" [<major-mode>]` above `Caller intent:` across
  all dispatch prompts, and rename the caller intent header label from
  `Caller:` / `Caller (<category>):` to `Caller intent:` /
  `Caller intent (<category>):`.  Add
  `disbuf-pivot-tab-frame-buffer-info` (default `t`; `t`, `nil`, or a
  subset of `(name mode)`) to display caller buffer info inside
  `(caller: ...)` across caller tab prompts, caller frame prompts,
  package prefix commands, and the frame prompt's tab step (leaving tab
  prompts outside the pivot unchanged), and quote the frame name in tab
  prompt scope suffixes as `(frame "NAME")`.  Support uncompiled lambda
  values for single-function `disbuf-pivot-action-functions` and ensure
  `M-b` inside regulated `display-buffer-same-window` exits the entire
  `disbuf-pivot-action-functions` list immediately.
- Add: Milestone 5 package prefix commands, frame candidate annotations,
  informational `(reuse)` markers across all tab prompts at the pivot,
  `reusable-frames` header phrasing, and `C-g` restoration.  Replace
  `display-buffer-override-next-command` in `disbuf-pivot-prefix.el`
  with a dedicated one-shot `display-buffer-overriding-action` wrapper
  that owns the single `window--display-buffer` call (avoiding duplicate
  `body-function` runs, `'same` `quit-restore` mutation, toggle
  re-application, and `'fail` loss), preserves `C-u`, `digit-argument`,
  and mouse sequences, disarms an already-armed package prefix command
  cleanly before arming another (calling `prefix-command-update` on arm
  and disarm), and remains armed during incidental displays from deeper
  minibuffers, timers, process filters and sentinels, or recursive
  display.  Wire all four package prefix commands to the dispatch
  prompt, tab prompt, and frame prompt with all four header info parts
  (summarizing the caller's ACTION in `Caller:` and labeling entries
  from another matching `display-buffer-alist` entry as
  `"display-buffer-alist"`), inactive `[M-c]`, and single-call `M-b`
  bypass skipping the package's `display-buffer-alist` entry.  Allow
  `disbuf-pivot-same-window-prefix` unprompted display during
  `executing-kbd-macro` and `noninteractive` when displayable; scope
  `disbuf-pivot-other-window-prefix` strictly to the current window
  label scope (marking the selected window ineligible yet splittable,
  defaulting to the first eligible `(reuse)` window else `(None)`);
  scope `disbuf-pivot-other-tab-prefix` strictly to the selected frame
  (preselecting the first non-current `(reuse)` tab else none); and
  ignore `frame-predicate` in `disbuf-pivot-other-frame-prefix`
  (preselecting the first non-current `(reuse)` frame else none).  Add
  frame candidate annotations (`(current)`, `(reuse)`, `(current,
  reuse)`) across all frame prompts and informational `(reuse)` in the
  state column of a tab candidate annotation across all tab prompts at
  the pivot (updating the frame prompt's tab step to preselect
  `(current, reuse)`, else other `(reuse)`, else `(current)`).  Restore
  the original frame, tab, and window on `C-g` and `M-b` in tab prompts,
  frame prompts, and redirected child frames; drop top-level redirection
  while following `frame-parent` up to the top-level frame for child
  frames without `with-selected-window`; add non-default
  `reusable-frames` phrasing (`"search all frames"`, `"search visible
  frames"`, `"search current terminal"`, `"search frame \"NAME\""`)
  under the package's `display-buffer-alist` entry with quoted frame
  names in header info and `"Reuse in frame \"NAME\""`; merge
  `disbuf-pivot-other-window-prefix-select` into
  `disbuf-pivot-action-select`; and remove the Milestone 2 compatibility
  bridge (`disbuf-pivot-window-utility-split-p`, its split-maximum
  options, `disbuf-pivot-window-utility-choose-display-window`, and
  `disbuf-pivot-window-utility-choose-tab-window`).
- Add: Milestone 4 tab prompt scope and frame prompt rules.  Honor
  `disbuf-pivot-tab-prompt-scope` outside the pivot (`nil`, `t`,
  `visible`, `0`, or a specific frame, excluding child frames and
  minibuffer-only frames) while keeping the pivot scoped to the selected
  frame (or chosen frame in the frame prompt's tab step).  Standardize
  prompt strings on `"Select or create tab"` and `"Select or create
  frame"` with scope suffixes and caller intent (including `ignore
  current tab` when `ignore-current-tab` is non-nil).  Implement
  first-candidate preselection with empty `completing-read` `DEF` and
  `M-n` support at and outside the pivot (via
  `minibuffer-default-add-function` in the plain tab reader and frame
  prompt, and `:add-history` in the consult tab reader).  Offer normal
  candidates and existing-target selection for
  `display-buffer-in-new-tab` and `display-buffer-pop-up-frame` /
  `pop-up-frames`, preselect the target frame for
  `display-buffer-use-some-frame`, and merge a typed new frame name into
  `pop-up-frame-parameters`.  Gather every reusable tab from
  `reusable-frames` for `display-buffer-in-tab` (honoring
  `ignore-current-tab` only for the tab prompt default), evaluate
  function-valued `tab-name` and `tab-group` at most once per display
  call, bind `(tab-bar-new-tab-choice t)` when making a new tab at the
  pivot, and enable `tab-bar-mode` when `tab-bar-show` is non-nil.
  Widen `disbuf-pivot-tab-bar-show-extra-states` to accept `nil`, `t`,
  or a subset of `(state frame windows group buffers)`, add
  `disbuf-pivot-tab-bar-frame-face` and `disbuf-pivot-tab-bar-new-face`,
  mark `(current)`, `(reuse)`, `(current, reuse)`, `(closed)`, and
  `(new)` in the state column of a tab candidate annotation, show the
  frame column automatically on multi-frame prompts and the buffer
  column automatically on other-frame candidates, mark `(closed)` tab
  history candidates relative to the prompt's scope, and skip previewing
  out-of-frame, `(closed)`, and `(new)` candidates in the consult tab
  reader.  Route existing tab and frame targets to the dispatch prompt
  (skipping undisplayable windows in the dispatch prompt default,
  showing `Path:`, keeping `[M-c]` inactive, and restoring the pre-pivot
  frame, tab, and window on `M-b` bypass) and route new tabs and
  frames directly to their selected window (`type = 'tab` or `'frame`)
  with no dispatch prompt.  Align Commentary and docstrings in
  `disbuf-pivot-tab-bar.el` and `disbuf-pivot-tab-bar-consult.el` with
  `docs/DOCUMENTATION_CONVENTION.md`.
- Add: dispatch prompt menu polish.  Rename
  `disbuf-pivot-eligible-label` and `disbuf-pivot-ineligible-label` to
  `disbuf-pivot-active-key` and `disbuf-pivot-inactive-key`.  Always
  show `[M-c] Use caller intent` in the dispatch action group, using
  `disbuf-pivot-inactive-key` and reporting the rationale in the echo
  area when unexecutable (empty caller's function lists; lone
  `display-buffer-same-window` conflicts or undisplayable selected
  windows; lone `display-buffer-reuse-window`,
  `display-buffer-reuse-mode-window`, or
  `display-buffer-in-previous-window` calls with no match; and dispatch
  prompts after choosing an existing tab or frame).  Always show the
  window-settings group (`(None)` in `shadow` when empty) and `Default:`
  in the dispatch prompt menu header (with a parenthetical role or
  effect, or `Default: (None)` in `shadow`).  Add `placement-path`
  (`Path:`) to `disbuf-pivot-header-info`, and prefix window facts with
  `Fact: `.
- Fix: omit `"Use caller intent"` (`M-c`) in the dispatch prompt when
  `display-buffer-same-window` has no later function in the caller's
  fallback chain (same-window conflict or undisplayable selected window,
  keeping the selected window as the dispatch prompt default when
  displayable).
- Add: effective-intent classifier covering all 19 Emacs 31.1
  `display-buffer-*` action functions, reuse-first chains (such as
  `display-buffer--other-frame-action`), non-list `ACTION` values (`t`,
  `'other-window`), and dynamic `pop-up-frames` /
  `display-buffer-reuse-frames`.  Fixed-place
  (`display-buffer-in-side-window`, `display-buffer-in-atom-window`,
  `display-buffer-in-child-frame`) and uncovered action functions return
  nil without prompting; `display-buffer-no-window` returns `fail` when
  `allow-no-window` is non-nil; `disbuf-pivot-reuse` (`auto` or `ask`,
  including cross-frame `"Reuse in frame NAME"` default, `reuse-indirect`
  with `'buffer` no-swap semantics, and `display-buffer-reuse-mode-window`
  `mode` default and 4-tier priority) and `disbuf-pivot-same-window-conflict`
  (`ask` or `same-window`) now govern display; `display-buffer-full-frame`
  offers `"Display full frame"` while window labels keep other windows;
  `display-buffer-in-previous-window` dereferences bound variable
  symbols in `previous-window` and consults `disbuf-pivot-reuse` when no
  previous window is usable; `disbuf-pivot-action--run` dispatches
  `display-buffer-reuse-window` and `display-buffer-same-window` through
  regulated handlers regardless of list order; every display path
  propagates exact `window--display-buffer` `TYPE` values (`'reuse`,
  `'window`, `'tab`, `'frame`); the dispatch prompt menu header formats
  caller intent info (`Caller (<category>): ...`, window-setting effects,
  and `; else ...` fallback chains), source-labeled entries, and window
  facts; and failure after the choice re-prompts on dead windows, dead
  frames, or vanished tabs, reports and returns `fail` when a display
  primitive returns nil, and propagates errors.
- Add: replace `aw-select`, `disbuf-pivot-mode-line-help`, and
  automatic core splitting (`disbuf-pivot-action-split-or-ask`) with the
  package's own synchronous dispatch prompt (`disbuf-pivot-window-utility-dispatch-prompt`).
  `disbuf-pivot-action-functions` now defaults to
  `(display-buffer-reuse-window display-buffer-same-window
  disbuf-pivot-action-choose-window)`.
- Add: own window-labeling overlays (`disbuf-pivot-eligible-label` and
  `disbuf-pivot-ineligible-label` faces), uniform fixed-width window-key
  overflow (`disbuf-pivot-window-keys`), explicit split actions
  (`disbuf-pivot-split-actions`, defaulting to `b`/`r`/`f`, splitting a
  sole splittable window immediately or reading a splittable target when
  more than one exists), direct `display-buffer-in-side-window` dispatch
  prompt menu with responsive 3/2/1 logical hanging-indent wrapping
  (`disbuf-pivot-menu-min-column-width`, `disbuf-pivot-menu-min-height`),
  standard Emacs `scroll-other-window` / `scroll-other-window-down`
  scrolling without moving `selected-window`, small-frame echo-area
  fallback keeping window labels drawn and showing the dispatch prompt
  default, `M-1`..`M-6` and always-present `M-0` window-setting toggles
  shadowing disabled keys locally with `(KEY . nil)`, `"Use caller
  intent"` (`M-c`), `"Leave undisplayed"` (`M-n` when `allow-no-window`
  is non-nil), `"Bypass pivot"` (`M-b` nil choice), and `C-g` abort.
- Add: `disbuf-pivot-exclude-conditions`; buffers matching any
  `buffer-match-p` condition (including `category` via the caller's
  ACTION and `this-command`) return nil from
  `disbuf-pivot-action-control-p`, so later `display-buffer-alist`
  entries and Emacs display actions handle them.
- Add: cannot-prompt guards for keyboard macro execution
  (`executing-kbd-macro`), timers, process filters and sentinels, and
  recursive display (open prompt, tab or frame creation, and consult
  preview), in addition to batch and an active minibuffer.
- Add: core redesign options and faces (`disbuf-pivot-reuse`,
  `disbuf-pivot-same-window-conflict`, `disbuf-pivot-header-info`,
  `disbuf-pivot-tab-prompt-scope`, `disbuf-pivot-window-keys`,
  `disbuf-pivot-split-actions`, `disbuf-pivot-menu-min-column-width`,
  `disbuf-pivot-menu-min-height`, `disbuf-pivot-eligible-label`, and
  `disbuf-pivot-ineligible-label`), and change the default of
  `disbuf-pivot-action-select` to `auto`.
- Fix: per-buffer displayable window checks treat a non-side window
  dedicated to the buffer being displayed as displayable (across both
  the `display-buffer-alist` entry and the package prefix commands), and
  `disbuf-pivot-action--display` resolves the caller's ACTION from the
  active `display-buffer` call frame without mutating
  `display-buffer-alist`, so nested `display-buffer` calls inside
  `display-buffer-overriding-action` cannot clobber an outer call's
  ACTION.
- Fix: with `disbuf-pivot-mode-line-help` nil, the dispatch hint
  remains in the echo area; the option controls only the mode-line
  copy.
- Add: `disbuf-pivot-mode-line-help`; nil by default hides the
  dispatch hint in the mode line, non-nil shows it.  It does not affect
  the echo-area dispatch hint or `ace-window-display-mode` labels.
- Doc: describe the consult tab reader's child-frame cleanup and
  minibuffer-height preservation separately; state the existing-frame
  condition in the frame prefix; qualify the `aw-select` prompt feedback;
  define the window prompt without limiting it to a tab or frame; tighten
  the `display-buffer-alist` entry and naming descriptions; correct the
  0.1.0 release note; and state the pop-up window pairing and enabling
  order in the scope.

### Internal Changes

- **Docs: Use bold headlines and sub-bullets in `CHANGELOG.md` rules.**
  - Update `CONTRIBUTING.md` to require one top-level bullet per logical
    change, separated by blank lines.  Leave exhaustive symbol or test
    inventories to `git log`.
  - Start each entry with a bold label and headline sentence, adding
    `(Breaking)` before the colon for incompatible changes.  Allow brief
    entries to place details right after the bold headline; use 2-space
    indented sub-bullets for multi-part or longer entries.
  - Move cross-section pairing tags directly after the bold headline
    instead of directly after the label.
- Docs: clarify `## Changelog` rules in `CONTRIBUTING.md`.  Define the
  audiences for `### User-visible Changes` and `### Internal Changes`.
  Add `Change:` and `Remove:` labels alongside `Add:`, `Fix:`, and
  `Doc:`, with a `**Breaking:**` marker.  Require symptom-first `Fix:`
  entries and behavior-first `Add:`, `Change:`, and `Remove:` entries.
  Add `[tag]` cross-section pairing scoped per `##` version section,
  optional explicit GitHub issue/PR links, and bottom version compare
  links.  Tag the in-flight tab or frame transition pair and add
  reference links in `CHANGELOG.md`.
- Internal: [tab-frame-transitions] store guarded transition symbols in
  `disbuf-pivot-window-utility--transition-functions` (keeping the five
  async functions fixed), resolve `defalias` chains and subr objects
  plus native-compiled `delete-frame` hooks in the existing single
  `mapbacktrace` pass, rename
  `disbuf-pivot-window-utility--in-async-context-p` to
  `disbuf-pivot-window-utility--in-async-or-transition-p`, add four
  regression specs in `test/core-test.el` and `test/prefix-test.el`, and
  sync `docs/DESIGN_RULESET.md`, `docs/DOCUMENTATION_CONVENTION.md`, and
  `README.md`.
- Build: drop `ace-window` and `avy` from `Makefile` (`ACE_WINDOW`,
  `AVY`, `check-deps`) and `.github/workflows/test.yml`; locate
  `consult-[0-9]*/` via a quoted directory-only shell scan in `Makefile`
  (handling spaces in `ELPA` and ignoring `.signed` files or sibling
  `consult-*` packages); add `test-consult` to `make check-consult`
  (requiring `consult` when `DISBUF_PIVOT_TEST_CONSULT` is set) and
  install Eldev in CI's `consult` job; sync `CONTRIBUTING.md` and mark
  Milestone 6 complete in `TODO.md`.
- Test: add Milestone 6 Buttercup coverage in `test/core-test.el`,
  `test/dispatch-prompt-test.el`, `test/intent-rules-test.el`, and
  `test/tab-frame-test.el` for the four Milestone 6 behavioral fixes,
  overlapping `disbuf-pivot-window-utility-ineligible-reason` /
  `disbuf-pivot-window-utility-unsplittable-reason` / zero-splittable
  reason priorities, `disbuf-pivot-action-functions` Customize `:type`
  validation, preserved `disbuf-pivot-tab-bar-rename-*` option defaults,
  interactive `M-0` (1 and 2+ entries) and `M-2`/`M-3`/`M-5`/`M-6`
  window-setting toggles with positional digit non-reuse and
  `body-function` omission, nil/dead split-function returns and dead
  `'split` recovery, `post-command-select-window` vs.
  `disbuf-pivot-action-select` ordering, unstubbed `M-c` execution
  (`display-buffer-use-least-recent-window`,
  `display-buffer-below-selected`, `display-buffer-at-bottom`,
  `display-buffer-in-direction` with `window`, and
  `display-buffer-use-some-window` with `some-window`, `lru-frames`,
  `lru-time`, `window-min-width`, and `window-min-height`),
  `bump-use-time` forwarding, empty caller's function lists with
  `tab-name` or `tab-group`, `frame-predicate` on
  `display-buffer-pop-up-frame` and dynamic `pop-up-frames`,
  `disbuf-pivot-tab-bar` options and history commands, and
  `disbuf-pivot-tab-bar-consult` (`'return` restoration,
  `disbuf-pivot-tab-bar-consult-mode`,
  `disbuf-pivot-tab-bar-consult-purge-child-frames`,
  `disbuf-pivot-tab-bar-consult--select-tab`, and
  `disbuf-pivot-tab-bar-consult-select-tab-function`, plus top-level
  `defvar` declarations for `disbuf-pivot-tab-bar-consult-*` so
  byte-compiled `test/tab-frame-test.el` keeps dynamic bindings under
  `lexical-binding: t`); align test prose and Elisp quoting with
  `docs/DOCUMENTATION_CONVENTION.md`.
- Docs: update `docs/DOCUMENTATION_CONVENTION.md`,
  `docs/DESIGN_RULESET.md`, `docs/DISPLAY_BUFFER_MATRIX.md`, and
  `TODO.md` for settled Milestone 6 specifications and terminology.  In
  `docs/DOCUMENTATION_CONVENTION.md`, define `fixed place` explicitly
  and gloss all six intent classes under `intent class`, add
  `split-target selection` under Core terms and `reusable window`
  alongside `reusable tab` under Emacs terms, allow hyphenated
  attributive forms of Core terms under Conventions, remove stale
  v0.1.0 parentheticals on `window prompt` and `dispatch hint`, and
  update `split rule` to point to `split action`.  In
  `docs/DESIGN_RULESET.md` and unchecked Milestone 6 in `TODO.md`,
  record the four settled Milestone 6 behavioral specifications (quoting
  `"Reuse window \"<buf>\""` on `[M-c]` for same-frame ineligible
  reusable windows when `disbuf-pivot-reuse` asks or
  `inhibit-same-window` with an empty caller's function list finds a
  reusable window, and removing the unreachable copy in
  `dp-action--handle-previous-window`; marking `[M-c]` inactive with
  `"selected window is dedicated"` for lone `display-buffer-same-window`
  on a dedicated-to-self selected window when `disbuf-pivot-same-window`
  resolves to `ask` while keeping `[KEY]`, `Default:`, and caller's
  fallback chains active; returning `nil` (Respect, no prompt) without
  consulting `disbuf-pivot-same-window` for explicit
  `display-buffer-same-window` when `inhibit-same-window` is nil and the
  selected window is a live non-dedicated side window while dedicated
  side windows remain undisplayable; and matching Emacs 31.1's
  `(or (not (window-dedicated-p win)) (eq buffer (window-buffer win)))`
  predicate in `display-buffer-reuse-mode-window` rather than excluding
  `window-side`) plus `test-consult` and CI coverage for
  `disbuf-pivot-tab-bar-consult`.  Remove stale v0.1.0 transitional
  notes in `docs/DESIGN_RULESET.md`, update
  `docs/DISPLAY_BUFFER_MATRIX.md` (from `Caller (<category>): ...` to
  `Caller intent (<category>): ...`, plus the
  `display-buffer-same-window` Respect exception and
  `display-buffer-reuse-mode-window` predicate note), fix the four Emacs
  31.1 `window.el.gz` line offsets (`9180`, `8166`, `8612`, `7811`), and
  clean up non-conforming wording across `docs/` (full variable names
  for `display-buffer-overriding-action`, `display-buffer-base-action`,
  and `display-buffer-fallback-action` outside the dispatch prompt menu,
  `window layout`, unified `split-target selection`, expanded Core and
  Emacs terms, `split function`, `candidate on another frame`, `called
  directly as a display primitive`, and `tab or frame action` phrasing).
- Test: add Milestone 5c Buttercup coverage in `test/core-test.el`,
  `test/dispatch-prompt-test.el`, `test/intent-rules-test.el`,
  `test/prefix-test.el`, and `test/tab-frame-test.el` for all 10 faces
  (groups, defaults, dropped `-face` symbols, and
  `disbuf-pivot-tab-bar-index` docstring), `disbuf-pivot-annotation`
  across frame candidate annotations, the state column of a tab
  candidate annotation, and window label annotations, and informational
  `(current)`, `(reuse)`, and `(current, reuse)` in the Windows group
  (across eligibility, `inhibit-same-window`, `reuse-indirect`,
  `display-buffer-reuse-mode-window`,
  `display-buffer-in-previous-window`, package prefix commands, existing
  tab and frame targets, split-target selection, narrow wrapping, and
  clean `[KEY]` overlays); sync `CONTRIBUTING.md`, `README.md`, and
  `TODO.md`.
- Docs: update `docs/DESIGN_RULESET.md` and `TODO.md` for settled
  Milestone 5c faces and renames.  Record the face rules in
  `docs/DESIGN_RULESET.md` section 8 (`defface` definitions for dispatch
  prompt keys, frame candidate annotations, tab candidate annotations,
  and window label annotations while the remaining text in the dispatch
  prompt menu uses built-in Emacs faces `bold`, `italic`, `shadow`, and
  the default face; one shared face across prompts instead of reusing a
  `disbuf-pivot-tab-bar-*` face; and omitting the `-face` suffix across
  all 10 faces) and list all 10 faces under `### Faces`:
  `disbuf-pivot-active-key`, `disbuf-pivot-inactive-key`, the shared
  `disbuf-pivot-annotation` (`:inherit font-lock-type-face`,
  `:group 'disbuf-pivot`, defined in `disbuf-pivot-window-utility.el`,
  with `disbuf-pivot-tab-bar.el` requiring `dp-window-utility`), and the
  seven `disbuf-pivot-tab-bar-*` faces dropping the `-face` suffix
  before `v0.2.0` (`disbuf-pivot-tab-bar-index`,
  `disbuf-pivot-tab-bar-closed`, `disbuf-pivot-tab-bar-frame`,
  `disbuf-pivot-tab-bar-new`, `disbuf-pivot-tab-bar-buffer`,
  `disbuf-pivot-tab-bar-window`, and `disbuf-pivot-tab-bar-group`).
  Update `docs/DESIGN_RULESET.md` sections 5 and 6 (including `Target
  annotations across prompts`) so `disbuf-pivot-annotation` styles
  `(current)`, `(reuse)`, and `(current, reuse)` across frame candidate
  annotations, the state column of a tab candidate annotation, and
  window label annotations, while `disbuf-pivot-tab-bar-index` styles
  `[N]` only in the state column of a tab candidate annotation (and
  drops `"state markers"` from its docstring when implemented).  Include
  `disbuf-pivot-annotation`, the seven face renames, and
  `CONTRIBUTING.md` / `README.md` sync in unchecked Milestone 5c in
  `TODO.md` and `docs/DESIGN_RULESET.md` section 11, and include
  Milestone 5c faces in Milestone 6 coverage.
- Docs: update `docs/DOCUMENTATION_CONVENTION.md`,
  `docs/DESIGN_RULESET.md`, and `TODO.md` for settled Milestone 5c
  window label annotations.  Add the Core term `window label annotation`
  (defined as `(current)`, `(reuse)`, or `(current, reuse)` appended to
  a window label in the Windows group of the dispatch prompt menu, not
  drawn on the window's overlay).  Update `docs/DESIGN_RULESET.md`
  section 5 (visual layout mockup and window label rules) to specify
  informational window label annotations in the Windows group only:
  `(current)` on the selected window (including when ineligible or
  inhibited), `(reuse)` on any window in the window label scope
  displaying the buffer directly or matching a non-nil `reuse-indirect`
  entry (regardless of eligibility or `inhibit-same-window`) as well as
  any window in the scope matched by `display-buffer-reuse-mode-window`,
  and `(current, reuse)` when both apply.  Leave each window's `[KEY]`
  overlay clean and keep ineligibility reasons and `(previous)` out of
  the Windows group (relying on `disbuf-pivot-active-key`,
  `disbuf-pivot-inactive-key`, echo-area feedback on press, `Default:`,
  and header info).  Add `Target annotations across prompts` at the end
  of section 6 comparing frame candidate annotations, the state column
  of a tab candidate annotation, and window label annotations (triggers
  for `(current)` and `(reuse)`, why `(closed)` and `(new)` are
  tab-only, and why window ineligibility reasons remain in those faces
  and echo-area feedback).  Add unchecked Milestone 5c for window label
  annotations (implementation and Buttercup tests) in `TODO.md` and
  `docs/DESIGN_RULESET.md` section 11, and include Milestone 5c in
  Milestone 6 coverage.
- Test: add Milestone 5b Buttercup coverage in `test/core-test.el`,
  `test/dispatch-prompt-test.el`, `test/intent-rules-test.el`,
  `test/prefix-test.el`, and `test/tab-frame-test.el` for widened
  `disbuf-pivot-reuse`, `disbuf-pivot-same-window` (explicit callers,
  regulated `disbuf-pivot-action-functions` step, conflict precedence,
  and package prefix exclusions), five-part `disbuf-pivot-header-info`
  and `Caller buffer:` / `Caller intent:` rendering,
  `disbuf-pivot-tab-frame-buffer-info` across pivot and outside-the-pivot
  prompts, quoted `(frame "NAME")` suffixes, and
  `disbuf-pivot-action-functions` customization rules.
- Docs: align the `disbuf-pivot-reuse` and `disbuf-pivot-same-window`
  descriptions in `docs/DESIGN_RULESET.md` and `TODO.md` so both options
  follow the same structure (stating the shared four-value
  `buffer-match-p` rule once, separating what is widened for
  `disbuf-pivot-reuse` from what is added for
  `disbuf-pivot-same-window`, and matching each option's dispatch prompt
  default and exclusions).
- Docs: update `docs/DOCUMENTATION_CONVENTION.md`,
  `docs/DESIGN_RULESET.md`, and `TODO.md` for settled Milestone 5b
  rules.  Add the Core term `caller buffer info` alongside `caller
  intent info`, update `header info` to include it, and update
  `unprompted display` for `disbuf-pivot-same-window`.  Specify
  `disbuf-pivot-same-window` (default `auto`) and widen
  `disbuf-pivot-reuse` (default `auto`) to accept `auto`, `ask`,
  `(auto . CONDITIONS)`, and `(ask . CONDITIONS)` using `buffer-match-p`
  with the caller's ACTION as the third argument (governing explicit
  `display-buffer-same-window` with `(same window)` dispatch prompt
  default and the regulated `display-buffer-same-window` step in
  `disbuf-pivot-action-functions` with `(selected window)` dispatch
  prompt default, while `disbuf-pivot-same-window-prefix` remains
  unprompted when the selected window is displayable and
  `disbuf-pivot-same-window-conflict` continues to govern same-window
  conflicts).  Add `caller-buffer`
  (`Caller buffer: "<name>" [<major-mode>]`) as the first part of
  `disbuf-pivot-header-info` above `Caller intent:` across all dispatch
  prompts (renaming the caller intent header label from `Caller:` /
  `Caller (<category>):` to `Caller intent:` /
  `Caller intent (<category>):`), add
  `disbuf-pivot-tab-frame-buffer-info` (default `t`; `t`, `nil`, or
  subset of `(name mode)`) for caller buffer info inside
  `(caller: ...)` with literal `[<major-mode>]` across tab prompts and
  frame prompts at the pivot (leaving prompts outside the pivot
  unchanged), and quote the frame name in the tab prompt scope suffix as
  `(frame "NAME")`.  Document the `disbuf-pivot-action-functions`
  customization rules (regulated `display-buffer-reuse-window` and
  `display-buffer-same-window`, `disbuf-pivot-action-choose-window`,
  direct `funcall` for other added action functions as unintercepted
  display primitives, `M-b` exiting the entire list, and returning `nil`
  when exhausted or `nil`).  Add unchecked Milestone 5b in `TODO.md` and
  `docs/DESIGN_RULESET.md` section 11, update Milestone 6 for Milestone
  5b coverage and a compact inline dispatch prompt visual glance plus
  diagram links in `README.md`, and record a deferred entry in `TODO.md`
  for a future command or mode to re-pivot an already displayed buffer.
- Docs: tighten Milestone 5 rules across
  `docs/DOCUMENTATION_CONVENTION.md`, `docs/DESIGN_RULESET.md`, and
  `TODO.md`.  Add the `"display-buffer-alist"` source label for entries
  from another `display-buffer-alist` entry during a package prefix
  command, sync the frame prompt, cannot prompt, and no prompt
  definitions with Milestone 5 rules, quote `"Reuse in frame \"NAME\""`
  in section 4, list `reusable-frames` effect phrases in section 9,
  document the dedicated one-shot `display-buffer-overriding-action`
  wrapper edge cases, clarify `C-g` and `M-b` restoration across tab
  prompts, frame prompts, and redirected child frames, and align
  wording with `docs/DOCUMENTATION_CONVENTION.md`.
- Docs: update `docs/DOCUMENTATION_CONVENTION.md`,
  `docs/DESIGN_RULESET.md`, and `TODO.md` with settled Milestone 5
  rules.  Add the Core term `frame candidate annotation`, refine
  `caller intent info` and `frame prompt default`, keep standard
  four-part header info and inactive `[M-c]` across all four package
  prefix commands, and skip the package's `display-buffer-alist` entry
  on `M-b` from a package prefix command's dispatch prompt.  Scope
  `disbuf-pivot-other-window-prefix` strictly to the current window
  label scope and `disbuf-pivot-other-tab-prefix` strictly to the
  selected frame, ignore `frame-predicate` in
  `disbuf-pivot-other-frame-prefix`, specify frame candidate annotations
  and informational `(reuse)` in the state column of a tab candidate
  annotation across every pivot tab prompt with updated preselection
  rules, add non-prefix `reusable-frames` header phrasing and quoted
  frame names, allow `disbuf-pivot-same-window-prefix` unprompted
  display in `executing-kbd-macro` and `noninteractive` when the
  selected window is displayable, restore the original frame, tab, and
  window on `C-g` in tab and frame sub-steps, and drop top-level
  redirection while walking all `frame-parent` hops for child frames.
- Docs: update `docs/DESIGN_RULESET.md`,
  `docs/DOCUMENTATION_CONVENTION.md`, and `TODO.md` with pre-Milestone-4
  dispatch prompt menu refinements (rename face pair to
  `disbuf-pivot-active-key` / `disbuf-pivot-inactive-key`, always show
  `[M-c] Use caller intent` with echo-area rationale when inactive,
  always show the window-settings group with `(None)`, always show
  `Default:` with parenthetical role/effect or `(None)`, add `Path:`
  (`placement-path`) to `disbuf-pivot-header-info`, and prefix window
  facts with `Fact: `) and settled Milestone 4 rules (first-candidate
  preselection with empty `DEF` and `M-n` support at and outside the
  pivot, normal existing-target choice for `display-buffer-in-new-tab`
  and `display-buffer-pop-up-frame` / `pop-up-frames`, `"Select or
  create tab"` / `"Select or create frame"` prompt strings, `(new)` /
  `(current)` / `(reuse)` markers in the state column of a tab candidate
  annotation, widened `disbuf-pivot-tab-bar-show-extra-states`,
  `disbuf-pivot-tab-bar-frame-face` and `disbuf-pivot-tab-bar-new-face`,
  automatic display of the frame column of a tab candidate annotation on
  multi-frame prompts and the buffer column on other-frame candidates,
  `(tab-bar-new-tab-choice t)` at the pivot, skipping undisplayable
  windows when choosing the dispatch prompt default after choosing an
  existing tab or frame, and Section 6 visual layout diagrams).
- Docs: sync Commentary, docstrings, and comments in `disbuf-pivot.el`
  and `disbuf-pivot-window-utility.el` with the new Core terms
  (`reuse-first caller function list`, `empty caller's function list`,
  `unprompted display`, `reusable window`, and `consult tab reader`
  preview).
- Docs: define `display primitive`, `reuse-first caller function list`,
  `empty caller's function list`, `same-window conflict`, and
  `unprompted display` in `docs/DOCUMENTATION_CONVENTION.md` (moving
  `silent default` to Terms not used, clarifying `caller's fallback
  chain`, and stating the column-naming pattern in `tab annotation
  column`); fix term mismatches, document the horizontal layout
  rationale, and restore `other-window` under `strategy` in
  `docs/DESIGN_RULESET.md`; sync `TODO.md`, `README.md`, and
  `CONTRIBUTING.md`.
- Docs: add explicit term-enforcement rules to `AGENTS.md` and
  `docs/DOCUMENTATION_CONVENTION.md` (including `TODO.md` in scope,
  requiring exact Core terms with pronoun/demonstrative back-references,
  requiring maintainer confirmation before repeating unlisted domain
  phrases, forbidding copying non-conforming wording from other files,
  and clarifying `emacs-utils` and `column-popup` repositories as
  reference examples), and update `.claude/rules/changelog.md` to point
  to `CONTRIBUTING.md`.
- Docs: align Milestones 4–6 and deferred decision headings in `TODO.md`
  with `docs/DOCUMENTATION_CONVENTION.md` terms and capture remaining
  prompt-string, placement-path, compatibility-bridge, `avy`
  dependency, and transitional-note cleanup items.
- Docs: refine the `effective intent` definition in
  `docs/DOCUMENTATION_CONVENTION.md` to break circularity with `pivot`,
  scope it to the package's `display-buffer-alist` entry, link it to
  `caller intent`, cover inapplicable leading functions (such as reuse
  misses), and name `pop-up-frames` and `display-buffer-reuse-frames`
  explicitly.
- Docs: tighten the `effective intent` definition in
  `docs/DOCUMENTATION_CONVENTION.md` to a concise definition pointing
  to `docs/DESIGN_RULESET.md` section 3 without duplicating behavioral
  rules.
- Test: add `test/intent-rules-test.el` covering Milestone 3
  effective-intent classification, reuse-first chains, `reuse-indirect`,
  `display-buffer-reuse-mode-window` priority, `inhibit-same-window`
  conflicts, `display-buffer-in-previous-window`,
  `display-buffer-full-frame`, relative placement, regulated
  `disbuf-pivot-action--run`, `TYPE` propagation, header info
  formatting, and failure-after-choice recovery; update
  `test/core-test.el`, `test/order-test.el`, and
  `test/dispatch-prompt-test.el` for Milestone 3 rules.
- Docs: define `effective intent` separately from `caller intent` in
  `docs/DOCUMENTATION_CONVENTION.md` (narrowing `caller intent` to the
  caller's ACTION alone and grounding `intent class` on `effective
  intent`), and align references in `docs/DOCUMENTATION_CONVENTION.md`
  and `docs/DESIGN_RULESET.md`.
- Docs: add the ineligibility and unsplittable reason reference tables
  (covering `disbuf-pivot-window-utility-ineligible-reason`,
  `disbuf-pivot-window-utility-unsplittable-reason`, and
  0-splittable-window split rejection) to `docs/DESIGN_RULESET.md`
  section 2, and sync `CONTRIBUTING.md` and `README.md` with the
  Milestone 2 dispatch prompt and dependency state.
- Internal: add `disbuf-pivot-window-utility-unsplittable-reason`.
- Test: add `test/dispatch-prompt-test.el` covering Milestone 2
  window-label generation, collision allocation, overlays, direct
  side-window menu rendering (including non-clobbering existing bottom
  side windows), responsive wrapping, scrolling, small-frame fallback,
  split-target selection, `(KEY . nil)` toggle shadowing, real
  `read-key-sequence-vector` key reads, and exit outcomes; update
  `core-test.el`, `order-test.el`, `display-ask-test.el`, and
  `tab-frame-test.el` to exercise the dispatch prompt instead of
  `aw-select`.
- Docs: clarify the Milestone 2-to-5 prefix compatibility bridge and
  Milestone 3 items (`dp-action--run` regulated dispatch, header info
  formatting, and failure-after-choice handling) in `TODO.md`.
- Internal: add `disbuf-pivot-window-utility-displayable-p`,
  `disbuf-pivot-window-utility-eligible-p`,
  `disbuf-pivot-window-utility-ineligible-reason`,
  `disbuf-pivot-window-utility-splittable-p`,
  `disbuf-pivot-window-utility-split-fair`, and
  `disbuf-pivot-window-utility-cannot-prompt-p`.
- Test: add `test/core-test.el` covering Milestone 1 options and faces,
  window predicates, cannot-prompt guards, `disbuf-pivot-action--action`
  reentrancy, and `disbuf-pivot-exclude-conditions`.
- Docs: finalize dispatch prompt UI details in `docs/DESIGN_RULESET.md`,
  `docs/DOCUMENTATION_CONVENTION.md`, and `TODO.md` — drop `ace-window`
  `'auto` key/split inheritance (`disbuf-pivot-window-keys` defaults to
  digits `1`–`9` with uniform fixed-width overflow;
  `disbuf-pivot-split-actions` defaults to `b`/`r`/`f`), rename the nil
  choice from `"Cancel"` (`M-q`) to the bypass key `"Bypass pivot"`
  (`M-b`), add `disbuf-pivot-menu-min-column-width` and
  `disbuf-pivot-menu-min-height` with logical column wrapping, standard
  other-window scrolling without changing focus, and small-frame
  echo-area fallback.
- Docs: track implementation milestones and deferred open decisions in
  `TODO.md`.
- Docs: use full backticked `display-buffer-*` action-function symbol
  names consistently across `docs/DESIGN_RULESET.md` instead of
  shortened names.
- Docs: specify the `Caller (<category>): ...` format for `category` in
  caller intent info, note that `dp-action-control-p` must pass
  `action` to `buffer-match-p` so `(category . SYMBOL)` matches
  (`subr.el.gz:8016`), document `this-command` in
  `disbuf-pivot-exclude-conditions` and `docs/DISPLAY_BUFFER_MATRIX.md`,
  replace ambiguous `"pass through"` wording in the action-alist tables,
  and standardize short action-function prose names in tight table cells
  of `docs/DESIGN_RULESET.md`.
- Docs: define `header info` (caller intent info, source-labeled
  entries, and window facts) as the optional sibling of `dispatch prompt
  default` inside `dispatch prompt menu header`, and replace
  `disbuf-pivot-caller-intent-info` with `disbuf-pivot-header-info`
  (`t`, `nil`, or a subset of `caller-intent`, `source-entries`, and
  `window-facts`, with the dispatch prompt default always shown when
  present).
- Docs: merge `disbuf-pivot-other-window-prefix-select` into
  `disbuf-pivot-action-select` across both `disbuf-pivot-action-mode`
  and `disbuf-pivot-prefix-mode`.
- Docs: tighten `docs/DOCUMENTATION_CONVENTION.md` to concise
  definitions without behavioral duplication; restructure
  `docs/DESIGN_RULESET.md` with visual diagrams and zero rule
  repetition; fix verified Emacs 31.1 design flaws (non-list `ACTION`
  clearing, reuse-first chains such as
  `display-buffer--other-frame-action`, dynamic `pop-up-frames` and
  `display-buffer-reuse-frames`, `window--display-buffer` `TYPE`
  propagation, `(KEY . nil)` window-setting toggle shadowing, direct
  `display-buffer-in-side-window` menu rendering, safe
  `dp-action--action` reentrancy, and one-shot prefix override avoiding
  double `window--display-buffer`); define three-way displayable,
  eligible, and splittable window predicates (dedicated normal windows
  remain undisplayable yet splittable, and caller intent never makes a
  displayable window ineligible); design the package's own
  window-labeling and split facility (dropping `ace-window` as a
  required dependency while optionally honoring `aw-keys` and
  `aw-dispatch-alist`); keep window dispatch prompts free of tab and
  frame actions; expand `docs/DISPLAY_BUFFER_MATRIX.md` verification
  notes.
- Docs: absorb `docs/GIT_CONVENTION.md` and `docs/CHANGELOG_CONVENTION.md`
  into `CONTRIBUTING.md`, remove the standalone files, and update the
  pointers in `AGENTS.md`, `CLAUDE.md`, and `README.md`.
- Docs: add the Effect phrase column to the window-setting entries, list
  their effects in the fixed order, and note the window-size frame-size
  caveat.
- Docs: rename the Info effect column to Effect phrase.
- Docs: correct preserve-size to new windows only; the standard display
  path applies it only to a new window on an existing frame.
- Docs: add effect to the caller Core term heading.
- Docs: add the Info effect column to the action function checklist and
  use it for fallback naming.
- Docs: define effect and window fact in the caller intent info;
  distinguish the primary intent from its effects; state the `Caller:`
  slots and order; add the parts table and examples; align the grammar
  and tests.
- Docs: state that choosing an existing tab name selects the tab and a
  new name makes a new tab.
- Docs: add the dispatch prompt menu header composition diagram; define
  the caller's fallback chain and source label; state the caller intent
  info slots and order explicitly; fix the fallback naming, the
  same-window source wording, and the test order.
- Docs: add the caller's action function to the caller Core term
  heading; use the caller's action functions for the caller-function
  references and the caller's function list for the remaining
  later-function references in the design rules and matrix.
- Docs: add caller's function list to the caller Core term heading and
  use it for the later functions in the caller intent info rule.
- Docs: unify the caller intent info format: a `Caller:` part with
  commas for the primary intent, its effects, whether the selected
  window can display, and which windows display the buffer, `else` for
  each later function in the caller's fallback chain, and a source label
  after a semicolon for an entry from another action; name a fallback by
  its effect and an uncovered function by its symbol; name the
  same-window conflict with its source and "inhibit same window";
  the same-window conflict message remains separate; no info appears
  without the dispatch prompt.
- Docs: rename the intended choice to the dispatch prompt default, and
  add the tab prompt default and the frame prompt default; define the
  default each prompt offers and how it is accepted; fix the tab prompt
  reference; move the old term to Terms not used.
- Docs: add the window label, window label scope, dispatch prompt key,
  dispatch prompt menu, dispatch prompt menu window, dispatch prompt
  menu header, dispatch prompt menu group, Windows group, dispatch
  action group, window-settings group, caller's function list,
  window-settings group toggle, and intent class terms; describe the
  dispatch prompt
  menu, its header, its horizontal groups, and the compact Windows
  group;
  document the caller intent info summary and source labels; put the
  rule for when each window-setting entry applies into the
  window-settings group; add the per-entry and window-settings group
  toggle keys;
  correct the preserve-size restriction.
- Docs: state the root form: a `display-buffer-alist` entry is
  `(CONDITION . ACTION)`, ACTION is a display action
  `(FUNCTIONS . ALIST)`, and its parts form the combined function list
  and combined action alist.
- Docs: pair combined function list with combined action alist, add the
  action function term, and replace the undefined display function with
  action function.
- Docs: define action alist entry in the Emacs terms, use it in the
  selection-entry, window-setting-entry, and caller-intent definitions,
  qualify the package's `display-buffer-alist` entry references and the
  action alist checklist opening, and replace the undefined "toggled
  entry".
- Docs: define outside the pivot in the pivot term: a tab prompt that
  neither the package's `display-buffer-alist` entry nor a package
  prefix command shows.  The user option applies only outside the
  pivot.
- Docs: state the exact tab prompt scope suffixes: "(all frames)",
  "(visible frames)", "(current terminal)", and "(frame NAME)"; the
  selected frame has no suffix.  Record `(closed)` as the marker of a
  tab history candidate, relative to the tab prompt scope.
- Docs: define the plain tab reader and the consult tab reader terms;
  the plain tab reader is the built-in `completing-read` reader, and the
  consult tab reader is the optional reader from
  `disbuf-pivot-tab-bar-consult.el`.  Use the qualified terms in the
  README, CONTRIBUTING, design rules, and matrix.
- Docs: give the tab prompt a scope and make the reusable tab a tab
  prompt candidate.  The tab prompt offers the tabs of its scope and,
  for `display-buffer-in-tab`, every tab in the frames named by
  `reusable-frames` that displays the buffer; the other tabs of those
  frames are not candidates.  With the consult tab reader, a candidate
  outside the selected frame has no preview; the plain tab reader has
  no preview.  Update the reusable tab and tab history candidate
  definitions.
- Docs: define the tab prompt scope, tab candidate annotation, tab
  annotation column, and tab history candidate terms; the scope names
  the frames whose tabs the tab prompt offers, the package supplies the
  annotation, and a tab history candidate is relative to the scope.
- Docs: explain accepting the dispatch prompt default: press the key
  the dispatch prompt shows for it instead of choosing another window
  label, another dispatch action, or the cancel key; the key is the
  window label's key or the dispatch action's key.
- Docs: state that selecting or making a tab enables `tab-bar-mode`
  when `tab-bar-show` is non-nil, so an existing-tab layout switch shows
  the tab bar; the package does not enable it when `tab-bar-show` is
  nil.  It applies to the other-tab prefix, a caller's
  `display-buffer-in-tab` or `display-buffer-in-new-tab`, the frame
  prompt's tab step, and a reusable tab.  Define the reusable tab term
  in the Emacs terms.
- Docs: present the package prefix placement paths as a table and a
  flow diagram; replace the compressed table and say an existing tab or
  frame chosen by the prompt shows the dispatch prompt, while a new tab
  or frame uses its selected window.
- Docs: add the four package prefix command rules: same-window prompts
  only when the selected window cannot display and uses the parent frame
  for a child frame; other-window shows the dispatch prompt and makes
  the prefix's other-window request the dispatch prompt default;
  other-tab and other-frame prompt for an existing target and use a new
  target's selected window.
- Docs: make the dispatch prompt the package's menu, not a transient
  menu: the action function reads its keys and does not return until the
  user chooses; a transient prefix command returns before the choice and
  is not called.
- Docs: define transient menu, transient prefix command, transient
  suffix command, transient stay suffix, and transient exit suffix in
  the Emacs terms used by the design; the qualified terms avoid the
  built-in prefix command and package prefix command.
- Docs: list "driver" in Terms not used; say that the package reads
  the keys, or name the function that reads them.
- Docs: state which windows the dispatch prompt labels: every window in
  the window label scope, drawn on the windows and shown in a separate
  group in the menu with the same keys and faces.  State that
  it reads the keys for the window labels, the dispatch actions, and the
  window-setting toggles, and that the package does not call `aw-select`;
  state that when a Behavior cell lists split actions and cancel, the
  prompt also labels the windows.  The transient rewrite left the set of
  labeled windows undefined.
- Docs: rename the tab reader term to tab prompt and add the frame
  prompt; make the two prompts a standalone entry, separate from the
  tab or frame action and child-frame action terms; replace the stale
  "frame readers" wording with "frame prompt"; the reader remains the
  implementation function and replaceable reader, not the prompt term.
- Docs: replace the two-prompt rule with the transient dispatch prompt;
  define the dispatch prompt default, the window-setting toggle, and the
  ineligible window; add the eligible and ineligible label faces; drop
  the window prompt, the dispatch hint, and the window-settings opt-out
  from the design terms; merge related core terms into single entries;
  name `disbuf-pivot-window-utility-split-p` and its options instead of
  using a split rule term; treat the `can display`, `cannot display`,
  and `do not prompt` forms as prose.  The current source and README
  remain on the two-prompt behavior and the split rule until the design
  is implemented.
- Docs: make the caller's first function the only intent class; state
  that a constraint or window-setting entry is an entry, not a class;
  add the no-display class and the nil choice term; name the later
  functions in Emacs's combined function list instead of "remaining
  display rules"; state that the entry condition receives the caller's
  ACTION and the action function receives the combined action alist.
- Docs: define the caller's ACTION; state the values of
  `disbuf-pivot-action-select` and
  `disbuf-pivot-other-window-prefix-select`; state that a dispatch
  action replaces the default window choice in either prompt; state
  that a caller-list run that returns nil prompts again or aborts;
  report the source of `inhibit-same-window` in caller intent info.
- Docs: sync the design with the input rule: state that
  `display-buffer-full-frame` delegates to the reuse, same-window,
  pop-up-window, and use-some-window functions and their entries apply;
  mark its matrix Decision as Regulate; correct the `buffer-match-p`
  conditions; state that the window prompt labels the windows it covers
  and the dispatch prompt shows caller intent info; reject "fallback
  line", "placement entry", and "caller action"; state that a constraint
  is an entry, not a class, and that only caller entries can be caller
  constraints; add the caller-list run to the window-settings opt-out
  definition.
- Docs: define abort as ending the display without running the later
  functions in the caller's ACTION; define the nil choice and its nil
  return; state that a nil display primitive reports with `message` and
  returns `fail`, and an error propagates or is re-signaled; rename the
  test "aborted choice" to "nil choice".
- Docs: state that caller intent info reports the entries the rule
  reads from the combined action alist and names the action that
  supplies an entry when it is not the caller's ACTION; apply the
  source naming to the window-setting effects and the same-window
  conflict.
- Docs: key the rule rows by the caller's first function; fold the
  generic reuse row into the no-preference and reuse rows; state the
  no-preference order (reuse, selected window, prompt); the
  cross-cutting entries follow section 8; add the atom window row and
  remove the duplicate `inhibit-same-window` case.
- Docs: define the decision order and the rule that selects the prompt:
  the window prompt with more than one eligible window, the dispatch
  prompt with one, and the dispatch prompt with no eligible window when
  it offers a dispatch action; otherwise the action returns nil.  The
  window prompt labels the windows it covers and marks undisplayable
  windows as ineligible.
- Docs: define the display input: the caller's ACTION supplies the
  intent class, and the combined action alist supplies the entries the
  first function's rule reads; an entry does not move the call to
  another class by itself; add the special action and the extra action
  to the combined action alist definition.
- Docs: regulate `display-buffer-full-frame`; the full-frame action is
  explicit, normal window labels do not delete windows, and the tab and
  frame actions override the intent.
- Docs: put the Regulate action functions before the Respect action
  functions in the action function table.
- Docs: describe action function fallbacks; every function receives the
  same combined action alist, a nil return falls through, and an error
  does not; the window-setting toggle's scope is local to the display
  call.
- Docs: name window-setting effects in caller intent info and document
  when each entry applies in the window-settings group; add the
  window-setting and window-settings group toggles, which remove every
  association of each window-setting key for the display call.
- Docs: group action alist entries by role; state the treatments for
  `dedicated`, the size entries, and `body-function`.
- Docs: define selection entries, window-setting entries, and the
  window-setting toggle; reject bare "the opt-out".
- Docs: replace "merged alist" with "combined action alist" and "flow"
  with "placement path".
- Test: name the child-frame parent-frame check after the prefix
  commands.
- Docs: redefine pivot as the decision point; define target and
  placement path; replace "target behavior" with "intended behavior"
  and "target flow" with "placement path".
- Docs: define "failure after the choice" and use it for the post-choice
  display cases.
- Docs: reject "failed interactive display" and name the failure cases.
- Docs: align the window terms as **displayable window**, **can
  display** and **undisplayable window**, **cannot display**; use the
  noun form for windows.
- Docs: complete the test matrix for the new options, constraints, and
  excluded buffer.
- Docs: name the `disbuf-pivot-action-functions` default and option.
- Docs: replace stale prompt wording; name the window prompt and the
  other-frame prefix order.
- Docs: make new-target tab and frame actions start a new target and
  never select an existing one.
- Docs: reserve nil returns for the cannot-prompt and Respect cases; a
  failure after the choice while the package can prompt prompts again
  or aborts instead of running caller fallbacks.
- Docs: classify `display-buffer-use-some-window` and
  `display-buffer-use-least-recent-window` as strategy intents and
  regulate them.
- Docs: note that a child frame's parent may be a top-level or child
  frame, and treat `bump-use-time` as a shared display entry.
- Docs: define the grouped dispatch action list and
  `disbuf-pivot-exclude-conditions`.
- Docs: define the dispatch hint and the dispatch action list; state
  that `disbuf-pivot-mode-line-help` controls only the mode-line
  dispatch hint, not the echo-area one.
- Docs: state that the mode-line help string is a hint, not the
  dispatch actions, and that caller intent info is shown before the
  window prompt.
- Docs: port the remaining action-alist corrections.
- Docs: define "cannot prompt" as a restriction and "no prompt" as the
  behavior.
- Docs: define the contexts where the package cannot prompt, and use
  the term in the ACTION fallback rule.
- Docs: state the fallback behavior of ACTION chains: later functions
  are unregulated fallbacks; caller intent info names the chain; when
  the package cannot prompt or the first function fails, the caller's
  functions run; C-g aborts; "use caller intent" is a user choice.
- Docs: state the first-function rule for a caller's ACTION with several
  functions.
- Docs: define the tab or frame action and child-frame action terms,
  record the top-level and child frame definitions, and regulate the tab
  or frame actions; preselect an existing tab or frame and start a new
  one without a preselect.
- Docs: regulate `display-buffer-below-selected` and
  `display-buffer-at-bottom` in the design and matrix.
- Docs: regulate `display-buffer-in-previous-window` in the design and
  matrix: show the `previous-window` candidate; otherwise use the
  windows that previously showed the buffer.
- Docs: state the `eldev` PATH requirement in `CONTRIBUTING.md`.
- Test: rename the test suite names to the `disbuf-pivot` prefix.
- Docs: import `CONTRIBUTING.md` into `CLAUDE.md`, scope the term file
  to artifacts, add the dependency tree and test file names to
  `CONTRIBUTING.md`, route `docs/DISPLAY_BUFFER_MATRIX.md` from the
  agent and design docs, state the `Co-Authored-By:` trailer rule in
  `docs/GIT_CONVENTION.md`, and remove the duplicated changelog rule.
- Docs: define the caller intent, caller constraint, eligible window,
  dispatch action, split action, and displayable window terms; use the
  package's `display-buffer-alist` entry and the displayable window in
  the README, Commentary, changelog, and test names; rename
  `dp-prefix--with-editing-window` to
  `dp-prefix--with-displayable-window`.
- Docs: add `docs/DESIGN_RULESET.md` as the design authority, define the
  chosen window, caller intent info, cannot display, built-in prefix
  command, and package prefix command terms in
  `docs/DOCUMENTATION_CONVENTION.md`, and record the settled display
  rules.
- Docs: move the maintainer docs under `docs/` and split the git and
  changelog conventions from the terms file.
- Docs: add `CONTRIBUTING.md` for the developer commands, verification,
  and dependency rules, and reduce `AGENTS.md` to the agent index.
- Docs: add `docs/DISPLAY_BUFFER_MATRIX.md`, the Emacs 31.1
  action-function and action-alist matrix used to check the design.
- Docs: define the window prompt and the dispatch prompt in
  `docs/DOCUMENTATION_CONVENTION.md` and use them in the design, README,
  matrix, CONTRIBUTING, and Commentary.

## [0.1.0] - 2026-10-30

### User-visible Changes

- Add: `disbuf-pivot-action-mode`, which installs the package's entry
  in `display-buffer-alist`.  It reuses a window that displays the
  buffer, uses the selected window, splits, or asks with `ace-window`; a
  request for a tab or frame asks for the target, then for a window when
  one is needed.
- Add: `disbuf-pivot-same-window-prefix`,
  `disbuf-pivot-other-window-prefix`,
  `disbuf-pivot-other-tab-prefix`, and
  `disbuf-pivot-other-frame-prefix`.
  `disbuf-pivot-prefix-mode` remaps the four built-in prefix commands to
  these commands; it does not advise `display-buffer`.
- Add: the prefix commands choose the most recently used displayable window
  when the selected window cannot display a buffer.  The window prompt
  says in the echo area when a chosen window cannot display the buffer,
  and shows `? for actions` when `aw-dispatch-alist` binds `?`.
- Add: the frame prompt offers top-level frames, disambiguates repeated
  names, makes a new frame for a new name, and asks for a tab when
  `tab-bar-mode` is active or the frame has more than one tab.
- Add: `disbuf-pivot-tab-bar-read-tab-name` reads tab names from the
  tab bar, the closed-tab history, the configured sort, and the
  annotations.  In `disbuf-pivot-tab-bar.el`,
  `disbuf-pivot-tab-bar-read-function` can replace the plain reader.
- Add: `disbuf-pivot-tab-bar-consult.el`, the optional consult reader
  and the mode that installs it, with the PGTK child-frame cleanup and
  the minibuffer-height preservation.  It needs only `consult` and the
  display package.
- Fix: a nil `pop-up-frames` value no longer asks for a frame; child
  frames are not offered; repeated frame names are disambiguated; the
  tab and frame window prompts honor `inhibit-same-window`; the
  other-window prefix follows `reusable-frames` and
  `inhibit-same-window`; a tab name that occurs more than once selects
  its own tab; the prefix commands search the parent frame of a child
  frame.
- Doc: the package and repository are `disbuf-pivot`; the source URL
  headers name the repository, and the README and codification describe
  the behavior and terms.

[Unreleased]: https://github.com/IceAsteroid/disbuf-pivot/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/IceAsteroid/disbuf-pivot/releases/tag/v0.1.0
