;;; disbuf-pivot-prefix.el --- Package prefix commands for windows, tabs, and frames  -*- lexical-binding: t; -*-

;; Author: IceAsteroid
;; URL: https://github.com/IceAsteroid/disbuf-pivot
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; The four package prefix commands arm a dedicated one-shot
;; `display-buffer-overriding-action' wrapper for the next command,
;; owning the single `window--display-buffer' call (avoiding Emacs's
;; `display-buffer-override-next-command' double display), preserving
;; `C-u', `digit-argument', and mouse sequences, disarming any
;; already-armed package prefix command first, and remaining armed on
;; incidental displays from deeper minibuffers, timers, process filters
;; and sentinels, in-flight tab or frame transitions, or recursive
;; display.
;;
;; - `disbuf-pivot-same-window-prefix' displays in the selected window
;;   when it is displayable (including during `executing-kbd-macro' and
;;   `noninteractive'), and otherwise opens the dispatch prompt.
;; - `disbuf-pivot-other-window-prefix' opens the dispatch prompt scoped
;;   to the current window label scope with the selected window marked
;;   ineligible yet splittable.
;; - `disbuf-pivot-other-tab-prefix' runs the tab prompt scoped to the
;;   selected frame, then the dispatch prompt for an existing tab or
;;   direct display (`type = 'tab') for a new tab.
;; - `disbuf-pivot-other-frame-prefix' runs the frame prompt over all
;;   live visible top-level frames (ignoring `frame-predicate'), then
;;   the tab prompt when needed and the dispatch prompt for an existing
;;   target or direct display (`type = 'frame') for a new frame.
;;
;; Top-level frames never redirect to another window; from a child
;; frame, each package prefix command follows `frame-parent' up to the
;; top-level frame and restores the original child frame on abort
;; (`C-g'), the bypass key (`M-b', nil choice), or a cannot-prompt nil
;; return.
;; `disbuf-pivot-prefix-mode' remaps the built-in prefix commands
;; (`same-window-prefix', `other-window-prefix', `other-tab-prefix', and
;; `other-frame-prefix') to these commands via a keymap without advising
;; `display-buffer'.

;;; Code:

(require 'cl-lib)
(require 'dp-window-utility)
(require 'disbuf-pivot)

(defgroup dp-prefix nil
  "Package prefix commands for windows, tabs, and frames."
  :group 'disbuf-pivot)

(defvar dp-prefix--active-exit nil
  "Idempotent disarm function for the currently armed package prefix command.")

(defvar dp-prefix--in-progress nil
  "Non-nil while a package prefix command is handling a display call.")

;;; Child-frame redirection helpers

(defun dp-prefix--top-level-frame (frame)
  "Follow `frame-parent' from FRAME up to its top-level frame."
  (let ((cur frame)
        (seen nil))
    (while (and cur (not (memq cur seen)) (frame-parent cur))
      (push cur seen)
      (setq cur (frame-parent cur)))
    cur))

(defun dp-prefix--find-mru-displayable-window (frame &optional buffer)
  "Return the most recently used displayable window on FRAME for BUFFER."
  (when (and frame (frame-live-p frame))
    (let ((wins (sort (copy-sequence (window-list frame 'no-minibuf))
                      (lambda (w1 w2)
                        (> (window-use-time w1) (window-use-time w2))))))
      (cl-find-if (lambda (w)
                    (dp-window-utility-displayable-p w buffer))
                  wins))))

(defun dp-prefix--select-frame (frame alist)
  "Select FRAME honoring `inhibit-switch-frame' in ALIST."
  (let ((dp-window-utility--in-prompt t))
    (if (alist-get 'inhibit-switch-frame alist)
        (select-frame frame)
      (select-frame-set-input-focus frame))))

(defun dp-prefix--restore-child-frame (frame window alist)
  "Restore original child FRAME and WINDOW using ALIST.
Honors `inhibit-switch-frame' in ALIST when switching back to FRAME."
  (let ((dp-window-utility--in-prompt t)
        (dp-tab-bar--in-progress t))
    (when (and frame (frame-live-p frame))
      (if (alist-get 'inhibit-switch-frame alist)
          (select-frame frame)
        (select-frame-set-input-focus frame))
      (when (and (window-live-p window)
                 (eq (window-frame window) frame))
        (select-window window)))))

(defun dp-prefix--with-child-frame-redirection (alist body-fn)
  "Run BODY-FN, redirecting from a child frame to its top-level frame.
On a top-level frame, call BODY-FN with `(nil nil)'.  On a child frame,
follow `frame-parent' up to the top-level frame, select it honoring
`inhibit-switch-frame' in ALIST (without `with-selected-window' so
chosen-window selection persists), and call BODY-FN with
`(ORIG-FRAME ORIG-WINDOW)'.  Restore ORIG-FRAME and ORIG-WINDOW when
BODY-FN returns `nil' or aborts via `quit'."
  (let ((orig-frame (selected-frame))
        (orig-window (selected-window)))
    (if (not (frame-parent orig-frame))
        (funcall body-fn nil nil)
      (let ((top-frame (dp-prefix--top-level-frame orig-frame)))
        (when (and top-frame (frame-live-p top-frame))
          (dp-prefix--select-frame top-frame alist)
          (let* ((dp-action--prefix-orig-window orig-window)
                 (res
                  (condition-case nil
                      (funcall body-fn orig-frame orig-window)
                    (quit
                     (dp-prefix--restore-child-frame
                      orig-frame orig-window alist)
                     (signal 'quit nil)))))
            (when (null res)
              (dp-prefix--restore-child-frame orig-frame orig-window alist))
            res))))))

;;; Dedicated one-shot `display-buffer-overriding-action' wrapper

(defun dp-prefix--override-next-command (kind handler echo)
  "Arm a dedicated one-shot `display-buffer-overriding-action' for KIND.
Disarms any already-armed package prefix command before arming.
HANDLER is called with `(BUFFER ALIST)' on the next non-incidental
`display-buffer' call and owns the single `window--display-buffer' call.
ECHO is registered on `prefix-command-echo-keystrokes-functions' with
`prefix-command-update' called on arm and disarm.  Return the idempotent
disarm function."
  (when (functionp dp-prefix--active-exit)
    (funcall dp-prefix--active-exit))
  (let* ((armed t)
         (minibuffer-depth (minibuffer-depth))
         (armed-in-minibuf (and (active-minibuffer-window) t))
         (obey-display switch-to-buffer-obey-display-actions)
         (command this-command)
         (skip-first-post (null command))
         (orig-overriding-nil (null display-buffer-overriding-action))
         (echofun (when echo (lambda () echo)))
         (postfun (make-symbol "dp-prefix--post-command"))
         action
         exitfun)
    (setq exitfun
          (lambda ()
            (when armed
              (setq armed nil)
              (when (eq dp-prefix--active-exit exitfun)
                (setq dp-prefix--active-exit nil))
              (setq switch-to-buffer-obey-display-actions obey-display)
              (when (consp display-buffer-overriding-action)
                (let* ((fns (car display-buffer-overriding-action))
                       (alist (cdr display-buffer-overriding-action))
                       (new-fns (cond ((eq fns action) nil)
                                      ((functionp fns) fns)
                                      ((listp fns) (remq action fns))
                                      (t fns))))
                  (setq display-buffer-overriding-action
                        (if (and orig-overriding-nil
                                 (null new-fns)
                                 (null alist))
                            nil
                          (cons new-fns alist)))))
              (remove-hook 'post-command-hook postfun)
              (when echofun
                (remove-hook 'prefix-command-echo-keystrokes-functions echofun))
              (prefix-command-update))))
    (setq action
          (lambda (buffer alist)
            (when (and armed
                       (not (or (> (minibuffer-depth) minibuffer-depth)
                                (and (not armed-in-minibuf)
                                     (active-minibuffer-window))
                                dp-window-utility--in-prompt
                                (bound-and-true-p dp-tab-bar--in-progress)
                                dp-prefix--in-progress
                                (dp-window-utility--in-async-or-transition-p))))
              (funcall exitfun)
              (let* ((dp-prefix--in-progress t)
                     (dp-action--in-run nil)
                     (dp-action--prefix-kind kind)
                     (dp-action--bypassed nil)
                     (dp-action--extra-action 'capture)
                     (dp-action--action (dp-action--current-action))
                     (dp-action--extra-action
                      (if (eq dp-action--extra-action 'capture)
                          nil
                        dp-action--extra-action))
                     (dp-action--user-action
                      (dp-action--matching-user-action
                       buffer dp-action--action))
                     (result (funcall handler buffer alist)))
                (when (and (null result) dp-action--bypassed)
                  (dp-action--arm-bypass-call
                   buffer alist dp-action--user-action))
                result))))
    (fset postfun
          (lambda ()
            (unless (or (> (minibuffer-depth) minibuffer-depth)
                        (and command (eq this-command command))
                        (and skip-first-post
                             (null this-command)
                             (progn (setq skip-first-post nil) t))
                        (mouse-event-p last-input-event))
              (funcall exitfun))))
    (add-hook 'post-command-hook postfun)
    (when echofun
      (add-hook 'prefix-command-echo-keystrokes-functions echofun))
    (setq switch-to-buffer-obey-display-actions t)
    (let* ((cur display-buffer-overriding-action)
           (fns (car-safe cur))
           (alist (cdr-safe cur))
           (fn-list (cond ((null fns) nil)
                          ((functionp fns) (list fns))
                          ((listp fns) fns)
                          (t (list fns)))))
      (setq display-buffer-overriding-action
            (cons (cons action fn-list) alist)))
    (setq dp-prefix--active-exit exitfun)
    (prefix-command-update)
    exitfun))

;;; Per-prefix display handlers

(defun dp-prefix--handle-same-window (buffer alist)
  "Handle `disbuf-pivot-same-window-prefix' for BUFFER and ALIST.
Displays directly in a displayable selected window (or, from a child
frame, the top-level frame's most recently used displayable window),
including during `executing-kbd-macro' and `noninteractive'.  Otherwise
opens the dispatch prompt unless in a cannot-prompt context."
  (unless (or (active-minibuffer-window)
              dp-window-utility--in-prompt
              (bound-and-true-p dp-tab-bar--in-progress)
              (dp-window-utility--in-async-or-transition-p))
    (let* ((orig-frame (selected-frame))
           (orig-window (selected-window))
           (caller-fns (dp-action--functions dp-action--action))
           (inactive-caller
            '(:label "Use caller intent"
              :action nil
              :inactive-reason
              "overridden by disbuf-pivot-same-window-prefix")))
      (if (not (frame-parent orig-frame))
          ;; Top-level frame: never redirect to another window.
          (if (dp-window-utility-displayable-p orig-window buffer)
              (dp-action--display-in-window
               buffer orig-window 'reuse (cons '(inhibit-same-window . nil) alist))
            (unless (dp-window-utility-cannot-prompt-p)
              (let ((header (dp-action--build-header-info
                             (dp-action--caller-primary-phrase alist)
                             caller-fns alist
                             '("selected window cannot display")
                             nil nil nil t buffer)))
                (dp-action--prompt-and-display
                 buffer alist
                 :header-info header
                 :default nil
                 :caller-action inactive-caller
                 :refresh-facts
                 (lambda ()
                   (when (dp-window-utility-cannot-display-p
                          (selected-window) buffer)
                     '("selected window cannot display")))))))
        ;; Child frame: follow `frame-parent' up to the top-level frame.
        (let* ((top-frame (dp-prefix--top-level-frame orig-frame))
               (mru-win (dp-prefix--find-mru-displayable-window
                         top-frame buffer)))
          (cond
           (mru-win
            (dp-prefix--select-frame top-frame alist)
            (when (window-live-p mru-win)
              (select-window mru-win))
            (dp-action--display-in-window
             buffer mru-win 'reuse (cons '(inhibit-same-window . nil) alist)))
           ((dp-window-utility-cannot-prompt-p)
            nil)
           ((and top-frame (frame-live-p top-frame))
            (dp-prefix--select-frame top-frame alist)
            (let* ((dp-action--prefix-orig-window orig-window)
                   (header (dp-action--build-header-info
                            (dp-action--caller-primary-phrase alist)
                            caller-fns alist
                            '("selected window cannot display")
                            nil nil nil t buffer))
                   (res
                    (condition-case nil
                        (dp-action--prompt-and-display
                         buffer alist
                         :header-info header
                         :default nil
                         :caller-action inactive-caller
                         :restore-window orig-window
                         :refresh-facts
                         (lambda ()
                           (when (dp-window-utility-cannot-display-p
                                  (selected-window) buffer)
                             '("selected window cannot display"))))
                      (quit
                       (dp-prefix--restore-child-frame
                        orig-frame orig-window alist)
                       (signal 'quit nil)))))
              (when (null res)
                (dp-prefix--restore-child-frame orig-frame orig-window alist))
              res))))))))

(defun dp-prefix--handle-other-window (buffer alist)
  "Handle `disbuf-pivot-other-window-prefix' for BUFFER and ALIST.
Opens the dispatch prompt strictly in the current window label scope
\(ignoring cross-frame `reusable-frames'), marking the selected window
ineligible yet splittable on top-level frames (and all displayable
windows eligible when redirected from a child frame)."
  (unless (dp-window-utility-cannot-prompt-p)
    (dp-prefix--with-child-frame-redirection
     alist
     (lambda (orig-frame orig-window)
       (let* ((frame (selected-frame))
              (excluded (unless orig-frame (selected-window)))
              (scope-wins (dp-window-utility--scope-windows frame))
              (eligible-wins
               (cl-remove-if-not
                (lambda (w)
                  (dp-window-utility-eligible-p w buffer excluded))
                scope-wins))
              (reuse-wins
               (cl-remove-if-not
                (lambda (w) (eq (window-buffer w) buffer))
                eligible-wins))
              (default-spec
               (cond
                (reuse-wins
                 (list :window (car reuse-wins) :role "reuse"))
                ((= (length eligible-wins) 1)
                 (list :window (car eligible-wins) :role "other window"))
                (t nil)))
              (facts (when reuse-wins
                       (list (dp-action--format-window-list-fact
                              reuse-wins frame))))
              (caller-fns (dp-action--functions dp-action--action))
              (header (dp-action--build-header-info
                       (dp-action--caller-primary-phrase alist)
                       caller-fns alist facts nil nil nil t buffer)))
         (dp-action--prompt-and-display
          buffer alist
          :excluded-window excluded
          :restore-window (or orig-window (selected-window))
          :header-info header
          :default default-spec
          :refresh-facts
          (lambda ()
            (let* ((cur-frame (if (frame-live-p frame) frame (selected-frame)))
                   (live-reuse
                    (cl-remove-if-not
                     (lambda (w)
                       (and (eq (window-buffer w) buffer)
                            (dp-window-utility-eligible-p w buffer excluded)))
                     (dp-window-utility--scope-windows cur-frame))))
              (when live-reuse
                (list (dp-action--format-window-list-fact
                       live-reuse cur-frame)))))
          :caller-action
          '(:label "Use caller intent"
            :action nil
            :inactive-reason
            "overridden by disbuf-pivot-other-window-prefix")))))))

(defun dp-prefix--handle-other-tab (buffer alist)
  "Handle `disbuf-pivot-other-tab-prefix' for BUFFER and ALIST.
Runs the tab prompt strictly on the selected frame (ignoring
`disbuf-pivot-tab-prompt-scope' and cross-frame `reusable-frames'),
redirecting to the top-level frame when invoked from a child frame."
  (unless (dp-window-utility-cannot-prompt-p)
    (dp-prefix--with-child-frame-redirection
     alist
     (lambda (_orig-frame _orig-window)
       (car-safe (dp-action-tab buffer alist))))))

(defun dp-prefix--handle-other-frame (buffer alist)
  "Handle `disbuf-pivot-other-frame-prefix' for BUFFER and ALIST.
Runs the frame prompt over all live visible top-level frames (ignoring
`frame-predicate'), redirecting to the top-level frame when invoked
from a child frame."
  (unless (dp-window-utility-cannot-prompt-p)
    (dp-prefix--with-child-frame-redirection
     alist
     (lambda (_orig-frame _orig-window)
       (dp-action--frame buffer alist)))))

;;; Interactive package prefix commands and global minor mode

;;;###autoload
(defun dp-same-window-prefix ()
  "Display the buffer of the next command in the same window.
Displays directly in the selected window when it is displayable,
ignoring `disbuf-pivot-same-window' and including during
`executing-kbd-macro' and `noninteractive'.  When the selected window is
undisplayable, opens the dispatch prompt (or returns `nil' in a
cannot-prompt context).  From a child frame, follows `frame-parent' up
to the top-level frame and uses its most recently used displayable
window, or opens the dispatch prompt on that frame when none is
displayable.  `disbuf-pivot-prefix-mode' remaps `same-window-prefix' to
this command."
  (interactive)
  (dp-prefix--override-next-command
   'same-window #'dp-prefix--handle-same-window "[same-window]")
  (message "disbuf-pivot: Display next command buffer in the same window..."))

;;;###autoload
(defun dp-other-window-prefix ()
  "Display the buffer of the next command in another window.
Opens the dispatch prompt scoped strictly to the current window label
scope with the selected window marked ineligible yet splittable.  The
dispatch prompt default is the first eligible window displaying the
buffer, else the sole eligible window when only one exists, else
`disbuf-pivot-window-utility-split-fair' (when present in
`disbuf-pivot-split-actions') when zero eligible and at least one
splittable window exist, else none.  Selection after the dispatch prompt
follows `disbuf-pivot-action-select'.  From a child frame, runs the
dispatch prompt on its top-level frame with all displayable windows
eligible.  `disbuf-pivot-prefix-mode' remaps `other-window-prefix' to
this command."
  (interactive)
  (dp-prefix--override-next-command
   'other-window #'dp-prefix--handle-other-window "[other-window]")
  (message "disbuf-pivot: Display next command buffer in another window..."))

;;;###autoload
(defun dp-other-tab-prefix ()
  "Display the buffer of the next command in a tab.
Runs the tab prompt scoped strictly to the selected frame (ignoring
`disbuf-pivot-tab-prompt-scope' and cross-frame `reusable-frames'),
preselecting the first non-current tab displaying the buffer if any.
Choosing an existing tab opens the dispatch prompt inside it; choosing a
new tab displays directly in its selected window with type `tab'.  From
a child frame, runs on its top-level frame.  `disbuf-pivot-prefix-mode'
remaps `other-tab-prefix' to this command."
  (interactive)
  (dp-prefix--override-next-command
   'other-tab #'dp-prefix--handle-other-tab "[other-tab]")
  (message "disbuf-pivot: Display next command buffer in a tab..."))

;;;###autoload
(defun dp-other-frame-prefix ()
  "Display the buffer of the next command in a frame.
Runs the frame prompt over all live visible top-level frames (ignoring
`frame-predicate'), showing frame candidate annotations and preselecting
the first non-current frame displaying the buffer if any.  Choosing an
existing frame runs its tab prompt when `tab-bar-mode' is active or the
frame has more than one tab, then opens the dispatch prompt for an
existing tab or displays directly (with type `tab') for a new tab;
choosing a new or empty name makes a new frame and displays directly in
its selected window (with type `frame').  From a child frame, runs from
its top-level frame.  `disbuf-pivot-prefix-mode' remaps
`other-frame-prefix' to this command."
  (interactive)
  (dp-prefix--override-next-command
   'other-frame #'dp-prefix--handle-other-frame "[other-frame]")
  (message "disbuf-pivot: Display next command buffer in a frame..."))

(defvar-keymap dp-prefix-mode-map
  :doc "Keymap for `disbuf-pivot-prefix-mode'."
  "<remap> <same-window-prefix>" #'dp-same-window-prefix
  "<remap> <other-window-prefix>" #'dp-other-window-prefix
  "<remap> <other-tab-prefix>" #'dp-other-tab-prefix
  "<remap> <other-frame-prefix>" #'dp-other-frame-prefix)

;;;###autoload
(define-minor-mode dp-prefix-mode
  "Global minor mode that remaps the built-in prefix commands.
When enabled, the bindings of `same-window-prefix',
`other-window-prefix', `other-tab-prefix', and `other-frame-prefix'
run the package prefix commands.  A built-in command invoked by name
or from a menu is unchanged."
  :global t
  :keymap dp-prefix-mode-map
  :group 'dp-prefix)

;; Local Variables:
;; checkdoc-allow-quoting-nil-and-t: t
;; read-symbol-shorthands: (("dp-" . "disbuf-pivot-"))
;; End:

(provide 'dp-prefix)

;;; disbuf-pivot-prefix.el ends here
