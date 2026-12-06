;;; disbuf-pivot-tab-bar-consult.el --- Consult tab reader  -*- lexical-binding: t; -*-

;; Author: IceAsteroid
;; URL: https://github.com/IceAsteroid/disbuf-pivot
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; The consult tab reader and the mode that installs it.  The tab bar
;; library uses the plain tab reader unless
;; `disbuf-pivot-tab-bar-read-function' is set; this library supplies
;; the consult tab reader with previews for tabs on the selected frame.
;; Candidates in other frames, `(closed)' tab history candidates, and
;; `(new)' candidates are not previewed (moving onto them restores the
;; original tab without switching frames).  It deletes child frames
;; before saving the window configuration, because PGTK deadlocks when
;; that configuration contains invisible Corfu frames, and it preserves
;; the minibuffer height while a preview selects a tab.  It requires
;; `consult'; the core `disbuf-pivot' package does not.  The tab-switch
;; commands and overrides are in `ia-tab-bar-modified-consult' in the
;; `emacs-utils' repository, which consumes this library.

;;; Code:

(require 'consult)
(require 'dp-tab-bar)

;; Pacify the compiler for the dynamic binding.
(defvar marginalia-annotators)

(defun dp-tab-bar-consult-purge-child-frames ()
  "Delete every child frame before saving the window configuration.
`current-window-configuration' captures invisible Corfu frames.
Restoring that configuration during an active minibuffer blocks the PGTK
display server.  `disbuf-pivot-tab-bar-consult-read' calls this function
first; code that saves a window configuration during a tab prompt can
call it too."
  (dolist (frame (frame-list))
    (when (frame-parent frame)
      (delete-frame frame))))

(defun dp-tab-bar-consult--select-tab (index)
  "Select tab INDEX while preserving the active minibuffer height."
  (let* ((mini (active-minibuffer-window))
         (h (and mini (window-height mini))))
    (tab-bar-select-tab index)
    (when (and mini (window-live-p mini) h)
      (let ((delta (- h (window-height mini))))
        (unless (zerop delta)
          (ignore-errors (window-resize mini delta)))))))

(defvar dp-tab-bar-consult-select-tab-function
  #'dp-tab-bar-consult--select-tab
  "Function to select a tab while a consult tab reader preview is shown.
It is called with the 1-based tab index.  The default preserves the
active minibuffer height; custom code can bind a function that performs
another cleanup.")

(defun dp-tab-bar-consult--state (candidates orig-index orig-tabs orig-wc
                                             &optional orig-frame)
  "Return the consult state function for CANDIDATES.
ORIG-INDEX is the current tab's 1-based index, ORIG-TABS its tab list,
ORIG-WC the window configuration to restore when the preview ends, and
ORIG-FRAME the frame on which the tab prompt opened.

Only active tabs on ORIG-FRAME are previewed.  Moving onto a candidate
in another frame, a `(closed)' tab history candidate, or a `(new)'
candidate restores ORIG-INDEX without switching frames."
  (let ((frame (or orig-frame (selected-frame))))
    (lambda (action cand)
      (let ((dp-tab-bar--in-progress t))
        (cond
         ((and (eq action 'preview) cand)
          (let* ((match (assoc-string cand candidates))
                 (target-idx (nth 1 match))
                 (meta (nthcdr 6 match))
                 (kind (or (plist-get meta :kind)
                           (if target-idx 'active 'closed)))
                 (cand-frame (or (plist-get meta :frame) frame)))
            (if (and target-idx
                     (eq kind 'active)
                     (eq cand-frame frame))
                (funcall dp-tab-bar-consult-select-tab-function
                         target-idx)
              (funcall dp-tab-bar-consult-select-tab-function
                       orig-index))))
         ((and (eq action 'preview) (not cand))
          (funcall dp-tab-bar-consult-select-tab-function
                   orig-index))
         ((eq action 'return)
          (when (frame-live-p frame)
            (set-frame-parameter frame 'tabs orig-tabs)
            (set-window-configuration orig-wc)
            (funcall dp-tab-bar-consult-select-tab-function
                     orig-index))))))))

(defun dp-tab-bar-consult-read (prompt candidates preselect)
  "Read a tab name from CANDIDATES with consult tab reader previews.
PROMPT is the prompt string.  PRESELECT is the tab prompt default
\(placed first in CANDIDATES and exposed on `M-n' via `:add-history',
while `:default' remains `nil' so empty input returns \"\" and makes an
unnamed new tab).  Return the chosen name."
  (let ((dp-tab-bar--in-progress t))
    (dp-tab-bar-consult-purge-child-frames))
  (let* ((orig-frame (selected-frame))
         (orig-frame-tabs (dp-tab-bar--frame-tabs orig-frame))
         (orig-index (1+ (or (tab-bar--current-tab-index orig-frame-tabs) 0)))
         (orig-tabs (copy-tree (frame-parameter orig-frame 'tabs)))
         (orig-wc (current-window-configuration))
         (pre (and (stringp preselect)
                   (not (string-empty-p preselect))
                   preselect))
         (prepared (dp-tab-bar--pin-preselect candidates pre))
         (marginalia-annotators
          (if dp-tab-bar-disable-marginalia
              nil
            (bound-and-true-p marginalia-annotators)))
         (history-delete-duplicates t))
    (unwind-protect
        (consult--read
         prepared
         :prompt prompt
         :default nil
         :add-history (when pre (list pre))
         :category 'tab
         :sort nil
         :history (and dp-tab-bar-enable-history
                       'dp-tab-bar--history)
         :require-match nil
         :annotate (if dp-tab-bar-disable-marginalia
                       (dp-tab-bar--build-annotator prepared)
                     nil)
         :state (dp-tab-bar-consult--state
                 prepared orig-index orig-tabs orig-wc orig-frame))
      (dp-tab-bar--sanitize-history))))

(defun dp-tab-bar-consult-read-tab-name (prompt candidates preselect)
  "Read a tab name with consult tab reader previews.
PROMPT, CANDIDATES, and PRESELECT are the arguments
`disbuf-pivot-tab-bar-read-function' receives."
  (dp-tab-bar-consult-read prompt candidates preselect))

(defvar dp-tab-bar-consult--read-function nil
  "Previous value of `disbuf-pivot-tab-bar-read-function' to restore.")

(define-minor-mode dp-tab-bar-consult-mode
  "Use the consult tab reader for tab prompts.
When enabled, set `disbuf-pivot-tab-bar-read-function' to
`disbuf-pivot-tab-bar-consult-read-tab-name'.  When disabled,
restore the previous value."
  :global t
  :group 'dp-tab-bar
  (if dp-tab-bar-consult-mode
      (progn
        (unless (eq dp-tab-bar-read-function
                    #'dp-tab-bar-consult-read-tab-name)
          (setq dp-tab-bar-consult--read-function
                dp-tab-bar-read-function))
        (setq dp-tab-bar-read-function
              #'dp-tab-bar-consult-read-tab-name))
    (when (eq dp-tab-bar-read-function
              #'dp-tab-bar-consult-read-tab-name)
      (setq dp-tab-bar-read-function
            dp-tab-bar-consult--read-function))
    (setq dp-tab-bar-consult--read-function nil)))

(provide 'dp-tab-bar-consult)

;;; disbuf-pivot-tab-bar-consult.el ends here
;; Local Variables:
;; checkdoc-allow-quoting-nil-and-t: t
;; read-symbol-shorthands: (("dp-" . "disbuf-pivot-"))
;; End:
