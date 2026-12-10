;;; dispatch-prompt-test.el --- Buttercup tests for Milestone 2 dispatch prompt  -*- lexical-binding: t; -*-

;;; Commentary:
;; Tests for Section 5 of `docs/DESIGN_RULESET.md': window label key
;; generation and uniform fixed-width overflow, key precedence and
;; collision resolution, window label overlays, direct
;; `display-buffer-in-side-window' menu creation, header info and
;; dispatch prompt default, responsive 3/2/1 logical column wrapping,
;; other-window scrolling without changing `selected-window',
;; small-frame echo-area fallback, split actions and split-target
;; selection, `M-0'..`M-6' window-setting toggles with `(KEY . nil)'
;; shadowing, `C-g' abort, "Bypass pivot" (`M-b'), "Leave undisplayed"
;; (`M-n'), and "Use caller intent" (`M-c').

;;; Code:

(require 'buttercup)
(require 'cl-lib)
(require 'disbuf-pivot)
(require 'dp-window-utility)

(describe "disbuf-pivot window label key generation"
  (it "generates decimal 1..9 and zero-padded 01..99 / 001..999 overflow"
    (expect (dp-window-utility--generate-window-labels 3)
            :to-equal '("1" "2" "3"))
    (expect (dp-window-utility--generate-window-labels 9)
            :to-equal '("1" "2" "3" "4" "5" "6" "7" "8" "9"))
    (expect (dp-window-utility--generate-window-labels 12)
            :to-equal '("01" "02" "03" "04" "05" "06" "07" "08" "09"
                        "10" "11" "12"))
    (let ((hundred (dp-window-utility--generate-window-labels 100)))
      (expect (length hundred) :to-be 100)
      (expect (car hundred) :to-equal "001")
      (expect (car (last hundred)) :to-equal "100"))
    ;; 0-based decimal digits
    (expect (dp-window-utility--generate-window-labels
             10 '(?0 ?1 ?2 ?3 ?4 ?5 ?6 ?7 ?8 ?9))
            :to-equal '("0" "1" "2" "3" "4" "5" "6" "7" "8" "9"))
    (expect (dp-window-utility--generate-window-labels
             12 '(?0 ?1 ?2 ?3 ?4 ?5 ?6 ?7 ?8 ?9))
            :to-equal '("00" "01" "02" "03" "04" "05" "06" "07" "08" "09"
                        "10" "11")))

  (it "avoids 0 in decimal overflow when ?0 is taken by a split action"
    (let ((labels (dp-window-utility--generate-window-labels
                   10 '(?1 ?2 ?3 ?4 ?5 ?6 ?7 ?8 ?9)
                   '((?0 split-window-below "Split zero")))))
      (expect (length labels) :to-be 10)
      (expect (cl-some (lambda (l) (string-match-p "0" l)) labels) :to-be nil)
      (expect (car labels) :to-equal "11")))

  (it "skips split keys, deduplicates, and uses uniform base-K overflow for custom lists"
    ;; Home row with default splits b/r/f skips ?f -> 8 usable keys
    (expect (dp-window-utility--generate-window-labels
             8 '(?a ?s ?d ?f ?g ?h ?j ?k ?l))
            :to-equal '("a" "s" "d" "g" "h" "j" "k" "l"))
    (expect (dp-window-utility--generate-window-labels
             12 '(?a ?s ?d ?f ?g ?h ?j ?k ?l))
            :to-equal '("aa" "as" "ad" "ag" "ah" "aj" "ak" "al"
                        "sa" "ss" "sd" "sg"))
    ;; Duplicates removed in order; small custom list overflows uniformly
    (expect (dp-window-utility--generate-window-labels
             6 '(?a ?a ?s ?d ?g ?s))
            :to-equal '("aa" "as" "ad" "ag" "sa" "ss"))
    ;; Mixed list works identically
    (expect (dp-window-utility--generate-window-labels
             8 '(?a ?s ?d ?\; ?1 ?2))
            :to-equal '("aa" "as" "ad" "a;" "a1" "a2" "sa" "ss")))

  (it "warns and falls back to digits 1-9 when fewer than 2 usable keys remain for >1 windows"
    (let ((msgs nil))
      (cl-letf (((symbol-function 'message)
                 (lambda (fmt &rest args)
                   (push (apply #'format fmt args) msgs))))
        (expect (dp-window-utility--generate-window-labels 3 '(?a))
                :to-equal '("1" "2" "3"))
        (expect (dp-window-utility--generate-window-labels 3 '(?b ?r))
                :to-equal '("1" "2" "3"))
        (expect (length msgs) :to-be 2)
        ;; 1 usable key IS sufficient for 1 window (no warning)
        (setq msgs nil)
        (expect (dp-window-utility--generate-window-labels 1 '(?a))
                :to-equal '("a"))
        (expect msgs :to-be nil)))))

(describe "disbuf-pivot key allocation and collision rules"
  (it "resolves Meta-letter and Meta-digit collisions with C-M- fallback when exhausted"
    ;; Free preferred key wins
    (expect (dp-window-utility--allocate-key 'letter ?c nil)
            :to-be (dp-window-utility--meta-event ?c))
    ;; Taken M-c falls back to next free Meta-letter (skipping M-v first)
    (let ((ev (dp-window-utility--allocate-key
               'letter ?c (list (dp-window-utility--meta-event ?c)))))
      (expect ev :to-be (dp-window-utility--meta-event ?a)))
    ;; All M-a..M-z taken -> falls back to C-M-letter
    (let* ((all-meta (mapcar #'dp-window-utility--meta-event
                             (number-sequence ?a ?z)))
           (ev (dp-window-utility--allocate-key 'letter ?c all-meta)))
      (expect ev :to-be (dp-window-utility--ctrl-meta-event ?c)))
    ;; Taken M-1 prefers spare Meta-digits (M-7) before other digits
    (let ((ev (dp-window-utility--allocate-key
               'digit ?1 (list (dp-window-utility--meta-event ?1)))))
      (expect ev :to-be (dp-window-utility--meta-event ?7)))
    ;; All M-0..M-9 taken -> falls back to C-M-digit
    (let* ((all-meta-digits (mapcar #'dp-window-utility--meta-event
                                    (number-sequence ?0 ?9)))
           (ev (dp-window-utility--allocate-key 'digit ?1 all-meta-digits)))
      (expect ev :to-be (dp-window-utility--ctrl-meta-event ?1)))))

(describe "disbuf-pivot window-setting toggles and shadowing"
  (it "initializes present toggles in fixed order and shadows disabled keys with (KEY . nil)"
    (let* ((orig (list (cons 'window-height 20)
                       (cons 'dedicated t)
                       (cons 'body-function #'ignore)
                       (cons 'inhibit-switch-frame t)))
           (orig-copy (copy-tree orig))
           (toggles (dp-window-utility--init-toggles
                     orig '((dedicated . "base action")))))
      ;; Fixed order: dedicated (M-1) before window-height (M-4)
      (expect (mapcar (lambda (x) (plist-get x :key)) toggles)
              :to-equal '(dedicated window-height))
      (expect (mapcar (lambda (x) (plist-get x :digit)) toggles)
              :to-equal '(?1 ?4))
      (expect (plist-get (nth 0 toggles) :source) :to-equal "base action")
      (expect (plist-get (nth 1 toggles) :source) :to-be nil)
      (expect (dp-window-utility--toggles-all-state toggles) :to-be 'on)
      ;; Toggle dedicated off -> mixed, prepends (dedicated . nil) without mutating orig
      (dp-window-utility--toggle-entry toggles 'dedicated)
      (expect (dp-window-utility--toggles-all-state toggles) :to-be 'mixed)
      (let ((eff (dp-window-utility--effective-alist orig toggles)))
        (expect (assq 'dedicated eff) :to-equal '(dedicated . nil))
        (expect (alist-get 'dedicated eff) :to-be nil)
        (expect (alist-get 'window-height eff) :to-be 20)
        (expect (alist-get 'body-function eff) :to-be #'ignore)
        (expect (alist-get 'inhibit-switch-frame eff) :to-be t)
        (expect orig :to-equal orig-copy))
      ;; M-0 on mixed -> turns all off
      (dp-window-utility--toggle-all toggles)
      (expect (dp-window-utility--toggles-all-state toggles) :to-be 'off)
      (let ((eff (dp-window-utility--effective-alist orig toggles)))
        (expect (assq 'dedicated eff) :to-equal '(dedicated . nil))
        (expect (assq 'window-height eff) :to-equal '(window-height . nil)))
      ;; M-0 on off -> restores all to on
      (dp-window-utility--toggle-all toggles)
      (expect (dp-window-utility--toggles-all-state toggles) :to-be 'on)
      (let ((eff (dp-window-utility--effective-alist orig toggles)))
        (expect (alist-get 'dedicated eff) :to-be t)
        (expect (alist-get 'window-height eff) :to-be 20))))

  (it "shadows display-buffer-mark-dedicated when dedicated is toggled off on a split"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (display-buffer-mark-dedicated t)
           (buf (get-buffer-create "*toggle-ded*"))
           ;; M-1 turns dedicated off, then b splits sole window immediately.
           (keys (list (kbd "M-1") [?b]))
           new-win)
      (unwind-protect
          (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                     (lambda (&rest _) (pop keys))))
            (setq new-win (dp-action-choose-window buf '((dedicated . t))))
            (expect (window-live-p new-win) :to-be-truthy)
            ;; (dedicated . nil) shadow overrides display-buffer-mark-dedicated = t!
            (expect (window-dedicated-p new-win) :to-be nil))
        (when (window-live-p new-win) (delete-window new-win))
        (kill-buffer buf)))))

(describe "disbuf-pivot dispatch prompt menu rendering and header info"
  (it "controls header info with disbuf-pivot-header-info while always showing dispatch prompt default"
    (let ((info '(:caller-buffer "Caller buffer: \"*grep*\" [grep-mode]"
                  :caller-intent "Caller intent (xref-jump): direction right"
                  :source-entries ("base action: dedicated")
                  :placement-path "frame \"F2\" > tab \"work\""
                  :window-facts ("selected window cannot display")))
          (default-str "[M-c] Use caller intent (direction right)"))
      ;; t shows all five parts (with Caller buffer: above Caller intent:, Path:, Fact:) + default
      (let* ((dp-header-info t)
             (lines (dp-window-utility--format-header 80 info default-str))
             (text (mapconcat #'identity lines "\n")))
        (expect (nth 0 lines) :to-equal "Caller buffer: \"*grep*\" [grep-mode]")
        (expect (nth 1 lines) :to-equal "Caller intent (xref-jump): direction right")
        (expect text :to-match "Caller buffer: \"\\*grep\\*\" \\[grep-mode\\]")
        (expect text :to-match "Caller intent (xref-jump)")
        (expect text :to-match "base action: dedicated")
        (expect text :to-match "Path: frame \"F2\" > tab \"work\"")
        (expect text :to-match "Fact: selected window cannot display")
        (expect text :to-match "Default \\[SPC\\]: \\[M-c\\] Use caller intent (direction right)"))
      ;; nil hides header info, keeps dispatch prompt default
      (let* ((dp-header-info nil)
             (text (mapconcat #'identity
                              (dp-window-utility--format-header 80 info default-str)
                              "\n")))
        (expect text :not :to-match "Caller buffer:")
        (expect text :not :to-match "xref-jump")
        (expect text :not :to-match "base action")
        (expect text :not :to-match "Path:")
        (expect text :not :to-match "Fact:")
        (expect text :to-match "Default \\[SPC\\]: \\[M-c\\] Use caller intent (direction right)"))
      ;; subset '(caller-buffer) shows only Caller buffer: + default
      (let* ((dp-header-info '(caller-buffer))
             (lines (dp-window-utility--format-header 80 info default-str))
             (text (mapconcat #'identity lines "\n")))
        (expect (nth 0 lines) :to-equal "Caller buffer: \"*grep*\" [grep-mode]")
        (expect text :not :to-match "xref-jump")
        (expect text :not :to-match "base action")
        (expect text :not :to-match "Path:")
        (expect text :not :to-match "Fact:")
        (expect text :to-match "Default \\[SPC\\]: \\[M-c\\] Use caller intent (direction right)"))
      ;; subset list without caller-buffer hides Caller buffer: and Caller intent:
      (let* ((dp-header-info '(placement-path window-facts))
             (text (mapconcat #'identity
                              (dp-window-utility--format-header 80 info default-str)
                              "\n")))
        (expect text :not :to-match "Caller buffer:")
        (expect text :not :to-match "xref-jump")
        (expect text :not :to-match "base action")
        (expect text :to-match "Path: frame \"F2\" > tab \"work\"")
        (expect text :to-match "Fact: selected window cannot display")
        (expect text :to-match "Default \\[SPC\\]: \\[M-c\\] Use caller intent (direction right)"))
      ;; nil default renders Default [SPC]: (None) with [SPC] in dp-inactive-key
      ;; and (None) in shadow even when dp-header-info is nil
      (let* ((dp-header-info nil)
             (lines (dp-window-utility--format-header 80 info nil))
             (line (car lines))
             (spc-pos (string-match "\\[SPC\\]" line))
             (pos (string-match "(None)" line)))
        (expect line :to-equal "Default [SPC]: (None)")
        (expect (get-text-property 0 'face line) :to-be 'bold)
        (expect spc-pos :to-be-truthy)
        (expect (get-text-property spc-pos 'face line) :to-be 'dp-inactive-key)
        (expect (get-text-property (1+ spc-pos) 'face line) :to-be 'dp-inactive-key)
        (expect pos :to-be-truthy)
        (expect (get-text-property pos 'face line) :to-be 'shadow))
      ;; Direct dp-window-utility-dispatch-prompt auto-populates Caller buffer:
      (let* ((noninteractive nil)
             (buf (get-buffer-create "*m5b-direct-cbuf*"))
             (captured-menu nil))
        (with-current-buffer buf
          (emacs-lisp-mode))
        (unwind-protect
            (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                       (lambda (&rest _)
                         (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                           (setq captured-menu
                                 (with-current-buffer mb (buffer-string))))
                         (kbd "M-b"))))
              (let ((dp-header-info t))
                (dp-window-utility-dispatch-prompt buf nil)
                (expect captured-menu
                        :to-match "\\`Caller buffer: \"\\*m5b-direct-cbuf\\*\" \\[emacs-lisp-mode\\]")))
          (kill-buffer buf)))))

  (it "always renders Window settings with (None) when empty and formats Default roles/effects"
    (let* ((win (selected-window))
           (win-entries (list (list :window win :label "1"
                                    :buffer-name "main.el"
                                    :eligible t :splittable t)))
           (caller-active '(:key-label "M-c" :label "Use caller intent"
                            :action caller-intent :active t))
           (caller-inactive '(:key-label "M-c" :label "Use caller intent"
                              :action nil :active nil
                              :inactive-reason "caller supplied no action functions"))
           (groups (dp-window-utility--build-groups
                    win-entries nil caller-inactive nil
                    '(:key-label "M-b" :label "Bypass pivot") nil nil)))
      ;; Three groups always present; Window settings shows (None) in shadow
      (expect (length groups) :to-be 3)
      (let ((set-group (nth 2 groups)))
        (expect (car set-group) :to-equal "Window settings")
        (expect (nth 1 set-group) :to-equal "(None)")
        (expect (get-text-property 0 'face (nth 1 set-group)) :to-be 'shadow))
      ;; Inactive M-c in Dispatch actions uses dp-inactive-key
      (let* ((act-group (nth 1 groups))
             (mc-line (cl-find-if (lambda (s) (string-match-p "\\[M-c\\]" s))
                                  act-group)))
        (expect mc-line :to-be-truthy)
        (expect (get-text-property (string-match "\\[M-c\\]" mc-line)
                                   'face mc-line)
                :to-be 'dp-inactive-key))
      ;; Default formatting with parenthetical role/effect, and nil for inactive M-c
      (expect (substring-no-properties
               (dp-window-utility--resolve-default-desc
                (list :window win :role "selected window")
                win-entries caller-active))
              :to-equal "[1] main.el (selected window)")
      (expect (substring-no-properties
               (dp-window-utility--resolve-default-desc
                '(:action caller-intent :effect "direction right")
                win-entries caller-active))
              :to-equal "[M-c] Use caller intent (direction right)")
      (expect (dp-window-utility--resolve-default-desc
               '(:action caller-intent :effect "direction right")
               win-entries caller-inactive)
              :to-be nil)))

  (it "renders responsive 3/2/1-column layouts with logical hanging-indent wrapping"
    (let* ((groups '(("Windows" "[1] very-long-buffer-name-example.el")
                     ("Dispatch actions" "Split" "  [b] Split below" "Other" "  [M-b] Bypass pivot")
                     ("Window settings" "[M-0] All (on)" "[M-1] dedicated (on, new windows only; base action)"))))
      ;; Wide (90 cols, min 20): 3 columns side by side (two " | " separators)
      (let ((rows-wide (dp-window-utility--layout-groups groups 90 20)))
        (expect rows-wide :to-be-truthy)
        (expect (car rows-wide) :to-match "Windows.* | .*Dispatch actions.* | .*Window settings")
        (dolist (row rows-wide)
          (expect (<= (string-width row) 90) :to-be-truthy)))
      ;; Medium (50 cols, min 20): 2 columns on top, Window settings underneath
      (let ((rows-med (dp-window-utility--layout-groups groups 50 20)))
        (expect rows-med :to-be-truthy)
        (expect (car rows-med) :to-match "Windows.* | .*Dispatch actions")
        (expect (car rows-med) :not :to-match "Window settings")
        (expect (cl-some (lambda (r) (string-match-p "Window settings" r)) rows-med)
                :to-be-truthy)
        (dolist (row rows-med)
          (expect (<= (string-width row) 50) :to-be-truthy)))
      ;; Narrow (25 cols, min 20): 1 stacked column with blank lines between groups
      (let ((rows-narrow (dp-window-utility--layout-groups groups 25 20)))
        (expect rows-narrow :to-be-truthy)
        (expect (car rows-narrow) :to-match "\\`Windows")
        (expect (cl-some (lambda (r) (string-empty-p r)) rows-narrow) :to-be-truthy)
        (expect (cl-some (lambda (r) (string-match-p "Dispatch actions" r)) rows-narrow)
                :to-be-truthy)
        (expect (cl-some (lambda (r) (string-match-p "Window settings" r)) rows-narrow)
                :to-be-truthy)
        (dolist (row rows-narrow)
          (expect (<= (string-width row) 25) :to-be-truthy)))
      ;; Below minimum width (15 < 20): returns nil -> triggers echo-area fallback
      (expect (dp-window-utility--layout-groups groups 15 20) :to-be nil))))

(describe "disbuf-pivot synchronous dispatch prompt interaction"
  (it "draws window-scoped overlays, opens menu directly via side window without intercept, and cleans up"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (shared-buf (get-buffer-create "*shared-ov*"))
           (side-buf (get-buffer-create "*bottom-comp*"))
           (target-buf (get-buffer-create "*target-disp*"))
           (w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (w-side (display-buffer-in-side-window side-buf '((side . bottom) (slot . 0))))
           (override-hits 0)
           (menu-seen nil)
           (sel-during-prompt nil)
           (ov-count-w1 0)
           (ov-count-w2 0)
           (ov-count-side 0)
           (menu-text nil))
      ;; Both w1 and w2 display the SAME buffer (empty buffer too!)
      (set-window-buffer w1 shared-buf)
      (set-window-buffer w2 shared-buf)
      (select-window w1)
      (unwind-protect
          (let ((display-buffer-overriding-action
                 (list (lambda (_b _a)
                         (setq override-hits (1+ override-hits))
                         w1))))
            (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                       (lambda (&rest _)
                         (setq sel-during-prompt (selected-window))
                         (let ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                           (setq menu-seen (and mbuf (get-buffer-window mbuf)))
                           (when mbuf
                             (setq menu-text
                                   (with-current-buffer mbuf (buffer-string)))))
                         ;; Verify per-window overlays on shared-buf and side-buf
                         (with-current-buffer shared-buf
                           (dolist (ov (overlays-in (point-min) (point-max)))
                             (when (eq (overlay-get ov 'window) w1)
                               (setq ov-count-w1 (1+ ov-count-w1)))
                             (when (eq (overlay-get ov 'window) w2)
                               (setq ov-count-w2 (1+ ov-count-w2)))))
                         (with-current-buffer side-buf
                           (dolist (ov (overlays-in (point-min) (point-max)))
                             (when (eq (overlay-get ov 'window) w-side)
                               (setq ov-count-side (1+ ov-count-side)))))
                         [?2])))
              (let ((res (dp-window-utility-dispatch-prompt
                          target-buf '((dedicated . t)))))
                (expect (plist-get res :action) :to-be 'window)
                (expect (plist-get res :window) :to-be w2)))
            ;; Overriding action was NEVER called for the menu buffer
            (expect override-hits :to-be 0)
            ;; Selected window remained on w1 (never moved to menu)
            (expect sel-during-prompt :to-be w1)
            ;; Menu opened in a distinct side window without clobbering w-side
            (expect menu-seen :to-be-truthy)
            (expect (eq menu-seen w-side) :to-be nil)
            (expect (window-live-p w-side) :to-be-truthy)
            (expect (window-buffer w-side) :to-be side-buf)
            ;; M-0 All appears even with only 1 window-setting entry (dedicated)
            (expect menu-text :to-match "\\[M-0\\] All (on)")
            (expect menu-text :to-match "\\[M-1\\] dedicated (on, new windows only)")
            ;; Each window got its own window-scoped overlay
            (expect ov-count-w1 :to-be 1)
            (expect ov-count-w2 :to-be 1)
            (expect ov-count-side :to-be 1)
            ;; Overlays and menu buffer cleaned up after prompt returns
            (expect (get-buffer dp-window-utility--menu-buffer-name) :to-be nil)
            (with-current-buffer shared-buf
              (expect (overlays-in (point-min) (point-max)) :to-be nil)))
        (when (window-live-p w-side) (delete-window w-side))
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer shared-buf)
        (kill-buffer side-buf)
        (kill-buffer target-buf))))

  (it "scrolls a tall menu via scroll-other-window without moving selected-window and leaves C-v/M-v unoccupied"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (buf (get-buffer-create "*scroll-test*"))
           ;; Create enough split actions to exceed side-window cap and force scrolling
           (dp-split-actions
            (cl-loop for ch in '(?a ?b ?c ?d ?e ?f ?g ?h ?i ?j ?k ?l ?m ?n ?o ?p ?q ?r)
                     collect (list ch #'split-window-below
                                   (format "Split action %c" ch))))
           (dp-menu-min-height 5)
           (step 0)
           (start-before nil)
           (start-after-down nil)
           (start-after-up nil)
           (sel-after-scroll nil)
           (ml-text nil)
           (cv-binding 'unset)
           (mv-binding 'unset))
      (unwind-protect
          (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                     (lambda (keymap &optional _prompt)
                       (setq step (1+ step))
                       (let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name))
                              (mwin (and mbuf (get-buffer-window mbuf))))
                         (pcase step
                           (1
                            (setq start-before (window-start mwin)
                                  ml-text (with-current-buffer mbuf
                                            (and (listp mode-line-format)
                                                 (mapconcat #'identity
                                                            mode-line-format "")))
                                  cv-binding (lookup-key keymap (kbd "C-v"))
                                  mv-binding (lookup-key keymap (kbd "M-v")))
                            (kbd "C-M-v"))
                           (2
                            (setq start-after-down (window-start mwin)
                                  sel-after-scroll (selected-window))
                            (kbd "C-M-S-v"))
                           (3
                            (setq start-after-up (window-start mwin))
                            [?1]))))))
            (let ((res (dp-window-utility-dispatch-prompt buf nil)))
              (expect (plist-get res :action) :to-be 'window)
              (expect (plist-get res :window) :to-be w1))
            (expect ml-text :to-match "Scroll:")
            (expect start-after-down :to-be-greater-than start-before)
            (expect start-after-up :to-be-less-than start-after-down)
            (expect sel-after-scroll :to-be w1)
            (expect cv-binding :to-be nil)
            (expect mv-binding :to-be nil))
        (kill-buffer buf))))

  (it "falls back to compact echo-area prompt with overlays when frame is below min column width or height"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (buf (get-buffer-create "*small-frame*")))
      (unwind-protect
          (dolist (mode '(narrow short))
            (let ((dp-menu-min-column-width (if (eq mode 'narrow) 200 20))
                  (dp-menu-min-height (if (eq mode 'short) 100 5))
                  (menu-existed nil)
                  (seen-prompt nil)
                  (had-overlay nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (_keymap &optional prompt)
                           (setq seen-prompt prompt
                                 menu-existed
                                 (and (get-buffer dp-window-utility--menu-buffer-name)
                                      (get-buffer-window
                                       (get-buffer dp-window-utility--menu-buffer-name))))
                           (with-current-buffer (window-buffer w1)
                             (setq had-overlay
                                   (cl-some (lambda (ov) (eq (overlay-get ov 'window) w1))
                                            (overlays-in (point-min) (point-max)))))
                           [?1])))
                (let ((res (dp-window-utility-dispatch-prompt buf nil)))
                  (expect (plist-get res :action) :to-be 'window)
                  (expect (plist-get res :window) :to-be w1)))
              (expect menu-existed :to-be nil)
              (expect had-overlay :to-be-truthy)
              (expect seen-prompt :to-match "Frame too small for menu")))
        (kill-buffer buf))))

  (it "honors custom user scroll-other-window bindings in the dispatch prompt"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (buf (get-buffer-create "*custom-scroll*"))
           (dp-split-actions
            (cl-loop for ch in '(?a ?b ?c ?d ?e ?f ?g ?h ?i ?j ?k ?l ?m ?n ?o ?p ?q ?r)
                     collect (list ch #'split-window-below
                                   (format "Split action %c" ch))))
           (step 0)
           (start-before nil)
           (start-after nil)
           (old-global (current-global-map))
           (custom-map (copy-keymap old-global)))
      (define-key custom-map (kbd "C-c s") #'scroll-other-window)
      (unwind-protect
          (progn
            (use-global-map custom-map)
            (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                       (lambda (&rest _)
                         (setq step (1+ step))
                         (let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name))
                                (mwin (and mbuf (get-buffer-window mbuf))))
                           (pcase step
                             (1
                              (setq start-before (window-start mwin))
                              (kbd "C-c s"))
                             (2
                              (setq start-after (window-start mwin))
                              [?1]))))))
              (let ((res (dp-window-utility-dispatch-prompt buf nil)))
                (expect (plist-get res :window) :to-be w1))
              (expect start-after :to-be-greater-than start-before)))
        (use-global-map old-global)
        (kill-buffer buf))))

  (it "handles multi-key prefix input and DEL prefix cancel cleanly"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (dp-window-keys '(?a ?s))
           (w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (w3 (split-window w2 nil 'right))
           (buf (get-buffer-create "*multi-key*"))
           ;; 3 windows with 2 keys -> "aa", "as", "sa".
           ;; Press a -> prefix "a-", press DEL -> cleared, press s -> "s-", press a -> w3!
           (keys (list [?a] [?\177] [?s] [?a]))
           (prompts nil))
      (unwind-protect
          (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                     (lambda (_keymap &optional prompt)
                       (push prompt prompts)
                       (pop keys))))
            (let ((res (dp-window-utility-dispatch-prompt buf nil)))
              (expect (plist-get res :action) :to-be 'window)
              (expect (plist-get res :window) :to-be w3))
            (setq prompts (nreverse prompts))
            (expect (nth 1 prompts) :to-match "Window key: a-")
            (expect (nth 3 prompts) :to-match "Window key: s-"))
        (when (window-live-p w3) (delete-window w3))
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer buf))))

  (it "splits 1 splittable window immediately (even if dedicated), reads target for >1, and rejects 0 splittable"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (side-buf (get-buffer-create "*split-side*"))
           (ded-buf (get-buffer-create "*split-ded*"))
           (target-buf (get-buffer-create "*split-target*"))
           (w-side (display-buffer-in-side-window side-buf '((side . right))))
           w-new)
      ;; Sole normal window w1 is dedicated to ded-buf, plus side window -> 1 splittable!
      (set-window-buffer w1 ded-buf)
      (set-window-dedicated-p w1 t)
      (unwind-protect
          (progn
            ;; Case 1: 1 splittable window -> splits immediately on 'b' with TYPE = 'window
            (let ((read-count 0))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (setq read-count (1+ read-count))
                           [?b])))
                (setq w-new (dp-action-choose-window target-buf '((dedicated . t))))
                (expect read-count :to-be 1)
                (expect (window-live-p w-new) :to-be-truthy)
                (expect (not (eq w-new w1)) :to-be-truthy)
                (expect (window-buffer w-new) :to-be target-buf)
                ;; TYPE = 'window applies (dedicated . t) to the newly split window!
                (expect (window-dedicated-p w-new) :to-be-truthy)
                ;; Original dedicated window remains dedicated to ded-buf
                (expect (window-dedicated-p w1) :to-be-truthy)
                (expect (window-buffer w1) :to-be ded-buf)))
            ;; Case 2: >1 splittable windows (w1 + w-new) -> split-target selection
            ;; Press r (split right), try side window label (rejected), press 1 (dedicated w1 -> splittable!)
            (let* ((scope-now (dp-window-utility--scope-windows))
                   (side-idx (1+ (cl-position w-side scope-now)))
                   (keys (list [?r]
                               (vector (+ ?0 side-idx))
                               [?1]))
                   (msgs nil)
                   w-split2)
              (unwind-protect
                  (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                             (lambda (&rest _) (pop keys)))
                            ((symbol-function 'message)
                             (lambda (fmt &rest args)
                               (push (apply #'format fmt args) msgs))))
                    (let ((res (dp-window-utility-dispatch-prompt target-buf nil)))
                      (expect (plist-get res :action) :to-be 'split)
                      (setq w-split2 (plist-get res :window))
                      (expect (window-live-p w-split2) :to-be-truthy)
                      (expect (window-dedicated-p w-split2) :to-be nil)
                      (expect (cl-some (lambda (m) (string-match-p "side window" m)) msgs)
                              :to-be-truthy)))
                (when (window-live-p w-split2) (delete-window w-split2))))
            ;; Case 3: 0 splittable windows (unsplittable frame) -> reports and remains open
            (let ((orig-fp (symbol-function 'frame-parameter))
                  (keys (list [?b] (kbd "M-b")))
                  (msgs nil))
              (cl-letf (((symbol-function 'frame-parameter)
                         (lambda (frame param)
                           (if (eq param 'unsplittable) t
                             (funcall orig-fp frame param))))
                        ((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _) (pop keys)))
                        ((symbol-function 'message)
                         (lambda (fmt &rest args)
                           (push (apply #'format fmt args) msgs))))
                (let ((res (dp-window-utility-dispatch-prompt target-buf nil)))
                  (expect (plist-get res :action) :to-be 'bypass)
                  (expect (cl-some (lambda (m) (string-match-p "no splittable" m)) msgs)
                          :to-be-truthy)))))
        (when (window-live-p w-new)
          (set-window-dedicated-p w-new nil)
          (delete-window w-new))
        (when (window-live-p w-side) (delete-window w-side))
        (set-window-dedicated-p w1 nil)
        (kill-buffer side-buf)
        (kill-buffer ded-buf)
        (kill-buffer target-buf))))

  (it "handles C-g abort, M-b Bypass pivot, M-n Leave undisplayed, and M-c Use caller intent"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (buf (get-buffer-create "*outcomes*")))
      (set-window-dedicated-p w1 t)
      (select-window w1)
      (dp-action-mode +1)
      (unwind-protect
          (progn
            ;; 1. C-g aborts with quit and runs NO later action functions
            (let ((later-ran nil)
                  (quitted nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _) (kbd "C-g")))
                        ((symbol-function 'display-buffer-pop-up-window)
                         (lambda (_b _a) (setq later-ran t) w2)))
                (condition-case nil
                    (display-buffer buf '((display-buffer-pop-up-window)))
                  (quit (setq quitted t)))
                (expect quitted :to-be t)
                (expect later-ran :to-be nil)
                ;; Menu and overlays cleaned up on quit
                (expect (get-buffer dp-window-utility--menu-buffer-name) :to-be nil)))

            ;; 2. M-b Bypass pivot returns nil without quit; later function gets ORIGINAL untouched alist
            (let ((seen-ded 'unset)
                  (keys (list (kbd "M-1") (kbd "M-b")))
                  (other-buf (get-buffer-create "*outcomes-other*")))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _) (pop keys)))
                        ((symbol-function 'display-buffer-pop-up-window)
                         (lambda (b a)
                           (setq seen-ded (alist-get 'dedicated a))
                           (set-window-buffer w2 b)
                           w2)))
                (let ((win (display-buffer
                            buf '((display-buffer-pop-up-window)
                                  (dedicated . t)))))
                  (expect win :to-be w2)
                  ;; M-1 toggle is local only; bypass hands original (dedicated . t) to Emacs
                  (expect seen-ded :to-be t)))
              ;; Reset w2 so subsequent sub-cases reach the dispatch prompt instead of reusing w2
              (set-window-buffer w2 other-buf)

              ;; 3. M-n Leave undisplayed: only active when allow-no-window is non-nil
              (let ((later-ran nil))
                (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                           (lambda (&rest _) (kbd "M-n")))
                          ((symbol-function 'display-buffer-pop-up-window)
                           (lambda (_b _a) (setq later-ran t) w2)))
                  (let ((res (display-buffer
                              buf '((display-buffer-pop-up-window)
                                    (allow-no-window . t)))))
                    (expect res :to-be nil)
                    (expect later-ran :to-be nil))))
              ;; Without allow-no-window, M-n is NOT bound (ignored, remains open until next key)
              (let ((keys (list (kbd "M-n") [?2])))
                (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                           (lambda (&rest _) (pop keys))))
                  (expect (display-buffer buf) :to-be w2)))
              (set-window-buffer w2 other-buf)

              ;; 4. M-c Use caller intent runs caller's function list with locally toggled alist
              ;; and re-opens prompt if all caller functions return nil
              (let ((seen-ded 'unset)
                    (caller-calls 0)
                    (keys (list (kbd "M-1") (kbd "M-c"))))
                (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                           (lambda (&rest _) (pop keys)))
                          ((symbol-function 'display-buffer-pop-up-window)
                           (lambda (b a)
                             (setq caller-calls (1+ caller-calls)
                                   seen-ded (alist-get 'dedicated a))
                             (set-window-buffer w2 b)
                             w2)))
                  (let ((win (display-buffer
                              buf '((display-buffer-pop-up-window)
                                    (dedicated . t)))))
                    (expect win :to-be w2)
                    (expect caller-calls :to-be 1)
                    ;; M-1 toggled dedicated off -> shadowed as nil for caller intent run!
                    (expect seen-ded :to-be nil))))
              (set-window-buffer w2 other-buf)
              ;; Caller function returning nil re-opens dispatch prompt
              (let ((keys (list (kbd "M-c") [?2]))
                    (caller-calls 0))
                (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                           (lambda (&rest _) (pop keys)))
                          ((symbol-function 'display-buffer-pop-up-window)
                           (lambda (_b _a)
                             (setq caller-calls (1+ caller-calls))
                             nil)))
                  (let ((win (display-buffer
                              buf '((display-buffer-pop-up-window)))))
                    (expect win :to-be w2)
                    (expect caller-calls :to-be 1))))
              (kill-buffer other-buf)))
        (dp-action-mode -1)
        (set-window-dedicated-p w1 nil)
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer buf))))

  (it "re-opens prompt on split failure, supports DEL back from split-target selection, and propagates TYPE properly"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (buf (get-buffer-create "*split-recover*"))
           (other (get-buffer-create "*split-other*")))
      (set-window-buffer w1 other)
      (set-window-buffer w2 other)
      (select-window w1)
      (unwind-protect
          (progn
            ;; DEL during split-target selection returns to main prompt; then [1] displays with TYPE 'reuse
            ;; (normal window does NOT become dedicated even with (dedicated . t), and inhibits same-window cleared)
            (let ((keys (list [?b] [?\177] [?1])))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _) (pop keys))))
                (let ((win (dp-action-choose-window
                            buf '((dedicated . t) (inhibit-same-window . t)))))
                  (expect win :to-be w1)
                  (expect (window-buffer w1) :to-be buf)
                  (expect (window-dedicated-p w1) :to-be nil))))
            ;; Split error reports message, re-opens menu, and allows picking w2
            (set-window-buffer w1 other)
            (let ((dp-split-actions
                   (list (list ?x (lambda () (error "too tiny")) "Failing split")))
                  (keys (list [?x] [?1] [?2]))
                  (msgs nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _) (pop keys)))
                        ((symbol-function 'message)
                         (lambda (fmt &rest args)
                           (push (apply #'format fmt args) msgs))))
                (let ((win (dp-action-choose-window buf nil)))
                  (expect win :to-be w2)
                  (expect (cl-some (lambda (m) (string-match-p "too tiny" m)) msgs)
                          :to-be-truthy)))))
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer buf)
        (kill-buffer other))))

  (it "never clobbers an existing bottom side window when horizontal split is impossible"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (comp (get-buffer-create "*comp-noclopper*"))
           (target (get-buffer-create "*target-noclopper*"))
           (w-comp (display-buffer-in-side-window
                    comp '((side . bottom) (slot . 0) (window-height . 6))))
           (orig-params (copy-alist (window-parameters w-comp)))
           (menu-seen 'unset)
           (prompt-seen nil))
      (unwind-protect
          (progn
            ;; Case 1: window-min-width too large to split w-comp horizontally -> echo-area fallback,
            ;; w-comp buffer/slot/parameters completely untouched!
            (let ((window-min-width 45))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (_keymap &optional prompt)
                           (setq prompt-seen prompt
                                 menu-seen (get-buffer-window
                                            (get-buffer dp-window-utility--menu-buffer-name)))
                           (kbd "M-b"))))
                (let ((res (dp-window-utility-dispatch-prompt
                            target nil :default "Default cue")))
                  (expect (plist-get res :action) :to-be 'bypass)))
              (expect menu-seen :to-be nil)
              (expect prompt-seen :to-match "Frame too small for menu")
              ;; Dispatch prompt default is ALWAYS shown even in small-frame echo-area fallback,
              ;; and a string :default never advertises an active [SPC]!
              (expect prompt-seen :to-match "Default \\[SPC\\]: Default cue")
              (let ((spc-pos (string-match "\\[SPC\\]" prompt-seen)))
                (expect (get-text-property spc-pos 'face prompt-seen)
                        :to-be 'dp-inactive-key)
                (expect (get-text-property (1+ spc-pos) 'face prompt-seen)
                        :to-be 'dp-inactive-key))
              (expect (window-live-p w-comp) :to-be-truthy)
              (expect (window-buffer w-comp) :to-be comp)
              (expect (window-parameter w-comp 'window-slot) :to-be 0)
              (expect (window-parameter w-comp 'no-other-window)
                      :to-be (alist-get 'no-other-window orig-params)))
            ;; Case 2: short existing bottom side window (height 3 < min-height 5) -> untouched!
            (delete-window w-comp)
            (setq w-comp (display-buffer-in-side-window
                          comp '((side . bottom) (slot . 0)
                                 (window-height . 3)
                                 (preserve-size . (nil . t)))))
            (setq menu-seen 'unset)
            (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                       (lambda (&rest _)
                         (setq menu-seen (get-buffer-window
                                          (get-buffer dp-window-utility--menu-buffer-name)))
                         (kbd "M-b"))))
              (dp-window-utility-dispatch-prompt target nil)
              (expect menu-seen :to-be nil)
              (expect (window-live-p w-comp) :to-be-truthy)
              (expect (window-buffer w-comp) :to-be comp)
              (expect (window-parameter w-comp 'window-slot) :to-be 0)))
        (when (window-live-p w-comp) (delete-window w-comp))
        (kill-buffer comp)
        (kill-buffer target))))

  (it "updates Windows group faces and preserves echo-area rejection feedback during split-target selection"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (ded-buf (get-buffer-create "*split-ui-ded*"))
           (side-buf (get-buffer-create "*split-ui-side*"))
           (target (get-buffer-create "*split-ui-target*"))
           (w-side (display-buffer-in-side-window side-buf '((side . right))))
           (step 0)
           (w1-face-main nil)
           (w1-face-split nil)
           (w-side-face-split nil)
           (w1-ov-face-main nil)
           (w1-ov-face-split nil)
           (w-side-ov-face-split nil)
           (prompt-after-reject nil)
           (scope-now nil)
           (side-idx nil)
           w-new)
      (set-window-buffer w1 ded-buf)
      (set-window-dedicated-p w1 t)
      (setq scope-now (dp-window-utility--scope-windows))
      (setq side-idx (1+ (cl-position w-side scope-now)))
      (unwind-protect
          (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                     (lambda (_keymap &optional prompt)
                       (setq step (1+ step))
                       (let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name))
                              (find-label-face
                               (lambda (lbl)
                                 (when mbuf
                                   (with-current-buffer mbuf
                                     (save-excursion
                                       (goto-char (point-min))
                                       (when (search-forward (format "[%s]" lbl) nil t)
                                         (get-text-property (match-beginning 0) 'face)))))))
                              (find-overlay-face
                               (lambda (win)
                                 (with-current-buffer (window-buffer win)
                                   (cl-some
                                    (lambda (ov)
                                      (when (eq (overlay-get ov 'window) win)
                                        (let ((txt (overlay-get ov 'before-string)))
                                          (when (and txt (string-match "\\[" txt))
                                            (get-text-property (match-beginning 0) 'face txt)))))
                                    (overlays-in (point-min) (point-max)))))))
                         (pcase step
                           (1
                            (setq w1-face-main (funcall find-label-face "1")
                                  w1-ov-face-main (funcall find-overlay-face w1))
                            [?r])
                           (2
                            (setq w1-face-split (funcall find-label-face "1")
                                  w-side-face-split (funcall find-label-face
                                                             (number-to-string side-idx))
                                  w1-ov-face-split (funcall find-overlay-face w1)
                                  w-side-ov-face-split (funcall find-overlay-face w-side))
                            ;; Reject side window first
                            (vector (+ ?0 side-idx)))
                           (3
                            ;; Echo-area feedback must be present in the NEXT prompt!
                            (setq prompt-after-reject prompt)
                            [?1]))))))
            (let ((res (dp-window-utility-dispatch-prompt target nil)))
              (expect (plist-get res :action) :to-be 'split)
              (setq w-new (plist-get res :window)))
            ;; In main mode, dedicated w1 was ineligible; in split-target mode, it is splittable!
            (expect w1-face-main :to-be 'dp-inactive-key)
            (expect w1-face-split :to-be 'dp-active-key)
            (expect w1-ov-face-main :to-be 'dp-inactive-key-overlay)
            (expect w1-ov-face-split :to-be 'dp-active-key-overlay)
            ;; Side window remains ineligible in split-target mode
            (expect w-side-face-split :to-be 'dp-inactive-key)
            (expect w-side-ov-face-split :to-be 'dp-inactive-key-overlay)
            ;; Rejection reason was NOT wiped out by the next read prompt
            (expect prompt-after-reject :to-match "cannot split \\*split-ui-side\\* (side window)"))
        (when (window-live-p w-new) (delete-window w-new))
        (when (window-live-p w-side) (delete-window w-side))
        (set-window-dedicated-p w1 nil)
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer ded-buf)
        (kill-buffer side-buf)
        (kill-buffer target))))

  (it "shows inactive M-c with dp-inactive-key and echoes rationale on press while keeping prompt open"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (buf (get-buffer-create "*inactive-mc*"))
           (step 0)
           (mc-face nil)
           (win-settings-text nil)
           (default-text nil)
           (prompt-after-mc nil)
           (msgs nil))
      (unwind-protect
          (cl-letf (((symbol-function 'message)
                     (lambda (fmt &rest args)
                       (push (apply #'format fmt args) msgs)))
                    ((symbol-function 'dp-window-utility--read-key-vector)
                     (lambda (_keymap &optional prompt)
                       (setq step (1+ step))
                       (pcase step
                         (1
                          (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                            (with-current-buffer mbuf
                              (let ((txt (buffer-string)))
                                (setq win-settings-text txt
                                      default-text txt))
                              (goto-char (point-min))
                              (when (search-forward "[M-c]" nil t)
                                (setq mc-face (get-text-property (match-beginning 0) 'face)))))
                          (kbd "M-c"))
                         (2
                          (setq prompt-after-mc prompt)
                          [?1])))))
            (let ((res (dp-window-utility-dispatch-prompt
                        buf nil
                        :caller-action
                        '(:label "Use caller intent"
                          :action nil
                          :inactive-reason "tab or frame target already chosen"))))
              (expect (plist-get res :action) :to-be 'window)
              (expect (plist-get res :window) :to-be w1)
              (expect step :to-be 2)
              (expect mc-face :to-be 'dp-inactive-key)
              (expect win-settings-text :to-match "Window settings")
              (expect win-settings-text :to-match "(None)")
              (expect default-text :to-match "Default \\[SPC\\]: (None)")
              (expect prompt-after-mc
                      :to-match "inactive (tab or frame target already chosen)")
              (expect (cl-some
                       (lambda (m)
                         (string-match-p "inactive (tab or frame target already chosen)" m))
                       msgs)
                      :to-be-truthy)))
        (kill-buffer buf))))

  (it "preserves scrolled menu window-start AND window-point across toggle refreshes"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (buf (get-buffer-create "*scroll-refresh*"))
           (dp-split-actions
            (cl-loop for ch in '(?a ?b ?c ?d ?e ?f ?g ?h ?i ?j ?k ?l ?m ?n ?o ?p ?q ?r)
                     collect (list ch #'split-window-below
                                   (format "Split action %c" ch))))
           (step 0)
           (start-scrolled nil)
           (start-after-toggle nil)
           (point-after-toggle nil))
      (unwind-protect
          (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                     (lambda (&rest _)
                       (setq step (1+ step))
                       (let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name))
                              (mwin (and mbuf (get-buffer-window mbuf))))
                         (pcase step
                           (1 (kbd "C-M-v"))
                           (2
                            (setq start-scrolled (window-start mwin))
                            (kbd "M-1"))
                           (3
                            (setq start-after-toggle (window-start mwin)
                                  point-after-toggle (window-point mwin))
                            [?1]))))))
            (let ((res (dp-window-utility-dispatch-prompt buf '((dedicated . t)))))
              (expect (plist-get res :window) :to-be w1))
            (expect start-scrolled :to-be-greater-than 1)
            (expect start-after-toggle :to-be-greater-than 1)
            (expect point-after-toggle :not :to-be-less-than start-after-toggle))
        (kill-buffer buf))))

  (it "handles real read-key-sequence-vector input including TTY ESC, ESC C-g, C-c C-g, and scroll keys"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (buf (get-buffer-create "*real-keys*")))
      (unwind-protect
          (progn
            ;; Real TTY ESC 1 (toggle dedicated off) + ?2
            (let ((unread-command-events (list 27 ?1 ?2)))
              (let ((res (dp-window-utility-dispatch-prompt buf '((dedicated . t)))))
                (expect (plist-get res :action) :to-be 'window)
                (expect (plist-get res :window) :to-be w2)
                (expect (assq 'dedicated (plist-get res :alist))
                        :to-equal '(dedicated . nil))))
            ;; Real ESC C-g (C-M-g) aborts cleanly!
            (let ((unread-command-events (list 27 7))
                  (quitted nil))
              (condition-case nil
                  (dp-window-utility-dispatch-prompt buf nil)
                (quit (setq quitted t)))
              (expect quitted :to-be t)
              (expect (get-buffer dp-window-utility--menu-buffer-name) :to-be nil))
            ;; Real C-c C-g mid custom multi-key scroll prefix aborts cleanly!
            (let* ((old-global (current-global-map))
                   (cmap (copy-keymap old-global))
                   (quitted nil))
              (define-key cmap (kbd "C-c s") #'scroll-other-window)
              (unwind-protect
                  (progn
                    (use-global-map cmap)
                    (let ((unread-command-events (list 3 7)))
                      (condition-case nil
                          (dp-window-utility-dispatch-prompt buf nil)
                        (quit (setq quitted t))))
                    (expect quitted :to-be t))
                (use-global-map old-global)))
            ;; Real M-next / M-prior scroll + TTY ESC b bypass
            (let ((unread-command-events (list 'M-next 'M-prior 27 ?b)))
              (let ((res (dp-window-utility-dispatch-prompt buf nil)))
                (expect (plist-get res :action) :to-be 'bypass))))
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer buf))))

  (it "hardens wrapping, key sanitization, two-pass allocation, and dead-window recovery"
    ;; Wrapping leading-space line with long unbreakable word produces NO empty line
    (let ((wrapped (dp-window-utility--wrap-line
                    "  [b] Supercalifragilisticexpialidocious" 12 6)))
      (expect (cl-some #'string-empty-p wrapped) :to-be nil)
      (dolist (line wrapped)
        (expect (<= (string-width line) 12) :to-be-truthy)))
    ;; Newlines and tabs are sanitized and never break column alignment
    (let* ((groups '(("Windows" "[1] bad\nname\there")
                     ("Dispatch actions" "Other" "  [M-b] Bypass pivot")))
           (rows (dp-window-utility--layout-groups groups 60 20)))
      (dolist (row rows)
        (expect (string-match-p "[\n\t]" row) :to-be nil)
        (expect (<= (string-width row) 60) :to-be-truthy)))
    ;; C-g and DEL are excluded from window keys; all-digit split keys fall back to letters
    (expect (dp-window-utility--usable-window-keys '(?\C-g ?\177 ?a ?s) nil)
            :to-equal '(?a ?s))
    (let* ((digit-splits (mapcar (lambda (d) (list d #'split-window-below "S"))
                                 '(?1 ?2 ?3 ?4 ?5 ?6 ?7 ?8 ?9)))
           (labels (cl-letf (((symbol-function 'message) #'ignore))
                     (dp-window-utility--generate-window-labels
                      3 '(?1 ?2 ?3) digit-splits))))
      (expect labels :to-equal '("a" "b" "c")))
    ;; Two-pass allocation: colliding toggle cannot steal another present toggle's preferred key
    (let* ((used (list (dp-window-utility--meta-event ?1)
                       (dp-window-utility--meta-event ?7)
                       (dp-window-utility--meta-event ?8)
                       (dp-window-utility--meta-event ?9)
                       (dp-window-utility--meta-event ?2)
                       (dp-window-utility--meta-event ?3)))
           (alloc (car (dp-window-utility--allocate-keys-batch
                        'digit '(?1 ?4) used))))
      ;; ?4 keeps its preferred M-4; ?1 takes next free M-5 instead of stealing M-4!
      (expect (nth 1 alloc) :to-be (dp-window-utility--meta-event ?4))
      (expect (nth 0 alloc) :not :to-be (dp-window-utility--meta-event ?4)))
    ;; Dead window returned from dispatch prompt re-opens prompt with feedback
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (w-dead (split-window w2 nil 'right))
           (buf (get-buffer-create "*dead-recover*"))
           (calls 0)
           (seen-fb nil))
      (delete-window w-dead)
      (unwind-protect
          (cl-letf (((symbol-function 'dp-window-utility-dispatch-prompt)
                     (lambda (_b a &rest args)
                       (setq calls (1+ calls))
                       (if (= calls 1)
                           (list :action 'window :window w-dead :alist a)
                         (setq seen-fb (plist-get args :initial-feedback))
                         (list :action 'window :window w2 :alist a)))))
            (let ((win (dp-action-choose-window buf nil)))
              (expect win :to-be w2)
              (expect calls :to-be 2)
              (expect seen-fb :to-match "no longer live")))
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer buf))))

  (it "excludes ESC, supports Meta split keys with end-to-end collision reallocation, and ignores active input methods"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (buf (get-buffer-create "*meta-split-im*")))
      (unwind-protect
          (progn
            ;; ESC (?\e) in window-keys or split-actions is excluded and never crashes Meta bindings
            (expect (dp-window-utility--usable-window-keys '(?\e ?\C-g ?\177 ?a ?s) nil)
                    :to-equal '(?a ?s))
            (let ((dp-split-actions '((?\e split-window-below "Split ESC")))
                  (dp-window-keys '(?\e ?1 ?2 ?3)))
              (let ((unread-command-events (list 27 ?b)))
                (let ((res (dp-window-utility-dispatch-prompt buf nil)))
                  (expect (plist-get res :action) :to-be 'bypass))))
            ;; Meta split keys (?\M-b and ?\M-1) win; Bypass reallocates to M-a and dedicated to M-7!
            (let* ((dp-split-actions
                    (list (list ?\M-b #'split-window-below "Split M-b")
                          (list ?\M-1 #'split-window-right "Split M-1")))
                   (seen-bypass nil))
              ;; Press M-7 (reallocated dedicated toggle off), then ?2 -> (dedicated . nil)
              (let ((unread-command-events (list ?\M-7 ?2)))
                (let ((res (dp-window-utility-dispatch-prompt buf '((dedicated . t)))))
                  (expect (plist-get res :action) :to-be 'window)
                  (expect (plist-get res :window) :to-be w2)
                  (expect (assq 'dedicated (plist-get res :alist))
                          :to-equal '(dedicated . nil))))
              ;; Press M-a -> reallocated Bypass pivot!
              (let ((unread-command-events (list ?\M-a)))
                (setq seen-bypass (dp-window-utility-dispatch-prompt buf nil))
                (expect (plist-get seen-bypass :action) :to-be 'bypass))
              ;; Press M-b -> actually executes the ?\M-b split action!
              (let ((unread-command-events (list ?\M-b ?1))
                    w-split)
                (unwind-protect
                    (let ((res (dp-window-utility-dispatch-prompt buf nil)))
                      (expect (plist-get res :action) :to-be 'split)
                      (setq w-split (plist-get res :window))
                      (expect (window-live-p w-split) :to-be-truthy))
                  (when (window-live-p w-split) (delete-window w-split)))))
            ;; Active input-method-function must NOT intercept dispatch prompt keys
            (let ((input-method-function (lambda (_key) (list ?あ)))
                  (unread-command-events (list ?2)))
              (let ((res (dp-window-utility-dispatch-prompt buf nil)))
                (expect (plist-get res :action) :to-be 'window)
                (expect (plist-get res :window) :to-be w2)))
            ;; GUI C-M-g (?\M-\C-g) aborts cleanly in main prompt and split-target selection
            (let ((unread-command-events (list ?\M-\C-g))
                  (quitted nil))
              (condition-case nil
                  (dp-window-utility-dispatch-prompt buf nil)
                (quit (setq quitted t)))
              (expect quitted :to-be t))
            (let ((unread-command-events (list ?b ?\M-\C-g))
                  (quitted nil))
              (condition-case nil
                  (dp-window-utility-dispatch-prompt buf nil)
                (quit (setq quitted t)))
              (expect quitted :to-be t))
            ;; C-M-g is never allocated even when all other Meta/C-M- letters are taken
            (let* ((all-meta (mapcar #'dp-window-utility--meta-event
                                     (number-sequence ?a ?z)))
                   (all-cm-except-g
                    (mapcar #'dp-window-utility--ctrl-meta-event
                            (cl-remove ?g (number-sequence ?a ?z))))
                   (ev (dp-window-utility--allocate-key
                        'letter ?c (append all-meta all-cm-except-g))))
              (expect ev :to-be nil)))
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer buf))))

  (it "keeps window-start line-aligned on toggle refresh, resets/restores scroll around split-target selection, and isolates menu buffer settings"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (buf (get-buffer-create "*scroll-bolp*"))
           (dp-split-actions
            (cl-loop for ch in '(?a ?b ?c ?d ?e ?f ?g ?h ?i ?j ?k ?l ?m ?n ?o ?p ?q ?r)
                     collect (list ch #'split-window-below
                                   (format "Split action %c" ch))))
           (step 0)
           (line-before nil)
           (bolp-after-toggle nil)
           (line-after-toggle nil)
           (start-in-split nil)
           (line-after-del nil)
           (seen-line-nums 'unset)
           (seen-trail-ws 'unset)
           (seen-fill-col 'unset)
           (orig-dln (default-value 'display-line-numbers))
           (orig-stw (default-value 'show-trailing-whitespace))
           (orig-dfc (default-value 'display-fill-column-indicator)))
      (unwind-protect
          (progn
            (setq-default display-line-numbers t
                          show-trailing-whitespace t
                          display-fill-column-indicator t)
            (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                       (lambda (&rest _)
                         (setq step (1+ step))
                         (let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name))
                                (mwin (and mbuf (get-buffer-window mbuf))))
                           (pcase step
                             (1
                              (setq seen-line-nums (buffer-local-value 'display-line-numbers mbuf)
                                    seen-trail-ws (buffer-local-value 'show-trailing-whitespace mbuf)
                                    seen-fill-col (buffer-local-value 'display-fill-column-indicator mbuf))
                              (kbd "C-M-v"))
                             (2
                              (setq line-before
                                    (with-current-buffer mbuf
                                      (line-number-at-pos (window-start mwin))))
                              (kbd "M-1"))
                             (3
                              (with-current-buffer mbuf
                                (goto-char (window-start mwin))
                                (setq bolp-after-toggle (bolp)
                                      line-after-toggle (line-number-at-pos (point))))
                              [?b])
                             (4
                              (setq start-in-split (window-start mwin))
                              [?\177])
                             (5
                              (setq line-after-del
                                    (with-current-buffer mbuf
                                      (line-number-at-pos (window-start mwin))))
                              [?1]))))))
              (let ((res (dp-window-utility-dispatch-prompt
                          buf '((dedicated . t) (window-height . 20)))))
                (expect (plist-get res :window) :to-be w1))
              (expect seen-line-nums :to-be nil)
              (expect seen-trail-ws :to-be nil)
              (expect seen-fill-col :to-be nil)
              (expect line-before :to-be-greater-than 1)
              (expect bolp-after-toggle :to-be t)
              (expect line-after-toggle :to-be line-before)
              (expect start-in-split :to-be 1)
              (expect line-after-del :to-be line-before)))
        (setq-default display-line-numbers orig-dln
                      show-trailing-whitespace orig-stw
                      display-fill-column-indicator orig-dfc)
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer buf))))

  (it "restores bottom side window snapshots if split-window-no-error fails, handles hscroll/invisible overlays, word-boundary wrap, GUI scroll areas, and small-frame toggle keys"
    ;; 1. Word-boundary wrap does not prematurely break when tail begins with space
    (expect (dp-window-utility--wrap-line "Caller: direction right" 17 8)
            :to-equal '("Caller: direction" "        right"))

    ;; 2. --resolve-default-desc supports custom :action symbols
    (expect (dp-window-utility--resolve-default-desc
             '(:action full-frame) nil
             '(:key-label "M-c" :label "Display full frame" :action full-frame))
            :to-match "\\[M-c\\] Display full frame")

    ;; 3. --bind-scroll-keys binds mouse-wheel areas and skips menu-bar and clobbering sequences
    (let ((map (make-sparse-keymap)))
      (define-key map (kbd "M-1") '(toggle . dedicated))
      (dp-window-utility--bind-scroll-keys
       map (cons (list [menu-bar edit scroll] [27 ?1 ?x] (kbd "C-c s")) nil) nil)
      (expect (lookup-key map [menu-bar]) :to-be nil)
      (expect (lookup-key map (kbd "M-1")) :to-equal '(toggle . dedicated))
      (expect (lookup-key map (kbd "C-c s")) :to-equal '(scroll . up))
      (expect (lookup-key map [mode-line mouse-5])
              :to-equal '(mouse-scroll . wheel-down))
      (expect (lookup-key map [left-fringe wheel-down])
              :to-equal '(mouse-scroll . wheel-down))
      (expect (lookup-key map [vertical-scroll-bar wheel-up])
              :to-equal '(mouse-scroll . wheel-up)))

    ;; 4. --no-splittable-reason reports "only side windows" when dead and live side windows mix
    (delete-other-windows)
    (let* ((w1 (selected-window))
           (w-dead (split-window w1 nil 'below))
           (sbuf (get-buffer-create "*side-mix*"))
           (w-side (display-buffer-in-side-window sbuf '((side . right)))))
      (delete-window w-dead)
      (unwind-protect
          (expect (dp-window-utility--no-splittable-reason
                   (selected-frame)
                   (list (list :window w-dead) (list :window w-side)))
                  :to-equal "only side windows")
        (when (window-live-p w-side) (delete-window w-side))
        (kill-buffer sbuf)))

    ;; 5. --overlay-position advances past leading invisible overlays and offsets hscroll
    (delete-other-windows)
    (let* ((w1 (selected-window))
           (w2 (split-window w1 nil 'below))
           (b-invis (get-buffer-create "*ov-invis*"))
           (b-hsc (get-buffer-create "*ov-hscroll*")))
      (unwind-protect
          (progn
            (with-current-buffer b-invis
              (insert "HIDDEN_PREFIXvisible text\n")
              (let ((inv (make-overlay 1 14)))
                (overlay-put inv 'invisible t)))
            (set-window-buffer w1 b-invis)
            (expect (dp-window-utility--overlay-position w1) :to-equal '(14 . 0))

            (with-current-buffer b-hsc
              (setq-local truncate-lines t)
              (insert "\n" (make-string 80 ?x) "\n"))
            (set-window-buffer w2 b-hsc)
            (set-window-hscroll w2 15)
            ;; Empty first line on TTY (vis-col = 16) pads with 16 spaces
            (expect (dp-window-utility--overlay-position w2) :to-equal '(1 . 16)))
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer b-invis)
        (kill-buffer b-hsc)))

    ;; 6. Belt-and-suspenders --restore-side-snapshots path + small-frame echo lists individual toggles
    (delete-other-windows)
    (let* ((noninteractive nil)
           (c0 (get-buffer-create "*snap-c0*"))
           (target (get-buffer-create "*snap-target*"))
           (w0 (display-buffer-in-side-window
                c0 '((side . bottom) (slot . 0) (window-height . 8))))
           (seen-prompt nil)
           (seen-menu 'unset))
      (with-current-buffer c0 (insert "line1\nline2\nline3\n"))
      (set-window-point w0 7)
      (let ((prev-before (copy-tree (window-prev-buffers w0))))
        (unwind-protect
            (cl-letf (((symbol-function 'split-window-no-error)
                       (lambda (&rest _) nil))
                      ((symbol-function 'dp-window-utility--read-key-vector)
                       (lambda (_km &optional prompt)
                         (setq seen-prompt prompt
                               seen-menu (get-buffer-window
                                          (get-buffer dp-window-utility--menu-buffer-name)))
                         (kbd "M-b"))))
              (let ((res (dp-window-utility-dispatch-prompt
                          target '((dedicated . t) (window-height . 10)))))
                (expect (plist-get res :action) :to-be 'bypass))
              (expect seen-menu :to-be nil)
              (expect seen-prompt :to-match "\\[M-0\\] settings(on)")
              (expect seen-prompt :to-match "\\[M-1\\] dedicated(on)")
              (expect seen-prompt :to-match "\\[M-4\\] window-height(on)")
              (expect (window-live-p w0) :to-be-truthy)
              (expect (window-buffer w0) :to-be c0)
              (expect (window-point w0) :to-be 7)
              (expect (window-parameter w0 'window-slot) :to-be 0)
              (expect (window-dedicated-p w0) :to-be 'side)
              (expect (window-prev-buffers w0) :to-equal prev-before))
          (when (window-live-p w0) (delete-window w0))
          (kill-buffer c0)
          (kill-buffer target)))))

  (it "renders window label annotations in Windows group only with disbuf-pivot-annotation across eligibility, reuse-indirect, inhibit-same-window, and split mode"
    ;; 1. Direct helper & --build-groups checks (main mode + split mode + wrapping)
    (expect (dp-window-utility--format-annotation nil nil) :to-be nil)
    (let ((cur (dp-window-utility--format-annotation t nil))
          (reu (dp-window-utility--format-annotation nil t))
          (both (dp-window-utility--format-annotation t t)))
      (expect cur :to-equal "(current)")
      (expect (get-text-property 0 'face cur) :to-be 'dp-annotation)
      (expect reu :to-equal "(reuse)")
      (expect (get-text-property 0 'face reu) :to-be 'dp-annotation)
      (expect both :to-equal "(current, reuse)")
      (expect (get-text-property 0 'face both) :to-be 'dp-annotation))
    (let* ((win (selected-window))
           (entries (list (list :window win :label "1" :buffer-name "main.el"
                                :eligible nil :splittable t
                                :current t :reuse nil)
                          (list :window win :label "2" :buffer-name "*grep*"
                                :eligible t :splittable t
                                :current nil :reuse t)
                          (list :window win :label "3" :buffer-name "both.el"
                                :eligible nil :splittable nil
                                :current t :reuse t)
                          (list :window win :label "4" :buffer-name "plain.el"
                                :eligible t :splittable t
                                :current nil :reuse nil)))
           (main-wins (car (dp-window-utility--build-groups
                            entries nil nil nil
                            '(:key-label "M-b" :label "Bypass pivot") nil nil)))
           (split-wins (car (dp-window-utility--build-groups
                             entries nil nil nil
                             '(:key-label "M-b" :label "Bypass pivot") nil nil t))))
      (expect (nth 1 main-wins) :to-equal "[1] main.el (current)")
      (expect (get-text-property 0 'face (nth 1 main-wins)) :to-be 'dp-inactive-key)
      (expect (get-text-property (string-match " (current)" (nth 1 main-wins))
                                 'face (nth 1 main-wins))
              :to-be nil)
      (expect (get-text-property (string-match "(current)" (nth 1 main-wins))
                                 'face (nth 1 main-wins))
              :to-be 'dp-annotation)
      (expect (nth 2 main-wins) :to-equal "[2] *grep* (reuse)")
      (expect (get-text-property 0 'face (nth 2 main-wins)) :to-be 'dp-active-key)
      (expect (get-text-property (string-match "(reuse)" (nth 2 main-wins))
                                 'face (nth 2 main-wins))
              :to-be 'dp-annotation)
      (expect (nth 3 main-wins) :to-equal "[3] both.el (current, reuse)")
      (expect (get-text-property (string-match "(current, reuse)" (nth 3 main-wins))
                                 'face (nth 3 main-wins))
              :to-be 'dp-annotation)
      (expect (nth 4 main-wins) :to-equal "[4] plain.el")
      ;; Split mode switches key face to splittable while keeping dp-annotation
      (expect (get-text-property 0 'face (nth 1 split-wins)) :to-be 'dp-active-key)
      (expect (get-text-property (string-match "(current)" (nth 1 split-wins))
                                 'face (nth 1 split-wins))
              :to-be 'dp-annotation)
      ;; Narrow wrapping preserves dp-annotation face on wrapped annotation text
      (let* ((long-line (concat (propertize "[1]" 'face 'dp-active-key)
                                " very-long-buffer-name.el "
                                (dp-window-utility--format-annotation t t)))
             (wrapped (dp-window-utility--wrap-line long-line 20 4))
             (joined (mapconcat #'identity wrapped "\n")))
        (expect (> (length wrapped) 1) :to-be-truthy)
        (expect (get-text-property (string-match "(current," joined) 'face joined)
                :to-be 'dp-annotation)))

    ;; 2. Live dispatch prompt: overlays remain clean [KEY] only; Windows group
    ;;    marks (current), (reuse), (current, reuse) across normal, side,
    ;;    dedicated, excluded, inhibit-same-window, and omits (side)/(dedicated)/(excluded)
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'right))
           (w3 (split-window w2 nil 'below))
           (b-cur (get-buffer-create "*cur*"))
           (b-target (get-buffer-create "*tgt*"))
           (b-ded (get-buffer-create "*ded*"))
           (b-side (get-buffer-create "*side*"))
           (w-side (display-buffer-in-side-window b-side '((side . right))))
           (menu-text nil)
           (ov-texts nil))
      (set-window-buffer w1 b-cur)
      (set-window-buffer w2 b-target)
      (set-window-buffer w3 b-ded)
      (set-window-dedicated-p w3 t)
      (unwind-protect
          (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                     (lambda (&rest _)
                       (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                         (with-current-buffer mbuf
                           (setq menu-text (buffer-string))))
                       (setq ov-texts nil)
                       (dolist (win (dp-window-utility--scope-windows))
                         (with-current-buffer (window-buffer win)
                           (dolist (ov (overlays-in (point-min) (point-max)))
                             (when (eq (overlay-get ov 'window) win)
                               (push (cons win (overlay-get ov 'before-string))
                                     ov-texts)))))
                       (kbd "M-b"))))
            ;; (a) Normal selected w1, target displayed in w2, dedicated w3, side w-side
            (dp-window-utility-dispatch-prompt b-target nil)
            (expect menu-text :to-match "\\[1\\] \\*cur\\* (current)")
            (expect menu-text :to-match "\\[2\\] \\*tgt\\* (reuse)")
            (expect menu-text :not :to-match "(side)")
            (expect menu-text :not :to-match "(dedicated)")
            (expect menu-text :not :to-match "(excluded)")
            (expect menu-text :not :to-match "(previous)")
            (let ((pos-cur (string-match "(current)" menu-text))
                  (pos-reu (string-match "(reuse)" menu-text)))
              (expect (get-text-property pos-cur 'face menu-text) :to-be 'dp-annotation)
              (expect (get-text-property pos-reu 'face menu-text) :to-be 'dp-annotation))
            ;; Every window overlay shows ONLY [KEY] (no annotations) with overlay faces
            (expect (length ov-texts) :to-be 4)
            (dolist (pair ov-texts)
              (expect (cdr pair) :to-match "\\`\\[[0-9]+\\]\\'")
              (expect (cdr pair) :not :to-match "current\\|reuse")
              (expect (get-text-property 0 'face (cdr pair))
                      :to-be (if (memq (car pair) (list w1 w2))
                                 'dp-active-key-overlay
                               'dp-inactive-key-overlay)))

            ;; (b) Selected window displays target + inhibit-same-window + side window displays target
            (set-window-buffer w1 b-target)
            (set-window-dedicated-p w-side nil)
            (set-window-buffer w-side b-target)
            (set-window-dedicated-p w-side 'side)
            (setq menu-text nil)
            (dp-window-utility-dispatch-prompt
             b-target '((inhibit-same-window . t))
             :excluded-window w1)
            (expect menu-text :to-match "\\[1\\] \\*tgt\\* (current, reuse)")
            (expect (get-text-property (string-match "\\[1\\]" menu-text) 'face menu-text)
                    :to-be 'dp-inactive-key)
            (expect (get-text-property (string-match "(current, reuse)" menu-text)
                                       'face menu-text)
                    :to-be 'dp-annotation)
            ;; Side window displaying b-target is ineligible yet still carries (reuse)
            (let* ((scope (dp-window-utility--scope-windows))
                   (side-lbl (number-to-string (1+ (cl-position w-side scope))))
                   (side-re (format "\\[%s\\] \\*tgt\\* (reuse)" side-lbl)))
              (expect menu-text :to-match side-re)
              (let ((pos (string-match side-re menu-text)))
                (expect (get-text-property pos 'face menu-text) :to-be 'dp-inactive-key)
                (expect (get-text-property (string-match "(reuse)" menu-text pos)
                                           'face menu-text)
                        :to-be 'dp-annotation)))
            (expect menu-text :not :to-match "(excluded)")
            (expect menu-text :not :to-match "(side)")

            ;; (c) Selected side window displaying target gets (current, reuse) with inactive key
            (select-window w-side)
            (setq menu-text nil)
            (dp-window-utility-dispatch-prompt b-target nil)
            (let* ((scope (dp-window-utility--scope-windows))
                   (side-lbl (number-to-string (1+ (cl-position w-side scope))))
                   (side-re (format "\\[%s\\] \\*tgt\\* (current, reuse)" side-lbl)))
              (expect menu-text :to-match side-re)
              (let ((pos (string-match side-re menu-text)))
                (expect (get-text-property pos 'face menu-text) :to-be 'dp-inactive-key)
                (expect (get-text-property (string-match "(current, reuse)" menu-text pos)
                                           'face menu-text)
                        :to-be 'dp-annotation)))
            (select-window w1))
        (when (window-live-p w-side) (delete-window w-side))
        (set-window-dedicated-p w3 nil)
        (when (window-live-p w3) (delete-window w3))
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer b-cur)
        (kill-buffer b-target)
        (kill-buffer b-ded)
        (kill-buffer b-side)))

    ;; 3. reuse-indirect matches (base <-> indirect and sibling indirect <-> indirect)
    ;;    only when reuse-indirect is non-nil, regardless of eligibility or inhibit-same-window
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'right))
           (b-base (get-buffer-create "*b*"))
           (b-ind1 (make-indirect-buffer b-base "*i1*" t))
           (b-ind2 (make-indirect-buffer b-base "*i2*" t))
           (menu-text nil))
      (set-window-buffer w1 b-ind1)
      (set-window-buffer w2 b-ind2)
      (set-window-dedicated-p w2 t)
      (unwind-protect
          (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                     (lambda (&rest _)
                       (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                         (with-current-buffer mbuf
                           (setq menu-text (buffer-string))))
                       (kbd "M-b"))))
            ;; Without reuse-indirect: neither indirect window gets (reuse) for b-base
            (dp-window-utility-dispatch-prompt b-base nil)
            (expect menu-text :to-match "\\[1\\] \\*i1\\* (current)")
            (expect menu-text :not :to-match "(current, reuse)")
            (expect menu-text :not :to-match "\\*i2\\* (reuse)")
            ;; With (reuse-indirect . t) + (inhibit-same-window . t):
            ;; selected w1 gets (current, reuse) and dedicated w2 gets (reuse) with inactive key!
            (setq menu-text nil)
            (dp-window-utility-dispatch-prompt
             b-base '((reuse-indirect . t) (inhibit-same-window . t)))
            (expect menu-text :to-match "\\[1\\] \\*i1\\* (current, reuse)")
            (expect menu-text :to-match "\\[2\\] \\*i2\\* (reuse)")
            (expect (get-text-property (string-match "\\[2\\]" menu-text) 'face menu-text)
                    :to-be 'dp-inactive-key)
            (expect (get-text-property
                     (string-match "(reuse)" menu-text (string-match "\\[2\\]" menu-text))
                     'face menu-text)
                    :to-be 'dp-annotation)
            ;; Sibling indirect buffer b-ind1 prompted when w2 shows b-ind2 with (reuse-indirect . buffer)
            (setq menu-text nil)
            (dp-window-utility-dispatch-prompt b-ind1 '((reuse-indirect . buffer)))
            (expect menu-text :to-match "\\[1\\] \\*i1\\* (current, reuse)")
            (expect menu-text :to-match "\\[2\\] \\*i2\\* (reuse)"))
        (set-window-dedicated-p w2 nil)
        (when (window-live-p w2) (delete-window w2))
        (when (buffer-live-p b-ind2) (kill-buffer b-ind2))
        (when (buffer-live-p b-ind1) (kill-buffer b-ind1))
        (when (buffer-live-p b-base) (kill-buffer b-base))))

    ;; 4. Live split-target selection keeps split overlays clean [KEY] only while
    ;;    Windows group preserves (current)/(reuse) in dp-annotation, and multi-tab
    ;;    tab-bar-mode does not leak (reuse) from another inactive tab into scope.
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'right))
           (b-cur (get-buffer-create "*m5c-t1*"))
           (b-tgt (get-buffer-create "*m5c-t2*"))
           (split-menu nil)
           (split-ovs nil)
           (step 0))
      (set-window-buffer w1 b-cur)
      (set-window-buffer w2 b-tgt)
      (set-window-dedicated-p w1 t)
      (unwind-protect
          (progn
            ;; (a) Split-target selection: [1] is dedicated -> inactive in main, active in split,
            ;;     retains (current) in dp-annotation; overlays remain clean [KEY] only
            (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                       (lambda (&rest _)
                         (setq step (1+ step))
                         (pcase step
                           (1 [?b])
                           (2
                            (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                              (with-current-buffer mbuf
                                (setq split-menu (buffer-string))))
                            (dolist (win (dp-window-utility--scope-windows))
                              (with-current-buffer (window-buffer win)
                                (dolist (ov (overlays-in (point-min) (point-max)))
                                  (when (eq (overlay-get ov 'window) win)
                                    (push (overlay-get ov 'before-string) split-ovs)))))
                            (kbd "DEL"))
                           (_ (kbd "M-b"))))))
              (dp-window-utility-dispatch-prompt b-tgt nil)
              (expect split-menu :to-match "\\[1\\] \\*m5c-t1\\* (current)")
              (expect split-menu :to-match "\\[2\\] \\*m5c-t2\\* (reuse)")
              (let ((win-sec (string-match "^Windows" split-menu)))
                (expect (get-text-property (string-match "\\[1\\]" split-menu win-sec)
                                           'face split-menu)
                        :to-be 'dp-active-key)
                (expect (get-text-property (string-match "(current)" split-menu win-sec)
                                           'face split-menu)
                        :to-be 'dp-annotation))
              (expect (length split-ovs) :to-be 2)
              (dolist (txt split-ovs)
                (expect txt :to-match "\\`\\[[0-9]+\\]\\'")))

            ;; (b) Multi-tab tab-bar-mode: b-tgt displayed only in tab2 does NOT leak
            ;;     (reuse) into tab1's Windows group
            (set-window-dedicated-p w1 nil)
            (let ((orig-tbm (bound-and-true-p tab-bar-mode))
                  (tab-menu nil))
              (unwind-protect
                  (progn
                    (tab-bar-mode 1)
                    (tab-bar-rename-tab "m5c-tab1")
                    (tab-bar-new-tab)
                    (tab-bar-rename-tab "m5c-tab2")
                    (delete-other-windows)
                    (set-window-buffer (selected-window) b-tgt)
                    (tab-bar-select-tab-by-name "m5c-tab1")
                    (dolist (w (window-list nil 'no-minibuf))
                      (set-window-buffer w b-cur))
                    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                               (lambda (&rest _)
                                 (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                                   (with-current-buffer mbuf
                                     (setq tab-menu (buffer-string))))
                                 (kbd "M-b"))))
                      (dp-window-utility-dispatch-prompt b-tgt nil))
                    (expect tab-menu :to-match "\\[1\\] \\*m5c-t1\\* (current)")
                    (expect tab-menu :not :to-match "(reuse)"))
                (ignore-errors (tab-bar-close-tab-by-name "m5c-tab2"))
                (tab-bar-mode (if orig-tbm 1 -1)))))
        (set-window-dedicated-p w1 nil)
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer b-cur)
        (kill-buffer b-tgt)))))

(describe "disbuf-pivot Milestone 6 interactive toggles and split failures"
  (it "handles interactive M-0 toggle-all for 1 and >=2 entries without touching non-setting entries"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (b-cur (get-buffer-create "*m6-tog-cur*"))
           (b-tgt (get-buffer-create "*m6-tog-tgt*"))
           (body-fn (lambda (_w) nil)))
      (set-window-buffer w1 b-cur)
      (unwind-protect
          (progn
            ;; 1. Single entry: M-0 toggles on -> off -> on -> off, and [1] returns (dedicated . nil)
            (let* ((alist (list (cons 'dedicated t)
                                (cons 'bump-use-time t)
                                (cons 'body-function body-fn)
                                (cons 'post-command-select-window t)
                                (cons 'inhibit-switch-frame t)))
                   (orig-copy (copy-alist alist))
                   (keys (list (kbd "M-0") (kbd "M-0") (kbd "M-0") [?1]))
                   (menus nil)
                   (res nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                             (with-current-buffer mbuf
                               (push (buffer-substring-no-properties (point-min) (point-max))
                                     menus)))
                           (pop keys))))
                (setq res (dp-window-utility-dispatch-prompt b-tgt alist)))
              (setq menus (nreverse menus))
              (expect (nth 0 menus) :to-match "\\[M-0\\] All (on)")
              (expect (nth 0 menus) :to-match "\\[M-1\\] dedicated (on")
              (expect (nth 1 menus) :to-match "\\[M-0\\] All (off)")
              (expect (nth 1 menus) :to-match "\\[M-1\\] dedicated (off")
              (expect (nth 2 menus) :to-match "\\[M-0\\] All (on)")
              (expect (nth 3 menus) :to-match "\\[M-0\\] All (off)")
              (expect (plist-get res :action) :to-be 'window)
              (let ((eff (plist-get res :alist)))
                (expect (assq 'dedicated eff) :to-equal '(dedicated . nil))
                (expect (alist-get 'bump-use-time eff) :to-be t)
                (expect (alist-get 'body-function eff) :to-be body-fn)
                (expect (alist-get 'post-command-select-window eff) :to-be t)
                (expect (alist-get 'inhibit-switch-frame eff) :to-be t))
              (expect alist :to-equal orig-copy))

            ;; 2. Multiple entries: M-1 -> mixed; M-0 -> all off; M-0 -> all on; M-0 -> all off
            (let* ((alist (list (cons 'dedicated t)
                                (cons 'window-parameters '((no-other-window . t)))
                                (cons 'preserve-size '(t . nil))))
                   (orig-copy (copy-alist alist))
                   (keys (list (kbd "M-1") (kbd "M-0") (kbd "M-0") (kbd "M-0") [?1]))
                   (menus nil)
                   (res nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                             (with-current-buffer mbuf
                               (push (buffer-substring-no-properties (point-min) (point-max))
                                     menus)))
                           (pop keys))))
                (setq res (dp-window-utility-dispatch-prompt b-tgt alist)))
              (setq menus (nreverse menus))
              (expect (nth 0 menus) :to-match "\\[M-0\\] All (on)")
              (expect (nth 1 menus) :to-match "\\[M-0\\] All (mixed)")
              (expect (nth 1 menus) :to-match "\\[M-1\\] dedicated (off")
              (expect (nth 1 menus) :to-match "\\[M-2\\] window-parameters (on")
              (expect (nth 2 menus) :to-match "\\[M-0\\] All (off)")
              (expect (nth 2 menus) :to-match "\\[M-2\\] window-parameters (off")
              (expect (nth 2 menus) :to-match "\\[M-3\\] preserve-size (off")
              (expect (nth 3 menus) :to-match "\\[M-0\\] All (on)")
              (expect (nth 3 menus) :to-match "\\[M-1\\] dedicated (on")
              (expect (nth 4 menus) :to-match "\\[M-0\\] All (off)")
              (let ((eff (plist-get res :alist)))
                (expect (assq 'dedicated eff) :to-equal '(dedicated . nil))
                (expect (assq 'window-parameters eff) :to-equal '(window-parameters . nil))
                (expect (assq 'preserve-size eff) :to-equal '(preserve-size . nil)))
              (expect alist :to-equal orig-copy)))
        (kill-buffer b-cur)
        (kill-buffer b-tgt))))

  (it "toggles M-2, M-3, M-5, and M-6 interactively, keeps positional digits without reuse, and omits body-function"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (b-cur (get-buffer-create "*m6-m26-cur*"))
           (b-tgt (get-buffer-create "*m6-m26-tgt*")))
      (set-window-buffer w1 b-cur)
      (unwind-protect
          (progn
            ;; Press M-2, M-3, M-5, M-6 off, toggle M-3 back on, verify shadowing
            (let* ((alist (list (cons 'window-parameters '((my-param . 1)))
                                (cons 'preserve-size '(nil . t))
                                (cons 'window-width 50)
                                (cons 'window-size '(80 . 24))))
                   (keys (list (kbd "M-2") (kbd "M-3") (kbd "M-5") (kbd "M-6")
                               (kbd "M-3") [?1]))
                   (last-menu nil)
                   (res nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                             (with-current-buffer mbuf
                               (setq last-menu
                                     (buffer-substring-no-properties (point-min) (point-max)))))
                           (pop keys))))
                (setq res (dp-window-utility-dispatch-prompt b-tgt alist)))
              (expect last-menu :to-match "\\[M-0\\] All (mixed)")
              (expect last-menu :to-match "\\[M-2\\] window-parameters (off")
              (expect last-menu :to-match "\\[M-3\\] preserve-size (on")
              (expect last-menu :to-match "\\[M-5\\] window-width (off")
              (expect last-menu :to-match "\\[M-6\\] window-size (off")
              (expect last-menu :not :to-match "\\[M-1\\]")
              (expect last-menu :not :to-match "\\[M-4\\]")
              (let ((eff (plist-get res :alist)))
                (expect (assq 'window-parameters eff) :to-equal '(window-parameters . nil))
                (expect (assq 'preserve-size eff) :to-equal '(preserve-size . (nil . t)))
                (expect (assq 'window-width eff) :to-equal '(window-width . nil))
                (expect (assq 'window-size eff) :to-equal '(window-size . nil))))

            ;; Only window-size present -> strictly M-0 and M-6 (no reuse of M-1)
            (let* ((alist '((window-size . (90 . 30))))
                   (keys (list (kbd "M-6") [?1]))
                   (menus nil)
                   (res nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                             (with-current-buffer mbuf
                               (push (buffer-substring-no-properties (point-min) (point-max))
                                     menus)))
                           (pop keys))))
                (setq res (dp-window-utility-dispatch-prompt b-tgt alist)))
              (setq menus (nreverse menus))
              (expect (nth 0 menus) :to-match "\\[M-0\\] All (on)")
              (expect (nth 0 menus) :to-match "\\[M-6\\] window-size (on")
              (expect (nth 0 menus) :not :to-match "\\[M-1\\]")
              (expect (nth 1 menus) :to-match "\\[M-6\\] window-size (off")
              (expect (assq 'window-size (plist-get res :alist))
                      :to-equal '(window-size . nil)))

            ;; body-function alone: Window settings shows (None), header info omits it, alist keeps it
            (let* ((bf (lambda (_w) 'ran))
                   (alist (list (cons 'body-function bf)))
                   (seen-menu nil)
                   (res nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when-let* ((mbuf (get-buffer dp-window-utility--menu-buffer-name)))
                             (with-current-buffer mbuf
                               (setq seen-menu
                                     (buffer-substring-no-properties (point-min) (point-max)))))
                           [?1])))
                (setq res (dp-window-utility-dispatch-prompt b-tgt alist)))
              (expect seen-menu :not :to-match "body-function")
              (expect seen-menu :not :to-match "\\[M-0\\]")
              (expect seen-menu :to-match "Window settings")
              (expect seen-menu :to-match "(None)")
              (expect (alist-get 'body-function (plist-get res :alist)) :to-be bf)))
        (kill-buffer b-cur)
        (kill-buffer b-tgt))))

  (it "reopens the dispatch prompt when a split function returns nil or a dead window"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (b-cur (get-buffer-create "*m6-spl-cur*"))
           (b-tgt (get-buffer-create "*m6-spl-tgt*"))
           (dead (split-window w1 nil 'below)))
      (delete-window dead)
      (set-window-buffer w1 b-cur)
      (unwind-protect
          (dolist (bad-ret (list nil dead))
            (let* ((dp-split-actions
                    (list (list ?x (lambda () bad-ret) "Bad split")))
                   (keys (list [?x] [?1]))
                   (msgs nil)
                   (menu-live-on-retry nil)
                   (res nil))
              (cl-letf (((symbol-function 'message)
                         (lambda (fmt &rest args)
                           (push (apply #'format fmt args) msgs)))
                        ((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when (= (length keys) 1)
                             (setq menu-live-on-retry
                                   (and (get-buffer-window
                                         dp-window-utility--menu-buffer-name)
                                        t)))
                           (pop keys))))
                (setq res (dp-window-utility-dispatch-prompt b-tgt nil)))
              (expect (plist-get res :action) :to-be 'window)
              (expect (plist-get res :window) :to-be w1)
              (expect menu-live-on-retry :to-be t)
              (expect (cl-some (lambda (m)
                                 (string-match-p
                                  "split did not return a live window" m))
                               msgs)
                      :to-be-truthy)))
        (kill-buffer b-cur)
        (kill-buffer b-tgt)))))

(describe "disbuf-pivot dispatch prompt default SPC key and Split fair fallback"
  (it "reserves SPC across split keys, window keys, and scroll bindings, and binds SPC only in main keymap"
    (expect (dp-window-utility--valid-split-key-p ?\s) :to-be nil)
    (expect (dp-window-utility--usable-window-keys '(?\s ?\C-g ?\177 ?\e ?a ?s) nil)
            :to-equal '(?a ?s))
    ;; Too few usable keys after dropping SPC falls back to digits 1-9
    (let ((labels (cl-letf (((symbol-function 'message) #'ignore))
                    (dp-window-utility--generate-window-labels 2 '(?\s ?a) 'none))))
      (expect labels :to-equal '("1" "2")))
    ;; Scroll bindings on SPC or SPC-prefixed sequences cannot capture SPC
    ;; in either main or label keymaps (multi-key prefix / split-target).
    (let* ((win (selected-window))
           (win-entries (list (list :window win :label "1" :buffer-name "a"
                                    :eligible t :splittable t)))
           (scroll (cons (list [?\s] [?\s ?x] (kbd "C-M-v"))
                         (list (kbd "C-M-S-v"))))
           (prefix-scroll (cons (list [?\s ?x] (kbd "C-M-v"))
                                (list (kbd "C-M-S-v"))))
           (main-map (dp-window-utility--build-main-keymap
                      win-entries nil nil nil '(:key ?\M-b :key-label "M-b" :label "Bypass pivot")
                      nil nil scroll '(?\s ?1 ?\M-b)))
           (label-map (dp-window-utility--build-label-keymap
                       win-entries scroll t))
           (label-prefix-map (dp-window-utility--build-label-keymap
                              win-entries prefix-scroll t)))
      (expect (lookup-key main-map [?\s]) :to-be 'accept-default)
      (expect (lookup-key main-map (kbd "C-M-v")) :to-equal '(scroll . up))
      ;; Label keymap (multi-key prefix / split-target) does NOT bind SPC
      ;; even when scroll bindings contain [?\s] or [?\s ?x].
      (expect (lookup-key label-map [?\s]) :to-be nil)
      (expect (lookup-key label-map [?\s ?x]) :to-be 1)
      (expect (lookup-key label-map (kbd "C-M-v")) :to-equal '(scroll . up))
      (expect (lookup-key label-prefix-map [?\s]) :to-be nil)
      (expect (lookup-key label-prefix-map [?\s ?x]) :to-be 1))
    ;; Split action configured on SPC is ignored even if its fn is split-fair
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (b-ded (get-buffer-create "*spc-res-ded*"))
           (b-tgt (get-buffer-create "*spc-res-tgt*"))
           (dp-split-actions
            (list (list ?\s #'dp-window-utility-split-fair "Bad space split")))
           (keys (list [?\s] (kbd "M-b")))
           (msgs nil))
      (set-window-buffer w1 b-ded)
      (set-window-dedicated-p w1 t)
      (unwind-protect
          (cl-letf (((symbol-function 'message)
                     (lambda (fmt &rest args)
                       (push (apply #'format fmt args) msgs)))
                    ((symbol-function 'dp-window-utility--read-key-vector)
                     (lambda (&rest _) (pop keys))))
            (let ((res (dp-window-utility-dispatch-prompt b-tgt nil)))
              (expect (plist-get res :action) :to-be 'bypass)
              (expect (cl-some
                       (lambda (m)
                         (string= m "disbuf-pivot: [SPC] is inactive (no dispatch prompt default)"))
                       msgs)
                      :to-be-truthy)))
        (set-window-dedicated-p w1 nil)
        (kill-buffer b-ded)
        (kill-buffer b-tgt))))

  (it "styles active and inactive Default [SPC]: headers accurately, rejects ineligible :window defaults, and keeps string :default inactive"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'right))
           (b-cur (get-buffer-create "*spc-face-cur*"))
           (b-ded (get-buffer-create "*spc-face-ded*"))
           (b-tgt (get-buffer-create "*spc-face-tgt*")))
      (set-window-buffer w1 b-cur)
      (set-window-buffer w2 b-ded)
      (set-window-dedicated-p w2 t)
      (unwind-protect
          (progn
            ;; 1. Active window default: "Default " and ": " bold, inner SPC and target key
            ;;    in dp-active-key, outer brackets unpropertized.
            (let ((seen-menu nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                             (setq seen-menu (with-current-buffer mb (buffer-string))))
                           [?\s])))
                (let ((res (dp-window-utility-dispatch-prompt
                            b-tgt nil :default (list :window w1 :role "same window"))))
                  (expect (plist-get res :action) :to-be 'window)
                  (expect (plist-get res :window) :to-be w1)))
              (let* ((pos (string-match "Default \\[SPC\\]: \\[1\\] \\*spc-face-cur\\* (same window)"
                                        seen-menu)))
                (expect pos :to-be-truthy)
                ;; "Default " (0..7) bold
                (expect (get-text-property pos 'face seen-menu) :to-be 'bold)
                (expect (get-text-property (+ pos 7) 'face seen-menu) :to-be 'bold)
                ;; "[" (8) unpropertized, "SPC" (9..11) dp-active-key, "]" (12) unpropertized
                (expect (get-text-property (+ pos 8) 'face seen-menu) :to-be nil)
                (expect (get-text-property (+ pos 9) 'face seen-menu) :to-be 'dp-active-key)
                (expect (get-text-property (+ pos 11) 'face seen-menu) :to-be 'dp-active-key)
                (expect (get-text-property (+ pos 12) 'face seen-menu) :to-be nil)
                ;; ": " (13..14) bold
                (expect (get-text-property (+ pos 13) 'face seen-menu) :to-be 'bold)
                (expect (get-text-property (+ pos 14) 'face seen-menu) :to-be 'bold)
                ;; "[" (15) unpropertized, "1" (16) dp-active-key, "]" (17) unpropertized
                (expect (get-text-property (+ pos 15) 'face seen-menu) :to-be nil)
                (expect (get-text-property (+ pos 16) 'face seen-menu) :to-be 'dp-active-key)
                (expect (get-text-property (+ pos 17) 'face seen-menu) :to-be nil)))

            ;; 2. Ineligible :window :default (dedicated to other) is rejected: renders
            ;;    Default [SPC]: (None) with [SPC] in dp-inactive-key and (None) in shadow,
            ;;    and pressing SPC echoes rationale and keeps prompt open.
            (let ((seen-menu nil)
                  (msgs nil)
                  (keys (list [?\s] [?1])))
              (cl-letf (((symbol-function 'message)
                         (lambda (fmt &rest args)
                           (push (apply #'format fmt args) msgs)))
                        ((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (unless seen-menu
                             (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                               (setq seen-menu (with-current-buffer mb (buffer-string)))))
                           (pop keys))))
                (let ((res (dp-window-utility-dispatch-prompt
                            b-tgt nil :default (list :window w2 :role "reuse"))))
                  (expect (plist-get res :action) :to-be 'window)
                  (expect (plist-get res :window) :to-be w1)))
              (let ((pos (string-match "Default \\[SPC\\]: (None)" seen-menu)))
                (expect pos :to-be-truthy)
                (expect (get-text-property (+ pos 8) 'face seen-menu) :to-be 'dp-inactive-key)
                (expect (get-text-property (+ pos 9) 'face seen-menu) :to-be 'dp-inactive-key)
                (expect (get-text-property (+ pos 12) 'face seen-menu) :to-be 'dp-inactive-key)
                (expect (get-text-property (+ pos 15) 'face seen-menu) :to-be 'shadow))
              (expect (cl-some
                       (lambda (m)
                         (string= m "disbuf-pivot: [SPC] is inactive (no dispatch prompt default)"))
                       msgs)
                      :to-be-truthy))

            ;; 3. String :default does not advertise an active [SPC] and SPC is inactive
            (let ((seen-menu nil)
                  (msgs nil)
                  (keys (list [?\s] (kbd "M-b"))))
              (cl-letf (((symbol-function 'message)
                         (lambda (fmt &rest args)
                           (push (apply #'format fmt args) msgs)))
                        ((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (unless seen-menu
                             (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                               (setq seen-menu (with-current-buffer mb (buffer-string)))))
                           (pop keys))))
                (let ((res (dp-window-utility-dispatch-prompt
                            b-tgt nil :default "Custom info")))
                  (expect (plist-get res :action) :to-be 'bypass)))
              (let ((pos (string-match "Default \\[SPC\\]: Custom info" seen-menu)))
                (expect pos :to-be-truthy)
                (expect (get-text-property (+ pos 8) 'face seen-menu) :to-be 'dp-inactive-key)
                (expect (get-text-property (+ pos 9) 'face seen-menu) :to-be 'dp-inactive-key))
              (expect (cl-some
                       (lambda (m)
                         (string= m "disbuf-pivot: [SPC] is inactive (no dispatch prompt default)"))
                       msgs)
                      :to-be-truthy)))
        (set-window-dedicated-p w2 nil)
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer b-cur)
        (kill-buffer b-ded)
        (kill-buffer b-tgt))))

  (it "executes window, action, and Split fair defaults via SPC honoring toggles and type-ahead"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (b-ded1 (get-buffer-create "*spc-exec-d1*"))
           (b-ded2 (get-buffer-create "*spc-exec-d2*"))
           (b-tgt (get-buffer-create "*spc-exec-tgt*")))
      (set-window-buffer w1 b-ded1)
      (unwind-protect
          (progn
            ;; 1. Action default via SPC honors M-1 window-setting toggle
            (let ((unread-command-events (list ?\M-1 ?\s)))
              (let ((res (dp-window-utility-dispatch-prompt
                          b-tgt '((dedicated . t))
                          :caller-action '(:label "Use caller intent" :action caller-intent)
                          :default '(:action caller-intent :effect "new window"))))
                (expect (plist-get res :action) :to-be 'caller-intent)
                (expect (assq 'dedicated (plist-get res :alist))
                        :to-equal '(dedicated . nil))))

            ;; 2. 0 eligible + 1 splittable + inactive M-c -> Split fair (window [1]);
            ;;    SPC honors M-1 toggle and splits immediately!
            (set-window-dedicated-p w1 t)
            (let ((seen-menu nil)
                  (unread-command-events (list ?\M-1 ?\s))
                  (orig-read (symbol-function 'dp-window-utility--read-key-vector))
                  w-new)
              (unwind-protect
                  (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                             (lambda (km &optional p)
                               (unless seen-menu
                                 (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                                   (setq seen-menu (with-current-buffer mb (buffer-string)))))
                               (funcall orig-read km p))))
                    (let ((res (dp-window-utility-dispatch-prompt
                                b-tgt '((dedicated . t)))))
                      (expect (plist-get res :action) :to-be 'split)
                      (setq w-new (plist-get res :window))
                      (expect (window-live-p w-new) :to-be-truthy)
                      (expect (assq 'dedicated (plist-get res :alist))
                              :to-equal '(dedicated . nil))))
                (when (window-live-p w-new) (delete-window w-new)))
              (let ((pos (string-match "Default \\[SPC\\]: \\[f\\] Split fair (window \\[1\\])"
                                       seen-menu)))
                (expect pos :to-be-truthy)
                (expect (get-text-property (+ pos 9) 'face seen-menu) :to-be 'dp-active-key)
                (expect (get-text-property (+ pos 16) 'face seen-menu) :to-be 'dp-active-key)))

            ;; 3. Custom key & description for split-fair are honored, and when a side
            ;;    window is [1] and dedicated normal window is [2], default names (window [2])
            (let* ((b-side (get-buffer-create "*spc-exec-side*"))
                   (side (display-buffer-in-side-window b-side '((side . left) (slot . 0))))
                   (dp-split-actions
                    (list (list ?s #'dp-window-utility-split-fair "Fair split")))
                   (seen-menu nil))
              (unwind-protect
                  (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                             (lambda (&rest _)
                               (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                                 (setq seen-menu (with-current-buffer mb (buffer-string))))
                               (kbd "M-b"))))
                    (dp-window-utility-dispatch-prompt b-tgt nil)
                    (let* ((scope (dp-window-utility--scope-windows))
                           (w1-idx (1+ (cl-position w1 scope))))
                      (expect seen-menu
                              :to-match (format "Default \\[SPC\\]: \\[s\\] Fair split (window \\[%d\\])"
                                                w1-idx))))
                (when (window-live-p side) (delete-window side))
                (kill-buffer b-side)))

            ;; 3b. Small-frame echo-area prompt uses Default [SPC]: ... / Default [SPC]: (None)
            ;;     with matching faces and supports SPC execution & inactive feedback
            (let ((dp-menu-min-height 999)
                  (prompt-active nil)
                  (prompt-none nil)
                  (prompt-after-spc nil)
                  (step 0))
              ;; Active Split fair default in small-frame echo-area prompt executes on SPC
              (let (w-small)
                (unwind-protect
                    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                               (lambda (_km &optional p)
                                 (setq prompt-active p)
                                 [?\s])))
                      (let ((res (dp-window-utility-dispatch-prompt b-tgt nil)))
                        (expect (plist-get res :action) :to-be 'split)
                        (setq w-small (plist-get res :window))
                        (expect (window-live-p w-small) :to-be-truthy)))
                  (when (window-live-p w-small) (delete-window w-small))))
              (let ((pos (string-match "Default \\[SPC\\]: \\[f\\] Split fair (window \\[1\\])"
                                       prompt-active)))
                (expect pos :to-be-truthy)
                (expect (get-text-property (+ pos 9) 'face prompt-active) :to-be 'dp-active-key)
                (expect (get-text-property (+ pos 16) 'face prompt-active) :to-be 'dp-active-key))
              ;; Inactive default in small-frame echo-area prompt keeps prompt open with feedback
              (let ((keys (list [?\s] (kbd "M-b"))))
                (cl-letf (((symbol-function 'message) #'ignore)
                          ((symbol-function 'dp-window-utility--read-key-vector)
                           (lambda (_km &optional p)
                             (setq step (1+ step))
                             (if (= step 1)
                                 (setq prompt-none p)
                               (setq prompt-after-spc p))
                             (pop keys))))
                  (let ((res (dp-window-utility-dispatch-prompt
                              b-tgt nil :no-split-default t)))
                    (expect (plist-get res :action) :to-be 'bypass))))
              (let ((pos (string-match "Default \\[SPC\\]: (None)" prompt-none)))
                (expect pos :to-be-truthy)
                (expect (get-text-property (+ pos 8) 'face prompt-none) :to-be 'dp-inactive-key)
                (expect (get-text-property (+ pos 15) 'face prompt-none) :to-be 'shadow))
              (expect prompt-after-spc
                      :to-match "disbuf-pivot: \\[SPC\\] is inactive (no dispatch prompt default)"))

            ;; 4. Absent split-fair or :no-split-default or unsplittable frame -> (None)
            (let ((dp-split-actions
                   (list (list ?b #'split-window-below "Split below")))
                  (seen-menu nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                             (setq seen-menu (with-current-buffer mb (buffer-string))))
                           (kbd "M-b"))))
                (dp-window-utility-dispatch-prompt b-tgt nil))
              (expect seen-menu :to-match "Default \\[SPC\\]: (None)"))
            (let ((seen-menu nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                             (setq seen-menu (with-current-buffer mb (buffer-string))))
                           (kbd "M-b"))))
                (dp-window-utility-dispatch-prompt b-tgt nil :no-split-default t))
              (expect seen-menu :to-match "Default \\[SPC\\]: (None)"))
            (let ((orig-fp (symbol-function 'frame-parameter))
                  (seen-menu nil))
              (cl-letf (((symbol-function 'frame-parameter)
                         (lambda (f p)
                           (if (eq p 'unsplittable) t (funcall orig-fp f p))))
                        ((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (_km &optional prompt)
                           (setq seen-menu prompt)
                           (kbd "M-b"))))
                (dp-window-utility-dispatch-prompt b-tgt nil))
              (expect seen-menu :to-match "Default \\[SPC\\]: (None)"))

            ;; 5. 0 eligible + 2 splittable + inactive M-c -> Split fair (choose window);
            ;;    SPC + 2 type-ahead enters split-target selection and splits window 2!
            (let ((w2 (split-window w1 nil 'right))
                  (seen-menu nil)
                  w-new)
              (set-window-buffer w2 b-ded2)
              (set-window-dedicated-p w2 t)
              (unwind-protect
                  (let ((unread-command-events (list ?\s ?2))
                        (orig-read (symbol-function 'dp-window-utility--read-key-vector)))
                    (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                               (lambda (km &optional p)
                                 (unless seen-menu
                                   (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                                     (setq seen-menu (with-current-buffer mb (buffer-string)))))
                                 (funcall orig-read km p))))
                      (let ((res (dp-window-utility-dispatch-prompt b-tgt nil)))
                        (expect (plist-get res :action) :to-be 'split)
                        (setq w-new (plist-get res :window))
                        (expect (window-live-p w-new) :to-be-truthy)))
                    (expect seen-menu
                            :to-match "Default \\[SPC\\]: \\[f\\] Split fair (choose window)")
                    (when (window-live-p w-new)
                      (delete-window w-new)
                      (setq w-new nil))
                    ;; Pressing SPC inside split-target selection does NOT re-execute default
                    (let ((unread-command-events (list ?\s ?\s ?\177 ?\M-b))
                          (msgs nil))
                      (cl-letf (((symbol-function 'message)
                                 (lambda (fmt &rest args)
                                   (push (apply #'format fmt args) msgs))))
                        (let ((res (dp-window-utility-dispatch-prompt b-tgt nil)))
                          (expect (plist-get res :action) :to-be 'bypass)
                          (expect (cl-some
                                   (lambda (m)
                                     (string-match-p "choose a window label or press DEL/C-g" m))
                                   msgs)
                                  :to-be-truthy)))))
                (when (window-live-p w-new) (delete-window w-new))
                (when (window-live-p w2)
                  (set-window-dedicated-p w2 nil)
                  (delete-window w2)))))
        (set-window-dedicated-p w1 nil)
        (kill-buffer b-ded1)
        (kill-buffer b-ded2)
        (kill-buffer b-tgt))))

  (it "does not execute default on SPC during multi-key prefix input, but executes multi-key window default from main prompt"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (dp-window-keys '(?a ?s))
           (w1 (selected-window))
           (w2 (split-window w1 nil 'right))
           (w3 (split-window w2 nil 'below))
           (b-tgt (get-buffer-create "*spc-mk-tgt*"))
           (msgs nil))
      ;; 3 windows with 2 keys -> multi-key labels "aa", "as", "sa"
      (unwind-protect
          (cl-letf (((symbol-function 'message)
                     (lambda (fmt &rest args)
                       (push (apply #'format fmt args) msgs))))
            ;; Type "a" (enters prefix mode), then SPC (rejected, resets prefix),
            ;; then SPC in main prompt (executes multi-key window default w3 "[sa]")!
            (let ((unread-command-events (list ?a ?\s ?\s)))
              (let ((res (dp-window-utility-dispatch-prompt
                          b-tgt nil :default (list :window w3 :role "reuse"))))
                (expect (plist-get res :action) :to-be 'window)
                (expect (plist-get res :window) :to-be w3)
                (expect (cl-some
                         (lambda (m)
                           (string-match-p "unknown dispatch prompt key SPC" m))
                         msgs)
                        :to-be-truthy))))
        (when (window-live-p w3) (delete-window w3))
        (when (window-live-p w2) (delete-window w2))
        (kill-buffer b-tgt))))

  (it "re-checks mid-prompt window eligibility on SPC, honors reallocated M-c on SPC, and blocks global SPC scroll bindings end-to-end"
    (delete-other-windows)
    (let* ((noninteractive nil)
           (w1 (selected-window))
           (w2 (split-window w1 nil 'right))
           (b-cur (get-buffer-create "*spc-edge-cur*"))
           (b-ded (get-buffer-create "*spc-edge-ded*"))
           (b-tgt (get-buffer-create "*spc-edge-tgt*")))
      (set-window-buffer w1 b-cur)
      (set-window-buffer w2 b-ded)
      (unwind-protect
          (progn
            ;; 1. Default window becomes dedicated mid-prompt before SPC ->
            ;;    SPC re-checks eligibility, reports ineligibility, keeps prompt open!
            (let ((msgs nil)
                  (step 0))
              (cl-letf (((symbol-function 'message)
                         (lambda (fmt &rest args)
                           (push (apply #'format fmt args) msgs)))
                        ((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (setq step (1+ step))
                           (cond
                            ((= step 1)
                             (set-window-dedicated-p w2 t)
                             [?\s])
                            (t [?1])))))
                (let ((res (dp-window-utility-dispatch-prompt
                            b-tgt nil :default (list :window w2 :role "reuse"))))
                  (expect (plist-get res :action) :to-be 'window)
                  (expect (plist-get res :window) :to-be w1)))
              (expect (cl-some
                       (lambda (m)
                         (string-match-p "window \\[2\\] is ineligible (dedicated to \\*spc-edge-ded\\*)" m))
                       msgs)
                      :to-be-truthy)
              (set-window-dedicated-p w2 nil))

            ;; 2. Default window is deleted mid-prompt before SPC ->
            ;;    SPC reports window is no longer live and keeps prompt open!
            (let ((w3 (split-window w2 nil 'below))
                  (msgs nil)
                  (step 0))
              (set-window-buffer w3 b-ded)
              (unwind-protect
                  (progn
                    (cl-letf (((symbol-function 'message)
                               (lambda (fmt &rest args)
                                 (push (apply #'format fmt args) msgs)))
                              ((symbol-function 'dp-window-utility--read-key-vector)
                               (lambda (&rest _)
                                 (setq step (1+ step))
                                 (cond
                                  ((= step 1)
                                   (delete-window w3)
                                   [?\s])
                                  (t [?1])))))
                      (let ((res (dp-window-utility-dispatch-prompt
                                  b-tgt nil :default (list :window w3 :role "reuse"))))
                        (expect (plist-get res :action) :to-be 'window)
                        (expect (plist-get res :window) :to-be w1)))
                    (expect (cl-some
                             (lambda (m)
                               (string-match-p "window \\[3\\] is ineligible (window is no longer live)" m))
                             msgs)
                            :to-be-truthy))
                (when (window-live-p w3) (delete-window w3))))

            ;; 3. Reallocated M-c (split action occupies M-c, moving caller-entry to M-a) ->
            ;;    Default [SPC]: [M-a] Use caller intent (new window) and SPC executes it!
            (let ((dp-split-actions
                   (list (list (aref (kbd "M-c") 0) #'split-window-below "Split below")))
                  (seen-menu nil))
              (cl-letf (((symbol-function 'dp-window-utility--read-key-vector)
                         (lambda (&rest _)
                           (when-let* ((mb (get-buffer dp-window-utility--menu-buffer-name)))
                             (setq seen-menu (with-current-buffer mb (buffer-string))))
                           [?\s])))
                (let ((res (dp-window-utility-dispatch-prompt
                            b-tgt nil
                            :caller-action '(:label "Use caller intent" :action caller-intent)
                            :default '(:action caller-intent :effect "new window"))))
                  (expect (plist-get res :action) :to-be 'caller-intent)))
              (let ((pos (string-match "Default \\[SPC\\]: \\[M-a\\] Use caller intent (new window)"
                                       seen-menu)))
                (expect pos :to-be-truthy)
                (expect (get-text-property (+ pos 15) 'face seen-menu) :to-be nil)
                (expect (get-text-property (+ pos 16) 'face seen-menu) :to-be 'dp-active-key)
                (expect (get-text-property (+ pos 18) 'face seen-menu) :to-be 'dp-active-key)
                (expect (get-text-property (+ pos 19) 'face seen-menu) :to-be nil)))

            ;; 4. End-to-end scroll-other-window bound to SPC cannot capture SPC
            ;;    in the dispatch prompt or during split-target selection.
            (let ((unread-command-events (list ?\s)))
              (cl-letf (((symbol-function 'dp-window-utility--scroll-key-bindings)
                         (lambda () (cons (list [?\s] [?\s ?x] (kbd "C-M-v"))
                                          (list (kbd "C-M-S-v"))))))
                (let ((res (dp-window-utility-dispatch-prompt
                            b-tgt nil :default (list :window w2 :role "reuse"))))
                  (expect (plist-get res :action) :to-be 'window)
                  (expect (plist-get res :window) :to-be w2))))
            (let ((unread-command-events (list ?f ?\s ?\177 ?\M-b))
                  (msgs nil))
              (cl-letf (((symbol-function 'message)
                         (lambda (fmt &rest args)
                           (push (apply #'format fmt args) msgs)))
                        ((symbol-function 'dp-window-utility--scroll-key-bindings)
                         (lambda () (cons (list [?\s] [?\s ?x] (kbd "C-M-v"))
                                          (list (kbd "C-M-S-v"))))))
                (let ((res (dp-window-utility-dispatch-prompt b-tgt nil)))
                  (expect (plist-get res :action) :to-be 'bypass)
                  (expect (cl-some
                           (lambda (m)
                             (string-match-p
                              "choose a window label or press DEL/C-g" m))
                           msgs)
                          :to-be-truthy))))

            ;; 5. SPC triggering Split fair when split-window errors restores the
            ;;    dispatch prompt menu window and window label overlays and keeps
            ;;    the prompt open.
            (set-window-dedicated-p w2 nil)
            (when (window-live-p w2) (delete-window w2))
            (set-window-buffer w1 b-ded)
            (set-window-dedicated-p w1 t)
            (unwind-protect
                (let ((keys (list [?\s] (kbd "M-b")))
                      (read-count 0)
                      (menu-restored nil)
                      (overlay-restored nil)
                      (msgs nil))
                  (cl-letf (((symbol-function 'message)
                             (lambda (fmt &rest args)
                               (push (apply #'format fmt args) msgs)))
                            ((symbol-function 'dp-window-utility-split-fair)
                             (lambda (&rest _)
                               (error "Window too small")))
                            ((symbol-function 'dp-window-utility--read-key-vector)
                             (lambda (&rest _)
                               (setq read-count (1+ read-count))
                               (when (= read-count 2)
                                 (setq menu-restored
                                       (window-live-p
                                        (get-buffer-window
                                         (get-buffer dp-window-utility--menu-buffer-name))))
                                 (setq overlay-restored
                                       (with-current-buffer b-ded
                                         (cl-some
                                          (lambda (ov)
                                            (and (eq (overlay-get ov 'window) w1)
                                                 (stringp (overlay-get ov 'before-string))
                                                 (string-match-p "\\[1\\]"
                                                                 (overlay-get ov 'before-string))))
                                          (overlays-in (point-min) (point-max))))))
                               (pop keys))))
                    (let ((res (dp-window-utility-dispatch-prompt b-tgt nil)))
                      (expect (plist-get res :action) :to-be 'bypass)))
                  (expect menu-restored :to-be-truthy)
                  (expect overlay-restored :to-be-truthy)
                  (expect (cl-some
                           (lambda (m)
                             (string= m "disbuf-pivot: split failed (Window too small)"))
                           msgs)
                          :to-be-truthy))
              (set-window-dedicated-p w1 nil)))
        (when (window-live-p w1) (set-window-dedicated-p w1 nil))
        (when (window-live-p w2)
          (set-window-dedicated-p w2 nil)
          (delete-window w2))
        (kill-buffer b-cur)
        (kill-buffer b-ded)
        (kill-buffer b-tgt)))))

(provide 'dispatch-prompt-test)

;; Local Variables:
;; read-symbol-shorthands: (("dp-" . "disbuf-pivot-"))
;; End:

;;; dispatch-prompt-test.el ends here
