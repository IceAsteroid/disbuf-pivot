;;; -*- lexical-binding: t; -*-
;; Behavioral checks for disbuf-pivot-action-mode and the package prefix
;; commands.  Run: make test
(require 'disbuf-pivot)
(require 'dp-prefix)
(require 'buttercup)

(defvar nfail 0)
(defmacro check (label form)
  `(let ((val (condition-case err ,form (error (format "ERROR %S" err)))))
     (if (and val (not (stringp val)))
         (princ (format "ok   %s => %S\n" ,label val))
       (progn (setq nfail (1+ nfail))
              (princ (format "FAIL %s => %S\n" ,label val))))))

(defun display-ask-checks ()
  (setq nfail 0)

;;; ---- the entry, the mode's install and its removal
(check "mode off: no entry"
       (null (assq 'dp-action-control-p display-buffer-alist)))
(dp-action-mode +1)
(check "mode on: the entry is first when column-popup's is absent"
       (eq (caar display-buffer-alist)
           'dp-action-control-p))
(check "mode on: `display-buffer-base-action' is untouched"
       (equal display-buffer-base-action '(nil . nil)))
(dp-action-mode -1)
(check "mode off: the entry is removed"
       (null (assq 'dp-action-control-p display-buffer-alist)))
(check "mode off: `display-buffer-base-action' is still untouched"
       (equal display-buffer-base-action '(nil . nil)))

;; enabling twice leaves one entry; disabling twice removes it once
(dp-action-mode +1)
(dp-action-mode +1)
(check "enable twice: one entry"
       (= 1 (length (cl-remove-if-not
                     (lambda (e) (eq (car e) 'dp-action-control-p))
                     display-buffer-alist))))
(dp-action-mode -1)
(dp-action-mode -1)
(check "disable twice: no entry"
       (null (assq 'dp-action-control-p display-buffer-alist)))

;; the entry is consed at the front, above another package's entry
(let ((display-buffer-alist
       (list (cons 'column-popup-display-control-p '((ignore))))))
  (dp-action-mode +1)
  (check "the entry is consed at the front"
         (and (eq (caar display-buffer-alist)
                  'dp-action-control-p)
              (eq (car (nth 1 display-buffer-alist))
                  'column-popup-display-control-p)))
  (dp-action-mode -1)
  (check "disabling leaves the other entry alone"
         (and (= 1 (length display-buffer-alist))
              (eq (caar display-buffer-alist)
                  'column-popup-display-control-p))))
(dp-action-mode +1)

;;; ---- layout: w1 above w2
(defvar w1) (defvar w2)
(delete-other-windows)
(setq w1 (selected-window))
(setq w2 (split-window w1 nil 'below))

;;; ---- legacy Milestone 2 compatibility bridge and prefix select option removed
(check "legacy bridge symbols and other-window-prefix-select are removed"
       (and (not (fboundp 'dp-window-utility-split-p))
            (not (boundp 'dp-window-utility-split-maximum))
            (not (boundp 'dp-window-utility-split-maximum-exclude-side))
            (not (boundp 'dp-window-utility-split-maximum-exclude-dedicated))
            (not (fboundp 'dp-window-utility-choose-display-window))
            (not (fboundp 'dp-window-utility-choose-tab-window))
            (not (boundp 'dp-other-window-prefix-select))))

;;; ---- the rule, with the batch gate lifted and dispatch prompt exercised
(let ((noninteractive nil))
  ;; a plain selected window takes the buffer; the dispatch prompt never runs
  (let ((calls 0))
    (cl-letf (((symbol-function 'dp-window-utility-dispatch-prompt)
               (lambda (&rest _) (setq calls (1+ calls)) nil)))
      (let ((result (display-buffer (get-buffer-create "*t1*"))))
        (check "plain window: the buffer takes the selected window"
               (eq result w1))
        (check "plain window: the dispatch prompt never runs" (= calls 0)))))
  ;; a dedicated selected window prompts; pressing an ineligible dedicated
  ;; label keeps the prompt open until an eligible label is pressed
  (set-window-dedicated-p w1 t)
  (let* ((dp-action-select 'auto)
         (w3 (split-window w2 nil 'below))
         (calls 0)
         (keys (list [?2] [?3])))
    (set-window-dedicated-p w2 t)
    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
               (lambda (&rest _)
                 (setq calls (1+ calls))
                 (pop keys))))
      (let ((result (display-buffer (get-buffer-create "*t2*"))))
        (check "dedicated choice: prompted again" (= calls 2))
        (check "dedicated choice: the second choice gets the buffer"
               (eq result w3))
        (check "dedicated choice: the buffer is in the chosen window"
               (eq (window-buffer w3) (get-buffer "*t2*")))))
    (set-window-dedicated-p w2 nil)
    (delete-window w3))
  ;; a nil choice (Bypass pivot, M-b) returns nil and later functions run
  (let ((result nil))
    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
               (lambda (&rest _) (kbd "M-b"))))
      (setq result (display-buffer (get-buffer-create "*t3*"))))
    (check "nil choice: a window is still returned"
           (and result (window-live-p result))))
  ;; in batch the rule declines without prompting
  (let ((noninteractive t)
        (calls 0)
        (result nil))
    (cl-letf (((symbol-function 'dp-window-utility-dispatch-prompt)
               (lambda (&rest _) (setq calls (1+ calls)) nil)))
      (setq result (display-buffer (get-buffer-create "*t4*"))))
    (check "batch gate: the dispatch prompt never runs" (= calls 0))
    (check "batch gate: a window is still returned"
           (and result (window-live-p result))))
  ;; a request that names a place is left to the caller
  (let ((calls 0))
    (cl-letf (((symbol-function 'dp-window-utility-dispatch-prompt)
               (lambda (_b a &rest _)
                 (setq calls (1+ calls))
                 (list :action 'window :window w2 :alist a))))
      (let ((win (display-buffer (get-buffer-create "*side*")
                                 '((display-buffer-in-side-window)
                                   (side . right)))))
        (check "a side request is left to the caller"
               (and (= calls 0)
                    (eq (window-parameter win 'window-side) 'right)))
        (when (window-live-p win) (delete-window win)))))
  ;; t selects the chosen window
  (select-window w1)
  (let ((dp-action-select t))
    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
               (lambda (&rest _) [?2])))
      (display-buffer (get-buffer-create "*t5*"))
      (check "select t: the chosen window is selected"
             (eq (selected-window) w2))))
  ;; auto selects nothing and installs nothing
  (select-window w1)
  (let ((dp-action-select 'auto)
        (post-command-hook nil))
    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
               (lambda (&rest _) [?2])))
      (display-buffer (get-buffer-create "*t6*"))
      (check "select auto: the selection is unchanged"
             (eq (selected-window) w1))
      (check "select auto: no entry is installed"
             (null post-command-hook))))
  ;; nil undoes a caller that selects, at the end of the command
  (select-window w1)
  (let ((dp-action-select nil)
        (post-command-hook nil))
    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
               (lambda (&rest _) [?2])))
      (let ((pop-up-windows t))
        (pop-to-buffer (get-buffer-create "*t7*") t))
      (check "select nil: the caller selected during the command"
             (eq (selected-window) w2))
      (check "select nil: one entry is installed"
             (= 1 (length post-command-hook)))
      (run-hooks 'post-command-hook)
      (check "select nil: the selection returns at the end of the command"
             (eq (selected-window) w1))
      (check "select nil: the entry removed itself"
             (null post-command-hook))))
  (select-window w1)
  (set-window-dedicated-p w1 nil))

;;; ---- the function list, read at display time (no automatic splitting)
(check "default action functions omit automatic splitting"
       (equal (default-value 'dp-action-functions)
              '(display-buffer-reuse-window
                display-buffer-same-window
                dp-action-choose-window)))
(check "legacy split-or-ask and mode-line-help are removed"
       (and (not (fboundp 'dp-action-split-or-ask))
            (not (boundp 'dp-mode-line-help))))
(let ((noninteractive nil)
      (probe (get-buffer-create "*list-default*")))
  (set-window-buffer w2 probe)
  (select-window w1)
  (let ((win (display-buffer probe)))
    (check "the default list: one view, the existing window wins"
           (and (eq win w2)
                (= 1 (length (get-buffer-window-list probe nil nil))))))
  (set-window-buffer w1 (get-buffer-create "*other*")))
(let ((noninteractive nil)
      (probe (get-buffer-create "*list-same*")))
  (set-window-buffer w2 probe)
  (select-window w1)
  (let ((dp-action-functions
         '(display-buffer-same-window
           dp-action-choose-window)))
    (let ((win (display-buffer probe)))
      (check "a reordered list: two views, the selected window wins"
             (and (eq win w1)
                  (= 2 (length (get-buffer-window-list probe nil nil)))))))
  (set-window-buffer w1 (get-buffer-create "*other2*")))
;; without the chooser the rule never prompts
(let ((noninteractive nil)
      (calls 0))
  (set-window-dedicated-p w1 t)
  (let ((dp-action-functions '(display-buffer-reuse-window)))
    (cl-letf (((symbol-function 'dp-window-utility-dispatch-prompt)
               (lambda (&rest _) (setq calls (1+ calls)) nil)))
      (display-buffer (get-buffer-create "*night*"))
      (check "a list without the chooser never prompts" (= calls 0))))
  (set-window-dedicated-p w1 nil))

;;; ---- other-window prefix: ineligible choices keep prompt open until valid
(let* ((noninteractive nil)
       (pop-up-windows nil)
       (w3 (split-window w2 nil 'right))
       (calls 0)
       (messages nil))
  (select-window w1)
  (set-window-dedicated-p w2 t)
  (dp-other-window-prefix)
  (let ((keys (list [?1] [?2] [?3])))
    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
               (lambda (&rest _)
                 (setq calls (1+ calls))
                 (pop keys)))
              ((symbol-function 'message)
               (lambda (format-string &rest args)
                 (push (apply #'format format-string args) messages))))
      (let ((result (display-buffer (get-buffer-create "*t9*"))))
        (check "prefix: selected and dedicated choices keep the prompt open"
               (= calls 3))
        (check "prefix: echo area reports excluded and dedicated reasons"
               (and (cl-some (lambda (m) (string-match-p "other-window-prefix" m))
                             messages)
                    (cl-some (lambda (m) (string-match-p "dedicated to" m))
                             messages)))
        (check "prefix: the buffer is in the eligible choice"
               (eq (window-buffer w3) (get-buffer "*t9*")))
        (check "prefix: the display returns that window" (eq result w3)))))
  (set-window-dedicated-p w2 nil)
  (delete-window w3))

;;; ---- other-window prefix does not auto-split
(let ((noninteractive nil)
      (pop-up-windows t)
      (split-calls 0)
      (ask-calls 0))
  (select-window w1)
  (cl-letf (((symbol-function 'display-buffer-pop-up-window)
             (lambda (_buffer _alist) (setq split-calls (1+ split-calls)) w2))
            ((symbol-function 'dp-window-utility-dispatch-prompt)
             (lambda (_b a &rest _)
               (setq ask-calls (1+ ask-calls))
               (list :action 'window :window w2 :alist a))))
    (dp-other-window-prefix)
    (let ((result (display-buffer (get-buffer-create "*prefix-no-split*"))))
      (check "prefix: other-window-prefix prompts instead of auto-splitting"
             (and (eq result w2)
                  (= split-calls 0)
                  (= ask-calls 1))))))

;;; ---- unified disbuf-pivot-action-select governs package prefix commands
(let ((noninteractive nil)
      (pop-up-windows nil))
  (select-window w1)
  (let ((dp-action-select t))
    (dp-other-window-prefix)
    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
               (lambda (&rest _) [?2])))
      (display-buffer (get-buffer-create "*t10*"))
      (check "prefix select t: the chosen window is selected"
             (eq (selected-window) w2))))
  (select-window w1)
  (let ((dp-action-select 'auto))
    (dp-other-window-prefix)
    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
               (lambda (&rest _) [?2])))
      (display-buffer (get-buffer-create "*t11*"))
      (check "prefix select auto: the selection is unchanged"
             (eq (selected-window) w1))))
  (select-window w1)
  (let ((dp-action-select nil)
        (post-command-hook nil))
    (dp-other-window-prefix)
    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
               (lambda (&rest _) [?2])))
      (pop-to-buffer (get-buffer-create "*t12*") t))
    (check "prefix select nil: the caller selected during the command"
           (eq (selected-window) w2))
    (run-hooks 'post-command-hook)
    (check "prefix select nil: the selection returns at the end"
           (eq (selected-window) w1))))

;;; ---- other-window prefix excludes selected window unconditionally
(let ((noninteractive nil)
      (pop-up-windows nil)
      (seen-excluded nil))
  (select-window w1)
  (cl-letf (((symbol-function 'dp-window-utility-dispatch-prompt)
             (lambda (_b a &rest args)
               (setq seen-excluded (plist-get args :excluded-window))
               (list :action 'window :window w2 :alist a))))
    (dp-other-window-prefix)
    (display-buffer
     (get-buffer-create "*prefix-scope*")
     '(nil (reusable-frames . visible)))
    (check "prefix: other-window-prefix excludes selected window"
           (eq seen-excluded w1))))

;;; ---- child-frame redirection walks all frame-parent hops to top-level frame
(let ((windows (list w1 w2))
      (seen nil))
  (cl-letf (((symbol-function 'frame-parent)
             (lambda (frame)
               (pcase frame
                 ('grandchild 'child)
                 ('child 'parent)
                 (_ nil))))
            ((symbol-function 'frame-live-p)
             (lambda (frame) (memq frame '(grandchild child parent))))
            ((symbol-function 'window-list)
             (lambda (frame &optional _minibuf)
               (setq seen frame)
               windows)))
    (let* ((top (dp-prefix--top-level-frame 'grandchild))
           (result (dp-prefix--find-mru-displayable-window top)))
      (check "prefix: child frame walks all frame-parent hops to top-level frame"
             (and (eq top 'parent)
                  (eq seen 'parent)
                  (memq result windows))))))

;;; ---- the core entry does not auto-split; it prompts instead
(let ((noninteractive nil)
      (ask-calls 0))
  (set-window-dedicated-p w1 t)
  (select-window w1)
  (cl-letf (((symbol-function 'dp-window-utility-dispatch-prompt)
             (lambda (_b a &rest _)
               (setq ask-calls (1+ ask-calls))
               (list :action 'window :window w2 :alist a))))
    (let* ((probe (get-buffer-create "*no-auto-split*"))
           (win (display-buffer probe)))
      (check "default list: core prompts instead of auto-splitting"
             (and (eq win w2)
                  (= ask-calls 1)
                  (eq (window-buffer win) probe)))))
  (set-window-dedicated-p w1 nil))

;;; ---- the prefix mode remaps the built-in prefix commands
(dp-prefix-mode +1)
(dolist (pair '((same-window-prefix . dp-same-window-prefix)
                (other-window-prefix . dp-other-window-prefix)
                (other-tab-prefix . dp-other-tab-prefix)
                (other-frame-prefix . dp-other-frame-prefix)))
  (check (format "prefix mode: remaps %s" (car pair))
         (eq (lookup-key dp-prefix-mode-map
                         (vector 'remap (car pair)))
             (cdr pair))))
(check "prefix mode: C-x 4 1 runs the same-window command"
       (eq (key-binding (kbd "C-x 4 1")) #'dp-same-window-prefix))
(check "prefix mode: C-x 4 4 runs the other-window command"
       (eq (key-binding (kbd "C-x 4 4")) #'dp-other-window-prefix))
(check "prefix mode: C-x t t runs the other-tab command"
       (eq (key-binding (kbd "C-x t t")) #'dp-other-tab-prefix))
(check "prefix mode: C-x 5 5 runs the other-frame command"
       (eq (key-binding (kbd "C-x 5 5")) #'dp-other-frame-prefix))
(dp-prefix-mode -1)
(check "prefix mode off: C-x 4 1 runs the built-in command"
       (eq (key-binding (kbd "C-x 4 1")) #'same-window-prefix))

;;; ---- same-window prefix opens dispatch prompt when top-level selected window cannot display
(let ((noninteractive nil)
      (pop-up-windows nil))
  (delete-other-windows)
  (let* ((displayable (selected-window))
         (dedicated (split-window displayable nil 'below))
         (probe (get-buffer-create "*same-window-prefix*"))
         (prompt-calls 0))
    (select-window dedicated)
    (set-window-dedicated-p dedicated t)
    (dp-same-window-prefix)
    (cl-letf (((symbol-function 'dp-window-utility-dispatch-prompt)
               (lambda (_b a &rest _)
                 (setq prompt-calls (1+ prompt-calls))
                 (list :action 'window :window displayable :alist a))))
      (let ((window (display-buffer probe)))
        (check "same-window prefix: top-level dedicated window prompts instead of redirecting"
               (and (= prompt-calls 1)
                    (eq window displayable)
                    (eq (window-buffer displayable) probe)))
        (check "same-window prefix: the dedicated window keeps its buffer"
               (not (eq (window-buffer dedicated) probe)))))
    (set-window-dedicated-p dedicated nil)
    (delete-window dedicated)))

;;; ---- the mode's disable removes only its entry
(dp-action-mode -1)
(check "final: the entry is removed, `display-buffer-base-action' untouched"
       (and (null (assq 'dp-action-control-p display-buffer-alist))
            (equal display-buffer-base-action '(nil . nil))))

(princ (if (zerop nfail) "\nALL PASSED\n"
         (format "\n%d CHECK(S) FAILED\n" nfail)))
(expect nfail :to-be 0))

(describe "disbuf-pivot display-buffer-alist entry"
  (it "runs the display checks"
    (display-ask-checks)))
;; Local Variables:
;; read-symbol-shorthands: (("dp-" . "disbuf-pivot-"))
;; End:
