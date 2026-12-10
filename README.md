# disbuf-pivot

**Explicit window, tab, and frame placement for Emacs
`display-buffer`.**

`display-buffer` picks a window from the combined function list without
asking the user.  A dedicated window, side window, or child frame can
send the display to an unintended window or frame; a buffer visible in
another tab or frame can be reused without prompting; and a repeated tab
or frame name can be ambiguous.  `disbuf-pivot` replaces that implicit
pick with an explicit one.  The *pivot* is the point at which the
package either respects the effective intent or replaces that intent
with the user's explicit choice.

## UI at a glance

```text
+-------------------------------------+-------------------------------------+
| [1] main.el                         | [2] *grep*                          |
+-------------------------------------+-------------------------------------+
| [3] *compilation*                                                         |
+===========================================================================+
| Caller buffer: "*grep*" [grep-mode]                                       |
| Caller intent: direction right, preserve size                             |
| Default [SPC]: [M-c] Use caller intent (direction right)                  |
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
`disbuf-pivot-inactive-key-overlay` on the window and
`disbuf-pivot-inactive-key` in the dispatch prompt menu.  Pressing it
reports why in the echo area and keeps the dispatch prompt open.  See
`docs/DESIGN_RULESET.md` for the full
[decision pipeline](docs/DESIGN_RULESET.md#3-decision-pipeline-and-effective-intent),
[dispatch prompt layout](docs/DESIGN_RULESET.md#5-dispatch-prompt-ui-and-interaction),
and
[tab prompt and frame prompt layouts](docs/DESIGN_RULESET.md#6-tab-prompt-and-frame-prompt).

## Features

- **Single `display-buffer-alist` entry**: `disbuf-pivot-action-mode`
  classifies effective intent across all 19 Emacs 31.1 action functions,
  respecting fixed places, leaving excluded buffers unmatched, and
  returning `nil` in cannot-prompt contexts.
- **Synchronous dispatch prompt**: draws window labels alongside a
  responsive, scrollable dispatch prompt menu (falling back to the echo
  area), explicit split actions, and per-call window-setting toggles.
- **Conditional reuse and same-window options**: `disbuf-pivot-reuse`
  and `disbuf-pivot-same-window` accept `auto`, `ask`,
  `(auto . CONDITIONS)`, or `(ask . CONDITIONS)` with `buffer-match-p`
  conditions (including `category`).
- **Package prefix commands**: `disbuf-pivot-prefix-mode` remaps Emacs's
  four built-in prefix commands via a keymap without advising
  `display-buffer`.
- **Annotated tab prompt and frame prompt**: select an existing target
  or make a new one, with `(closed)` tab history candidates and optional
  tab previews on the selected frame via `disbuf-pivot-tab-bar-consult`.
- **Zero external runtime dependencies**: requires only Emacs 31.1, with
  its own window label overlays and split functions (`consult` is
  optional).

## Installation and setup

### Requirements

- **Emacs 31.1** (`Package-Requires: ((emacs "31.1"))`).
- **`tab-bar-mode`** (built in) for tab targets.
- **`consult`** (optional), required only by
  `disbuf-pivot-tab-bar-consult` for the consult tab reader.

### Install with `package-vc-install` or `use-package`

With `package-vc-install` (Emacs 31.1):

```elisp
(package-vc-install "https://github.com/IceAsteroid/disbuf-pivot")
```

Then enable `disbuf-pivot-action-mode` and `disbuf-pivot-prefix-mode` in
your init file (both are autoloaded).  When `consult` or `buttercup` is
absent, `package-vc-install` logs non-fatal byte-compilation errors for
`disbuf-pivot-tab-bar-consult.el` and `test/` while compiling and
installing the other four `.el` files cleanly.

With `use-package` (Emacs 31.1):

```elisp
(use-package disbuf-pivot
  :vc (:url "https://github.com/IceAsteroid/disbuf-pivot"
       :rev :newest)
  :config
  (disbuf-pivot-action-mode +1)
  (require 'disbuf-pivot-prefix)
  (disbuf-pivot-prefix-mode +1))
```

### Install from a local checkout (`load-path`)

```elisp
(add-to-list 'load-path "/path/to/disbuf-pivot")
(require 'disbuf-pivot)
(require 'disbuf-pivot-prefix)
(disbuf-pivot-action-mode +1)
(disbuf-pivot-prefix-mode +1)
```

### Optional consult tab reader

For tab previews on the selected frame, install `consult` separately,
then load `disbuf-pivot-tab-bar-consult` and enable
`disbuf-pivot-tab-bar-consult-mode`:

```elisp
(require 'disbuf-pivot-tab-bar-consult)
(disbuf-pivot-tab-bar-consult-mode +1)
```

## How it works and UI

`disbuf-pivot-action-mode` prepends one `display-buffer-alist` entry;
`display-buffer-overriding-action` and earlier `display-buffer-alist`
entries take precedence.  Excluded buffers do not match that entry, so
later `display-buffer-alist` entries still apply.  For other buffers,
that entry resolves effective intent below; returning `nil` lets later
functions in the combined function list run, not later
`display-buffer-alist` entries.

| Effective intent or condition | Result |
|---|---|
| Fixed places (side window, atomic window, child frame) or uncovered action functions | Return `nil` (no prompt) |
| No display (`display-buffer-no-window`, when allowed) | Leave undisplayed: return `fail` (no prompt) |
| Excluded buffers (`disbuf-pivot-exclude-conditions`) | The package's `display-buffer-alist` entry does not match; later ones still apply (no prompt) |
| Cannot-prompt contexts | Return `nil`; later functions in the combined function list run (no prompt) |
| Reuse | On match, reuse (no prompt) or open dispatch prompt per `disbuf-pivot-reuse`; on miss, re-classify by caller's fallback chain or open dispatch prompt |
| Same-window (`display-buffer-same-window`) | Uninhibited: follow `disbuf-pivot-same-window` if displayable, return `nil` (no prompt) on live non-dedicated side window, else dispatch prompt; inhibited: same-window conflict |
| Tab or frame | Run tab prompt or frame prompt; existing frame runs tab prompt when applicable; new tab (even in an existing frame) or new frame displays directly; else open dispatch prompt |
| No preference | Run `disbuf-pivot-action-functions` in order (default: regulated reuse, regulated same-window, then dispatch prompt) |
| Relative placement and remaining strategies | Open dispatch prompt with every displayable window eligible; `display-buffer-in-previous-window` consults `disbuf-pivot-reuse` when no previous window is usable |

Cannot-prompt contexts are batch (`noninteractive`), an active
minibuffer, keyboard macro execution, timers, process filters and
sentinels, in-flight tab or frame transitions (while Emacs is making,
selecting, closing, or reopening a tab or frame), and recursive display.
See [`docs/DESIGN_RULESET.md`](docs/DESIGN_RULESET.md#4-intent-rules)
for all 19 Emacs 31.1 action functions, action alist entries, and edge
cases (such as `allow-no-window` and same-window conflicts).

### Dispatch prompt

The dispatch prompt draws window labels on every window in the window
label scope (the selected tab when `tab-bar-mode` is active, else the
selected frame; never the dispatch prompt menu window).  The dispatch
prompt menu header holds optional header info and always shows
`Default [SPC]:` (`Default [SPC]: (None)` when no dispatch prompt
default applies).  `SPC` is the fixed default key (reserved alongside
`C-g`, `C-M-g`, `DEL`, and `ESC`, and not bound during multi-key input
or split-target selection): pressing it executes the window label,
dispatch action, or `disbuf-pivot-window-utility-split-fair` split
action shown as the dispatch prompt default (honoring window-setting
toggles), or, when no dispatch prompt default applies, reports why `SPC`
is inactive while keeping the dispatch prompt open.  The Windows group
appends informational window label annotations (`(current)`, `(reuse)`,
`(current, reuse)`), keeping each window's overlay clean.

Window labels switch to uniform multi-key strings when windows outnumber
usable keys (`DEL` cancels a partial prefix); a tall dispatch prompt
menu scrolls with `scroll-other-window` and `scroll-other-window-down`
(`C-M-v`, `C-M-S-v`, `M-<next>`, `M-<prior>`) without changing the
selected window; and when available frame space is too small (or the
side window cannot be made), an echo-area prompt runs with the same
`Default [SPC]:` format while window labels remain drawn.  See
[`docs/DESIGN_RULESET.md`](docs/DESIGN_RULESET.md#5-dispatch-prompt-ui-and-interaction)
for the dispatch prompt default priority rules, key precedence, and
Meta-key collision rules.

| Key | Kind | Behavior |
|---|---|---|
| `SPC` | Default key | Execute the dispatch prompt default (honoring window-setting toggles); when none applies, report why and keep the dispatch prompt open |
| `1`–`9` | Window label | Display in an eligible window (`disbuf-pivot-window-keys`); ineligible window labels report why and keep the dispatch prompt open |
| `b`, `r`, `f` | Split action | Split below, right, or fair (`disbuf-pivot-split-actions`); split immediately if one splittable window exists, run split-target selection if more, else report why |
| `M-c` | Dispatch action | Run `"Use caller intent"` (or `"Display full frame"`, `"Reuse in frame \"NAME\""`, `"Reuse window \"<buf>\""`); when inactive, report why and keep the dispatch prompt open |
| `M-n` | Dispatch action | `"Leave undisplayed"` (returns `fail`); shown only when `allow-no-window` is non-nil |
| `M-b` | Bypass key | `"Bypass pivot"` (nil choice): return `nil` so later functions in the combined function list run |
| `M-0` | Window-settings group toggle | Toggle all present window-setting entries off (if any is on) or on (`on`, `off`, or `mixed`; shown when at least one is present) |
| `M-1` | Window-setting toggle | Toggle `dedicated` (new windows only) |
| `M-2` | Window-setting toggle | Toggle `window-parameters` (any chosen window) |
| `M-3` | Window-setting toggle | Toggle `preserve-size` (new windows only) |
| `M-4` | Window-setting toggle | Toggle `window-height` (new windows only) |
| `M-5` | Window-setting toggle | Toggle `window-width` (new windows only) |
| `M-6` | Window-setting toggle | Toggle `window-size` (new frame) |
| `C-g` | Abort | Abort display without running later functions in the combined function list |

Window-setting toggles keep the dispatch prompt open and apply only to
the package's display call or `"Use caller intent"` run (not after
`M-b`, and without altering the caller's ACTION); absent window-setting
entries are omitted without reusing their digits.  A non-side window
dedicated to *another* buffer is undisplayable yet still splittable,
while a non-side window dedicated to the buffer being displayed is
displayable.

### Package prefix commands

`disbuf-pivot-prefix-mode` remaps Emacs's four built-in prefix commands
via its keymap; invoking a built-in command by name or from a menu is
unchanged.

| Built-in prefix command | Default binding | Package prefix command | Behavior |
|---|---|---|---|
| `same-window-prefix` | `C-x 4 1` | `disbuf-pivot-same-window-prefix` | Display in selected window when displayable (no prompt); otherwise open dispatch prompt |
| `other-window-prefix` | `C-x 4 4` | `disbuf-pivot-other-window-prefix` | Open dispatch prompt in the window label scope with selected window ineligible yet splittable |
| `other-tab-prefix` | `C-x t t` | `disbuf-pivot-other-tab-prefix` | Run tab prompt on selected frame; existing tab opens dispatch prompt, new tab displays directly |
| `other-frame-prefix` | `C-x 5 5` | `disbuf-pivot-other-frame-prefix` | Run frame prompt; existing frame runs tab prompt when applicable; new frame or new tab displays directly, else open dispatch prompt |

Because package prefix commands express explicit user intent,
`disbuf-pivot-reuse` and `disbuf-pivot-same-window` do not apply, `M-c`
remains inactive, `disbuf-pivot-action-select` controls window selection
after a dispatch prompt, and `M-b` skips the package's
`display-buffer-alist` entry for that single call.  When invoked from a
child frame, each command operates on that frame's top-level frame and
restores the child frame on `M-b`, `C-g`, or a cannot-prompt nil return.

### Tab prompt and frame prompt

- **Tab prompt (`disbuf-pivot-tab-bar-read-tab-name`)**: lists active
  tabs and scope-relative `(closed)` tab history candidates with tab
  candidate annotations (up to five tab annotation columns: state,
  frame, window count, group, and buffer; see
  `disbuf-pivot-tab-bar-show-extra-states`).  At the pivot, an existing
  tab opens the dispatch prompt; a new name, empty input, or a
  `(closed)` or `(new)` candidate makes a new tab and displays directly.
  Any tab prompt default is placed first and available on `M-n`.  Manage
  tab history with `disbuf-pivot-tab-bar-remove-history-item` and
  `disbuf-pivot-tab-bar-clear-history`.
- **Frame prompt**: lists live visible top-level frames (`NAME<2>` for
  repeated frame names) with frame candidate annotations (`(current)`,
  `(reuse)`, `(current, reuse)`), placing any frame prompt default first
  and on `M-n`.  An existing frame runs the tab prompt when
  `tab-bar-mode` is active or it has more than one tab: a new tab
  displays directly, while an existing tab (or skipping the tab prompt)
  opens the dispatch prompt.  A new name or empty input makes a new
  frame and displays directly.
- **Optional `consult` previews**: `disbuf-pivot-tab-bar-consult-mode`
  replaces the plain tab reader with the consult tab reader, previewing
  active tabs on the selected frame only (candidates on another frame,
  `(closed)` tab history candidates, and `(new)` candidates are not
  previewed and restore the original tab without switching frames).
  Frame prompts do not preview frames.

Aborting (`C-g`) after choosing an existing tab or frame, or pressing
`M-b` in its dispatch prompt, restores the original frame, tab, and
window.  See
[`docs/DESIGN_RULESET.md`](docs/DESIGN_RULESET.md#6-tab-prompt-and-frame-prompt)
for prompt strings, column visibility, `tab-bar-mode`, and preselection.

### Pairing with pop-up window managers

`disbuf-pivot` displays the buffer a caller supplies and does not manage
pop-up windows.  To pair it with a pop-up window manager such as
`popper` or `column-popup`, enable `disbuf-pivot-action-mode` first and
that package second.  Both prepend to `display-buffer-alist`, so that
package handles its pop-up windows while `disbuf-pivot` handles the
remaining buffers.  `switch-to-buffer` obeys display rules only when
`switch-to-buffer-obey-display-actions` is non-nil.

## Customization

All options and faces are available via
`M-x customize-group RET disbuf-pivot RET` (with subgroups
`disbuf-pivot-action`, `disbuf-pivot-prefix`, and
`disbuf-pivot-tab-bar`).

### Core and dispatch prompt options

| Option | Default | Description |
|---|---|---|
| `disbuf-pivot-reuse` | `auto` | Handle matching reusable windows: `auto`, `ask`, `(auto . CONDITIONS)`, or `(ask . CONDITIONS)` |
| `disbuf-pivot-same-window` | `auto` | Handle display in a displayable selected window when `inhibit-same-window` is nil (same four values) |
| `disbuf-pivot-same-window-conflict` | `ask` | Resolve a same-window conflict (`ask`, or `same-window` when selected window is displayable) |
| `disbuf-pivot-action-functions` | `(display-buffer-reuse-window display-buffer-same-window disbuf-pivot-action-choose-window)` | Action function or list tried for no-preference calls |
| `disbuf-pivot-action-select` | `auto` | Select chosen window after a dispatch prompt (`auto` honors caller, `t` selects, `nil` restores previous) |
| `disbuf-pivot-exclude-conditions` | `nil` | `buffer-match-p` conditions for excluded buffers (`category`, `this-command` supported) |
| `disbuf-pivot-header-info` | `t` | Header info parts (`t`, `nil`, or subset of `caller-buffer`, `caller-intent`, `source-entries`, `placement-path`, `window-facts`) |
| `disbuf-pivot-tab-frame-buffer-info` | `t` | Caller buffer info in tab prompts and frame prompts at the pivot (`t`, `nil`, or subset of `name`, `mode`) |
| `disbuf-pivot-window-keys` | `(?1 ?2 ?3 ?4 ?5 ?6 ?7 ?8 ?9)` | Key characters for window labels (Customize presets: `1`–`9` or QWERTY home row) |
| `disbuf-pivot-split-actions` | `((?b split-window-below "Split below") (?r split-window-right "Split right") (?f disbuf-pivot-window-utility-split-fair "Split fair"))` | Alist of `(KEY FUNCTION DESCRIPTION)` split actions |
| `disbuf-pivot-menu-min-column-width` | `20` | Minimum width in columns for dispatch prompt menu groups (stacks or falls back to echo area) |
| `disbuf-pivot-menu-min-height` | `5` | Minimum height in lines for the dispatch prompt menu window (falls back to echo area below) |

For `disbuf-pivot-reuse` and `disbuf-pivot-same-window`,
`(auto . CONDITIONS)` displays without prompting on any `buffer-match-p`
match (prompting otherwise), and `(ask . CONDITIONS)` does the reverse.
Both pass the caller's ACTION so `(category . SYMBOL)` matches.

### Tab prompt options

| Option | Default | Description |
|---|---|---|
| `disbuf-pivot-tab-prompt-scope` | `nil` | Default tab prompt scope outside the pivot (`nil`, `t`, `visible`, or `0`) |
| `disbuf-pivot-tab-bar-show-extra-states` | `nil` | Tab annotation columns: `nil` (`state`), `t` (`state`, `windows`, `group`, `buffers`), or subset of those plus `frame` |
| `disbuf-pivot-tab-bar-enable-history` | `t` | Track tab history and offer `(closed)` tab history candidates |
| `disbuf-pivot-tab-bar-history-limit` | `20` | Maximum tab history items kept (sets `disbuf-pivot-tab-bar--history`'s `history-length` via Customize/`setopt`) |
| `disbuf-pivot-tab-bar-disable-marginalia` | `t` | Suppress Marginalia and enable tab candidate annotations in tab prompts; suppress Marginalia in frame prompts |
| `disbuf-pivot-tab-bar-sort-function` | `disbuf-pivot-tab-bar-sort-active-first` | Sort function for tab prompt candidates (`nil` skips extra sorting and keeps gathered order, with any tab prompt default first) |
| `disbuf-pivot-tab-bar-read-function` | `nil` | Function reading a tab name (`nil` uses the plain tab reader; set by `disbuf-pivot-tab-bar-consult-mode`) |
| `disbuf-pivot-tab-bar-sanitize-new-tab` | `nil` | Clear previous and next buffers on a newly made tab's window |
| `disbuf-pivot-tab-bar-rename-include-active` | `t` | Include active tab names when renaming a tab |
| `disbuf-pivot-tab-bar-rename-enable-history` | `t` | Include tab history candidates when renaming a tab |

`disbuf-pivot` itself ships no tab-rename command; the two
`disbuf-pivot-tab-bar-rename-*` options are preserved for external
libraries.

### Faces

| Face | Default inheritance | Role |
|---|---|---|
| `disbuf-pivot-active-key` | `bold`, `font-lock-keyword-face` | Active dispatch prompt keys in the dispatch prompt menu and echo-area prompt |
| `disbuf-pivot-inactive-key` | `shadow` | Inactive dispatch prompt keys in the dispatch prompt menu and echo-area prompt (ineligible, unsplittable, or unexecutable) |
| `disbuf-pivot-active-key-overlay` | `disbuf-pivot-active-key` | Active window label overlays drawn on windows |
| `disbuf-pivot-inactive-key-overlay` | `disbuf-pivot-inactive-key` | Inactive window label overlays drawn on windows |
| `disbuf-pivot-annotation` | `font-lock-type-face` | `(current)`, `(reuse)`, and `(current, reuse)` in window label annotations, frame candidate annotations, and the state column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-index` | `font-lock-type-face` | `[N]` tab index in the state column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-closed` | `shadow` | `(closed)` in the state column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-frame` | `font-lock-builtin-face` | Frame column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-new` | `font-lock-keyword-face` | `(new)` in the state column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-buffer` | `font-lock-doc-face` | Buffer column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-window` | `font-lock-constant-face` | Window count column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-group` | `font-lock-comment-face` | Group column of a tab candidate annotation |

Customize `disbuf-pivot-active-key-overlay` and
`disbuf-pivot-inactive-key-overlay` (for example `:height`) to style or
resize window label overlays independently of the dispatch prompt menu.

### Configuration examples

Conditional reuse and same-window rules:

```elisp
;; Reuse automatically except for Help and Grep buffers.
(setq disbuf-pivot-reuse
      '(ask (derived-mode . help-mode)
            (derived-mode . grep-mode)))

;; Prompt on same-window display except for Dired buffers.
(setq disbuf-pivot-same-window
      '(auto (derived-mode . dired-mode)))
```

Excluding buffers from `disbuf-pivot-action-mode`:

```elisp
;; Leave matching buffers to later `display-buffer-alist' entries
;; and Emacs's combined function list.
(setq disbuf-pivot-exclude-conditions
      '("\\`\\*Warnings\\*\\'"
        (derived-mode . calendar-mode)
        (category . comint)))
```

Using QWERTY home-row letters for window labels:

```elisp
;; `?f' is skipped while assigned to Split fair in
;; `disbuf-pivot-split-actions'.
(setq disbuf-pivot-window-keys
      '(?a ?s ?d ?f ?g ?h ?j ?k ?l))
```

## Further documentation, contributing, and license

- [`docs/DESIGN_RULESET.md`](docs/DESIGN_RULESET.md) — intended
  behavior, decision pipeline, intent rules, and visual diagrams.
- [`docs/DOCUMENTATION_CONVENTION.md`](docs/DOCUMENTATION_CONVENTION.md)
  — terms, prose, and documentation conventions.
- [`docs/DISPLAY_BUFFER_MATRIX.md`](docs/DISPLAY_BUFFER_MATRIX.md) —
  Emacs 31.1 action matrix (reference, not normative).
- [`CONTRIBUTING.md`](CONTRIBUTING.md) — repository layout, commands,
  verification, dependency boundaries, commits, and changelog format.
- [`AGENTS.md`](AGENTS.md) — coding-agent index.
- [`CHANGELOG.md`](CHANGELOG.md) — user-visible and internal changes.

### Running checks

Requires `eldev` on `PATH`; `make check-consult` looks for `consult`
under `ELPA`:

```sh
make check           # byte-compile core files and run Buttercup tests
make check-consult   # compile, checkdoc, and test disbuf-pivot-tab-bar-consult
```

Run `make checkdoc` to check core docstrings.  Live interactive consult
tab reader preview has no full preview test.

### Naming and license

The package and repository are `disbuf-pivot`; `disbuf` is the short
form of `display-buffer` and is not an Emacs term.  The name uses
*pivot* as described above.  GPL-3.0-or-later; see [`LICENSE`](LICENSE).
