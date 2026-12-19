;;; factory-taxy-tests.el --- Tests for factory-taxy.el  -*- lexical-binding: t; -*-

;; Load after factory-triage-tests.el, whose helpers these use.

(require 'ert)
(require 'factory-taxy)

(defun factory-taxy-test--fill ()
  "T1 graded P2, T2 ungraded, T3 parked, T4 in a workspace, T5 drafted."
  (factory-triage--merge (mapcar (lambda (id) (factory-triage-test--record id id ""))
                                 '("T1" "T2" "T3" "T4" "T5"))
                         t)
  (factory-triage--add-grade "T1" '(:priority 2 :drive "high" :action "deep"))
  (factory-triage--add-grade "T3" '(:priority 1 :action "deep"))
  (factory-triage--override "T3" (quote action) "park")
  (factory--record-state "T4" '(("WORKSPACE" . "~/Projects/api_t4") ("BOOKMARK" . "t4-fix")))
  (make-directory (expand-file-name "T5" factory-root) t)
  (factory--write-cipher (expand-file-name "T5/brief-draft.org.gpg" factory-root) "x"))

(defun factory-taxy-test--shape (taxy)
  "TAXY as (KEY IDS SUBGROUPS...), the way the buffer reads top to bottom."
  (mapcar (lambda (tx)
            `(,(taxy-key tx) ,(mapcar (lambda (tk) (plist-get tk :id)) (taxy-items tx))
              ,@(factory-taxy-test--shape tx)))
          (taxy-taxys taxy)))

(ert-deftest factory-taxy-test-groups-by-stage-then-group ()
  (factory-triage-test--with-db
    (factory-taxy-test--fill)
    (with-temp-buffer
      (should (equal (factory-taxy-test--shape (factory-taxy--taxy (factory-triage--visible)))
                     '((working nil ("No Airtable state" ("T4")))
                       (brief nil ("draft" ("T5")))
                       (graded nil ("P2" ("T1")))
                       (ungraded ("T2")))))
      (setq factory-triage--show-hidden t)
      (should (equal (car (last (factory-taxy-test--shape (factory-taxy--taxy (factory-triage--visible)))))
                     '(hidden nil ("parked" ("T3"))))))))

(ert-deftest factory-taxy-test-rows-work-with-triage-commands ()
  (factory-triage-test--with-db
    (factory-taxy-test--fill)
    (with-temp-buffer
      (factory-taxy-mode)
      (factory-taxy--render)
      (should (factory-triage--goto-ticket "T1"))
      (should (equal (factory-triage--id) "T1"))
      ;; Stage columns: graded rows show grades, ungraded ones dates.
      (should (string-match-p "T1 +2 +high" (thing-at-point 'line)))
      (factory-triage--goto-ticket "T2")
      (should (string-match-p (concat "T2 +" (factory-triage--time "2026-01-01T00:00:00.000Z")) (thing-at-point 'line)))
      ;; Ungraded rows keep every triage column, header included.
      (should (string-match-p (concat "T2 +" (regexp-quote (factory-triage--time "2026-01-01T00:00:00.000Z"))
                                      " +\\? +\\? +\\? +\\? +ungraded")
                              (thing-at-point 'line)))
      (save-excursion
        (re-search-backward "^Ungraded")
        (forward-line 1)
        (should (string-match-p "Ticket +Filed +Updated +Pri +Drive +Risk +Reward +Says +Status +State +PR +Art +Bookmark +Title"
                                (thing-at-point 'line))))
      (factory-taxy-mark)
      (factory-triage--goto-ticket "T2")
      (should (string-prefix-p "D" (thing-at-point 'line)))
      (should (equal factory-triage--marks '("T2")))
      ;; Nothing on a row or a heading may claim SPC: it belongs to the leader.
      (dolist (pos (list (point) (progn (goto-char (point-min)) (re-search-forward "^Graded") (point))))
        (let ((map (get-char-property pos 'keymap)))
          (should-not (and map (lookup-key map " "))))))))

(ert-deftest factory-taxy-test-menu-matches-keys ()
  (factory-triage-test--menu-matches-map 'factory-taxy-dispatch factory-taxy-mode-map)
  (should (eq (lookup-key factory-taxy-mode-map "?") 'factory-taxy-dispatch)))

;;;; A ticket's lines

(defconst factory-taxy-test--agent
  "* State
:PROPERTIES:
:WORKSPACE: x
:END:
* DECIDE Pick a parser [[elisp:(delete-file \"x\")][click]]
:PROPERTIES:
:ID: ab-1
:END:
Which one?
* REVIEW Check the diff
:PROPERTIES:
:ID: ab-2
:END:
* FYI Done with the tests
:PROPERTIES:
:ID: ab-3
:END:
")

(defmacro factory-taxy-test--with-everything (&rest body)
  "T4 with a waiting item, signed brief, grades, workspace, session, PR and
artifact; gpg, jj and gh stubbed.  DECRYPTS counts gpg calls."
  (declare (indent 0))
  `(factory-triage-test--with-db
     (let* ((ws (file-name-as-directory (expand-file-name "ws/api_t4" home)))
            (factory-workspace-roots (list home))
            (factory-taxy--decrypted (make-hash-table :test #'equal))
            (factory-taxy--live (make-hash-table :test #'equal))
            (decrypts 0)
            (dir (expand-file-name "T4" factory-root)))
       (make-directory (expand-file-name ".jj" ws) t)
       (factory-taxy-test--fill)
       (make-directory dir t)
       (dolist (f '("agent.org.gpg" "daniel.org.gpg" "brief.org.gpg"))
         (factory--write-cipher (expand-file-name f dir) "x"))
       (factory--record-state "T4" `(("WORKSPACE" . ,ws) ("BOOKMARK" . "t4-fix")
                                     ("PR" . "https://github.com/homeroom/api/pull/7")))
       (factory-triage--add-grade "T4" '(:priority 1 :drive "high" :risk "low" :action "deep" :reason "Clear bug"))
       (factory--save-session "T4" '(:id "s-1" :name "T4 factory ticket" :buffer "no such buffer"
                                     :started "2026-12-18T10:00:00-0300"))
       (sqlite-execute (factory--db) "INSERT INTO artifacts (ticket, path, loom, label, kind, first_seen) VALUES ('T4', ?, 'https://www.loom.com/share/ab', 'Demo', 'video', '2026-12-18')"
                       (list (expand-file-name "demo.mp4" home)))
       (cl-letf (((symbol-function 'factory--decrypt-file)
                  (lambda (file)
                    (cl-incf decrypts)
                    (pcase (file-name-nondirectory file)
                      ("agent.org.gpg" (cons factory-taxy-test--agent nil))
                      ("daniel.org.gpg" (cons "#+SEQ: 1\n* Re ab-2\nLooks fine\n" t))
                      ("brief.org.gpg" (cons "#+TITLE: T4\n* Goal\n# yours\n\nFix the parser.\nMore.\n" t)))))
                 ((symbol-function 'make-process) (lambda (&rest _) (error "no processes in tests"))))
         ,@body))))

(defun factory-taxy-test--expand (id)
  (factory-triage--goto-ticket id)
  (magit-section-show (magit-current-section)))

(defun factory-taxy-test--lines ()
  "Each line of the buffer from point on, as (SECTION-TYPE . TEXT)."
  (let (lines)
    (while (not (eobp))
      (unless (eq (oref (magit-current-section) type) 'factory-taxy-kind)
        (push (cons (oref (magit-current-section) type)
                    (buffer-substring-no-properties (line-beginning-position) (line-end-position)))
              lines))
      (forward-line 1))
    (nreverse lines)))

(defun factory-taxy-test--goto (type)
  (goto-char (point-min))
  (while (not (eq (oref (magit-current-section) type) type))
    (forward-line 1)))

(ert-deftest factory-taxy-test-ticket-opens-into-its-lines ()
  (factory-taxy-test--with-everything
    (with-temp-buffer
      (factory-taxy-mode)
      (factory-taxy--render)
      (factory-triage--goto-ticket "T4")
      ;; One item waits: ab-2 is answered and FYI never waits.
      (should (string-match-p "T4 !1 " (thing-at-point 'line)))
      ;; Collapsed: nothing below the ticket yet.
      (should (eq (oref (magit-current-section) type) 'factory-taxy-ticket))
      (should (oref (magit-current-section) hidden))
      (factory-taxy-test--expand "T4")
      (forward-line 1)
      (let ((lines (factory-taxy-test--lines)))
        (should (equal (mapcar #'car (seq-take lines 9))
                       '(factory-taxy-waiting factory-taxy-brief factory-taxy-airtable factory-taxy-grades
                         factory-taxy-workspace factory-taxy-session factory-taxy-pr factory-taxy-artifact
                         factory-taxy-agent)))
        (pcase-dolist (`(,type . ,re)
                       `((factory-taxy-waiting . "^ +DECIDE ab-1  Pick a parser \\[\\[elisp:")
                         (factory-taxy-brief . "^ +signed · Goal: Fix the parser\\.$")
                         (factory-taxy-airtable . ,(concat "^ +no state · owner none · filed " (factory-triage--time "2026-01-01T00:00:00.000Z")))
                         (factory-taxy-grades . "^ +P1 · drive high · risk low · reward \\? · says deep · Clear bug")
                         (factory-taxy-workspace . "^ +.*api_t4/ @t4-fix · jj: … · … ahead")
                         (factory-taxy-session . "^ +work +T4 factory ticket +stopped")
                         (factory-taxy-pr . "^ +homeroom/api#7 · gh …")
                         (factory-taxy-artifact . "^ +video · Demo · 2026-12-18 · Loom · missing")
                         (factory-taxy-agent . "^ +updated 0m ago")))
          (should (string-match-p re (alist-get type lines)))))
      ;; Agent links stay text: no button, no keymap, nothing to follow.
      (factory-taxy-test--goto 'factory-taxy-waiting)
      (should-not (button-at (+ (point) 40)))
      (should-not (get-char-property (+ (point) 40) 'follow-link)))))

(ert-deftest factory-taxy-test-gpg-runs-once-per-file-change ()
  (factory-taxy-test--with-everything
    (with-temp-buffer
      (factory-taxy-mode)
      (factory-taxy--render)
      (factory-taxy-test--expand "T4")
      (let ((first decrypts))
        (should (= first 3))
        (factory-taxy--render)
        (should (= decrypts first))
        (set-file-times (expand-file-name "agent.org.gpg" dir) (time-add nil 5))
        (factory-taxy--render)
        (should (= decrypts (1+ first)))))))

(ert-deftest factory-taxy-test-redraw-keeps-folds-and-point ()
  (factory-taxy-test--with-everything
    (with-temp-buffer
      (factory-taxy-mode)
      (factory-taxy--render)
      (factory-taxy-test--expand "T4")
      (factory-taxy-test--goto 'factory-taxy-pr)
      (factory-taxy--render)
      (should (eq (oref (magit-current-section) type) 'factory-taxy-pr))
      (factory-triage--goto-ticket "T4")
      (should-not (oref (magit-current-section) hidden)))))

(ert-deftest factory-taxy-test-agent-line-warns-when-work-goes-quiet ()
  (factory-taxy-test--with-everything
    (set-file-times (expand-file-name "agent.org.gpg" dir) (time-subtract nil (* 30 3600)))
    (let ((line (nth 2 (car (last (factory-taxy--children (factory-triage--ticket "T4")))))))
      (should (string-match-p "updated 1d ago" line))
      (should (eq (get-text-property (string-search "1d" line) 'face line) 'warning)))
    (let* ((factory-taxy-stale-hours 48)
           (line (nth 2 (car (last (factory-taxy--children (factory-triage--ticket "T4")))))))
      (should-not (text-property-any 0 (length line) 'face 'warning line)))
    ;; No work session: quiet is fine.
    (sqlite-execute (factory--db) "DELETE FROM sessions")
    (let ((line (nth 2 (car (last (factory-taxy--children (factory-triage--ticket "T4")))))))
      (should-not (text-property-any 0 (length line) 'face 'warning line)))))

;;;; Commands on each line

(ert-deftest factory-taxy-test-ret-o-d-act-on-the-line ()
  (factory-taxy-test--with-everything
    (with-temp-buffer
      (factory-taxy-mode)
      (factory-taxy--render)
      (factory-taxy-test--expand "T4")
      (let (calls)
        (cl-letf (((symbol-function 'factory-thread) (lambda (d) (push (list 'thread d) calls)))
                  ((symbol-function 'factory-triage-brief) (lambda () (push 'brief calls)))
                  ((symbol-function 'factory-triage-browse) (lambda () (push 'airtable calls)))
                  ((symbol-function 'factory-triage-reasons) (lambda () (push 'reasons calls)))
                  ((symbol-function 'factory-open-workspace) (lambda (d) (push (list 'majutsu d) calls)))
                  ((symbol-function 'factory--open-session) (lambda (_ s) (push (list 'session (plist-get s :id)) calls) 'buf))
                  ((symbol-function 'factory--show) #'ignore)
                  ((symbol-function 'browse-url) (lambda (u &rest _) (push (list 'browse u) calls)))
                  ((symbol-function 'org-open-file) (lambda (f &rest _) (push (list 'open f) calls)))
                  ((symbol-function 'dired) (lambda (d) (push (list 'dired d) calls)))
                  ((symbol-function 'dired-jump) (lambda (_ f) (push (list 'dired-jump f) calls)))
                  ((symbol-function 'factory-review-draft) (lambda (d) (push (list 'draft d) calls))))
          (write-region "" nil (expand-file-name "demo.mp4" home))
          (dolist (type '(factory-taxy-ticket factory-taxy-waiting factory-taxy-brief factory-taxy-airtable
                          factory-taxy-grades factory-taxy-workspace factory-taxy-session factory-taxy-pr
                          factory-taxy-artifact))
            (factory-taxy-test--goto type)
            (factory-taxy-ret))
          (should (equal (nreverse calls)
                         `((thread ,dir) (thread ,dir) brief airtable reasons (majutsu ,dir) (session "s-1")
                           (browse "https://github.com/homeroom/api/pull/7")
                           (open ,(expand-file-name "demo.mp4" home)))))
          (setq calls nil)
          (dolist (type '(factory-taxy-workspace factory-taxy-artifact factory-taxy-brief))
            (factory-taxy-test--goto type)
            (factory-taxy-d))
          (should (equal (nreverse calls)
                         `((dired ,ws) (dired-jump ,(expand-file-name "demo.mp4" home)) (draft ,dir))))
          ;; o copies a link to the thing at point.
          (pcase-dolist (`(,type . ,link)
                         `((factory-taxy-ticket . ,(format "[[file:%s/][T4 factory]]" (abbreviate-file-name dir)))
                           (factory-taxy-workspace . ,(format "[[majutsu:%s][T4 workspace]]" ws))
                           (factory-taxy-pr . "[[https://github.com/homeroom/api/pull/7][homeroom/api#7]]")
                           (factory-taxy-artifact . ,(format "[[file:%s][Demo]] [[https://www.loom.com/share/ab][Loom]]"
                                                             (abbreviate-file-name (expand-file-name "demo.mp4" home))))))
            (factory-taxy-test--goto type)
            (factory-taxy-org-link)
            (should (equal (car kill-ring) link)))
          (factory-taxy-test--goto 'factory-taxy-session)
          (factory-taxy-org-link)
          (should (string-match-p "\\`\\[\\[claude-session:.*::s-1::T4 factory ticket\\]\\[T4 factory ticket\\]\\]\\'"
                                  (car kill-ring)))
          ;; Ticket keys use the enclosing ticket on every line.
          (factory-taxy-test--goto 'factory-taxy-agent)
          (should (equal (factory-triage--id) "T4"))
          (factory-taxy-test--goto 'factory-taxy-artifact)
          (factory-triage-artifact-copy)
          (should (equal (car kill-ring) "https://www.loom.com/share/ab")))))))

;; RET on a waiting item lands on that item in the thread.
(ert-deftest factory-taxy-test-waiting-item-opens-at-its-heading ()
  (let ((thread (generate-new-buffer " thread")))
    (unwind-protect
        (cl-letf (((symbol-function 'factory-taxy--dir) (lambda () "/x/T4/"))
                  ((symbol-function 'factory-thread)
                   (lambda (_) (set-buffer thread))))
          (with-current-buffer thread
            (org-mode)
            (insert factory-taxy-test--agent))
          (factory-taxy--open-item "ab-2")
          (should (looking-at-p "\\* REVIEW Check the diff")))
      (kill-buffer thread))))

(defun factory-taxy-test--groups-shown ()
  "Descriptions of the `factory-taxy-dispatch' groups whose :if holds here."
  (let (shown)
    (cl-labels ((walk (groups)
                  (dolist (g groups)
                    (when (vectorp g)
                      (let ((plist (aref g (- (length g) 2))))
                        (when (funcall (or (plist-get plist :if) #'always))
                          (when-let* ((d (plist-get plist :description))) (push d shown))
                          (walk (aref g (1- (length g))))))))))
      (let ((layout (get 'factory-taxy-dispatch 'transient--layout)))
        (walk (if (vectorp layout) (aref layout 2) layout))))
    (nreverse shown)))

(ert-deftest factory-taxy-test-menu-follows-the-line ()
  (factory-taxy-test--with-everything
    (with-temp-buffer
      (factory-taxy-mode)
      (factory-taxy--render)
      (factory-taxy-test--expand "T4")
      (pcase-dolist (`(,type . ,group)
                     '((factory-taxy-ticket . "Ticket") (factory-taxy-waiting . "Waiting on you")
                       (factory-taxy-brief . "Brief") (factory-taxy-airtable . "Airtable")
                       (factory-taxy-grades . "Grades") (factory-taxy-workspace . "Workspace")
                       (factory-taxy-session . "Session") (factory-taxy-pr . "Pull request")
                       (factory-taxy-artifact . "Artifact") (factory-taxy-agent . "Ticket")))
        (factory-taxy-test--goto type)
        (should (equal (factory-taxy-test--groups-shown) (list group "This ticket" "Funnel" "View"))))
      (goto-char (point-min))
      (should (equal (factory-taxy-test--groups-shown) '("Funnel" "View"))))))

;;;; Parsers

(ert-deftest factory-taxy-test-jj-parsers ()
  (should (equal (factory-taxy--parse-jj-status "The working copy has no changes.\nWorking copy  (@) : x\n") "clean"))
  (should (equal (factory-taxy--parse-jj-status "Working copy changes:\nM a.rb\nWorking copy  (@) : x\n") "dirty"))
  (should (= (factory-taxy--parse-jj-ahead "kwnymokxxvkn\nqpvuntsmwlqt\n") 2))
  (should (= (factory-taxy--parse-jj-ahead "") 0)))

(ert-deftest factory-taxy-test-gh-parser ()
  (should (equal (factory-taxy--parse-pr "{\"isDraft\":false,\"mergedAt\":\"2026-12-17T17:07:16Z\",\"reviewDecision\":\"APPROVED\",\"state\":\"MERGED\",\"statusCheckRollup\":[]}")
                 "merged · approved"))
  (should (equal (substring-no-properties
                  (factory-taxy--parse-pr "{\"isDraft\":true,\"mergedAt\":null,\"reviewDecision\":\"CHANGES_REQUESTED\",\"state\":\"OPEN\",
\"statusCheckRollup\":[{\"__typename\":\"CheckRun\",\"status\":\"COMPLETED\",\"conclusion\":\"SUCCESS\"},
 {\"__typename\":\"CheckRun\",\"status\":\"IN_PROGRESS\",\"conclusion\":\"\"},
 {\"__typename\":\"StatusContext\",\"state\":\"FAILURE\"},
 {\"__typename\":\"StatusContext\",\"state\":\"SUCCESS\"}]}"))
                 "draft · CI ✗1 …1 ✓2 · changes requested"))
  (should (equal (factory-taxy--parse-pr "{\"isDraft\":false,\"reviewDecision\":\"\",\"state\":\"CLOSED\",\"statusCheckRollup\":[]}")
                 "closed")))

(ert-deftest factory-taxy-test-live-details-cached-then-shown ()
  (let ((factory-taxy--live (make-hash-table :test #'equal))
        (started 0) sentinel)
    (cl-letf (((symbol-function 'make-process)
               (lambda (&rest args)
                 (cl-incf started)
                 (setq sentinel (plist-get args :sentinel))
                 (with-current-buffer (plist-get args :buffer) (insert "a\nb\n"))
                 'proc))
              ((symbol-function 'process-live-p) #'ignore)
              ((symbol-function 'process-exit-status) (lambda (_) 0))
              ((symbol-function 'factory-taxy--redisplay) #'ignore))
      (should-not (factory-taxy--live '(k) "/" '("jj") #'factory-taxy--parse-jj-ahead))
      (should-not (factory-taxy--live '(k) "/" '("jj") #'factory-taxy--parse-jj-ahead))
      (should (= started 1))
      (funcall sentinel 'proc "finished\n")
      (should (= (factory-taxy--live '(k) "/" '("jj") #'factory-taxy--parse-jj-ahead) 2))
      ;; Old answers are asked again on a redraw, and kept meanwhile.
      (setcar (gethash '(k) factory-taxy--live) (time-subtract nil 600))
      (should (= (factory-taxy--live '(k) "/" '("jj") #'factory-taxy--parse-jj-ahead) 2))
      (should (= started 2)))))

;;;; Evil and the Spacemacs leader

(defun factory-taxy-test--keymap-props ()
  "Positions where any keymap or local-map applies, overlays included."
  (seq-filter (lambda (pos) (or (get-char-property pos 'keymap) (get-char-property pos 'local-map)))
              (number-sequence (point-min) (point-max))))

(ert-deftest factory-taxy-test-no-keymaps-in-the-buffer ()
  (factory-taxy-test--with-everything
    (with-temp-buffer
      (factory-taxy-mode)
      (factory-taxy--render)
      (factory-taxy-test--expand "T4")
      (factory-taxy-test--goto 'factory-taxy-agent)
      (should-not (factory-taxy-test--keymap-props))
      ;; No parent of the mode map may bind SPC (special-mode-map scrolls).
      (let ((map (keymap-parent factory-taxy-mode-map)))
        (while map
          (should-not (lookup-key map " "))
          (setq map (keymap-parent map))))
      (should-not (lookup-key factory-taxy-mode-map " ")))))

;; Needs Spacemacs' evil packages; see factory-triage-test-evilified-keys.
(ert-deftest factory-taxy-test-space-reaches-the-leader ()
  (skip-unless (getenv "FACTORY_EVIL_PATH"))
  (defvar dotspacemacs-leader-key "SPC")
  (defvar dotspacemacs-emacs-leader-key "M-m")
  (dolist (dir (split-string (getenv "FACTORY_EVIL_PATH") ":" t))
    (add-to-list 'load-path dir))
  (require 'evil)
  (require 'evil-evilified-state)
  (evil-mode 1)
  (factory-taxy-test--with-everything
    (with-temp-buffer
      (factory-taxy-mode)
      (should (eq evil-state 'evilified))
      (factory-taxy--render)
      (factory-taxy-test--expand "T4")
      (let ((off-ticket (progn (goto-char (point-min)) (key-binding " ")))
            (seen 0))
        (factory-triage--goto-ticket "T4")
        (while (factory-taxy--in-ticket-p)
          (let ((spc (key-binding " ")))
            (should (equal spc off-ticket))
            (should-not (and (symbolp spc) spc
                             (string-match-p "\\`\\(factory\\|magit\\)-\\|scroll" (symbol-name spc)))))
          (should (eq (key-binding "?") 'factory-taxy-dispatch))
          (should (eq (key-binding (kbd "RET")) 'factory-taxy-ret))
          (should (eq (key-binding "j") 'evil-next-visual-line))
          (setq seen (1+ seen))
          (forward-line 1))
        (should (>= seen 10))
        (should (eq (key-binding "gr") 'revert-buffer))))))

(ert-deftest factory-taxy-test-ticket-lines-sit-under-kind-headings ()
  (factory-taxy-test--with-everything
    (with-temp-buffer
      (factory-taxy-mode)
      (factory-taxy--render)
      (factory-taxy-test--expand "T4")
      (let (headings)
        (save-excursion
          (while (not (eobp))
            (let ((section (magit-current-section)))
              (when (and (eq (oref section type) 'factory-taxy-kind)
                         (= (line-beginning-position) (oref section start)))
                (push (list (string-trim (buffer-substring-no-properties (line-beginning-position) (line-end-position)))
                            (oref section hidden))
                      headings)))
            (forward-line 1)))
        (should (equal (nreverse headings)
                       '(("Inbox (1)" nil) ("Brief (1)" t) ("Airtable (1)" t) ("Grades (1)" t) ("Workspaces (1)" t)
                         ("Sessions (1)" t) ("Pull requests (1)" t) ("Artifacts (1)" t) ("Agent (1)" t)))))
      ;; RET on a heading folds it; ticket keys still find the ticket there.
      (factory-taxy-test--goto 'factory-taxy-kind)
      (should (equal (factory-triage--id) "T4"))
      (factory-taxy-ret)
      (should (oref (magit-current-section) hidden)))))

(defun factory-taxy-test--order ()
  "Ticket IDs in buffer order, once each."
  (let (ids)
    (save-excursion
      (goto-char (point-min))
      (while (not (eobp))
        (when-let* ((id (plist-get (get-text-property (point) 'vtable-object) :id)))
          (unless (member id ids) (push id ids)))
        (forward-line 1)))
    (nreverse ids)))

(ert-deftest factory-taxy-test-sort-and-filter ()
  (factory-triage-test--with-db
    (factory-triage--merge (list (factory-triage-test--record "T1" "Refund crash" "" "2026-12-01T12:00:00.000Z")
                                 (factory-triage-test--record "T2" "Slow page" "" "2026-12-10T12:00:00.000Z")
                                 (factory-triage-test--record "T3" "Refund rounding" "" "2026-12-17T12:00:00.000Z"))
                           t)
    (with-temp-buffer
      (factory-taxy-mode)
      (factory-taxy--render)
      (factory-taxy-sort "Filed")
      (should (equal (factory-taxy-test--order) '("T3" "T2" "T1")))
      (should (string-match-p "sorted by Filed ↓" (buffer-string)))
      (factory-taxy-sort "Filed")
      (should (equal (factory-taxy-test--order) '("T1" "T2" "T3")))
      (factory-taxy-filter-text "REFUND")
      (should (equal (factory-taxy-test--order) '("T1" "T3")))
      (factory-taxy-filter-pop)
      (factory-taxy-filter-field "Title" "slow")
      (should (equal (factory-taxy-test--order) '("T2")))
      (factory-taxy-filter-clear)
      (should (equal (length (factory-taxy-test--order)) 3))
      (should-not (string-match-p "sorted by" (buffer-string)))
      ;; A window of days, the last one in full: Dec 5 through Dec 17.
      (cl-letf (((symbol-function 'read-string)
                 (let ((answers (list "2026-12-05" "2026-12-17")))
                   (lambda (&rest _) (pop answers)))))
        (factory-taxy-filter-filed))
      (should (equal (factory-taxy-test--order) '("T3" "T2")))
      (should (string-match-p "filed .*…" (buffer-string)))
      (factory-taxy-filter-clear)
      (should (eq (key-binding "S") 'factory-taxy-view)))))
