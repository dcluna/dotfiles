;;; factory-triage-tests.el --- Tests for factory-triage.el  -*- lexical-binding: t; -*-

;; emacs --batch -L elisp -l elisp/factory-triage-tests.el -f ert-run-tests-batch-and-exit

(require 'ert)
(require 'factory-triage)

(defun factory-triage-test--record (id title desc &optional filed updated)
  `((id . ,(concat "rec" id))
    (createdTime . ,(or filed "2026-01-01T00:00:00.000Z"))
    (fields (fldhgRd5K80aIvxTw . ,(format "[%s] %s" id title))
            (fld8J2OACjkyPSSZ8 . ,desc)
            (fldOhw1lA3pVHzZCm . "Bug")
            ,@(when updated `((fldBJLBTCLAtiqVPc . ,updated))))))

(defmacro factory-triage-test--with-db (&rest body)
  (declare (indent 0))
  `(let* ((home (make-temp-file "ft" t))
          (factory-db (expand-file-name "factory.sqlite" home))
          (factory--db-conn nil)
          (factory-triage--tables-on nil)
          (factory-root (file-name-as-directory (expand-file-name "root" home)))
          (factory-state-recorded-functions nil)
          (factory-work-started-functions nil))
     (unwind-protect (progn ,@body)
       (when (cdr factory--db-conn) (sqlite-close (cdr factory--db-conn)))
       (delete-directory home t))))

(defconst factory-triage-test--grade
  "[{\"id\":\"T1\",\"priority\":2,\"drive\":\"high\",\"risk\":\"low\",\"reward\":\"medium\",\"action\":\"deep\",\"reason\":\"x\"}]")

(ert-deftest factory-triage-test-only-changed-tickets-need-grading ()
  (factory-triage-test--with-db
    (should (equal (factory-triage--merge (list (factory-triage-test--record "T1" "Crash" "boom")
                                                (factory-triage-test--record "T2" "Slow" "meh"))
                                          t)
                   '("T1" "T2")))
    (should (factory-triage--stale-p "T1"))
    (dolist (g (factory-triage--parse factory-triage-test--grade '("T1")))
      (factory-triage--add-grade (car g) (cdr g)))
    (should-not (factory-triage--stale-p "T1"))
    (factory-triage--merge (list (factory-triage-test--record "T1" "Crash" "boom, again")) t)
    (should (factory-triage--stale-p "T1"))
    ;; T2 left the view.
    (should (eql 0 (factory-triage--get "T2" :in_view)))))

(ert-deftest factory-triage-test-grades-keep-history ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "Crash" "boom")) t)
    (factory-triage--add-grade "T1" '(:priority 3 :drive "low" :action "park"))
    (factory-triage--add-grade "T1" '(:priority 1 :drive "high" :action "deep"))
    (should (equal (sqlite-select (factory-triage--db) "SELECT priority FROM grades ORDER BY rowid")
                   '((3) (1))))
    (should (eql 1 (factory-triage--get "T1" :priority)))
    (should (equal (factory-triage--get "T1" :model) "haiku"))
    ;; A refetch with the same text keeps them; your decisions sit apart.
    (factory-triage--override "T1" (quote action) "park")
    (factory-triage--merge (list (factory-triage-test--record "T1" "Crash" "boom")) t)
    (should-not (factory-triage--stale-p "T1"))
    (should (eql 1 (factory-triage--get "T1" :parked)))))

(ert-deftest factory-triage-test-parse-drops-bad-entries ()
  (let* ((wrapped (json-serialize
                   `((result . ,(concat "Here:\n```json\n"
                                        "[{\"id\":\"T1\",\"priority\":1,\"drive\":\"high\",\"risk\":\"extreme\",\"reward\":\"low\",\"action\":\"deep\",\"reason\":\"a\\nb\"},"
                                        "{\"id\":\"T9\",\"priority\":1},"
                                        "{\"id\":\"T2\",\"priority\":7}]\n```")))))
         (grades (factory-triage--parse wrapped '("T1" "T2"))))
    (should (equal (mapcar #'car grades) '("T1")))
    (should (equal (plist-get (cdar grades) :risk) nil))
    (should (equal (plist-get (cdar grades) :reason) "a b"))))

(ert-deftest factory-triage-test-prompt-truncates-description ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "Big" (make-string 5000 ?x))))
    (let ((prompt (factory-triage--prompt '("T1"))))
      (should (string-prefix-p factory-triage--rubric prompt))
      (should (< (length prompt) (+ (length factory-triage--rubric) factory-triage--desc-max 200))))))

(ert-deftest factory-triage-test-ret-opens-thread-or-reasons ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "A" "")
                                 (factory-triage-test--record "T2" "B" ""))
                           t)
    (make-directory (expand-file-name "T1" factory-root) t)
    (let (opened)
      (cl-letf (((symbol-function 'factory-thread) (lambda (dir) (push (list 'thread dir) opened)))
                ((symbol-function 'factory-triage-reasons) (lambda () (push 'reasons opened))))
        (with-temp-buffer
          (factory-triage-mode)
          (factory-triage--render)
          (dolist (id '("T1" "T2"))
            (factory-triage--goto-ticket id)
            (factory-triage-open))))
      (should (equal (nreverse opened)
                     (list (list 'thread (expand-file-name "T1" factory-root)) 'reasons))))))

