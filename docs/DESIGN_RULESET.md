# DESIGN_RULESET

This file is the design authority for `disbuf-pivot`.  It describes the
intended behavior.  `docs/DOCUMENTATION_CONVENTION.md` is the authority
for terms and prose; `CONTRIBUTING.md` for commands, verification,
commits, and changelog entries; `docs/DISPLAY_BUFFER_MATRIX.md` is the
non-normative Emacs 31.1 reference matrix verified against
`window.el.gz` and `tab-bar.el.gz`.

## 1. Goal, scope, and non-goals

`disbuf-pivot` replaces an implicit `display-buffer` choice with an
explicit one.  It aims for predictable display management, zero
surprises, and explicit user control at the pivot.

The package is a policy layer: it calls Emacs action functions or
`window--display-buffer` as display primitives, while target selection
and prompting remain the package's.

**In scope:**

- Every `display-buffer` call that reaches the package's
  `display-buffer-alist` entry.
- The four package prefix commands (`disbuf-pivot-prefix-mode`).
- The tab prompt and frame prompt used at and outside the pivot.

**Out of scope / non-goals:**

- `switch-to-buffer` remains default and obeys display rules only when
  `switch-to-buffer-obey-display-actions` is non-nil.
- Calls already handled by `display-buffer-overriding-action` or an
  earlier `display-buffer-alist` entry.  For pop-up windows, pair
  `disbuf-pivot` with a manager such as `column-popup` or `popper`:
  both cons at the front of `display-buffer-alist` when enabled, so
  enable `disbuf-pivot-action-mode` first and the pop-up manager second.
  `disbuf-pivot` does not force an order.
- Noninteractive and cannot-prompt contexts (section 10), including
  completion previews, timers, process filters, and keyboard macros.
- Automatic splitting: splitting is an explicit user dispatch action.
- Frame preview (not part of this design; tab preview with `consult`
  remains optional).

**Legacy and global Emacs display variables:**

- `display-buffer-mark-dedicated`: honored naturally through
  `window--display-buffer` for new windows unless a `dedicated` entry
  (or a window-setting toggle shadowing it with `nil`) overrides it.
- `pop-up-frames` (including `'graphic-only`) and
  `display-buffer-reuse-frames`: honored when `reusable-frames` or
  frame intent is resolved (section 3).
- `same-window-buffer-names`, `same-window-regexps`,
  `special-display-buffer-names`, `special-display-regexps`,
  `pop-up-windows`, and functions in `display-buffer-base-action`:
  preempted while `disbuf-pivot-action-mode` regulates the buffer
  (because the package's `display-buffer-alist` entry runs before the
  special action, `display-buffer-base-action`, and
  `display-buffer-fallback-action`).  Use
  `disbuf-pivot-exclude-conditions`, an earlier `display-buffer-alist`
  entry, or the bypass key (nil choice) when those rules should govern
  a buffer.  Action alist entries in `display-buffer-base-action` are
  still read through the combined action alist.

**Predictability and zero surprises:** the same effective intent, window
layout, and options always produce the same target or the same dispatch
prompt; there is no hidden cache across multiple `display-buffer` calls
in one command.

## 2. Window predicates: displayable, eligible, and splittable

Emacs window operations distinguish three independent properties that
must not be conflated:

1. **Displayable for `buffer`**: live, not a minibuffer window, not a
   side window (`(window-parameter win 'window-side)` is nil), and not
   dedicated to *another* buffer (`(or (not (window-dedicated-p win))
   (eq buffer (window-buffer win)))`).
2. **Eligible for direct display** in the current dispatch prompt: a
   displayable window not excluded by explicit *user* prefix intent
   (`disbuf-pivot-other-window-prefix` marks the selected window
   ineligible).  **Effective intent never makes a displayable window
   ineligible**: neither caller intent nor combined action alist
   entries (`inhibit-same-window`, `display-buffer-pop-up-window`,
   `display-buffer-use-least-recent-window`,
   `display-buffer-full-frame`, etc.) block the user from choosing any
   displayable window; they affect only header info and the dispatch
   prompt default.
3. **Splittable window** for a split action: live, not a minibuffer
   window, not a side window, and its frame does not have a non-nil
   `unsplittable` parameter.  **A dedicated normal window is
   undisplayable yet splittable.**

| Window kind | Displayable for `buffer`? | Eligible (direct display)? | Splittable window? |
|---|---|---|---|
| Normal window (non-selected) | Yes | Yes | Yes |
| Normal window (selected) | Yes | Yes (`No` for `disbuf-pivot-other-window-prefix`) | Yes (including `disbuf-pivot-other-window-prefix`) |
| Dedicated to *this* `buffer` (non-side) | Yes | Yes | Yes |
| Dedicated to *another* buffer (non-side) | No | No | **Yes** (new split is non-dedicated) |
| Side window | No | No | No (`split-window` signals error) |
| Minibuffer / dead window | No | No | No |

### Ineligibility and unsplittable reason reference

When the user presses an ineligible window label in the dispatch prompt,
`disbuf-pivot-window-utility-ineligible-reason` evaluates conditions in
priority order and returns the first matching reason string (or nil when
eligible).  When a split action rejects a window during split-target
selection, `disbuf-pivot-window-utility-unsplittable-reason` evaluates
conditions in priority order and returns the first matching reason
string (or nil when splittable); pressing a split action's key when zero
splittable windows exist in the window label scope reports the scope
reason below.

**Ineligibility reasons (`disbuf-pivot-window-utility-ineligible-reason`):**

| Priority | Condition | Exact reason string | Echo-area message |
|---|---|---|---|
| 1 | `(not (window-live-p win))` | `"window is no longer live"` | `disbuf-pivot: window [LABEL] is ineligible (window is no longer live)` |
| 2 | `(window-minibuffer-p win)` | `"minibuffer window"` | `disbuf-pivot: window [LABEL] is ineligible (minibuffer window)` |
| 3 | `(window-parameter win 'window-side)` | `"side window"` | `disbuf-pivot: window [LABEL] is ineligible (side window)` |
| 4 | Dedicated to another buffer (or any dedicated window when `buffer` is nil) | `"dedicated to <buffer-name>"` | `disbuf-pivot: window [LABEL] is ineligible (dedicated to <buffer-name>)` |
| 5 | `(eq win excluded-window)` (`disbuf-pivot-other-window-prefix`) | `"excluded by other-window-prefix"` | `disbuf-pivot: window [LABEL] is ineligible (excluded by other-window-prefix)` |

**Unsplittable reasons (`disbuf-pivot-window-utility-unsplittable-reason` and split rejection):**

| Priority | Condition | Exact reason string | Echo-area message |
|---|---|---|---|
| 1 | `(not (window-live-p win))` | `"window is no longer live"` | `disbuf-pivot: cannot split <buffer-name> (window is no longer live)` |
| 2 | `(window-minibuffer-p win)` | `"minibuffer window"` | `disbuf-pivot: cannot split <buffer-name> (minibuffer window)` |
| 3 | `(window-parameter win 'window-side)` | `"side window"` | `disbuf-pivot: cannot split <buffer-name> (side window)` |
| 4 | `(frame-parameter (window-frame win) 'unsplittable)` | `"unsplittable frame"` | `disbuf-pivot: cannot split <buffer-name> (unsplittable frame)` |
| — | 0 splittable windows in scope (`unsplittable` frame) | `"unsplittable frame"` | `disbuf-pivot: no splittable window (unsplittable frame)` |
| — | 0 splittable windows in scope (only side windows) | `"only side windows"` | `disbuf-pivot: no splittable window (only side windows)` |
| — | 0 splittable windows in scope (no live windows) | `"no live windows"` | `disbuf-pivot: no splittable window (no live windows)` |

**Verified Emacs 31.1 quirks behind these predicates:**

- `split-window` on a hard-dedicated normal window (`set-window-dedicated-p`
  set to `t`) succeeds and makes a fresh **non-dedicated** window while
  leaving the original window dedicated.  Thus, even when every normal
  window on a frame is dedicated, a split action still produces a clean
  displayable window.
- `split-window` on a side window signals `"Cannot split side window or
  parent of side window"`; on a minibuffer it signals an error.
- `display-buffer-same-window` (`window.el.gz:8489`) rejects *any*
  dedicated window — even one dedicated to `buffer` itself — and does
  not check `window-side`.  For a displayable selected window (including
  one dedicated to `buffer`), `disbuf-pivot` calls
  `window--display-buffer` directly rather than delegating blindly to
  `display-buffer-same-window` (and marks `[M-c]` inactive when
  `disbuf-pivot-same-window` resolves to `ask` for
  `display-buffer-same-window` with no runnable function in the caller's
  fallback chain on a dedicated-to-self selected window); for explicit
  `display-buffer-same-window` when `inhibit-same-window` is nil and the
  selected window is a live non-dedicated side window, the package
  returns nil (Respect) so Emacs displays in that side window as
  requested (section 4).
- Splitting a constituent of an atomic window (`window-atom`) splits the
  atomic window's root, creating a sibling outside the atom.

## 3. Decision pipeline and effective intent

The condition of the package's `display-buffer-alist` entry receives
the caller's ACTION; its action function receives the combined action
alist.

```mermaid
flowchart TD
    A["display-buffer reaches package entry"] --> B{"Excluded buffer or\ncannot-prompt context?"}
    B -- "Yes" --> Z1["Return nil\n(Emacs runs later functions)"]
    B -- "No" --> C["Resolve effective intent\n(caller's ACTION + pop-up-frames +\ntab-name / tab-group + inhibit-same-window)"]
    C --> D{"Intent class"}
    D -- "Respect\n(side / atom / child-frame / unknown)" --> Z1
    D -- "No display\n(display-buffer-no-window +\nallow-no-window)" --> Z2["Return 'fail\n(leave undisplayed)"]
    D -- "Reuse-first caller\nfunction list" --> E{"Reusable window\nfound?"}
    E -- "Yes (disbuf-pivot-reuse -> auto)" --> Z3["Display in reused window\n(type 'reuse)"]
    E -- "Yes (disbuf-pivot-reuse -> ask)" --> P["Dispatch prompt"]
    E -- "No" --> F["Continue with next function in\ncaller's fallback chain (or no preference)"]
    F --> D
    D -- "Tab or Frame intent" --> TF["Tab prompt / Frame prompt\n(new target -> selected window, type 'tab/'frame;\nexisting target -> dispatch prompt)"]
    D -- "Same-window" --> G{"Selected window displayable,\nnon-dedicated side, or inhibited?"}
    G -- "Live non-dedicated side window,\nnot inhibited" --> Z1
    G -- "Displayable, not inhibited\n(disbuf-pivot-same-window -> auto)" --> Z4["Display in selected window\n(type 'reuse)"]
    G -- "Displayable, not inhibited\n(disbuf-pivot-same-window -> ask)" --> P
    G -- "Conflict + displayable\n(disbuf-pivot-same-window-conflict = same-window)" --> Z4
    G -- "Undisplayable or conflict\n(disbuf-pivot-same-window-conflict = ask)" --> P
    D -- "No preference" --> NP["Run disbuf-pivot-action-functions\n(regulated reuse / same-window /\ndisbuf-pivot-action-choose-window /\ncustom display primitives)"]
    NP -- "Unprompted display /\ncustom display primitive" --> Z6["Return non-nil result\n(window or 'fail)"]
    NP -- "Prompt" --> P
    NP -- "All return nil / empty list" --> Z1
    D -- "Strategy / Relative /\nFull-frame / Other-window" --> P
    P -- "Window label" --> W1["window--display-buffer\n(type 'reuse)"]
    P -- "Split action" --> W2["Pick splittable window (if >1) ->\nsplit -> window--display-buffer (type 'window)"]
    P -- "Use caller intent" --> W3["Run caller's function list\nunder recursion guard"]
    P -- "Bypass pivot" --> Z1
    P -- "C-g" --> Z5["Quit (abort, no fallbacks)"]
```

### Effective-intent resolution

1. **Exclusion & context gate**: if the buffer matches
   `disbuf-pivot-exclude-conditions`, or the call is in a cannot-prompt
   context (section 10), return nil.
2. **Reuse-first caller function lists**: many real Emacs callers
   combine a reuse function with a fallback placement, notably
   `display-buffer--other-frame-action` (`window.el.gz:8166`, used by
   `C-x 5 b` / `switch-to-buffer-other-frame` /
   `display-buffer-other-frame`), which is
   `((display-buffer-reuse-window display-buffer-pop-up-frame)
   (reusable-frames . 0) (inhibit-same-window . t))`, and third-party
   function lists such as `(display-buffer-reuse-window
   display-buffer-in-side-window)` or `(display-buffer-reuse-window
   display-buffer-pop-up-window)`.
   - When the current leading function is `display-buffer-reuse-window`
     or `display-buffer-reuse-mode-window`: first search for matching
     reusable windows (honoring `reusable-frames`, `(window--pop-up-frames
     alist)`, `display-buffer-reuse-frames`, `reuse-indirect`, `mode`,
     and `inhibit-same-window`).
   - If a reusable window exists, handle it under the Reuse rule
     (`disbuf-pivot-reuse`: `auto`, `ask`, `(auto . CONDITIONS)`, or
     `(ask . CONDITIONS)`; see section 8).
   - If no reusable window exists **and** the caller's function list
     has later functions, classify by the next function in the caller's
     function list (preserving the caller's function list in full for
     caller intent info and `"Use caller intent"`).  If no later
     function exists, show the dispatch prompt (Reuse, no window found).
