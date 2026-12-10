;;; disbuf-pivot.el --- Explicit buffer display management at the pivot  -*- lexical-binding: t; -*-

;; Author: IceAsteroid
;; URL: https://github.com/IceAsteroid/disbuf-pivot
;; Version: 0.2.0
;; Package-Requires: ((emacs "31.1"))
;; Keywords: convenience, windows
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; `disbuf-pivot' replaces an implicit `display-buffer' choice with an
;; explicit one.  `disbuf-pivot-action-mode' conses one
;; `display-buffer-alist' entry at the front of the list for every
;; non-excluded buffer an earlier entry does not take.  It classifies
;; the effective intent (all 19 Emacs 31.1 `display-buffer-*'
;; action functions, reuse-first caller function lists such as
;; `display-buffer--other-frame-action', non-list ACTION values, and
;; dynamic `pop-up-frames' / `display-buffer-reuse-frames'): fixed-place
;; and uncovered functions are respected (returning nil),
;; `display-buffer-no-window' with `allow-no-window' returns `fail', tab
;; and frame intents run the tab prompt or frame prompt, unprompted
;; display rules display directly with exact `window--display-buffer'
;; TYPE propagation, and all other regulated intents open the
;; synchronous dispatch prompt with header info, window labels, explicit
;; split actions, window-setting toggles, caller intent, and the bypass
;; key.
;;
;; Priority is list order: enable `disbuf-pivot-action-mode' first and
;; any pop-up window manager (such as `column-popup' or `popper') second
;; so its entry sits above this package's entry.

(require 'cl-lib)
(require 'subr-x)
(require 'tab-bar)
(require 'dp-window-utility)
(require 'dp-tab-bar)

;; Pacify the compiler for dynamic override during frame prompts.
(defvar marginalia-annotators)

;;; Code:

(defgroup disbuf-pivot nil
  "Explicit buffer display management at the pivot."
  :group 'windows
  :prefix "disbuf-pivot-")

(defgroup dp-action nil
  "Choose where to display a buffer at the pivot."
  :group 'disbuf-pivot
  :prefix "disbuf-pivot-action-")

(defcustom dp-reuse 'auto
  "How to handle a window that already displays the buffer.

`auto' reuses the matching window without prompting.

`ask' marks matching windows and shows the dispatch prompt with the
preferred reusable window as the dispatch prompt default (\"Reuse in
frame \\\"NAME\\\"\" when it is on another frame, or \"Reuse window
\\\"<buf>\\\"\" when it is on the selected frame yet ineligible).

`(auto . CONDITIONS)' reuses without prompting when the buffer matches
any condition in CONDITIONS, and shows the dispatch prompt otherwise.

`(ask . CONDITIONS)' shows the dispatch prompt when the buffer matches
any condition in CONDITIONS, and reuses without prompting otherwise.

CONDITIONS is a list of `buffer-match-p' conditions evaluated with the
caller's ACTION as the third argument so `(category . SYMBOL)' matches.

Applies when a matching reusable window is found by explicit
`display-buffer-reuse-window' or `display-buffer-reuse-mode-window'
callers, the regulated `display-buffer-reuse-window' step in
`disbuf-pivot-action-functions', or the
`display-buffer-in-previous-window' fallback when no previous window is
usable.  Does not apply to package prefix commands."
  :type '(choice
          (const :tag "Reuse automatically" auto)
          (const :tag "Ask with the dispatch prompt" ask)
          (cons :tag "Auto when matching conditions, else ask"
                (const :format "" auto)
                (repeat :tag "Conditions"
                        (choice (regexp :tag "Buffer name regexp")
                                (function :tag "Predicate function")
                                (sexp :tag "Condition expression"))))
          (cons :tag "Ask when matching conditions, else auto"
                (const :format "" ask)
                (repeat :tag "Conditions"
                        (choice (regexp :tag "Buffer name regexp")
                                (function :tag "Predicate function")
                                (sexp :tag "Condition expression")))))
  :group 'disbuf-pivot)

(defcustom dp-same-window 'auto
  "How to handle display in a displayable selected window.

`auto' displays in the selected window without prompting.

`ask' shows the dispatch prompt with the selected window as the dispatch
prompt default (`(same window)' for explicit
`display-buffer-same-window' callers, or `(selected window)' for the
regulated `display-buffer-same-window' step in
`disbuf-pivot-action-functions').

`(auto . CONDITIONS)' displays without prompting when the buffer matches
any condition in CONDITIONS, and shows the dispatch prompt otherwise.

`(ask . CONDITIONS)' shows the dispatch prompt when the buffer matches
any condition in CONDITIONS, and displays without prompting otherwise.

CONDITIONS is a list of `buffer-match-p' conditions evaluated with the
caller's ACTION as the third argument so `(category . SYMBOL)' matches.

Applies when the selected window is displayable and
`inhibit-same-window' is nil.  For explicit `display-buffer-same-window'
when `inhibit-same-window' is nil and the selected window is a live
non-dedicated side window, the package returns `nil' (Respect) without
consulting this option; dedicated side windows remain undisplayable and
open the dispatch prompt.  `disbuf-pivot-same-window-prefix' remains
unprompted when the selected window is displayable, and
`disbuf-pivot-same-window-conflict' continues to govern same-window
conflicts."
  :type '(choice
          (const :tag "Display automatically" auto)
          (const :tag "Ask with the dispatch prompt" ask)
          (cons :tag "Auto when matching conditions, else ask"
                (const :format "" auto)
                (repeat :tag "Conditions"
                        (choice (regexp :tag "Buffer name regexp")
                                (function :tag "Predicate function")
                                (sexp :tag "Condition expression"))))
          (cons :tag "Ask when matching conditions, else auto"
                (const :format "" ask)
                (repeat :tag "Conditions"
                        (choice (regexp :tag "Buffer name regexp")
                                (function :tag "Predicate function")
                                (sexp :tag "Condition expression")))))
  :group 'disbuf-pivot)

(defcustom dp-same-window-conflict 'ask
  "How to resolve a same-window request with `inhibit-same-window'.

`ask' reports the conflict and shows the dispatch prompt with no
dispatch prompt default.

`same-window' reports the conflict and displays in the selected window
with `inhibit-same-window' bound to `nil' when the selected window is
displayable (otherwise it shows the dispatch prompt with no dispatch
prompt default)."
  :type '(choice (const :tag "Ask with the dispatch prompt" ask)
                 (const :tag "Use the selected window" same-window))
  :group 'disbuf-pivot)

(defcustom dp-header-info t
  "Which parts of header info appear in the dispatch prompt menu header.

`t' shows all five parts (`caller-buffer', `caller-intent',
`source-entries', `placement-path', and `window-facts') whenever
non-empty.

`nil' hides all header info.

A list containing any subset of `caller-buffer', `caller-intent',
`source-entries', `placement-path', and `window-facts' shows only the
listed parts.

The dispatch prompt default is always shown (`Default [SPC]: ...', or
`Default [SPC]: (None)' when none applies), regardless of this option."
  :type '(choice (const :tag "Show all header info" t)
                 (const :tag "Hide header info" nil)
                 (set :tag "Selected parts"
                      (const :tag "Caller buffer info" caller-buffer)
                      (const :tag "Caller intent info" caller-intent)
                      (const :tag "Source-labeled entries" source-entries)
                      (const :tag "Placement path" placement-path)
                      (const :tag "Window facts" window-facts)))
  :group 'disbuf-pivot)

(defcustom dp-tab-frame-buffer-info t
  "Whether caller buffer info appears in tab prompts and frame prompts.
Applies at the pivot (tab prompts and frame prompts for tab or frame
intents, package prefix commands, and the frame prompt's tab step); has
no effect on tab prompts outside the pivot.

`t' shows both the quoted buffer name and exact `major-mode' symbol in
literal square brackets as \"<name>\" [<major-mode>].

`nil' hides caller buffer info in those prompts.

A list containing any subset of `name' and `mode' shows only the listed
parts (`(name)' shows \"<name>\", `(mode)' shows [<major-mode>], and
`(name mode)' shows \"<name>\" [<major-mode>])."
  :type '(choice (const :tag "Show buffer name and major mode" t)
                 (const :tag "Hide caller buffer info" nil)
                 (set :tag "Selected parts"
                      (const :tag "Buffer name" name)
                      (const :tag "Major mode" mode)))
  :group 'disbuf-pivot)

(defcustom dp-exclude-conditions nil
  "List of `buffer-match-p' conditions for excluded buffers.
A buffer matching any condition here is not regulated by the package's
`display-buffer-alist' entry: `disbuf-pivot-action-control-p' returns
`nil' so later `display-buffer-alist' entries and later functions in
Emacs's combined function list handle it instead.

Each element is any condition accepted by `buffer-match-p', including a
regexp, `(derived-mode . MODE)', `(major-mode . MODE)',
`(category . SYMBOL)', `(this-command . COMMAND)', a predicate
function, or a `not', `and', or `or' expression.  The caller's ACTION
is passed as the third argument to `buffer-match-p' so `category'
conditions match."
  :type '(repeat (choice (regexp :tag "Buffer name regexp")
                         (function :tag "Predicate function")
                         (sexp :tag "Condition expression")))
  :group 'disbuf-pivot)

(defcustom dp-action-select 'auto
  "Whether the package selects the chosen window after a dispatch prompt.
Applies to dispatch prompts under both `disbuf-pivot-action-mode' and
`disbuf-pivot-prefix-mode'.

`auto' honors the caller and `post-command-select-window':
`pop-to-buffer' selects the window it displays, and a caller that does
not select leaves the selected window unchanged.

`t' selects the chosen window after displaying the buffer.

`nil' restores the previously selected window at the end of the command,
the way `display-buffer' treats a `nil' `post-command-select-window'
entry."
  :type '(choice (const :tag "Let the caller decide" auto)
                 (const :tag "Always select" t)
                 (const :tag "Never select" nil))
  :group 'dp-action)

(defcustom dp-action-functions
  '(display-buffer-reuse-window
    display-buffer-same-window
    dp-action-choose-window)
  "The action functions tried in order for no-preference calls.
Accepts one action function or a list of action functions, each called
with the buffer and the combined action alist; the first non-nil result
decides the display.  Only `display-buffer-reuse-window' and
`display-buffer-same-window' run through the package's regulated
handlers (honoring `disbuf-pivot-reuse', `disbuf-pivot-same-window', and
the per-buffer displayable predicate regardless of list order);
`disbuf-pivot-action-choose-window' opens the dispatch prompt; any other
added action function is called directly as a display primitive via
`funcall'.

Pressing the bypass key (`M-b') inside a regulated handler or
`disbuf-pivot-action-choose-window' exits the entire list and returns
`nil' to `display-buffer'.  Dropping `disbuf-pivot-action-choose-window',
setting this option to `nil', or having every function return `nil' also
returns `nil' to `display-buffer'."
  :type '(choice (function :tag "One action function")
                 (repeat :tag "Action functions" function))
  :group 'dp-action)

(defconst dp-action--respect-functions
  '(display-buffer-in-side-window
    display-buffer-in-atom-window
    display-buffer-in-child-frame)
  "Action functions respected by returning `nil' without prompting.")

(defconst dp-action--tab-functions
  '(display-buffer-in-tab
    display-buffer-in-new-tab)
  "Action functions classified as tab intents.")

(defconst dp-action--frame-functions
  '(display-buffer-pop-up-frame
    display-buffer-use-some-frame)
  "Action functions classified as frame intents.")

(defconst dp-action--reuse-functions
  '(display-buffer-reuse-window
    display-buffer-reuse-mode-window)
  "Action functions leading a reuse-first caller function list.")

(defconst dp-action--relative-functions
  '(display-buffer-in-direction
    display-buffer-below-selected
    display-buffer-at-bottom)
  "Action functions classified as relative placement intents.")

(defconst dp-action--strategy-functions
  '(display-buffer-same-window
    display-buffer-reuse-window
    display-buffer-reuse-mode-window
    display-buffer-pop-up-window
    display-buffer-in-previous-window
    display-buffer-use-some-window
    display-buffer-use-least-recent-window
    display-buffer-full-frame)
  "Action functions classified as strategy intents.")

(defconst dp-action--covered-functions
  (append dp-action--respect-functions
          dp-action--tab-functions
          dp-action--frame-functions
          dp-action--relative-functions
          dp-action--strategy-functions
          '(display-buffer-no-window))
  "All 19 Emacs 31.1 action functions covered by `docs/DESIGN_RULESET.md'.")

(defvar dp-action--action nil
  "The ACTION argument of the `display-buffer' call being decided.
`disbuf-pivot-action--display' binds this dynamically from the active
`display-buffer' call frame on the stack so nested `display-buffer'
calls cannot clobber an outer call's ACTION.")

(defvar dp-action--extra-action nil
  "The synthesized `extra-action' of the active `display-buffer' call.
`disbuf-pivot-action--display' binds this dynamically alongside
`disbuf-pivot-action--action' from the same backtrace walk so
`disbuf-pivot-action--alist-entry-source' can distinguish `extra action'
entries from `display-buffer-base-action' in exact Emacs precedence.")

(defvar dp-action--user-action nil
  "The matching `display-buffer-alist' entry for a package prefix call.
Bound dynamically by package prefix commands so
`disbuf-pivot-action--alist-entry-source' can label entries from another
`display-buffer-alist' entry as \"display-buffer-alist\".")

(defvar dp-action--bypassed nil
  "Non-nil when the user pressed the bypass key (`M-b') in a dispatch prompt.
Bound dynamically by package prefix commands to distinguish a nil choice
from a cannot-prompt nil return.")

(defvar dp-action--bypass-call nil
  "Single-call bypass token `(BUFFER ALIST DEPTH)' from a prefix nil choice.
When set, the matching `disbuf-pivot-action--display' invocation in that
same `display-buffer' call clears it and returns `nil' without opening a
second pivot prompt.")

(defvar dp-action--prefix-kind nil
  "Kind of active package prefix command, or `nil' outside one.
One of `same-window', `other-window', `other-tab', `other-frame', or
`nil'.")

(defvar dp-action--prefix-orig-window nil
  "Original window before child-frame redirection in a package prefix command.")

(defvar dp-action--in-run nil
  "Catch tag bound while `disbuf-pivot-action--run' loops over functions.
Allows a nil choice (`M-b', the bypass key) inside a regulated handler
or `disbuf-pivot-action-choose-window' to stop `disbuf-pivot-action--run'
immediately and return `nil' to `display-buffer' instead of running
later functions in the list.  Rebound to `nil' on nested
`display-buffer' entry so an inner nil choice never exits an outer run.")

(defvar dp-action--effective-fn nil
  "Effective action function bound dynamically during tab or frame dispatch.")

(defvar dp-action--full-fns nil
  "Caller's full function list bound dynamically during tab or frame dispatch.")

;;; Stack-based caller's ACTION lookup and exclusion gate

(defun dp-action--unwrapped-display-buffer ()
  "Return the underlying function definition of `display-buffer'."
  (let ((fn (symbol-function 'display-buffer)))
    (if (fboundp 'advice--cd*r)
        (advice--cd*r fn)
      fn)))

(defconst dp-action--orig-display-buffer
  (dp-action--unwrapped-display-buffer)
  "Underlying `display-buffer' definition captured when loaded.")

(defconst dp-action--orig-get-buffer-window
  (symbol-function 'get-buffer-window)
  "Underlying `get-buffer-window' definition captured when loaded.")

(defconst dp-action--orig-tab-bar-tabs
  (symbol-function 'tab-bar-tabs)
  "Underlying `tab-bar-tabs' definition captured when loaded.")

(defun dp-action--existing-frame-tabs (frame)
  "Return existing tabs of FRAME without initializing its `tabs' parameter.
When `tab-bar-tabs' is unstubbed, `tab-bar-tabs-function' is the default
`tab-bar-tabs', and real live FRAME (defaulting to `selected-frame') has
a `nil' `tabs' parameter, return `nil' so inspecting FRAME neither calls
`set-frame-parameter' nor runs `tab-bar-tab-post-open-functions'.
Otherwise call `disbuf-pivot-tab-bar--frame-tabs'."
  (let ((target (or frame (selected-frame))))
    (if (and (framep target)
             (frame-live-p target)
             (eq tab-bar-tabs-function #'tab-bar-tabs)
             (eq (symbol-function 'tab-bar-tabs) dp-action--orig-tab-bar-tabs)
             (null (frame-parameter target 'tabs)))
        nil
      (ignore-errors (dp-tab-bar--frame-tabs frame)))))

(defun dp-action--display-buffer-depth ()
  "Return the number of active `display-buffer' call frames on the stack."
  (let ((orig (dp-action--unwrapped-display-buffer))
        (depth 0))
    (mapbacktrace
     (lambda (evald func _args _flags)
       (when (and evald
                  (or (eq func 'display-buffer)
                      (eq func orig)
                      (eq func dp-action--orig-display-buffer)))
         (setq depth (1+ depth)))))
    depth))

(defun dp-action--matching-user-action (buffer action)
  "Return the matching `display-buffer-alist' action for BUFFER and ACTION."
  (let ((dp-window-utility--in-prompt t)
        (buf-name (if (bufferp buffer) (buffer-name buffer) buffer)))
    (when (stringp buf-name)
      (display-buffer-assq-regexp buf-name display-buffer-alist action))))

(defun dp-action--arm-bypass-call (buffer alist user-action)
  "Skip `disbuf-pivot-action--display' for this `display-buffer' call.
Records BUFFER, ALIST, and the current `display-buffer' call depth so
the matching `disbuf-pivot-action--display' returns `nil' immediately.
Only arms when USER-ACTION contains `disbuf-pivot-action--display' and
`display-buffer' is active on the stack.  Installs a one-shot
`post-command-hook' cleanup so the token cannot leak if another function
in `display-buffer-overriding-action' handles the call first."
  (when (memq 'dp-action--display (dp-action--functions user-action))
    (let ((depth (dp-action--display-buffer-depth)))
      (when (> depth 0)
        (let ((token (list buffer alist depth)))
          (setq dp-action--bypass-call token)
          (letrec ((cleanup
                    (lambda ()
                      (when (eq dp-action--bypass-call token)
                        (setq dp-action--bypass-call nil))
                      (remove-hook 'post-command-hook cleanup))))
            (add-hook 'post-command-hook cleanup)))))))

(defun dp-action--stack-caller-action ()
  "Return `(t . ACTION)' for the innermost active `display-buffer' call.
Return `nil' when no `display-buffer' call is active on the stack.
Non-list or improper ACTION values are normalized to `nil' to match what
`display-buffer' passes to `display-buffer-alist' conditions.  When
`disbuf-pivot-action--extra-action' is dynamically bound to `capture',
record the call's synthesized extra-action alist there in the same walk."
  (let ((orig (dp-action--unwrapped-display-buffer)))
    (catch 'dp-action--found
      (mapbacktrace
       (lambda (evald func args _flags)
         (when (and evald
                    (or (eq func 'display-buffer)
                        (eq func orig)
                        (eq func dp-action--orig-display-buffer)))
           (let ((act (nth 1 args))
                 (frame (nth 2 args)))
             (when (eq dp-action--extra-action 'capture)
               (let ((extra (append (when (and act (not (listp act)))
                                      '((inhibit-same-window . t)))
                                    (when frame
                                      (list (cons 'reusable-frames frame))))))
                 (setq dp-action--extra-action (and extra (cons nil extra)))))
             (throw 'dp-action--found
                    (cons t (and (proper-list-p act) act)))))))
      nil)))

(defun dp-action--current-action ()
  "Return the caller's ACTION for the current display call.
When running inside `display-buffer', read the innermost active
`display-buffer' call frame without mutating `display-buffer-alist'.
Otherwise return `disbuf-pivot-action--action'."
  (if-let* ((found (dp-action--stack-caller-action)))
      (cdr found)
    dp-action--action))

(defun dp-action--matches-conditions-p (conditions buffer action)
  "Return non-nil if BUFFER and ACTION match any condition in CONDITIONS.
Each element of CONDITIONS is evaluated with `buffer-match-p', passing
ACTION (normalized to `nil' if non-list or improper) as the third
argument so `(category . SYMBOL)' conditions match."
  (when (and conditions
             (proper-list-p conditions)
             buffer
             (or (bufferp buffer) (stringp buffer))
             (buffer-live-p (get-buffer buffer)))
    (let ((act (and (proper-list-p action) action)))
      (cl-some (lambda (condition)
                 (and condition
                      (buffer-match-p condition buffer act)))
               conditions))))

(defun dp-action--policy-auto-p (option buffer action)
  "Return non-nil if OPTION selects unprompted display for BUFFER and ACTION.
OPTION accepts `auto', `ask', `(auto . CONDITIONS)', or
`(ask . CONDITIONS)'.  CONDITIONS is a list of `buffer-match-p'
conditions evaluated with ACTION as the third argument."
  (pcase option
    ('auto t)
    ('ask nil)
    (`(auto . ,conditions)
     (and (dp-action--matches-conditions-p conditions buffer action) t))
    (`(ask . ,conditions)
     (not (dp-action--matches-conditions-p conditions buffer action)))
    (_ nil)))

(defun dp-action--excluded-p (buffer action)
  "Return non-nil if BUFFER and ACTION are excluded.
Checks `disbuf-pivot-exclude-conditions' with `buffer-match-p', passing
ACTION as the third argument."
  (dp-action--matches-conditions-p dp-exclude-conditions buffer action))

(defun dp-action-control-p (buffer action)
  "Match every non-excluded buffer an earlier entry does not take.
This is the condition of the package's `display-buffer-alist' entry, so
its action function is tried after earlier `display-buffer-alist'
entries and before the caller's ACTION argument, the special action,
`display-buffer-base-action', and `display-buffer-fallback-action'.
Return `nil' when BUFFER and ACTION match
`disbuf-pivot-exclude-conditions'; otherwise return non-nil."
  (not (dp-action--excluded-p buffer action)))

(defun dp-action--functions (action)
  "Return the action functions ACTION names, as a list."
  (let ((functions (car-safe action)))
    (cond ((functionp functions) (list functions))
          ((proper-list-p functions) functions))))

;;; Emacs 31.1 reuse and previous-window finders

(defun dp-action--resolve-reusable-frames (alist)
  "Resolve the frames argument for reuse search from ALIST.
Honors `reusable-frames' in ALIST first, then `(window--pop-up-frames
alist)', then `display-buffer-reuse-frames', defaulting to
`last-nonminibuffer-frame'."
  (let ((entry (assq 'reusable-frames alist)))
    (cond (entry (cdr entry))
          ((window--pop-up-frames alist) 0)
          ((with-suppressed-warnings ((obsolete display-buffer-reuse-frames))
             display-buffer-reuse-frames)
           0)
          (t (last-nonminibuffer-frame)))))

(defun dp-action--find-reuse-windows (buffer alist)
  "Find windows already displaying BUFFER under ALIST.
Honors `reusable-frames', `(window--pop-up-frames alist)',
`display-buffer-reuse-frames', `reuse-indirect', and
`inhibit-same-window'.  Return `(PREFERRED . ALL-MATCHES)' where
PREFERRED favors a window on the selected frame, or `nil' if none
matches."
  (let ((frames (dp-action--resolve-reusable-frames alist)))
    (unless (and (framep frames) (not (frame-live-p frames)))
      (let* ((reuse-indirect (alist-get 'reuse-indirect alist))
             (inhibit-same (alist-get 'inhibit-same-window alist))
             (this-frame (selected-frame))
             (raw (get-buffer-window-list buffer 'nomini frames reuse-indirect))
             (matches (if inhibit-same
                          (delq (selected-window) raw)
                        raw)))
        (when matches
          (let ((preferred
                 (cond
                  ((and (eq buffer (window-buffer (selected-window)))
                        (not inhibit-same)
                        (memq (selected-window) matches))
                   (selected-window))
                  ((eq (window-frame (car matches)) this-frame)
                   (car matches))
                  ((cl-find-if (lambda (w) (eq (window-frame w) this-frame))
                               (cdr matches)))
                  (t (car matches)))))
            (cons preferred matches)))))))

(defun dp-action--find-reuse-mode-windows (buffer alist)
  "Find windows matching the required major mode for BUFFER and ALIST.
Matches Emacs 31.1 `display-buffer-reuse-mode-window' 4-tier priority
\(same-mode same-frame, same-mode other-frame, derived-mode same-frame,
derived-mode other-frame) and its candidate predicate
`(or (not (window-dedicated-p win)) (eq buffer (window-buffer win)))'
rather than excluding `window-side'.  Defaults `mode' to BUFFER's
`major-mode' when omitted.  Return `(PREFERRED . ALL-MATCHES)' or `nil'."
  (let ((frames (dp-action--resolve-reusable-frames alist)))
    (unless (and (framep frames) (not (frame-live-p frames)))
      (let* ((buf (dp-window-utility--resolve-buffer buffer))
             (mode-entry (assq 'mode alist))
             (allowed-modes
              (ensure-list
               (if mode-entry
                   (cdr mode-entry)
                 (with-current-buffer buffer major-mode))))
             (inhibit-same (alist-get 'inhibit-same-window alist))
             (curwin (selected-window))
             (curframe (selected-frame))
             (windows (window-list-1 nil 'nomini frames))
             same-same same-other derived-same derived-other)
        (dolist (win windows)
          (let ((kind (with-current-buffer (window-buffer win)
                        (cond ((memq major-mode allowed-modes) 'same)
                              ((derived-mode-p allowed-modes) 'derived)))))
            (when (and kind
                       (or (not (window-dedicated-p win))
                           (and buf (eq buf (window-buffer win))))
                       (not (and inhibit-same (eq win curwin))))
              (if (eq curframe (window-frame win))
                  (if (eq kind 'same)
                      (push win same-same)
                    (push win derived-same))
                (if (eq kind 'same)
                    (push win same-other)
                  (push win derived-other))))))
        (let ((ordered (nconc same-same same-other derived-same derived-other)))
          (when ordered
            (cons (car ordered) ordered)))))))

(defun dp-action--dereference-previous-window (alist)
  "Return the resolved `previous-window' entry from ALIST, or `nil'.
Dereferences bound variable symbols, matching Emacs 31.1
`display-buffer-in-previous-window'."
  (let ((pw (alist-get 'previous-window alist)))
    (when (and pw (symbolp pw) (boundp pw))
      (setq pw (symbol-value pw)))
    (and (window-live-p pw) pw)))

(defun dp-action--find-previous-windows (buffer alist)
  "Find usable previous windows for BUFFER under ALIST.
Checks `window-prev-buffers' across reusable frames and gives precedence
to any explicit `previous-window' entry (dereferencing bound variable
symbols).  Return a plist `(:preferred WIN :explicit-p BOOL :matches
LIST)' or `nil' when no previous window is usable."
  (let* ((frames (dp-action--resolve-reusable-frames alist))
         (inhibit-same (alist-get 'inhibit-same-window alist))
         (curwin (selected-window))
         (prev-win (dp-action--dereference-previous-window alist))
         (matches nil)
         best second-best explicit-p)
    (dolist (win (window-list-1 (frame-first-window) 'nomini frames))
      (when (and (assq buffer (window-prev-buffers win))
                 (dp-window-utility-displayable-p win buffer))
        (if (eq win curwin)
            (unless inhibit-same
              (push win matches)
              (unless second-best (setq second-best win)))
          (push win matches)
          (unless best (setq best win)))))
    (when (and prev-win
               (dp-window-utility-displayable-p prev-win buffer))
      (if (eq prev-win curwin)
          (unless inhibit-same
            (setq second-best prev-win
                  explicit-p (not best))
            (cl-pushnew prev-win matches))
        (setq best prev-win
              explicit-p t)
        (cl-pushnew prev-win matches)))
    (when-let* ((preferred (or best second-best)))
      (list :preferred preferred
            :explicit-p explicit-p
            :matches (nreverse matches)))))

;;; Header info, effect phrases, and source-labeled entries

(defun dp-action--alist-entry-source (key alist)
  "Return the source label for KEY in ALIST, or `nil' if from caller's ACTION.
Returns \"overriding action\", \"display-buffer-alist\", `nil'
\(caller), \"extra action\", \"base action\", or \"fallback action\" in
Emacs `display-buffer' precedence order when KEY is present in ALIST."
  (when-let* ((cell (assq key alist)))
    (let ((val (cdr cell)))
      (cl-flet ((matches-source-p (action)
                  (when-let* ((c (assq key (cdr-safe action))))
                    (equal (cdr c) val))))
        (cond
         ((matches-source-p display-buffer-overriding-action)
          "overriding action")
         ((matches-source-p dp-action--user-action)
          "display-buffer-alist")
         ((matches-source-p dp-action--action)
          nil)
         ((matches-source-p dp-action--extra-action)
          "extra action")
         ((matches-source-p display-buffer-base-action)
          "base action")
         ((matches-source-p display-buffer-fallback-action)
          "fallback action")
         (t "extra action"))))))

(defun dp-action--alist-entry-sources (alist)
  "Return an alist mapping present window-setting keys in ALIST to source labels.
Entries coming from the caller's ACTION map to nil (omitted in toggle
labels); entries from other actions map to their source label."
  (let ((sources nil))
    (dolist (spec dp-window-utility--window-setting-specs)
      (let ((key (car spec)))
        (when (alist-get key alist)
          (when-let* ((src (dp-action--alist-entry-source key alist)))
            (push (cons key src) sources)))))
    (nreverse sources)))

(defun dp-action--article-for-number (n)
  "Return the English indefinite article (\"an\" or \"a\") for integer N."
  (let ((s (number-to-string (abs n))))
    (if (or (string-prefix-p "8" s)
            (member s '("11" "18")))
        "an"
      "a")))

(defun dp-action--window-setting-effect (key val)
  "Return the Section 9 effect phrase for window-setting KEY and VAL."
  (when val
    (pcase key
      ('dedicated "dedicated")
      ('window-parameters "window parameters")
      ('preserve-size
       (when (consp val)
         (cond ((and (car val) (cdr val)) "preserve size")
               ((car val) "preserve width")
               ((cdr val) "preserve height"))))
      ('window-height
       (cond ((integerp val)
              (format "%s %d-line window"
                      (dp-action--article-for-number val) val))
             ((floatp val) (format "%d%% of the frame high" (round (* val 100))))
             ((and (consp val) (eq (car val) 'body-lines) (integerp (cdr val)))
              (format "a window with %s %d-line body"
                      (dp-action--article-for-number (cdr val)) (cdr val)))
             ((symbolp val) (symbol-name val))
             (t "custom height")))
      ('window-width
       (cond ((integerp val)
              (format "%s %d-column window"
                      (dp-action--article-for-number val) val))
             ((floatp val) (format "%d%% of the frame wide" (round (* val 100))))
             ((and (consp val) (eq (car val) 'body-columns) (integerp (cdr val)))
              (format "%s %d-column body"
                      (dp-action--article-for-number (cdr val)) (cdr val)))
             ((symbolp val) (symbol-name val))
             (t "custom width")))
      ('window-size
       (cond ((and (consp val) (eq (car val) 'body-chars)
                   (consp (cdr val))
                   (integerp (cadr val)) (integerp (cddr val)))
              (format "a new frame with %s %d by %d body"
                      (dp-action--article-for-number (cadr val))
                      (cadr val) (cddr val)))
             ((and (consp val) (integerp (car val)) (integerp (cdr val)))
              (format "a new frame %d columns by %d lines" (car val) (cdr val)))
             ((symbolp val) (symbol-name val))
             (t "custom frame size"))))))

(defun dp-action--function-effect-phrase (fn &optional alist)
  "Return the Section 9 user-facing effect phrase for action function FN.
ALIST provides parameter details such as `direction' or `previous-window'."
  (pcase fn
    ('display-buffer-same-window "same window")
    ('display-buffer-reuse-window "reuse")
    ('display-buffer-reuse-mode-window "reuse")
    ('display-buffer-pop-up-window "new window")
    ('display-buffer-in-previous-window
     (if-let* ((pw (dp-action--dereference-previous-window alist)))
         (format "previous window %s" (buffer-name (window-buffer pw)))
       "a window that previously showed the buffer"))
    ('display-buffer-use-some-window "some window")
    ('display-buffer-use-least-recent-window "a recently unused window")
    ('display-buffer-in-direction
     (format "direction %s" (or (alist-get 'direction alist) "unspecified")))
    ('display-buffer-below-selected "below the selected window")
    ('display-buffer-at-bottom "at the bottom of the frame")
    ('display-buffer-full-frame "full frame, other windows will be deleted")
    ('display-buffer-pop-up-frame "new frame")
    ('display-buffer-use-some-frame "existing frame")
    ('display-buffer-in-tab "existing tab")
    ('display-buffer-in-new-tab "new tab")
    ('display-buffer-no-window "no window")
    ('display-buffer-in-child-frame "child frame")
    ('display-buffer-in-side-window "side window")
    ('display-buffer-in-atom-window "atom window")
    ((pred symbolp) (symbol-name fn))
    (_ "custom action")))

(defun dp-action--reusable-frames-effect (val)
  "Return the Section 9 effect phrase for non-default `reusable-frames' VAL.
Return `nil' when VAL is `nil', a dead frame, or unrecognized."
  (cond
   ((null val) nil)
   ((eq val t) "search all frames")
   ((eq val 'visible) "search visible frames")
   ((eq val 0) "search current terminal")
   ((frame-live-p val)
    (format "search frame %S" (or (frame-parameter val 'name) "frame")))))

(defun dp-action--caller-primary-phrase (alist)
  "Return the primary intent phrase summarizing the caller's ACTION for ALIST.
Used by package prefix commands so caller intent info describes the
caller's ACTION rather than the package prefix command."
  (let* ((caller-fns (dp-action--functions dp-action--action))
         (caller-alist (cdr-safe dp-action--action))
         (extra-alist (cdr-safe dp-action--extra-action)))
    (cond
     (caller-fns
      (let* ((fn (car caller-fns))
             (param-name
              (let ((pn (alist-get 'name
                                   (alist-get 'pop-up-frame-parameters
                                              caller-alist))))
                (and (stringp pn) (not (string-empty-p pn)) pn)))
             (tab-name
              (let ((tn (alist-get 'tab-name caller-alist)))
                (and (stringp tn) (not (string-empty-p tn)) tn))))
        (pcase fn
          ('display-buffer-pop-up-frame
           (if param-name (format "new frame %S" param-name) "new frame"))
          ('display-buffer-in-new-tab
           (if tab-name (format "new tab %S" tab-name) "new tab"))
          ('display-buffer-in-tab
           (if tab-name (format "existing tab %S" tab-name) "existing tab"))
          (_ (dp-action--function-effect-phrase fn caller-alist)))))
     ((window--pop-up-frames (append alist caller-alist))
      (let ((pn (alist-get 'name
                           (alist-get 'pop-up-frame-parameters caller-alist))))
        (if (and (stringp pn) (not (string-empty-p pn)))
            (format "new frame %S" pn)
          "new frame")))
     ((or (alist-get 'tab-name caller-alist)
          (alist-get 'tab-group caller-alist))
      (let ((tn (alist-get 'tab-name caller-alist)))
        (if (and (stringp tn) (not (string-empty-p tn)))
            (format "existing tab %S" tn)
          "existing tab")))
     ((or (alist-get 'inhibit-same-window caller-alist)
          (alist-get 'inhibit-same-window extra-alist))
      "other window")
     (t "no preference"))))

(defun dp-action--format-caller-intent-info
    (primary-phrase caller-fns &optional _alist include-reusable-frames)
  "Format the caller intent info string for PRIMARY-PHRASE and CALLER-FNS.
Uses `Caller intent (<category>): ...' when `(category . SYMBOL)' is
present in the caller's ACTION, appends non-default `reusable-frames'
phrasing when INCLUDE-REUSABLE-FRAMES is non-nil, appends caller
window-setting effects in Section 9 order, and appends each later
function in CALLER-FNS after `; else '."
  (let* ((caller-alist (cdr-safe dp-action--action))
         (cat (alist-get 'category caller-alist))
         (prefix (if (and cat (symbolp cat))
                     (format "Caller intent (%s): " cat)
                   "Caller intent: "))
         (parts (list primary-phrase)))
    ;; Self-contradictory same-window + caller inhibit-same-window.
    (when (and (memq 'display-buffer-same-window caller-fns)
               (alist-get 'inhibit-same-window caller-alist))
      (push "inhibit same window" parts))
    ;; Non-default caller reusable-frames when the current rule reads it.
    (when include-reusable-frames
      (when-let* ((rf-eff (dp-action--reusable-frames-effect
                           (alist-get 'reusable-frames caller-alist))))
        (push rf-eff parts)))
    ;; Caller window-setting effects in fixed Section 9 order.
    (dolist (spec dp-window-utility--window-setting-specs)
      (let* ((key (car spec))
             (val (alist-get key caller-alist)))
        (when-let* ((eff (dp-action--window-setting-effect key val)))
          (push eff parts))))
    (let ((head (concat prefix (mapconcat #'identity (nreverse parts) ", ")))
          (fallbacks (cdr-safe caller-fns)))
      (if fallbacks
          (concat head
                  (mapconcat
                   (lambda (fn)
                     (concat "; else "
                             (dp-action--function-effect-phrase
                              fn caller-alist)))
                   fallbacks ""))
        head))))

(defun dp-action--format-source-entries
    (alist &optional include-inhibit-same caller-fns
           include-reusable-frames prefix-p)
  "Format source-labeled entries for non-caller entries in ALIST.
When INCLUDE-INHIBIT-SAME is non-nil and `inhibit-same-window' comes
from a non-caller source, include `<source>: inhibit same window'.
When INCLUDE-REUSABLE-FRAMES is non-nil and a non-default
`reusable-frames' comes from a non-caller source, include its phrasing.
CALLER-FNS enables source reporting for rule-specific non-caller entries
such as `direction' and `previous-window' when PREFIX-P is nil."
  (let ((by-source nil))
    (cl-flet ((add-entry (src eff)
                (let ((cell (assoc src by-source)))
                  (if cell
                      (setcdr cell (append (cdr cell) (list eff)))
                    (push (list src eff) by-source)))))
      (when (and include-inhibit-same (alist-get 'inhibit-same-window alist))
        (when-let* ((src (dp-action--alist-entry-source
                          'inhibit-same-window alist)))
          (add-entry src "inhibit same window")))
      (when (and include-reusable-frames (alist-get 'reusable-frames alist))
        (when-let* ((src (dp-action--alist-entry-source
                          'reusable-frames alist))
                    (rf-eff (dp-action--reusable-frames-effect
                             (alist-get 'reusable-frames alist))))
          (add-entry src rf-eff)))
      (when (and (not prefix-p)
                 (memq 'display-buffer-in-direction caller-fns)
                 (alist-get 'direction alist))
        (when-let* ((src (dp-action--alist-entry-source 'direction alist)))
          (add-entry src (format "direction %s" (alist-get 'direction alist)))))
      (when (and (not prefix-p)
                 (memq 'display-buffer-in-previous-window caller-fns))
        (when-let* ((pw (dp-action--dereference-previous-window alist))
                    (src (dp-action--alist-entry-source
                          'previous-window alist)))
          (add-entry src (format "previous window %s"
                                 (buffer-name (window-buffer pw))))))
      (dolist (spec dp-window-utility--window-setting-specs)
        (let* ((key (car spec))
               (val (alist-get key alist)))
          (when val
            (when-let* ((src (dp-action--alist-entry-source key alist))
                        (eff (dp-action--window-setting-effect key val)))
              (add-entry src eff))))))
    (mapcar (lambda (entry)
              (format "%s: %s" (car entry)
                      (mapconcat #'identity (cdr entry) ", ")))
            (nreverse by-source))))

(defun dp-action--format-window-list-fact (windows &optional frame)
  "Format a window fact string describing reusable WINDOWS on FRAME."
  (when windows
    (let* ((target-frame (or frame (selected-frame)))
           (scope-wins (dp-window-utility--scope-windows target-frame))
           (valid-splits
            (let ((seen nil) (out nil))
              (dolist (item dp-split-actions)
                (when (and (consp item)
                           (dp-window-utility--valid-split-key-p (car item))
                           (not (memq (car item) seen))
                           (functionp (nth 1 item)))
                  (push (car item) seen)
                  (push (list (car item)) out)))
              (nreverse out)))
           (labels (dp-window-utility--generate-window-labels
                    (length scope-wins) dp-window-keys
                    (or valid-splits 'none)))
           (win-to-label (cl-mapcar #'cons scope-wins labels))
           (descs
            (delete-dups
             (mapcar
              (lambda (w)
                (if-let* ((lbl (cdr (assq w win-to-label))))
                    (format "[%s]" lbl)
                  (format "frame %S"
                          (or (frame-parameter (window-frame w) 'name) "frame"))))
              windows))))
      (if (= (length descs) 1)
          (let ((d (car descs)))
            (cond
             ((string-prefix-p "[" d)
              (format "window %s displays the buffer" d))
             ((= (length windows) 1)
              (format "window in %s displays the buffer" d))
             (t
              (format "windows in %s display the buffer" d))))
        (format "windows %s display the buffer"
                (mapconcat #'identity descs ", "))))))

(defun dp-action--build-header-info
    (primary-phrase caller-fns alist
                    &optional window-facts include-inhibit-same
                    placement-path include-reusable-frames prefix-p buffer)
  "Build the `:header-info' plist for the dispatch prompt menu header.
BUFFER supplies caller buffer info (`Caller buffer: \"<name>\"
[<major-mode>]') when non-nil, PRIMARY-PHRASE and CALLER-FNS form caller
intent info, ALIST supplies non-caller source-labeled entries (including
`inhibit-same-window' when INCLUDE-INHIBIT-SAME is non-nil and
non-default `reusable-frames' when INCLUDE-REUSABLE-FRAMES is non-nil),
PLACEMENT-PATH names the chosen frame or tab target when a prior prompt
ran, PREFIX-P suppresses unread caller-specific entries for package
prefix commands, and WINDOW-FACTS lists window facts."
  (let* ((cbuf-str (when-let* ((cbuf (dp-window-utility--format-caller-buffer-info
                                      buffer)))
                     (concat "Caller buffer: " cbuf)))
         (caller-str (dp-action--format-caller-intent-info
                      primary-phrase caller-fns alist
                      include-reusable-frames))
         (src-list (dp-action--format-source-entries
                    alist include-inhibit-same caller-fns
                    include-reusable-frames prefix-p))
         (facts (delq nil window-facts))
         (base (list :caller-intent caller-str
                     :source-entries src-list
                     :placement-path placement-path
                     :window-facts facts)))
    (if cbuf-str
        (cons :caller-buffer (cons cbuf-str base))
      base)))

(defun dp-action--format-tab-frame-buffer-info (buffer)
  "Return caller buffer info for BUFFER in tab prompts and frame prompts.
Honors `disbuf-pivot-tab-frame-buffer-info': `t' formats
`\"<name>\" [<major-mode>]', `nil' returns `nil', and a list subset of
`(name mode)' returns only the requested parts."
  (let* ((opt dp-tab-frame-buffer-info)
         (show-name (or (eq opt t) (and (proper-list-p opt) (memq 'name opt))))
         (show-mode (or (eq opt t) (and (proper-list-p opt) (memq 'mode opt)))))
    (when (or show-name show-mode)
      (let* ((buf (dp-window-utility--resolve-buffer buffer))
             (live (and buf (buffer-live-p buf)))
             (name (cond (live (buffer-name buf))
                         ((and (stringp buffer) (not (string-empty-p buffer)))
                          (substring-no-properties buffer))))
             (mode (when live (buffer-local-value 'major-mode buf)))
             (parts (delq nil
                          (list (when (and show-name name)
                                  (format "%S" (substring-no-properties name)))
                                (when (and show-mode mode (symbolp mode))
                                  (format "[%s]" mode))))))
        (when parts
          (mapconcat #'identity parts " "))))))

(defun dp-action--format-pivot-prompt (base buffer &optional intent-part)
  "Format a tab prompt or frame prompt string at the pivot.
BASE is \"Select or create tab\" or \"Select or create frame\".  Includes
caller buffer info for BUFFER (per `disbuf-pivot-tab-frame-buffer-info')
and optional INTENT-PART inside `(caller: ...)', separated by `; ' when
both are present and collapsing cleanly when either is absent."
  (let* ((buf-info (dp-action--format-tab-frame-buffer-info buffer))
         (intent (and (stringp intent-part)
                      (not (string-empty-p intent-part))
                      intent-part))
         (detail (cond
                  ((and buf-info intent) (concat buf-info "; " intent))
                  (buf-info buf-info)
                  (intent intent))))
    (if detail
        (format "%s (caller: %s): " base detail)
      (format "%s: " base))))

;;; Display execution helpers and failure after the choice handling

(defun dp-action--apply-selection (chosen answering)
  "Apply `disbuf-pivot-action-select' to CHOSEN window and ANSWERING window."
  (pcase dp-action-select
    ('t (when (window-live-p chosen) (select-window chosen)))
    ('nil (dp-window-utility-select-window-post-command answering))))

(defun dp-action--display-in-window (buffer win type alist &optional reuse-matches)
  "Display BUFFER in WIN with `window--display-buffer' TYPE and ALIST.
Honors `(reuse-indirect . buffer)' no-swap semantics when WIN is in
REUSE-MATCHES and raises WIN's frame unless `inhibit-switch-frame'.
When `window--display-buffer' returns `nil', report with `message' and
return `fail'."
  (let* ((disp-buf
          (if (and (eq type 'reuse)
                   (eq (alist-get 'reuse-indirect alist) 'buffer)
                   (not (eq (window-buffer win) buffer))
                   reuse-matches
                   (memq win reuse-matches)
                   (window-indirect-buffer-p win buffer))
              (window-buffer win)
            buffer))
         (shown (window--display-buffer disp-buf win type alist)))
    (if shown
        (progn
          (unless (alist-get 'inhibit-switch-frame alist)
            (window--maybe-raise-frame (window-frame win)))
          shown)
      (message "disbuf-pivot: display primitive returned nil")
      'fail)))

(defun dp-action--run-caller-intent (buffer alist &optional fallback-fns)
  "Run caller's function list for BUFFER with ALIST under recursion guard.
Any FALLBACK-FNS are tried if the caller's function list is empty or
returns `nil'.  Return the first non-nil result, or `nil' if every
function returns `nil'.  Errors propagate."
  (let ((dp-window-utility--in-prompt t)
        (fns (append (dp-action--functions dp-action--action)
                     fallback-fns)))
    (cl-some (lambda (fn) (funcall fn buffer alist)) fns)))

(defun dp-action--prompt-and-display (buffer alist &rest opts)
  "Run the dispatch prompt and execute the user's choice for BUFFER and ALIST.
OPTS is a plist supporting:
- `:header-info' -- plist passed to the dispatch prompt menu header.
- `:default' -- default spec (`(:window WIN [:role STR])',
  `(:action SYM [:effect STR])', or string).
- `:no-split-default' -- when non-nil, do not offer
  `disbuf-pivot-window-utility-split-fair' as the dispatch prompt
  default when `:default' is `nil' (used for same-window conflicts).
- `:caller-action' -- optional `(:label STR :action SYM)' spec.
- `:excluded-window' -- window excluded by `disbuf-pivot-other-window-prefix'.
- `:restore-window' -- original window to restore when
  `disbuf-pivot-action-select' is `nil' and that window remains live.
- `:fallback-fns' -- action functions used by `caller-intent' when the
  caller's function list is empty (for `inhibit-same-window' intent).
- `:reuse-window' -- reusable window for `:action reuse-other-frame'
  (on another frame, or on the selected frame when ineligible).
- `:reuse-matches' -- matching reuse windows for `reuse-indirect' check.
- `:reuse-windows' -- optional extra windows to annotate with `(reuse)'
  in the Windows group (such as windows matched by
  `display-buffer-reuse-mode-window').
- `:refresh-reuse-windows' -- optional 0-arg function recomputing
  `:reuse-windows' when the dispatch prompt retries.
- `:refresh-facts' -- optional 0-arg function recomputing `:window-facts'
  when the dispatch prompt retries.
- `:initial-feedback' -- optional echo-area feedback shown on entry."
  (let* ((answering (selected-window))
         (restore-win (or (plist-get opts :restore-window) answering))
         (excluded-win (plist-get opts :excluded-window))
         (header-info (plist-get opts :header-info))
         (default-spec (plist-get opts :default))
         (no-split-default (plist-get opts :no-split-default))
         (caller-action (plist-get opts :caller-action))
         (fallback-fns (plist-get opts :fallback-fns))
         (reuse-win (plist-get opts :reuse-window))
         (reuse-matches (plist-get opts :reuse-matches))
         (reuse-windows (plist-get opts :reuse-windows))
         (refresh-reuse-windows (plist-get opts :refresh-reuse-windows))
         (refresh-facts (plist-get opts :refresh-facts))
         (sources (dp-action--alist-entry-sources alist))
         (feedback (plist-get opts :initial-feedback))
         (done nil)
         (outcome nil))
    (while (not done)
      (let* ((fb feedback)
             (res (progn
                    (setq feedback nil)
                    (dp-window-utility-dispatch-prompt
                     buffer alist
                     :excluded-window excluded-win
                     :caller-action caller-action
                     :default default-spec
                     :no-split-default no-split-default
                     :header-info header-info
                     :sources sources
                     :reuse-windows reuse-windows
                     :initial-feedback fb))))
        (pcase (plist-get res :action)
          ('window
           (let* ((win (plist-get res :window))
                  (eff (plist-get res :alist))
                  (disp-alist (if (or (eq win answering)
                                      (eq win (selected-window)))
                                  (cons '(inhibit-same-window . nil) eff)
                                eff)))
             (if (window-live-p win)
                 (let ((shown (dp-action--display-in-window
                               buffer win 'reuse disp-alist reuse-matches)))
                   (when (windowp shown)
                     (dp-action--apply-selection
                      shown (if (window-live-p restore-win)
                                restore-win
                              answering)))
                   (setq outcome shown
                         done t))
               (setq feedback
                     "disbuf-pivot: chosen window is no longer live")
               (message "%s" feedback))))
          ('split
           (let ((win (plist-get res :window))
                 (eff (plist-get res :alist)))
             (if (window-live-p win)
                 (let ((shown (dp-action--display-in-window
                               buffer win 'window eff)))
                   (when (windowp shown)
                     (dp-action--apply-selection
                      shown (if (window-live-p restore-win)
                                restore-win
                              answering)))
                   (setq outcome shown
                         done t))
               (setq feedback
                     "disbuf-pivot: chosen window is no longer live")
               (message "%s" feedback))))
          ('reuse-other-frame
           (let ((eff (plist-get res :alist)))
             (if (window-live-p reuse-win)
                 (let ((shown (dp-action--display-in-window
                               buffer reuse-win 'reuse eff reuse-matches)))
                   (when (windowp shown)
                     (dp-action--apply-selection
                      shown (if (window-live-p restore-win)
                                restore-win
                              answering)))
                   (setq outcome shown
                         done t))
               (setq caller-action nil
                     default-spec nil
                     feedback "disbuf-pivot: reuse window is no longer live")
               (message "%s" feedback))))
          ((or 'caller-intent 'full-frame)
           (let ((caller-res (dp-action--run-caller-intent
                              buffer (plist-get res :alist) fallback-fns)))
             (if caller-res
                 (progn
                   (when (windowp caller-res)
                     (dp-action--apply-selection
                      caller-res (if (window-live-p restore-win)
                                     restore-win
                                   answering)))
                   (setq outcome caller-res
                         done t))
               (setq feedback
                     "disbuf-pivot: caller's action functions returned nil")
               (message "%s" feedback))))
          ('leave-undisplayed
           (setq outcome 'fail
                 done t))
          ('bypass
           (setq dp-action--bypassed t)
           (when dp-action--in-run
             (throw dp-action--in-run nil))
           (setq outcome nil
                 done t))
          (_
           (setq outcome nil
                 done t)))
        (unless done
          (cond
           ((functionp refresh-reuse-windows)
            (setq reuse-windows (funcall refresh-reuse-windows)))
           (reuse-windows
            (setq reuse-windows (cl-remove-if-not #'window-live-p reuse-windows))))
          (when reuse-matches
            (setq reuse-matches (cl-remove-if-not #'window-live-p reuse-matches)))
          (when (pcase default-spec
                  (`(:window ,dwin . ,rest)
                   (or (not (dp-window-utility-eligible-p
                             dwin buffer excluded-win))
                       (and (equal (plist-get rest :role) "reuse")
                            (not (dp-window-utility--window-reuse-p
                                  dwin buffer
                                  (alist-get 'reuse-indirect alist)
                                  reuse-windows))))))
            (setq default-spec nil))
          (when (and reuse-win
                     (or (not (window-live-p reuse-win))
                         (and (or reuse-matches (functionp refresh-reuse-windows))
                              (not (dp-window-utility--window-reuse-p
                                    reuse-win buffer
                                    (alist-get 'reuse-indirect alist)
                                    reuse-windows)))))
            (setq reuse-win nil)
            (when (eq (plist-get caller-action :action) 'reuse-other-frame)
              (setq caller-action nil))
            (when (pcase default-spec
                    (`(:action reuse-other-frame . ,_) t))
              (setq default-spec nil)))
          (when (and header-info (functionp refresh-facts))
            (setq header-info
                  (plist-put (copy-sequence header-info)
                             :window-facts
                             (delq nil (funcall refresh-facts))))))))
    outcome))

;;; Regulated reuse, same-window, and no-preference `dp-action--run'

(defun dp-action--handle-reuse-match
    (buffer alist preferred matches primary-phrase caller-fns
            &optional allow-indirect)
  "Handle found reuse PREFERRED window for BUFFER and ALIST.
MATCHES is the full list of reusable windows; `disbuf-pivot-reuse'
chooses automatic reuse or the dispatch prompt.  PRIMARY-PHRASE and
CALLER-FNS format header info when asking.  When ALLOW-INDIRECT is
non-nil, forward MATCHES so `(reuse-indirect . buffer)' no-swap
semantics apply (used by `display-buffer-reuse-window', not
`display-buffer-reuse-mode-window')."
  (let ((indirect-matches (when allow-indirect matches)))
    (if (dp-action--policy-auto-p dp-reuse buffer dp-action--action)
        (dp-action--display-in-window
         buffer preferred 'reuse alist indirect-matches)
      (let* ((same-frame (eq (window-frame preferred) (selected-frame)))
             (eligible-in-scope
              (and same-frame
                   (dp-window-utility-eligible-p preferred buffer)))
             (frame-name (or (frame-parameter (window-frame preferred) 'name)
                             "frame"))
             (caller-action
              (cond
               ((not same-frame)
                (list :label (format "Reuse in frame %S" frame-name)
                      :action 'reuse-other-frame))
               ((not eligible-in-scope)
                (list :label
                      (format "Reuse window %S"
                              (substring-no-properties
                               (buffer-name (window-buffer preferred))))
                      :action 'reuse-other-frame))
               (caller-fns
                '(:label "Use caller intent" :action caller-intent))
               (t
                '(:label "Use caller intent"
                  :action nil
                  :inactive-reason "caller supplied no action functions"))))
             (default-spec (if eligible-in-scope
                               (list :window preferred :role "reuse")
                             '(:action reuse-other-frame)))
             (fact (dp-action--format-window-list-fact matches))
             (header (dp-action--build-header-info
                      primary-phrase caller-fns alist (list fact) t nil t nil
                      buffer)))
        (dp-action--prompt-and-display
         buffer alist
         :header-info header
         :default default-spec
         :caller-action caller-action
         :reuse-window preferred
         :reuse-matches indirect-matches
         :reuse-windows (unless allow-indirect matches)
         :refresh-reuse-windows
         (unless allow-indirect
           (lambda ()
             (cdr (dp-action--find-reuse-mode-windows buffer alist))))
         :refresh-facts
         (lambda ()
           (let ((live
                  (if allow-indirect
                      (let ((ri (alist-get 'reuse-indirect alist)))
                        (cl-remove-if-not
                         (lambda (w)
                           (dp-window-utility--window-reuse-p w buffer ri))
                         matches))
                    (cdr (dp-action--find-reuse-mode-windows buffer alist)))))
             (if live
                 (list (dp-action--format-window-list-fact live))
               '("no window displays the buffer")))))))))

(defun dp-action--run-includes-reuse-p ()
  "Return non-nil when `disbuf-pivot-action-functions' includes reuse."
  (or (eq dp-action-functions 'display-buffer-reuse-window)
      (and (proper-list-p dp-action-functions)
           (memq 'display-buffer-reuse-window dp-action-functions)
           t)))

(defun dp-action--regulated-reuse-window (buffer alist)
  "Regulated replacement for `display-buffer-reuse-window' on BUFFER and ALIST."
  (when-let* ((found (dp-action--find-reuse-windows buffer alist)))
    (dp-action--handle-reuse-match
     buffer alist (car found) (cdr found)
     "no preference" (dp-action--functions dp-action--action) t)))

(defun dp-action--regulated-same-window (buffer alist)
  "Regulated replacement for `display-buffer-same-window' on BUFFER and ALIST.
Honors `disbuf-pivot-same-window' when the selected window is
displayable and `inhibit-same-window' is nil, returning `nil' otherwise
so the next function in `disbuf-pivot-action-functions' runs."
  (let ((win (selected-window)))
    (when (and (not (alist-get 'inhibit-same-window alist))
               (dp-window-utility-displayable-p win buffer))
      (if (dp-action--policy-auto-p dp-same-window buffer dp-action--action)
          (dp-action--display-in-window buffer win 'reuse alist)
        (let* ((caller-fns (dp-action--functions dp-action--action))
               (caller-action
                (if caller-fns
                    '(:label "Use caller intent" :action caller-intent)
                  '(:label "Use caller intent"
                    :action nil
                    :inactive-reason "caller supplied no action functions")))
               (include-reusable (dp-action--run-includes-reuse-p))
               (reuse-alist (if include-reusable
                                alist
                              (cons '(reusable-frames . nil) alist)))
               (reuse (dp-action--find-reuse-windows buffer reuse-alist))
               (facts (when reuse
                        (list (dp-action--format-window-list-fact
                               (cdr reuse)))))
               (header (dp-action--build-header-info
                        "no preference" caller-fns alist facts nil nil
                        include-reusable nil buffer)))
          (dp-action--prompt-and-display
           buffer alist
           :header-info header
           :default (list :window win :role "selected window")
           :caller-action caller-action
           :reuse-matches (cdr-safe reuse)
           :refresh-facts
           (lambda ()
             (let ((live (cl-remove-if-not #'window-live-p (cdr-safe reuse))))
               (delq nil
                     (list (when live
                             (dp-action--format-window-list-fact live))
                           (when (dp-window-utility-cannot-display-p
                                  (selected-window) buffer)
                             "selected window cannot display")))))))))))

(defun dp-action--run (buffer alist)
  "Display BUFFER by the functions `disbuf-pivot-action-functions' lists.
Only `display-buffer-reuse-window' and `display-buffer-same-window' run
through the package's regulated handlers; any other function runs
directly via `funcall' with BUFFER and ALIST.  Pressing the bypass key
\(`M-b') inside a regulated handler or
`disbuf-pivot-action-choose-window' exits the list immediately and
returns `nil'.  Return the first non-nil result, or `nil'."
  (let* ((functions (cond ((functionp dp-action-functions)
                           (list dp-action-functions))
                          ((proper-list-p dp-action-functions)
                           dp-action-functions)))
         (bypass-tag (list 'dp-action--bypass))
         (dp-action--in-run bypass-tag))
    (catch bypass-tag
      (cl-some (lambda (function)
                 (pcase function
                   ('display-buffer-reuse-window
                    (dp-action--regulated-reuse-window buffer alist))
                   ('display-buffer-same-window
                    (dp-action--regulated-same-window buffer alist))
                   (_ (funcall function buffer alist))))
               functions))))

;;; Tab and frame prompts

(defun dp-action--target (alist)
  "Return `tab', `frame', or nil for ALIST and `disbuf-pivot-action--action'.
Mirrors `disbuf-pivot-action--dispatch-by-functions': respects leading
fixed-place or uncovered functions, checks tab or frame actions after
any leading reuse or spent `display-buffer-no-window' functions, and
consults `(window--pop-up-frames alist)', `tab-name', and `tab-group'
only when no effective caller's action function remains."
  (let ((remaining (dp-action--functions dp-action--action))
        (allow-no-window (alist-get 'allow-no-window alist))
        (target 'undecided))
    (while (and remaining (eq target 'undecided))
      (let ((fn (car remaining))
            (rest (cdr remaining)))
        (cond
         ((or (memq fn dp-action--respect-functions)
              (not (memq fn dp-action--covered-functions)))
          (setq target nil))
         ((eq fn 'display-buffer-no-window)
          (if allow-no-window
              (setq target nil)
            (setq remaining rest)))
         ((memq fn dp-action--reuse-functions)
          (if rest
              (setq remaining rest)
            (setq target nil)))
         ((memq fn dp-action--tab-functions)
          (setq target 'tab))
         ((memq fn dp-action--frame-functions)
          (setq target 'frame))
         (t
          (setq target nil)))))
    (if (not (eq target 'undecided))
        target
      (cond
       ((window--pop-up-frames alist) 'frame)
       ((or (alist-get 'tab-name alist)
            (alist-get 'tab-group alist))
        'tab)))))

(defun dp-action--eval-tab-entry (entry buffer alist)
  "Evaluate tab ALIST ENTRY once for BUFFER and ALIST.
If ENTRY is a function, call it with BUFFER and ALIST; otherwise return
ENTRY unchanged."
  (if (functionp entry)
      (funcall entry buffer alist)
    entry))

(defun dp-action--resolve-tab-group-alist (buffer alist group-cell)
  "Return ALIST with `tab-group' evaluated at most once via GROUP-CELL.
GROUP-CELL is a cons `(EVALUATED-P . VALUE)'.  Evaluates a function-valued
`tab-group' with BUFFER and ALIST only on the first call."
  (if (not (assq 'tab-group alist))
      alist
    (unless (car group-cell)
      (let ((raw (alist-get 'tab-group alist)))
        (setcar group-cell t)
        (setcdr group-cell (dp-action--eval-tab-entry raw buffer alist))))
    (cons (cons 'tab-group (cdr group-cell)) alist)))

(defun dp-action--normalize-reusable-tabs (raw)
  "Normalize RAW return value of `tab-bar-get-buffer-tab' to a list."
  (cond
   ((null raw) nil)
   ((memq (car raw) '(tab current-tab)) (list raw))
   ((and (consp (car raw))
         (symbolp (caar raw))
         (not (memq (caar raw) '(tab current-tab))))
    (list raw))
   (t raw)))

(defun dp-action--collect-reusable-tabs (buffer reusable-frames)
  "Collect live top-level reusable tabs displaying BUFFER in REUSABLE-FRAMES.
Ignores `ignore-current-tab' so every reusable tab is returned as a
candidate; `disbuf-pivot-action--default-reusable-tab' queries
`tab-bar-get-buffer-tab' with `ignore-current-tab' separately when
choosing the tab prompt default."
  (when (and reusable-frames
             (not (and (framep reusable-frames)
                       (not (frame-live-p reusable-frames)))))
    (let ((sel-frame (selected-frame))
          (raw (dp-action--normalize-reusable-tabs
                (tab-bar-get-buffer-tab buffer reusable-frames nil t)))
          (seen (make-hash-table :test 'equal))
          (result nil))
      (dolist (entry raw)
        (let* ((frame (or (alist-get 'frame entry) sel-frame))
               (idx0 (alist-get 'index entry)))
          (when (and (dp-tab-bar--top-level-frame-p frame)
                     (integerp idx0) (>= idx0 0))
            (let* ((tabs (dp-tab-bar--frame-tabs frame))
                   (idx1 (1+ idx0))
                   (key (cons frame idx1)))
              (when (and (< idx0 (length tabs))
                         (not (gethash key seen)))
                (puthash key t seen)
                (let ((full-tab (or (nth idx0 tabs) entry)))
                  (push (list :frame frame
                              :index idx1
                              :tab full-tab)
                        result)))))))
      (nreverse result))))

(defun dp-action--default-reusable-tab
    (buffer reusable-frames ignore-current reusable-tabs)
  "Return `(FRAME . INDEX)' of the default reusable tab for BUFFER, or `nil'.
When IGNORE-CURRENT is non-nil, call `tab-bar-get-buffer-tab' with
BUFFER, REUSABLE-FRAMES, and IGNORE-CURRENT so the tab prompt default
matches Emacs's `display-buffer-in-tab' literally, filtering to live
top-level frames and advancing past any non-top-level match via
`all-tabs'.  Otherwise return the first entry in REUSABLE-TABS."
  (cond
   ((not ignore-current)
    (when-let* ((rt (car reusable-tabs)))
      (cons (plist-get rt :frame) (plist-get rt :index))))
   ((and (framep reusable-frames) (not (frame-live-p reusable-frames)))
    nil)
   (t
    (cl-flet ((first-top-level (raw)
                (cl-loop for entry in (dp-action--normalize-reusable-tabs raw)
                         for frame = (or (alist-get 'frame entry)
                                         (selected-frame))
                         for idx0 = (alist-get 'index entry)
                         when (and (dp-tab-bar--top-level-frame-p frame)
                                   (integerp idx0) (>= idx0 0))
                         return (cons frame (1+ idx0)))))
      (when-let* ((raw (tab-bar-get-buffer-tab
                        buffer reusable-frames ignore-current)))
        (or (first-top-level raw)
            (first-top-level
             (tab-bar-get-buffer-tab
              buffer reusable-frames ignore-current t))))))))

(defun dp-action--frame-current-window-displays-p (buffer frame)
  "Return non-nil if any live window on FRAME currently displays BUFFER."
  (let ((buf (dp-window-utility--resolve-buffer buffer)))
    (when (and buf (buffer-live-p buf))
      (cond
       ((or (framep frame)
            (not (eq (symbol-function 'get-buffer-window)
                     dp-action--orig-get-buffer-window)))
        (and (get-buffer-window buf frame) t))
       (t
        (and (cl-some (lambda (w) (eq (window-buffer w) buf))
                      (ignore-errors (window-list frame 'no-minibuf)))
             t))))))

(defun dp-action--tab-displays-buffer-p (buffer tab &optional frame)
  "Return non-nil if TAB on FRAME displays BUFFER."
  (let ((buf (dp-window-utility--resolve-buffer buffer)))
    (when (and buf (buffer-live-p buf))
      (let ((target-frame (or frame (selected-frame))))
        (if (eq (car tab) 'current-tab)
            (dp-action--frame-current-window-displays-p buf target-frame)
          (when-let* ((ws (alist-get 'ws tab)))
            (and (member (buffer-name buf)
                         (dp-tab-bar--extract-visible-buffers ws))
                 t)))))))

(defun dp-action--collect-frame-buffer-tabs (buffer frame)
  "Return reusable-tab plists `(:frame F :index N :tab TAB)' on FRAME.
Includes every tab on FRAME that already displays BUFFER."
  (when (and frame (dp-tab-bar--top-level-frame-p frame))
    (let ((tabs (ignore-errors (dp-tab-bar--frame-tabs frame)))
          (out nil))
      (cl-loop for tab in tabs
               for idx from 1
               when (dp-action--tab-displays-buffer-p buffer tab frame)
               do (push (list :frame frame :index idx :tab tab) out))
      (nreverse out))))

(defun dp-action--frame-displays-buffer-p (buffer frame)
  "Return non-nil if FRAME already displays BUFFER in any window or tab."
  (let ((buf (dp-window-utility--resolve-buffer buffer)))
    (when (and buf (buffer-live-p buf) (frame-live-p frame))
      (or (dp-action--frame-current-window-displays-p buf frame)
          (and (cl-some (lambda (tab)
                          (dp-action--tab-displays-buffer-p buf tab frame))
                        (dp-action--existing-frame-tabs frame))
               t)))))

(defun dp-action--frame-affixation-fn (candidates reuse-set sel-frame)
  "Return a completion affixation function for frame CANDIDATES.
REUSE-SET is a hash table of frames displaying the buffer and SEL-FRAME
is the selected frame.  Appends frame candidate annotations `(current)',
`(reuse)', or `(current, reuse)' styled with `disbuf-pivot-annotation'."
  (let ((max-cand 0))
    (dolist (pair candidates)
      (setq max-cand (max max-cand (string-width (car pair)))))
    (lambda (cands)
      (mapcar
       (lambda (cand)
         (let* ((pair (assoc-string cand candidates))
                (frame (cdr pair))
                (ann (when pair
                       (dp-window-utility--format-annotation
                        (eq frame sel-frame)
                        (gethash frame reuse-set))))
                (suffix
                 (if ann
                     (concat
                      (make-string
                       (max 2 (+ (- max-cand (string-width cand)) 2))
                       ?\s)
                      ann)
                   "")))
           (list cand "" suffix)))
       cands))))

(defun dp-action--find-active-tab-candidate (candidates name frame)
  "Find an active candidate in CANDIDATES whose raw tab name is NAME on FRAME."
  (when (and (stringp name) (not (string-empty-p name)))
    (cl-find-if
     (lambda (c)
       (and (nth 1 c)
            (eq (plist-get (nthcdr 6 c) :frame) frame)
            (string= (nth 2 c) name)))
     candidates)))

(defun dp-action--tab-prompt-plan
    (buffer alist effective-fn resolved-tab-name prefix-p
            &optional scope-frame frame-name)
  "Build the tab prompt plan plist for BUFFER and ALIST.
EFFECTIVE-FN is `display-buffer-in-tab', `display-buffer-in-new-tab', or
`nil'.  RESOLVED-TAB-NAME is the pre-evaluated `tab-name' string or `nil'.
PREFIX-P is non-nil for `disbuf-pivot-other-tab-prefix'.  When
SCOPE-FRAME is non-nil, build the plan for the frame prompt's tab step on
SCOPE-FRAME (named FRAME-NAME).

Return a plist `(:candidates LIST :preselect STR-OR-NIL :prompt STR
:caller-phrase STR)'."
  (if scope-frame
      ;; Frame prompt's tab step: scope is SCOPE-FRAME only.
      (let* ((target-scope (if (or (framep scope-frame)
                                   (frame-live-p scope-frame))
                               scope-frame
                             nil))
             (actual-frame (or target-scope (selected-frame)))
             (overrides (when (and scope-frame frame-name)
                          (list (cons actual-frame frame-name))))
             (reuse-tabs (dp-action--collect-frame-buffer-tabs
                          buffer actual-frame))
             (base (dp-tab-bar--get-candidates
                    nil :scope target-scope
                    :reusable-tabs reuse-tabs
                    :frame-name-overrides overrides))
             (cur-cand (cl-find-if
                        (lambda (c) (plist-get (nthcdr 6 c) :frame-current))
                        base))
             (reuse-cand (cl-find-if
                          (lambda (c)
                            (and (nth 1 c)
                                 (plist-get (nthcdr 6 c) :reuse)))
                          base))
             (pre (cond
                   ((and cur-cand (plist-get (nthcdr 6 cur-cand) :reuse))
                    (car cur-cand))
                   (reuse-cand (car reuse-cand))
                   (t (or (car cur-cand)
                          (dp-tab-bar--find-current-candidate
                           base target-scope)))))
             (prepared (dp-tab-bar--prepare-candidates base pre))
             (fname (substring-no-properties
                     (cond
                      ((and (stringp frame-name) (not (string-empty-p frame-name)))
                       frame-name)
                      ((or (framep actual-frame) (frame-live-p actual-frame))
                       (or (frame-parameter actual-frame 'name) "frame"))
                      (t "frame"))))
             (buf-info (dp-action--format-tab-frame-buffer-info buffer))
             (prompt (if buf-info
                         (format "Select or create tab (frame %S; caller: %s): "
                                 fname buf-info)
                       (format "Select or create tab (frame %S): " fname))))
        (list :candidates prepared
              :preselect pre
              :prompt prompt
              :caller-phrase nil))
    (let* ((sel-frame (selected-frame))
           (new-tab-only (eq effective-fn 'display-buffer-in-new-tab))
           (reusable-frames (unless (or new-tab-only prefix-p)
                              (alist-get 'reusable-frames alist)))
           (ignore-current (and (not new-tab-only)
                                (not prefix-p)
                                (alist-get 'ignore-current-tab alist)))
           (caller-reusable-tabs (when reusable-frames
                                   (dp-action--collect-reusable-tabs
                                    buffer reusable-frames)))
           (sel-reuse-tabs (dp-action--collect-frame-buffer-tabs
                            buffer sel-frame))
           (all-reusable-tabs (append caller-reusable-tabs sel-reuse-tabs))
           (base (dp-tab-bar--get-candidates
                  nil :scope nil :reusable-tabs all-reusable-tabs))
           (default-reuse-key
            (when (and caller-reusable-tabs (not new-tab-only) (not prefix-p))
              (dp-action--default-reusable-tab
               buffer reusable-frames ignore-current caller-reusable-tabs)))
           (default-reuse-cand
            (when default-reuse-key
              (cl-find-if
               (lambda (c)
                 (and (nth 1 c)
                      (eq (plist-get (nthcdr 6 c) :frame)
                          (car default-reuse-key))
                      (eql (nth 1 c) (cdr default-reuse-key))))
               base)))
           (prefix-reuse-cand
            (when prefix-p
              (cl-find-if
               (lambda (c)
                 (and (nth 1 c)
                      (plist-get (nthcdr 6 c) :reuse)
                      (not (plist-get (nthcdr 6 c) :current))))
               base)))
           (existing-tab-cand
            (when (and resolved-tab-name (not new-tab-only) (not prefix-p))
              (dp-action--find-active-tab-candidate
               base resolved-tab-name sel-frame)))
           (any-active-match
            (when resolved-tab-name
              (or (dp-action--find-active-tab-candidate
                   base resolved-tab-name sel-frame)
                  (cl-find-if
                   (lambda (c)
                     (and (nth 1 c)
                          (or (string= (nth 0 c) resolved-tab-name)
                              (string= (nth 2 c) resolved-tab-name))))
                   base))))
           (closed-match
            (when resolved-tab-name
              (cl-find-if
               (lambda (c)
                 (and (eq (plist-get (nthcdr 6 c) :kind) 'closed)
                      (string= (nth 0 c) resolved-tab-name)))
               base)))
           (ignore-suffix (if ignore-current ", ignore current tab" ""))
           preselect add-new-name prompt caller-phrase)
      (cond
       (prefix-p
        (setq prompt (dp-action--format-pivot-prompt
                      "Select or create tab" buffer)
              preselect (car prefix-reuse-cand)
              caller-phrase (dp-action--caller-primary-phrase alist)))
       (new-tab-only
        (let ((intent (if resolved-tab-name
                          (format "new tab %S" resolved-tab-name)
                        "new tab")))
          (setq prompt (dp-action--format-pivot-prompt
                        "Select or create tab" buffer intent)
                caller-phrase intent))
        (cond
         ((and resolved-tab-name (not any-active-match) (not closed-match))
          (setq add-new-name resolved-tab-name
                preselect resolved-tab-name))
         ((and resolved-tab-name closed-match)
          (setq preselect (car closed-match)))))
       (default-reuse-cand
        (let ((lbl (substring-no-properties (car default-reuse-cand))))
          (setq preselect (car default-reuse-cand)
                prompt (dp-action--format-pivot-prompt
                        "Select or create tab" buffer
                        (format "existing tab %S%s" lbl ignore-suffix))
                caller-phrase (format "existing tab %S" lbl))))
       (existing-tab-cand
        (let ((lbl (substring-no-properties (car existing-tab-cand))))
          (setq preselect (car existing-tab-cand)
                prompt (dp-action--format-pivot-prompt
                        "Select or create tab" buffer
                        (format "existing tab %S%s" lbl ignore-suffix))
                caller-phrase (format "existing tab %S" lbl))))
       ((and resolved-tab-name closed-match)
        (setq preselect (car closed-match)
              prompt (dp-action--format-pivot-prompt
                      "Select or create tab" buffer
                      (format "new tab %S%s" resolved-tab-name ignore-suffix))
              caller-phrase (format "new tab %S" resolved-tab-name)))
       ((and resolved-tab-name (not any-active-match) (not closed-match))
        (setq add-new-name resolved-tab-name
              preselect resolved-tab-name
              prompt (dp-action--format-pivot-prompt
                      "Select or create tab" buffer
                      (format "new tab %S%s" resolved-tab-name ignore-suffix))
              caller-phrase (format "new tab %S" resolved-tab-name)))
       (resolved-tab-name
        (setq prompt (dp-action--format-pivot-prompt
                      "Select or create tab" buffer
                      (format "new tab %S%s" resolved-tab-name ignore-suffix))
              caller-phrase (format "new tab %S" resolved-tab-name)))
       (t
        (setq prompt (dp-action--format-pivot-prompt
                      "Select or create tab" buffer
                      (format "new tab%s" ignore-suffix))
              caller-phrase "new tab")))
      (let* ((with-new
              (if add-new-name
                  (cons (list add-new-name nil add-new-name nil nil nil
                              :kind 'new)
                        base)
                base))
             (prepared (dp-tab-bar--prepare-candidates with-new preselect)))
        (list :candidates prepared
              :preselect preselect
              :prompt prompt
              :caller-phrase caller-phrase)))))

(defun dp-action--tab-occurrence-on-frame (candidates match frame)
  "Return the 1-based occurrence of MATCH's raw name on FRAME in CANDIDATES."
  (or (plist-get (nthcdr 6 match) :frame-occ)
      (let* ((raw-name (nth 2 match))
             (same-frame
              (sort
               (cl-remove-if-not
                (lambda (cand)
                  (and (nth 1 cand)
                       (eq (plist-get (nthcdr 6 cand) :frame) frame)
                       (string= (nth 2 cand) raw-name)))
                candidates)
               (lambda (a b) (< (nth 1 a) (nth 1 b)))))
             (pos (cl-position match same-frame :test #'eq)))
        (if pos (1+ pos) 1))))

(defun dp-action--find-fresh-tab-index (frame raw-name occurrence)
  "Return the 1-based index of the OCCURRENCE-th tab named RAW-NAME on FRAME."
  (let ((seen 0)
        (found nil))
    (cl-loop for tab in (dp-tab-bar--frame-tabs frame)
             for idx from 1
             when (string= (or (alist-get 'name tab) "") raw-name)
             do (setq seen (1+ seen))
             when (and (not found) (= seen occurrence))
             do (setq found idx))
    found))

(defun dp-action--read-and-select-tab (buffer alist &rest opts)
  "Read a tab name for BUFFER and ALIST and select or make that tab.
Optional keyword OPTS:
- `:frame' -- chosen frame when invoked from the frame prompt's tab step.
- `:frame-name' -- disambiguated name of `:frame'.
- `:effective-fn' -- `display-buffer-in-tab', `display-buffer-in-new-tab',
  or `nil'.
- `:tab-name' -- pre-evaluated `tab-name' string or `nil'.
- `:group-cell' -- cons cell memoizing `tab-group' evaluation.
- `:prefix-p' -- non-nil for `disbuf-pivot-other-tab-prefix'.

If a chosen existing tab vanishes before selection, re-prompt with the
tab prompt.  When `:frame' dies while prompting, return `frame-gone'.
Otherwise return a plist `(:type reuse|tab :frame FRAME :frame-name NAME
:tab-name TAB-NAME :tab-index IDX :prev-tab-index PREV-IDX
:other-frame-p BOOL :caller-phrase STR)'."
  (let* ((frame (plist-get opts :frame))
         (frame-name (plist-get opts :frame-name))
         (effective-fn (plist-get opts :effective-fn))
         (resolved-tab-name (plist-get opts :tab-name))
         (group-cell (or (plist-get opts :group-cell) (cons nil nil)))
         (prefix-p (plist-get opts :prefix-p))
         (start-frame (selected-frame))
         (result nil))
    (while (null result)
      (let* ((plan (dp-action--tab-prompt-plan
                    buffer alist effective-fn resolved-tab-name prefix-p
                    frame frame-name))
             (before-cands (plist-get plan :candidates))
             (preselect (plist-get plan :preselect))
             (prompt (plist-get plan :prompt))
             (caller-phrase (plist-get plan :caller-phrase))
             (raw-name
              (let ((dp-window-utility--in-prompt t)
                    (dp-tab-bar--override-candidates before-cands))
                (dp-tab-bar-read-tab-name prompt (or preselect ""))))
             (clean-name (if (stringp raw-name)
                             (substring-no-properties raw-name)
                           "")))
        (if (and frame (framep frame) (not (frame-live-p frame)))
            (setq result 'frame-gone)
          (let* ((match (and (not (string-empty-p clean-name))
                             (assoc-string clean-name before-cands)))
                 (was-existing (and match (nth 1 match))))
            (if was-existing
                (let* ((meta (nthcdr 6 match))
                       (chosen-frame (or (plist-get meta :frame)
                                         (selected-frame)))
                       (chosen-frame-name
                        (or (plist-get meta :frame-name)
                            frame-name
                            (and (framep chosen-frame)
                                 (frame-parameter chosen-frame 'name))
                            "frame"))
                       (chosen-raw-name (nth 2 match))
                       (occ (dp-action--tab-occurrence-on-frame
                             before-cands match chosen-frame)))
                  (cond
                   ((and (framep chosen-frame)
                         (not (frame-live-p chosen-frame)))
                    (if (and frame (eq chosen-frame frame))
                        (setq result 'frame-gone)
                      (message "disbuf-pivot: chosen frame is no longer live")))
                   (t
                    (let ((fresh-idx (dp-action--find-fresh-tab-index
                                      chosen-frame chosen-raw-name occ)))
                      (if (not fresh-idx)
                          (message "disbuf-pivot: chosen tab is no longer present")
                        (let* ((fresh-entry
                                (list clean-name fresh-idx chosen-raw-name
                                      nil nil nil
                                      :frame chosen-frame
                                      :frame-name chosen-frame-name
                                      :kind 'active))
                               (chosen-tabs (dp-tab-bar--frame-tabs chosen-frame))
                               (prev-tab-idx
                                (when-let* ((cur0 (tab-bar--current-tab-index
                                                   chosen-tabs)))
                                  (1+ cur0)))
                               (same-name-count
                                (cl-count-if
                                 (lambda (tab)
                                   (string= (or (alist-get 'name tab) "")
                                            chosen-raw-name))
                                 chosen-tabs))
                               (display-tab-name
                                (if (or (> same-name-count 1) (> occ 1))
                                    (if (= occ 1)
                                        chosen-raw-name
                                      (format "%s<%d>" chosen-raw-name occ))
                                  chosen-raw-name)))
                          (let ((dp-window-utility--in-prompt t))
                            (dp-tab-bar-select-tab
                             buffer alist clean-name (list fresh-entry)))
                          (setq result
                                (list :type 'reuse
                                      :frame chosen-frame
                                      :frame-name chosen-frame-name
                                      :tab-name display-tab-name
                                      :tab-index fresh-idx
                                      :prev-tab-index prev-tab-idx
                                      :other-frame-p
                                      (not (eq chosen-frame start-frame))
                                      :caller-phrase caller-phrase))))))))
              ;; New tab: empty name, (new), (closed), or unmatched name.
              (let* ((tab-alist (dp-action--resolve-tab-group-alist
                                 buffer alist group-cell))
                     (dp-window-utility--in-prompt t)
                     (dp-tab-prompt-scope nil))
                (dp-tab-bar-select-tab buffer tab-alist clean-name before-cands)
                (setq result
                      (list :type 'tab
                            :frame (selected-frame)
                            :tab-name clean-name
                            :caller-phrase caller-phrase))))))))
    result))

(defun dp-action--target-dispatch-default (buffer frame)
  "Compute `(DEFAULT-SPEC . WINDOW-FACTS)' for an existing target on FRAME.
Default is the first displayable window displaying BUFFER in FRAME's
window label scope, else FRAME's displayable selected window, else `nil'
with the window fact \"selected window cannot display\"."
  (let* ((scope-wins (dp-window-utility--scope-windows frame))
         (reuse-wins
          (cl-remove-if-not
           (lambda (w)
             (and (eq (window-buffer w) buffer)
                  (dp-window-utility-displayable-p w buffer)))
           scope-wins))
         (sel (if (framep frame)
                  (frame-selected-window frame)
                (selected-window)))
         (sel-displayable (dp-window-utility-displayable-p sel buffer))
         (default-spec
          (cond
           (reuse-wins (list :window (car reuse-wins) :role "reuse"))
           (sel-displayable (list :window sel :role "selected window"))
           (t nil)))
         (facts
          (delq nil
                (list (when reuse-wins
                        (dp-action--format-window-list-fact reuse-wins frame))
                      (unless sel-displayable
                        "selected window cannot display")))))
    (cons default-spec facts)))

(defun dp-action--display-in-tab (buffer alist &optional display-type &rest opts)
  "Display BUFFER in the selected tab for DISPLAY-TYPE and ALIST.
When DISPLAY-TYPE is `tab' (a newly made tab), display directly in the
selected window with `window--display-buffer' type `tab' and no dispatch
prompt.  Otherwise (an existing tab or frame target), run the dispatch
prompt via `disbuf-pivot-window-utility-dispatch-prompt' with default
set to the first displayable window displaying BUFFER, else the
displayable selected window, else `nil' (which offers
`disbuf-pivot-window-utility-split-fair' when present in
`disbuf-pivot-split-actions' and zero eligible and at least one
splittable window exist, else no dispatch prompt default, with
`Fact: selected window cannot display'), \"Use caller intent\" inactive,
and optional header info from OPTS:
- `:placement-path' -- `Path:' string (e.g. `tab \"T\"', `frame \"F\"',
  or `frame \"F\" > tab \"T\"').
- `:primary-phrase' -- caller intent primary phrase.
- `:caller-fns' -- caller's complete function list.
- `:include-inhibit-same' -- non-nil to include non-caller
  `inhibit-same-window' in source-labeled entries.
- `:include-reusable-frames' -- non-nil to include non-default
  `reusable-frames' phrasing in header info.
- `:prefix-p' -- non-nil when running for a package prefix command.
- `:restore-window' -- original window to restore when
  `disbuf-pivot-action-select' is `nil' and that window remains live.

Return `(WINDOW . TYPE)', `(fail . fail)' when left undisplayed or a
display primitive returns nil, `(frame-gone . nil)' if the target frame
died, or `nil' on a nil choice or in a cannot-prompt context."
  (if (eq display-type 'tab)
      (let ((shown (dp-action--display-in-window
                    buffer (selected-window) 'tab alist)))
        (if (eq shown 'fail)
            (cons 'fail 'fail)
          (cons shown 'tab)))
    (let* ((orig-frame (selected-frame))
           (answering (selected-window))
           (restore-win (or (plist-get opts :restore-window) answering))
           (placement-path (plist-get opts :placement-path))
           (primary-phrase (plist-get opts :primary-phrase))
           (caller-fns (plist-get opts :caller-fns))
           (include-inhibit (plist-get opts :include-inhibit-same))
           (include-reusable (plist-get opts :include-reusable-frames))
           (prefix-p (plist-get opts :prefix-p))
           (sources (dp-action--alist-entry-sources alist))
           (feedback nil)
           (done nil)
           (outcome nil))
      (while (not done)
        (if (not (frame-live-p orig-frame))
            (progn
              (message "disbuf-pivot: chosen frame is no longer live")
              (setq outcome '(frame-gone . nil)
                    done t))
          (let* ((default-and-facts (dp-action--target-dispatch-default
                                     buffer orig-frame))
                 (default-spec (car default-and-facts))
                 (facts (cdr default-and-facts))
                 (header-info
                  (if (or primary-phrase placement-path facts)
                      (dp-action--build-header-info
                       (or primary-phrase "tab")
                       caller-fns alist facts include-inhibit placement-path
                       include-reusable prefix-p buffer)
                    (when-let* ((cbuf (dp-window-utility--format-caller-buffer-info
                                       buffer)))
                      (list :caller-buffer (concat "Caller buffer: " cbuf)))))
                 (fb feedback)
                 (res (progn
                        (setq feedback nil)
                        (dp-window-utility-dispatch-prompt
                         buffer alist
                         :header-info header-info
                         :default default-spec
                         :sources sources
                         :caller-action
                         (list :label "Use caller intent"
                               :action nil
                               :inactive-reason
                               (if prefix-p
                                   "package prefix command overrides caller intent"
                                 "tab or frame target already chosen"))
                         :initial-feedback fb))))
            (if (not (frame-live-p orig-frame))
                (progn
                  (message "disbuf-pivot: chosen frame is no longer live")
                  (setq outcome '(frame-gone . nil)
                        done t))
              (pcase (plist-get res :action)
                ('window
                 (let* ((win (plist-get res :window))
                        (eff (plist-get res :alist))
                        (disp-alist (if (eq win answering)
                                        (cons '(inhibit-same-window . nil) eff)
                                      eff)))
                   (if (window-live-p win)
                       (let ((shown (dp-action--display-in-window
                                     buffer win 'reuse disp-alist)))
                         (if (eq shown 'fail)
                             (setq outcome (cons 'fail 'fail)
                                   done t)
                           (dp-action--apply-selection
                            shown (if (window-live-p restore-win)
                                      restore-win
                                    answering))
                           (setq outcome (cons shown 'reuse)
                                 done t)))
                     (setq feedback
                           "disbuf-pivot: chosen window is no longer live")
                     (message "%s" feedback))))
                ('split
                 (let ((win (plist-get res :window))
                       (eff (plist-get res :alist)))
                   (if (window-live-p win)
                       (let ((shown (dp-action--display-in-window
                                     buffer win 'window eff)))
                         (if (eq shown 'fail)
                             (setq outcome (cons 'fail 'fail)
                                   done t)
                           (dp-action--apply-selection
                            shown (if (window-live-p restore-win)
                                      restore-win
                                    answering))
                           (setq outcome (cons shown 'window)
                                 done t)))
                     (setq feedback
                           "disbuf-pivot: chosen window is no longer live")
                     (message "%s" feedback))))
                ('leave-undisplayed
                 (setq outcome (cons 'fail 'fail)
                       done t))
                ('bypass
                 (setq dp-action--bypassed t
                       outcome nil
                       done t))
                (_
                 (setq outcome nil
                       done t)))))))
      outcome)))

(defun dp-action--restore-pre-pivot-context
    (frame tab-index window alist
           &optional switched-frame switched-tab
           target-frame target-prev-tab-index target-tab-index)
  "Restore original FRAME, 1-based TAB-INDEX, and WINDOW after bypass or abort.
Honors `inhibit-switch-frame' in ALIST when switching back to FRAME,
guards nested displays and tab-bar history with
`disbuf-pivot-window-utility--in-prompt' and
`disbuf-pivot-tab-bar--in-progress', and restores only live targets.
SWITCHED-FRAME and SWITCHED-TAB force restoring FRAME or TAB-INDEX even
when frame or tab selection functions are stubbed.  When TARGET-FRAME is
a live frame different from FRAME whose active tab switched from
TARGET-PREV-TAB-INDEX to TARGET-TAB-INDEX, restore TARGET-FRAME's tab
before returning to FRAME."
  (let ((dp-window-utility--in-prompt t)
        (dp-tab-bar--in-progress t))
    (when (and target-frame
               (not (eq target-frame frame))
               (frame-live-p target-frame)
               (integerp target-prev-tab-index)
               (not (eql target-prev-tab-index target-tab-index)))
      (let ((target-tabs (dp-tab-bar--frame-tabs target-frame)))
        (when (<= 1 target-prev-tab-index (length target-tabs))
          (if (eq target-frame (selected-frame))
              (tab-bar-select-tab target-prev-tab-index)
            (when (framep target-frame)
              (with-selected-frame target-frame
                (tab-bar-select-tab target-prev-tab-index)))))))
    (when (and frame (frame-live-p frame))
      (when (or switched-frame (not (eq frame (selected-frame))))
        (if (alist-get 'inhibit-switch-frame alist)
            (select-frame frame)
          (select-frame-set-input-focus frame)))
      (when (integerp tab-index)
        (let* ((tabs (dp-tab-bar--frame-tabs frame))
               (cur0 (tab-bar--current-tab-index tabs)))
          (when (and (<= 1 tab-index (length tabs))
                     (or switched-tab
                         (and (integerp cur0)
                              (not (eql cur0 (1- tab-index))))))
            (tab-bar-select-tab tab-index))))
      (when (and (window-live-p window)
                 (eq (window-frame window) frame)
                 (or switched-frame switched-tab
                     (not (eq window (selected-window)))))
        (select-window window)))))

(defun dp-action-tab (buffer alist)
  "Display BUFFER in a tab via the tab prompt using ALIST.
Prompts with the selected frame as tab prompt scope (never reading
`disbuf-pivot-tab-prompt-scope'), adding every reusable tab from
`reusable-frames' for `display-buffer-in-tab' (ignoring
`ignore-current-tab' when gathering candidates and honoring it for the
tab prompt default) and marking any offered tab displaying BUFFER with
`(reuse)'.  For `disbuf-pivot-other-tab-prefix', remains strictly scoped
to the selected frame and preselects the first non-current `(reuse)'
tab, if any.  Evaluates function-valued `tab-name' and `tab-group' at
most once per display call.

Choosing an existing tab enables `tab-bar-mode' when `tab-bar-show' is
non-nil, selects that tab (and its frame if on another frame), and runs
the dispatch prompt inside it; pressing the bypass key (`M-b') or
aborting (`C-g') in that dispatch prompt restores the original frame,
tab, and window before returning `nil' or re-signaling `quit'.
Choosing a new tab binds `tab-bar-new-tab-choice' to `t', makes the tab,
and displays BUFFER in its selected window with `window--display-buffer'
type `tab' and no dispatch prompt.

Return `(WINDOW . TYPE)', `(fail . fail)', or `nil' on a nil choice or
in a cannot-prompt context."
  (unless (dp-window-utility-cannot-prompt-p)
    (let* ((start-frame (selected-frame))
           (start-window (selected-window))
           (start-tab-index
            (when-let* ((tabs (dp-action--existing-frame-tabs start-frame))
                        (cur0 (tab-bar--current-tab-index tabs)))
              (1+ cur0)))
           (prefix-p (eq dp-action--prefix-kind 'other-tab))
           (caller-fns (or dp-action--full-fns
                           (dp-action--functions dp-action--action)))
           (eff-fn
            (or dp-action--effective-fn
                (unless prefix-p
                  (or (cl-find-if (lambda (f) (memq f dp-action--tab-functions))
                                  caller-fns)
                      'display-buffer-in-tab))))
           (raw-tab-name (unless prefix-p (alist-get 'tab-name alist)))
           (evaled-tab-name (when raw-tab-name
                              (dp-action--eval-tab-entry
                               raw-tab-name buffer alist)))
           (resolved-tab-name (and (stringp evaled-tab-name)
                                   (not (string-empty-p evaled-tab-name))
                                   (substring-no-properties evaled-tab-name)))
           (group-cell (cons nil nil))
           (done nil)
           (outcome nil))
      (while (not done)
        (let* ((tab-res (dp-action--read-and-select-tab
                         buffer alist
                         :effective-fn eff-fn
                         :tab-name resolved-tab-name
                         :group-cell group-cell
                         :prefix-p prefix-p))
               (tab-type (plist-get tab-res :type)))
          (if (eq tab-type 'tab)
              (setq outcome (dp-action--display-in-tab buffer alist 'tab)
                    done t)
            (let* ((other-frame-p (plist-get tab-res :other-frame-p))
                   (target-frame (plist-get tab-res :frame))
                   (tab-name (plist-get tab-res :tab-name))
                   (frame-name (plist-get tab-res :frame-name))
                   (path (if other-frame-p
                             (format "frame %S > tab %S" frame-name tab-name)
                           (format "tab %S" tab-name)))
                   (primary
                    (cond
                     (prefix-p (dp-action--caller-primary-phrase alist))
                     ((and caller-fns
                           (not (memq (car caller-fns) dp-action--tab-functions)))
                      (dp-action--function-effect-phrase
                       (car caller-fns) (cdr-safe dp-action--action)))
                     (t (or (plist-get tab-res :caller-phrase)
                            (if (eq eff-fn 'display-buffer-in-new-tab)
                                "new tab"
                              "existing tab")))))
                   (include-inhibit
                    (and (not prefix-p)
                         (cl-some (lambda (f) (memq f dp-action--reuse-functions))
                                  caller-fns)))
                   (include-reusable
                    (and (not prefix-p)
                         (or (eq eff-fn 'display-buffer-in-tab)
                             (and (cl-some
                                   (lambda (f) (memq f dp-action--reuse-functions))
                                   caller-fns)
                                  t)))))
              (cl-flet ((restore-tab-ctx ()
                          (dp-action--restore-pre-pivot-context
                           start-frame start-tab-index start-window alist
                           other-frame-p
                           (and (not other-frame-p)
                                (integerp start-tab-index)
                                (not (eql (plist-get tab-res :tab-index)
                                          start-tab-index)))
                           target-frame
                           (plist-get tab-res :prev-tab-index)
                           (plist-get tab-res :tab-index))))
                (let ((res
                       (condition-case nil
                           (dp-action--display-in-tab
                            buffer alist 'reuse
                            :placement-path path
                            :primary-phrase primary
                            :caller-fns caller-fns
                            :include-inhibit-same include-inhibit
                            :include-reusable-frames include-reusable
                            :prefix-p prefix-p
                            :restore-window (or dp-action--prefix-orig-window
                                                start-window))
                         (quit
                          (restore-tab-ctx)
                          (signal 'quit nil)))))
                  (if (eq (car-safe res) 'frame-gone)
                      (if (and other-frame-p
                               (framep target-frame)
                               (not (frame-live-p target-frame))
                               (frame-live-p start-frame))
                          (select-frame start-frame)
                        (setq outcome (cons 'fail 'fail)
                              done t))
                    (when (null res)
                      (restore-tab-ctx))
                    (setq outcome res
                          done t))))))))
      outcome)))

(defun dp-action--frames (alist &optional ignore-predicate)
  "Return the live visible top-level frames the frame prompt can offer.
Unless IGNORE-PREDICATE is non-nil, a `frame-predicate' entry in ALIST
filters them, as it does for `display-buffer-use-some-frame'.  Child
frames and minibuffer-only frames are excluded."
  (let ((frames
         (cl-remove-if-not
          (lambda (frame)
            (and (frame-live-p frame)
                 (eq (frame-visible-p frame) t)
                 (not (frame-parent frame))
                 (not (eq (frame-parameter frame 'minibuffer) 'only))))
          (frame-list)))
        (predicate (unless ignore-predicate
                     (alist-get 'frame-predicate alist))))
    (if (functionp predicate)
        (cl-remove-if-not predicate frames)
      frames)))

(defun dp-action--frame-candidates (frames)
  "Return (NAME . FRAME) for FRAMES, disambiguating repeated frame names.
A frame without a name is `frame'; a repeated frame name gets `<N>'
appended, as the tab prompt does for repeated tab names."
  (mapcar (lambda (pair) (cons (cdr pair) (car pair)))
          (dp-tab-bar--disambiguate-frame-names frames)))

(defun dp-action--ask-tab-p (&optional frame)
  "Return non-nil when the frame prompt should run the tab prompt on FRAME.
Ask when `tab-bar-mode' is active, so the prompt can make a new tab even
when FRAME has one tab.  Also ask when FRAME already has more than one
tab."
  (or (bound-and-true-p tab-bar-mode)
      (> (length (dp-action--existing-frame-tabs
                  (when (or (framep frame) (frame-live-p frame)) frame)))
         1)))

(defun dp-action--select-preselected-frame (frames alist)
  "Return the preselected existing frame for `display-buffer-use-some-frame'.
FRAMES is the list of offered live visible top-level frames already
filtered by `frame-predicate' from ALIST."
  (if (functionp (alist-get 'frame-predicate alist))
      (car frames)
    (let ((sel (selected-frame)))
      (cl-find-if
       (lambda (f)
         (and (not (eq f sel))
              (if (framep f) (get-lru-window f) t)))
       frames))))

(defun dp-action--frame (buffer alist)
  "Display BUFFER in a frame via the frame prompt using ALIST.
Offers live visible top-level frames (filtered by `frame-predicate' for
tab or frame intents and unfiltered for
`disbuf-pivot-other-frame-prefix') with repeated frame names
disambiguated and frame candidate annotations `(current)', `(reuse)', or
`(current, reuse)'.
`display-buffer-use-some-frame' and `disbuf-pivot-other-frame-prefix'
place their preselected existing frame first in the candidate list and
expose it on `M-n' while keeping `completing-read' DEF empty;
`display-buffer-pop-up-frame' and `pop-up-frames' have no frame prompt
default.

Choosing an existing frame selects or focuses it (honoring
`inhibit-switch-frame'), runs the tab prompt when `tab-bar-mode' is
active or the frame has more than one tab (using the chosen frame as tab
prompt scope), and runs the dispatch prompt inside the chosen existing
tab — or displays directly in the selected window of a newly made tab
with type `tab'.  Aborting (`C-g') in the frame prompt's tab step, or
pressing the bypass key (`M-b') or aborting (`C-g') in the dispatch
prompt, restores the original frame, tab, and window before returning
`nil' or re-signaling `quit'.  Choosing an empty or new frame name makes
a new frame (merging a new name into `pop-up-frame-parameters') and
displays BUFFER in its selected window with type `frame'.

Return the window, `fail', or `nil' on a nil choice or in a
cannot-prompt context."
  (unless (dp-window-utility-cannot-prompt-p)
    (let* ((start-frame (selected-frame))
           (start-window (selected-window))
           (start-tab-index
            (when-let* ((tabs (dp-action--existing-frame-tabs start-frame))
                        (cur0 (tab-bar--current-tab-index tabs)))
              (1+ cur0)))
           (prefix-p (eq dp-action--prefix-kind 'other-frame))
           (caller-fns (or dp-action--full-fns
                           (dp-action--functions dp-action--action)))
           (eff-fn
            (or dp-action--effective-fn
                (unless prefix-p
                  (or (cl-find-if (lambda (f) (memq f dp-action--frame-functions))
                                  caller-fns)
                      (and (window--pop-up-frames alist)
                           'display-buffer-pop-up-frame)))))
           (use-some-p (eq eff-fn 'display-buffer-use-some-frame))
           (new-frame-p (eq eff-fn 'display-buffer-pop-up-frame))
           (group-cell (cons nil nil))
           (done nil)
           (outcome nil))
      (while (not done)
        (let* ((sel-frame (selected-frame))
               (frames (dp-action--frames alist prefix-p))
               (candidates (dp-action--frame-candidates frames))
               (reuse-set
                (let ((ht (make-hash-table :test 'eq)))
                  (dolist (f frames)
                    (when (dp-action--frame-displays-buffer-p buffer f)
                      (puthash f t ht)))
                  ht))
               (preselect-frame
                (cond
                 (prefix-p
                  (cl-find-if
                   (lambda (f)
                     (and (not (eq f sel-frame))
                          (gethash f reuse-set)))
                   frames))
                 (use-some-p
                  (dp-action--select-preselected-frame frames alist))))
               (preselect-pair (when preselect-frame
                                 (rassq preselect-frame candidates)))
               (preselect-name (car preselect-pair)))
          (when preselect-pair
            (setq candidates
                  (cons preselect-pair (delq preselect-pair candidates))))
          (let* ((names (mapcar #'car candidates))
                 (param-name
                  (let ((pn (alist-get
                             'name (alist-get 'pop-up-frame-parameters alist))))
                    (and (stringp pn) (not (string-empty-p pn))
                         (substring-no-properties pn))))
                 (prompt-intent
                  (cond
                   ((or prefix-p (and (not use-some-p) (not new-frame-p)))
                    nil)
                   (use-some-p
                    (if preselect-name
                        (format "existing frame %S"
                                (substring-no-properties preselect-name))
                      "existing frame"))
                   (param-name
                    (format "new frame %S" param-name))
                   (t "new frame")))
                 (prompt (dp-action--format-pivot-prompt
                          "Select or create frame" buffer prompt-intent))
                 (sort-fn (dp-tab-bar--make-order-sort-fn names))
                 (affix-fn (dp-action--frame-affixation-fn
                            candidates reuse-set sel-frame))
                 (raw-name
                  (let ((dp-window-utility--in-prompt t)
                        (marginalia-annotators
                         (if dp-tab-bar-disable-marginalia
                             nil
                           (bound-and-true-p marginalia-annotators))))
                    (dp-tab-bar--completing-read-with-preselect
                     prompt names preselect-name nil
                     (list :display-sort-function sort-fn
                           :cycle-sort-function sort-fn
                           :affixation-function affix-fn))))
                 (name (if (stringp raw-name)
                           (substring-no-properties raw-name)
                         ""))
                 (entry (and (not (string-empty-p name))
                             (assoc-string name candidates)))
                 (frame (cdr entry))
                 (chosen-frame-name (car entry)))
            (cond
             ((and frame (framep frame) (not (frame-live-p frame)))
              (message "disbuf-pivot: chosen frame is no longer live"))
             (frame
              (let ((tab-res nil)
                    (asked-tab nil))
                (cl-flet ((restore-frame-ctx ()
                            (let ((orig-start-tab
                                   (or (and (eq frame start-frame)
                                            asked-tab
                                            (plist-get tab-res :prev-tab-index))
                                       start-tab-index)))
                              (dp-action--restore-pre-pivot-context
                               start-frame orig-start-tab start-window alist
                               (not (eq frame start-frame))
                               (and (eq frame start-frame)
                                    asked-tab
                                    (integerp orig-start-tab)
                                    (plist-get tab-res :tab-index)
                                    (not (eql (plist-get tab-res :tab-index)
                                              orig-start-tab)))
                               (and asked-tab frame)
                               (and asked-tab (plist-get tab-res :prev-tab-index))
                               (and asked-tab (plist-get tab-res :tab-index))))))
                  (condition-case nil
                      (progn
                        (let ((dp-window-utility--in-prompt t))
                          (if (alist-get 'inhibit-switch-frame alist)
                              (select-frame frame)
                            (select-frame-set-input-focus frame))
                          (when (dp-action--ask-tab-p frame)
                            (setq asked-tab t
                                  tab-res (dp-action--read-and-select-tab
                                           buffer alist
                                           :frame frame
                                           :frame-name chosen-frame-name
                                           :group-cell group-cell))))
                        (cond
                         ((or (eq tab-res 'frame-gone)
                              (and (framep frame) (not (frame-live-p frame))))
                          (when (and (not (eq (selected-frame) start-frame))
                                     (frame-live-p start-frame))
                            (let ((dp-window-utility--in-prompt t))
                              (select-frame start-frame)))
                          (message "disbuf-pivot: chosen frame is no longer live"))
                         ((and asked-tab (eq (plist-get tab-res :type) 'tab))
                          (let ((res (dp-action--display-in-tab
                                      buffer alist 'tab)))
                            (setq outcome (and res (car res))
                                  done t)))
                         (t
                          (let* ((path (if asked-tab
                                           (format "frame %S > tab %S"
                                                   chosen-frame-name
                                                   (plist-get tab-res :tab-name))
                                         (format "frame %S" chosen-frame-name)))
                                 (primary
                                  (cond
                                   (prefix-p
                                    (dp-action--caller-primary-phrase alist))
                                   ((and caller-fns
                                         (not (memq (car caller-fns)
                                                    dp-action--frame-functions)))
                                    (dp-action--function-effect-phrase
                                     (car caller-fns)
                                     (cdr-safe dp-action--action)))
                                   (use-some-p
                                    (if preselect-name
                                        (format "existing frame %S"
                                                preselect-name)
                                      "existing frame"))
                                   (new-frame-p
                                    (if param-name
                                        (format "new frame %S" param-name)
                                      "new frame"))
                                   (t (dp-action--caller-primary-phrase alist))))
                                 (include-inhibit
                                  (and (not prefix-p)
                                       (or use-some-p
                                           (cl-some
                                            (lambda (f)
                                              (memq f dp-action--reuse-functions))
                                            caller-fns))))
                                 (include-reusable
                                  (and (not prefix-p)
                                       (and (cl-some
                                             (lambda (f)
                                               (memq f dp-action--reuse-functions))
                                             caller-fns)
                                            t)))
                                 (result
                                  (dp-action--display-in-tab
                                   buffer alist 'reuse
                                   :placement-path path
                                   :primary-phrase primary
                                   :caller-fns caller-fns
                                   :include-inhibit-same include-inhibit
                                   :include-reusable-frames include-reusable
                                   :prefix-p prefix-p
                                   :restore-window
                                   (or dp-action--prefix-orig-window
                                       start-window))))
                            (if (eq (car-safe result) 'frame-gone)
                                (when (and (not (eq (selected-frame) start-frame))
                                           (frame-live-p start-frame))
                                  (let ((dp-window-utility--in-prompt t))
                                    (select-frame start-frame)))
                              (when (null result)
                                (restore-frame-ctx))
                              (setq outcome (and result (car result))
                                    done t))))))
                    (quit
                     (restore-frame-ctx)
                     (signal 'quit nil))))))
             (t
              (let ((dp-window-utility--in-prompt t))
                (let* ((frame-alist
                        (if (string-empty-p name)
                            alist
                          (let* ((orig-params
                                  (alist-get 'pop-up-frame-parameters alist))
                                 (merged-params
                                  (cons (cons 'name name)
                                        (assq-delete-all
                                         'name (copy-alist orig-params)))))
                            (cons (cons 'pop-up-frame-parameters merged-params)
                                  alist))))
                       (window (display-buffer-pop-up-frame buffer frame-alist)))
                  (when (and window
                             (not (string-empty-p name))
                             (not (equal (frame-parameter
                                          (window-frame window) 'name)
                                         name)))
                    (set-frame-parameter (window-frame window) 'name name))
                  (setq outcome
                        (or window
                            (progn
                              (message
                               "disbuf-pivot: display-buffer-pop-up-frame returned nil")
                              'fail))
                        done t))))))))
      outcome)))

;;; Effective-intent classifier and dispatch (Sections 3, 4, 9)

(defun dp-action-choose-window (buffer alist)
  "Display BUFFER via the synchronous dispatch prompt for no-preference calls.
Runs `disbuf-pivot-window-utility-dispatch-prompt' for BUFFER and ALIST
with no-preference header info and window facts.  A chosen window
displays BUFFER with `window--display-buffer' type `reuse' (binding
`inhibit-same-window' to `nil' if the selected window is chosen); a
split action displays BUFFER in the new window with type `window'.
\"Use caller intent\" runs the caller's function list under the
recursion guard; \"Leave undisplayed\" returns `fail'; \"Bypass pivot\"
returns `nil'.  `disbuf-pivot-action-select' controls post-choice window
selection."
  (let* ((answering (selected-window))
         (caller-fns (dp-action--functions dp-action--action))
         (caller-action
          (if caller-fns
              '(:label "Use caller intent" :action caller-intent)
            '(:label "Use caller intent"
              :action nil
              :inactive-reason "caller supplied no action functions")))
         (include-reusable (dp-action--run-includes-reuse-p))
         (reuse-alist (if include-reusable
                          alist
                        (cons '(reusable-frames . nil) alist)))
         (reuse (dp-action--find-reuse-windows buffer reuse-alist))
         (facts (delq nil
                      (list (when reuse
                              (dp-action--format-window-list-fact (cdr reuse)))
                            (when (dp-window-utility-cannot-display-p
                                   answering buffer)
                              "selected window cannot display"))))
         (header (dp-action--build-header-info
                  "no preference" caller-fns alist facts nil nil
                  include-reusable nil buffer)))
    (dp-action--prompt-and-display
     buffer alist
     :header-info header
     :caller-action caller-action
     :reuse-matches (cdr-safe reuse)
     :refresh-facts
     (lambda ()
       (let ((live (cl-remove-if-not #'window-live-p (cdr-safe reuse))))
         (delq nil
               (list (when live
                       (dp-action--format-window-list-fact live))
                     (when (dp-window-utility-cannot-display-p
                            (selected-window) buffer)
                       "selected window cannot display"))))))))

(defun dp-action--next-runnable-fallback (remaining alist)
  "Return the next runnable function after `(car REMAINING)', or `nil'.
Skips `display-buffer-no-window' when `allow-no-window' is `nil' in ALIST."
  (let ((allow-no-window (alist-get 'allow-no-window alist)))
    (cl-find-if (lambda (fn)
                  (or allow-no-window
                      (not (eq fn 'display-buffer-no-window))))
                (cdr remaining))))

(defun dp-action--handle-same-window
    (buffer alist caller-fns &optional primary-phrase remaining)
  "Handle `display-buffer-same-window' intent for BUFFER, ALIST, CALLER-FNS.
PRIMARY-PHRASE defaults to \"same window\" when omitted.  REMAINING is
the suffix of the caller's function list starting at
`display-buffer-same-window'; when no runnable function follows in the
caller's fallback chain (skipping inapplicable
`display-buffer-no-window'), mark \"Use caller intent\" inactive with
its rationale.  When `inhibit-same-window' is `nil' and the selected
window is a live non-dedicated side window, return `nil' (Respect)
without consulting `disbuf-pivot-same-window'.  Same-window conflicts
have no dispatch prompt default across all prompting subcases; when
`inhibit-same-window' is `nil' and the selected window is undisplayable,
the dispatch prompt default is \"Use caller intent\" with the next
runnable fallback function's effect when one exists."
  (let* ((win (selected-window))
         (displayable (dp-window-utility-displayable-p win buffer))
         (inhibit-same (alist-get 'inhibit-same-window alist))
         (phrase (or primary-phrase "same window"))
         (include-reusable
          (and (cl-some (lambda (f) (memq f dp-action--reuse-functions))
                        caller-fns)
               t))
         (next-fallback (dp-action--next-runnable-fallback
                         (or remaining caller-fns) alist))
         (fallback-effect
          (when next-fallback
            (dp-action--function-effect-phrase
             next-fallback (cdr-safe dp-action--action))))
         (make-caller-action
          (lambda (reason)
            (if next-fallback
                '(:label "Use caller intent" :action caller-intent)
              (list :label "Use caller intent"
                    :action nil
                    :inactive-reason reason)))))
    (cond
     ;; Live non-dedicated side window, not inhibited: Respect (return nil)
     ;; without consulting `disbuf-pivot-same-window'.
     ((and (not inhibit-same)
           (window-live-p win)
           (not (window-minibuffer-p win))
           (window-parameter win 'window-side)
           (not (window-dedicated-p win)))
      nil)
     ;; Clean same-window: selected displayable and not inhibited.
     ((and displayable (not inhibit-same))
      (if (dp-action--policy-auto-p dp-same-window buffer dp-action--action)
          (dp-action--display-in-window buffer win 'reuse alist)
        (let ((header (dp-action--build-header-info
                       phrase caller-fns alist nil nil nil include-reusable
                       nil buffer)))
          (dp-action--prompt-and-display
           buffer alist
           :header-info header
           :default (list :window win :role "same window")
           :caller-action
           (if (window-dedicated-p win)
               (funcall make-caller-action "selected window is dedicated")
             '(:label "Use caller intent" :action caller-intent))
           :refresh-facts
           (lambda ()
             (when (dp-window-utility-cannot-display-p
                    (selected-window) buffer)
               '("selected window cannot display")))))))
     ;; Conflict: same-window + inhibit-same-window.
     (inhibit-same
      (let* ((src (dp-action--alist-entry-source 'inhibit-same-window alist))
             (conflict-msg
              (if src
                  (format "disbuf-pivot: same-window conflict (%s: inhibit same window)"
                          src)
                "disbuf-pivot: same-window conflict (caller: inhibit same window)")))
        (message "%s" conflict-msg)
        (cond
         ((and displayable (eq dp-same-window-conflict 'same-window))
          (dp-action--display-in-window
           buffer win 'reuse (cons '(inhibit-same-window . nil) alist)))
         (displayable
          (let ((header (dp-action--build-header-info
                         phrase caller-fns alist nil t nil include-reusable
                         nil buffer)))
            (dp-action--prompt-and-display
             buffer alist
             :header-info header
             :default nil
             :no-split-default t
             :caller-action
             (funcall make-caller-action
                      "inhibit-same-window conflicts with display-buffer-same-window")
             :initial-feedback conflict-msg)))
         (t
          (let ((header (dp-action--build-header-info
                         phrase caller-fns alist
                         '("selected window cannot display") t nil
                         include-reusable nil buffer)))
            (dp-action--prompt-and-display
             buffer alist
             :header-info header
             :default nil
             :no-split-default t
             :caller-action
             (funcall make-caller-action
                      "selected window cannot display and inhibit-same-window is set")
             :initial-feedback conflict-msg
             :refresh-facts
             (lambda ()
               (when (dp-window-utility-cannot-display-p
                      (selected-window) buffer)
                 '("selected window cannot display")))))))))
     ;; Selected window undisplayable, no inhibit-same-window.
     (t
      (let ((header (dp-action--build-header-info
                     phrase caller-fns alist
                     '("selected window cannot display") nil nil
                     include-reusable nil buffer)))
        (dp-action--prompt-and-display
         buffer alist
         :header-info header
         :default (when next-fallback
                    (list :action 'caller-intent :effect fallback-effect))
         :caller-action
         (funcall make-caller-action "selected window cannot display")
         :refresh-facts
         (lambda ()
           (when (dp-window-utility-cannot-display-p
                  (selected-window) buffer)
             '("selected window cannot display")))))))))

(defun dp-action--handle-previous-window
    (buffer alist caller-fns &optional primary-phrase remaining)
  "Handle `display-buffer-in-previous-window' for BUFFER, ALIST, CALLER-FNS.
PRIMARY-PHRASE overrides the primary intent phrase when reached via a
fallback chain.  REMAINING is the suffix of the caller's function list
starting at `display-buffer-in-previous-window'."
  (let* ((prev (dp-action--find-previous-windows buffer alist))
         (phrase (or primary-phrase
                     (dp-action--function-effect-phrase
                      'display-buffer-in-previous-window
                      (cdr-safe dp-action--action)))))
    (if prev
        (let* ((preferred (plist-get prev :preferred))
               (same-frame (eq (window-frame preferred) (selected-frame)))
               (frame-name (or (frame-parameter (window-frame preferred) 'name)
                               "frame"))
               (caller-action
                (if same-frame
                    '(:label "Use caller intent" :action caller-intent)
                  (list :label (format "Reuse in frame %S" frame-name)
                        :action 'reuse-other-frame)))
               (default-spec (if same-frame
                                 (list :window preferred :role "previous window")
                               '(:action reuse-other-frame)))
               (header (dp-action--build-header-info
                        phrase caller-fns alist nil t nil t nil buffer)))
          (dp-action--prompt-and-display
           buffer alist
           :header-info header
           :default default-spec
           :caller-action caller-action
           :reuse-window preferred))
      ;; No previous window is usable: consult disbuf-pivot-reuse if visible.
      (if-let* ((reuse (dp-action--find-reuse-windows buffer alist)))
          (dp-action--handle-reuse-match
           buffer alist (car reuse) (cdr reuse) phrase caller-fns t)
        (let* ((next-fallback (dp-action--next-runnable-fallback
                               (or remaining caller-fns) alist))
               (fallback-effect
                (when next-fallback
                  (dp-action--function-effect-phrase
                   next-fallback (cdr-safe dp-action--action))))
               (header (dp-action--build-header-info
                        phrase caller-fns alist nil t nil t nil buffer)))
          (dp-action--prompt-and-display
           buffer alist
           :header-info header
           :default (when next-fallback
                      (list :action 'caller-intent :effect fallback-effect))
           :caller-action
           (if next-fallback
               '(:label "Use caller intent" :action caller-intent)
             '(:label "Use caller intent"
               :action nil
               :inactive-reason
               "no previous or reusable window is available"))))))))

(defun dp-action--handle-other-window (buffer alist)
  "Handle `inhibit-same-window' for an empty caller's function list.
BUFFER and ALIST are the buffer and combined action alist."
  (let* ((reuse (dp-action--find-reuse-windows buffer alist))
         (preferred (car-safe reuse))
         (matches (cdr-safe reuse))
         (same-frame (and preferred
                          (eq (window-frame preferred) (selected-frame))))
         (eligible-in-scope
          (and same-frame
               (dp-window-utility-eligible-p preferred buffer)))
         (frame-name (and preferred
                          (or (frame-parameter (window-frame preferred) 'name)
                              "frame")))
         (caller-action
          (cond
           ((and preferred (not same-frame))
            (list :label (format "Reuse in frame %S" frame-name)
                  :action 'reuse-other-frame))
           ((and preferred (not eligible-in-scope))
            (list :label
                  (format "Reuse window %S"
                          (substring-no-properties
                           (buffer-name (window-buffer preferred))))
                  :action 'reuse-other-frame))
           (t '(:label "Use caller intent" :action caller-intent))))
         (default-spec
          (cond
           (eligible-in-scope (list :window preferred :role "reuse"))
           (preferred '(:action reuse-other-frame))
           (t '(:action caller-intent :effect "other window"))))
         (facts (when matches
                  (list (dp-action--format-window-list-fact matches))))
         (header (dp-action--build-header-info
                  "other window" nil alist facts t nil t nil buffer)))
    (dp-action--prompt-and-display
     buffer alist
     :header-info header
     :default default-spec
     :caller-action caller-action
     :fallback-fns '(display-buffer-reuse-window
                     display-buffer-pop-up-window
                     display-buffer-in-previous-window
                     display-buffer-use-some-window
                     display-buffer-pop-up-frame)
     :reuse-window preferred
     :reuse-matches matches
     :refresh-facts
     (lambda ()
       (let ((live (cl-remove-if-not #'window-live-p matches)))
         (when live
           (list (dp-action--format-window-list-fact live))))))))

(defun dp-action--dispatch-by-functions (buffer alist remaining full-fns)
  "Classify and dispatch BUFFER with ALIST along REMAINING action functions.
FULL-FNS is the caller's complete function list, preserved for caller
intent info and \"Use caller intent\"."
  (if (null remaining)
      ;; Section 3 step 4: empty caller's function list.
      (cond
       ((window--pop-up-frames alist)
        (let ((dp-action--effective-fn 'display-buffer-pop-up-frame)
              (dp-action--full-fns nil))
          (dp-action--frame buffer alist)))
       ((or (alist-get 'tab-name alist)
            (alist-get 'tab-group alist))
        (let ((dp-action--effective-fn 'display-buffer-in-tab)
              (dp-action--full-fns nil))
          (car-safe (dp-action-tab buffer alist))))
       ((alist-get 'inhibit-same-window alist)
        (dp-action--handle-other-window buffer alist))
       (t
        (dp-action--run buffer alist)))
    (let* ((fn (car remaining))
           (rest (cdr remaining))
           (primary-phrase (dp-action--function-effect-phrase
                            (car full-fns) (cdr-safe dp-action--action))))
      (cond
       ;; Fixed place or uncovered function -> Respect (return nil).
       ((or (memq fn dp-action--respect-functions)
            (not (memq fn dp-action--covered-functions)))
        nil)
       ;; No display: return `fail' when allow-no-window is non-nil; else continue.
       ((eq fn 'display-buffer-no-window)
        (if (alist-get 'allow-no-window alist)
            'fail
          (if rest
              (dp-action--dispatch-by-functions buffer alist rest full-fns)
            (let ((dp-action--action
                   (and dp-action--action
                        (cons nil (cdr-safe dp-action--action)))))
              (dp-action--dispatch-by-functions buffer alist nil nil)))))
       ;; Reuse-first caller function lists.
       ((memq fn dp-action--reuse-functions)
        (let* ((exact-reuse (eq fn 'display-buffer-reuse-window))
               (found (if exact-reuse
                          (dp-action--find-reuse-windows buffer alist)
                        (dp-action--find-reuse-mode-windows buffer alist))))
          (cond
           (found
            (dp-action--handle-reuse-match
             buffer alist (car found) (cdr found) primary-phrase full-fns
             exact-reuse))
           (rest
            (dp-action--dispatch-by-functions buffer alist rest full-fns))
           (t
            (let ((header (dp-action--build-header-info
                           primary-phrase full-fns alist
                           '("no window displays the buffer") t nil t nil
                           buffer)))
              (dp-action--prompt-and-display
               buffer alist
               :header-info header
               :caller-action
               '(:label "Use caller intent"
                 :action nil
                 :inactive-reason "no window displays the buffer")))))))
       ;; Tab intent.
       ((memq fn dp-action--tab-functions)
        (let ((dp-action--effective-fn fn)
              (dp-action--full-fns full-fns))
          (car-safe (dp-action-tab buffer alist))))
       ;; Frame intent.
       ((memq fn dp-action--frame-functions)
        (let ((dp-action--effective-fn fn)
              (dp-action--full-fns full-fns))
          (dp-action--frame buffer alist)))
       ;; Same-window intent.
       ((eq fn 'display-buffer-same-window)
        (dp-action--handle-same-window
         buffer alist full-fns primary-phrase remaining))
       ;; Previous-window strategy.
       ((eq fn 'display-buffer-in-previous-window)
        (dp-action--handle-previous-window
         buffer alist full-fns primary-phrase remaining))
       ;; Full-frame strategy.
       ((eq fn 'display-buffer-full-frame)
        (let ((header (dp-action--build-header-info
                       primary-phrase full-fns alist nil t nil t nil buffer)))
          (dp-action--prompt-and-display
           buffer alist
           :header-info header
           :default '(:action full-frame)
           :caller-action '(:label "Display full frame"
                            :action full-frame))))
       ;; Relative placement and remaining strategies (pop-up-window,
       ;; use-some-window, use-least-recent-window, in-direction,
       ;; below-selected, at-bottom).
       (t
        (let* ((include-inhibit
                (or (eq fn 'display-buffer-use-some-window)
                    (cl-some (lambda (f) (memq f dp-action--reuse-functions))
                             full-fns)))
               (include-reusable
                (or (eq fn 'display-buffer-use-least-recent-window)
                    (and (cl-some (lambda (f) (memq f dp-action--reuse-functions))
                                  full-fns)
                         t)))
               (eff-phrase (dp-action--function-effect-phrase
                            fn (cdr-safe dp-action--action)))
               (header (dp-action--build-header-info
                        primary-phrase full-fns alist nil include-inhibit
                        nil include-reusable nil buffer)))
          (dp-action--prompt-and-display
           buffer alist
           :header-info header
           :default (list :action 'caller-intent :effect eff-phrase)
           :caller-action '(:label "Use caller intent"
                            :action caller-intent))))))))

(defun dp-action--display (buffer alist)
  "Display BUFFER using the package's `display-buffer-alist' entry rules.
Return `nil' when skipped by a package prefix command's single-call
nil choice, in a cannot-prompt context, or for respected/uncovered action
functions.  Otherwise resolve the effective intent from the active
`display-buffer' call frame and ALIST, and dispatch per
`docs/DESIGN_RULESET.md' sections 3 and 4."
  (let ((skip nil))
    (when dp-action--bypass-call
      (let* ((token dp-action--bypass-call)
             (depth (dp-action--display-buffer-depth)))
        (cond
         ((and (eq buffer (nth 0 token))
               (eq alist (nth 1 token))
               (eql depth (nth 2 token)))
          (setq dp-action--bypass-call nil
                skip t))
         ((<= depth (nth 2 token))
          (setq dp-action--bypass-call nil)))))
    (unless (or skip (dp-window-utility-cannot-prompt-p))
      (let* ((dp-action--in-run nil)
             (dp-action--extra-action 'capture)
             (dp-action--action (dp-action--current-action))
             (dp-action--extra-action (if (eq dp-action--extra-action 'capture)
                                          nil
                                        dp-action--extra-action))
             (caller-fns (dp-action--functions dp-action--action)))
        (dp-action--dispatch-by-functions buffer alist caller-fns caller-fns)))))

(defun dp-action--rule ()
  "Return the entry `disbuf-pivot-action-mode' installs."
  (cons 'dp-action-control-p
        '(dp-action--display)))

(defun dp-action--install ()
  "Cons the package's `display-buffer-alist' entry at the front.
An entry `disbuf-pivot-action-control-p' already present is
replaced, so enabling an enabled mode leaves one entry."
  (setq display-buffer-alist
        (cons (dp-action--rule)
              (cl-remove 'dp-action-control-p
                         display-buffer-alist :key 'car))))

(defun dp-action--uninstall ()
  "Remove the package's `display-buffer-alist' entry, and nothing else."
  (setq display-buffer-alist
        (cl-remove 'dp-action-control-p
                   display-buffer-alist :key 'car)))

;;;###autoload
(define-minor-mode dp-action-mode
  "Regulate `display-buffer' calls with explicit user control at the pivot.
When enabled, cons a `display-buffer-alist' entry at the front of the
list, matching every non-excluded buffer an earlier entry does not take;
see `disbuf-pivot-exclude-conditions'.  Priority is list order: a pop-up
window manager's rule takes precedence for its buffers when that
manager's mode is enabled after this one, since its entry is then consed
above.  Fixed-place (`display-buffer-in-side-window',
`display-buffer-in-atom-window', `display-buffer-in-child-frame') and
uncovered action functions return `nil' so Emacs runs later action
functions; regulated intents reuse, display in a displayable selected
window, run the tab prompt or frame prompt, or open the synchronous
dispatch prompt with header info, window labels, split actions, and
window-setting toggles.  `display-buffer-overriding-action' is consulted
before the entry.  When disabled, remove that entry."
  :global t
  :group 'dp-action
  (if dp-action-mode
      (dp-action--install)
    (dp-action--uninstall)))

(provide 'disbuf-pivot)

;; Local Variables:
;; checkdoc-allow-quoting-nil-and-t: t
;; read-symbol-shorthands: (("dp-" . "disbuf-pivot-"))
;; End:

;;; disbuf-pivot.el ends here
