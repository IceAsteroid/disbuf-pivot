# Changelog

## [Unreleased]

### User-visible Changes

- **Add: Execute the dispatch prompt default with `SPC` and unify
  dispatch prompt default rules.** [dispatch-prompt-default]
  - Bind fixed `SPC` as the default key (reserving `SPC` alongside
    `C-g`, `C-M-g`, `DEL`, and `ESC` so window labels, split actions,
    and scroll bindings cannot capture it; not bound during multi-key
    input or split-target selection, while preserving Emacs type-ahead).
    Pressing `SPC` executes the window label, dispatch action, or split
    action shown as the dispatch prompt default (honoring window-setting
    toggles), or, when no executable dispatch prompt default applies,
    echoes `"disbuf-pivot: [SPC] is inactive (no dispatch prompt default)"`
    and keeps the dispatch prompt open.
  - Format the dispatch prompt default in both the dispatch prompt menu
    header and the echo-area prompt as `Default [SPC]: <choice>` (with
    `"Default "` and `": "` in `bold` and inner `SPC` and the listed key
    in `disbuf-pivot-active-key`) or `Default [SPC]: (None)` (with
    `[SPC]` in `disbuf-pivot-inactive-key` and `(None)` in `shadow`).
    In `disbuf-pivot-window-utility-dispatch-prompt`, reject ineligible
    `:window` `:default` specs and style `[SPC]` with
    `disbuf-pivot-inactive-key` for a string `:default`.
  - Unify dispatch prompt default priority rules: keep
    `Default [SPC]: (None)` across all prompting same-window conflict
    subcases; default `disbuf-pivot-other-window-prefix` to the sole
    eligible window `(other window)` when no eligible window displays
    the buffer and exactly 1 eligible window is in the window label
    scope; and when `[M-c]` is inactive with no conflict and no
    preferred window, offer `disbuf-pivot-window-utility-split-fair`
    (`[KEY] <description> (window [W])` or `(choose window)`) whenever
    zero eligible windows and at least one splittable window exist in
    the window label scope and that split action is present in
    `disbuf-pivot-split-actions`.
  - Fix caller's fallback chain handling for
    `display-buffer-same-window` (across prompting subcases, including
    same-window conflicts, dedicated-to-self windows when asking, and
    undisplayable non-conflicted windows) and unmatched
    `display-buffer-in-previous-window`: skip inapplicable
    `display-buffer-no-window` (when `allow-no-window` is `nil`) and
    mark `[M-c]` inactive if no runnable function remains; for
    undisplayable non-conflicted `display-buffer-same-window` and
    unmatched `display-buffer-in-previous-window`, set the dispatch
    prompt default to `[M-c] Use caller intent (<next runnable fallback
    effect>)` when a runnable function remains.
  - Sync `README.md` with the `Default [SPC]:` layout and `SPC` key
    behavior.

- **Add: Separate faces for window label overlays.**  Add
  `disbuf-pivot-active-key-overlay` (inheriting
  `disbuf-pivot-active-key`) and `disbuf-pivot-inactive-key-overlay`
  (inheriting `disbuf-pivot-inactive-key`) in the `disbuf-pivot`
  Customize group for window label overlays drawn on windows.  The
  dispatch prompt menu and echo-area prompt remain on
  `disbuf-pivot-active-key` and `disbuf-pivot-inactive-key`, so users
  can customize overlay `:height` or styling without altering the
  dispatch prompt menu layout.

### Internal Changes

- **Internal: Add dispatch prompt default resolution helpers, update
  documentation, and expand Buttercup tests.** [dispatch-prompt-default]
  - Add `disbuf-pivot-window-utility--resolve-default`,
    `disbuf-pivot-window-utility--format-default-line`, `:no-split-default`
    handling, and `disbuf-pivot-action--next-runnable-fallback`.
  - Update `docs/DOCUMENTATION_CONVENTION.md` and `docs/DESIGN_RULESET.md`
    with the consolidated `### Dispatch prompt default` subsection and
    table in section 5, reserved keys, face roles, and cross-references
    across sections 3, 4, 6, 7, and 8.
  - Update affected Buttercup tests and add coverage for the new
    dispatch prompt default rules and `SPC` handling.