(ert-deftest factory-triage-test-hides-parked-and-suggested-park ()
  (factory-triage-test--with-db
    (factory-triage--merge (mapcar (lambda (id) (factory-triage-test--record id id "")) '("T1" "T2" "T3")) t)
    (factory-triage--override "T2" (quote action) "park")
    (factory-triage--add-grade "T3" '(:priority 4 :action "close"))
    (with-temp-buffer
      (factory-triage-mode)
      (should (equal (mapcar (lambda (tk) (plist-get tk :id)) (factory-triage--visible)) '("T1")))
      (setq factory-triage--show-hidden t)
      (should (equal (length (factory-triage--visible)) 3))
      (setq factory-triage--only '("T2"))
      (should (equal (mapcar (lambda (tk) (plist-get tk :id)) (factory-triage--visible)) '("T2"))))))

(ert-deftest factory-triage-test-overrides-beat-the-model ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T3" "C" "")) t)
    (factory-triage--add-grade "T3" '(:priority 4 :drive "low" :action "park" :reason "vague"))
    (with-temp-buffer
      (factory-triage-mode)
      (cl-letf (((symbol-function 'factory-triage--id) (lambda () "T3"))
                ((symbol-function 'factory-triage--redisplay) #'ignore))
        (should-not (factory-triage--visible))
        ;; Unparking a ticket the model said to park shows it.
        (factory-triage-park)
        (should (equal (mapcar (lambda (tk) (plist-get tk :id)) (factory-triage--visible)) '("T3")))
        (factory-triage--override "T3" 'priority 1)
        (factory-triage--override "T3" 'drive "high")
        ;; A regrade doesn't undo yours.
        (factory-triage--add-grade "T3" '(:priority 3 :drive "low" :action "park" :reason "still vague"))
        (let ((tk (factory-triage--ticket "T3")))
          (should (eql 1 (plist-get tk :priority)))
          (should (equal "high" (plist-get tk :drive)))
          (should-not (plist-get tk :action))
          (should (equal "still vague" (plist-get tk :reason)))
          (should (equal '("action" "drive" "priority")
                         (sort (split-string (plist-get tk :overridden)) #'string<))))
        (factory-triage-park)
        (should (eql 1 (factory-triage--get "T3" :parked)))
        (should-not (factory-triage--visible))
        ;; nil goes back to the model's.
        (factory-triage--override "T3" 'priority nil)
        (should (eql 3 (factory-triage--get "T3" :priority)))))))

(ert-deftest factory-triage-test-deep-sends-only-validated-ids ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "A" "")) t)
    (let (started)
      (let ((factory-start-function (lambda (_dir name prompt &optional _id) (push (list name prompt) started) nil)))
        (should-error (factory-triage-deep '("T1" "T2; rm -rf ~")) :type 'user-error)
        (should-not started)
        (factory-triage-deep '("T1" "T2")))
      ;; One agent per ticket.
      (setq started (nreverse started))
      (should (equal (mapcar (lambda (s) (car (split-string (car s) " 2"))) started) '("research T1" "research T2")))
      (should (equal (mapcar #'cadr started)
                     (list (factory--research-prompt '("T1")) (factory--research-prompt '("T2")))))
      (should (equal (sqlite-select (factory-triage--db) "SELECT ticket FROM session_tickets ORDER BY ticket")
                     '(("T1") ("T2"))))
      (should (factory-triage--get "T1" :deep_at)))))

(ert-deftest factory-triage-test-grade-takes-marked-or-current ()
  (factory-triage-test--with-db
    (factory-triage--merge (mapcar (lambda (id) (factory-triage-test--record id id "")) '("T1" "T2" "T3")) t)
    (let (graded)
      (cl-letf (((symbol-function 'factory-triage--grade) (lambda (ids &rest _) (push ids graded))))
        (with-temp-buffer
          (factory-triage-mode)
          (factory-triage--render)
          (factory-triage--goto-ticket "T2")
          (factory-triage-grade)
          (dolist (id '("T1" "T3"))
            (factory-triage--goto-ticket id)
            (factory-triage-mark))
          (should (equal (sort (copy-sequence factory-triage--marks) #'string<) '("T1" "T3")))
          (factory-triage-grade)
          (should-not factory-triage--marks)))
      (should (equal (mapcar (lambda (ids) (sort ids #'string<)) (nreverse graded))
                     '(("T2") ("T1" "T3")))))))

(defun factory-triage-test--ids-on-screen ()
  (let (ids)
    (save-excursion
      (goto-char (point-min))
      (while (text-property-search-forward 'vtable-object nil (lambda (_ v) v))
        (let ((id (plist-get (get-text-property (1- (point)) 'vtable-object) :id)))
          (unless (equal id (car ids)) (push id ids)))))
    (nreverse ids)))

(ert-deftest factory-triage-test-old-database-gets-date-columns ()
  (factory-triage-test--with-db
    (let ((db (sqlite-open factory-db)))
      (sqlite-execute db "CREATE TABLE tickets (id TEXT PRIMARY KEY, rec TEXT, title TEXT, type TEXT,
 owner TEXT, description TEXT, hash TEXT, in_view INTEGER NOT NULL DEFAULT 0, fetched_at TEXT)")
      (sqlite-execute db "INSERT INTO tickets (id, title) VALUES ('T9', 'old')")
      (sqlite-close db))
    (factory-triage--merge (list (factory-triage-test--record "T1" "A" "" "2026-03-01T10:00:00.000Z"
                                                              "2026-12-01T10:00:00.000Z"))
                           t)
    (should (equal (factory-triage--get "T1" :filed_at) "2026-03-01T10:00:00.000Z"))
    (should (equal (factory-triage--get "T1" :updated_at) "2026-12-01T10:00:00.000Z"))
    (should (equal (factory-triage--get "T9" :title) "old"))
    ;; Opening it again doesn't trip over the columns it now has.
    (sqlite-close (cdr factory--db-conn))
    (setq factory--db-conn nil)
    (should (factory-triage--ticket "T1"))))

(ert-deftest factory-triage-test-default-order-and-level-sort ()
  (factory-triage-test--with-db
    (factory-triage--merge
     (list (factory-triage-test--record "T1" "old, untouched" "" "2026-01-01T00:00:00.000Z")
           (factory-triage-test--record "T2" "old, updated" "" "2026-01-01T00:00:00.000Z" "2026-12-10T00:00:00.000Z")
           (factory-triage-test--record "T3" "graded" "" "2026-06-01T00:00:00.000Z"))
     t)
    (factory-triage--add-grade "T3" '(:priority 3 :drive "low"))
    (factory-triage--add-grade "T1" '(:priority 3 :drive "high"))
    (with-temp-buffer
      (factory-triage-mode)
      (factory-triage--render)
      ;; By priority, then most recently updated (T3 was filed after T1).
      (should (equal (factory-triage-test--ids-on-screen) '("T3" "T1" "T2")))
      ;; Sorting by Drive ranks high > low > ungraded, not alphabetically,
      ;; and a refresh keeps the sort.
      (setf (vtable-sort-by factory-triage--table) '((5 . ascend)))
      (factory-triage--render)
      (should (equal (factory-triage-test--ids-on-screen) '("T1" "T3" "T2"))))))

(ert-deftest factory-triage-test-marks-survive-a-refresh ()
  (factory-triage-test--with-db
    (factory-triage--merge (mapcar (lambda (id) (factory-triage-test--record id id "")) '("T1" "T2")) t)
    (with-temp-buffer
      (factory-triage-mode)
      (factory-triage--render)
      (factory-triage--goto-ticket "T2")
      (factory-triage-mark)
      (factory-triage--render)
      (factory-triage--goto-ticket "T2")
      (should (string-prefix-p "D" (buffer-substring (line-beginning-position) (line-end-position))))
      ;; Point stays on the same ticket across a refresh.
      (factory-triage--render)
      (should (equal (factory-triage--id) "T2")))))

(ert-deftest factory-triage-test-view-shows-workspace-and-session ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "A" "")) t)
    (factory--record-state "T1" '(("WORKSPACE" . "~/Projects/api_t1") ("BOOKMARK" . "t1-fix")))
    (factory--save-session "T1" '(:id "abc" :name "T1 factory ticket - A" :buffer "*claude:t1*"))
    (should (equal (factory-triage--get "T1" :workspace) "~/Projects/api_t1"))
    (should (equal (factory-triage--get "T1" :bookmark) "t1-fix"))
    (should (equal (factory-triage--get "T1" :session_id) "abc"))))

(ert-deftest factory-triage-test-rows-keep-space-and-mode-keys ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "A" "")) t)
    (with-temp-buffer
      (factory-triage-mode)
      (factory-triage--render)
      (factory-triage--goto-ticket "T1")
      (let ((row-map (get-text-property (point) 'keymap)))
        ;; Nothing on a row may claim SPC: it belongs to the leader.
        (should-not (lookup-key row-map " "))
        (should (eq (key-binding "t") 'factory-triage-tickets))
        (should (eq (key-binding "S") 'vtable-sort-by-current-column))))))

(ert-deftest factory-triage-test-render-reads-changed-agent-files ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "A" "")) t)
    (let* ((dir (file-name-as-directory (expand-file-name "T1" factory-root)))
           (file (expand-file-name "agent.org.gpg" dir))
           (factory-triage--agent-mtimes (make-hash-table :test #'equal))
           (reads 0)
           (text "* State\n:PROPERTIES:\n:WORKSPACE: ~/Projects/api_t1\n:BOOKMARK: t1-fix\n:END:\n"))
      (make-directory dir t)
      (factory--write-cipher file "x")   ; plain write-region would ask for recipients
      (cl-letf (((symbol-function 'factory--decrypt-file)
                 (lambda (_) (setq reads (1+ reads)) (cons text nil))))
        (with-temp-buffer
          (factory-triage-mode)
          (factory-triage--render)
          (should (equal (factory-triage--get "T1" :bookmark) "t1-fix"))
          (factory-triage--goto-ticket "T1")
          (should (string-match-p "t1-fix" (buffer-substring (line-beginning-position) (line-end-position))))
          ;; Unchanged file: not decrypted again.
          (factory-triage--render)
          (should (= reads 1)))))))

(ert-deftest factory-triage-test-columns-fit-labels-and-values ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "A" "")) t)
    (factory-triage--add-grade "T1" '(:priority 2 :drive "high" :risk "medium" :reward "high" :action "deep"))
    (with-temp-buffer
      (factory-triage-mode)
      (factory-triage--render)
      (factory-triage--goto-ticket "T1")
      (let ((row (buffer-substring (line-beginning-position) (line-end-position))))
        ;; Ranked cells show whole words, not "h…".
        (should-not (string-search "…" row))
        (should (string-match-p "high +med +high +deep" row)))
      ;; Every short column is at least as wide as its label.
      (dolist (col (vtable-columns factory-triage--table))
        (when (vtable-column-width col)
          (should (>= (vtable--compute-width factory-triage--table (vtable-column-width col))
                      (string-pixel-width (vtable-column-name col) (current-buffer)))))))))

(ert-deftest factory-triage-test-header-labels-sit-on-their-columns ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "A title" "")) t)
    (factory-triage--add-grade "T1" '(:priority 2 :drive "high" :action "deep"))
    (with-temp-buffer
      (factory-triage-mode)
      (factory-triage--render)
      (factory-triage--goto-ticket "T1")
      (let ((lbeg (line-beginning-position)) (h header-line-format))
        (seq-do-indexed
         (lambda (column index)
           (let* ((label (vtable-column-name column))
                  (at (string-search label h (if (string-empty-p label) 0 0)))
                  (spec (get-text-property (max 0 (1- at)) 'display h))
                  (pos (save-excursion
                         (goto-char lbeg)
                         (while (not (eql (get-text-property (point) 'vtable-column) index)) (forward-char 1))
                         (point))))
             (unless (string-empty-p label)
               (should (equal (car (plist-get (cdr spec) :align-to))
                              (string-pixel-width (buffer-substring lbeg pos) (current-buffer)))))))
         (vtable-columns factory-triage--table))
        ;; Sorting rebuilds vtable's header; ours comes back, with the arrow.
        (setf (vtable-sort-by factory-triage--table) '((5 . ascend)))
        (vtable-revert factory-triage--table)
        (should (string-search "Drive ▲" header-line-format))))))

(ert-deftest factory-triage-test-prs-show-in-the-table ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "A" "")) t)
    (factory--record-state "T1" '(("PR" . "https://github.com/homeroom/api/pull/5201 https://github.com/homeroom/frontend/pull/88")))
    (should (equal (factory-triage--get "T1" :prs) "#5201 #88"))
    (with-temp-buffer
      (factory-triage-mode)
      (factory-triage--render)
      (factory-triage--goto-ticket "T1")
      (let ((row (buffer-substring (line-beginning-position) (line-end-position))))
        (should (string-match-p "\\bPR\\b" row))
        (should (string-match-p "#5201 #88" row)))
      (should (eq (key-binding "O") 'factory-triage-open-pr)))))

;;;; Keys

;; A menu entry whose key differs from the table's would teach the wrong key.
(defun factory-triage-test--menu-matches-map (prefix map)
  (let ((seen 0)
        (map (copy-keymap map)))
    (set-keymap-parent map nil)
    (map-keymap
     (lambda (event cmd)
       (let ((key (key-description (vector event))))
         (when (and (symbolp cmd) (not (string= key "?")))
           (let* ((suffix (transient-get-suffix prefix key))
                  (plist (if (vectorp suffix) (aref suffix 2) (cdr suffix))))
             (should (eq (plist-get plist :command) cmd))
             (setq seen (1+ seen))))))
     map)
    (should (> seen 3))))

(ert-deftest factory-triage-test-menus-match-tables ()
  (factory-triage-test--menu-matches-map 'factory-triage-dispatch factory-triage-mode-map)
  (factory-triage-test--menu-matches-map 'factory-inbox-dispatch factory-inbox-mode-map)
  (should (eq (lookup-key factory-triage-mode-map "?") 'factory-triage-dispatch))
  (should (eq (lookup-key factory-inbox-mode-map "?") 'factory-inbox-dispatch)))

;; Needs Spacemacs' evil packages; run with
;;   FACTORY_EVIL_PATH="dir1:dir2:..." emacs --batch ...
(ert-deftest factory-triage-test-evilified-keys ()
  (skip-unless (getenv "FACTORY_EVIL_PATH"))
  (defvar dotspacemacs-leader-key "SPC")
  (defvar dotspacemacs-emacs-leader-key "M-m")
  (dolist (dir (split-string (getenv "FACTORY_EVIL_PATH") ":" t))
    (add-to-list 'load-path dir))
  (require 'evil)
  (require 'evil-evilified-state)
  (evil-mode 1)
  (factory-triage-test--with-db
    (with-temp-buffer
      (factory-triage-mode)
      (should (eq evil-state 'evilified))
      (should (eq (key-binding "j") 'evil-next-visual-line))
      (should (eq (key-binding "t") 'factory-triage-tickets))
      (should (eq (key-binding "D") 'factory-triage-deep-marked))
      (should (eq (key-binding "?") 'factory-triage-dispatch))
      (should (eq (key-binding "gr") 'revert-buffer))
      ;; On a table row, vtable's keymap sits above evil's: ours must still win.
      (factory-triage--merge (list (factory-triage-test--record "T1" "A" "")) t)
      (factory-triage--render)
      (factory-triage--goto-ticket "T1")
      (should (eq (key-binding "t") 'factory-triage-tickets))
      (should (eq (key-binding "gr") 'revert-buffer))
      (should (eq (key-binding "gg") 'beginning-of-buffer))
      (should (eq (key-binding "S") 'vtable-sort-by-current-column))
      ;; Leader keys (SPC w ...) must resolve the same on a row as off it.
      (let ((on-row (key-binding " ")))
        (goto-char (point-min))
        (should (equal on-row (key-binding " "))))
      (factory-triage--goto-ticket "T1")
      (should (eq (key-binding "j") 'evil-next-visual-line)))))

;;;; Airtable updates

(ert-deftest factory-triage-test-work-stays-listed-after-leaving-the-view ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "Crash" "boom")
                                 (factory-triage-test--record "T2" "Slow" "meh"))
                           t)
    (factory--record-state "T1" '(("WORKSPACE" . "~/x")))
    (factory--record-state "T2" '(("WORKSPACE" . "~/y")))
    ;; Both left the view; T2 was deployed.
    (factory-triage--merge (list (factory-triage-test--record "T3" "New" "x")) t)
    (factory-triage--store-state "T2" "Deployed/Complete")
    (should (equal (mapcar (lambda (tk) (plist-get tk :id)) (factory-triage--visible)) '("T1" "T3")))))

(ert-deftest factory-triage-test-airtable-state-kept-and-pulled ()
  (factory-triage-test--with-db
    (let ((rec (factory-triage-test--record "T1" "Crash" "boom")))
      (push '(fldK4bvhlliaw70lo . "Pending") (alist-get 'fields rec))
      (factory-triage--merge (list rec) t))
    (should (equal (factory-triage--get "T1" :state) "Pending"))
    (with-temp-buffer
      (factory-triage-mode)
      (cl-letf (((symbol-function 'factory-triage--id) (lambda () "T1"))
                ((symbol-function 'factory-triage--fetch)
                 (lambda (ids)
                   (should (equal ids '("T1")))
                   (let ((rec (factory-triage-test--record "T1" "Crash" "boom")))
                     (push '(fldK4bvhlliaw70lo . "In Process") (alist-get 'fields rec))
                     (list rec)))))
        (factory-triage-pull))
      (should (equal (factory-triage--get "T1" :state) "In Process"))
      (should (string-match-p "In Process" (buffer-string))))))

(defmacro factory-triage-test--with-airtable (fields &rest body)
  "Run BODY with T1 stored and Airtable faked: GETs answer FIELDS,
every call is pushed onto `calls' as (METHOD PATH BODY)."
  (declare (indent 1))
  `(factory-triage-test--with-db
     (factory-triage--merge (list (factory-triage-test--record "T1" "Crash" "boom")))
     (let ((calls nil) (factory-triage--me nil))
       (cl-letf (((symbol-function 'factory-triage--request)
                  (lambda (method path &optional _params body)
                    (push (list method path body) calls)
                    (cond ((equal path "meta/whoami") '((id . "usrMe")))
                          ((equal method "GET") `((fields . ,,fields)))))))
         ,@body))))

(defun factory-triage-test--patches (calls)
  (mapcar (lambda (c) (alist-get 'fields (nth 2 c)))
          (seq-filter (lambda (c) (equal (car c) "PATCH")) calls)))

(ert-deftest factory-triage-test-in-process-fills-gaps-only ()
  (factory-triage-test--with-airtable '((fldK4bvhlliaw70lo . "Pending"))
    (factory-triage-set-state "T1" "In Process")
    (should (equal (factory-triage-test--patches calls)
                   '(((fldmpQDTC9zALnfQP (id . "usrMe")) (fldK4bvhlliaw70lo . "In Process")))))
    (should (string-suffix-p "/recT1" (nth 1 (car calls)))))
  (factory-triage-test--with-airtable '((fldK4bvhlliaw70lo . "In Process")
                                        (fldmpQDTC9zALnfQP (id . "usrMe") (name . "Daniel")))
    (factory-triage-set-state "T1" "In Process")
    (should-not (factory-triage-test--patches calls))))

(ert-deftest factory-triage-test-state-moves-the-rules-forbid ()
  (factory-triage-test--with-airtable '((fldmpQDTC9zALnfQP (id . "usrOther") (name . "Todd")))
    (should-error (factory-triage-set-state "T1" "In Process") :type 'user-error))
  (factory-triage-test--with-airtable '((fldK4bvhlliaw70lo . "Verified"))
    (should-error (factory-triage-set-state "T1" "In Process") :type 'user-error)
    (should-error (factory-triage-set-state "T1" "To Test") :type 'user-error))
  (factory-triage-test--with-airtable '((fldK4bvhlliaw70lo . "In Process"))
    (factory--record-state "T1" '(("PR" . "https://github.com/homeroom/api/pull/5")))
    (cl-letf (((symbol-function 'call-process) (lambda (&rest _) 0)))
      (should-error (factory-triage-set-state "T1" "To Test") :type 'user-error))
    (should-not (factory-triage-test--patches calls))))

(ert-deftest factory-triage-test-pr-commented-once ()
  (factory-triage-test--with-airtable nil
    (factory--record-state "T1" '(("PR" . "https://github.com/homeroom/api/pull/5")))
    (factory-triage--post-prs "T1")
    (factory-triage--post-prs "T1")
    (let ((posts (seq-filter (lambda (c) (equal (car c) "POST")) calls)))
      (should (equal (mapcar (lambda (c) (alist-get 'text (nth 2 c))) posts)
                     '("PR: https://github.com/homeroom/api/pull/5")))
      (should (string-suffix-p "/recT1/comments" (nth 1 (car posts)))))))

(ert-deftest factory-triage-test-to-test-after-every-pr-merged ()
  (factory-triage-test--with-airtable '((fldK4bvhlliaw70lo . "In Process"))
    (factory--record-state "T1" '(("PR" . "https://github.com/homeroom/api/pull/5 https://github.com/homeroom/frontend/pull/6")))
    (factory-triage--merged "T1" "https://github.com/homeroom/api/pull/5" "2026-12-17T10:00:00Z")
    (should-not (factory-triage-test--patches calls))
    (factory-triage--merged "T1" "https://github.com/homeroom/frontend/pull/6" "2026-12-17T11:00:00Z")
    (should (equal (factory-triage-test--patches calls) '(((fldK4bvhlliaw70lo . "To Test"))))))
  (factory-triage-test--with-airtable '((fldK4bvhlliaw70lo . "Verified"))
    (factory--record-state "T1" '(("PR" . "https://github.com/homeroom/api/pull/5")))
    (factory-triage--merged "T1" "https://github.com/homeroom/api/pull/5" "2026-12-17T10:00:00Z")
    (should-not (factory-triage-test--patches calls))))

(ert-deftest factory-triage-test-artifacts-list-and-column ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "Crash" "boom")) t)
    (let* ((factory-artifact-roots (list home))
           (video (expand-file-name "a.mp4" home)))
      (with-temp-file video)
      (factory--record-artifacts "T1" nil (factory--agent-artifacts
                                           (format "* Artifacts\n- [[file:%s][Run]] [[https://www.loom.com/share/ab][Loom]]\n- [[file:%s/b.png][Shot]]\n" video home)))
      (should (equal (factory-triage--get "T1" :artifacts) "▶1 □1 L1"))
      (make-directory (expand-file-name "T1" factory-root) t)
      (cl-letf (((symbol-function 'pop-to-buffer-same-window) #'ignore))
        (factory-artifacts (expand-file-name "T1" factory-root)))
      (with-current-buffer "*factory artifacts T1*"
        (should (string-match-p "Run +Loom" (buffer-string)))
        (should (string-match-p "b.png  (missing)" (buffer-string)))
        (goto-char (point-min))
        (search-forward "Run")
        (should (equal (car (vtable-current-object)) video))
        (factory-triage-artifact-copy)
        (should (equal (car kill-ring) "https://www.loom.com/share/ab"))
        (should (eq (key-binding (kbd "L")) 'factory-triage-artifact-loom))
        (kill-buffer)))))

(ert-deftest factory-triage-test-views-are-merged-without-dupes ()
  (factory-triage-test--with-db
    (let ((factory-triage-views '("viwA" "viwB"))
          (pages `((("viwA") ((records ,(factory-triage-test--record "T1" "A" "") ,(factory-triage-test--record "T2" "B" ""))))
                   (("viwB") ((records ,(factory-triage-test--record "T2" "B" "") ,(factory-triage-test--record "T3" "C" "")))))))
      (cl-letf (((symbol-function 'factory-triage--get-page)
                 (lambda (params) (cadr (assoc (cdr (assoc "view" params)) pages)))))
        (let ((records (factory-triage--fetch)))
          (should (equal (mapcar (lambda (r) (alist-get 'id r)) records) '("recT1" "recT2" "recT3")))
          (factory-triage--merge records t)))
      (should (equal (mapcar (lambda (tk) (plist-get tk :id)) (factory-triage--select "WHERE in_view ORDER BY id"))
                     '("T1" "T2" "T3"))))))

(ert-deftest factory-triage-test-times-sort-within-a-day ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "Morning" "" "2026-12-18T12:00:00.000Z")
                                 (factory-triage-test--record "T2" "Evening" "" "2026-12-18T21:41:47.000Z"))
                           t)
    (let ((col (nth 2 (factory-triage--columns))))
      (should (equal (plist-get col :name) "Filed"))
      (should (string-lessp (funcall (plist-get col :getter) (factory-triage--ticket "T1") nil)
                            (funcall (plist-get col :getter) (factory-triage--ticket "T2") nil)))
      (let ((process-environment (cons "TZ=UTC" process-environment)))
        (set-time-zone-rule "UTC")
        (should (equal (funcall (plist-get col :formatter) "2026-12-18T21:41:47.000Z") "26-12-18 21:41"))
        (set-time-zone-rule nil)))))

;;; factory-triage-tests.el ends here
