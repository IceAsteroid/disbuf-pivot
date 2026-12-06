# disbuf-pivot

`display-buffer` picks a window from the combined function list.  The
pick is convenient, but it is made without the user.  A dedicated
window, a side window, or a child frame can send the display to an
unintended window or frame; a buffer visible in another tab or frame can
be reused; and a repeated tab or frame name can be ambiguous.  The
buffer can then appear in a place the user did not choose.
`disbuf-pivot` replaces that implicit pick with an explicit one.  The
*pivot* is the point at which the package either respects the effective
intent or replaces that intent with the user's explicit choice.

```text
+-------------------------------------+-------------------------------------+
| [1] main.el                         | [2] *grep*                          |
+-------------------------------------+-------------------------------------+
| [3] *compilation*                                                         |
+===========================================================================+
| Caller buffer: "*grep*" [grep-mode]                                       |
| Caller intent: direction right, preserve size                             |
| Default: [M-c] Use caller intent (direction right)                        |
|---------------------------------------------------------------------------|
| Windows               | Dispatch actions          | Window settings       |
| [1] main.el (current) | Split                     | [M-0] All (on)        |
| [2] *grep* (reuse)    |   [b] Split below         | [M-3] preserve-size   |
| [3] *compilation*     |   [r] Split right         |       (on, new        |
|                       |   [f] Split fair          |       windows only)   |
|                       | Caller intent             |                       |
|                       |   [M-c] Use caller intent |                       |
|                       | Other                     |                       |
|                       |   [M-b] Bypass pivot      |                       |
+===========================================================================+
```