## [0.2.0] - 2026-12-09

### User-visible Changes

- **Remove (Breaking): Drop `ace-window` dependency and automatic
  splitting.**
  - Remove `ace-window` from `Package-Requires` so the package requires
    only Emacs 31.1 (`consult` remains optional), and stop calling
    `aw-select`.
  - Remove `disbuf-pivot-action-split-or-ask`,
    `disbuf-pivot-window-utility-split-p`,
    `disbuf-pivot-window-utility-split-maximum`,
    `disbuf-pivot-window-utility-split-maximum-exclude-dedicated`,
    `disbuf-pivot-window-utility-split-maximum-exclude-side`,
    `disbuf-pivot-window-utility-choose-display-window`,
    `disbuf-pivot-window-utility-choose-sole-window`, and
    `disbuf-pivot-window-utility-choose-tab-window`.
  - Change the default of `disbuf-pivot-action-functions` to
    `(display-buffer-reuse-window display-buffer-same-window
    disbuf-pivot-action-choose-window)`.

- **Change (Breaking): Merge `disbuf-pivot-other-window-prefix-select`
  into `disbuf-pivot-action-select`.**  Remove
  `disbuf-pivot-other-window-prefix-select` and govern window selection
  after any dispatch prompt across `disbuf-pivot-action-mode` and
  `disbuf-pivot-prefix-mode` through `disbuf-pivot-action-select`.  Its
  default changes from `t` to `auto`, honoring the caller and
  `post-command-select-window`.

- **Change (Breaking): Drop `-face` suffixes from
  `disbuf-pivot-tab-bar-*` faces and add package faces.**
  [annotation-face]
  - Rename `disbuf-pivot-tab-bar-index-face`,
    `disbuf-pivot-tab-bar-closed-face`,
    `disbuf-pivot-tab-bar-buffer-face`,
    `disbuf-pivot-tab-bar-window-face`, and
    `disbuf-pivot-tab-bar-group-face` to `disbuf-pivot-tab-bar-index`,
    `disbuf-pivot-tab-bar-closed`, `disbuf-pivot-tab-bar-buffer`,
    `disbuf-pivot-tab-bar-window`, and `disbuf-pivot-tab-bar-group`.
    `disbuf-pivot-tab-bar-index` styles `[N]` only in the state column
    of a tab candidate annotation.
  - Add `disbuf-pivot-active-key`, `disbuf-pivot-inactive-key`,
    `disbuf-pivot-tab-bar-frame`, `disbuf-pivot-tab-bar-new`, and the
    shared `disbuf-pivot-annotation` face styling `(current)`,
    `(reuse)`, and `(current, reuse)` across window label annotations,
    frame candidate annotations, and the state column of a tab candidate
    annotation.

