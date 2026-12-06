# TODO

Current branch: `design/action-rules`.
Normative specification: `docs/DESIGN_RULESET.md`.

## Implementation milestones

Design settled in `docs/DESIGN_RULESET.md`; Milestones 1–5c
implemented, Milestone 6 remaining.  Order of work (see
`docs/DESIGN_RULESET.md` section 11):

1. [x] Core options/faces, per-buffer `displayable` / `eligible` /
   `splittable` predicates, cannot-prompt context guards, safe
   `dp-action--action` reentrancy, and `disbuf-pivot-exclude-conditions`.
2. [x] Own window-labeling overlays, own split primitives,
   `disbuf-pivot-window-keys` (default digits `1`–`9`, uniform
   fixed-width multi-key overflow) and `disbuf-pivot-split-actions`
   (default `b`/`r`/`f`, zero `ace-window` coupling), direct
   `display-buffer-in-side-window` dispatch prompt menu (header,
   responsive logical-wrapped 3/2/1 groups governed by
   `disbuf-pivot-menu-min-column-width` and
   `disbuf-pivot-menu-min-height`, other-window scrolling without focus
   change, small-frame echo-area fallback keeping window labels,
   split-target read for >1 splittable windows, `M-1`..`M-6` +
   always-present `M-0` with `(KEY . nil)` shadowing), `C-g` abort, and
   `"Bypass pivot"` (`M-b`) nil choice.  Remove `aw-select`,
   `disbuf-pivot-mode-line-help`, and automatic splitting from core
   (keeping a compatibility bridge for `disbuf-pivot-prefix.el` until
   step 5 removes the legacy split helper and prefix select option).
3. [x] Effective-intent classifier (reuse-first caller function lists
   like `C-x 5 b`, non-list `ACTION` / dynamic `pop-up-frames` /
   `display-buffer-reuse-frames`), `dp-action--run` regulated dispatch
   for `display-buffer-reuse-window` and `display-buffer-same-window`,
   `window--display-buffer` `TYPE` propagation (`'reuse` / `'window` /
   `'tab` / `'frame`), `inhibit-same-window` override and conflict,
   `display-buffer-full-frame`, `reuse-indirect`, `mode` default,
   variable-symbol `previous-window`, cross-frame reuse default, `"Use
   caller intent"` under recursion guard, header info formatting
   (`Caller (<category>): ...`, source-labeled entries, window facts),
   and Section 10 failure-after-choice handling.
3b. [x] Pre-Milestone-4 dispatch prompt menu polish: rename
   `disbuf-pivot-eligible-label` / `disbuf-pivot-ineligible-label` to
   `disbuf-pivot-active-key` / `disbuf-pivot-inactive-key`; always show
   `[M-c] Use caller intent` (dimmed with echo-area rationale when
   unexecutable); always show the window-settings group (`(None)` in
   `shadow` when empty); always show `Default:` in the dispatch prompt
   menu header (with parenthetical role/effect, or `Default: (None)` in
   `shadow`); add the `placement-path` (`Path:`) part to
   `disbuf-pivot-header-info` (quoted frame/tab names when a prior frame
   prompt or tab prompt ran); and prefix window facts with `Fact: `.
