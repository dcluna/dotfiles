;;; factory-taxy.el --- Triage tickets grouped by factory stage  -*- lexical-binding: t; -*-

;;; Commentary:
;; The tickets `factory-triage' lists, grouped with taxy into foldable
;; magit sections: first by how far the factory got with them, then by
;; Airtable State, status or priority.  Each stage shows the columns
;; that matter there.  Rows carry the ticket as `vtable-object', so the
;; triage commands that only need the ticket at point work here as is.

;;; Code:

(require 'factory-triage)
(require 'taxy)
(require 'magit-section)

(defconst factory-taxy--stages
  '((working :name "In progress" :group factory-taxy--state
             :columns ("Ticket" "Status" "State" "PR" "Bookmark" "Session" "Title"))
    (brief :name "Brief drafted / researching" :group factory-triage--status
           :columns ("Ticket" "Status" "Pri" "State" "Updated" "Title"))
    (graded :name "Graded, worth doing" :group factory-taxy--priority
            :columns ("Ticket" "Pri" "Drive" "Risk" "Reward" "Says" "State" "Title"))
    (ungraded :name "Ungraded" :columns ("Ticket" "Filed" "Updated" "Title"))
    (hidden :name "Parked / suggested park or close" :group factory-taxy--hidden-why
            :columns ("Ticket" "Pri" "Says" "Updated" "Title")))
  "Top-level groups in display order, each with its sub-grouping and columns.")

(defun factory-taxy--stage (tk)
  "Which of `factory-taxy--stages' TK belongs to."
  (let ((status (factory-triage--status tk)))
    (cond ((or (plist-get tk :session_id) (plist-get tk :workspace) (member status '("PR" "agent")))
           'working)
          ((member status '("brief" "draft" "researching")) 'brief)
          ((or (eql 1 (plist-get tk :parked)) (member (plist-get tk :action) '("park" "close")))
           'hidden)
          ((eql 1 (plist-get tk :stale)) 'ungraded)
          (t 'graded))))

(defun factory-taxy--state (tk) (or (plist-get tk :state) "No Airtable state"))
(defun factory-taxy--priority (tk) (format "P%s" (plist-get tk :priority)))
(defun factory-taxy--hidden-why (tk)
  (if (eql 1 (plist-get tk :parked)) "parked" (concat "suggests " (plist-get tk :action))))

(defun factory-taxy--group (tk)
  (when-let* ((fn (plist-get (alist-get (factory-taxy--stage tk) factory-taxy--stages) :group)))
    (funcall fn tk)))

(defun factory-taxy--taxy (tickets)
  "TICKETS grouped by stage, then by each stage's :group; order kept."
  (let ((taxy (taxy-fill (reverse tickets)
                         (make-taxy :take (lambda (tk taxy)
                                            (taxy-take-keyed '(factory-taxy--stage factory-taxy--group) tk taxy
                                              :key-name-fn (lambda (key)
                                                             (if (symbolp key)
                                                                 (plist-get (alist-get key factory-taxy--stages) :name)
                                                               key))))))))
    (taxy-sort-taxys #'string< #'taxy-key taxy)
    (setf (taxy-taxys taxy)
          (seq-sort-by (lambda (tx) (seq-position (mapcar #'car factory-taxy--stages) (taxy-key tx)))
                       #'< (taxy-taxys taxy)))
    taxy))

(defun factory-taxy--session (tk)
  (when-let* ((session (factory--saved-session (plist-get tk :id))))
    (if (factory--live-buffer session) "running" "stopped")))

(defun factory-taxy--cell (column tk)
  (let ((s (pcase column
             ("Ticket" (plist-get tk :id))
             ("Filed" (factory-triage--date (plist-get tk :filed_at)))
             ("Updated" (factory-triage--date (plist-get tk :updated_at)))
             ("Pri" (if-let* ((p (plist-get tk :priority))) (number-to-string p) "?"))
             ("Drive" (factory-triage--short (plist-get tk :drive)))
             ("Risk" (factory-triage--short (plist-get tk :risk)))
             ("Reward" (factory-triage--short (plist-get tk :reward)))
             ("Says" (plist-get tk :action))
             ("Status" (factory-triage--status tk))
             ("State" (plist-get tk :state))
             ("PR" (plist-get tk :prs))
             ("Bookmark" (plist-get tk :bookmark))
             ("Session" (factory-taxy--session tk))
             ("Title" (string-clean-whitespace (or (plist-get tk :title) ""))))))
    (if (equal column "Title") s (truncate-string-to-width (or s "") 30 nil nil "…"))))

(defun factory-taxy--line (mark cells widths)
  (string-trim-right
   (concat mark "  " (string-join (cl-mapcar #'string-pad cells widths) " "))))

(defun factory-taxy--insert-rows (tickets columns widths)
  (dolist (tk tickets)
    (magit-insert-section (factory-taxy-ticket (plist-get tk :id))
      (insert (propertize (factory-taxy--line (if (member (plist-get tk :id) factory-triage--marks) "D" " ")
                                              (mapcar (lambda (c) (factory-taxy--cell c tk)) columns)
                                              widths)
                          'vtable-object tk)
              "\n"))))

(defun factory-taxy--insert-stage (taxy)
  "Insert stage TAXY: heading, its column labels, then rows or sub-groups."
  (let* ((stage (taxy-key taxy))
         (columns (plist-get (alist-get stage factory-taxy--stages) :columns))
         (rows (taxy-flatten taxy))
         (widths (mapcar (lambda (c)
                           (seq-max (cons (string-width c)
                                          (mapcar (lambda (tk) (string-width (factory-taxy--cell c tk))) rows))))
                         columns)))
    (magit-insert-section (factory-taxy-group stage)
      (magit-insert-heading (format "%s (%d)" (taxy-name taxy) (taxy-size taxy)))
      (insert (propertize (factory-taxy--line " " columns widths) 'face 'shadow) "\n")
      (factory-taxy--insert-rows (taxy-items taxy) columns widths)
      (dolist (sub (taxy-taxys taxy))
        (magit-insert-section (factory-taxy-group (list stage (taxy-key sub)))
          (magit-insert-heading (format "  %s (%d)" (taxy-name sub) (taxy-size sub)))
          (factory-taxy--insert-rows (taxy-items sub) columns widths)))
      (insert "\n"))))

(defun factory-taxy--render ()
  "Draw the groups from the database, keeping point on its ticket."
  (let ((inhibit-read-only t)
        (id (plist-get (vtable-current-object) :id))
        (line (line-number-at-pos))
        (tickets (factory-triage--visible)))
    (erase-buffer)
    (magit-insert-section (factory-taxy-root)
      (insert (propertize (factory-triage--summary-line (length tickets)) 'face 'shadow) "\n\n")
      (if tickets
          (mapc #'factory-taxy--insert-stage (taxy-taxys (factory-taxy--taxy tickets)))
        (insert "No tickets here.  F fetches the view.\n")))
    (unless (and id (factory-triage--goto-ticket id))
      (goto-char (point-min))
      (forward-line (1- line)))))

(defun factory-taxy--redisplay (&rest _)
  "Redraw `*factory taxy*' whenever the triage table redraws."
  (when-let* ((buf (get-buffer "*factory taxy*")))
    (with-current-buffer buf
      (if-let* ((win (get-buffer-window buf t)))
          (with-selected-window win (factory-taxy--render))
        (factory-taxy--render)))))

;; Grading, fetching, research and parking all end in this call.
(advice-add 'factory-triage--redisplay :after #'factory-taxy--redisplay)

(defun factory-taxy--set-mark (on)
  (let ((id (factory-triage--id)))
    (setq factory-triage--marks (if on
                                    (cl-adjoin id factory-triage--marks :test #'equal)
                                  (delete id factory-triage--marks)))
    (factory-taxy--render)
    (forward-line 1)))

(defun factory-taxy-mark ()
  "Mark this ticket, for grading (a) or research (D)."
  (interactive)
  (factory-taxy--set-mark t))

(defun factory-taxy-unmark ()
  "Unmark this ticket."
  (interactive)
  (factory-taxy--set-mark nil))

(defun factory-taxy-grade ()
  "Grade the marked tickets, or this one."
  (interactive)
  (let ((ids (factory-triage--take-marked)))
    (message "factory: grading %s" (string-join ids ", "))
    (factory-taxy--render)
    (factory-triage--grade ids)))

(defun factory-taxy-pull ()
  "Fetch the marked tickets, or this one, again from Airtable."
  (interactive)
  (let ((ids (factory-triage--take-marked)))
    (factory-triage--merge (factory-triage--fetch ids))
    (factory-taxy--render)
    (message "factory: pulled %s from Airtable" (string-join ids ", "))))

(defvar-keymap factory-taxy-mode-map
  "RET" #'factory-triage-open
  "r" #'factory-triage-reasons
  "b" #'factory-triage-brief
  "d" #'factory-triage-review-draft
  "s" #'factory-triage-start-agent
  "w" #'factory-triage-workspace
  "c" #'factory-triage-set-state
  "O" #'factory-triage-open-pr
  "o" #'factory-triage-browse
  "m" #'factory-taxy-mark
  "u" #'factory-taxy-unmark
  "D" #'factory-triage-deep-marked
  "p" #'factory-triage-park
  "P" #'factory-triage-toggle-hidden
  "F" #'factory-triage-fetch
  "f" #'factory-taxy-pull
  "a" #'factory-taxy-grade
  "A" #'factory-triage-grade-all
  "i" #'factory-inbox
  "e" #'factory-triage-open-db
  "?" #'factory-taxy-dispatch)

(define-derived-mode factory-taxy-mode magit-section-mode "Factory-Taxy"
  "Triage tickets grouped by factory stage.  TAB folds a group, RET opens
a ticket's thread (or its reasons), ? shows a menu of every action.

\\{factory-taxy-mode-map}"
  (setq-local truncate-lines t
              revert-buffer-function (lambda (&rest _) (factory-taxy--render))))

(factory--evilify 'factory-taxy-mode-map 'factory-taxy-mode)

;;;###autoload
(defun factory-taxy ()
  "Show triage tickets grouped by factory stage."
  (interactive)
  (with-current-buffer (get-buffer-create "*factory taxy*")
    (unless (derived-mode-p 'factory-taxy-mode) (factory-taxy-mode))
    (factory-taxy--render)
    (pop-to-buffer-same-window (current-buffer))))

;; Same keys as the buffer, so the menu teaches them.
(transient-define-prefix factory-taxy-dispatch ()
  "Everything the grouped view can do."
  [["Ticket"
    ("RET" "Open thread (or reasons)" factory-triage-open)
    ("r" "Ticket text and grades" factory-triage-reasons)
    ("b" "Brief" factory-triage-brief)
    ("d" "Review drafted brief" factory-triage-review-draft)
    ("s" "Sessions: work / research" factory-triage-start-agent)
    ("w" "Its workspace (majutsu)" factory-triage-workspace)
    ("c" "Airtable state: In Process / To Test" factory-triage-set-state)
    ("O" "Its pull request" factory-triage-open-pr)
    ("o" "Open in Airtable" factory-triage-browse)]
   ["Funnel"
    ("F" "Fetch the view (no model)" factory-triage-fetch)
    ("f" "Pull this / marked again (no model)" factory-taxy-pull)
    ("a" "Grade this / marked (Haiku)" factory-taxy-grade)
    ("A" "Grade all ungraded shown (Haiku)" factory-triage-grade-all)
    ("m" "Mark for research" factory-taxy-mark)
    ("u" "Unmark" factory-taxy-unmark)
    ("D" "Research marked (agent)" factory-triage-deep-marked)
    ("p" "Park / unpark" factory-triage-park)]
   ["View"
    ("TAB" "Fold / unfold group" magit-section-toggle)
    ("P" "Show / hide parked" factory-triage-toggle-hidden)
    ("g" "Refresh (gr)" revert-buffer)
    ("i" "Inbox" factory-inbox)
    ("e" "Browse the database (sqlite-mode)" factory-triage-open-db)]])

(provide 'factory-taxy)
;;; factory-taxy.el ends here