- **Add: Synchronous dispatch prompt with window labels, split actions,
  and window-setting toggles.**
  - Draw window labels (`disbuf-pivot-window-keys`, defaulting to digits
    `1`–`9` with uniform fixed-width multi-key overflow) on every window
    in the window label scope alongside a responsive, scrollable
    dispatch prompt menu (`disbuf-pivot-window-utility-dispatch-prompt`)
    displayed directly with `display-buffer-in-side-window`.  Pressing
    an ineligible window label reports why in the echo area and keeps
    the dispatch prompt open.  Configure minimum dimensions with
    `disbuf-pivot-menu-min-column-width` and
    `disbuf-pivot-menu-min-height`.
  - Scroll a tall dispatch prompt menu with `scroll-other-window`,
    `scroll-other-window-down`, or mouse wheel without moving
    `selected-window`.  On small frames, fall back to a compact
    echo-area prompt while keeping window labels drawn.
  - Replace automatic splitting with explicit split actions in
    `disbuf-pivot-split-actions`, defaulting to `b` for Split below, `r`
    for Split right, and `f` for Split fair
    (`disbuf-pivot-window-utility-split-fair`).  A split action splits a
    sole splittable window immediately or runs split-target selection
    when more than one exists; a dedicated normal window remains
    undisplayable yet splittable.
  - Provide dispatch actions on `M-c` (`"Use caller intent"`,
    `"Display full frame"`, `"Reuse in frame \"NAME\""`, or
    `"Reuse window \"<buf>\""`) and `M-n` (`"Leave undisplayed"` when
    `allow-no-window` is non-nil).  Provide the bypass key `M-b`
    (`"Bypass pivot"`, nil choice) and `C-g` to abort.
  - Add stay-open window-setting toggles on `M-1`–`M-6` and the
    window-settings group toggle on `M-0`; toggling a window-setting
    entry off locally shadows its key with `nil` without altering the
    caller's ACTION.
  - Add predicates for displayable, eligible, and splittable windows
    (`disbuf-pivot-window-utility-displayable-p`,
    `disbuf-pivot-window-utility-eligible-p`, and
    `disbuf-pivot-window-utility-splittable-p`), plus
    `disbuf-pivot-window-utility-ineligible-reason` and
    `disbuf-pivot-window-utility-unsplittable-reason` to report why a
    window is ineligible or unsplittable.

- **Add: Dispatch prompt menu header info, `Default:`, and `[M-c]`.**
  - Always show `Default:`, `[M-c]`, and the window-settings group in
    the dispatch prompt menu, rendering `(None)` when no dispatch prompt
    default or window-setting entry applies.  When `[M-c]` cannot run,
    including for lone `display-buffer-same-window` on a selected window
    dedicated to the displayed buffer, style it with
    `disbuf-pivot-inactive-key` and report the rationale in the echo
    area.
  - Add `disbuf-pivot-header-info` (default `t`) to control the five
    optional header info parts: `caller-buffer`, `caller-intent`,
    `source-entries`, `placement-path`, and `window-facts`.  They render
    `Caller buffer:`, `Caller intent:` with optional `category` and the
    caller's fallback chain, source-labeled entries, `Path:`, and
    `Fact:`, including non-default `reusable-frames` phrasing in
    `Caller intent:` or source-labeled entries according to its source.

- **Add: Window label, tab candidate, and frame candidate annotations.**
  - Append informational window label annotations (`(current)`,
    `(reuse)`, and `(current, reuse)`) in the Windows group of the
    dispatch prompt menu only, leaving each window's `[KEY]` overlay
    clean.
  - Add frame candidate annotations (`(current)`, `(reuse)`, and
    `(current, reuse)`) across all frame prompts, and show informational
    `(reuse)` in the state column of a tab candidate annotation at the
    pivot.

- **Add: Classify effective intent across all 19 Emacs 31.1 action
  functions.** [intent-classifier]
  - Classify effective intent across all 19 Emacs 31.1 action functions,
    reuse-first caller function lists (such as
    `display-buffer--other-frame-action`), non-list `ACTION` values
    (`t`, `'other-window`), `tab-name` or `tab-group`, and alist or
    dynamic `pop-up-frames` and `display-buffer-reuse-frames`.
  - Respect fixed-place action functions
    (`display-buffer-in-side-window`, `display-buffer-in-atom-window`,
    `display-buffer-in-child-frame`), uncovered action functions, and
    explicit `display-buffer-same-window` on a live non-dedicated side
    window when `inhibit-same-window` is `nil` by returning `nil`
    without prompting.  Return `fail` for `display-buffer-no-window`
    when `allow-no-window` is non-nil.
  - Regulate relative placement, `display-buffer-full-frame` (leaving
    other windows intact when choosing a window label), and
    `display-buffer-in-previous-window` (dereferencing bound variable
    symbols in `previous-window` and consulting `disbuf-pivot-reuse`
    when no previous window is usable).  Regulate
    `display-buffer-reuse-window` with `reuse-indirect` `'buffer`
    no-swap behavior and `display-buffer-reuse-mode-window` with default
    `mode`, 4-tier priority, and Emacs 31.1's `window-dedicated-p`
    predicate.
  - Run `disbuf-pivot-action-functions` for no-preference calls,
    accepting a single action function (including an uncompiled lambda)
    or a list.  Only `display-buffer-reuse-window` and
    `display-buffer-same-window` honor `disbuf-pivot-reuse` and
    `disbuf-pivot-same-window`; any other function runs directly as a
    display primitive via `funcall`, and pressing `M-b` exits the list
    immediately.
  - Propagate exact `window--display-buffer` `TYPE` values (`'reuse`,
    `'window`, `'tab`, `'frame`) across every display path.  Recover
    from failure after the choice by re-prompting on a dead window, dead
    frame, vanished tab, split failure, or `nil` `"Use caller intent"`
    return, reporting and returning `fail` when a display primitive
    returns `nil`, and propagating errors.