4. [x] Tab prompt scope (`disbuf-pivot-tab-prompt-scope`, `"Select or
   create tab"` / `"Select or create frame"` prompt strings with scope
   suffixes and caller intent, first-candidate preselection with empty
   `DEF` and `M-n` support at and outside the pivot, normal candidates
   and existing-target selection for `display-buffer-in-new-tab` and
   `display-buffer-pop-up-frame` / `pop-up-frames`, `(new)` /
   `(current)` / `(reuse)` markers in the state column of a tab
   candidate annotation, reusable tab candidates honoring
   `ignore-current-tab` only for the tab prompt default,
   single-evaluation `tab-name` / `tab-group`,
   `(tab-bar-new-tab-choice t)` at the pivot, `tab-bar-show` enabling,
   widened `disbuf-pivot-tab-bar-show-extra-states` with
   `disbuf-pivot-tab-bar-frame-face` and
   `disbuf-pivot-tab-bar-new-face` plus automatic display of the frame
   column of a tab candidate annotation on multi-frame prompts and the
   buffer column on other-frame candidates, scope-relative `(closed)`
   tab history candidates, no out-of-frame / `(closed)` / `(new)`
   preview in the consult tab reader), tab prompt default / frame prompt
   default rules, existing-vs-new target placement paths (existing
   target -> dispatch prompt skipping undisplayable windows in the
   dispatch prompt default and showing `Path:`; new target -> selected
   window with no dispatch prompt), and Commentary/docstring term
   cleanup in `disbuf-pivot-tab-bar.el` and
   `disbuf-pivot-tab-bar-consult.el`.
5. [x] Package prefix commands: dedicated one-shot
   `display-buffer-overriding-action` wrapper (avoiding
   `display-buffer-override-next-command`'s double
   `window--display-buffer` call, preserving `C-u` and mouse sequences,
   disarming an already-armed package prefix command cleanly, and
   remaining armed on incidental displays) wired to the dispatch prompt,
   tab prompt, and frame prompt.  Keep all four header info parts
   (showing the caller's ACTION in `Caller:` and labeling entries from
   another `display-buffer-alist` entry as `"display-buffer-alist"`),
   keep `[M-c]` inactive across all four package prefix commands, and
   skip the package's `display-buffer-alist` entry for that call on
   `M-b`.  Allow `disbuf-pivot-same-window-prefix` unprompted display in
   `executing-kbd-macro` and `noninteractive` when displayable; scope
   `disbuf-pivot-other-window-prefix` strictly to the current window
   label scope (`Default:` is the first eligible `(reuse)` window else
   `(None)`); scope `disbuf-pivot-other-tab-prefix` strictly to the
   selected frame; and ignore `frame-predicate` in
   `disbuf-pivot-other-frame-prefix`.  Add frame candidate annotations
   (`(current)` / `(reuse)`) and informational `(reuse)` in the state
   column of a tab candidate annotation across every tab prompt at the
   pivot with Section 6–7 preselection rules, restore the original
   frame, tab, and window on `C-g` and `M-b` in `dp-action-tab`,
   `dp-action--frame`, and redirected child frames, drop top-level
   redirection while following `frame-parent` up to the top-level frame
   for child frames without `with-selected-window`, and add
   `reusable-frames` header phrasing under the package's
   `display-buffer-alist` entry with quoted frame names.  Merge
   `disbuf-pivot-other-window-prefix-select` into
   `disbuf-pivot-action-select`, and remove the Milestone 2
   compatibility bridge (`disbuf-pivot-window-utility-split-p` and
   legacy helpers) and stale docstrings in `disbuf-pivot-prefix.el`.