3. **Intent classes** (on the effective caller's action function):
   - **Fixed place (`Respect`)**: `display-buffer-in-side-window`,
     `display-buffer-in-atom-window`, `display-buffer-in-child-frame`,
     or any action function not covered by section 9.  Return nil so
     Emacs runs the later functions in its combined function list.
   - **Tab or frame (`Regulate`)**: `display-buffer-in-tab`,
     `display-buffer-in-new-tab`, `display-buffer-pop-up-frame`,
     `display-buffer-use-some-frame`.  Run the tab prompt or frame
     prompt (section 6).
   - **Relative placement (`Regulate`)**:
     `display-buffer-in-direction`, `display-buffer-below-selected`,
     `display-buffer-at-bottom`.  Show the dispatch prompt with
     `"Use caller intent"` as default.
   - **Strategy (`Regulate`)**: `display-buffer-same-window` (Respect
     when `inhibit-same-window` is nil and the selected window is a live
     non-dedicated side window; section 4),
     `display-buffer-reuse-window`, `display-buffer-reuse-mode-window`,
     `display-buffer-pop-up-window`, `display-buffer-in-previous-window`,
     `display-buffer-use-some-window`,
     `display-buffer-use-least-recent-window`,
     `display-buffer-full-frame`, and other-window (an empty caller's
     function list with non-nil `inhibit-same-window`).
   - **No display (`Regulate`)**: `display-buffer-no-window` with
     non-nil `allow-no-window` returns `fail`.  (Without
     `allow-no-window`, `display-buffer-no-window` returns nil, so
     continue to any later function in the caller's function list or no
     preference.)
4. **Empty caller's function list**:
   - **Emacs 31.1 non-list `ACTION` quirk (`window.el.gz:8176`)**:
     `display-buffer` converts any non-nil, non-list `ACTION` — such as
     `t` (`C-x 4 b` / `switch-to-buffer-other-window`) or `'other-window`
     (`compile.el`) — into `action = nil` **before** calling
     `display-buffer-assq-regexp`, moving `(inhibit-same-window . t)`
     into `extra-action` (and any optional third argument `FRAME` into
     `(reusable-frames . FRAME)`).  Without advising `display-buffer`,
     a non-list `ACTION` is therefore indistinguishable from
     `(nil (inhibit-same-window . t))`.
   - For an empty caller's function list, resolve in order:
     1. Non-nil `(window--pop-up-frames alist)` (`window.el.gz:7425`,
        checking alist `pop-up-frames` first, then the dynamic variable
        `pop-up-frames`, honoring `'graphic-only` — covers callers like
        `xref`'s `(let ((pop-up-frames t)) (pop-to-buffer buf t))`):
        treat as new-frame intent (frame prompt).
     2. Non-nil `tab-name` or `tab-group` in `alist`: treat as tab
        intent (tab prompt).
     3. Non-nil `inhibit-same-window` in `alist`: treat as
        **other-window** (strategy: dispatch prompt; default is the
        preferred reusable window if visible — `[KEY] BUFFER (reuse)`
        when eligible in the window label scope, `"Reuse in frame
        \"NAME\""` on another frame, or `"Reuse window \"<buf>\""` when
        on the selected frame yet ineligible — else `[M-c] Use caller
        intent (other window)`; see section 5).
     4. Otherwise (**no preference**): run `disbuf-pivot-action-functions`
        in order (default: regulated `display-buffer-reuse-window`,
        regulated `display-buffer-same-window`, then
        `disbuf-pivot-action-choose-window`; see below).
5. **Running `"Use caller intent"`**: executes the caller's function
   list in full in order with the prompt's local combined action alist
   under a recursion guard that prevents the package's
   `display-buffer-alist` entry from running again.  Each function
   receives the same local alist; nil passes to the next, and an error
   propagates.  If every function in that run returns nil, show the
   dispatch prompt again or abort; do not return nil to Emacs's
   combined function list.

### Customizing `disbuf-pivot-action-functions`

For no-preference calls, `disbuf-pivot-action-functions` accepts one
action function or a list of action functions tried in order (default
`(display-buffer-reuse-window display-buffer-same-window
disbuf-pivot-action-choose-window)`).  The first function returning a
non-nil result decides the display.

- **Regulated handlers vs. direct `funcall`**: only
  `display-buffer-reuse-window` and `display-buffer-same-window` run
  through the package's regulated handlers regardless of list order:
  regulated `display-buffer-reuse-window` honors `disbuf-pivot-reuse`
  (when asking, the dispatch prompt default is the preferred reusable
  window `(reuse)`, `"Reuse in frame \"NAME\""` on another frame, or
  `"Reuse window \"<buf>\""` when on the selected frame yet ineligible)
  when a reusable window is found and returns `nil` otherwise, while
  regulated `display-buffer-same-window` honors
  `disbuf-pivot-same-window` (when asking, the dispatch prompt default
  is the selected window `(selected window)`) when the selected window
  is displayable and `inhibit-same-window` is nil, returning `nil`
  otherwise so the next function in the list runs.
  `disbuf-pivot-action-choose-window` opens the dispatch prompt with
  `[M-c]` inactive (its dispatch prompt default is the
  `disbuf-pivot-window-utility-split-fair` split action when zero
  eligible windows and at least one splittable window exist in the
  window label scope, or `(None)` otherwise; see section 5).  Any other
  added action function is called directly as a display primitive via
  `funcall` with `(buffer alist)`.
- **Bypass key (`M-b`, nil choice)**: pressing `M-b` inside a regulated
  handler (when `disbuf-pivot-reuse` or `disbuf-pivot-same-window` asks)
  or inside `disbuf-pivot-action-choose-window` exits the entire
  `disbuf-pivot-action-functions` list immediately and returns `nil` to
  `display-buffer`, so Emacs runs the later functions in its combined
  function list without calling remaining functions in
  `disbuf-pivot-action-functions`.
- **Exhausted or `nil` list**: dropping
  `disbuf-pivot-action-choose-window`, setting
  `disbuf-pivot-action-functions` to `nil`, or having every function in
  the list return `nil` returns `nil` to `display-buffer`, so Emacs runs
  the later functions in its combined function list.

### Required `window--display-buffer` `TYPE` propagation

`window--display-buffer` (`window.el.gz:7757`) and
`display-buffer-record-window` (`window.el.gz:6996`) behave differently
depending on `TYPE`: `quit-window` (`quit-restore`),
`set-window-prev-buffers`, `dedicated`, `window-height`, `window-width`,
`preserve-size`, and `window-size` all depend on it.  Every package
display path must pass the exact `TYPE` below:

| Display outcome | `TYPE` passed to `window--display-buffer` | Effect in Emacs 31.1 |
|---|---|---|
| Existing window chosen via window label or unprompted display | `'reuse` | Preserves previous buffers; `quit-window` restores old buffer; `window-parameters` applies; new-window size/dedication entries do not apply |
| New window made by a split action | `'window` | Clears `window-prev-buffers`; `quit-window` deletes the split; `dedicated`, `window-height`, `window-width`, `preserve-size`, and `window-parameters` apply |
| New tab made by tab prompt / `display-buffer-in-new-tab` | `'tab` | Clears `window-prev-buffers`; `quit-window` closes tab; `dedicated` and `window-parameters` apply (`preserve-size`/height/width do not) |
| New frame made by frame prompt / `display-buffer-pop-up-frame` | `'frame` | Clears `window-prev-buffers`; `quit-window` deletes frame; `dedicated`, `window-parameters`, and `window-size` apply |

## 4. Intent rules

Cross-cutting entries (section 9) apply in addition to the row below.
In every dispatch prompt, every displayable window in the window label
scope is eligible (section 2), split actions and the bypass key are
always available, caller buffer info (`Caller buffer: "<name>"
[<major-mode>]`) appears above `Caller intent:` when `caller-buffer` is
enabled in `disbuf-pivot-header-info`, and the dispatch prompt default
follows the consolidated priority rules in section 5.

| Effective intent | Behavior | Dispatch prompt default | Header info |
|---|---|---|---|
| Same-window, selected displayable, no `inhibit-same-window` | `disbuf-pivot-same-window`: displays in selected window (`'reuse`, no prompt) when resolving to `auto`; shows dispatch prompt when resolving to `ask` (when the selected window is dedicated to `buffer` and no runnable function follows in the caller's fallback chain — skipping inapplicable `display-buffer-no-window` — `[M-c]` uses `disbuf-pivot-inactive-key` with echo-area rationale `"selected window is dedicated"`, while `[KEY]`, `Default [SPC]:`, and runnable functions in the caller's fallback chain remain active) | Selected window `(same window)` (when asking), else — | Caller intent: `"same window"` (when asking), else None |
| Same-window, selected live non-dedicated side window, no `inhibit-same-window` | Respect: return nil without consulting `disbuf-pivot-same-window`; no prompt (e.g. `dirvish-side` inside `dirvish-save-dedication`) | — | None |
| Same-window, selected undisplayable (including dedicated side window), no `inhibit-same-window` | Dispatch prompt; skip inapplicable `display-buffer-no-window` (when `allow-no-window` is nil) to check the caller's fallback chain and mark `[M-c]` inactive if no runnable function remains | `[M-c] Use caller intent (<next runnable fallback effect>)` when a runnable function follows in the caller's fallback chain; else "Split fair" when zero eligible and at least one splittable window exist, else `(None)` (section 5) | Caller intent: `"same window"`; window fact: `"selected window cannot display"` |
| Same-window conflict (`display-buffer-same-window` + `inhibit-same-window`) | Report conflict; `disbuf-pivot-same-window-conflict` = `same-window` displays in the selected window when displayable (binding `inhibit-same-window` to nil, no prompt); otherwise (`ask`, or undisplayable selected window) shows dispatch prompt (choosing the selected window binds `inhibit-same-window` to nil; `[M-c]` is active only when a runnable function follows in the caller's fallback chain) | `(None)` across all prompting subcases (selected window displayable or undisplayable, with or without a caller's fallback chain; section 5) | Caller intent: `"same window"` + source-labeled entry `"<source>: inhibit same window"` (or Caller intent: `"same window, inhibit same window"` if self-contradictory); window fact: `"selected window cannot display"` when undisplayable |
| No preference (default `disbuf-pivot-action-functions`) | 1. Reuse if visible (`disbuf-pivot-reuse`: `auto` / `ask` / conditional); 2. Selected window if displayable (`disbuf-pivot-same-window`: `auto` / `ask` / conditional); 3. `disbuf-pivot-action-choose-window` dispatch prompt (see section 3 for custom `disbuf-pivot-action-functions`) | Preferred reusable window `(reuse)` (when asking on reuse; `"Reuse in frame \"NAME\""` on another frame, or `"Reuse window \"<buf>\""` when on the selected frame yet ineligible), selected window `(selected window)` (when asking on same-window), else "Split fair" when zero eligible and at least one splittable window exist, else `(None)` (section 5) | Caller intent: `"no preference"`; window fact: `"windows X display the buffer"` (when asking on reuse) or `"selected window cannot display"` (when selected window cannot display) |
| Other-window (empty caller's function list + `inhibit-same-window`, including `ACTION t` and `'other-window`) | Dispatch prompt (selected window remains eligible; choosing it binds `inhibit-same-window` to nil) | Preferred reusable window if visible (`(reuse)` if eligible in scope, `"Reuse in frame \"NAME\""` on another frame, or `"Reuse window \"<buf>\""` if on the selected frame yet ineligible), else `[M-c] Use caller intent (other window)` (section 5) | Caller intent: `"other window"`; window fact: reusable windows if any |
| Reuse (`display-buffer-reuse-window` / `display-buffer-reuse-mode-window`), match found | `disbuf-pivot-reuse`: reuses (`'reuse`, no prompt) when resolving to `auto`; marks matching windows and shows dispatch prompt when resolving to `ask` (`display-buffer-reuse-mode-window` matches Emacs 31.1's `(or (not (window-dedicated-p win)) (eq buffer (window-buffer win)))` rather than excluding `window-side`, so dedicated side windows showing another buffer remain protected while a same-buffer or non-dedicated side window is governed by `disbuf-pivot-reuse`) | Preferred reusable window `(reuse)` (`"Reuse in frame \"NAME\""` on another frame, or `"Reuse window \"<buf>\""` when on the selected frame yet ineligible) | Caller intent: `"reuse"`; window fact: `"windows X display the buffer"` |
| Reuse, no match, no fallback | Dispatch prompt | "Split fair" when zero eligible and at least one splittable window exist, else `(None)` (section 5) | Caller intent: `"reuse"`; window fact: `"no window displays the buffer"` |
| Reuse, no match, with fallback | Re-classify by the next function in the caller's function list (section 3) | Per effective fallback row (section 5) | Caller intent: full chain, e.g. `"reuse; else new frame"` |
| New-window (`display-buffer-pop-up-window`) | Dispatch prompt (all displayable windows remain eligible) | `[M-c] Use caller intent (new window)` | Caller intent: `"new window"` |
| Use some window (`display-buffer-use-some-window`) | Dispatch prompt | `[M-c] Use caller intent (some window)` | Caller intent: `"some window"` |
| Use least recent window (`display-buffer-use-least-recent-window`) | Dispatch prompt (all displayable windows remain eligible) | `[M-c] Use caller intent (a recently unused window)` | Caller intent: `"a recently unused window"` |
| Previous window (`display-buffer-in-previous-window`) | Dispatch prompt; highlight `previous-window` (dereferencing variable symbols) or previous-buffer windows; consult `disbuf-pivot-reuse` when none is usable; if neither matches, skip inapplicable `display-buffer-no-window` (when `allow-no-window` is nil) to check the caller's fallback chain and mark `[M-c]` inactive if no runnable function remains | Preferred previous window `(previous window)` if usable (`"Reuse in frame \"NAME\""` on another frame); else per Reuse match row when a reusable window exists; else `[M-c] Use caller intent (<next runnable fallback effect>)` when a runnable function follows in the caller's fallback chain; else "Split fair" when zero eligible and at least one splittable window exist, else `(None)` (section 5) | Caller intent: `"previous window X"` or `"a window that previously showed the buffer"` |
| Relative placement (`display-buffer-in-direction`, `display-buffer-below-selected`, `display-buffer-at-bottom`) | Dispatch prompt; leave side windows as-is | `[M-c] Use caller intent (<effect>)` | Caller intent: `"direction X"`, `"below the selected window"`, or `"at the bottom of the frame"` |
| Full frame (`display-buffer-full-frame`) | Dispatch prompt; window labels display normally without deleting other windows; `"Display full frame"` runs `display-buffer-full-frame` | `[M-c] Display full frame` | Caller intent: `"full frame, other windows will be deleted"` |
| Tab or frame action (or dynamic/alist `pop-up-frames` / `tab-name` / `tab-group`) | Tab prompt or frame prompt (section 6); existing target then runs dispatch prompt; new target displays in its selected window (`'tab`/`'frame`) | First displayable window displaying buffer in target `(reuse)`, else target's displayable selected window `(selected window)`, else "Split fair" when zero eligible and at least one splittable window exist, else `(None)` (section 5) | Caller intent: caller's ACTION (e.g. `"existing tab X"`, `"new tab"`, `"existing frame"`, `"new frame"`, or chain); Path: chosen frame/tab with quoted names |
| Fixed place (`display-buffer-in-side-window`, `display-buffer-in-atom-window`, `display-buffer-in-child-frame`) | Respect: return nil; no prompt | — | None |
| No display (`display-buffer-no-window` + `allow-no-window`) | Return `fail`; no prompt | — | None |
| Excluded buffer / cannot-prompt / uncovered function | Return nil; no prompt | — | None |

## 5. Dispatch prompt UI and interaction

### Visual layout

The dispatch prompt has two synchronous parts: **window labels** drawn
as overlays on every window in the window label scope, and the
**dispatch prompt menu** shown in a side window (itself outside the
window label scope and never labeled).

```text
+---------------------------------------+---------------------------------------+
| [1] main.el                           | [2] *grep*                            |
| (selected; active key face)           | (active key face)                     |
|                                       |                                       |
+---------------------------------------+---------------------------------------+
| [3] *compilation*                                                             |  <- side window, inactive key face
+===============================================================================+
| Caller buffer: "*grep*" [grep-mode]                                           |  <- caller buffer info
| Caller intent: direction right, preserve size, a 20-line window               |  <- caller intent info
| base action: dedicated                                                        |  <- source-labeled entries (when present)
| Default [SPC]: [M-c] Use caller intent (direction right)                      |  <- dispatch prompt default (always shown)
|-------------------------------------------------------------------------------|
| Windows               | Dispatch actions          | Window settings           |
| [1] main.el (current) | Split                     | [M-0] All (on)            |
| [2] *grep* (reuse)    |   [b] Split below         | [M-1] dedicated (on,      |
| [3] *compilation*     |   [r] Split right         |       new windows only;   |
|                       |   [f] Split fair          |       base action)        |
|                       | Caller intent             | [M-3] preserve-size (on,  |
|                       |   [M-c] Use caller intent |       new windows only)   |
|                       | Other                     | [M-4] window-height (on,  |
|                       |   [M-b] Bypass pivot      |       new windows only)   |
+===============================================================================+
  ^ dispatch prompt menu window (created directly via
    display-buffer-in-side-window; never labeled)
```

### Synchronous execution and own window label and split facility

- **Synchronous key loop**: the action function displays the overlays
  and dispatch prompt menu, reads keys synchronously until a terminal
  choice is made, cleans up overlays and the dispatch prompt menu window
  in `unwind-protect`, and returns the resulting window (or `fail` /
  nil) to `display-buffer`.  It does **not** call `aw-select` and does
  **not** call a transient prefix command (which returns before the user
  chooses).
- **Direct dispatch prompt menu creation**: compute the window list and
  labels *before* showing the dispatch prompt menu window.  Show the
  dispatch prompt menu's buffer directly with
  `display-buffer-in-side-window` (not `display-buffer`) under a
  recursion guard so active `display-buffer-overriding-action` (in
  package prefix commands) or earlier `display-buffer-alist` entries
  (such as `column-popup`) cannot intercept that buffer, and so
  insufficient space on the current frame never jumps to another frame.
- **Own facility, zero `ace-window` coupling**: because `aw-select` is
  not called, the package implements its own lightweight window label
  overlay renderer and split functions (`split-window-below`,
  `split-window-right`, and aspect-ratio fair split), with no runtime
  reference to `ace-window` (`Package-Requires: ((emacs "31.1"))`).
  - `disbuf-pivot-window-keys` defaults to `'(?1 ?2 ?3 ?4 ?5 ?6 ?7 ?8
    ?9)` (digits `1`–`9`; also accepts any explicit character list, with
    Customize presets for digits and QWERTY home-row letters).  Keys
    already taken by `disbuf-pivot-split-actions` are skipped and
    duplicates are removed in order.  When the window count exceeds the
    usable key count, labels switch to uniform fixed-width multi-key
    strings: zero-padded decimal counting (`01`..`99`, `001`..`999`) for
    standard decimal digit lists (`1`–`9` or `0`–`9`), or fixed-width
    combinations strictly from the configured key list (`aa`, `as`, ...)
    for any other list.  If fewer than 2 usable keys remain for more
    than 1 window (or 0 usable keys for 1 or more windows), warn with
    `message` and fall back to the default digits `1`–`9`.  During
    multi-key input, echo the partial prefix (e.g., `Window key: 0-`);
    `DEL` cancels the partial prefix and `C-g` aborts.
  - `disbuf-pivot-split-actions` defaults to `?b` Split below
    (`split-window-below`), `?r` Split right (`split-window-right`), and
    `?f` Split fair (aspect-ratio fair split), customizable as an alist.
- **Menu sizing, responsive layout, scrolling, and small frames**:
  - `disbuf-pivot-menu-min-column-width` (default `20`): arranges the
    three horizontal dispatch prompt menu groups side by side so the
    dispatch prompt menu window remains compact in height when the frame
    has ample width, stacking only on narrower frames (3 columns when
    `width >= 3 * min`, 2 columns when `>= 2 * min`, 1 stacked column
    when `>= min`), and wraps long lines logically with hanging
    indentation inside each column so multi-column alignment never
    breaks.
  - `disbuf-pivot-menu-min-height` (default `5`): the dispatch prompt
    menu window fits the dispatch prompt menu's buffer up to available
    space on the current frame.  When the menu is taller than available
    space and available height is at least
    `disbuf-pivot-menu-min-height`, that window is scrollable.
    `selected-window` remains on the previously selected window (never
    moved to that window); standard Emacs other-window scroll commands
    (`scroll-other-window` and `scroll-other-window-down` — default
    `C-M-v`, `C-M-S-v`, `M-<next>`, `M-<prior>`, plus any custom user
    bindings for those commands and mouse wheel over that window) scroll
    it via `(with-selected-window menu-window ...)`.  `C-v` and `M-v`
    are not occupied (preserving standard Emacs selected-window scroll
    semantics and avoiding accidental `M-c` or `M-b` mistypes).  When
    scrollable, its mode line shows the active scroll bindings via
    `substitute-command-keys`.
  - When available width is below `disbuf-pivot-menu-min-column-width`,
    available height is below `disbuf-pivot-menu-min-height`, or
    `display-buffer-in-side-window` cannot create the dispatch prompt
    menu window on the current frame: skip the dispatch prompt menu,
    keep window labels drawn on all windows in the scope, and display a
    compact echo-area prompt listing the keys (every dispatch prompt key
    works identically).
- **Window labels**: drawn on every window in the window label scope
  (selected tab's windows when `tab-bar-mode` is active, else selected
  frame's windows).
  - Eligible window label: `disbuf-pivot-active-key-overlay` on the
    window's overlay and `disbuf-pivot-active-key` in the Windows group;
    pressing it displays `buffer` in that window with `type = 'reuse`
    (binding `inhibit-same-window` to nil if the selected window is
    chosen).
  - Ineligible window label: `disbuf-pivot-inactive-key-overlay` on the
    window's overlay and `disbuf-pivot-inactive-key` in the Windows
    group; pressing it reports why the window is ineligible (side
    window, dedicated to `<buf>`, minibuffer, or excluded by
    `other-window-prefix`) in the echo area and keeps the prompt open.
  - The Windows group repeats each window label (using
    `disbuf-pivot-active-key` or `disbuf-pivot-inactive-key`) and that
    window's buffer name, appending **window label annotations**
    (styled with `disbuf-pivot-annotation`): `(current)` on the selected
    window (including when ineligible or inhibited), `(reuse)` on any
    window in the window label scope displaying the buffer directly or
    matching a non-nil `reuse-indirect` entry (regardless of eligibility
    or `inhibit-same-window`) as well as any window in the scope matched
    by `display-buffer-reuse-mode-window`, and `(current, reuse)` when
    both apply.  Window label annotations are informational (they do not
    alter eligibility, splittability, `inhibit-same-window`, or the
    dispatch prompt default) and appear in the Windows group only,
    leaving each window's `[KEY]` overlay clean.  Ineligibility reasons
    and other roles remain out of the Windows group (no `(side)`,
    `(dedicated)`, `(excluded)`, or `(previous)`): eligibility relies on
    `disbuf-pivot-active-key` and `disbuf-pivot-inactive-key` plus
    echo-area feedback on press, and a preferred `previous-window`
    appears in `Default [SPC]:` and header info.

### Dispatch action list and split-target selection

The dispatch action group ("Dispatch actions") contains three
subgroups (window labels and window-setting toggles are separate
dispatch prompt menu groups, not dispatch actions):

- **Split**: the configured split actions (from
  `disbuf-pivot-split-actions`).
  - When the user presses a split action's key:
    - If there is **1 splittable window** in the scope (e.g. a sole
      normal window alongside side windows, or a sole dedicated normal
      window), split it immediately.
    - If there are **more than 1 splittable windows**, enter
      split-target selection, highlighting every splittable window
      (including dedicated normal windows, excluding side and
      minibuffer windows) so the user selects which window to split.
    - If there are **0 splittable windows** (e.g. `unsplittable` frame
      or only side windows), report the reason and keep the prompt
      open.
  - Display `buffer` in the newly split window with `type = 'window`.
  - If splitting fails (e.g. window too small), report the error and
    show the dispatch prompt again.
- **Caller intent**:
  - Always shown in the dispatch action group (`"Use caller intent"`
    on `M-c`, `"Display full frame"` for `display-buffer-full-frame`,
    `"Reuse in frame \"NAME\""` when `disbuf-pivot-reuse` asks (or
    `inhibit-same-window` with an empty caller's function list finds a
    reusable window) and the preferred reusable window is on another
    frame outside the window label scope, or `"Reuse window \"<buf>\""`
    when that preferred reusable window is on the selected frame yet
    ineligible in the dispatch prompt, such as a side window).
  - When the caller's ACTION has runnable action functions that apply to
    the current prompt (or `[M-c]` carries a reuse dispatch action or
    the other-window fallback), the key uses `disbuf-pivot-active-key`.
  - When it cannot run (an empty caller's function list with no reuse
    dispatch action or other-window fallback;
    `display-buffer-same-window` with no runnable function in the
    caller's fallback chain — skipping inapplicable
    `display-buffer-no-window` when `allow-no-window` is nil — under a
    same-window conflict, an undisplayable selected window, or a
    dedicated-to-self selected window when `disbuf-pivot-same-window`
    resolves to `ask`; lone `display-buffer-reuse-window` or
    `display-buffer-reuse-mode-window` with no match;
    `display-buffer-in-previous-window` with no match and no runnable
    function in the caller's fallback chain; a dispatch prompt opened
    after choosing an existing tab or frame; or any package prefix
    command), it remains visible with `disbuf-pivot-inactive-key`;
    pressing `M-c` reports the rationale in the echo area and keeps the
    dispatch prompt open (mirroring ineligible window labels).  In the
    dedicated-to-self `display-buffer-same-window` case with no runnable
    function in the caller's fallback chain, the echo-area rationale is
    `"selected window is dedicated"` because Emacs 31.1's
    `display-buffer-same-window` rejects any `window-dedicated-p`
    window, while `[KEY]`, `Default [SPC]:`, and runnable functions in
    the caller's fallback chain remain active.
- **Other**:
  - `"Leave undisplayed"` (returns `fail`) **only** when
    `allow-no-window` is non-nil.
  - The bypass key (`"Bypass pivot"`, `M-b`; always available; returns
    nil, a nil choice).
  - Dispatch prompts do **not** mix in tab or frame actions;
    tab and frame targets use tab or frame intents or the package prefix
    commands (section 7).

### Key precedence and collision rules

- **Reserved keys**: `C-g` and `C-M-g` (abort), `DEL` (cancel a
  multi-key prefix or return from split-target selection), `ESC` (Meta
  prefix), and `SPC` (fixed default key) are always reserved.
  `disbuf-pivot-window-keys` and `disbuf-pivot-split-actions` skip them,
  and scroll bindings cannot capture `SPC`.  `SPC` is bound in the
  dispatch prompt only outside multi-key input and split-target
  selection, preserving Emacs type-ahead (never calling
  `discard-input`).
- Configured window label keys and split action keys win.  Window labels
  skip keys already taken by split actions.
- Package dispatch actions use Meta-letter defaults: `M-c` (`"Use caller
  intent"`), `M-b` (`"Bypass pivot"`), and `M-n` (`"Leave undisplayed"`,
  only when `allow-no-window` is non-nil).
- Window-setting toggles use fixed Meta-digit defaults:
  - `M-0`: window-settings group toggle (All)
  - `M-1`: `dedicated`
  - `M-2`: `window-parameters`
  - `M-3`: `preserve-size`
  - `M-4`: `window-height`
  - `M-5`: `window-width`
  - `M-6`: `window-size`
- An absent window-setting entry has no toggle and its digit is not
  reused by other entries (preserving positional muscle memory).
- If any package default Meta key collides with a user window label or
  split action key or another assigned key, assign the next free key of
  the same kind (Meta-letter for dispatch actions, Meta-digit for toggles;
  if every key of that kind is taken, fall back to an unassigned `C-M-`
  key of the same kind).

### Dispatch prompt menu header

```text
dispatch prompt menu header
├── header info (optional, controlled by disbuf-pivot-header-info)
│   ├── caller buffer info (caller-buffer)    -> Caller buffer: "<name>" [<major-mode>]
│   ├── caller intent info (caller-intent)    -> Caller intent: ...
│   │   ├── category (when present: Caller intent (<category>): ...)
│   │   ├── primary intent
│   │   ├── effects of primary intent and the caller's action alist entries
│   │   └── caller's fallback chain (; else ...)
│   ├── source-labeled entries (source-entries) -> <source label>: ...
│   ├── placement path (placement-path)       -> Path: tab "T" / frame "F" / frame "F" > tab "T"
│   └── window facts (window-facts)           -> Fact: ...
│       ├── Fact: selected window cannot display
│       └── Fact: windows X display the buffer
└── dispatch prompt default (always shown: Default [SPC]: [KEY] ... (role/effect), or Default [SPC]: (None))
```

- The dispatch prompt menu header sits above the three horizontal
  dispatch prompt menu groups and appears only when the dispatch prompt
  runs (unprompted display shows no dispatch prompt menu header).
- The **dispatch prompt default is always displayed** in the dispatch
  prompt menu header (and in the echo-area prompt) regardless of
  `disbuf-pivot-header-info` (it is never hidden):
  - When an executable dispatch prompt default applies, it renders as
    `Default [SPC]: <choice>` with `"Default "` and `": "` in `bold`,
    and inner `SPC` and the listed key (`1`, `f`, `M-c`) in
    `disbuf-pivot-active-key` (leaving `[` and `]` unpropertized):
    - Window: `Default [SPC]: [KEY] BUFFER (role)` (e.g. `(reuse)`,
      `(selected window)`, `(same window)`, `(previous window)`,
      `(other window)`).
    - Dispatch action: `Default [SPC]: [M-c] Use caller intent (effect)`
      (or `Default [SPC]: [M-c] Display full frame`, `Default [SPC]:
      [M-c] Reuse in frame "NAME"`, `Default [SPC]: [M-c] Reuse window
      "<buf>"`).
    - Split action (`disbuf-pivot-window-utility-split-fair`):
      `Default [SPC]: [KEY] <description> (window [W])` (default `[f]
      Split fair (window [1])`) when 1 splittable window exists, or
      `Default [SPC]: [KEY] <description> (choose window)` (default `[f]
      Split fair (choose window)`) when 2 or more splittable windows
      exist.
  - When no executable dispatch prompt default applies, it renders as
    `Default [SPC]: (None)` with `[SPC]` in `disbuf-pivot-inactive-key`
    and `(None)` in `shadow` (consistent with ineligible window labels
    and inactive `[M-c]`).  In
    `disbuf-pivot-window-utility-dispatch-prompt`, a string `:default`
    never advertises an active `[SPC]` (styling `[SPC]` with
    `disbuf-pivot-inactive-key`).
- **`disbuf-pivot-header-info`** (default `t`) controls which parts of
  header info appear:
  - `t`: show all five (`caller-buffer`, `caller-intent`,
    `source-entries`, `placement-path`, `window-facts`) whenever
    non-empty.
  - `nil`: hide all header info, leaving only `Default [SPC]:`.
  - A list (Customize `set`) of any subset of `caller-buffer`,
    `caller-intent`, `source-entries`, `placement-path`, and
    `window-facts`: show only the listed parts.
  - Echo-area feedback (pressing an ineligible window label, an
    unexecutable `M-c`, an inactive `SPC`, or a same-window conflict
    warning) is unaffected by this option.
- **Content of each part of header info**:
  1. **Caller buffer info (`caller-buffer`)**: rendered at the top of
     the dispatch prompt menu header above `Caller intent:` across all
     dispatch prompts (prompts from the package's `display-buffer-alist`
     entry, existing tab or frame targets, and all four package prefix
     commands) as `Caller buffer: "<name>" [<major-mode>]`, quoting the
     buffer name and keeping the exact `major-mode` symbol in literal
     square brackets (preserving `-mode`, matching tab prompts and frame
     prompts, so the user sees the exact symbol for `major-mode` /
     `derived-mode` conditions in `disbuf-pivot-exclude-conditions`,
     `disbuf-pivot-reuse`, `disbuf-pivot-same-window`, or
     `display-buffer-alist`).
  2. **Caller intent info (`caller-intent`)**: strictly describes the
     caller's ACTION — labeled `Caller intent:` (or
     `Caller intent (<category>): ...` when `(category . SYMBOL)` is
     present, so the user immediately sees the symbol for
     `disbuf-pivot-exclude-conditions`, `disbuf-pivot-reuse`,
     `disbuf-pivot-same-window`, or `display-buffer-alist`),
     primary intent, effects of primary intent and the caller's action
     alist entries (using the Effect phrase columns in section 9, in
     table order for window-setting entries, and including non-default
     `reusable-frames` phrasing — `"search all frames"`, `"search
     visible frames"`, `"search current terminal"`, or `"search frame
     \"NAME\""` — when a rule under the package's `display-buffer-alist`
     entry reads `reusable-frames`), and each later function in the
     caller's fallback chain introduced by `; else ` (named by its
     Effect phrase: `"child frame"`, `"side window"`, `"atom window"`,
     `"no window"`, or symbol if uncovered).  Package prefix commands
     show the same five header info parts as prompts from the package's
     `display-buffer-alist` entry (showing the buffer in
     `Caller buffer:` and summarizing the caller's ACTION in
     `Caller intent:`).
  3. **Source-labeled entries (`source-entries`)**: any entry the
     current rule reads from an action other than the caller's ACTION
     (including non-default `reusable-frames` when a rule under the
     package's `display-buffer-alist` entry reads it), labeled by its
     source label (`"overriding action"`, `"display-buffer-alist"`,
     `"base action"`, `"fallback action"`, or `"extra action"`).  When
     the package's `display-buffer-alist` entry runs, its own entry has
     a nil alist; when a package prefix command runs and another
     `display-buffer-alist` entry matched the buffer, entries from that
     entry use the `"display-buffer-alist"` source label.
     `display-buffer--special-action` (`window.el.gz:8693`) always has a
     nil alist and supplies no entries.
  4. **Placement path (`placement-path`)**: shown only when a prior
     frame prompt or tab prompt ran along the placement path; displays
     the chosen frame or tab target with quoted names (`Path: tab "T"`,
     `Path: frame "F"`, or `Path: frame "F" > tab "T"`).
  5. **Window facts (`window-facts`)**: relevant layout or buffer facts
     affecting the choice, each prefixed with `Fact: ` (e.g.
     `Fact: selected window cannot display`, `Fact: windows X display
     the buffer`, `Fact: window in frame "F2" displays the buffer`,
     `Fact: no window displays the buffer`; frame names are quoted).
- Header info omits controls, unread entries, functions from non-caller
  sources (such as `display-buffer-fallback-action`), `body-function`,
  and applicability notes (the window-settings group shows when each
  window-setting entry applies).

### Dispatch prompt default

**Key behavior (`SPC`):**

- `SPC` is the fixed default key (no user option).  It is bound in the
  dispatch prompt only outside multi-key input and split-target
  selection, preserving Emacs type-ahead (never calling
  `discard-input`).
- When an executable dispatch prompt default applies, `SPC` executes the
  window label, dispatch action, or split action shown as the dispatch
  prompt default, honoring window-setting toggles (`M-0`, `M-1`–`M-6`).
- When no executable dispatch prompt default applies (including a string
  `:default` passed to `disbuf-pivot-window-utility-dispatch-prompt`),
  `SPC` echoes
  `"disbuf-pivot: [SPC] is inactive (no dispatch prompt default)"` and
  keeps the dispatch prompt open.
- In `disbuf-pivot-window-utility-dispatch-prompt`, ineligible `:window`
  `:default` specs are always rejected and never treated as an
  executable dispatch prompt default.

**Priority rules (evaluated in order):**

1. **Same-window conflict** (`display-buffer-same-window` +
   `inhibit-same-window`): always `Default [SPC]: (None)` across all
   prompting subcases (selected window displayable or undisplayable,
   with or without a caller's fallback chain, whether
   `disbuf-pivot-same-window-conflict` is `ask` or `same-window` on an
   undisplayable selected window).
2. **Preferred window applies**:
   - Reuse match asking (`display-buffer-reuse-window`,
     `display-buffer-reuse-mode-window`, regulated
     `display-buffer-reuse-window` in `disbuf-pivot-action-functions`,
     `display-buffer-in-previous-window` reuse fallback, or empty
     caller's function list with `inhibit-same-window`): preferred
     reusable window (`[KEY] BUFFER (reuse)`, or `[M-c] Reuse in frame
     "NAME"`, or `[M-c] Reuse window "<buf>"`).
   - Same-window asking: explicit `display-buffer-same-window` with
     displayable selected window -> `[KEY] BUFFER (same window)`;
     regulated `display-buffer-same-window` in
     `disbuf-pivot-action-functions` -> `[KEY] BUFFER (selected
     window)`.
   - Usable previous window (`display-buffer-in-previous-window`):
     preferred previous window (`[KEY] BUFFER (previous window)` on the
     selected frame, else `[M-c] Reuse in frame "NAME"`).
   - Existing tab or frame target: first displayable window displaying
     buffer `(reuse)`, else target's displayable selected window
     `(selected window)`.
   - `disbuf-pivot-other-window-prefix`: first eligible window
     displaying buffer in the window label scope `(reuse)`, else the
     sole eligible window in the window label scope `[KEY] BUFFER (other
     window)` when exactly 1 eligible window exists.
3. **`[M-c]` is active** (no conflict and no preferred window default):
   - Primary intent (`display-buffer-pop-up-window`,
     `display-buffer-use-some-window`,
     `display-buffer-use-least-recent-window`,
     `display-buffer-in-direction`, `display-buffer-below-selected`,
     `display-buffer-at-bottom`, or empty caller's function list with
     `inhibit-same-window` and no reuse -> `[M-c] Use caller intent
     (<effect>)`; `display-buffer-full-frame` -> `[M-c] Display full
     frame`).
   - Caller's fallback chain for `display-buffer-same-window` (when
     `inhibit-same-window` is nil and the selected window is
     undisplayable) and unmatched `display-buffer-in-previous-window`:
     skip any inapplicable `display-buffer-no-window` (when
     `allow-no-window` is nil) to find the next runnable function in the
     caller's fallback chain; if none remains, mark `[M-c]` inactive
     (falling through to rule 4); otherwise keep `[M-c]` active and set
     the dispatch prompt default to `[M-c] Use caller intent (<next
     runnable fallback effect>)`.
4. **`[M-c]` is inactive** (no conflict and no preferred window default):
   - When zero eligible windows and at least one splittable window exist
     in the window label scope and
     `disbuf-pivot-window-utility-split-fair` is present in
     `disbuf-pivot-split-actions`, offer that split action as the
     dispatch prompt default:
     - 1 splittable window: `[KEY] <description> (window [W])` (default
       `[f] Split fair (window [1])`), splitting immediately on `SPC` or
       its key.
     - 2 or more splittable windows: `[KEY] <description> (choose
       window)` (default `[f] Split fair (choose window)`), entering
       split-target selection on `SPC` or its key.
   - Otherwise (at least 1 eligible window, 0 splittable windows, or
     `disbuf-pivot-window-utility-split-fair` absent from
     `disbuf-pivot-split-actions`): `Default [SPC]: (None)`.
- **Dead-window retries**: in `disbuf-pivot-action--prompt-and-display`,
  a dead `:window` or `reuse-other-frame` default is cleared to `nil` on
  retry, producing `Default [SPC]: (None)` while at least one eligible
  window remains, and applying rule 4 ("Split fair") if the retry leaves
  zero eligible and at least one splittable window with `[M-c]`
  inactive.

**Consolidated dispatch prompt default table:**

In this document's tables and summaries, "Split fair" refers to priority
rule 4 above (when `disbuf-pivot-window-utility-split-fair` is present
in `disbuf-pivot-split-actions`).

| Origin / Intent | Condition | `[M-c]` | Dispatch prompt default |
|---|---|---|---|
| **Package prefix commands** | | | |
| `disbuf-pivot-same-window-prefix` | Selected window undisplayable | Inactive | "Split fair" if 0 eligible & ≥1 splittable, else `(None)` |
| `disbuf-pivot-other-window-prefix` | Eligible window in scope displays buffer | Inactive | `[KEY] BUFFER (reuse)` |
| `disbuf-pivot-other-window-prefix` | No eligible window displays buffer; exactly 1 eligible window in scope | Inactive | `[KEY] BUFFER (other window)` |
| `disbuf-pivot-other-window-prefix` | No eligible window displays buffer; ≥2 eligible windows in scope | Inactive | `(None)` |
| `disbuf-pivot-other-window-prefix` | 0 eligible windows in scope | Inactive | "Split fair" if ≥1 splittable, else `(None)` |
| `disbuf-pivot-other-tab-prefix` / `disbuf-pivot-other-frame-prefix` (existing target) | Target has displayable window displaying buffer / displayable selected window / other eligible / 0 eligible | Inactive | `[KEY] BUFFER (reuse)`, else `[KEY] BUFFER (selected window)`, else `(None)` if ≥1 eligible, else "Split fair" if ≥1 splittable, else `(None)` |
| **No-preference calls (`disbuf-pivot-action-functions`)** | | | |
| Regulated `display-buffer-reuse-window` (`ask`) | Preferred reusable window eligible in scope / other frame / same-frame ineligible | Inactive (in-scope) / Active (reuse dispatch action) | `[KEY] BUFFER (reuse)` / `[M-c] Reuse in frame "NAME"` / `[M-c] Reuse window "<buf>"` |
| Regulated `display-buffer-same-window` (`ask`) | Displayable selected window | Inactive | `[KEY] BUFFER (selected window)` |
| `disbuf-pivot-action-choose-window` | ≥1 eligible / 0 eligible | Inactive | `(None)` if ≥1 eligible; else "Split fair" if ≥1 splittable, else `(None)` |
| **Explicit caller intent** | | | |
| Same-window conflict (`display-buffer-same-window` + `inhibit-same-window`) | Any prompting subcase (displayable or undisplayable, with or without caller's fallback chain) | Active if a runnable function follows in the caller's fallback chain, else Inactive | `(None)` (never "Split fair") |
| `display-buffer-same-window` (`ask`, no `inhibit-same-window`) | Displayable selected window | Active (or Inactive if dedicated to `buffer` with no runnable function in the caller's fallback chain) | `[KEY] BUFFER (same window)` |
| `display-buffer-same-window` (no `inhibit-same-window`, selected window undisplayable) | Runnable function follows in the caller's fallback chain / none remains | Active / Inactive | `[M-c] Use caller intent (<next runnable fallback effect>)` / "Split fair" if 0 eligible & ≥1 splittable, else `(None)` |
| `display-buffer-reuse-window` / `display-buffer-reuse-mode-window` (`ask`) | Match found | Active | `[KEY] BUFFER (reuse)` / `[M-c] Reuse in frame "NAME"` / `[M-c] Reuse window "<buf>"` |
| `display-buffer-reuse-window` / `display-buffer-reuse-mode-window` | No match, no fallback | Inactive | "Split fair" if 0 eligible & ≥1 splittable, else `(None)` |
| Empty caller's function list + `inhibit-same-window` | Reuse found / no reuse | Active | Preferred reusable window / `[M-c] Use caller intent (other window)` |
| `display-buffer-in-previous-window` | Usable previous window found | Active | `[KEY] BUFFER (previous window)` / `[M-c] Reuse in frame "NAME"` |
| `display-buffer-in-previous-window` | No previous, reuse found (`ask`) | Active | `[KEY] BUFFER (reuse)` / `[M-c] Reuse in frame "NAME"` / `[M-c] Reuse window "<buf>"` |
| `display-buffer-in-previous-window` | No previous or reuse; runnable function follows in the caller's fallback chain / none remains | Active / Inactive | `[M-c] Use caller intent (<next runnable fallback effect>)` / "Split fair" if 0 eligible & ≥1 splittable, else `(None)` |
| `display-buffer-full-frame` | Any | Active (`Display full frame`) | `[M-c] Display full frame` |
| Relative placement & remaining strategies (`display-buffer-pop-up-window`, `display-buffer-use-some-window`, `display-buffer-use-least-recent-window`, `display-buffer-in-direction`, `display-buffer-below-selected`, `display-buffer-at-bottom`) | Any | Active | `[M-c] Use caller intent (<effect>)` |
| Tab or frame action (existing target) | Target has displayable window displaying buffer / displayable selected window / other eligible / 0 eligible | Inactive | `[KEY] BUFFER (reuse)`, else `[KEY] BUFFER (selected window)`, else `(None)` if ≥1 eligible, else "Split fair" if ≥1 splittable, else `(None)` |

### Window-setting toggles

- The window-settings group (`"Window settings"`) is **always shown** in
  the dispatch prompt menu so the three horizontal dispatch prompt menu
  groups remain stable.  When no window-setting entry is present in the
  combined action alist, it displays `(None)` in `shadow`.
- When at least one window-setting entry is present in the combined
  action alist, entries appear in the fixed table order of section 9.
- Each present entry gets its fixed `M-1`..`M-6` toggle showing its
  source (when not the caller's ACTION), state (`on`/`off`), and
  applicability (`"new windows only"`, `"new frame"`, or `"any chosen
  window"`).
- **`M-0` (window-settings group toggle)** is always shown whenever
  **1 or more** window-setting entries are present (preserving uniform
  muscle memory for toggling all window-setting entries off/on
  regardless of count).  If any entry is `on`, `M-0` turns all off; if
  all are `off`, `M-0` restores all to their prompt-start values; its
  state displays `on`, `off`, or `mixed`.
- Both per-entry toggles and `M-0` keep the dispatch prompt open.
- **Shadowing mechanism (`(KEY . nil)` vs. key deletion)**: turning a
  window-setting toggle off prepends `(KEY . nil)` to the prompt's
  local copy of the combined action alist rather than deleting the key.
  - *Why*: in Emacs 31.1, omitting `dedicated` lets
    `display-buffer-mark-dedicated` (`window.el.gz:7811`) still
    dedicate a new window, and omitting `window-height` lets
    `display-buffer-in-direction` (`window.el.gz:8985`) append
    `(window-height . fit-window-to-buffer)` and `temp-buffer-resize-mode`
    resize the window.  Prepending `(KEY . nil)` shadows all later
    associations cleanly and inhibits those fallbacks too.
  - Restoring a toggle removes the local `(KEY . nil)` shadow so the
    original combined action alist value applies again.
- **Local scope**: toggles affect only the package's display call and
  any `"Use caller intent"` run from that prompt; they leave
  selection entries, `body-function`, `post-command-select-window`,
  `bump-use-time`, and `inhibit-switch-frame` untouched, never mutate
  the caller's ACTION, and do not affect Emacs's later functions after
  a nil choice.

### Post-choice selection and frame raising

- Selection after a dispatch prompt follows
  `disbuf-pivot-action-select`: `auto` (default, honors caller and
  `post-command-select-window`), `t` (selects chosen window), or `nil`
  (restores previously selected window via `post-command-hook`).
- Frame raising and focus use standard Emacs primitives and honor
  `inhibit-switch-frame`.

## 6. Tab prompt and frame prompt

```text
Tab or frame action (frame) / disbuf-pivot-other-frame-prefix
  → frame prompt (live visible top-level frames; frame-predicate applies only to tab or frame actions)
    ├ existing frame → tab prompt (if tab-bar-mode active or >1 tab)
    │                  ├ existing tab → dispatch prompt (default: reuse else selected else Split fair / None; section 5)
    │                  └ new tab      → its selected window (type 'tab)
    └ new frame      → its selected window (type 'frame)

Tab or frame action (tab) / disbuf-pivot-other-tab-prefix
  → tab prompt (selected frame; display-buffer-in-tab also adds reusable tabs from reusable-frames)
    ├ existing tab → dispatch prompt (default: reuse else selected else Split fair / None; section 5)
    └ new tab      → its selected window (type 'tab)
```

### Visual layout

**Tab prompt — multi-frame (`display-buffer-in-tab` with `reusable-frames`, extra columns shown):**

```text
Select or create tab (caller: "README.md" [markdown-mode]; existing tab "docs", ignore current tab):
  docs        [1] (reuse)   frame:F2  win:1  group:none  README.md
  main        [1] (current) frame:F1  win:2  group:dev   disbuf-pivot.el *scratch*
  notes       [2]           frame:F1  win:1  group:dev   notes.org
  archive     (closed)
  ^           ^             ^         ^      ^           ^
  candidate   state         frame     win    group       buffer
```

**Tab prompt — single frame, caller passed non-existing non-history `tab-name` `"scratch-notes"`:**

```text
Select or create tab (caller: "*Help*" [help-mode]; new tab "scratch-notes"):
  scratch-notes  (new)
  main           [1] (current)  win:2  group:dev  disbuf-pivot.el *scratch*
  notes          [2]            win:1  group:dev  notes.org
  archive        (closed)
```

**Frame prompt (`display-buffer-use-some-frame`, preselecting `"F2"`, with frame candidate annotations):**

```text
Select or create frame (caller: "*Help*" [help-mode]; existing frame "F2"):
  F2     (reuse)
  F1     (current)
  F2<2>
```

### Tab prompt rules

- **Preselection and empty input (at and outside the pivot)**:
  - Both `display-buffer-in-tab` and `display-buffer-in-new-tab` offer
    the normal tab candidates and allow choosing any existing tab or
    making a new tab (effective intent never prevents choosing an
    existing target at the pivot).
  - Preselection works by **placing the tab prompt default first in the
    candidate list** (so completion UIs such as Vertico and `fido-mode`
    highlight it immediately for `RET`), while keeping `completing-read`
    `DEF` empty (`""` / `nil`) so empty `M-RET` (Vertico), `M-j`
    (`fido-mode`), or default `completing-read` `RET` always returns
    `""` and makes an unnamed new tab.  The preselected target (or
    current tab outside the pivot) is exposed on `M-n` via
    `minibuffer-default-add-function` / `:add-history`.
  - `display-buffer-in-tab` preselects the tab Emacs's function would
    choose (first reusable tab honoring `ignore-current-tab` when
    `reusable-frames` is non-nil, else existing `tab-name`; otherwise no
    existing-tab preselection); the tab prompt default is that tab, if
    any.  When no active tab matched `tab-name`: if `tab-name` matches a
    `(closed)` tab history candidate, place that candidate first; if it
    matches neither an offered active tab nor a `(closed)` tab history
    candidate, add `tab-name` as the first candidate marked `(new)` in
    the state column of its tab candidate annotation
    (`disbuf-pivot-tab-bar-new`).  Note: in
    Emacs 31.1 (`tab-bar.el.gz:3060-3063`), when `display-buffer-in-tab`
    selects an existing tab by `tab-name` that does not yet show the
    buffer, it returns `nil`; regulating it with the dispatch prompt
    inside that tab avoids falling through to unregulated fallbacks.
  - `display-buffer-in-new-tab` has no existing-tab preselection (if it
    supplies a `tab-name` matching neither an active tab nor a tab
    history candidate, add it as the first candidate marked `(new)`; if
    it matches a `(closed)` tab history candidate, place that candidate
    first).
  - `disbuf-pivot-other-tab-prefix` preselects the first non-current
    offered tab on the selected frame that already displays the buffer,
    if any (otherwise no preselection; the current tab still carries
    `(current, reuse)` when it displays the buffer and remains
    selectable).
  - The frame prompt's tab step (on a chosen existing frame) preselects
    that frame's current tab when it displays the buffer (`(current,
    reuse)`), else another offered tab on that frame displaying the
    buffer (`(reuse)`), else that frame's current tab (`(current)`).
  - If `tab-name` or `tab-group` is a function taking `(BUFFER ALIST)`,
    evaluate it **once** per display call and reuse the result (avoid
    duplicate side effects across prompt formatting and tab creation).
  - When making a new tab at the pivot, bind `(tab-bar-new-tab-choice
    t)` (matching Emacs 31.1 `display-buffer-in-new-tab` at
    `tab-bar.el.gz:3089`) so the new tab always starts with one clean
    non-side, non-dedicated window for `window--display-buffer`
    (`type = 'tab`).
- **Tab prompt scope and prompt strings**:
  - Values: nil (selected frame), `t` (all existing frames), `visible`
    (visible frames), `0` (all frames on current terminal), or a frame.
    Child frames and minibuffer-only frames are excluded.
  - Outside the pivot, the tab prompt defaults to
    `disbuf-pivot-tab-prompt-scope`.  At the pivot, its scope is the
    selected frame (the user option is not read); for
    `display-buffer-in-tab`, **every** tab in the frames named by
    `reusable-frames` that already displays the buffer is added as a
    candidate (ignoring `ignore-current-tab` when gathering candidates,
    while honoring `ignore-current-tab` when choosing the tab prompt
    default; other tabs of those frames are not added).  Choosing an
    existing tab (including a reusable tab on another frame) selects its
    frame and tab without a frame prompt, then runs the dispatch prompt
    inside it; pressing `M-b` (the bypass key) or `C-g` (abort) in that
    dispatch prompt restores the original frame, tab, and window before
    returning nil or re-signaling `quit`.
  - Prompt strings use `"Select or create tab"` everywhere.  At the
    pivot, caller buffer info is controlled by
    `disbuf-pivot-tab-frame-buffer-info` (default `t` for quoted buffer
    name and exact `major-mode` symbol in literal square brackets as
    `"<name>" [<major-mode>]`, keeping `-mode`; `nil` for neither; or a
    Customize `set` subset of `(name mode)`, where `(name)` shows
    `"<name>"`, `(mode)` shows `[<major-mode>]`, and `(name mode)` shows
    `"<name>" [<major-mode>]`), grouped inside `(caller: ...)` and
    separated from caller intent by `; ` when both are present,
    collapsing cleanly when either is absent (in the templates below,
    `[<major-mode>]` uses literal square brackets, while `[ "X"]` and
    `[, ignore current tab]` denote optional parts):
    - Outside the pivot (no caller): `"Select or create tab: "` for the
      selected frame; other scopes append `" (all frames)"`,
      `" (visible frames)"`, `" (current terminal)"`, or
      `" (frame \"NAME\")"` before the colon.
    - Package prefix command (`disbuf-pivot-other-tab-prefix`):
      `"Select or create tab (caller: \"<name>\" [<major-mode>]): "`
      (collapsing to `"Select or create tab: "` when
      `disbuf-pivot-tab-frame-buffer-info` is `nil`).
    - Frame prompt's tab step (on chosen existing frame `"NAME"`):
      `"Select or create tab (frame \"NAME\"; caller: \"<name>\" [<major-mode>]): "`
      (collapsing to `"Select or create tab (frame \"NAME\"): "` when
      `disbuf-pivot-tab-frame-buffer-info` is `nil`).
    - Tab prompts for a tab or frame action at the pivot state caller
      buffer info and caller intent (and `ignore current tab` when
      `ignore-current-tab` is non-nil):
      `"Select or create tab (caller: \"<name>\" [<major-mode>]; existing tab \"X\"[, ignore current tab]): "`
      when a reusable tab or existing `tab-name` matched, and
      `"Select or create tab (caller: \"<name>\" [<major-mode>]; new tab[ \"X\"][, ignore current tab]): "`
      for `display-buffer-in-new-tab` or `display-buffer-in-tab` with no
      matching existing or reusable tab (dropping caller buffer info and
      `; ` when `disbuf-pivot-tab-frame-buffer-info` is `nil`, e.g.
      `"Select or create tab (caller: existing tab \"X\"): "` or
      `"Select or create tab (caller: new tab): "`).
- **Annotations and previews**:
  - The package supplies tab candidate annotations (not Marginalia) with
    five tab annotation columns: state, frame, window count, group, and
    buffer (their faces are listed in section 8).
  - **State column of a tab candidate annotation**: `[N]` (1-based tab
    index only, styled with `disbuf-pivot-tab-bar-index`), optionally
    followed by `(current)` on the selected frame's active tab,
    `(reuse)` on any offered tab at the pivot that already displays the
    buffer, or `(current, reuse)` when both apply (all three styled with
    `disbuf-pivot-annotation`; `(reuse)` is informational across
    `display-buffer-in-tab`, `display-buffer-in-new-tab`,
    `disbuf-pivot-other-tab-prefix`, and the frame prompt's tab step
    even when `reusable-frames` is nil, without altering caller-intent
    preselection); `(closed)` for tab history candidates
    (`disbuf-pivot-tab-bar-closed`); and `(new)` for a caller's
    non-existing non-history `tab-name` (`disbuf-pivot-tab-bar-new`).
  - **Column visibility (`disbuf-pivot-tab-bar-show-extra-states`)**:
    accepts `nil` (default: `state` only), `t` (`state`, `windows`,
    `group`, `buffers`), or a Customize `set` of any subset of `(state
    frame windows group buffers)` (docstring recommends keeping `state`
    included).  Regardless of this option, the **frame column** of a tab
    candidate annotation (`frame:NAME`, disambiguated `NAME<2>`,
    `disbuf-pivot-tab-bar-frame`) appears automatically whenever
    offered active tabs span multiple frames, and the **buffer column**
    (`disbuf-pivot-tab-bar-buffer`) appears automatically for candidates
    on another frame even when `buffers` is omitted.
  - A history name matching no offered tab in the prompt is a tab
    history candidate marked `(closed)` relative to the prompt's scope.
  - With the consult tab reader, candidates in the selected frame
    preview by selecting the tab; candidates in other frames, `(closed)`
    tab history candidates, and `(new)` candidates are not previewed
    (moving onto them restores the original tab; no frame switching
    during completion; the buffer column still shows the buffers of tabs
    on other frames).  The plain tab reader has no preview.
  - *PGTK caveat*: the consult tab reader deletes child frames before
    saving window configuration (preventing PGTK deadlocks on invisible
    Corfu frames) and preserves active minibuffer height during preview.
- **Enabling `tab-bar-mode`**: whenever the package selects or makes a
  tab (`disbuf-pivot-other-tab-prefix`, `display-buffer-in-tab`,
  `display-buffer-in-new-tab`, frame prompt's tab step, or choosing a
  reusable tab), enable `tab-bar-mode` if `tab-bar-show` is non-nil and
  the mode is off — matching `tab-bar-new-tab` (`tab-bar.el.gz:2142-2147`)
  so an existing-tab switch also displays the tab bar.  Do not enable
  it when `tab-bar-show` is nil.

### Frame prompt rules

- Offers live visible top-level frames only (child frames and
  minibuffer-only frames excluded), disambiguating repeated frame names
  (`NAME<2>`).  `display-buffer-use-some-frame` and
  `display-buffer-pop-up-frame` / `pop-up-frames` filter offered frames
  by `frame-predicate`; `disbuf-pivot-other-frame-prefix` ignores
  `frame-predicate` and offers all live visible top-level frames.  Every
  frame prompt allows selecting an existing frame or making a new frame.
- **Frame candidate annotations**: every offered frame prompt candidate
  shows `(current)` on the selected frame and `(reuse)` when that frame
  already displays the buffer in any window or tab (combined as
  `(current, reuse)`), styled with `disbuf-pivot-annotation`.
- Whenever a frame prompt has a frame prompt default, it places that
  preselected existing frame first in the candidate list and exposes it
  on `M-n`, while keeping `completing-read` `DEF` empty so empty
  `M-RET`, `M-j`, or default `completing-read` `RET` still makes an
  unnamed new frame.  `display-buffer-use-some-frame` preselects the
  first frame matching `frame-predicate` (else the first visible
  top-level non-selected frame with an LRU window);
  `display-buffer-pop-up-frame` / `pop-up-frames` has no existing-frame
  preselection; and `disbuf-pivot-other-frame-prefix` preselects the
  first non-current offered frame marked `(reuse)`, if any (otherwise no
  preselection; the selected frame still carries `(current, reuse)` when
  it displays the buffer and remains selectable).
- Prompt strings use `"Select or create frame"` everywhere, showing
  caller buffer info under `disbuf-pivot-tab-frame-buffer-info` with the
  same `(caller: ...)` grouping, literal `[<major-mode>]` brackets, `; `
  separator, and collapsing rules as tab prompts at the pivot (here
  `[ "F"]` denotes optional text):
  `"Select or create frame (caller: \"<name>\" [<major-mode>]): "` for
  `disbuf-pivot-other-frame-prefix` (collapsing to
  `"Select or create frame: "` when `disbuf-pivot-tab-frame-buffer-info`
  is `nil`),
  `"Select or create frame (caller: \"<name>\" [<major-mode>]; existing frame[ \"F\"]): "`
  for `display-buffer-use-some-frame`, and
  `"Select or create frame (caller: \"<name>\" [<major-mode>]; new frame[ \"F\"]): "`
  for `display-buffer-pop-up-frame` / `pop-up-frames` (quoting `name`
  from `pop-up-frame-parameters` when present; dropping caller buffer
  info and `; ` when `disbuf-pivot-tab-frame-buffer-info` is `nil`, e.g.
  `"Select or create frame (caller: existing frame \"F\"): "` or
  `"Select or create frame (caller: new frame): "`).
- Empty name makes a new frame with the default name; a new name sets
  its `name` parameter (merging into `pop-up-frame-parameters`); both
  honor `pop-up-frame-parameters` and `inhibit-switch-frame` and use the
  new frame's selected window (`type = 'frame`).
- Choosing an existing frame selects/focuses it (honoring
  `inhibit-switch-frame`), runs the tab prompt
  (`"Select or create tab (frame \"NAME\"; caller: \"<name>\" [<major-mode>]): "`,
  collapsing to `"Select or create tab (frame \"NAME\"): "` when
  `disbuf-pivot-tab-frame-buffer-info` is `nil`) when `tab-bar-mode` is
  active or the frame has more than one tab (using the chosen frame as
  scope, marking offered tabs displaying the buffer with `(reuse)`, and
  preselecting `(current, reuse)`, else another `(reuse)` tab, else
  `(current)`), then runs the dispatch prompt inside the chosen existing
  tab (default: first displayable window displaying the buffer in the
  target, else the target's displayable selected window, else "Split
  fair" when zero eligible and at least one splittable window exist,
  else `Default [SPC]: (None)` — see section 5 — with `Fact: selected
  window cannot display` when the target's selected window cannot
  display; `Path:` shows the chosen frame/tab; `[M-c]` is inactive) — or
  uses the selected window of a newly made tab (`type = 'tab'`).  Pressing `C-g`
  (abort) in the frame prompt's tab step, or pressing `M-b` (the bypass
  key) or `C-g` in an existing target's dispatch prompt, restores the
  original frame, tab, and window before returning nil or re-signaling
  `quit`.

### Target annotations across prompts

Across the placement path (frame, tab, then window), all three prompts
share `(current)`, `(reuse)`, and `(current, reuse)` (when both apply),
styled with `disbuf-pivot-annotation`, to identify the active target and
any target that already matches the buffer without hiding candidates,
altering eligibility or splittability, or overriding preselection or the
dispatch prompt default.

| Prompt | Annotation | Location | `(current)` trigger | `(reuse)` trigger | Prompt-only values |
|---|---|---|---|---|---|
| Frame prompt | **frame candidate annotation** | Appended to each offered frame prompt candidate | Selected frame | Frame displays the buffer in any window or tab | None |
| Tab prompt | **state column of a tab candidate annotation** | State column of each tab candidate (after `[N]` in `disbuf-pivot-tab-bar-index` on active tabs) | Selected frame's active tab | Offered tab at the pivot displays the buffer (omitted outside the pivot) | `(closed)` (`disbuf-pivot-tab-bar-closed`), `(new)` (`disbuf-pivot-tab-bar-new`) |
| Dispatch prompt | **window label annotation** | Windows group only, after each window label and buffer name (overlays show `[KEY]` only) | Selected window in the window label scope | Window in the window label scope displays the buffer directly, matches a non-nil `reuse-indirect` entry, or is matched by `display-buffer-reuse-mode-window` | None |

- **Why `(closed)` and `(new)` are tab-only**: only the tab prompt
  offers tab history candidates (`(closed)`, relative to the tab prompt
  scope) or adds a caller's non-existing, non-history `tab-name` as a
  candidate (`(new)`).  The frame prompt offers live visible top-level
  frames only (no frame history; a new or empty name makes a new frame,
  and any `name` in `pop-up-frame-parameters` appears in the prompt
  string rather than as a candidate), and the dispatch prompt labels
  live windows in the window label scope only (new windows are made by
  split actions).
- **Why window ineligibility reasons remain outside window label
  annotations**: the frame prompt omits non-visible frames, child
  frames, minibuffer-only frames, and (for tab or frame actions) frames
  rejected by `frame-predicate` from its candidate list (and the tab
  prompt omits child frames and minibuffer-only frames), whereas the
  dispatch prompt labels every window in the window label scope
  (including side windows, windows dedicated to another buffer — which
  remain splittable — and the selected window excluded by
  `disbuf-pivot-other-window-prefix`).
  `disbuf-pivot-active-key-overlay` and
  `disbuf-pivot-inactive-key-overlay` on the overlays and
  `disbuf-pivot-active-key` and `disbuf-pivot-inactive-key` in the
  Windows group already show eligibility (or splittability during
  split-target selection), and pressing an ineligible window label
  reports the exact reason in the echo area while keeping the dispatch
  prompt open (section 2).  Omitting `(side)`, `(dedicated)`,
  `(excluded)`, and `(previous)` keeps the Windows group compact and
  avoids duplicating those faces, echo-area feedback, `Default [SPC]:`,
  and header info.

## 7. Package prefix commands

`disbuf-pivot-prefix-mode` remaps the four built-in prefix commands via
its keymap (no advice on `display-buffer`).  A package prefix command
is explicit **user intent**, taking precedence over the caller's
ACTION; the caller's ACTION is never the dispatch prompt default.

| Prefix | Frame prompt | Tab prompt | Dispatch prompt | Dispatch prompt default (section 5) |
|---|---|---|---|---|
| `same-window` | No | No | Only if selected window cannot display | "Split fair" if 0 eligible & ≥1 splittable, else `(None)` (no prompt when selected window is displayable) |
| `other-window` | No | No | Yes (selected window ineligible, still splittable) | First eligible window displaying buffer in window label scope `(reuse)`, else sole eligible window `(other window)`, else `(None)` if ≥2 eligible, else "Split fair" if 0 eligible & ≥1 splittable, else `(None)` |
| `other-tab` | No | Yes (selected frame scope; preselects first non-current `(reuse)` tab, else none) | Existing tab: yes; new tab: no (`'tab`) | First displayable window displaying buffer in tab `(reuse)`, else tab's displayable selected window `(selected window)`, else "Split fair" if 0 eligible & ≥1 splittable, else `(None)` |
| `other-frame` | Yes (all live visible top-level frames, ignoring `frame-predicate`; preselects first non-current `(reuse)` frame, else none) | Existing frame when `tab-bar-mode` or >1 tab (chosen frame scope; preselects `(current, reuse)`, else other `(reuse)`, else `(current)`); new frame: no | Existing tab: yes; new tab or frame: no (`'tab`/`'frame`) | First displayable window displaying buffer in tab `(reuse)`, else tab's displayable selected window `(selected window)`, else "Split fair" if 0 eligible & ≥1 splittable, else `(None)` |

- **Shared rules for all four package prefix commands**:
  - Dispatch prompt menu headers keep the same five header info parts as
    prompts from the package's `display-buffer-alist` entry (showing the
    buffer in `Caller buffer:` and summarizing the caller's ACTION in
    `Caller intent:`).
  - `[M-c] Use caller intent` always remains visible with
    `disbuf-pivot-inactive-key`; pressing `M-c` reports the rationale in
    the echo area and keeps the dispatch prompt open.
  - Pressing `M-b` (the bypass key, nil choice) inside a package prefix
    command's dispatch prompt skips the package's `display-buffer-alist`
    entry for that single `display-buffer` call, so Emacs runs its
    remaining combined function list without opening a second pivot
    prompt.
  - Selection after a dispatch prompt follows
    `disbuf-pivot-action-select` (new tab and new frame targets leave
    selection to the caller).
- **`disbuf-pivot-same-window-prefix`**: displays directly in the
  selected window without prompting when it is displayable (ignoring
  `disbuf-pivot-same-window`, including during `executing-kbd-macro` and
  `noninteractive`, where no prompt is needed, matching Emacs's
  `same-window-prefix`).  When the selected window is undisplayable,
  opens the dispatch prompt with `Fact: selected window cannot display`
  and section 5's dispatch prompt default ("Split fair" when zero
  eligible and at least one splittable window exist, else
  `Default [SPC]: (None)`) — or returns nil in a cannot-prompt context.
- **`disbuf-pivot-other-window-prefix`**: no automatic split; scoped
  strictly to the current window label scope (ignoring cross-frame
  `reusable-frames`); marks the selected window ineligible while keeping
  it splittable; `Default [SPC]:` is the first eligible window
  displaying the buffer in the window label scope `(reuse)`, else the
  sole eligible window `(other window)` when exactly 1 eligible window
  exists, else `Default [SPC]: (None)` when 2 or more eligible windows
  exist, else "Split fair" when zero eligible and at least one
  splittable window exist, else `Default [SPC]: (None)` (section 5).
- **`disbuf-pivot-other-tab-prefix` / `disbuf-pivot-other-frame-prefix`**:
  neither reads `disbuf-pivot-tab-prompt-scope`; both show caller buffer
  info in their tab prompts and frame prompts under
  `disbuf-pivot-tab-frame-buffer-info` (section 6).
  `disbuf-pivot-other-tab-prefix` remains scoped to the selected frame
  (ignoring cross-frame `reusable-frames`), marks any offered tab
  displaying the buffer with `(reuse)`, and preselects the first
  non-current `(reuse)` tab if any (else none).
  `disbuf-pivot-other-frame-prefix` ignores `frame-predicate`, shows
  frame candidate annotations (`(current)` / `(reuse)`), and preselects
  the first non-current `(reuse)` frame if any (else none).  Both
  restore the original frame, tab, and window on `M-b` and `C-g`.
- **Emacs 31.1 `display-buffer-override-next-command` quirk
  (`window.el.gz:9751`)**: Emacs's `display-buffer-override-next-command`
  unconditionally calls `(window--display-buffer buffer window type
  alist)` with the *original unmodified `alist`* after `pre-function`
  returns.  Calling `window--display-buffer` inside `pre-function`
  causes `body-function` to run twice, mutates `(car quit-restore)` to
  `'same`, re-applies window-setting entries toggled off in the dispatch
  prompt, and converts `'fail` into `nil`.  Package prefix commands
  therefore use a dedicated one-shot `display-buffer-overriding-action`
  wrapper (preserving minibuffer-depth checks,
  `switch-to-buffer-obey-display-actions`, mouse-event handling,
  `prefix-command-echo-keystrokes-functions` with
  `prefix-command-update` on arm and disarm, `C-u` / `digit-argument`
  preservation via `(eq this-command command)` with a one-shot fallback
  when `this-command` is nil, clean disarm of an already-armed package
  prefix command before arming another, and remaining armed during
  incidental displays from deeper minibuffers, timers, process filters
  and sentinels, in-flight tab or frame transitions, or recursive
  display) that owns the single
  `window--display-buffer` call and guards nested displays during tab or
  frame creation.
- **Child frames**: top-level frames never redirect to another window.
  When a package prefix command is invoked from a child frame, it
  follows `frame-parent` up to the top-level frame (without
  `with-selected-window`, so chosen-window selection persists):
  `disbuf-pivot-same-window-prefix` uses that top-level frame's most
  recently used displayable window (including during
  `executing-kbd-macro` and `noninteractive`, or opens the dispatch
  prompt on that top-level frame if none is displayable);
  `disbuf-pivot-other-window-prefix` runs the dispatch prompt on that
  top-level frame with all displayable windows eligible; and
  `disbuf-pivot-other-tab-prefix` / `disbuf-pivot-other-frame-prefix`
  run from that top-level frame.  If any redirected package prefix
  command ends in `M-b`, `C-g` (at an initial prompt or a later step),
  or a cannot-prompt nil return, restore the original child frame before
  returning nil or re-signaling `quit`.  Keeping vs. removing
  child-frame redirection in the future remains noted in `TODO.md`.
  Child frames are never frame prompt targets.

## 8. Options, defaults, and faces

### Options

| Symbol | Default | Values / Role |
|---|---|---|
| `disbuf-pivot-reuse` | `auto` | `auto`, `ask`, `(auto . CONDITIONS)`, or `(ask . CONDITIONS)` (see shared four-value rule below).  Applies when a matching reusable window is found by explicit `display-buffer-reuse-window` / `display-buffer-reuse-mode-window` callers, the regulated `display-buffer-reuse-window` step in `disbuf-pivot-action-functions`, or the `display-buffer-in-previous-window` fallback; when asking, the dispatch prompt default is the preferred reusable window `(reuse)` (`"Reuse in frame \"NAME\""` on another frame, or `"Reuse window \"<buf>\""` when on the selected frame yet ineligible).  Does not apply to package prefix commands |
| `disbuf-pivot-same-window` | `auto` | `auto`, `ask`, `(auto . CONDITIONS)`, or `(ask . CONDITIONS)` (see shared four-value rule below).  Applies when the selected window is displayable and `inhibit-same-window` is nil for explicit `display-buffer-same-window` callers (when asking, the dispatch prompt default is the selected window `(same window)`) and the regulated `display-buffer-same-window` step in `disbuf-pivot-action-functions` (when asking, the dispatch prompt default is the selected window `(selected window)`).  For explicit `display-buffer-same-window` with `inhibit-same-window` nil on a live non-dedicated side window, the package returns nil (Respect) without consulting this option (dedicated side windows remain undisplayable and open the dispatch prompt).  `disbuf-pivot-same-window-prefix` remains unprompted when the selected window is displayable, and `disbuf-pivot-same-window-conflict` continues to govern same-window conflicts (`inhibit-same-window` non-nil) |
| `disbuf-pivot-same-window-conflict` | `ask` | `ask` or `same-window`; applies when caller requests same window with non-nil `inhibit-same-window` (when prompting, `Default [SPC]: (None)` across all subcases; section 5) |
| `disbuf-pivot-action-functions` | `(display-buffer-reuse-window display-buffer-same-window disbuf-pivot-action-choose-window)` | Action functions tried in order for no-preference calls (no automatic split); only `display-buffer-reuse-window` and `display-buffer-same-window` run through regulated handlers (honoring `disbuf-pivot-reuse` and `disbuf-pivot-same-window`), `disbuf-pivot-action-choose-window` opens the dispatch prompt, any other added action function is called directly as a display primitive via `funcall`, `M-b` exits the entire list and returns `nil`, and an exhausted or `nil` list returns `nil` to `display-buffer` (section 3) |
| `disbuf-pivot-header-info` | `t` | Controls header info: `t` (all five parts), `nil` (hide header info), or subset list of `caller-buffer`, `caller-intent`, `source-entries`, `placement-path`, `window-facts`; `Default [SPC]:` is always shown (`Default [SPC]: (None)` when none applies) |
| `disbuf-pivot-tab-frame-buffer-info` | `t` | Controls caller buffer info in tab prompts and frame prompts at the pivot (no effect outside the pivot): `t` (both quoted buffer name and exact `major-mode` symbol in literal square brackets as `"<name>" [<major-mode>]`), `nil` (neither), or Customize `set` subset of `(name mode)` (`(name)` shows `"<name>"`, `(mode)` shows `[<major-mode>]`, `(name mode)` shows `"<name>" [<major-mode>]`) |
| `disbuf-pivot-exclude-conditions` | `nil` | List of `buffer-match-p` conditions (regexp, `derived-mode`, `major-mode`, `category`, `this-command`, predicate, `not`/`and`/`or`); `dp-action-control-p` passes `action` as the third argument to `buffer-match-p` so `(category . SYMBOL)` matches (`subr.el.gz:8016`); matching buffers return nil |
| `disbuf-pivot-action-select` | `auto` | `auto` (honor caller/`post-command-select-window`), `t` (select chosen), `nil` (restore previous window at command end); applies to all dispatch prompts across both `disbuf-pivot-action-mode` and `disbuf-pivot-prefix-mode` |
| `disbuf-pivot-tab-prompt-scope` | `nil` | `nil`, `t`, `visible`, or `0`; default tab prompt scope **outside the pivot only** |
| `disbuf-pivot-tab-bar-show-extra-states` | `nil` | Controls tab annotation columns: `nil` (`state` only), `t` (`state`, `windows`, `group`, `buffers`), or subset list of `state`, `frame`, `windows`, `group`, `buffers`; `frame` always appears when >1 frame, and `buffers` always appears for candidates on another frame |
| `disbuf-pivot-window-keys` | `'(?1 ?2 ?3 ?4 ?5 ?6 ?7 ?8 ?9)` | List of key characters for window labels (digits `1`–`9` by default; Customize presets for digits or QWERTY home row, or any explicit list; uniform fixed-width multi-key overflow) |
| `disbuf-pivot-split-actions` | `b` / `r` / `f` alist | Alist of split actions (defaults: `?b` Split below, `?r` Split right, `?f` Split fair) |
| `disbuf-pivot-menu-min-column-width` | `20` | Minimum column width for dispatch prompt menu groups; drives 3/2/1-column layout, logical wrapping, and small-frame echo-area fallback |
| `disbuf-pivot-menu-min-height` | `5` | Minimum height for the dispatch prompt menu window; taller menus scroll via other-window scroll commands, shorter space falls back to echo area |

`disbuf-pivot-reuse` and `disbuf-pivot-same-window` share the same four
values: `auto` (display without prompting), `ask` (show the dispatch
prompt), `(auto . CONDITIONS)` (display without prompting when the
buffer matches any condition in `CONDITIONS`, and show the dispatch
prompt otherwise), and `(ask . CONDITIONS)` (show the dispatch prompt
when the buffer matches any condition in `CONDITIONS`, and display
without prompting otherwise).  `CONDITIONS` is a list of
`buffer-match-p` conditions evaluated with the caller's ACTION as the
third argument so `(category . SYMBOL)` matches (`subr.el.gz:8016`).

`SPC` is the fixed default key and `C-g` always aborts (`quit`); there
is no option to change either.

### Faces

Package faces follow three rules:

- **Package faces vs. built-in faces**: package `defface` definitions
  style dispatch prompt keys, frame candidate annotations, tab candidate
  annotations, and window label annotations; the remaining text in the
  dispatch prompt menu (the titles of the three dispatch prompt menu
  groups, the split-target selection header, `"Default "` and `": "` in
  `Default [SPC]:`, subgroup titles in the dispatch action group,
  `(None)`, and header info) uses built-in Emacs faces (`bold`,
  `italic`, `shadow`, and the default face).
- **One face per shared role**: a role shared across prompts uses one
  face instead of reusing a `disbuf-pivot-tab-bar-*` face.
  `disbuf-pivot-annotation` is defined in
  `disbuf-pivot-window-utility.el` (`:group 'disbuf-pivot`), and
  `disbuf-pivot-tab-bar.el` requires `dp-window-utility` to use it.
- **No `-face` suffix**: all 12 package face names omit the `-face`
  suffix.

| Face | Default | Group / File | Role |
|---|---|---|---|
| `disbuf-pivot-active-key` | `:inherit (bold font-lock-keyword-face)` | `disbuf-pivot` (`disbuf-pivot-window-utility.el`) | Active dispatch prompt keys in the dispatch prompt menu and echo-area prompt (eligible window labels, splittable windows during split-target selection, inner `SPC` and the listed key of an executable dispatch prompt default, executable dispatch actions, the bypass key, window-setting toggles, and the window-settings group toggle) |
| `disbuf-pivot-inactive-key` | `:inherit shadow` | `disbuf-pivot` (`disbuf-pivot-window-utility.el`) | Inactive dispatch prompt keys in the dispatch prompt menu and echo-area prompt (ineligible window labels, unsplittable windows during split-target selection, `[SPC]` when no executable dispatch prompt default applies, and unexecutable `"Use caller intent"`) |
| `disbuf-pivot-active-key-overlay` | `:inherit disbuf-pivot-active-key` | `disbuf-pivot` (`disbuf-pivot-window-utility.el`) | Active window label overlays drawn on windows (eligible windows, or splittable windows during split-target selection) |
| `disbuf-pivot-inactive-key-overlay` | `:inherit disbuf-pivot-inactive-key` | `disbuf-pivot` (`disbuf-pivot-window-utility.el`) | Inactive window label overlays drawn on windows (ineligible windows, or unsplittable windows during split-target selection) |
| `disbuf-pivot-annotation` | `:inherit font-lock-type-face` | `disbuf-pivot` (`disbuf-pivot-window-utility.el`) | Shared `(current)`, `(reuse)`, and `(current, reuse)` across frame candidate annotations, the state column of a tab candidate annotation, and window label annotations |
| `disbuf-pivot-tab-bar-index` | `:inherit font-lock-type-face` | `disbuf-pivot-tab-bar` (`disbuf-pivot-tab-bar.el`) | `[N]` (1-based tab index only) in the state column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-closed` | `:inherit shadow` | `disbuf-pivot-tab-bar` (`disbuf-pivot-tab-bar.el`) | `(closed)` in the state column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-frame` | `:inherit font-lock-builtin-face` | `disbuf-pivot-tab-bar` (`disbuf-pivot-tab-bar.el`) | Frame column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-new` | `:inherit font-lock-keyword-face` | `disbuf-pivot-tab-bar` (`disbuf-pivot-tab-bar.el`) | `(new)` in the state column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-buffer` | `:inherit font-lock-doc-face` | `disbuf-pivot-tab-bar` (`disbuf-pivot-tab-bar.el`) | Buffer column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-window` | `:inherit font-lock-constant-face` | `disbuf-pivot-tab-bar` (`disbuf-pivot-tab-bar.el`) | Window count column of a tab candidate annotation |
| `disbuf-pivot-tab-bar-group` | `:inherit font-lock-comment-face` | `disbuf-pivot-tab-bar` (`disbuf-pivot-tab-bar.el`) | Group column of a tab candidate annotation |

## 9. Action function and action alist reference

### Action functions (all 19 Emacs 31.1 action functions)

`Regulate` means the package handles the display under sections 3–6;
`Respect` means return nil so later functions in Emacs's combined
function list run.  Window-setting entries are shared by every action
function.

| Action function | Effect phrase | Treatment | Relevant alists & Emacs 31.1 notes |
|---|---|---|---|
| `display-buffer-same-window` | `"same window"` | Regulate (Respect on live non-dedicated side window when `inhibit-same-window` is nil) | `inhibit-same-window`.  Emacs rejects any `window-dedicated-p` window (including dedicated-to-self) and accepts non-dedicated side windows (`window.el.gz:8489`).  Return nil (Respect, no prompt) without consulting `disbuf-pivot-same-window` when `inhibit-same-window` is nil and the selected window is a live non-dedicated side window (dedicated side windows remain undisplayable and open the dispatch prompt); for a displayable selected window, use `window--display-buffer` directly and mark `[M-c]` inactive (`"selected window is dedicated"`) when `disbuf-pivot-same-window` asks on a dedicated-to-self selected window with no runnable function in the caller's fallback chain. |
| `display-buffer-reuse-window` | `"reuse"` | Regulate (reuse-first caller function list) | `inhibit-same-window`, `reusable-frames`, `inhibit-switch-frame`, `reuse-indirect` (including `'buffer` no-swap, `window.el.gz:8612`), fallback via `window--pop-up-frames` / `display-buffer-reuse-frames`. |
| `display-buffer-reuse-mode-window` | `"reuse"` | Regulate (reuse-first caller function list) | `mode` (defaults to `buffer`'s `major-mode` when omitted, 4-tier same/derived × same/other-frame priority, `window.el.gz:8621`), `inhibit-same-window`, `reusable-frames`, `inhibit-switch-frame`.  Candidate predicate matches Emacs 31.1's `(or (not (window-dedicated-p win)) (eq buffer (window-buffer win)))` (`window.el.gz:8673-8674`) rather than excluding `window-side`: dedicated side windows showing another buffer remain protected, while a same-buffer or non-dedicated side window is governed by `disbuf-pivot-reuse` (`auto` unprompted; `ask` with `Default [SPC]: [M-c] Reuse window "<buf>"` on the selected frame, or `Default [SPC]: [M-c] Reuse in frame "NAME"` on another frame). |
| `display-buffer-pop-up-window` | `"new window"` | Regulate | `inhibit-switch-frame`; all displayable windows remain eligible in dispatch prompt. |
| `display-buffer-in-previous-window` | `"previous window X"` / `"a window that previously showed the buffer"` | Regulate | `previous-window` (may be a bound variable symbol, `window.el.gz:9180`), `inhibit-same-window`, `reusable-frames`. |
| `display-buffer-use-some-window` | `"some window"` | Regulate | `some-window`, `lru-frames`, `lru-time`, `window-min-width`, `window-min-height`, `inhibit-same-window`, `inhibit-switch-frame`. |
| `display-buffer-use-least-recent-window` | `"a recently unused window"` | Regulate | `reusable-frames`, `inhibit-switch-frame`, `lru-frames`, `lru-time`, `window-min-width`, `window-min-height`; forces `inhibit-same-window` internally (`window.el.gz:9323`); user can still choose selected window explicitly. |
| `display-buffer-in-direction` | `"direction X"` | Regulate | `direction`, `window`.  Appends default `window-height` / `preserve-size` when absent (`window.el.gz:8985`); shadowing with `(KEY . nil)` blocks it. |
| `display-buffer-below-selected` | `"below the selected window"` | Regulate | `window-min-height` (hard integer check). |
| `display-buffer-at-bottom` | `"at the bottom of the frame"` | Regulate | None specific. |
| `display-buffer-full-frame` | `"full frame, other windows will be deleted"` | Regulate | Delegates to reuse, same-window, pop-up-window, use-some-window (`window.el.gz:8509`); their entries apply.  Nil/error of `display-buffer-full-frame` follows caller's ACTION. |
| `display-buffer-pop-up-frame` | `"new frame"` | Regulate (new frame) | `pop-up-frame-parameters`, `inhibit-switch-frame`.  New frame is top-level unless `pop-up-frame-parameters` sets `parent-frame`. |
| `display-buffer-use-some-frame` | `"existing frame X"` | Regulate (existing frame) | `frame-predicate`, `inhibit-same-window`, `inhibit-switch-frame`. |
| `display-buffer-in-tab` | `"existing tab X"` / `"new tab"` | Regulate (existing/new tab) | `reusable-frames` (nil = no search), `ignore-current-tab`, `tab-name`, `tab-group`.  Returns nil for existing `tab-name` not showing buffer (`tab-bar.el.gz:2995`). |
| `display-buffer-in-new-tab` | `"new tab"` | Regulate (new tab) | `tab-name`, `tab-group`. |
| `display-buffer-no-window` | `"no window"` | Regulate | `allow-no-window` (returns `fail` when non-nil, else nil). |
| `display-buffer-in-child-frame` | `"child frame"` | Respect | `child-frame-parameters` (reads `parent-frame` inside it, not top-level, `window.el.gz:8807`), `inhibit-switch-frame`. |
| `display-buffer-in-side-window` | `"side window"` | Respect | `side` (default `bottom`), `slot` (default `0`); adds `(dedicated . side)` unless `dedicated` already set (`window.el.gz:1120-1122`). |
| `display-buffer-in-atom-window` | `"atom window"` | Respect (deferred) | `window` (default selected window), `side` (default `below`, `window.el.gz:692`). |

### Action alist entries

The package passes the combined action alist to the display primitive
without silently dropping entries.  Only `inhibit-same-window` (when
the user chooses the selected window) and active window-setting toggles
(shadowing with `(KEY . nil)`) modify the local alist.

**Selection entries** (used during prompt; not applied to the chosen
window afterward):

| Entry | Treatment |
|---|---|
| `inhibit-same-window` | Shown in header info (caller intent info or source-labeled entries); triggers dispatch prompt (or conflict policy); selected window remains eligible and choosing it binds entry to nil for the display call |
| `previous-window` | Dereference if bound symbol; highlight as preferred candidate when displayable |
| `mode` | Honor in `display-buffer-reuse-mode-window` (default: `buffer`'s `major-mode`) |
| `frame-predicate` | Filter frame prompt candidates for `display-buffer-use-some-frame` and `display-buffer-pop-up-frame` / `pop-up-frames` (ignored by `disbuf-pivot-other-frame-prefix`) |
| `reusable-frames` | Scope reuse search and `display-buffer-in-tab` reusable tab candidates (note tab nil difference; ignored by all four package prefix commands; non-default values appear in caller intent info or source-labeled entries when read under the package's `display-buffer-alist` entry as `"search all frames"`, `"search visible frames"`, `"search current terminal"`, or `"search frame \"NAME\""`) |
| `window-min-width`, `window-min-height` | Honor as constraints/soft preferences (`'full-width`/`'full-height` supported in LRU matching; integer height checked in `display-buffer-below-selected`) |
| `some-window`, `lru-frames`, `lru-time` | Forward to `display-buffer-use-some-window` / `display-buffer-use-least-recent-window` when called; ignore when the user chooses a window manually |
| `reuse-indirect` | Pass to `display-buffer-reuse-window` / `get-buffer-window-list` (preserving `'buffer` no-swap semantics) |
| `pop-up-frames` | Resolve via `window--pop-up-frames` for frame intent and reuse fallback |
| `allow-no-window` | Permits `fail` outcome (and `"Leave undisplayed"` in Other group) |

**Entries that name a place:**

| Entry | Treatment |
|---|---|
| `tab-name`, `tab-group`, `ignore-current-tab` | Honor in tab prompt; evaluate function-valued `tab-name`/`tab-group` once |
| `direction`, `window` | Honor in `display-buffer-in-direction` |
| `side`, `slot` | Side-window placement (Respect) |
| `child-frame-parameters` | Child-frame placement (Respect; includes nested `parent-frame`) |
| `pop-up-frame-parameters` | Honor when making a new frame |

**Window-setting entries** (listed in this fixed order in caller intent
info and the window-settings group; toggleable via `M-1`..`M-6` and
`M-0`):

| Key | Entry | Effect phrase | Applicability | Notes & Emacs 31.1 caveats |
|---|---|---|---|---|
| `M-1` | `dedicated` | `"dedicated"` | `"new windows only"` | Applied by `window--display-buffer`: reused normal window is not dedicated; window already dedicated to *this* buffer keeps its flag; window dedicated to *this* buffer but not showing it resets before display; new window receives value. |
| `M-2` | `window-parameters` | `"window parameters"` | `"any chosen window"` | Applied to any chosen window via `set-window-parameter`. |
| `M-3` | `preserve-size` | `"preserve width"`, `"preserve height"`, or `"preserve size"` | `"new windows only"` | Applied by Emacs only to a new window on an existing frame (`type = 'window`), after height/width; reused windows, new frames, and new tabs are excluded (`window.el.gz:7927-7930`). |
| `M-4` | `window-height` | `"an N-line window"`, `"N% of the frame high"`, `"a window with an N-line body"`, or function symbol | `"new windows only"` | Applied only when window never showed another buffer (`type = 'window` or matching `quit-restore`). |
| `M-5` | `window-width` | `"an N-column window"`, `"N% of the frame wide"`, `"an N-column body"`, or function symbol | `"new windows only"` | Same applicability as `window-height`. |
| `M-6` | `window-size` | `"a new frame N columns by M lines"`, `"a new frame with an N by M body"`, or function symbol | `"new frame"` | Applied only when `type = 'frame`.  Tiling window managers or text terminals may ignore frame resize requests. |

**Other entries** (kept untouched in the alist forwarded to Emacs; toggles do not modify them, and none bypasses regulation):

| Entry | Treatment |
|---|---|
| `body-function` | Called by `window--display-buffer` after display and before size entries.  Not a window-setting entry; omitted from header info; errors follow failure after the choice rules (section 10). |
| `post-command-select-window` | Honored when `disbuf-pivot-action-select` is `auto`. |
| `bump-use-time` | Handled by `window--display-buffer`. |
| `inhibit-switch-frame` | Honored for frame raising and focus. |
| `category` | Tag only (no placement effect); matched via `(buffer-match-p cond buffer action)` in `disbuf-pivot-exclude-conditions`, `disbuf-pivot-reuse`, and `disbuf-pivot-same-window` (`subr.el.gz:8016`, reads caller's `ACTION` only) and shown in caller intent info as `Caller intent (<category>): ...`. |

## 10. Contexts, reentrancy, and failure handling

- **Cannot-prompt contexts**: batch (`noninteractive`), active
  minibuffer (`(active-minibuffer-window)`), timer, process filter or
  sentinel, keyboard macro (`executing-kbd-macro`), in-flight tab or
  frame transitions (`tab-bar-new-tab-to`, `tab-bar-select-tab`,
  `tab-bar-close-tab`, `tab-bar-close-other-tabs`,
  `tab-bar-undo-close-tab`, `make-frame`, and `delete-frame`), or
  recursive display (during tab or frame creation, consult tab reader
  preview, or an open dispatch prompt).  The package cannot prompt
  during in-flight tab or frame transitions because Emacs runs
  intermediate display calls and hooks before finishing the state update
  (for example, `tab-bar-new-tab-to` calls `delete-other-windows` at
  `tab-bar.el.gz:2088` and `switch-to-buffer` at `tab-bar.el.gz:2107`
  before saving `from-tab` at `tab-bar.el.gz:2109-2110` and inserting
  the new tab at `tab-bar.el.gz:2128`, so aborting with `C-g` loses the
  previous tab's window configuration).  In all of these, none of the
  dispatch prompt, tab prompt, or frame prompt runs and the action
  returns nil (except `disbuf-pivot-same-window-prefix`, which still
  displays without prompting in a displayable selected window during
  `executing-kbd-macro` and `noninteractive`).
- **Daemon or text terminal**: standard prompt rules apply.
- **Safe `dp-action--action` reentrancy**: because `display-buffer`
  calls `display-buffer-assq-regexp` *before* running
  `display-buffer-overriding-action`, a nested `display-buffer` inside
  `display-buffer-overriding-action` must not clobber an outer call's
  recorded caller's ACTION.  Record the caller's ACTION keyed/paired per
  call (or guard recursively) rather than overwriting one bare global
  variable.
- **Failure after the choice**:
  - Chosen window is dead: show the dispatch prompt again.
  - Chosen window's frame or tab is gone: prompt again with the frame
    prompt or tab prompt.
  - Split action fails: show error message and show the dispatch prompt
    again.
  - Called display primitive returns nil: report with `message` and
    return `fail` (do not fall through to the caller's fallback chain
    while the prompt can run).  Note: if `pop-to-buffer` receives nil
    from `display-buffer` (from `fail`), Emacs sets the buffer current
    silently (`window.el.gz:9413`).
  - Called display primitive or `body-function` signals an error:
    propagate or re-signal it.
- **Abort vs. nil choice**:
  - `C-g` (`quit`): aborts the display; no later functions in Emacs's
    combined function list run.  When `C-g` occurs in the frame prompt's
    tab step, in an existing tab or frame target's dispatch prompt, or
    in a package prefix command redirected from a child frame, restore
    the original frame, tab, and window before re-signaling `quit`.
  - Nil choice (bypass key, `"Bypass pivot"`): returns nil without
    `C-g`; later functions in Emacs's combined function list run with
    the original combined action alist.  Inside a regulated handler or
    `disbuf-pivot-action-choose-window` called from
    `disbuf-pivot-action-functions`, a nil choice exits the entire
    `disbuf-pivot-action-functions` list and returns nil to
    `display-buffer`.  When a nil choice occurs in an existing tab or
    frame target's dispatch prompt or in a package prefix command
    redirected from a child frame, restore the original frame, tab, and
    window first.  Inside a package prefix command's dispatch prompt, a
    nil choice also skips the package's `display-buffer-alist` entry for
    that single `display-buffer` call.
  - Nil returns are reserved strictly for cannot-prompt contexts,
    excluded buffers, `Respect` / uncovered functions, nil choices, and
    an exhausted or `nil` `disbuf-pivot-action-functions` list
    (section 3).

## 11. Implementation checklist and test coverage

Implementation tasks (ordered by dependency):

1. **Core options, predicates & reentrancy**: add options/faces from
   section 8; implement per-buffer `displayable`, `eligible`, and
   `splittable` predicates (section 2); guard cannot-prompt contexts
   and safe `dp-action--action` recording (section 10); check
   `disbuf-pivot-exclude-conditions`.
2. **Own window-labeling, split facility & dispatch prompt**: build
   overlay labels, own split primitives + `disbuf-pivot-window-keys`
   (default digits `1`–`9` with uniform fixed-width overflow) /
   `disbuf-pivot-split-actions` (default `b`/`r`/`f`, zero `ace-window`
   coupling), direct `display-buffer-in-side-window` dispatch prompt
   menu (header, responsive logical-wrapped 3/2/1 groups governed by
   `disbuf-pivot-menu-min-column-width` and
   `disbuf-pivot-menu-min-height`, other-window scrolling without focus
   change, small-frame echo-area fallback with window labels,
   split-target read for >1 splittable windows, `M-1`..`M-6` +
   always-present `M-0` with `(KEY . nil)` shadowing), `C-g` abort, and
   `"Bypass pivot"` (`M-b`) nil choice; remove `aw-select`,
   `disbuf-pivot-mode-line-help`, and automatic split from the core
   (section 5).
3. **Effective-intent classifier & display dispatch**: implement
   reuse-first caller function list handling, non-list `ACTION` /
   dynamic `pop-up-frames` / `display-buffer-reuse-frames`, `TYPE`
   propagation (`'reuse`/`'window`/`'tab`/`'frame`),
   `inhibit-same-window` override and same-window conflict,
   `display-buffer-full-frame`, `reuse-indirect`, `mode` default, symbol
   `previous-window`, cross-frame reuse default, and `"Use caller
   intent"` under recursion guard (sections 3, 4, 9).
3b. **Pre-Milestone-4 dispatch prompt menu polish**: rename
   `disbuf-pivot-eligible-label` / `disbuf-pivot-ineligible-label` to
   `disbuf-pivot-active-key` / `disbuf-pivot-inactive-key`; always show
   `[M-c] Use caller intent` (dimmed with echo-area rationale when
   inactive); always show the window-settings group (`(None)` in
   `shadow` when empty); always show `Default:` (with parenthetical
   role/effect, or `Default: (None)` in `shadow`); add `placement-path`
   (`Path:`) to `disbuf-pivot-header-info`; and prefix window facts with
   `Fact: ` (section 5).
4. **Tab prompt scope & frame prompt**: add
   `disbuf-pivot-tab-prompt-scope`, `"Select or create tab"` /
   `"Select or create frame"` prompt strings with scope suffixes and
   caller intent, first-candidate preselection with empty `DEF` and
   `M-n` support, `(new)` / `(current)` / `(reuse)` markers in the state
   column of a tab candidate annotation, reusable tab candidates
   (honoring `ignore-current-tab` only for the tab prompt default),
   single-evaluation `tab-name`/`tab-group`,
   `(tab-bar-new-tab-choice t)` at the pivot, `tab-bar-show` enabling,
   widened `disbuf-pivot-tab-bar-show-extra-states` with
   `disbuf-pivot-tab-bar-frame-face` and `disbuf-pivot-tab-bar-new-face`
   plus automatic display of the frame column of a tab candidate
   annotation on multi-frame prompts and the buffer column on
   other-frame candidates, scope-relative `(closed)` tab history
   candidates, no out-of-frame / `(closed)` / `(new)` preview in the
   consult tab reader, and existing-vs-new target placement paths
   (section 6).
5. **Package prefix commands**: replace
   `display-buffer-override-next-command` double-display path with a
   dedicated one-shot `display-buffer-overriding-action` wrapper; wire
   all four package prefix commands to the dispatch prompt, tab prompt,
   and frame prompt with the four header info parts (including the
   `"display-buffer-alist"` source label when another
   `display-buffer-alist` entry matched), inactive `[M-c]`, single-call
   `M-b` bypass skipping the package's `display-buffer-alist` entry,
   `disbuf-pivot-same-window-prefix` unprompted display in
   `executing-kbd-macro` and `noninteractive` when displayable,
   per-prefix scope rules (`disbuf-pivot-other-window-prefix` in the
   window label scope, `disbuf-pivot-other-tab-prefix` in the selected
   frame, `disbuf-pivot-other-frame-prefix` ignoring `frame-predicate`),
   `C-g` and `M-b` restoration in the frame prompt's tab step, existing
   targets' dispatch prompts, and redirected child frames, child-frame
   `frame-parent` redirection without top-level redirection,
   `reusable-frames` header phrasing under the package's
   `display-buffer-alist` entry and quoted frame names, frame candidate
   annotations and `(reuse)` in the state column of a tab candidate
   annotation across every tab prompt at the pivot with section 6–7
   preselection rules, `disbuf-pivot-other-window-prefix-select` merged
   into `disbuf-pivot-action-select`, and legacy bridge removal
   (sections 4, 5, 6, 7, 9, 10).
5b. **Conditional reuse & same-window options, caller buffer info &
    `disbuf-pivot-action-functions` rules**: widen `disbuf-pivot-reuse`
    (default `auto`) from `auto` / `ask` to also accept
    `(auto . CONDITIONS)` and `(ask . CONDITIONS)` (with `CONDITIONS` a
    list of `buffer-match-p` conditions evaluated with the caller's
    ACTION as the third argument so `category` matches; when asking,
    dispatch prompt default is the preferred reusable window `(reuse)`,
    or `"Reuse in frame \"NAME\""` on another frame; does not apply to
    package prefix commands); add `disbuf-pivot-same-window` (default
    `auto`) accepting the same four values (`auto`, `ask`,
    `(auto . CONDITIONS)`, `(ask . CONDITIONS)`), governing both
    explicit `display-buffer-same-window` callers (when asking, dispatch
    prompt default is the selected window `(same window)`) and the
    regulated `display-buffer-same-window` step in
    `disbuf-pivot-action-functions` (when asking, dispatch prompt
    default is the selected window `(selected window)`), while
    `disbuf-pivot-same-window-prefix` remains unprompted when the
    selected window is displayable and
    `disbuf-pivot-same-window-conflict` continues to govern same-window
    conflicts; add `caller-buffer`
    (`Caller buffer: "<name>" [<major-mode>]`) as the first part of
    `disbuf-pivot-header-info` above `Caller intent:` across all
    dispatch prompts, renaming the caller intent header label from
    `Caller:` / `Caller (<category>):` to `Caller intent:` /
    `Caller intent (<category>):`; add `disbuf-pivot-tab-frame-buffer-info`
    (default `t`; `t`, `nil`, or a subset list of `(name mode)`) showing
    caller buffer info inside `(caller: ...)` with literal `[<major-mode>]`
    separated from caller intent by `; ` across tab prompts and frame
    prompts at the pivot (collapsing cleanly when absent; outside the
    pivot unchanged); quote the frame name in the tab prompt scope
    suffix consistently as `(frame "NAME")`; and verify the
    `disbuf-pivot-action-functions` customization rules (regulated
    `display-buffer-reuse-window` and `display-buffer-same-window`,
    `disbuf-pivot-action-choose-window`, direct `funcall` for other
    added action functions as unintercepted display primitives, `M-b`
    exiting the entire list to return `nil`, and returning `nil` when
    exhausted or `nil`) (sections 3, 4, 5, 6, 7, 8, 9, 10).
5c. **Window label annotations & faces**: append informational window
    label annotations (`(current)`, `(reuse)`, or `(current, reuse)`) in
    the Windows group of the dispatch prompt menu only (leaving each
    window's `[KEY]` overlay clean and omitting `(side)`, `(dedicated)`,
    `(excluded)`, and `(previous)` from the Windows group), marking the
    selected window with `(current)` (including when ineligible or
    inhibited) and any window in the window label scope displaying the
    buffer directly or matching a non-nil `reuse-indirect` entry
    (regardless of eligibility or `inhibit-same-window`) as well as any
    window in the scope matched by `display-buffer-reuse-mode-window`
    with `(reuse)`; add the shared face `disbuf-pivot-annotation`
    (`:inherit font-lock-type-face`, `:group 'disbuf-pivot`) in
    `disbuf-pivot-window-utility.el`, have `disbuf-pivot-tab-bar.el`
    require `dp-window-utility`, and style `(current)`, `(reuse)`, and
    `(current, reuse)` with `disbuf-pivot-annotation` across frame
    candidate annotations, the state column of a tab candidate
    annotation, and window label annotations; drop the `-face` suffix
    from all seven `disbuf-pivot-tab-bar-*` faces cleanly before
    `v0.2.0` (`disbuf-pivot-tab-bar-index`,
    `disbuf-pivot-tab-bar-closed`, `disbuf-pivot-tab-bar-frame`,
    `disbuf-pivot-tab-bar-new`, `disbuf-pivot-tab-bar-buffer`,
    `disbuf-pivot-tab-bar-window`, and `disbuf-pivot-tab-bar-group`),
    with `disbuf-pivot-tab-bar-index` styling `[N]` only in the state
    column of a tab candidate annotation (dropping `"state markers"`
    from its docstring); sync `CONTRIBUTING.md`'s internal dependency
    directions and `README.md`'s face names; and add Buttercup test
    coverage across dispatch prompts, tab prompts, and frame prompts
    (sections 5, 6, 8).
6. **Implementation fixes, tests, packaging & docs sync**: implement
   settled Milestone 6 behavioral fixes — quote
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
   windows under `disbuf-pivot-reuse`); add Buttercup coverage for every
   row and rule in sections 2–10 (including all 19 action functions,
   those four behavioral fixes, reuse-first caller function lists like
   `C-x 5 b`, non-list `ACTION t` / `'other-window`, dynamic
   `pop-up-frames`, splittable dedicated windows, `TYPE` propagation,
   `(KEY . nil)` toggle shadowing + local scope, interactive `M-0` with
   1 and ≥2 entries and `M-2`/`M-3`/`M-5`/`M-6` window-setting toggles,
   `post-command-select-window` vs. `disbuf-pivot-action-select`,
   cross-frame reuse, Milestone 5b `disbuf-pivot-same-window` and
   conditional `disbuf-pivot-reuse` / `disbuf-pivot-same-window` with
   `category`, `caller-buffer` header info,
   `disbuf-pivot-tab-frame-buffer-info`, quoted `(frame "NAME")` scope
   suffixes, custom `disbuf-pivot-action-functions`, Milestone 5c window
   label annotations and faces, cannot-prompt contexts, `C-g` abort vs.
   nil choice, and failure after the choice); extend
   `make check-consult` and CI to run the `disbuf-pivot-tab-bar-consult`
   Buttercup specs (`test-consult`, installing Eldev in CI's `consult`
   job, and testing `dp-tab-bar-consult--state` `'return`,
   `disbuf-pivot-tab-bar-consult-mode`,
   `disbuf-pivot-tab-bar-consult-purge-child-frames`, and
   `dp-tab-bar-consult--select-tab`); drop `ace-window` (and `avy`) from
   `Package-Requires`, `Makefile`, and CI; update `README.md` (including
   one compact inline dispatch prompt visual glance plus links to the
   diagrams in `docs/DESIGN_RULESET.md`), `CONTRIBUTING.md`, and
   `CHANGELOG.md`, and apply remaining terminology cleanups across `.el`
   and `test/` files.