- **Add: Conditional reuse, same-window, conflict, and exclusion
  options.**
  - Add `disbuf-pivot-reuse` and `disbuf-pivot-same-window` (both
    defaulting to `auto`).  Both accept `auto`, `ask`,
    `(auto . CONDITIONS)`, or `(ask . CONDITIONS)` evaluated via
    `buffer-match-p` with the caller's ACTION so `(category . SYMBOL)`
    matches.  Neither option applies to package prefix commands.
  - Add `disbuf-pivot-same-window-conflict` (default `ask`, or
    `same-window`) to govern same-window conflicts.
  - Add `disbuf-pivot-exclude-conditions` (default `nil`), accepting
    `buffer-match-p` conditions including `category` and `this-command`.
    Excluded buffers do not match the package's `display-buffer-alist`
    entry and fall through to later `display-buffer-alist` entries and
    Emacs's combined function list.
  - Add a top-level `disbuf-pivot` Customize group containing
    `disbuf-pivot-action`, `disbuf-pivot-prefix`, and
    `disbuf-pivot-tab-bar`.

- **Add: Expand cannot-prompt context guards.** [cannot-prompt]  Guard
  keyboard macro execution (`executing-kbd-macro`), timers, process
  filters and sentinels, and recursive display in addition to batch and
  an active minibuffer, returning `nil` without prompting.  Recursive
  display covers an open dispatch prompt, making a tab or frame, and
  consult tab reader previews.  Add
  `disbuf-pivot-window-utility-cannot-prompt-p` to check whether the
  package cannot prompt.

- **Add: Tab prompt scope, tab annotation columns, and caller buffer
  info.**
  - Add `disbuf-pivot-tab-prompt-scope` (default `nil`) and an optional
    `scope` argument on `disbuf-pivot-tab-bar-read-tab-name` for tab
    prompts outside the pivot, plus an optional `candidates` argument on
    `disbuf-pivot-tab-bar-select-tab` for multi-frame and reusable tab
    snapshots.  Tab prompts at the pivot remain scoped to the selected
    frame plus every reusable tab from `reusable-frames` for
    `display-buffer-in-tab`, honoring `ignore-current-tab` only for the
    tab prompt default.
  - Add `disbuf-pivot-tab-frame-buffer-info` (default `t`) to show
    caller buffer info inside `(caller: ...)` across tab prompts and
    frame prompts at the pivot.
  - Widen `disbuf-pivot-tab-bar-show-extra-states` to accept `nil`, `t`,
    or a subset of `(state frame windows group buffers)` with Customize
    tag `"State (index and annotations)"`.  Show the frame column of a
    tab candidate annotation automatically when offered active tabs span
    multiple frames, and show the buffer column for candidates on
    another frame.
  - Mark a caller's non-existing non-history `tab-name` with `(new)` and
    scope-relative tab history candidates with `(closed)`, suppress
    Marginalia in frame prompts when
    `disbuf-pivot-tab-bar-disable-marginalia` is non-nil, and restrict
    consult tab reader previews to active tabs on the selected frame.