5b. [x] Widen `disbuf-pivot-reuse` (default `auto`) from `auto` / `ask`
   to also accept `(auto . CONDITIONS)` and `(ask . CONDITIONS)` (where
   `CONDITIONS` is a list of `buffer-match-p` conditions evaluated with
   the caller's ACTION as the third argument so `category` matches; when
   asking, the dispatch prompt default is the preferred reusable window
   `(reuse)`, or `"Reuse in frame \"NAME\""` on another frame; does not
   apply to package prefix commands).  Add `disbuf-pivot-same-window`
   (default `auto`) accepting the same four values (`auto`, `ask`,
   `(auto . CONDITIONS)`, `(ask . CONDITIONS)`), governing both explicit
   `display-buffer-same-window` callers (when asking, the dispatch
   prompt default is the selected window `(same window)`) and the
   regulated `display-buffer-same-window` step in
   `disbuf-pivot-action-functions` (when asking, the dispatch prompt
   default is the selected window `(selected window)`), while
   `disbuf-pivot-same-window-prefix` remains unprompted when the
   selected window is displayable and
   `disbuf-pivot-same-window-conflict` continues to govern same-window
   conflicts.  Add `caller-buffer` as the first part of
   `disbuf-pivot-header-info` (included under default `t`,
   hidden under `nil`, selectable in the Customize `set`), rendering
   `Caller buffer: "<name>" [<major-mode>]` above `Caller intent:`
   across all dispatch prompts, and rename the caller intent header
   label from `Caller:` / `Caller (<category>):` to `Caller intent:` /
   `Caller intent (<category>):`.  Add
   `disbuf-pivot-tab-frame-buffer-info` (default `t`; accepts `t`,
   `nil`, or a subset list of `(name mode)`) to show caller
   buffer info inside `(caller: ...)` with quoted buffer name and exact
   `major-mode` symbol in literal square brackets (`"<name>"
   [<major-mode>]`), separated from caller intent by `; ` and collapsing
   cleanly when absent across caller tab prompts, caller frame prompts,
   package prefix commands, and the frame prompt's tab step (leaving tab
   prompts outside the pivot unchanged).  Quote the frame name in the
   tab prompt scope suffix consistently as `(frame "NAME")`.  Verify the
   `disbuf-pivot-action-functions` customization rules (only
   `display-buffer-reuse-window` and `display-buffer-same-window` run
   through regulated handlers, `disbuf-pivot-action-choose-window` opens
   the dispatch prompt, other added action functions run directly via
   `funcall` as unintercepted display primitives, `M-b` exits the entire
   list to return `nil`, and an exhausted or `nil` list returns `nil` to
   `display-buffer`).
5c. [x] Window label annotations and faces: append informational
   `(current)` (selected window, including when ineligible or
   inhibited), `(reuse)` (any window in the window label scope
   displaying the buffer directly or matching a non-nil `reuse-indirect`
   entry, regardless of eligibility or `inhibit-same-window`, as well as
   any window in the scope matched by `display-buffer-reuse-mode-window`),
   or `(current, reuse)` in the Windows group of the dispatch prompt
   menu only (leaving each window's `[KEY]` overlay clean and omitting
   `(side)`, `(dedicated)`, `(excluded)`, and `(previous)` from the
   Windows group).  Add the shared face `disbuf-pivot-annotation`
   (`:inherit font-lock-type-face`, `:group 'disbuf-pivot`) in
   `disbuf-pivot-window-utility.el`, have `disbuf-pivot-tab-bar.el`
   require `dp-window-utility`, and use `disbuf-pivot-annotation` for
   `(current)`, `(reuse)`, and `(current, reuse)` across frame candidate
   annotations, the state column of a tab candidate annotation, and
   window label annotations.  Drop the `-face` suffix from all seven
   `disbuf-pivot-tab-bar-*` faces cleanly before `v0.2.0`
   (`disbuf-pivot-tab-bar-index`, `disbuf-pivot-tab-bar-closed`,
   `disbuf-pivot-tab-bar-frame`, `disbuf-pivot-tab-bar-new`,
   `disbuf-pivot-tab-bar-buffer`, `disbuf-pivot-tab-bar-window`, and
   `disbuf-pivot-tab-bar-group`), with `disbuf-pivot-tab-bar-index`
   styling `[N]` only in the state column of a tab candidate annotation
   and dropping `"state markers"` from its docstring.  Sync
   `CONTRIBUTING.md`'s internal dependency directions and `README.md`'s
   face names, and add Buttercup test coverage across dispatch prompts,
   tab prompts, and frame prompts.
6. [ ] Implement settled Milestone 6 behavioral fixes — quote
   `"Reuse window \"<buf>\""` on `[M-c]` for same-frame ineligible
   reusable windows when `disbuf-pivot-reuse` asks or
   `inhibit-same-window` with an empty caller's function list finds a
   reusable window (and remove the unreachable copy in
   `dp-action--handle-previous-window`), mark `[M-c]` inactive
   (`disbuf-pivot-inactive-key`, echo-area rationale `"selected window
   is dedicated"`) for lone `display-buffer-same-window` on a
   dedicated-to-self selected window when `disbuf-pivot-same-window`
   resolves to `ask` (keeping `[KEY]`, `Default:`, and caller's fallback
   chains active), Respect (return `nil`, no prompt, without consulting
   `disbuf-pivot-same-window`) explicit `display-buffer-same-window`
   when `inhibit-same-window` is nil and the selected window is a live
   non-dedicated side window (keeping dedicated side windows
   undisplayable so they open the dispatch prompt), and match Emacs
   31.1's `(or (not (window-dedicated-p win)) (eq buffer (window-buffer
   win)))` predicate in `display-buffer-reuse-mode-window` rather than
   excluding `window-side` (protecting dedicated side windows showing
   another buffer while governing same-buffer or non-dedicated side
   windows under `disbuf-pivot-reuse`); add Buttercup test coverage for
   `docs/DESIGN_RULESET.md` sections 2–10 (including those four
   behavioral fixes, Milestone 5b options, caller buffer info in
   dispatch prompts, tab prompts, and frame prompts, quoted `(frame
   "NAME")` scope suffixes, custom `disbuf-pivot-action-functions`,
   Milestone 5c window label annotations and faces, interactive `M-0`
   and `M-2`/`M-3`/`M-5`/`M-6` window-setting toggles,
   `post-command-select-window` vs. `disbuf-pivot-action-select`,
   remaining action functions and action alist entries,
   `disbuf-pivot-tab-bar` options and commands, and failure after the
   choice); extend `make check-consult` and CI to run the
   `disbuf-pivot-tab-bar-consult` Buttercup specs (`test-consult`,
   installing Eldev in CI's `consult` job, and testing
   `dp-tab-bar-consult--state` `'return`,
   `disbuf-pivot-tab-bar-consult-mode`,
   `disbuf-pivot-tab-bar-consult-purge-child-frames`, and
   `dp-tab-bar-consult--select-tab`); drop `ace-window` (and `avy`) from
   `Package-Requires`, `Makefile`, and CI; sync `README.md` (including
   one compact inline dispatch prompt visual glance plus links to the
   diagrams in `docs/DESIGN_RULESET.md`), `CONTRIBUTING.md`, and
   `CHANGELOG.md`, and apply remaining terminology cleanups across `.el`
   and `test/` files.

## Deferred open decisions

### Atom windows (`display-buffer-in-atom-window`)

Deferred; currently `Respect` in `docs/DESIGN_RULESET.md`.

- Without a non-nil `window` entry in the combined action alist,
  `display-buffer-in-atom-window` defaults to the selected window
  (`window.el.gz:692`), which can be unexpected.
- Future option: respect an explicit non-nil `window` entry and regulate
  implicit selected-window attachment with an anchor prompt.

### Package prefix commands in child frames

Deferred; child-frame `frame-parent` redirection remains in
`disbuf-pivot-prefix.el` (Milestone 5 drops top-level redirection
and follows `frame-parent` up to the top-level frame without
`with-selected-window`).

- Built-in prefix commands (`same-window-prefix`,
  `other-window-prefix`, `other-tab-prefix`, `other-frame-prefix`)
  operate on the selected frame without redirecting via `frame-parent`.
- Future option: remove child-frame `frame-parent` redirection in
  `disbuf-pivot-prefix.el`, or keep it if child frames remain strictly
  pop-up frames.

### Re-pivoting an already displayed buffer

Deferred; `disbuf-pivot` currently acts only at `display-buffer` calls
and via package prefix commands.

- Re-pivoting a buffer already displayed in a window currently requires
  invoking another display command.
- Future option: an interactive command or mode to re-pivot an already
  displayed buffer by opening the dispatch prompt, tab prompt, or frame
  prompt for that buffer.