In this example `[3]` is an undisplayable side window, styled with
`disbuf-pivot-inactive-key`; pressing it (or any key styled with that
face) reports why in the echo area and keeps the dispatch prompt open.
See `docs/DESIGN_RULESET.md` for the full
[decision pipeline](docs/DESIGN_RULESET.md#3-decision-pipeline-and-effective-intent),
[dispatch prompt layout](docs/DESIGN_RULESET.md#5-dispatch-prompt-ui-and-interaction),
and
[tab prompt and frame prompt layouts](docs/DESIGN_RULESET.md#6-tab-prompt-and-frame-prompt).

## The package's `display-buffer-alist` entry

`disbuf-pivot-action-mode` adds one entry to `display-buffer-alist`.
For every non-excluded buffer an earlier entry does not take, the entry
classifies the effective intent (covering all 19 Emacs 31.1
`display-buffer-*` action functions, reuse-first caller function lists
such as `display-buffer--other-frame-action`, non-list `ACTION` values,
and dynamic `pop-up-frames` and `display-buffer-reuse-frames`):

- respects fixed-place action functions
  (`display-buffer-in-side-window`, `display-buffer-in-atom-window`,
  `display-buffer-in-child-frame`) and any uncovered action function by
  returning nil without prompting;
- returns `fail` without prompting for `display-buffer-no-window` when
  `allow-no-window` is non-nil (otherwise continues to any later
  function in the caller's function list or no preference);
- handles reuse-first caller function lists
  (`display-buffer-reuse-window` and `display-buffer-reuse-mode-window`,
  honoring `reusable-frames`, `reuse-indirect` including `'buffer`
  no-swap semantics, `mode` defaulting to the buffer's `major-mode` with
  4-tier priority, `pop-up-frames`, and `display-buffer-reuse-frames`;
  `display-buffer-reuse-mode-window` matches Emacs 31.1's `(or (not
  (window-dedicated-p win)) (eq buffer (window-buffer win)))` predicate
  rather than excluding `window-side`, protecting dedicated side windows
  showing another buffer while governing same-buffer or non-dedicated
  side windows under `disbuf-pivot-reuse`): when a reusable window
  exists, `disbuf-pivot-reuse` (`auto`, `ask`, `(auto . CONDITIONS)`, or
  `(ask . CONDITIONS)`, where `CONDITIONS` is a list of `buffer-match-p`
  conditions evaluated with the caller's ACTION as the third argument so
  `category` matches) either reuses it via unprompted display or opens
  the dispatch prompt (offering `"Reuse in frame \"NAME\""` when the
  preferred reusable window is on another frame, or `"Reuse window
  \"<buf>\""` when it is on the selected frame yet ineligible); when
  none exists, the classifier continues with the next function in the
  caller's function list;
- runs the tab prompt or frame prompt for tab or frame actions
  (`display-buffer-in-tab`, `display-buffer-in-new-tab`,
  `display-buffer-pop-up-frame`, `display-buffer-use-some-frame`),
  `tab-name`, `tab-group`, or effective `pop-up-frames`.  Both
  `display-buffer-in-tab` and `display-buffer-in-new-tab` offer normal
  tab candidates and allow choosing any existing tab or making a new
  tab; both `display-buffer-use-some-frame` and
  `display-buffer-pop-up-frame` / `pop-up-frames` offer live visible
  top-level frames (filtered by `frame-predicate` with repeated frame
  names disambiguated and frame candidate annotations `(current)`,
  `(reuse)`, or `(current, reuse)` in `disbuf-pivot-annotation`) and
  allow selecting an existing frame or making a new frame.  Prompt
  strings use `"Select or create tab"` and `"Select or create frame"`
  with caller buffer info (controlled by
  `disbuf-pivot-tab-frame-buffer-info`, default `t`, showing `"<name>"
  [<major-mode>]` inside `(caller: ...)`, `nil`, or a subset of `(name
  mode)`) and caller intent (and `ignore current tab` when
  `ignore-current-tab` is non-nil).  Preselection places the tab prompt
  default or frame prompt default first in the candidate list and
  exposes it on `M-n` while keeping `completing-read` `DEF` empty so
  empty input always makes an unnamed new tab or frame.  Every tab
  prompt at the pivot marks offered tabs displaying the buffer with
  `(reuse)` in the state column of a tab candidate annotation; for
  `display-buffer-in-tab`, every reusable tab from `reusable-frames` is
  added as a candidate (ignoring `ignore-current-tab` when gathering
  candidates and honoring it for the tab prompt default), and
  function-valued `tab-name` and `tab-group` are evaluated once per
  display call.  Choosing an existing frame runs the tab prompt when
  `tab-bar-mode` is active or that frame has more than one tab (using
  that frame as tab prompt scope, showing `(frame "NAME"; caller: ...)`
  when caller buffer info is enabled); choosing an existing tab or frame
  runs the dispatch prompt inside it (skipping undisplayable windows in
  the dispatch prompt default, showing `Path:`, and keeping `[M-c]`
  inactive).  Aborting (`C-g`) in the frame prompt's tab step or
  pressing `M-b` or `C-g` in an existing target's dispatch prompt
  restores the original frame, tab, and window.  Choosing a new tab
  binds `(tab-bar-new-tab-choice t)` and displays directly in its
  selected window (`type = 'tab`) with no dispatch prompt; choosing a
  new frame merges any typed frame name into `pop-up-frame-parameters`
  and displays directly in its selected window (`type = 'frame`).
  Whenever the package selects or makes a tab, it enables `tab-bar-mode`
  if `tab-bar-show` is non-nil;
- handles `display-buffer-same-window`: when `inhibit-same-window` is
  nil and the selected window is a live non-dedicated side window,
  respects it by returning nil without prompting and without consulting
  `disbuf-pivot-same-window` (dedicated side windows remain
  undisplayable and open the dispatch prompt); when the selected window
  is displayable and not inhibited, consults `disbuf-pivot-same-window`
  (default `auto`; accepts `auto`, `ask`, `(auto . CONDITIONS)`, or
  `(ask . CONDITIONS)` using the same `buffer-match-p` rules as
  `disbuf-pivot-reuse`), displaying directly via unprompted display or
  opening the dispatch prompt with `(same window)` as the dispatch
  prompt default (marking `[M-c]` inactive with `"selected window is
  dedicated"` for lone `display-buffer-same-window` on a
  dedicated-to-self selected window while keeping `[KEY]`, `Default:`,
  and caller's fallback chains active); reports conflicts with
  `inhibit-same-window` under `disbuf-pivot-same-window-conflict` (`ask`
  or `same-window`); and opens the dispatch prompt when the selected
  window cannot display;
- regulates strategy, relative placement, `display-buffer-full-frame`
  (where window labels display normally without deleting other windows,
  while `"Display full frame"` runs `display-buffer-full-frame`),
  `display-buffer-in-previous-window` (dereferencing bound variable
  symbols in `previous-window` and consulting `disbuf-pivot-reuse` when
  no previous window is usable), and `inhibit-same-window` calls with an
  empty caller's function list (including non-list `ACTION` such as `t`
  or `'other-window`, keeping the selected window eligible, binding
  `inhibit-same-window` to nil if chosen, and offering `"Reuse window
  \"<buf>\""` on `[M-c]` when the preferred reusable window is on the
  selected frame yet ineligible) through the synchronous dispatch
  prompt;
- otherwise runs `disbuf-pivot-action-functions` (default: regulated
  `display-buffer-reuse-window` honoring `disbuf-pivot-reuse`, regulated
  `display-buffer-same-window` honoring `disbuf-pivot-same-window` with
  `(selected window)` as the dispatch prompt default when asking, and
  `disbuf-pivot-action-choose-window`), propagating exact
  `window--display-buffer` `TYPE` values (`'reuse`, `'window`, `'tab`,
  `'frame`), showing formatted header info (`Caller buffer: "<name>"
  [<major-mode>]`, `Caller intent (<category>): ...`, source-labeled
  entries, `Path: ...` when a prior frame prompt or tab prompt ran, and
  `Fact: ...` window facts), and recovering cleanly from failure after
  the choice (re-prompting on dead windows, frames, or vanished tabs;
  reporting and returning `fail` when a display primitive returns nil;
  propagating errors).

`disbuf-pivot-action-functions` accepts one action function or a list of
action functions and changes the functions and their order: only
`display-buffer-reuse-window` and `display-buffer-same-window` run
through the package's regulated handlers regardless of list order,
`disbuf-pivot-action-choose-window` opens the dispatch prompt, any other
added action function is called directly as a display primitive via
`funcall`, pressing `M-b` inside a regulated handler or
`disbuf-pivot-action-choose-window` exits the entire list and returns
`nil` to `display-buffer`, and dropping
`disbuf-pivot-action-choose-window`, setting the option to `nil`, or
having every function return `nil` returns `nil` to `display-buffer`.
`disbuf-pivot-action-select` (default `auto`) says whether the window
chosen with the dispatch prompt is selected across both
`disbuf-pivot-action-mode` and `disbuf-pivot-prefix-mode`.  The
dispatch prompt draws window labels on every window in the window
label scope (`disbuf-pivot-active-key` and `disbuf-pivot-inactive-key`
faces) and shows the dispatch prompt menu directly via
`display-buffer-in-side-window` with three responsive, logically wrapped
dispatch prompt menu groups (`Windows`, `Dispatch actions`, and `Window
settings`, appending informational window label annotations `(current)`,
`(reuse)`, or `(current, reuse)` in `disbuf-pivot-annotation` in the
Windows group only while leaving each window's `[KEY]` overlay clean,
and showing `(None)` in `Window settings` when no window-setting entry
applies), governed by `disbuf-pivot-window-keys` (digits `1`–`9`
by default with uniform fixed-width multi-key overflow),
`disbuf-pivot-split-actions` (`b` Split below, `r` Split right, `f`
Split fair; splits a sole splittable window immediately or runs
split-target selection when more than one exists),
`disbuf-pivot-header-info` (controls `caller-buffer`, `caller-intent`,
`source-entries`, `placement-path`, and `window-facts`, always showing
`Default:` with a parenthetical role or effect, or `Default: (None)`
when none applies), `disbuf-pivot-menu-min-column-width` (`20`), and
`disbuf-pivot-menu-min-height` (`5`).  Tall menus scroll via standard
Emacs `scroll-other-window` / `scroll-other-window-down` bindings
without changing `selected-window`; frames below the minimum width or
height keep window labels drawn and fall back to a compact echo-area
prompt.  Present window-setting entries (`dedicated`,
`window-parameters`, `preserve-size`, `window-height`, `window-width`,
`window-size`) get fixed `M-1`..`M-6` toggles plus `M-0` (`All`),
shadowing disabled entries locally with `(KEY . nil)`.  `M-c` (`"Use
caller intent"`) is always shown in the dispatch action group — running
the caller's function list under a recursion guard when active, or
remaining visible with `disbuf-pivot-inactive-key` and reporting the
rationale in the echo area when unexecutable.  `M-n` leaves the buffer
undisplayed (`fail`, when `allow-no-window` is non-nil), `M-b` bypasses
the pivot (nil choice), and `C-g` aborts without running later action
functions.

`disbuf-pivot-exclude-conditions` lists `buffer-match-p` conditions
(regexp, `derived-mode`, `major-mode`, `category`, `this-command`,
predicate, `not`/`and`/`or`); `disbuf-pivot-action-control-p` passes
the caller's ACTION as the third argument to `buffer-match-p` so
`category` conditions match, and a matching buffer is left to later
`display-buffer-alist` entries and later functions in Emacs's combined
function list.  Pressing an ineligible window label reports why in the
echo area and keeps the prompt open; a non-side window dedicated to the
buffer being displayed is displayable.  The action returns nil in
cannot-prompt contexts -- batch (`noninteractive`), an active
minibuffer, keyboard macro execution (`executing-kbd-macro`), timers,
process filters and sentinels, and recursive display (during an open
prompt, tab or frame creation, or consult tab reader preview) -- so
later functions in Emacs's combined function list run.

## Package prefix commands

`disbuf-pivot-prefix-mode` is a global minor mode that remaps the
built-in prefix commands to the package prefix commands.  While it is
enabled, the bindings of `same-window-prefix`, `other-window-prefix`,
`other-tab-prefix`, and `other-frame-prefix` run
`disbuf-pivot-same-window-prefix`,
`disbuf-pivot-other-window-prefix`,
`disbuf-pivot-other-tab-prefix`, and
`disbuf-pivot-other-frame-prefix`.  When the mode is disabled, the
built-in bindings return.  The mode changes key bindings; a built-in
command invoked by name or from a menu is unchanged.

The package provides four package prefix commands, each using a
dedicated one-shot `display-buffer-overriding-action` wrapper that owns
the single `window--display-buffer` call (preserving `C-u`,
`digit-argument`, and mouse sequences, disarming an already-armed
package prefix command before arming another, and remaining armed during
incidental displays from deeper minibuffers, timers, process filters and
sentinels, or recursive display).  Their dispatch prompt menu headers
show all five header info parts (showing the buffer in `Caller buffer:`,
summarizing the caller's ACTION in `Caller intent:`, and labeling
entries from another `display-buffer-alist` entry as
`"display-buffer-alist"`), keep `[M-c]` inactive, follow
`disbuf-pivot-action-select` after a dispatch prompt, and skip the
package's `display-buffer-alist` entry for that single `display-buffer`
call on `M-b`.  `disbuf-pivot-reuse` and `disbuf-pivot-same-window` do
not apply to package prefix commands.

- `disbuf-pivot-same-window-prefix` displays directly in the selected
  window when it is displayable (ignoring `disbuf-pivot-same-window`,
  including during `executing-kbd-macro` and `noninteractive`), and
  otherwise opens the dispatch prompt on top-level frames (`Default:
  (None)` and `Fact: selected window cannot display`).
- `disbuf-pivot-other-window-prefix` opens the dispatch prompt scoped
  strictly to the current window label scope (ignoring cross-frame
  `reusable-frames`), marking the selected window ineligible yet
  splittable, with the first eligible window displaying the buffer as
  the dispatch prompt default (or `Default: (None)`).
- `disbuf-pivot-other-tab-prefix` runs the tab prompt scoped strictly to
  the selected frame (ignoring `disbuf-pivot-tab-prompt-scope` and
  cross-frame `reusable-frames`, showing caller buffer info under
  `disbuf-pivot-tab-frame-buffer-info`), preselecting the first
  non-current `(reuse)` tab if any; choosing an existing tab opens the
  dispatch prompt inside it and choosing a new tab displays directly in
  its selected window (`type = 'tab'`).
- `disbuf-pivot-other-frame-prefix` runs the frame prompt over all live
  visible top-level frames (ignoring `frame-predicate`, showing caller
  buffer info under `disbuf-pivot-tab-frame-buffer-info`), showing frame
  candidate annotations and preselecting the first non-current `(reuse)`
  frame if any.  Choosing an existing frame runs its tab prompt when
  `tab-bar-mode` is active or it has more than one tab, then opens the
  dispatch prompt inside an existing tab (or displays directly with
  `type = 'tab'` for a new tab); choosing a new or empty name makes a
  new frame and displays directly in its selected window
  (`type = 'frame'`).

Top-level frames never redirect to another window.  When invoked from a
child frame, each package prefix command follows `frame-parent` up to
the top-level frame (`disbuf-pivot-same-window-prefix` uses that frame's
most recently used displayable window, or opens the dispatch prompt when
none is displayable; `disbuf-pivot-other-window-prefix` makes all
displayable windows on that frame eligible) and restores the original
child frame on `M-b`, `C-g`, or a cannot-prompt nil return.

## Reading a tab name

`disbuf-pivot-tab-bar-read-tab-name` reads a tab name from active tabs,
scope-relative `(closed)` tab history candidates, and tab candidate
annotations using the `"Select or create tab"` prompt string (with scope
suffixes outside the pivot, quoting a specific frame as
`(frame "NAME")`, and unaffected by
`disbuf-pivot-tab-frame-buffer-info`).  Outside the pivot,
`disbuf-pivot-tab-prompt-scope` defaults the tab prompt scope (`nil`
selected frame, `t` all existing top-level frames, `visible` visible
top-level frames, or `0` current terminal, excluding child frames and
minibuffer-only frames); at the pivot, the package uses the selected
frame (or the chosen frame in the frame prompt's tab step) and does not
read that option.  Preselection places the tab prompt default (or the
current tab outside the pivot) first in the candidate list and exposes
it on `M-n` while keeping `completing-read` `DEF` empty so empty input
returns `""` and makes an unnamed new tab.

Tab candidate annotations format five tab annotation columns: state
(`[N]` in `disbuf-pivot-tab-bar-index`, `(current)`, `(reuse)`, and
`(current, reuse)` in `disbuf-pivot-annotation`, `(closed)` in
`disbuf-pivot-tab-bar-closed`, and `(new)` in
`disbuf-pivot-tab-bar-new`), frame (`frame:NAME` in
`disbuf-pivot-tab-bar-frame`), window count
(`disbuf-pivot-tab-bar-window`), group (`disbuf-pivot-tab-bar-group`),
and buffer (`disbuf-pivot-tab-bar-buffer`).
`disbuf-pivot-tab-bar-show-extra-states` accepts `nil` (state only),
`t` (state, windows, group, and buffers), or a subset list of `(state
frame windows group buffers)`; the frame column appears automatically
whenever offered active tabs span multiple frames, and the buffer column
appears automatically on candidates on other frames.

`disbuf-pivot-tab-bar-read-function` can replace the plain tab reader.
The optional `disbuf-pivot-tab-bar-consult` library supplies the consult
tab reader with previews and the mode that installs it.  It previews
only active tabs on the selected frame; moving onto a candidate on
another frame, a `(closed)` tab history candidate, or a `(new)`
candidate restores the original tab without switching frames.  It
deletes child frames before saving the window configuration, because the
PGTK build of Emacs deadlocks when that configuration contains invisible
Corfu frames, and it preserves the minibuffer height while a preview
selects a tab.  The `emacs-utils` repository consumes
`disbuf-pivot-tab-bar-consult` and adds its tab-switch commands and
overrides.

## Requirements and installation

Emacs 31.1 is the required and tested version (`Package-Requires:
((emacs "31.1"))`).  `consult` is optional and needed only by the
consult tab reader.  `tab-bar-mode` is needed for tab targets.

Add the repository root to `load-path`, or install the package, then
require the libraries and enable the modes:

```elisp
(require 'disbuf-pivot)
(require 'disbuf-pivot-prefix)
(disbuf-pivot-action-mode +1)
(disbuf-pivot-prefix-mode +1)
```

The commands are `disbuf-pivot-same-window-prefix`,
`disbuf-pivot-other-window-prefix`,
`disbuf-pivot-other-tab-prefix`, and
`disbuf-pivot-other-frame-prefix`.  The optional consult tab reader is
a separate library:

```elisp
(require 'disbuf-pivot-tab-bar-consult)
(disbuf-pivot-tab-bar-consult-mode +1)
```

## The libraries

- `disbuf-pivot` holds the package's `display-buffer-alist` entry, its
  options, the tab prompt and frame prompt, and the mode.
- `disbuf-pivot-window-utility` holds the window predicates,
  cannot-prompt context checks, window label overlays, split functions,
  synchronous dispatch prompt menu, and post-command selection.
- `disbuf-pivot-prefix` holds the package prefix commands and
  `disbuf-pivot-prefix-mode`.
- `disbuf-pivot-tab-bar` holds the tab candidates, tab history, tab
  selection, and the plain tab reader.
- `disbuf-pivot-tab-bar-consult` holds the consult tab reader and
  `disbuf-pivot-tab-bar-consult-mode`.

`disbuf-pivot.el` is the package main file and carries the package
`Package-Requires`; `disbuf-pivot-tab-bar-consult.el` names `consult` in
its Commentary.  The source files use `dp-` as a shorthand for
`disbuf-pivot-`; the public symbols remain full.

## Scope

- The package displays a buffer the caller supplies; it does not make a
  buffer and does not manage pop-up windows.
- For pop-up windows, pair the package with a package such as
  `column-popup` or `popper`.  Enable `disbuf-pivot` first and that
  package second, so its `display-buffer-alist` entry comes before the
  `disbuf-pivot` entry.  That package handles its pop-up buffers;
  `disbuf-pivot` handles the other buffers.
- It installs one `display-buffer-alist` entry; a caller's
  `display-buffer-overriding-action` is consulted before it.  A caller
  that needs its own action should name a place or set
  `display-buffer-overriding-action`.
- The frame prompt offers visible top-level frames only.  A repeated
  frame name is disambiguated; a new name makes a new frame with that
  name; an empty name makes a new frame.
- Package prefix commands operate on the selected top-level frame (or
  follow `frame-parent` up to the top-level frame when invoked from a
  child frame).  A caller's `display-buffer-overriding-action` that is
  not one of these commands is not changed.
- The tests cover the package's `display-buffer-alist` entry, the
  package prefix commands, the tab prompt, the frame prompt, the plain
  tab reader, and unit checks for `disbuf-pivot-tab-bar-consult` (via
  `make check-consult`).  Live interactive consult tab reader preview
  has no full preview test.

## Development

`make check` byte-compiles the package and runs the Buttercup tests
under `test/`.  `make check-consult` byte-compiles, checks docstrings
with `checkdoc`, and runs the `disbuf-pivot-tab-bar-consult` Buttercup
tests (`make test-consult`).  `make checkdoc` reports docstring
findings.  The developer, git, and changelog guide is in
`CONTRIBUTING.md`; coding agents start at `AGENTS.md`.  The term and
documentation conventions, design rules, and Emacs action matrix are
under `docs/`.

## Naming and license

The package and repository are `disbuf-pivot`; `disbuf` is the short
form of `display-buffer` and is not an Emacs term.  The name uses
*pivot* as defined above.  GPL-3.0-or-later; see `LICENSE`.