- **Change: Standardize tab prompt and frame prompt preselection and
  placement paths.**
  - Standardize prompt strings on `"Select or create tab"` and
    `"Select or create frame"` with quoted `(frame "NAME")` scope
    suffixes and caller intent, including `ignore current tab`.  Offer
    existing targets alongside making a new tab or frame for
    `display-buffer-in-new-tab` and `display-buffer-pop-up-frame` or
    `pop-up-frames`.
  - Preselect the tab prompt default or frame prompt default as the
    first candidate and on `M-n`, updating
    `disbuf-pivot-tab-bar-read-function` to receive pre-pinned
    candidates and `preselect` while keeping `completing-read` `DEF`
    empty so empty input makes a new unnamed tab or frame.
  - Route existing tab targets (and existing frames after any tab prompt
    step) to the dispatch prompt with `Path:` and inactive `[M-c]`, and
    route new tabs and frames directly to their selected window (`'tab`
    or `'frame`).  Restore the original frame, tab, and window on `C-g`
    or `M-b`.
  - Evaluate function-valued `tab-name` and `tab-group` at most once per
    call, bind `(tab-bar-new-tab-choice t)` when making a new tab at the
    pivot, enable `tab-bar-mode` when `tab-bar-show` is non-nil, and
    merge typed new frame names into `pop-up-frame-parameters`.

- **Change: Update package prefix commands for the dispatch prompt, tab
  prompt, and frame prompt.**
  - Connect all four package prefix commands to the dispatch prompt, tab
    prompt, and frame prompt with header info controlled by
    `disbuf-pivot-header-info` (labeling action alist entries from
    another matching `display-buffer-alist` entry as
    `"display-buffer-alist"`), inactive `[M-c]`, and single-call `M-b`
    bypass skipping the package's `display-buffer-alist` entry.
  - Keep `disbuf-pivot-same-window-prefix` unprompted when the selected
    window is displayable, including during `executing-kbd-macro` and
    `noninteractive`, and open the dispatch prompt when the selected
    window on a top-level frame cannot display instead of redirecting.
  - Scope `disbuf-pivot-other-window-prefix` to the current window label
    scope, marking the selected window ineligible yet splittable and
    defaulting to the first eligible `(reuse)` window.  Scope
    `disbuf-pivot-other-tab-prefix` to the selected frame and ignore
    `frame-predicate` in `disbuf-pivot-other-frame-prefix`, preselecting
    the first non-current `(reuse)` tab or frame when present.
  - Follow `frame-parent` up to the top-level frame when invoked from a
    child frame and restore the original child frame on `M-b`, `C-g`, or
    a cannot-prompt `nil` return.
  - Replace `display-buffer-override-next-command` with a dedicated
    one-shot `display-buffer-overriding-action` wrapper owning the
    single `window--display-buffer` call.  This avoids duplicate
    `body-function` runs, `'same` `quit-restore` mutation, re-applying
    toggled-off window-setting entries, and `'fail` loss.  The wrapper
    preserves `C-u`, `digit-argument`, mouse sequences, and
    `prefix-command-update` echo-area keystrokes, disarms an
    already-armed package prefix command before arming another, and
    remains armed across incidental displays from deeper minibuffers,
    timers, process filters and sentinels, in-flight tab or frame
    transitions, or recursive display.

- **Fix: Stop prompting during in-flight tab or frame
  transitions.** [tab-frame-transitions]
  - Previously, making a new tab outside the pivot, such as with
    `tab-switch` or `tab-new`, while `disbuf-pivot-same-window` was
    `ask` and `switch-to-buffer-obey-display-actions` was non-nil opened
    the dispatch prompt.  Aborting with `C-g` discarded the previous
    tab's window configuration, and an armed package prefix command was
    consumed by the intermediate `switch-to-buffer` display even when
    `switch-to-buffer-obey-display-actions` was `nil`.
  - Treat in-flight tab or frame transitions (`tab-bar-new-tab-to`,
    `tab-bar-select-tab`, `tab-bar-close-tab`,
    `tab-bar-close-other-tabs`, `tab-bar-undo-close-tab`, `make-frame`,
    and `delete-frame`) as cannot-prompt contexts.  Package prefix
    commands also skip displays during those transitions and remain
    armed for a subsequent display in the same command, or disarm on
    `post-command-hook`.

