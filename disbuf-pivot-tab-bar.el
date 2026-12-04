;;; disbuf-pivot-tab-bar.el --- Tab bar candidates, history, and plain tab reader  -*- lexical-binding: t; -*-

;; Author: IceAsteroid
;; URL: https://github.com/IceAsteroid/disbuf-pivot
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Tab candidates, tab history, sorting, and tab candidate annotations;
;; the tab selection the package's `display-buffer-alist' entry uses;
;; and the plain tab reader (`completing-read').  A tab prompt -- the
;; tab target of the package's `display-buffer-alist' entry, the frame
;; prompt's tab step when `tab-bar-mode' is active or the chosen frame
;; has more than one tab, `disbuf-pivot-other-tab-prefix', or a tab
;; prompt outside the pivot -- reads a tab name here.  The optional
;; `disbuf-pivot-tab-bar-consult' library supplies the consult tab
;; reader with previews and the mode that installs it.  The tab-switch
;; commands and overrides are in `ia-tab-bar-modified-consult' in the
;; `emacs-utils' repository, which consumes that library.

(require 'cl-lib)
(require 'subr-x)
(require 'tab-bar)

;; Pacify the compiler for dynamic overrides.
(defvar marginalia-annotators)

;;; Code:

(defgroup dp-tab-bar nil
  "Customizations for tab prompt candidates, annotations, and history."
  :group 'tab-bar
  :group 'disbuf-pivot)

(defcustom dp-tab-bar-enable-history t
  "Non-nil to track tab history and offer tab history candidates."
  :type 'boolean
  :group 'dp-tab-bar)

(defcustom dp-tab-bar-sanitize-new-tab nil
  "Non-nil to clear previous and next buffers on a newly made tab's window."
  :type 'boolean
  :group 'dp-tab-bar)

(defcustom dp-tab-bar-disable-marginalia t
  "Non-nil to suppress Marginalia during a tab prompt."
  :type 'boolean
  :group 'dp-tab-bar)

(defcustom dp-tab-bar-show-extra-states nil
  "Which tab annotation columns appear in a tab candidate annotation.

`nil' shows only the `state' column.

`t' shows `state', `windows', `group', and `buffers'.

A list containing any subset of `state', `frame', `windows', `group',
and `buffers' shows only the listed columns.  Keeping `state' included
is recommended so active indices, `(current)', `(reuse)', `(closed)',
and `(new)' remain visible.

Regardless of this option, the `frame' column appears automatically
whenever offered active tabs span multiple frames, and the `buffers'
column appears automatically on candidates on other frames."
  :type '(choice (const :tag "State only" nil)
                 (const :tag "State, windows, group, and buffers" t)
                 (set :tag "Selected columns"
                      (const :tag "State (index and markers)" state)
                      (const :tag "Frame" frame)
                      (const :tag "Window count" windows)
                      (const :tag "Group" group)
                      (const :tag "Buffers" buffers)))
  :group 'dp-tab-bar)

(defcustom dp-tab-bar-rename-include-active t
  "Non-nil to include active tab names as candidates when renaming a tab."
  :type 'boolean
  :group 'dp-tab-bar)

(defcustom dp-tab-bar-rename-enable-history t
  "Non-nil to include tab history candidates when renaming a tab."
  :type 'boolean
  :group 'dp-tab-bar)

(defcustom dp-tab-bar-history-limit 20
  "Maximum number of tab history entries to persist."
  :type 'integer
  :group 'dp-tab-bar
  :set (lambda (symbol value)
         (set-default symbol value)
         (put 'dp-tab-bar--history 'history-length value)))

(defcustom dp-tab-bar-sort-function #'dp-tab-bar-sort-active-first
  "Function to sort tab prompt candidates before rendering.
It receives the candidate list and the candidate alist returned by
`disbuf-pivot-tab-bar--get-candidates'."
  :type '(choice (const :tag "Active Tabs First" dp-tab-bar-sort-active-first)
                 (const :tag "Let Frontend Sort" nil)
                 (function :tag "Custom Sort Function"))
  :group 'dp-tab-bar)

(defcustom dp-tab-bar-read-function nil
  "Function for reading a tab name, or `nil' to use the plain tab reader.
It is called with PROMPT, CANDIDATES, and PRESELECT.  CANDIDATES is the
prepared candidate alist returned by
`disbuf-pivot-tab-bar--get-candidates' with PRESELECT already placed
first.  PRESELECT is the tab prompt default to expose on `M-n' (or `nil'
or an empty string when no default applies); `completing-read' DEF
should remain empty so empty input returns \"\" and makes an unnamed new
tab.  The optional `disbuf-pivot-tab-bar-consult' library sets this to
the consult tab reader via `disbuf-pivot-tab-bar-consult-mode'."
  :type '(choice (const :tag "Plain tab reader (completing-read)" nil)
                 function)
  :group 'dp-tab-bar)

(defcustom dp-tab-prompt-scope nil
  "Default tab prompt scope outside the pivot.
Determines which top-level frames supply tab candidates when
`disbuf-pivot-tab-bar-read-tab-name' runs outside the pivot:

`nil' -- selected frame only.
`t' -- all existing top-level frames.
`visible' -- visible top-level frames.
`0' -- all top-level frames on the current terminal.

Child frames and minibuffer-only frames are excluded.  At the pivot, the
package uses the selected frame (plus reusable tabs for
`display-buffer-in-tab') and does not read this option."
  :type '(choice (const :tag "Selected frame" nil)
                 (const :tag "All existing frames" t)
                 (const :tag "Visible frames" visible)
                 (const :tag "Current terminal" 0))
  :group 'dp-tab-bar)

(defvar dp-tab-bar--history nil
  "Tracked tab history list containing raw selection strings.")

(defvar dp-tab-bar--in-progress nil
  "Non-nil while making, selecting, or previewing a tab.")

(defvar dp-tab-bar--override-candidates 'none
  "Dynamic candidate snapshot bound at the pivot around a tab prompt.
When not `none', `disbuf-pivot-tab-bar-read-tab-name' uses this snapshot
instead of gathering candidates from `disbuf-pivot-tab-prompt-scope'.")

;; --- Custom Faces ---

(defface dp-tab-bar-index-face
  '((t :inherit font-lock-type-face))
  "Face for active indices and state markers in tab candidate annotations."
  :group 'dp-tab-bar)

(defface dp-tab-bar-closed-face
  '((t :inherit shadow))
  "Face for `(closed)' in the state column of a tab candidate annotation."
  :group 'dp-tab-bar)

(defface dp-tab-bar-frame-face
  '((t :inherit font-lock-builtin-face))
  "Face for the frame column of a tab candidate annotation."
  :group 'dp-tab-bar)

(defface dp-tab-bar-new-face
  '((t :inherit font-lock-keyword-face))
  "Face for `(new)' in the state column of a tab candidate annotation."
  :group 'dp-tab-bar)

(defface dp-tab-bar-buffer-face
  '((t :inherit font-lock-doc-face))
  "Face for the buffer column of a tab candidate annotation."
  :group 'dp-tab-bar)

(defface dp-tab-bar-window-face
  '((t :inherit font-lock-constant-face))
  "Face for the window count column of a tab candidate annotation."
  :group 'dp-tab-bar)

(defface dp-tab-bar-group-face
  '((t :inherit font-lock-comment-face))
  "Face for the group column of a tab candidate annotation."
  :group 'dp-tab-bar)

;; --- Frame and Scope Helpers ---

(defun dp-tab-bar--top-level-frame-p (frame)
  "Return non-nil when FRAME is a live top-level non-minibuffer-only frame."
  (and (frame-live-p frame)
       (not (frame-parent frame))
       (not (eq (frame-parameter frame 'minibuffer) 'only))))

(defun dp-tab-bar--scope-frames (scope)
  "Return live top-level frames selected by tab prompt SCOPE.
SCOPE is `nil' (selected frame), `t' (all existing frames), `visible'
\(visible frames), `0' (frames on the current terminal), or a specific
frame.  Child frames and minibuffer-only frames are excluded.  When the
selected frame is included, list it first."
  (let* ((sel (selected-frame))
         (raw
          (cond
           ((null scope) (list sel))
           ((eq scope t) (frame-list))
           ((eq scope 'visible)
            (cl-remove-if-not
             (lambda (f) (eq (frame-visible-p f) t))
             (frame-list)))
           ((eq scope 0)
            (let ((term (frame-terminal sel)))
              (cl-remove-if-not
               (lambda (f)
                 (and (frame-visible-p f)
                      (eq (frame-terminal f) term)))
               (frame-list))))
           ((or (framep scope) (frame-live-p scope))
            (list scope))
           (t (list sel))))
         (filtered (cl-remove-if-not #'dp-tab-bar--top-level-frame-p raw)))
    (if (memq sel filtered)
        (cons sel (delq sel filtered))
      filtered)))

(defun dp-tab-bar--disambiguate-frame-names (frames)
  "Return an alist mapping each frame in FRAMES to a unique frame name.
A frame without a `name' parameter uses \"frame\"; repeated or colliding
frame names get `<N>' appended starting at `<2>'."
  (let ((used (make-hash-table :test 'equal))
        (result nil))
    (dolist (frame frames)
      (unless (assq frame result)
        (let* ((raw (or (frame-parameter frame 'name) "frame"))
               (label raw)
               (suffix 2))
          (while (gethash label used)
            (setq label (format "%s<%d>" raw suffix)
                  suffix (1+ suffix)))
          (puthash label t used)
          (push (cons frame label) result))))
    (nreverse result)))

(defun dp-tab-bar--default-prompt (scope &optional frame-name)
  "Return the default tab prompt string for SCOPE and optional FRAME-NAME."
  (cond
   ((and (stringp frame-name) (not (string-empty-p frame-name)))
    (format "Select or create tab (frame %S): "
            (substring-no-properties frame-name)))
   ((null scope) "Select or create tab: ")
   ((eq scope t) "Select or create tab (all frames): ")
   ((eq scope 'visible) "Select or create tab (visible frames): ")
   ((eq scope 0) "Select or create tab (current terminal): ")
   ((or (framep scope) (frame-live-p scope))
    (format "Select or create tab (frame %S): "
            (substring-no-properties
             (or (frame-parameter scope 'name) "frame"))))
   (t "Select or create tab: ")))

(defun dp-tab-bar--frame-tabs (frame)
  "Return the tabs of FRAME.
Calls `(tab-bar-tabs)' with no argument when FRAME is `nil' or the
selected frame, and `(tab-bar-tabs FRAME)' otherwise."
  (if (or (null frame) (eq frame (selected-frame)))
      (tab-bar-tabs)
    (tab-bar-tabs frame)))

(defun dp-tab-bar--maybe-enable-mode ()
  "Enable `tab-bar-mode' when `tab-bar-show' is non-nil and the mode is off.
Matches `tab-bar-new-tab' so selecting an existing tab also displays the
tab bar.  Do nothing when `tab-bar-show' is `nil'."
  (when (and tab-bar-show (not (bound-and-true-p tab-bar-mode)))
    (tab-bar-mode 1)))

;; --- Core Candidate, Sort, and Annotation Logic ---

(defun dp-tab-bar-sort-active-first (cands candidates-alist)
  "Sort CANDS so live tabs bubble above `(closed)' tab history candidates.
A preselected candidate remains first, followed by any `(new)' candidate,
then active tabs in frame and tab-index order, then `(closed)' tab
history candidates.  CANDIDATES-ALIST is the alist returned by
`disbuf-pivot-tab-bar--get-candidates'."
  (let ((pre nil)
        (new-cands nil)
        (active nil)
        (closed nil))
    (dolist (cand cands)
      (let* ((entry (assoc-string cand candidates-alist))
             (idx (nth 1 entry))
             (meta (nthcdr 6 entry))
             (kind (or (plist-get meta :kind) (if idx 'active 'closed))))
        (cond
         ((plist-get meta :preselect) (push cand pre))
         ((eq kind 'new) (push cand new-cands))
         (idx (push cand active))
         (t (push cand closed)))))
    (setq active
          (sort active
                (lambda (a b)
                  (let* ((ea (assoc-string a candidates-alist))
                         (eb (assoc-string b candidates-alist))
                         (oa (or (plist-get (nthcdr 6 ea) :order) (nth 1 ea)))
                         (ob (or (plist-get (nthcdr 6 eb) :order) (nth 1 eb))))
                    (< oa ob)))))
    (append (nreverse pre) (nreverse new-cands) active (nreverse closed))))

(defun dp-tab-bar--extract-visible-buffers (ws)
  "Recursively extract visible buffer names from window state WS."
  (let ((buffers nil))
    (cl-labels ((walk (node)
                  (cond
                   ((and (consp node) (eq (car node) 'buffer))
                    (let ((buf (cadr node)))
                      (cond
                       ((stringp buf) (push buf buffers))
                       ((and (bufferp buf) (buffer-live-p buf))
                        (push (buffer-name buf) buffers)))))
                   ((consp node)
                    (walk (car node))
                    (walk (cdr node))))))
      (walk ws))
    (nreverse buffers)))

(defun dp-tab-bar--get-tab-data (tab &optional frame)
  "Extract `(BUFFER-STRING WINDOW-COUNT GROUP)' from TAB on FRAME."
  (let* ((ws (alist-get 'ws tab))
         (group (alist-get 'group tab))
         (is-current (eq (car tab) 'current-tab))
         (target-frame (when (and frame (not (eq frame (selected-frame))))
                         frame))
         buf-str win-count)
    (if is-current
        (let ((wins (ignore-errors (window-list target-frame 'no-minibuf))))
          (setq win-count (length wins)
                buf-str (mapconcat (lambda (w) (buffer-name (window-buffer w)))
                                   wins " ")
                group (or group
                          (ignore-errors
                            (frame-parameter target-frame 'tab-bar-group)))))
      (if ws
          (let ((bufs (dp-tab-bar--extract-visible-buffers ws)))
            (setq win-count (max 1 (length bufs))
                  buf-str (if bufs (mapconcat #'identity bufs " ") "unknown")))
        (setq win-count 0
              buf-str "unknown")))
    (list buf-str win-count group)))

(defun dp-tab-bar--sanitize-history ()
  "Strip text properties and deduplicate `disbuf-pivot-tab-bar--history'.
Prevents duplicates where visually identical strings fail `equal'
comparisons due to text properties."
  (when dp-tab-bar--history
    (setq dp-tab-bar--history
          (delete-dups
           (mapcar #'substring-no-properties dp-tab-bar--history)))))

(defun dp-tab-bar--pin-preselect (candidates &optional preselect)
  "Return CANDIDATES with PRESELECT marked `:preselect t' and placed first.
Does not re-run `disbuf-pivot-tab-bar-sort-function', preserving the
existing relative order of the remaining candidates."
  (let* ((pre (and (stringp preselect)
                   (not (string-empty-p preselect))
                   preselect))
         (marked
          (mapcar
           (lambda (entry)
             (let* ((head (cl-subseq entry 0 (min 6 (length entry))))
                    (meta (copy-sequence (nthcdr 6 entry))))
               (setq meta (plist-put meta :preselect
                                     (and pre (string= (car entry) pre))))
               (append head meta)))
           candidates))
         (match (and pre (assoc-string pre marked))))
    (if match
        (cons match (cl-remove pre marked :key #'car :test #'string=))
      marked)))

(defun dp-tab-bar--prepare-candidates (candidates &optional preselect)
  "Return CANDIDATES ordered with `disbuf-pivot-tab-bar-sort-function'.
When PRESELECT is a non-empty string matching a candidate in CANDIDATES,
mark that entry `:preselect t' and place it first in the returned alist."
  (let* ((pre (and (stringp preselect)
                   (not (string-empty-p preselect))
                   preselect))
         (marked
          (mapcar
           (lambda (entry)
             (let* ((head (cl-subseq entry 0 (min 6 (length entry))))
                    (meta (copy-sequence (nthcdr 6 entry))))
               (setq meta (plist-put meta :preselect
                                     (and pre (string= (car entry) pre))))
               (append head meta)))
           candidates))
         (names (mapcar #'car marked))
         (ordered-names
          (if dp-tab-bar-sort-function
              (funcall dp-tab-bar-sort-function names marked)
            names)))
    (when (and pre (member pre ordered-names))
      (setq ordered-names
            (cons pre (cl-remove pre ordered-names :test #'string=))))
    (delq nil
          (mapcar (lambda (name) (assoc-string name marked))
                  ordered-names))))

(defun dp-tab-bar--tab-occurrence (tabs idx raw-name)
  "Return the 1-based occurrence of RAW-NAME at 1-based index IDX in TABS."
  (let ((occ 0))
    (cl-loop for tab in tabs
             for i from 1 to idx
             when (string= (or (alist-get 'name tab) "") raw-name)
             do (setq occ (1+ occ)))
    (max 1 occ)))

(defun dp-tab-bar--get-candidates (&optional force-history &rest opts)
  "Generate a static tab candidate snapshot alist.
FORCE-HISTORY includes `(closed)' tab history candidates even when
`disbuf-pivot-tab-bar-enable-history' is `nil'.

Optional keyword OPTS:
- `:scope' -- tab prompt scope (`nil', `t', `visible', `0', or a frame);
  defaults to `nil' (selected frame).
- `:reusable-tabs' -- list of plists `(:frame F :index N :tab TAB)' for
  reusable tabs to include and mark `(reuse)'.
- `:new-tab-name' -- non-empty tab name added as a `(new)' candidate
  when it matches neither an offered active tab nor a `(closed)' tab
  history candidate.
- `:preselect' -- candidate name to mark preselected and place first.
- `:frame-name-overrides' -- alist mapping frames to disambiguated names."
  (let* ((scope (if (plist-member opts :scope) (plist-get opts :scope) nil))
         (reusable-tabs (plist-get opts :reusable-tabs))
         (new-tab-name (plist-get opts :new-tab-name))
         (preselect (plist-get opts :preselect))
         (frame-overrides (plist-get opts :frame-name-overrides))
         (sel-frame (selected-frame))
         (scope-frames (dp-tab-bar--scope-frames scope))
         (reuse-lookup (make-hash-table :test 'equal))
         (frame-tabs-cache (make-hash-table :test 'eq))
         (raw-entries nil)
         (seen-keys (make-hash-table :test 'equal))
         (frames-in-order nil))
    (cl-flet ((get-tabs (f)
                (or (gethash f frame-tabs-cache)
                    (puthash f (dp-tab-bar--frame-tabs f) frame-tabs-cache))))
      ;; Record reusable tab keys (FRAME . 1-BASED-INDEX).
      (dolist (rt reusable-tabs)
        (let ((rf (plist-get rt :frame))
              (ri (plist-get rt :index)))
          (when (and rf ri (dp-tab-bar--top-level-frame-p rf))
            (puthash (cons rf ri) t reuse-lookup))))
      ;; Gather active tabs from scope frames.
      (dolist (frame scope-frames)
        (unless (memq frame frames-in-order)
          (push frame frames-in-order))
        (cl-loop for tab in (get-tabs frame)
                 for idx from 1
                 for key = (cons frame idx)
                 do
                 (puthash key t seen-keys)
                 (push (list frame idx tab (gethash key reuse-lookup))
                       raw-entries)))
      ;; Append any reusable tabs from frames outside SCOPE.
      (dolist (rt reusable-tabs)
        (let* ((rf (plist-get rt :frame))
               (ri (plist-get rt :index))
               (key (cons rf ri)))
          (when (and rf ri
                     (dp-tab-bar--top-level-frame-p rf)
                     (not (gethash key seen-keys)))
            (puthash key t seen-keys)
            (unless (memq rf frames-in-order)
              (push rf frames-in-order))
            (let* ((rtab (or (plist-get rt :tab)
                             (nth (1- ri) (get-tabs rf)))))
              (when rtab
                (push (list rf ri rtab t) raw-entries))))))
      (setq raw-entries (nreverse raw-entries))
      (setq frames-in-order (nreverse frames-in-order))
      (let* ((frame-names (dp-tab-bar--disambiguate-frame-names frames-in-order))
             (active-names nil)
             (unique-names nil)
             (used-names (make-hash-table :test 'equal))
             (candidates nil)
             (order 0))
        (dolist (item raw-entries)
          (let* ((frame (nth 0 item))
                 (idx (nth 1 item))
                 (tab (nth 2 item))
                 (reuse-p (and (nth 3 item) t))
                 (raw-name (or (alist-get 'name tab) ""))
                 (data (dp-tab-bar--get-tab-data tab frame))
                 (buffer (nth 0 data))
                 (win-count (nth 1 data))
                 (group (nth 2 data))
                 (frame-occ (dp-tab-bar--tab-occurrence
                             (get-tabs frame) idx raw-name))
                 (unique-name raw-name)
                 (suffix 2)
                 (frame-label (or (cdr (assq frame frame-overrides))
                                  (cdr (assq frame frame-names))
                                  (frame-parameter frame 'name)
                                  "frame"))
                 (frame-current-p (eq (car tab) 'current-tab))
                 (current-p (and (eq frame sel-frame) frame-current-p)))
            (while (gethash unique-name used-names)
              (setq unique-name (format "%s<%d>" raw-name suffix)
                    suffix (1+ suffix)))
            (puthash unique-name t used-names)
            (push raw-name active-names)
            (push unique-name unique-names)
            (push (list unique-name idx raw-name buffer win-count group
                        :frame frame
                        :frame-name frame-label
                        :frame-occ frame-occ
                        :kind 'active
                        :frame-current frame-current-p
                        :current current-p
                        :reuse reuse-p
                        :order order)
                  candidates)
            (setq order (1+ order))))
        (setq candidates (nreverse candidates))
        ;; Add scope-relative (closed) tab history candidates.
        (let ((history-cands nil)
              (seen-history nil))
          (when (or dp-tab-bar-enable-history force-history)
            (dolist (hist-item dp-tab-bar--history)
              (when (stringp hist-item)
                (unless (or (string= hist-item "")
                            (member hist-item active-names)
                            (member hist-item unique-names)
                            (member hist-item seen-history))
                  (push hist-item seen-history)
                  (push (list hist-item nil hist-item nil nil nil
                              :kind 'closed)
                        history-cands)))))
          (setq candidates (append candidates (nreverse history-cands)))
          ;; Add (new) candidate when requested and unmatched by active or closed.
          (when (and (stringp new-tab-name)
                     (not (string-empty-p new-tab-name))
                     (not (member new-tab-name active-names))
                     (not (member new-tab-name unique-names))
                     (not (member new-tab-name seen-history)))
            (setq candidates
                  (cons (list new-tab-name nil new-tab-name nil nil nil
                              :kind 'new)
                        candidates))))
        (if preselect
            (dp-tab-bar--prepare-candidates candidates preselect)
          candidates)))))

(defun dp-tab-bar--completing-read-with-preselect
    (prompt collection preselect &optional history extra-props)
  "Read from COLLECTION with `completing-read', keeping DEF empty.
PROMPT is the prompt string, PRESELECT is exposed first on `M-n' via
`minibuffer-default-add-function' (when non-empty), HISTORY is the
optional history symbol, and EXTRA-PROPS is bound to
`completion-extra-properties'."
  (let ((completion-extra-properties extra-props)
        (add-fn
         (when (and (stringp preselect) (not (string-empty-p preselect)))
           (lambda ()
             (delete-dups
              (append (list preselect)
                      (all-completions ""
                                       minibuffer-completion-table
                                       minibuffer-completion-predicate)))))))
    (if add-fn
        (minibuffer-with-setup-hook
            (lambda ()
              (setq-local minibuffer-default-add-function add-fn))
          (completing-read prompt collection nil nil nil history nil))
      (completing-read prompt collection nil nil nil history nil))))

(defun dp-tab-bar--find-current-candidate (candidates &optional frame)
  "Return the active tab candidate name in CANDIDATES for FRAME.
When FRAME is `nil', find the selected frame's active tab.  When FRAME
is a frame, find that frame's active tab."
  (let ((target (or frame (selected-frame))))
    (or (when (null frame)
          (car (cl-find-if
                (lambda (cand) (plist-get (nthcdr 6 cand) :current))
                candidates)))
        (car (cl-find-if
              (lambda (cand)
                (and (plist-get (nthcdr 6 cand) :frame-current)
                     (eq (or (plist-get (nthcdr 6 cand) :frame) target)
                         target)))
              candidates))
        (when (or (null frame) (frame-live-p frame))
          (when-let* ((cur-idx (tab-bar--current-tab-index
                                (dp-tab-bar--frame-tabs frame))))
            (car (cl-find-if
                  (lambda (cand)
                    (and (eq (nth 1 cand) (1+ cur-idx))
                         (eq (or (plist-get (nthcdr 6 cand) :frame) target)
                             target)))
                  candidates)))))))

(defun dp-tab-bar--make-order-sort-fn (names)
  "Return a sort function preserving the relative order of NAMES."
  (let ((rank (make-hash-table :test 'equal))
        (i 0))
    (dolist (name names)
      (unless (gethash name rank)
        (puthash name i rank))
      (setq i (1+ i)))
    (lambda (cands)
      (sort (copy-sequence cands)
            (lambda (a b)
              (< (gethash a rank most-positive-fixnum)
                 (gethash b rank most-positive-fixnum)))))))

(defun dp-tab-bar-read-tab-name (&optional prompt preselect scope)
  "Read a tab name with this package's candidates and history.
Live tabs come first, sorted by `disbuf-pivot-tab-bar-sort-function',
followed by `(closed)' tab history candidates from
`disbuf-pivot-tab-bar--history'.  Returns the chosen name without
selecting or making a tab.

PROMPT defaults to \"Select or create tab: \" (with a scope suffix when
SCOPE is non-nil).  PRESELECT is placed first in the candidate list and
exposed on `M-n' while `completing-read' DEF remains empty so empty
input returns \"\" and makes an unnamed new tab.  When PRESELECT is
omitted (`nil'), preselect the current tab on the selected frame (or on
SCOPE when SCOPE is a specific frame); pass \"\" for no preselection.

SCOPE overrides `disbuf-pivot-tab-prompt-scope' outside the pivot.  When
`disbuf-pivot-tab-bar-read-function' is non-nil, call it with PROMPT,
the prepared candidate alist, and PRESELECT instead of using the plain
tab reader."
  (let* ((eff-scope (if scope scope dp-tab-prompt-scope))
         (override-p (not (eq dp-tab-bar--override-candidates 'none)))
         (raw-candidates
          (if override-p
              dp-tab-bar--override-candidates
            (dp-tab-bar--get-candidates nil :scope eff-scope)))
         (scope-frame (when (and (not override-p)
                                 (or (framep eff-scope)
                                     (frame-live-p eff-scope)))
                        eff-scope))
         (prompt (or prompt (dp-tab-bar--default-prompt eff-scope)))
         (effective-preselect
          (cond
           ((null preselect)
            (dp-tab-bar--find-current-candidate raw-candidates scope-frame))
           ((string-empty-p preselect) nil)
           (t preselect)))
         (candidates
          (if override-p
              (dp-tab-bar--pin-preselect raw-candidates effective-preselect)
            (dp-tab-bar--prepare-candidates raw-candidates effective-preselect)))
         (names (mapcar #'car candidates)))
    (unwind-protect
        (if dp-tab-bar-read-function
            (funcall dp-tab-bar-read-function
                     prompt candidates effective-preselect)
          (let ((marginalia-annotators
                 (if dp-tab-bar-disable-marginalia
                     nil
                   (bound-and-true-p marginalia-annotators)))
                (history-delete-duplicates t)
                (sort-fn (dp-tab-bar--make-order-sort-fn names)))
            (dp-tab-bar--completing-read-with-preselect
             prompt
             names
             effective-preselect
             (and dp-tab-bar-enable-history 'dp-tab-bar--history)
             (list :category 'tab
                   :display-sort-function sort-fn
                   :cycle-sort-function sort-fn
                   :affixation-function
                   (if dp-tab-bar-disable-marginalia
                       (let ((annotator
                              (dp-tab-bar--build-annotator candidates)))
                         (lambda (cands) (mapcar annotator cands)))
                     nil)))))
      (dp-tab-bar--sanitize-history))))

(defun dp-tab-bar--visible-columns ()
  "Return the list of tab annotation columns enabled by user option."
  (cond
   ((null dp-tab-bar-show-extra-states) '(state))
   ((eq dp-tab-bar-show-extra-states t) '(state windows group buffers))
   ((listp dp-tab-bar-show-extra-states) dp-tab-bar-show-extra-states)
   (t '(state windows group buffers))))

(defun dp-tab-bar--format-state-column (entry)
  "Return `(TEXT . FACE)' for the state column of candidate ENTRY."
  (let* ((idx (nth 1 entry))
         (meta (nthcdr 6 entry))
         (kind (or (plist-get meta :kind) (if idx 'active 'closed)))
         (current-p (plist-get meta :current))
         (reuse-p (plist-get meta :reuse)))
    (pcase kind
      ('new (cons "(new)" 'dp-tab-bar-new-face))
      ('closed (cons "(closed)" 'dp-tab-bar-closed-face))
      (_
       (let ((markers (delq nil (list (when current-p "current")
                                      (when reuse-p "reuse")))))
         (cons (if markers
                   (format "[%d] (%s)" idx (mapconcat #'identity markers ", "))
                 (format "[%d]" idx))
               'dp-tab-bar-index-face))))))

(defun dp-tab-bar--build-annotator (candidates)
  "Compute tab annotation column widths for CANDIDATES and return a closure."
  (let* ((cols (dp-tab-bar--visible-columns))
         (sel-frame (selected-frame))
         (active-frames
          (let ((fs nil))
            (dolist (item candidates)
              (when (nth 1 item)
                (let ((f (or (plist-get (nthcdr 6 item) :frame) sel-frame)))
                  (unless (memq f fs)
                    (push f fs)))))
            fs))
         (multi-frame-p (> (length active-frames) 1))
         (show-state (and (memq 'state cols) t))
         (show-frame (or multi-frame-p (and (memq 'frame cols) t)))
         (show-win (and (memq 'windows cols) t))
         (show-grp (and (memq 'group cols) t))
         (show-buf (and (memq 'buffers cols) t))
         (max-cand 0)
         (max-state 0)
         (max-frame 0)
         (max-win 0)
         (max-grp 0))
    ;; Pass 1: Measure maximum widths for column alignment.
    (dolist (item candidates)
      (let* ((cand (nth 0 item))
             (idx (nth 1 item))
             (win (nth 4 item))
             (grp (nth 5 item))
             (meta (nthcdr 6 item))
             (frame-label (or (plist-get meta :frame-name)
                              (and idx
                                   (frame-parameter
                                    (or (plist-get meta :frame) sel-frame)
                                    'name))
                              "frame")))
        (setq max-cand (max max-cand (string-width cand)))
        (when show-state
          (setq max-state
                (max max-state
                     (string-width (car (dp-tab-bar--format-state-column item))))))
        (when (and idx show-frame)
          (setq max-frame
                (max max-frame (string-width (format "frame:%s" frame-label)))))
        (when (and idx show-win win)
          (setq max-win
                (max max-win (string-width (format "win:%d" win)))))
        (when (and idx show-grp)
          (setq max-grp
                (max max-grp
                     (string-width
                      (format "group:%s"
                              (if (and (stringp grp) (> (length grp) 0))
                                  grp "none"))))))))
    ;; Pass 2: Return the affixation closure.
    (lambda (cand)
      (let ((match (assoc-string cand candidates)))
        (if (null match)
            (list cand "" "")
          (let* ((idx (nth 1 match))
                 (buf (nth 3 match))
                 (win (nth 4 match))
                 (grp (nth 5 match))
                 (meta (nthcdr 6 match))
                 (tab-frame (or (plist-get meta :frame) sel-frame))
                 (other-frame-p (and idx (not (eq tab-frame sel-frame))))
                 (frame-label (or (plist-get meta :frame-name)
                                  (and idx (frame-parameter tab-frame 'name))
                                  "frame"))
                 (cells nil))
            (when show-state
              (let ((st (dp-tab-bar--format-state-column match)))
                (push (list (car st) (cdr st) max-state) cells)))
            (when (and idx show-frame)
              (push (list (format "frame:%s" frame-label)
                          'dp-tab-bar-frame-face max-frame)
                    cells))
            (when (and idx show-win win)
              (push (list (format "win:%d" win)
                          'dp-tab-bar-window-face max-win)
                    cells))
            (when (and idx show-grp)
              (push (list (format "group:%s"
                                  (if (and (stringp grp) (> (length grp) 0))
                                      grp "none"))
                          'dp-tab-bar-group-face max-grp)
                    cells))
            (when (and idx (or show-buf other-frame-p) (stringp buf))
              (push (list buf 'dp-tab-bar-buffer-face nil) cells))
            (setq cells (nreverse cells))
            (let ((suffix ""))
              (when cells
                (let ((lead-pad (make-string
                                 (max 2 (+ (- max-cand (string-width cand)) 2))
                                 ?\s))
                      (parts nil))
                  (cl-loop for tail on cells
                           for cell = (car tail)
                           for text = (nth 0 cell)
                           for face = (nth 1 cell)
                           for col-max = (nth 2 cell)
                           do
                           (push (propertize text 'face face) parts)
                           (when (cdr tail)
                             (push (make-string
                                    (max 2 (+ (- (or col-max (string-width text))
                                                 (string-width text))
                                              2))
                                    ?\s)
                                   parts)))
                  (setq suffix
                        (apply #'concat lead-pad (nreverse parts)))))
              (list cand "" suffix))))))))

(defun dp-tab-bar-remove-history-item ()
  "Selectively remove a specific item from `disbuf-pivot-tab-bar--history'."
  (interactive)
  (if (not dp-tab-bar--history)
      (user-error "Tab history is already empty")
    (let ((target (completing-read "Remove history item: "
                                   dp-tab-bar--history
                                   nil t)))
      (setq dp-tab-bar--history
            (delete target dp-tab-bar--history))
      (message "Removed '%s' from tab history." target))))

(defun dp-tab-bar-clear-history ()
  "Clear `disbuf-pivot-tab-bar--history'."
  (interactive)
  (setq dp-tab-bar--history nil)
  (message "Tab bar history cleared."))

(defun dp-tab-bar-select-tab (buffer alist name &optional candidates)
  "Select the tab NAME for BUFFER, or make a new tab with that name.
CANDIDATES, when non-nil, is the candidate snapshot from the tab prompt
so multi-frame and reusable tabs select their own frame and tab; when
nil, candidates are gathered with `disbuf-pivot-tab-prompt-scope'.  An
existing active tab selects its frame (honoring `inhibit-switch-frame')
and tab, enables `tab-bar-mode' when `tab-bar-show' is non-nil, and
returns `reuse' (or `nil' without switching tabs when its target frame
is no longer live).  A new, `(closed)', `(new)', or empty name binds
`tab-bar-new-tab-choice' to `t', makes a new tab, renames it when NAME
is non-empty, applies `tab-group' from ALIST, enables `tab-bar-mode'
when `tab-bar-show' is non-nil, and returns `tab'."
  (let* ((clean-name (and (stringp name) (substring-no-properties name)))
         (cands (or candidates
                    (dp-tab-bar--get-candidates nil :scope dp-tab-prompt-scope)))
         (match (and clean-name
                     (not (string-empty-p clean-name))
                     (assoc-string clean-name cands)))
         (index (nth 1 match))
         (meta (nthcdr 6 match))
         (target-frame (plist-get meta :frame))
         (target-name (if match (nth 2 match) clean-name))
         (dp-tab-bar--in-progress t))
    (if index
        (unless (and target-frame
                     (framep target-frame)
                     (not (frame-live-p target-frame)))
          (when (and target-frame
                     (not (eq target-frame (selected-frame)))
                     (frame-live-p target-frame))
            (if (alist-get 'inhibit-switch-frame alist)
                (select-frame target-frame)
              (select-frame-set-input-focus target-frame)))
          (tab-bar-select-tab index)
          (dp-tab-bar--maybe-enable-mode)
          'reuse)
      (let ((tab-bar-new-tab-choice t))
        (tab-bar-new-tab))
      (dp-tab-bar--maybe-enable-mode)
      (when (bound-and-true-p dp-tab-bar-sanitize-new-tab)
        (set-window-prev-buffers (selected-window) nil)
        (set-window-next-buffers (selected-window) nil))
      (unless (or (null target-name) (string-empty-p target-name))
        (tab-bar-rename-tab target-name))
      (let ((group (alist-get 'tab-group alist)))
        (when (functionp group)
          (setq group (funcall group buffer alist)))
        (when group
          (tab-bar-change-tab-group group)))
      'tab)))

(provide 'dp-tab-bar)

;;; disbuf-pivot-tab-bar.el ends here
;; Local Variables:
;; checkdoc-allow-quoting-nil-and-t: t
;; read-symbol-shorthands: (("dp-" . "disbuf-pivot-"))
;; End:
