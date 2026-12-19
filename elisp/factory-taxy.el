;;; factory-taxy.el --- Triage tickets grouped by factory stage  -*- lexical-binding: t; -*-

;;; Commentary:
;; The tickets `factory-triage' lists, grouped with taxy into foldable
;; magit sections: first by how far the factory got with them, then by
;; Airtable State, status or priority.  Each stage shows the columns
;; that matter there.  Rows carry the ticket as `vtable-object', so the
;; triage commands that only need the ticket at point work here as is.
;;
;; TAB on a ticket shows everything about it, one line each: what waits
;; on you, brief, Airtable, grades, workspace, sessions, PRs, artifacts
;; and the agent's last update.  RET, o and d act on the line at point.
;;
;; Keys live in the mode map only, never in text properties or section
;; keymaps: those outrank evil, and SPC must reach the Spacemacs leader.

;;; Code:

(require 'factory-triage)
(require 'taxy)
(require 'magit-section)

(defcustom factory-taxy-stale-hours 24
  "Hours without an agent update, while a work session exists, before
the ticket's \"Agent\" line turns into a warning."
  :type 'number :group 'factory)

(defconst factory-taxy--triage-columns
  '("Ticket" "Filed" "Updated" "Pri" "Drive" "Risk" "Reward" "Says" "Status" "State" "PR" "Art" "Bookmark" "Title")
  "Every column of the triage table, for stages still being triaged.")

(defconst factory-taxy--stages
  `((working :name "In progress" :group factory-taxy--state
             :columns ("Ticket" "Status" "State" "PR" "Art" "Bookmark" "Session" "Title"))
    (brief :name "Brief drafted / researching" :group factory-triage--status
           :columns ,factory-taxy--triage-columns)
    (graded :name "Graded, worth doing" :group factory-taxy--priority
            :columns ("Ticket" "Pri" "Drive" "Risk" "Reward" "Says" "State" "Title"))
    (ungraded :name "Ungraded" :columns ,factory-taxy--triage-columns)
    (hidden :name "Parked / suggested park or close" :group factory-taxy--hidden-why
            :columns ("Ticket" "Pri" "Says" "Updated" "Title")))
  "Top-level groups in display order, each with its sub-grouping and columns.")

(defun factory-taxy--stage (tk)
  "Which of `factory-taxy--stages' TK belongs to."
  (let ((status (factory-triage--status tk)))
    (cond ((or (plist-get tk :session_id) (plist-get tk :workspace) (member status '("PR" "agent")))
           'working)
          ((member status '("brief" "draft" "researching")) 'brief)
          ((factory-triage--hidden-p tk) 'hidden)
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

;;;; Sort and filter

(defconst factory-taxy--fields
  '(("Ticket" . :id) ("Filed" . :filed_at) ("Updated" . :updated_at) ("Pri" . :priority)
    ("Drive" . :drive) ("Risk" . :risk) ("Reward" . :reward) ("Says" . :action) ("Status" . status)
    ("State" . :state) ("Type" . :type) ("Owner" . :owner) ("Title" . :title))
  "Fields S sorts and filters by, and where each comes from.")

(defvar-local factory-taxy--sort nil "(FIELD . DESCENDING) or nil for the default order.")
(defvar-local factory-taxy--filters nil
  "Filters, all of which a ticket must pass: (text STRING), (field NAME
STRING), or (date NAME FROM TO) with ISO strings, either end nil.")

(defun factory-taxy--field (tk name)
  "TK's NAME field as text."
  (let ((v (pcase (alist-get name factory-taxy--fields nil nil #'equal)
             ('status (factory-triage--status tk))
             (prop (plist-get tk prop)))))
    (if v (format "%s" v) "")))

(defun factory-taxy--sort-key (tk name)
  (pcase name
    ("Pri" (or (plist-get tk :priority) 9))
    ("Ticket" (string-to-number (substring (plist-get tk :id) 1)))
    ((or "Drive" "Risk" "Reward") (factory-triage--rank (plist-get tk (alist-get name factory-taxy--fields nil nil #'equal))))
    (_ (factory-taxy--field tk name))))

(defun factory-taxy--sorted (tickets)
  "TICKETS in `factory-taxy--sort' order; ties keep the default order."
  (pcase-let ((`(,name . ,desc) factory-taxy--sort))
    (if (not name)
        tickets
      (seq-sort (lambda (a b)
                  (let ((ka (factory-taxy--sort-key a name)) (kb (factory-taxy--sort-key b name)))
                    (when desc (cl-rotatef ka kb))
                    (if (numberp ka) (< ka kb) (string< ka kb))))
                tickets))))

(defun factory-taxy--passes-p (tk filter)
  (pcase filter
    (`(text ,str)
     (string-match-p (regexp-quote str)
                     (mapconcat (lambda (f) (factory-taxy--field tk (car f))) factory-taxy--fields " ")))
    (`(field ,name ,str) (string-match-p (regexp-quote str) (factory-taxy--field tk name)))
    (`(date ,name ,from ,to)
     (let ((v (factory-taxy--field tk name)))
       (and (not (string-empty-p v))
            (or (not from) (not (string< v from)))
            (or (not to) (string< v to)))))))

(defun factory-taxy--filtered (tickets)
  (let ((case-fold-search t))
    (seq-filter (lambda (tk) (seq-every-p (lambda (f) (factory-taxy--passes-p tk f)) factory-taxy--filters))
                tickets)))

(defun factory-taxy--view-line ()
  "What S has set, for the top line; empty when nothing is."
  (string-join
   (delq nil
         (cons (pcase-let ((`(,name . ,desc) factory-taxy--sort))
                 (and name (format "sorted by %s %s" name (if desc "↓" "↑"))))
               (mapcar (lambda (f)
                         (pcase f
                           (`(text ,str) (format "\"%s\"" str))
                           (`(field ,name ,str) (format "%s ~ %s" name str))
                           (`(date ,name ,from ,to)
                            (format "%s %s…%s" (downcase name)
                                    (if from (factory-triage--time from) "")
                                    (if to (factory-triage--time to) "")))))
                       factory-taxy--filters)))
   " · "))

(defun factory-taxy-sort (name)
  "Sort every group by field NAME; again on the same field reverses it.
Dates and ticket numbers start newest first, the rest smallest first."
  (interactive (list (completing-read "Sort by: " (mapcar #'car factory-taxy--fields) nil t)))
  (setq factory-taxy--sort
        (if (equal (car factory-taxy--sort) name)
            (cons name (not (cdr factory-taxy--sort)))
          (cons name (and (member name '("Filed" "Updated" "Ticket")) t))))
  (factory-taxy--render))

(defun factory-taxy-sort-default ()
  "Back to the default order: priority, then latest update."
  (interactive)
  (setq factory-taxy--sort nil)
  (factory-taxy--render))

(defun factory-taxy-filter-text (str)
  "Show only tickets with STR in any field (case doesn't matter)."
  (interactive (list (read-string "Text in any field: ")))
  (unless (string-empty-p str) (push (list 'text str) factory-taxy--filters))
  (factory-taxy--render))

(defun factory-taxy-filter-field (name str)
  "Show only tickets whose field NAME contains STR."
  (interactive (let ((name (completing-read "Field: " (mapcar #'car factory-taxy--fields) nil t)))
                 (list name (read-string (format "%s contains: " name)))))
  (unless (string-empty-p str) (push (list 'field name str) factory-taxy--filters))
  (factory-taxy--render))

(defun factory-taxy--read-day (prompt)
  "Midnight of a day read with `org-read-date' rules (-7d, mon, 12-01), as
an ISO UTC string like Airtable's; nil for empty input."
  (let ((in (read-string prompt)))
    (unless (string-empty-p in)
      (format-time-string "%FT%T.000Z" (date-to-time (concat (org-read-date nil nil in) " 00:00")) t))))

(defun factory-taxy-filter-dates (name)
  "Show only tickets whose date field NAME falls in a window of days.
Either end may be empty; the last day counts in full."
  (interactive (list (completing-read "Date: " '("Filed" "Updated") nil t)))
  (let ((from (factory-taxy--read-day (format "%s from (-7d, 12-01, empty: any): " name)))
        (to (factory-taxy--read-day (format "%s through (empty: any): " name))))
    (when to
      (setq to (format-time-string "%FT%T.000Z" (time-add (date-to-time to) (* 24 3600)) t)))
    (when (or from to) (push (list 'date name from to) factory-taxy--filters))
    (factory-taxy--render)))

(defun factory-taxy-filter-filed () "Filed within a window of days." (interactive) (factory-taxy-filter-dates "Filed"))
(defun factory-taxy-filter-updated () "Updated within a window of days." (interactive) (factory-taxy-filter-dates "Updated"))

(defun factory-taxy-filter-pop ()
  "Drop the filter added last."
  (interactive)
  (pop factory-taxy--filters)
  (factory-taxy--render))

(defun factory-taxy-filter-clear ()
  "Drop every filter and the sort."
  (interactive)
  (setq factory-taxy--filters nil factory-taxy--sort nil)
  (factory-taxy--render))

;;;; Encrypted files, read once per change

(defvar factory-taxy--decrypted (make-hash-table :test #'equal)
  "File -> (MTIME . what `factory--decrypt-file' returned).")

(defun factory-taxy--decrypt (file)
  "`factory--decrypt-file', calling gpg again only when FILE's mtime moves."
  (when-let* ((mtime (file-attribute-modification-time (file-attributes file))))
    (let ((hit (gethash file factory-taxy--decrypted)))
      (if (equal mtime (car hit))
          (cdr hit)
        (cdr (puthash file (cons mtime (condition-case err (factory--decrypt-file file)
                                         (error (message "factory: %s: %s" file (error-message-string err))
                                                nil)))
                      factory-taxy--decrypted))))))

(defun factory-taxy--file (tk name) (expand-file-name name (factory-triage--dir (plist-get tk :id))))

(defun factory-taxy--waiting (tk)
  "TK's agent items waiting on you (see `factory--waiting')."
  (when-let* ((agent (factory-taxy--decrypt (factory-taxy--file tk "agent.org.gpg"))))
    (factory--waiting (car agent) (factory-taxy--decrypt (factory-taxy--file tk "daniel.org.gpg")))))

(defun factory-taxy--ticket-cell (tk)
  (if-let* ((n (length (factory-taxy--waiting tk))) ((> n 0)))
      (concat (plist-get tk :id) " " (propertize (format "!%d" n) 'face 'warning))
    (plist-get tk :id)))

;;;; Rows

(defun factory-taxy--session (tk)
  (when-let* ((session (factory--saved-session (plist-get tk :id))))
    (if (factory--live-buffer session) "running" "stopped")))

(defun factory-taxy--cell (column tk)
  (let ((s (pcase column
             ("Ticket" (factory-taxy--ticket-cell tk))
             ("Filed" (factory-triage--time (or (plist-get tk :filed_at) "")))
             ("Updated" (factory-triage--time (or (plist-get tk :updated_at) "")))
             ("Pri" (if-let* ((p (plist-get tk :priority))) (number-to-string p) "?"))
             ("Drive" (factory-triage--short (plist-get tk :drive)))
             ("Risk" (factory-triage--short (plist-get tk :risk)))
             ("Reward" (factory-triage--short (plist-get tk :reward)))
             ("Says" (plist-get tk :action))
             ("Status" (factory-triage--status tk))
             ("State" (plist-get tk :state))
             ("PR" (plist-get tk :prs))
             ("Art" (plist-get tk :artifacts))
             ("Bookmark" (plist-get tk :bookmark))
             ("Session" (factory-taxy--session tk))
             ("Title" (string-clean-whitespace (or (plist-get tk :title) ""))))))
    (if (equal column "Title") s (truncate-string-to-width (or s "") 30 nil nil "…"))))

(defun factory-taxy--line (mark cells widths)
  (string-trim-right
   (concat mark "  " (string-join (cl-mapcar #'string-pad cells widths) " "))))

;;;; A ticket's lines

(defun factory-taxy--plain (s &optional width)
  "S on one line, without control or bidi characters, cut to WIDTH.
For text the agent or a ticket's filer wrote."
  (truncate-string-to-width
   (string-clean-whitespace (replace-regexp-in-string "[[:cntrl:]\u202a-\u202e\u2066-\u2069]" " " (or s "")))
   (or width 100) nil nil "…"))

(defun factory-taxy--goal (text)
  "First line under TEXT's \"* Goal\", skipping blanks and comments."
  (when (string-match "^\\* Goal[ \t]*\n\\(?:[ \t]*\\(?:#.*\\)?\n\\)*[ \t]*\\([^*\n].*\\)" text)
    (match-string 1 text)))

(defun factory-taxy--ago (time)
  (let ((s (truncate (float-time (time-since time)))))
    (cond ((< s 3600) (format "%dm ago" (/ s 60)))
          ((< s 86400) (format "%dh ago" (/ s 3600)))
          (t (format "%dd ago" (/ s 86400))))))

(defun factory-taxy--label (_label &rest parts)
  "PARTS joined; the group heading above the line names it (_LABEL)."
  (string-join (delq nil parts) " · "))

(defconst factory-taxy--kinds
  '((factory-taxy-waiting . "Inbox") (factory-taxy-brief . "Brief") (factory-taxy-airtable . "Airtable")
    (factory-taxy-grades . "Grades") (factory-taxy-workspace . "Workspaces")
    (factory-taxy-session . "Sessions") (factory-taxy-pr . "Pull requests")
    (factory-taxy-artifact . "Artifacts") (factory-taxy-agent . "Agent"))
  "Heading of each kind of line under a ticket, in display order.")

(defcustom factory-taxy-open-kinds '(factory-taxy-waiting)
  "Kinds of lines whose group starts open when a ticket opens."
  :type '(repeat symbol) :group 'factory)

(defun factory-taxy--children (tk)
  "TK's lines, as (SECTION-TYPE VALUE TEXT)."
  (let* ((id (plist-get tk :id))
         (dir (factory-triage--dir id))
         (brief (factory-taxy--decrypt (factory-taxy--file tk "brief.org.gpg")))
         (agent-time (file-attribute-modification-time
                      (file-attributes (factory-taxy--file tk "agent.org.gpg"))))
         (ws (plist-get tk :workspace)))
    (append
     (mapcar (lambda (item)
               (list 'factory-taxy-waiting (car item)
                     (factory-taxy--label "Waiting" (format "%s %s  %s" (nth 1 item) (or (car item) "?")
                                                            (factory-taxy--plain (replace-regexp-in-string
                                                                                  "\\`\\* [A-Z]+ +" ""
                                                                                  (car (split-string (nth 2 item) "\n"))))))))
             (factory-taxy--waiting tk))
     (list (list 'factory-taxy-brief nil
                 (factory-taxy--label
                  "Brief"
                  (pcase (factory--brief-state dir brief)
                    ('signed "signed")
                    ('unsigned (propertize "NOT signed by you" 'face 'error))
                    ('draft "draft waiting for you")
                    (_ "none yet"))
                  (when-let* (((cdr brief)) (goal (factory-taxy--goal (car brief))))
                    (concat "Goal: " (factory-taxy--plain goal))))))
     (list (list 'factory-taxy-airtable nil
                 (factory-taxy--label "Airtable" (or (plist-get tk :state) "no state")
                                      (concat "owner " (or (plist-get tk :owner) "none"))
                                      (concat "filed " (factory-triage--time (or (plist-get tk :filed_at) "")))
                                      (when (plist-get tk :updated_at)
                                        (concat "updated " (factory-triage--time (plist-get tk :updated_at)))))))
     (list (list 'factory-taxy-grades nil
                 (if (plist-get tk :graded_at)
                     (factory-taxy--label "Grades" (format "P%s" (plist-get tk :priority))
                                          (format "drive %s" (factory-triage--short (plist-get tk :drive)))
                                          (format "risk %s" (factory-triage--short (plist-get tk :risk)))
                                          (format "reward %s" (factory-triage--short (plist-get tk :reward)))
                                          (format "says %s" (plist-get tk :action))
                                          (and (eql 1 (plist-get tk :stale)) "text changed since")
                                          (when-let* ((o (plist-get tk :overridden))) (concat "yours: " o))
                                          (factory-taxy--plain (plist-get tk :reason) 160))
                   (factory-taxy--label "Grades" "not graded"))))
     (when ws
       (list (list 'factory-taxy-workspace ws
                   (factory-taxy--label "Workspace"
                                        (concat (abbreviate-file-name (factory-taxy--plain ws))
                                                (if-let* ((bm (plist-get tk :bookmark)))
                                                    (concat " @" (factory-taxy--plain bm 40)) ""))
                                        (when-let* ((stack (plist-get tk :stack)))
                                          (concat "stack " (factory-taxy--plain stack 60)))
                                        (factory-taxy--jj tk)))))
     (mapcar (lambda (session)
               (list 'factory-taxy-session session
                     (factory-taxy--label "Session" (let ((factory--menu (list :ticket id)))
                                                      (factory--session-line session)))))
             (factory--ticket-sessions id))
     (mapcar (lambda (pr)
               (list 'factory-taxy-pr pr
                     (factory-taxy--label "PR" (format "%s#%s" (nth 1 pr) (nth 2 pr))
                                          (factory-taxy--pr (car pr)))))
             (factory--ticket-prs id))
     (mapcar (lambda (row)
               (pcase-let ((`(,path ,loom ,label ,kind ,seen) row))
                 (list 'factory-taxy-artifact row
                       (factory-taxy--label "Artifact" kind (factory-taxy--plain label 50)
                                            (factory-triage--date seen) (and loom "Loom")
                                            (unless (file-exists-p path) (propertize "missing" 'face 'error))))))
             (factory--ticket-artifacts id))
     (when agent-time
       (list (list 'factory-taxy-agent nil
                   (factory-taxy--label
                    "Agent"
                    (concat "updated "
                            (propertize (factory-taxy--ago agent-time)
                                        'face (and (> (float-time (time-since agent-time))
                                                      (* 3600 factory-taxy-stale-hours))
                                                   (factory--work-session id)
                                                   'warning))))))))))

;;;; Live details: jj and gh, in the background

(defconst factory-taxy--live-ttl 300 "Seconds before a redraw asks jj or gh again.")

(defvar factory-taxy--live (make-hash-table :test #'equal)
  "KEY -> (STARTED . RESULT) of a jj or gh call.
RESULT is nil until the first answer, `error' when the call failed.")

(defun factory-taxy--live (key dir command parse)
  "KEY's cached result; runs COMMAND in DIR when there's none or it's old.
PARSE turns its output into the result; the buffer redraws when it's in."
  (let ((hit (gethash key factory-taxy--live)))
    (when (or (null hit) (> (float-time (time-since (car hit))) factory-taxy--live-ttl))
      (let ((entry (puthash key (cons (current-time) (cdr hit)) factory-taxy--live))
            (out (generate-new-buffer " *factory-taxy*"))
            (default-directory dir))
        (condition-case nil
            (make-process
             :name "factory-taxy" :buffer out :command command :noquery t :connection-type 'pipe
             :stderr (get-buffer-create " *factory-taxy-stderr*")
             :sentinel (lambda (proc _)
                         (unless (process-live-p proc)
                           (setcdr entry (if (zerop (process-exit-status proc))
                                             (condition-case nil
                                                 (funcall parse (with-current-buffer out (buffer-string)))
                                               (error 'error))
                                           'error))
                           (kill-buffer out)
                           (factory-taxy--redisplay))))
          (error (kill-buffer out) (setcdr entry 'error)))))
    (cdr hit)))

(defun factory-taxy--parse-jj-status (out)
  (if (string-match-p "^Working copy changes:" out) "dirty" "clean"))

(defun factory-taxy--parse-jj-ahead (out)
  (length (split-string out "\n" t)))

(defun factory-taxy--jj (tk)
  "\"jj: dirty · 2 ahead\" for TK's workspace, when it's a jj one."
  (when-let* ((dir (factory--workspace `(("WORKSPACE" . ,(plist-get tk :workspace))))))
    (let* ((id (plist-get tk :id))
           (bm (plist-get tk :bookmark))
           (rev (if (and bm (string-match-p "\\`[A-Za-z0-9_./@-]+\\'" bm)) (format "\"%s\"" bm) "@"))
           (status (factory-taxy--live (list 'jj-status id) dir '("jj" "status" "--color" "never")
                                       #'factory-taxy--parse-jj-status))
           (ahead (factory-taxy--live (list 'jj-ahead id) dir
                                      (list "jj" "log" "--ignore-working-copy" "--no-graph" "--color" "never"
                                            "-r" (concat "trunk().." rev) "-T" "change_id.short() ++ \"\\n\"")
                                      #'factory-taxy--parse-jj-ahead)))
      (format "jj: %s · %s ahead"
              (pcase status ('nil "…") ('error "?") (s s))
              (pcase ahead ('nil "…") ('error "?") (n n))))))

(defun factory-taxy--parse-pr (json)
  "One line from the JSON of `gh pr view': state, CI checks, review."
  (let* ((pr (json-parse-string json :object-type 'alist :array-type 'list
                                :null-object nil :false-object nil))
         (pass 0) (fail 0) (wait 0))
    (dolist (check (alist-get 'statusCheckRollup pr))
      (pcase (or (alist-get 'conclusion check) (alist-get 'state check))
        ((or "SUCCESS" "NEUTRAL" "SKIPPED") (cl-incf pass))
        ((or "FAILURE" "ERROR" "CANCELLED" "TIMED_OUT" "ACTION_REQUIRED" "STARTUP_FAILURE") (cl-incf fail))
        (_ (cl-incf wait))))
    (string-join
     (delq nil
           (list (if (and (alist-get 'isDraft pr) (equal (alist-get 'state pr) "OPEN"))
                     "draft"
                   (downcase (or (alist-get 'state pr) "?")))
                 (when (> (+ pass fail wait) 0)
                   (string-join (delq nil (list "CI"
                                                (and (> fail 0) (propertize (format "✗%d" fail) 'face 'error))
                                                (and (> wait 0) (format "…%d" wait))
                                                (and (> pass 0) (format "✓%d" pass))))
                                " "))
                 (pcase (alist-get 'reviewDecision pr)
                   ("APPROVED" "approved")
                   ("CHANGES_REQUESTED" (propertize "changes requested" 'face 'warning))
                   ("REVIEW_REQUIRED" "review required"))))
     " · ")))

(defun factory-taxy--pr (url)
  (pcase (factory-taxy--live (list 'gh url) (expand-file-name "~/")
                             (list "gh" "pr" "view" url "--json" "state,isDraft,mergedAt,reviewDecision,statusCheckRollup")
                             #'factory-taxy--parse-pr)
    ('nil "gh …")
    ('error "gh ?")
    (line line)))

;;;; Buffer

(defun factory-taxy--insert-rows (tickets columns widths)
  "Insert a collapsed section per ticket; its lines come on first expand."
  (dolist (tk tickets)
    (magit-insert-section (factory-taxy-ticket (plist-get tk :id) t)
      (insert (propertize (factory-taxy--line (if (member (plist-get tk :id) factory-triage--marks) "D" " ")
                                              (mapcar (lambda (c) (factory-taxy--cell c tk)) columns)
                                              widths)
                          'vtable-object tk)
              "\n")
      (magit-insert-heading)
      (magit-insert-section-body
        (let ((children (factory-taxy--children tk)))
          (pcase-dolist (`(,kind . ,heading) factory-taxy--kinds)
            (when-let* ((lines (seq-filter (lambda (c) (eq (car c) kind)) children)))
              (magit-insert-section (factory-taxy-kind (cons (plist-get tk :id) kind)
                                                       (not (memq kind factory-taxy-open-kinds)))
                ;; The ticket rides along, so ticket keys work on every line.
                (magit-insert-heading (propertize (format "     %s (%d)" heading (length lines)) 'vtable-object tk))
                (pcase-dolist (`(,type ,value ,text) lines)
                  (magit-insert-section ((eval type) value)
                    (insert (propertize (concat "       " text) 'vtable-object tk) "\n")))))))))))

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
  "Draw the groups from the database, keeping folds and point on its line."
  (let* ((inhibit-read-only t)
         (id (plist-get (vtable-current-object) :id))
         (line (line-number-at-pos))
         (here (magit-section-at))
         (ident (and here (magit-section-ident here)))
         (offset (and here (count-lines (oref here start) (line-beginning-position))))
         (tickets (factory-taxy--sorted (factory-taxy--filtered (factory-triage--visible)))))
    (erase-buffer)
    (magit-insert-section (factory-taxy-root)
      (insert (propertize (factory-triage--summary-line (length tickets)) 'face 'shadow)
              (let ((view (factory-taxy--view-line)))
                (if (string-empty-p view) "" (concat "\n" (propertize (concat view "   (S changes, S x clears)") 'face 'warning))))
              "\n\n")
      (if tickets
          (mapc #'factory-taxy--insert-stage (taxy-taxys (factory-taxy--taxy tickets)))
        (insert (if factory-taxy--filters
                    "No ticket passes the filters.  S x clears them.\n"
                  "No tickets here.  F fetches the view.\n"))))
    (cond ((when-let* ((section (and ident (magit-get-section ident))))
             (goto-char (oref section start))
             (forward-line offset)
             t))
          ((and id (factory-triage--goto-ticket id)))
          (t (goto-char (point-min))
             (forward-line (1- line))))))

(defun factory-taxy--redisplay (&rest _)
  "Redraw `*factory taxy*' whenever the triage table redraws."
  (when-let* ((buf (get-buffer "*factory taxy*")))
    (with-current-buffer buf
      (if-let* ((win (get-buffer-window buf t)))
          (with-selected-window win (factory-taxy--render))
        (factory-taxy--render)))))

;; Grading, fetching, research and parking all end in this call.
(advice-add 'factory-triage--redisplay :after #'factory-taxy--redisplay)

;;;; Commands

(defun factory-taxy--at ()
  "(TYPE . VALUE) of the section at point."
  (when-let* ((section (magit-current-section)))
    (cons (oref section type) (oref section value))))

(defun factory-taxy--at-p (&rest types)
  (memq (car (factory-taxy--at)) types))

(defun factory-taxy--in-ticket-p () (plist-get (vtable-current-object) :id))

(defun factory-taxy--artifact ()
  (pcase (factory-taxy--at) (`(factory-taxy-artifact . ,row) row)))

(defun factory-taxy--dir () (factory-triage--dir (factory-triage--id)))

(defun factory-taxy--open-item (id)
  "Open the ticket's thread, on agent item ID when it's there."
  (factory-thread (factory-taxy--dir))
  (when-let* ((id)
              (pos (save-excursion
                     (goto-char (point-min))
                     (re-search-forward (concat "^[ \t]*:ID:[ \t]*" (regexp-quote id) "[ \t]*$") nil t))))
    (goto-char pos)
    (org-back-to-heading t)))

(defun factory-taxy-ret ()
  "Open the thing at point: the item in its thread, the brief, the
Airtable record, grades, workspace, session, PR or artifact.  On the
ticket's own line, its thread (or reasons)."
  (interactive)
  (pcase (factory-taxy--at)
    (`(factory-taxy-waiting . ,id) (factory-taxy--open-item id))
    (`(factory-taxy-brief . ,_) (factory-triage-brief))
    (`(factory-taxy-airtable . ,_) (factory-triage-browse))
    (`(factory-taxy-grades . ,_) (factory-triage-reasons))
    (`(factory-taxy-workspace . ,_) (factory-triage-workspace))
    (`(factory-taxy-session . ,session) (factory--show (factory--open-session (factory-taxy--dir) session)))
    (`(factory-taxy-pr . ,pr) (browse-url (car pr)))
    (`(factory-taxy-artifact . ,_) (factory-triage-artifact-open))
    (`(factory-taxy-kind . ,_) (magit-section-toggle (magit-current-section)))
    (_ (factory-triage-open))))

(defun factory-taxy-d ()
  "Dired on a workspace or artifact line; elsewhere review the drafted brief."
  (interactive)
  (pcase (factory-taxy--at)
    (`(factory-taxy-workspace . ,ws)
     (dired (or (factory--workspace `(("WORKSPACE" . ,ws)))
                (user-error "factory: not opening %s: not a jj workspace under %s"
                            ws (string-join factory-workspace-roots ", ")))))
    (`(factory-taxy-artifact . ,_) (factory-triage-artifact-folder))
    (_ (factory-triage-review-draft))))

(defun factory-taxy--org-link ()
  "Org link to the thing at point, as (LINK DESCRIPTION)."
  (pcase (factory-taxy--at)
    (`(factory-taxy-session . ,session) (factory--session-link session))
    (`(factory-taxy-workspace . ,ws) (list (concat "majutsu:" ws) (concat (factory-triage--id) " workspace")))
    (`(factory-taxy-pr . ,pr) (list (car pr) (format "%s#%s" (nth 1 pr) (nth 2 pr))))
    (_ (list (concat "file:" (abbreviate-file-name (file-name-as-directory (factory-taxy--dir))))
             (concat (factory-triage--id) " factory")))))

(defun factory-taxy-org-link ()
  "Copy an org link to the session, workspace, PR, artifact or ticket
folder at point.  On the Airtable line, open the record instead."
  (interactive)
  (pcase (factory-taxy--at)
    (`(factory-taxy-airtable . ,_) (factory-triage-browse))
    (`(factory-taxy-artifact . ,_) (factory-triage-artifact-org-link))
    (_ (pcase-let ((`(,link ,desc) (factory-taxy--org-link)))
         (kill-new (format "[[%s][%s]]" link desc))
         (message "Copied %s" (car kill-ring))))))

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

;; The parent keeps define-derived-mode from adding `magit-section-mode-map',
;; whose own parent `special-mode-map' binds SPC.
(defvar-keymap factory-taxy-mode-map
  :parent (define-keymap :suppress t
            "TAB" #'magit-section-toggle
            "<backtab>" #'magit-section-cycle-global
            "C-<tab>" #'magit-section-cycle
            "^" #'magit-section-up
            "M-n" #'magit-section-forward-sibling
            "M-p" #'magit-section-backward-sibling)
  "RET" #'factory-taxy-ret
  "o" #'factory-taxy-org-link
  "d" #'factory-taxy-d
  "L" #'factory-triage-artifact-loom
  "y" #'factory-triage-artifact-copy
  "r" #'factory-triage-reasons
  "b" #'factory-triage-brief
  "s" #'factory-triage-start-agent
  "w" #'factory-triage-workspace
  "c" #'factory-triage-set-state
  "O" #'factory-triage-open-pr
  "M" #'factory-triage-artifacts
  "m" #'factory-taxy-mark
  "u" #'factory-taxy-unmark
  "D" #'factory-triage-deep-marked
  "p" #'factory-triage-park
  "=" #'factory-triage-override
  "P" #'factory-triage-toggle-hidden
  "F" #'factory-triage-fetch
  "f" #'factory-taxy-pull
  "a" #'factory-taxy-grade
  "A" #'factory-triage-grade-all
  "i" #'factory-inbox
  "e" #'factory-triage-open-db
  "S" #'factory-taxy-view
  "?" #'factory-taxy-dispatch)

(define-derived-mode factory-taxy-mode magit-section-mode "Factory-Taxy"
  "Triage tickets grouped by factory stage.  TAB shows everything about a
ticket; RET, o and d act on the line at point, ? shows what they do there.

\\{factory-taxy-mode-map}"
  (setq-local truncate-lines t
              revert-buffer-function (lambda (&rest _) (factory-taxy--render))
              factory-triage--artifact-function #'factory-taxy--artifact
              ;; Its double-click keymap would sit on every ticket line.
              magit-section-heading-map nil))

(factory--evilify 'factory-taxy-mode-map 'factory-taxy-mode)

;;;###autoload
(defun factory-taxy ()
  "Show triage tickets grouped by factory stage."
  (interactive)
  (with-current-buffer (get-buffer-create "*factory taxy*")
    (unless (derived-mode-p 'factory-taxy-mode) (factory-taxy-mode))
    (factory-taxy--render)
    (pop-to-buffer-same-window (current-buffer))))

;; Same keys as the buffer, so the menu teaches them.  The first row
;; shows only what RET, o and d do on the line at point.
(transient-define-prefix factory-taxy-dispatch ()
  "What the line at point offers, then the whole table."
  [["Ticket" :if (lambda () (factory-taxy--at-p 'factory-taxy-ticket 'factory-taxy-agent))
    ("RET" "Open thread (or reasons)" factory-taxy-ret)
    ("o" "Copy org link to its folder" factory-taxy-org-link)
    ("d" "Review drafted brief" factory-taxy-d)]
   ["Waiting on you" :if (lambda () (factory-taxy--at-p 'factory-taxy-waiting))
    ("RET" "Open the thread at this item" factory-taxy-ret)
    ("o" "Copy org link to its folder" factory-taxy-org-link)]
   ["Brief" :if (lambda () (factory-taxy--at-p 'factory-taxy-brief))
    ("RET" "Open brief, or review the draft" factory-taxy-ret)
    ("d" "Review drafted brief" factory-taxy-d)]
   ["Airtable" :if (lambda () (factory-taxy--at-p 'factory-taxy-airtable))
    ("RET" "Open in Airtable" factory-taxy-ret)
    ("o" "Open in Airtable" factory-taxy-org-link)]
   ["Grades" :if (lambda () (factory-taxy--at-p 'factory-taxy-grades))
    ("RET" "Ticket text and grades" factory-taxy-ret)]
   ["Workspace" :if (lambda () (factory-taxy--at-p 'factory-taxy-workspace))
    ("RET" "Open in majutsu" factory-taxy-ret)
    ("d" "Dired" factory-taxy-d)
    ("o" "Copy majutsu: link" factory-taxy-org-link)]
   ["Session" :if (lambda () (factory-taxy--at-p 'factory-taxy-session))
    ("RET" "Focus or reopen" factory-taxy-ret)
    ("o" "Copy session link" factory-taxy-org-link)]
   ["Pull request" :if (lambda () (factory-taxy--at-p 'factory-taxy-pr))
    ("RET" "Open in the browser" factory-taxy-ret)
    ("o" "Copy org link" factory-taxy-org-link)]
   ["Artifact" :if (lambda () (factory-taxy--at-p 'factory-taxy-artifact))
    ("RET" "Play / show" factory-taxy-ret)
    ("L" "Open on Loom" factory-triage-artifact-loom)
    ("y" "Copy Loom link (or path)" factory-triage-artifact-copy)
    ("d" "Folder (dired)" factory-taxy-d)
    ("o" "Copy org links" factory-taxy-org-link)]]
  ["This ticket" :if factory-taxy--in-ticket-p
   ("r" "Ticket text and grades" factory-triage-reasons)
   ("b" "Brief" factory-triage-brief)
   ("s" "Sessions: work / research" factory-triage-start-agent)
   ("w" "Its workspace (majutsu)" factory-triage-workspace)
   ("c" "Airtable state: In Process / To Test" factory-triage-set-state)
   ("O" "Its pull request" factory-triage-open-pr)
   ("M" "Its screenshots, videos, Loom" factory-triage-artifacts)]
  [["Funnel"
    ("F" "Fetch the view (no model)" factory-triage-fetch)
    ("f" "Pull this / marked again (no model)" factory-taxy-pull)
    ("a" "Grade this / marked (Haiku)" factory-taxy-grade)
    ("A" "Grade all ungraded shown (Haiku)" factory-triage-grade-all)
    ("m" "Mark for research" factory-taxy-mark)
    ("u" "Unmark" factory-taxy-unmark)
    ("D" "Research marked (agent)" factory-triage-deep-marked)
    ("p" "Park / unpark" factory-triage-park)
    ("=" "Override a grade: Pri … Says" factory-triage-override)]
   ["View"
    ("TAB" "Fold / unfold" magit-section-toggle)
    ("P" "Show / hide parked" factory-triage-toggle-hidden)
    ("S" "Sort and filter" factory-taxy-view)
    ("g" "Refresh (gr)" revert-buffer)
    ("i" "Inbox" factory-inbox)
    ("e" "Browse the database (sqlite-mode)" factory-triage-open-db)]])

(transient-define-prefix factory-taxy-view ()
  "Sort and filter every group; the top line shows what's set."
  [:description (lambda () (let ((v (factory-taxy--view-line))) (if (string-empty-p v) "Default order, no filters" v)))
   ["Sort"
    ("s" "By field (again: reverse)" factory-taxy-sort)
    ("0" "Default order" factory-taxy-sort-default)]
   ["Filter"
    ("/" "Text in any field" factory-taxy-filter-text)
    ("=" "Field contains" factory-taxy-filter-field)
    ("f" "Filed between days" factory-taxy-filter-filed)
    ("u" "Updated between days" factory-taxy-filter-updated)
    ("-" "Drop the last filter" factory-taxy-filter-pop)
    ("x" "Clear filters and sort" factory-taxy-filter-clear)]])

(provide 'factory-taxy)
;;; factory-taxy.el ends here