- **Fix: Treat non-side windows dedicated to the displayed buffer as
  displayable.**  Previously, a non-side window dedicated to the buffer
  being displayed was rejected as undisplayable.  Accept an optional
  `buffer` argument in `disbuf-pivot-window-utility-cannot-display-p`
  and check displayability per buffer across both the package's
  `display-buffer-alist` entry and the package prefix commands so such a
  window remains displayable.

- **Fix: Prevent nested `display-buffer` calls from overwriting the
  outer caller's ACTION.** [action-frame-lookup]  Previously, a nested
  `display-buffer` call, such as inside
  `display-buffer-overriding-action`, overwrote the recorded caller's
  ACTION of the outer call.  Isolate each `display-buffer` call's
  caller's ACTION so nested calls leave outer calls intact.

- **Fix: Make enabling `disbuf-pivot-tab-bar-consult-mode` idempotent.**
  Previously, re-enabling `disbuf-pivot-tab-bar-consult-mode` while it
  was already active overwrote the saved
  `disbuf-pivot-tab-bar-read-function` value, so disabling the mode
  failed to restore it.  Keep the saved value unchanged when re-enabling
  and clear it when disabling.

- **Doc: Refactor `README.md` into a concise user-facing guide.**
  - Reorganize `README.md` into seven sections with an inline ASCII
    dispatch prompt illustration, links to `docs/DESIGN_RULESET.md`,
    installation and setup notes, pop-up window manager pairing, and
    configuration examples.  Add summary tables for effective intent,
    dispatch prompt keys, package prefix commands, options, and faces.
  - Remove internal specification details already documented in
    `docs/DESIGN_RULESET.md` and `CONTRIBUTING.md`, and align wording in
    `README.md`, Commentary, and docstrings with
    `docs/DOCUMENTATION_CONVENTION.md`.

### Internal Changes

- **Internal: Detect in-flight tab or frame transitions in
  `mapbacktrace`.** [tab-frame-transitions]
  - Store guarded transition symbols in
    `disbuf-pivot-window-utility--transition-functions` while keeping
    the five fixed async functions outside it.  Extend
    `disbuf-pivot-window-utility--in-async-or-transition-p` to check
    both, called from `disbuf-pivot-window-utility-cannot-prompt-p` and
    both guards in `disbuf-pivot-prefix.el`.
  - Match `defalias` chains and subr objects in the single
    `mapbacktrace` pass, and inspect `run-hook-with-args` call frames
    against `delete-frame-functions` and dead-frame
    `after-delete-frame-functions` for native-compiled `delete-frame`.

- **Internal: Implement cannot-prompt context checks.** [cannot-prompt]
  Short-circuit on fast checks (`noninteractive`,
  `active-minibuffer-window`, `executing-kbd-macro`,
  `disbuf-pivot-window-utility--in-prompt`,
  `disbuf-pivot-tab-bar--in-progress`, `inhibit-quit`, and
  `waiting-for-user-input-p`) before scanning the stack once in
  `disbuf-pivot-window-utility--in-async-or-transition-p` for
  `timer-event-handler`, `accept-process-output`, `sit-for`,
  `sleep-for`, `delete-process`, and active process filters and
  sentinels.

- **Internal: Inspect active `display-buffer` call frames for the
  caller's ACTION.** [action-frame-lookup]  Replace global
  `disbuf-pivot-action--action` mutation in
  `disbuf-pivot-action-control-p` with
  `disbuf-pivot-action--stack-caller-action` (via
  `disbuf-pivot-action--current-action`, shared by
  `disbuf-pivot-action--display` and `disbuf-pivot-prefix.el`).
  Normalize non-list, improper, and circular `ACTION` values with
  `proper-list-p` and capture `disbuf-pivot-action--extra-action` in the
  same `mapbacktrace` pass.

- **Internal: Replace `disbuf-pivot-action--placed-p` and isolate
  `M-b`.** [intent-classifier]  Replace `disbuf-pivot-action--placed-p`
  with `disbuf-pivot-action--dispatch-by-functions`, and dispatch
  `display-buffer-reuse-window` and `display-buffer-same-window`
  internally in `disbuf-pivot-action--run` using a per-run unique catch
  tag for `M-b` so nested `display-buffer` calls remain isolated.

- **Internal: Require `disbuf-pivot-window-utility` from
  `disbuf-pivot-tab-bar.el`.** [annotation-face]  Place
  `disbuf-pivot-annotation` in `disbuf-pivot-window-utility.el` under
  `:group 'disbuf-pivot` and require `disbuf-pivot-window-utility` from
  `disbuf-pivot-tab-bar.el` rather than duplicating face definitions.

- **Build: Drop `ace-window` and `avy` from `Makefile` and CI, and run
  `disbuf-pivot-tab-bar-consult` tests.**
  - Remove `ACE_WINDOW`, `AVY`, and `check-deps` from `Makefile`, and
    drop `ace-window` and `avy` installation from
    `.github/workflows/test.yml`.
  - Locate `consult-[0-9]*/` via a quoted directory-only shell scan in
    `Makefile`, handling spaces in `ELPA` and ignoring `.signed` files
    or sibling `consult-*` packages.
  - Add `test-consult` to `make check-consult` (requiring `consult` when
    `DISBUF_PIVOT_TEST_CONSULT` is set) and install `eldev` in CI's
    `consult` job.

- **Test: Expand Buttercup coverage across seven test suites.**
  - Add `test/core-test.el`, `test/dispatch-prompt-test.el`,
    `test/intent-rules-test.el`, and `test/prefix-test.el`, and update
    `test/display-ask-test.el`, `test/order-test.el`, and
    `test/tab-frame-test.el` for the synchronous dispatch prompt,
    intent rules, package prefix commands, tab prompts, frame prompts,
    faces, and in-flight tab or frame transitions.
  - Add `disbuf-pivot-tab-bar-consult` unit tests gated on
    `DISBUF_PIVOT_TEST_CONSULT`, align suite names to the `disbuf-pivot`
    prefix, and add top-level `defvar` and `declare-function` forms in
    `test/tab-frame-test.el` so dynamic bindings hold and lazily loaded
    consult functions byte-compile cleanly under `lexical-binding: t`.

- **Docs: Add developer documentation and update agent instructions.**
  - Add `docs/DESIGN_RULESET.md`, `docs/DOCUMENTATION_CONVENTION.md`
    (replacing `TERM_AND_CONVENTION.md`),
    `docs/DISPLAY_BUFFER_MATRIX.md`, `CONTRIBUTING.md`, and `TODO.md`.
  - Reduce `AGENTS.md` to the coding-agent index with term-enforcement
    rules, and add `CLAUDE.md` and `.claude/rules/changelog.md`.

- **Docs: Update `CHANGELOG.md` conventions in `CONTRIBUTING.md`.**
  - Define the audiences for `### User-visible Changes` and
    `### Internal Changes`, add `Change:` and `Remove:` labels with a
    `(Breaking)` marker, and require symptom-first `Fix:` entries and
    behavior-first `Add:`, `Change:`, and `Remove:` entries.
  - Require one top-level bullet per logical change separated by blank
    lines, bold headlines with optional 2-space indented sub-bullets,
    lowercase cross-section pairing tags placed directly after the bold
    headline, explicit GitHub links, and bottom reference links.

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

[Unreleased]: https://github.com/IceAsteroid/disbuf-pivot/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/IceAsteroid/disbuf-pivot/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/IceAsteroid/disbuf-pivot/releases/tag/v0.1.0
