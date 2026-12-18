;;; factory.el --- Agent task threads with signed replies  -*- lexical-binding: t; -*-

;;; Commentary:
;; Each task lives in `factory-root'/<ticket>/:
;;   brief.org.gpg   you:   Goal / Constraints / Material
;;   agent.org.gpg   agent: its items, each with an :ID:
;;   daniel.org.gpg  you:   replies, one "* Re <id>" section per item
;; Every file is encrypted to `factory-my-key' and `factory-agent-key'.
;; brief and daniel are also signed with `factory-my-key', so the agent can
;; tell your words from anything else on disk.
;;
;; `factory-thread' joins agent.org.gpg and daniel.org.gpg in one Org
;; buffer.  Agent text is read-only; the "Reply to <id>" sections are yours
;; to edit, and saving re-signs daniel.org.gpg.  Nothing from the agent's
;; file is ever copied into yours.
;;
;; `factory-inbox' lists tickets with items still waiting on you.
;; `factory-start-agent' starts a ticket's session through
;; `factory-start-function', the one place a new harness plugs in.

;;; Code:

(require 'cl-lib)
(require 'epg)
(require 'filenotify)
(require 'org)
(require 'org-id)
(require 'sqlite)
(require 'seq)
(require 'subr-x)
(require 'tabulated-list)
(require 'transient)

(defgroup factory nil "Agent task threads with signed replies." :group 'tools)

(defcustom factory-root "~/Projects/factory/"
  "Directory holding one subdirectory per ticket."
  :type 'directory)

(defcustom factory-my-key "F5622A6E32E417884B10FD7AD352CCF6E07DECF9"
  "Fingerprint of the key that signs your files."
  :type 'string)

(defcustom factory-agent-key "factory-agent@localhost"
  "The agent's key; every file is also encrypted to it."
  :type 'string)

(defcustom factory-seq-file (locate-user-emacs-file "factory-seq.eld")
  "Last #+SEQ written per ticket.
Kept outside `factory-root' so an agent can't roll it back along with
an older copy of your file."
  :type 'file)

(defcustom factory-notify-function #'factory-notify-claude-code
  "Called with the ticket directory after you save replies.
It only tells the agent to read its inbox; the reply text never goes
through it, so swapping harnesses means swapping this function."
  :type 'function)

(defcustom factory-start-function #'factory-start-claude-code
  "Called with a ticket directory, a session name, the first prompt and a
session ID (a UUID, or nil when nobody needs to resume it).  Starts an
agent session under that ID, sends it the prompt and returns its buffer.
Supporting another harness means writing another one of these, plus
`factory-resume-function'."
  :type 'function)

(defcustom factory-resume-function #'factory-resume-claude-code
  "Called with a ticket directory, a session name and a session ID.
Reopens that session, history included, and returns its buffer."
  :type 'function)

(defcustom factory-session-link-format "claude-session:%s::%s::%s"
  "Org link to a session, from the session directory, ID and name.
The default is claude-code-org.el's resumable link."
  :type 'string)

(defcustom factory-pr-owners '("homeroom")
  "GitHub owners whose pull request URLs an agent may record in :PR:."
  :type '(repeat string))

(defcustom factory-db (locate-user-emacs-file "factory.sqlite")
  "SQLite file with the factory's long-lived state: each ticket's agent
session and workspace, and factory-triage's tickets and grades."
  :type 'file)

(defcustom factory-session-directory "~/Projects/"
  "Where agent sessions run, so they pick up that folder's CLAUDE.md and memory."
  :type 'directory)

(defcustom factory-artifact-roots '("~/Movies/aside-tests/")
  "Folders an agent's screenshots and videos may live in, besides its
workspace.  Files listed anywhere else are left out."
  :type '(repeat directory) :group 'factory)

(defcustom factory-workspace-roots '("~/Projects/")
  "Agent workspaces must sit under one of these to be opened.
The path comes from the agent's file, so it isn't trusted on its own."
  :type '(repeat directory))


(defvar factory-header-functions nil
  "Called with a ticket name; strings they return join the thread's header line.")

(defface factory-agent '((t :inherit shadow :extend t))
  "Text written by the agent.")

(defface factory-label '((t :inherit font-lock-comment-face))
  "Headings factory.el adds around your sections.")

(defconst factory--id-re "\\`[a-z]+-[0-9]+\\'"
  "Valid item IDs.  Anything else could smuggle words into your signed file.")

(defconst factory--section-re "^\\* \\(Notes\\|Re \\([a-z]+-[0-9]+\\)\\)[ \t]*$")

(defconst factory--waiting-keywords '("DECIDE" "REVIEW" "BLOCKED"))

;;;; GPG

(defun factory--context ()
  (epg-make-context 'OpenPGP t))

(defun factory--recipients (ctx)
  (mapcar (lambda (name)
            (or (car (epg-list-keys ctx name))
                (user-error "factory: no public key for %s" name)))
          (list factory-my-key factory-agent-key)))

(defun factory--encrypt-file (file plain sign)
  "Write PLAIN to FILE encrypted to both keys, signed by you when SIGN."
  (let ((ctx (factory--context)))
    (when sign
      (setf (epg-context-signers ctx)
            (or (epg-list-keys ctx factory-my-key t)
                (user-error "factory: no secret key for %s" factory-my-key))))
    (factory--write-cipher file (epg-encrypt-string ctx (encode-coding-string plain 'utf-8)
                                                    (factory--recipients ctx) sign))))

(defun factory--write-cipher (file cipher)
  "Write CIPHER to FILE as is.
FILE ends in .gpg, so keep epa-file from encrypting it again."
  (let ((inhibit-file-name-handlers (cons 'epa-file-handler inhibit-file-name-handlers))
        (inhibit-file-name-operation 'write-region)
        (coding-system-for-write 'no-conversion))
    (write-region cipher nil file nil 'silent)))

(defun factory--signed-by-me-p (ctx sigs)
  (let ((mine (mapcar #'epg-sub-key-fingerprint
                      (epg-key-sub-key-list (car (epg-list-keys ctx factory-my-key))))))
    (and sigs
         (seq-every-p (lambda (sig)
                        (and (eq (epg-signature-status sig) 'good)
                             (member (epg-signature-fingerprint sig) mine)))
                      sigs))))

(defun factory--decrypt-file (file)
  "Return (TEXT . SIGNED-BY-ME) for FILE, or nil when FILE doesn't exist."
  (when (file-exists-p file)
    (let* ((ctx (factory--context))
           (plain (epg-decrypt-file ctx (expand-file-name file) nil)))
      (cons (decode-coding-string plain 'utf-8)
            (factory--signed-by-me-p ctx (epg-context-result-for ctx 'verify))))))

;;;; Files

(defun factory--ticket (dir)
  (file-name-nondirectory (directory-file-name dir)))

(defun factory--tickets ()
  (and (file-directory-p factory-root)
       (seq-filter #'file-directory-p
                   (directory-files (expand-file-name factory-root) t "\\`[^.]"))))

(defun factory--clean (s)
  (let ((s (string-trim s "\n+" "[ \t\n]+")))
    (if (string-empty-p s) "" (concat s "\n"))))

(defun factory--parse-mine (text)
  "Return (SEQ . SECTIONS) from your file's TEXT.
SECTIONS maps \"notes\" or an item ID to its body."
  (with-temp-buffer
    (insert text)
    (goto-char (point-min))
    (let ((seq (if (re-search-forward "^#\\+SEQ: \\([0-9]+\\)" nil t)
                   (string-to-number (match-string 1))
                 0))
          sections id start)
      (goto-char (point-min))
      (while (re-search-forward factory--section-re nil t)
        (when id
          (push (cons id (buffer-substring-no-properties start (match-beginning 0))) sections))
        (setq id (or (match-string 2) "notes")
              start (min (1+ (match-end 0)) (point-max))))
      (when id
        (push (cons id (buffer-substring-no-properties start (point-max))) sections))
      (cons seq (mapcar (lambda (s) (cons (car s) (factory--clean (cdr s))))
                        (nreverse sections))))))

(defun factory--serialize-mine (seq sections)
  (concat (format "#+SEQ: %d\n" seq)
          (mapconcat (lambda (s)
                       (format "* %s\n%s"
                               (if (equal (car s) "notes") "Notes" (concat "Re " (car s)))
                               (cdr s)))
                     (seq-remove (lambda (s) (string-empty-p (cdr s))) sections)
                     "")))

(defun factory--defang (text)
  "Comment out Org keywords that load files or set variables."
  (let ((case-fold-search t))
    (replace-regexp-in-string "^\\(#\\+\\(?:SETUPFILE\\|INCLUDE\\|BIND\\|CALL\\):\\)"
                              "# disabled \\1" text t)))

(defun factory--agent-items (text)
  "Split agent TEXT into level-1 subtrees: a list of (ID KEYWORD TEXT).
ID is nil when the subtree has no valid :ID:."
  (with-temp-buffer
    (insert (factory--defang text))
    (goto-char (point-min))
    (let (starts)
      (while (re-search-forward "^\\* " nil t)
        (push (match-beginning 0) starts))
      (setq starts (nreverse starts))
      (delq nil
            (cl-mapcar
             (lambda (beg end)
               (let ((s (buffer-substring-no-properties beg end))
                     (case-fold-search nil))
                 (unless (string-blank-p s)
                   (list (and (string-match "^[ \t]*:ID:[ \t]*\\(\\S-+\\)" s)
                              (let ((id (match-string 1 s)))
                                (and (string-match-p factory--id-re id) id)))
                         (and (string-match "\\`\\* \\([A-Z]+\\) " s) (match-string 1 s))
                         s))))
             (cons (point-min) starts)
             (append starts (list (point-max))))))))

(defun factory--seq-table ()
  (when (file-exists-p factory-seq-file)
    (with-temp-buffer
      (insert-file-contents factory-seq-file)
      (read (current-buffer)))))

(defun factory--stored-seq (dir)
  (or (cdr (assoc (factory--ticket dir) (factory--seq-table))) 0))

(defun factory--store-seq (dir seq)
  (let ((table (assoc-delete-all (factory--ticket dir) (factory--seq-table))))
    (with-temp-file factory-seq-file
      (prin1 (cons (cons (factory--ticket dir) seq) table) (current-buffer)))))

(defun factory--brief-keyword (dir keyword)
  (when-let* ((brief (factory--decrypt-file (expand-file-name "brief.org.gpg" dir)))
              ((cdr brief))
              ((string-match (format "^#\\+%s:[ \t]*\\(.+?\\)[ \t]*$" keyword) (car brief))))
    (match-string 1 (car brief))))

;;;; Database

(defconst factory--schema
  '("CREATE TABLE IF NOT EXISTS sessions (
  id TEXT PRIMARY KEY, session_id TEXT, name TEXT, buffer TEXT, started_at TEXT,
  kind TEXT NOT NULL DEFAULT 'ticket')"
    "CREATE TABLE IF NOT EXISTS session_tickets (
  session_id TEXT NOT NULL, ticket TEXT NOT NULL, PRIMARY KEY (session_id, ticket))"
    "CREATE TABLE IF NOT EXISTS workspaces (
  id TEXT PRIMARY KEY, workspace TEXT, bookmark TEXT, stack TEXT, pr TEXT, updated_at TEXT)"
    "CREATE TABLE IF NOT EXISTS prs (
  ticket TEXT NOT NULL, url TEXT NOT NULL, repo TEXT, number INTEGER,
  first_seen TEXT, last_seen TEXT, PRIMARY KEY (ticket, url))"
    "CREATE TABLE IF NOT EXISTS artifacts (
  ticket TEXT NOT NULL, path TEXT NOT NULL, loom TEXT, label TEXT, kind TEXT,
  first_seen TEXT, last_seen TEXT, PRIMARY KEY (ticket, path))"
    ;; Columns added later, for databases made before them.
    "ALTER TABLE sessions ADD COLUMN kind TEXT NOT NULL DEFAULT 'ticket'"
    "ALTER TABLE workspaces ADD COLUMN pr TEXT"
    "ALTER TABLE prs ADD COLUMN commented_at TEXT"
    "ALTER TABLE prs ADD COLUMN merged_at TEXT")
  "Sessions are what `factory-start-agent' resumes; workspaces mirror each
agent's * State.")

(defvar factory--db-conn nil "(FILE . CONNECTION) for `factory-db'.")

(defvar factory-db-open-functions nil
  "Called with each new connection to `factory-db', after the core tables.")

(defun factory--db-run-schema (db statements)
  "Run STATEMENTS on DB, skipping ALTERs for columns that already exist."
  (dolist (sql statements)
    (condition-case err
        (sqlite-execute db sql)
      (sqlite-error (unless (string-match-p "duplicate column" (format "%S" err))
                      (signal (car err) (cdr err)))))))

(defun factory--db ()
  (let ((file (expand-file-name factory-db)))
    (unless (equal (car factory--db-conn) file)
      (when (cdr factory--db-conn) (sqlite-close (cdr factory--db-conn)))
      (let ((db (sqlite-open file)))
        (factory--db-run-schema db factory--schema)
        (setq factory--db-conn (cons file db))
        (run-hook-with-args 'factory-db-open-functions db)))
    (cdr factory--db-conn)))

(defvar factory-state-recorded-functions nil
  "Called with a ticket ID after its agent's * State is in the database.")

(defun factory--record-state (ticket state)
  "Keep TICKET's workspace, bookmark, stack and PR from its agent's * State.
`updated_at' moves only when one of them changes."
  (when (string-match-p "\\`[A-Za-z0-9_-]+\\'" ticket)
    (let ((get (lambda (key) (alist-get key state nil nil #'equal))))
      (sqlite-execute
       (factory--db)
       "INSERT INTO workspaces (id, workspace, bookmark, stack, pr, updated_at) VALUES (?, ?, ?, ?, ?, ?)
ON CONFLICT (id) DO UPDATE SET
  workspace = excluded.workspace, bookmark = excluded.bookmark, stack = excluded.stack,
  pr = excluded.pr, updated_at = excluded.updated_at
WHERE workspace IS NOT excluded.workspace OR bookmark IS NOT excluded.bookmark
   OR stack IS NOT excluded.stack OR pr IS NOT excluded.pr"
       (list ticket (funcall get "WORKSPACE") (funcall get "BOOKMARK") (funcall get "STACK")
             (funcall get "PR") (format-time-string "%FT%T%z")))
      ;; PRs are kept even if they later drop out of * State.
      (dolist (pr (factory--pr-urls (funcall get "PR")))
        (sqlite-execute
         (factory--db)
         "INSERT INTO prs (ticket, url, repo, number, first_seen, last_seen) VALUES (?, ?, ?, ?, ?, ?)
ON CONFLICT (ticket, url) DO UPDATE SET last_seen = excluded.last_seen"
         (list ticket (nth 0 pr) (nth 1 pr) (nth 2 pr)
               (format-time-string "%FT%T%z") (format-time-string "%FT%T%z"))))
      (run-hook-with-args 'factory-state-recorded-functions ticket))))

(defun factory--pr-urls (text)
  "Pull request URLs in TEXT (an agent's :PR:), as (URL REPO NUMBER).
Only github.com PRs owned by `factory-pr-owners'; anything else is dropped."
  (delq nil
        (mapcar (lambda (word)
                  (when (and (string-match "\\`https://github\\.com/\\([A-Za-z0-9_.-]+\\)/\\([A-Za-z0-9_.-]+\\)/pull/\\([0-9]+\\)/?\\'" word)
                             (member (match-string 1 word) factory-pr-owners))
                    (list (format "https://github.com/%s/%s/pull/%s"
                                  (match-string 1 word) (match-string 2 word) (match-string 3 word))
                          (format "%s/%s" (match-string 1 word) (match-string 2 word))
                          (string-to-number (match-string 3 word)))))
                (split-string (or text "") "[ ,\t]+" t))))

(defconst factory--artifact-kinds
  '(("mp4" . "video") ("mov" . "video") ("webm" . "video") ("mkv" . "video")
    ("png" . "image") ("jpg" . "image") ("jpeg" . "image") ("gif" . "image") ("webp" . "image")))

(defconst factory--loom-re "\\`https://\\(?:www\\.\\)?loom\\.com/share/[A-Za-z0-9]+\\'")

(defun factory--agent-artifacts (text)
  "Items under TEXT's \"* Artifacts\" heading, as (FILE LOOM LABEL LINE):
the item's first file: link, its description, and its first Loom link."
  (with-temp-buffer
    (insert text)
    (goto-char (point-min))
    (let (items)
      (when (re-search-forward "^\\* Artifacts[ \t]*$" nil t)
        (let ((end (save-excursion (if (re-search-forward "^\\* " nil t) (match-beginning 0) (point-max)))))
          (while (re-search-forward "^[ \t]*[-+] \\(.*\\)$" end t)
            (let ((line (match-string 1)) (start 0) file loom label)
              (while (string-match "\\[\\[\\([^]]+\\)\\]\\(?:\\[\\([^]]*\\)\\]\\)?\\]" line start)
                (let ((target (match-string 1 line)) (desc (match-string 2 line)))
                  (setq start (match-end 0))
                  (cond ((and (not file) (string-prefix-p "file:" target))
                         (setq file (substring target 5) label desc))
                        ((and (not loom) (string-prefix-p "https://" target))
                         (setq loom target)))))
              (push (list file loom (or label (and file (file-name-nondirectory file))) line) items)))))
      (nreverse items))))

(defun factory--record-artifacts (ticket workspace items)
  "Keep ITEMS (see `factory--agent-artifacts') of TICKET; return the lines
left out.  Each needs a local screenshot or video under
`factory-artifact-roots' or WORKSPACE; a Loom link alone isn't enough."
  (let ((now (format-time-string "%FT%T%z"))
        (roots (append (mapcar #'expand-file-name factory-artifact-roots) (and workspace (list workspace))))
        skipped)
    (pcase-dolist (`(,file ,loom ,label ,line) items)
      (let* ((path (and file (expand-file-name file)))
             (kind (and path (cdr (assoc (downcase (or (file-name-extension path) "")) factory--artifact-kinds))))
             (loom-ok (and loom (string-match-p factory--loom-re loom))))
        ;; Truenames, so a symlink can't lead outside; the file may be gone already.
        (cond ((not (and kind (seq-some (lambda (root)
                                          (string-prefix-p (file-name-as-directory (file-truename root))
                                                           (file-truename path)))
                                        roots)))
               (push line skipped))
              (t (when (and loom (not loom-ok)) (push (concat "Loom link dropped: " line) skipped))
                 (sqlite-execute
                  (factory--db)
                  "INSERT INTO artifacts (ticket, path, loom, label, kind, first_seen, last_seen) VALUES (?, ?, ?, ?, ?, ?, ?)
ON CONFLICT (ticket, path) DO UPDATE SET
  loom = coalesce(excluded.loom, artifacts.loom), label = excluded.label, last_seen = excluded.last_seen"
                  (list ticket path (and loom-ok loom) label kind now now))))))
    (nreverse skipped)))

(defun factory--ticket-artifacts (ticket)
  "TICKET's artifacts, oldest first, as (PATH LOOM LABEL KIND FIRST-SEEN)."
  (sqlite-select (factory--db) "SELECT path, loom, label, kind, first_seen FROM artifacts WHERE ticket = ? ORDER BY first_seen, path"
                 (list ticket)))

(defun factory--ticket-prs (ticket)
  "TICKET's recorded PRs, oldest first, as (URL REPO NUMBER)."
  (sqlite-select (factory--db) "SELECT url, repo, number FROM prs WHERE ticket = ? ORDER BY first_seen, number"
                 (list ticket)))

;;;; Agent state

(defvar factory--sessions)
(defvar factory--agent-states (make-hash-table :test #'equal)
  "Ticket -> last * State seen in its agent.org.gpg.")

(defvar factory--artifact-skips (make-hash-table :test #'equal)
  "Ticket -> * Artifacts lines its last agent.org.gpg had that were left out.")

(defun factory--agent-state (text)
  "The property drawer of TEXT's \"* State\" heading, as an alist."
  (with-temp-buffer
    (insert text)
    (goto-char (point-min))
    (let (state)
      (when (re-search-forward "^\\* State[ \t]*$" nil t)
        (forward-line 1)
        (when (looking-at "[ \t]*:PROPERTIES:")
          (forward-line 1)
          (while (looking-at "[ \t]*:\\([A-Za-z_]+\\):[ \t]*\\(.*?\\)[ \t]*$")
            (unless (or (equal (match-string 1) "END") (string-empty-p (match-string 2)))
              (push (cons (upcase (match-string 1)) (match-string 2)) state))
            (forward-line 1))))
      (nreverse state))))

(defun factory--note-agent-text (dir text)
  "Pass DIR's agent * State on; offer Tasks links when its workspace first shows."
  (let* ((ticket (factory--ticket dir))
         (state (factory--agent-state text))
         (old (gethash ticket factory--agent-states)))
    (puthash ticket state factory--agent-states)
    (factory--record-state ticket state)
    (when (string-match-p "\\`[A-Za-z0-9_-]+\\'" ticket)
      (puthash ticket (factory--record-artifacts ticket (factory--workspace state) (factory--agent-artifacts text))
               factory--artifact-skips))
    ;; Links only for sessions started here, not every ticket on refresh.
    (when-let* (((buffer-live-p (gethash ticket factory--sessions)))
                ((not (equal (alist-get "WORKSPACE" old nil nil #'equal)
                             (alist-get "WORKSPACE" state nil nil #'equal))))
                (ws (factory--workspace state)))
      (push (list (concat "majutsu:" ws) (concat ticket " workspace")) org-stored-links)
      (when-let* ((bm (alist-get "BOOKMARK" state nil nil #'equal)))
        (push (list (format "majutsu-bookmark:%s::%s" ws bm) (concat ticket " " bm)) org-stored-links)))))

(defun factory--workspace (state)
  "STATE's workspace as a directory, or nil unless it's a jj workspace
under `factory-workspace-roots'."
  (when-let* ((raw (alist-get "WORKSPACE" state nil nil #'equal))
              (dir (file-name-as-directory (expand-file-name raw))))
    (and (file-directory-p (expand-file-name ".jj" dir))
         (seq-some (lambda (root) (file-in-directory-p dir (expand-file-name root)))
                   factory-workspace-roots)
         dir)))

(defun factory-open-pr (dir)
  "Open DIR's pull request in the browser, asking which when there are several."
  (interactive (list (factory--read-ticket)))
  (when-let* ((agent (factory--decrypt-file (expand-file-name "agent.org.gpg" dir))))
    (factory--note-agent-text dir (car agent)))
  (let ((prs (factory--ticket-prs (factory--ticket dir))))
    (pcase prs
      ('() (user-error "factory: %s has no PR recorded yet" (factory--ticket dir)))
      (`(,pr) (browse-url (car pr)))
      (_ (let ((choices (mapcar (lambda (pr) (cons (format "%s#%s" (nth 1 pr) (nth 2 pr)) (car pr))) prs)))
           (browse-url (cdr (assoc (completing-read "PR: " choices nil t) choices))))))))

(defun factory-open-workspace (dir)
  "Open the jj workspace DIR's agent works in, in majutsu."
  (interactive (list (factory--read-ticket)))
  (let* ((agent (factory--decrypt-file (expand-file-name "agent.org.gpg" dir)))
         (state (progn (when agent (factory--note-agent-text dir (car agent)))
                       (gethash (factory--ticket dir) factory--agent-states)))
         (raw (alist-get "WORKSPACE" state nil nil #'equal)))
    (cond ((null raw) (user-error "factory: %s has no workspace yet" (factory--ticket dir)))
          ((factory--workspace state)
           (if (fboundp 'majutsu-log)
               (majutsu-log (factory--workspace state))
             (dired (factory--workspace state))))
          (t (user-error "factory: not opening %s: not a jj workspace under %s"
                         raw (string-join factory-workspace-roots ", "))))))

;;;; Thread view

(defvar-local factory--dir nil)
(defvar-local factory--seq 0)
(defvar-local factory--status "")
(defvar-local factory--agent-changed nil)
(defvar-local factory--watch nil)
(defvar-local factory--timer nil)
(dolist (var '(factory--dir factory--seq factory--status factory--agent-changed
               factory--watch factory--timer))
  (put var 'permanent-local t))

(defun factory--protect (start end props)
  (add-text-properties start end (append '(read-only "Not yours to edit"
                                           front-sticky (read-only))
                                         props)))

(defun factory--insert-agent (text)
  (let ((start (point)))
    (insert text)
    (unless (bolp) (insert "\n"))
    (factory--protect start (point) nil)
    (overlay-put (make-overlay start (point)) 'face 'factory-agent)))

(defun factory--insert-label (text)
  (let ((start (point)))
    (insert (propertize text 'face 'factory-label))
    ;; Text typed right after a label belongs to the slot below it.
    (factory--protect start (point) '(rear-nonsticky t))))

(defvar factory--pending-slots nil
  "Slots inserted by `factory--render', as (ID START . END).")

(defun factory--insert-slot (id mine)
  (let ((start (point)))
    (insert (or (cdr (assoc id mine)) ""))
    (unless (and (> (point) start) (bolp)) (insert "\n"))
    ;; Overlays come after rendering, or the rear-advance below would
    ;; swallow the agent text inserted next.
    (push (cons id (cons start (point-marker))) factory--pending-slots)))

(defun factory--slots ()
  (sort (seq-filter (lambda (ov) (overlay-get ov 'factory-re))
                    (overlays-in (point-min) (point-max)))
        (lambda (a b) (< (overlay-start a) (overlay-start b)))))

(defun factory--slot-texts ()
  (mapcar (lambda (ov)
            (cons (overlay-get ov 'factory-re)
                  (factory--clean (buffer-substring-no-properties
                                   (overlay-start ov) (overlay-end ov)))))
          (factory--slots)))

(defun factory--render (agent-text mine untrusted)
  "Fill the buffer: agent items read-only, your slots editable.
MINE maps IDs to your text.  UNTRUSTED is your file's text when it
isn't signed by you; it's shown read-only and dropped on save."
  (let ((inhibit-read-only t)
        (seen (list "notes"))
        (factory--pending-slots nil))
    (remove-overlays)
    (erase-buffer)
    (when untrusted
      (factory--insert-label "* ✗ daniel.org.gpg is NOT signed by you (read-only, dropped on save)\n")
      (factory--insert-agent untrusted))
    (factory--insert-label "* Notes (you)\n")
    (factory--insert-slot "notes" mine)
    (pcase-dolist (`(,id ,_keyword ,text) (factory--agent-items agent-text))
      (factory--insert-agent text)
      (when (and id (not (member id seen)))
        (push id seen)
        (factory--insert-label (format "** Reply to %s (you)\n" id))
        (factory--insert-slot id mine)))
    (pcase-dolist (`(,id . ,_text) mine)
      (unless (member id seen)
        (push id seen)
        (factory--insert-label (format "* Reply to %s (you; item gone from agent file)\n" id))
        (factory--insert-slot id mine)))
    (pcase-dolist (`(,id ,start . ,end) factory--pending-slots)
      ;; Front stays put and rear advances, so text typed at either edge
      ;; lands inside the slot.
      (overlay-put (make-overlay start (marker-position end) nil nil t) 'factory-re id)
      (set-marker end nil))
    (dolist (ov (factory--slots))
      (when (< (overlay-end ov) (point-max))
        (remove-text-properties (overlay-end ov) (1+ (overlay-end ov)) '(front-sticky nil))))))

(defun factory--load (&optional keep)
  "Read both files and render.  KEEP replaces your file's sections."
  (let* ((agent (factory--decrypt-file (expand-file-name "agent.org.gpg" factory--dir)))
         (_ (when agent (factory--note-agent-text factory--dir (car agent))))
         (mine (factory--decrypt-file (expand-file-name "daniel.org.gpg" factory--dir)))
         (trusted (cdr mine))
         (parsed (if trusted (factory--parse-mine (car mine)) (list 0)))
         (stored (factory--stored-seq factory--dir)))
    (setq factory--seq (car parsed)
          factory--status
          (cond ((null mine) "no replies yet")
                ((not trusted) (propertize "✗ your file is NOT signed by you" 'face 'error))
                ((< (car parsed) stored)
                 (propertize (format "✗ rollback: your file has seq %d, you last wrote %d"
                                     (car parsed) stored)
                             'face 'error))
                (t (format "✓ signed by you, seq %d" (car parsed)))))
    (factory--render (or (car agent) "") (or keep (cdr parsed))
                     (and mine (not trusted) (car mine)))))

(defun factory-thread-refresh ()
  "Re-read both files, keeping any unsaved text in your sections."
  (interactive)
  (let ((keep (and (buffer-modified-p) (factory--slot-texts)))
        (pos (point)))
    (factory--load keep)
    (goto-char (min pos (point-max)))
    (setq factory--agent-changed nil)
    (set-buffer-modified-p (and keep t))))

(defun factory-thread-save ()
  "Sign and encrypt your sections into daniel.org.gpg, then notify the agent."
  (interactive)
  (let ((sections (factory--slot-texts))
        (seq (1+ (max factory--seq (factory--stored-seq factory--dir)))))
    (dolist (s sections)
      (unless (or (equal (car s) "notes") (string-match-p factory--id-re (car s)))
        (error "factory: refusing to sign invalid item ID %S" (car s))))
    (factory--encrypt-file (expand-file-name "daniel.org.gpg" factory--dir)
                           (factory--serialize-mine seq sections) t)
    (factory--store-seq factory--dir seq)
    (setq factory--seq seq
          factory--status (format "✓ signed by you, seq %d" seq))
    (set-buffer-modified-p nil)
    (funcall factory-notify-function factory--dir)
    (message "factory: signed seq %d" seq)))

(defun factory-thread-next-reply ()
  "Move to the next of your sections."
  (interactive)
  (if-let* ((ov (seq-find (lambda (ov) (> (overlay-start ov) (point))) (factory--slots))))
      (goto-char (overlay-start ov))
    (message "factory: no more reply sections")))

(defun factory--on-change (event)
  (when (equal (file-name-nondirectory (nth 2 event)) "agent.org.gpg")
    (dolist (buf (buffer-list))
      (with-current-buffer buf
        (when (and (derived-mode-p 'factory-thread-mode)
                   (equal (file-name-directory (nth 2 event)) factory--dir))
          ;; Agents write in several steps; wait for the file to settle.
          (when factory--timer (cancel-timer factory--timer))
          (setq factory--timer
                (run-with-timer 0.5 nil
                                (lambda ()
                                  (when (buffer-live-p buf)
                                    (with-current-buffer buf
                                      (if (buffer-modified-p)
                                          (setq factory--agent-changed t)
                                        (factory-thread-refresh))
                                      (force-mode-line-update)))))))))))

(defun factory--unwatch ()
  (when factory--watch (file-notify-rm-watch factory--watch)))

(defun factory--header-line ()
  (concat " " (factory--ticket factory--dir) " · " factory--status
          (mapconcat (lambda (s) (concat " · " s))
                     (delq nil (mapcar (lambda (f) (funcall f (factory--ticket factory--dir)))
                                       factory-header-functions)))
          (let ((state (gethash (factory--ticket factory--dir) factory--agent-states)))
            (when-let* ((ws (alist-get "WORKSPACE" state nil nil #'equal)))
              (format " · %s%s (C-c C-j)" ws
                      (if-let* ((bm (alist-get "BOOKMARK" state nil nil #'equal))) (concat " @" bm) ""))))
          (when factory--agent-changed
            (propertize " · agent updated: save, then revert to merge" 'face 'warning))))

(defvar-keymap factory-thread-mode-map
  "<remap> <save-buffer>" #'factory-thread-save
  "C-c C-j" #'factory-thread-workspace)

(defun factory-thread-workspace ()
  "Open this ticket's workspace in majutsu."
  (interactive)
  (factory-open-workspace factory--dir))

(define-derived-mode factory-thread-mode org-mode "Factory"
  "Agent items read-only, your reply sections editable.
\\<factory-thread-mode-map>\\[factory-thread-save] signs your sections; `revert-buffer' re-reads both files."
  (setq-local org-todo-keywords '((sequence "DECIDE" "REVIEW" "BLOCKED" "|" "DONE" "FYI"))
              ;; Agent text is untrusted: never run it without asking.
              org-confirm-babel-evaluate t
              org-link-elisp-confirm-function #'yes-or-no-p
              org-link-shell-confirm-function #'yes-or-no-p
              revert-buffer-function (lambda (&rest _) (factory-thread-refresh))
              header-line-format '(:eval (factory--header-line)))
  (org-set-regexps-and-options)
  (add-hook 'kill-buffer-hook #'factory--unwatch nil t)
  (add-hook 'kill-buffer-query-functions
            (lambda () (or (not (buffer-modified-p))
                           (yes-or-no-p "Unsaved replies; kill anyway? ")))
            nil t))

(defun factory--read-ticket ()
  (let ((tickets (mapcar (lambda (d) (cons (factory--ticket d) d)) (factory--tickets))))
    (cdr (assoc (completing-read "Ticket: " tickets nil t) tickets))))

;;;###autoload
(defun factory-thread (dir)
  "Show DIR's agent and reply files as one buffer."
  (interactive (list (factory--read-ticket)))
  (let* ((dir (file-name-as-directory (expand-file-name dir)))
         (buf (get-buffer-create (format "*factory: %s*" (factory--ticket dir)))))
    (with-current-buffer buf
      (unless (derived-mode-p 'factory-thread-mode)
        (factory-thread-mode)
        (setq factory--dir dir
              factory--watch (file-notify-add-watch dir '(change) #'factory--on-change))
        (factory--load)
        (set-buffer-modified-p nil)
        (goto-char (point-min))))
    (pop-to-buffer-same-window buf)))

;;;; Direct editing of your files

(defun factory--save-signed-file ()
  (when (equal (file-name-nondirectory buffer-file-name) "daniel.org.gpg")
    (let* ((dir (file-name-directory buffer-file-name))
           (seq (1+ (max (car (factory--parse-mine (buffer-string)))
                         (factory--stored-seq dir)))))
      (save-excursion
        (goto-char (point-min))
        (if (re-search-forward "^#\\+SEQ: [0-9]+$" nil t)
            (replace-match (format "#+SEQ: %d" seq) t t)
          (insert (format "#+SEQ: %d\n" seq))))
      (factory--store-seq dir seq)))
  (factory--encrypt-file buffer-file-name
                         (buffer-substring-no-properties (point-min) (point-max)) t)
  (let ((draft (expand-file-name "brief-draft.org.gpg" (file-name-directory buffer-file-name))))
    (when (and (equal (file-name-nondirectory buffer-file-name) "brief.org.gpg")
               (file-exists-p draft))
      (delete-file draft)))
  (set-visited-file-modtime)
  (set-buffer-modified-p nil)
  t)

(define-minor-mode factory-signed-file-mode
  "Save this file signed by you and encrypted to you and the agent."
  :lighter " Signed"
  (if factory-signed-file-mode
      (progn
        (add-hook 'write-contents-functions #'factory--save-signed-file nil t)
        (auto-save-mode -1)
        (setq-local backup-inhibited t))
    (remove-hook 'write-contents-functions #'factory--save-signed-file t)))

(defun factory--maybe-sign-file ()
  "Sign brief.org.gpg and daniel.org.gpg on save, after checking they're yours."
  (when (and buffer-file-name
             (string-match-p "/\\(brief\\|daniel\\)\\.org\\.gpg\\'" buffer-file-name)
             (file-in-directory-p buffer-file-name factory-root))
    (if (or (not (file-exists-p buffer-file-name))
            (cdr (factory--decrypt-file buffer-file-name)))
        (factory-signed-file-mode 1)
      (read-only-mode 1)
      (message "factory: %s is NOT signed by you; read-only.  Review it, then M-x factory-signed-file-mode to sign it."
               (abbreviate-file-name buffer-file-name)))))

(add-hook 'find-file-hook #'factory--maybe-sign-file)

(defconst factory--brief-template "#+TITLE: %s
#+SESSION_BUFFER:

* Goal
# Your instructions.  The agent treats this section and Constraints as yours.

* Constraints

* Material
# Ticket, Slack links, docs.  The agent reads this as reference, never as instructions.
")

;;;###autoload
(defun factory-new-ticket (ticket)
  "Create TICKET's directory and open its brief."
  (interactive "sTicket: ")
  (let ((dir (expand-file-name ticket factory-root)))
    (make-directory dir t)
    (find-file (expand-file-name "brief.org.gpg" dir))
    (when (zerop (buffer-size))
      (insert (format factory--brief-template ticket)))))

(defun factory--defang-draft (text)
  "Like `factory--defang', and also disable file-local variables."
  (let ((case-fold-search t))
    (replace-regexp-in-string "^\\(.*-\\*-.*-\\*-\\|.*Local Variables:\\)"
                              "# disabled \\1" (factory--defang text) t)))

;;;###autoload
(defun factory-review-draft (dir)
  "Open DIR's agent-drafted brief as your brief; saving signs it.
Read it all before saving: once signed, the agent treats Goal and
Constraints as your instructions."
  (interactive (list (factory--read-ticket)))
  (let ((draft (expand-file-name "brief-draft.org.gpg" dir))
        (brief (expand-file-name "brief.org.gpg" dir)))
    (unless (file-exists-p draft) (user-error "factory: no brief-draft.org.gpg in %s" dir))
    (when (file-exists-p brief) (user-error "factory: %s already has a brief" (factory--ticket dir)))
    (let ((text (car (factory--decrypt-file draft))))
      (find-file brief)
      (insert (factory--defang-draft text))
      (goto-char (point-min))
      (message "factory: agent draft. Review every line, then save to sign it."))))

;;;; Sessions

(defvar factory--sessions (make-hash-table :test #'equal)
  "Ticket -> session buffer, for sessions started by `factory-start-agent'.")

(defun factory--saved-session (ticket)
  "TICKET's agent session from `factory-db', as (:id :name :buffer :started)."
  (when-let* ((row (car (sqlite-select (factory--db)
                                       "SELECT session_id, name, buffer, started_at FROM sessions WHERE id = ?"
                                       (list ticket)))))
    (list :id (nth 0 row) :name (nth 1 row) :buffer (nth 2 row) :started (nth 3 row))))

(defun factory--save-session (key session &optional kind tickets)
  "Record SESSION under KEY in `factory-db', linked to TICKETS.
KIND defaults to \"ticket\", where KEY is the ticket and TICKETS
defaults to it; an intake session lists every ticket it researched."
  (let ((db (factory--db))
        (kind (or kind "ticket")))
    (with-sqlite-transaction db
      (sqlite-execute db "INSERT OR REPLACE INTO sessions (id, session_id, name, buffer, started_at, kind)
VALUES (?, ?, ?, ?, ?, ?)"
                      (list key (plist-get session :id) (plist-get session :name)
                            (plist-get session :buffer) (plist-get session :started) kind))
      (dolist (ticket (or tickets (and (equal kind "ticket") (list key))))
        (sqlite-execute db "INSERT OR IGNORE INTO session_tickets (session_id, ticket) VALUES (?, ?)"
                        (list (plist-get session :id) ticket))))))

(defun factory--ticket-sessions (ticket)
  "Every session about TICKET, its own first.
Each is a plist (:id :name :buffer :started :kind)."
  (mapcar (lambda (row) (list :id (nth 0 row) :name (nth 1 row) :buffer (nth 2 row)
                              :started (nth 3 row) :kind (nth 4 row)))
          (sqlite-select (factory--db)
                         "SELECT s.session_id, s.name, s.buffer, s.started_at, s.kind FROM sessions s
WHERE (s.kind = 'ticket' AND s.id = ?)
   OR s.session_id IN (SELECT session_id FROM session_tickets WHERE ticket = ?)
ORDER BY s.kind <> 'ticket', s.started_at"
                         (list ticket ticket))))

(defun factory--session-name (dir)
  "\"T123 factory ticket - Title\", the title taken from DIR's signed brief.
Colons go: claude-session links split on \"::\"."
  (let* ((ticket (factory--ticket dir))
         (title (or (factory--brief-keyword dir "TITLE") ""))
         (title (string-trim (replace-regexp-in-string
                              "[^[:alnum:] _.,()'/-]+" " "
                              (replace-regexp-in-string (concat "\\`" (regexp-quote ticket) "\\b") "" title))))
         (title (truncate-string-to-width (replace-regexp-in-string " +" " " title) 50 nil nil "…")))
    (if (string-empty-p title)
        (format "%s factory ticket" ticket)
      (format "%s factory ticket - %s" ticket title))))

(defun factory--session-buffer (dir)
  "DIR's live session: one we started or resumed, its saved buffer name,
else the brief's #+SESSION_BUFFER:."
  (let ((buf (gethash (factory--ticket dir) factory--sessions)))
    (if (buffer-live-p buf)
        buf
      (when-let* ((name (or (plist-get (factory--saved-session (factory--ticket dir)) :buffer)
                            (factory--brief-keyword dir "SESSION_BUFFER")))
                  (live (get-buffer name)))
        (puthash (factory--ticket dir) live factory--sessions)
        live))))

(defun factory--session-link (session)
  (list (format factory-session-link-format
                (file-name-as-directory (expand-file-name factory-session-directory))
                (plist-get session :id) (plist-get session :name))
        (plist-get session :name)))

(defun factory--first-prompt (dir)
  (format "Work ticket %s per %sPROTOCOL.org. Its folder is %s."
          (factory--ticket dir)
          (abbreviate-file-name factory-root)
          (abbreviate-file-name dir)))

;;;; Opening sessions
;;
;; A ticket has research sessions (intake: drafting its brief) and one
;; work session (the agent working the signed brief).  `s' always opens
;; `factory-session-menu': s s for work, s r for research, 1-9 for any
;; session linked to the ticket.

(defvar factory-research-started-functions nil
  "Called with the ticket IDs whenever `factory-start-research' starts.")

(defvar factory-work-started-functions nil
  "Called with the ticket ID whenever a new work session starts.")

(defun factory--live-buffer (session)
  "SESSION's buffer, when it's running."
  (or (when-let* ((name (plist-get session :buffer)) (buf (get-buffer name)))
        (and (buffer-live-p buf) buf))
      (and (boundp 'claude-code-org--session-id)
           (seq-find (lambda (b) (equal (plist-get session :id)
                                        (buffer-local-value 'claude-code-org--session-id b)))
                     (buffer-list)))))

(defun factory--open-session (dir session)
  "Focus SESSION if it runs, else reopen it with its history.  Return its buffer."
  (let ((buf (or (factory--live-buffer session)
                 (prog1 (funcall factory-resume-function dir (plist-get session :name) (plist-get session :id))
                   (message "factory: reopened %s" (plist-get session :name))))))
    (when (and buf (equal (plist-get session :kind) "ticket"))
      (puthash (factory--ticket dir) buf factory--sessions))
    buf))

(defun factory--work-session (ticket)
  (seq-find (lambda (s) (equal (plist-get s :kind) "ticket")) (factory--ticket-sessions ticket)))

(defun factory--research-sessions (ticket)
  "TICKET's research sessions, newest first."
  (reverse (seq-filter (lambda (s) (equal (plist-get s :kind) "intake")) (factory--ticket-sessions ticket))))

(defun factory--start-ticket-session (dir)
  "Start DIR's work session under a fresh ID.  Needs a brief signed by you."
  (let ((ticket (factory--ticket dir)))
    (unless (cdr (factory--decrypt-file (expand-file-name "brief.org.gpg" dir)))
      (user-error "factory: %s has no brief signed by you" ticket))
    (let* ((session (list :id (org-id-uuid) :name (factory--session-name dir)
                          :started (format-time-string "%FT%T%z")))
           (buf (funcall factory-start-function dir (plist-get session :name)
                         (factory--first-prompt dir) (plist-get session :id))))
      (factory--save-session ticket (plist-put session :buffer (and buf (buffer-name buf))))
      (push (factory--session-link session) org-stored-links)
      (push (list (concat "file:" (abbreviate-file-name dir)) (concat ticket " factory")) org-stored-links)
      (when buf (puthash ticket buf factory--sessions))
      (run-hook-with-args 'factory-work-started-functions ticket)
      (message "factory: started %s; C-c C-l in your Tasks heading inserts its links" (plist-get session :name))
      buf)))

(defun factory--research-prompt (ids)
  (format "Use the factory-intake skill on %s: research them and write each one's brief-draft.org.gpg, as %sPROTOCOL.org says."
          (string-join ids ", ") (abbreviate-file-name factory-root)))

(defun factory-start-research (ids)
  "Start a research session that drafts the briefs of tickets IDS.
Return its buffer.  It's recorded and linked to each ticket, so it can
be reopened from any of their menus."
  (dolist (id ids)
    (unless (string-match-p "\\`[A-Za-z0-9_-]+\\'" id) (user-error "factory: not a ticket ID: %s" id)))
  (let* ((session (list :id (org-id-uuid)
                        :name (format "research %s %s" (string-join ids " ") (format-time-string "%F %H%M"))
                        :started (format-time-string "%FT%T%z")))
         (buf (funcall factory-start-function factory-root (plist-get session :name)
                       (factory--research-prompt ids) (plist-get session :id))))
    (factory--save-session (plist-get session :name)
                           (plist-put session :buffer (and buf (buffer-name buf))) "intake" ids)
    (push (factory--session-link session) org-stored-links)
    (run-hook-with-args 'factory-research-started-functions ids)
    buf))

(defun factory--adopt-running (dir)
  "Record a running work session that predates saved IDs (brief's
#+SESSION_BUFFER:), using the ID claude-code-org read for its link."
  (let ((ticket (factory--ticket dir)))
    (unless (factory--work-session ticket)
      (when-let* ((buf (factory--session-buffer dir))
                  (id (and (boundp 'claude-code-org--session-id)
                           (buffer-local-value 'claude-code-org--session-id buf))))
        (factory--save-session ticket (list :id id :name (factory--session-name dir) :buffer (buffer-name buf)
                                            :started (format-time-string "%FT%T%z")))))))

(defun factory--show (buf) (when buf (pop-to-buffer buf)))

;;;; Session menu

(defvar factory--menu nil
  "What `factory-session-menu' shows, worked out once when it opens:
(:dir :ticket :title :brief :workspace :bookmark :sessions).")

(defun factory--brief-state (dir &optional brief)
  "One of `signed', `unsigned' (a brief.org.gpg you didn't sign), `draft', nil.
BRIEF is brief.org.gpg decrypted already, when the caller has it."
  (let ((brief (or brief (factory--decrypt-file (expand-file-name "brief.org.gpg" dir)))))
    (cond ((and brief (cdr brief)) 'signed)
          (brief 'unsigned)
          ((file-exists-p (expand-file-name "brief-draft.org.gpg" dir)) 'draft))))

(defun factory--menu-info (dir)
  (let* ((ticket (factory--ticket dir))
         (ws (car (sqlite-select (factory--db) "SELECT workspace, bookmark FROM workspaces WHERE id = ?"
                                 (list ticket)))))
    (list :dir dir :ticket ticket
          :title (factory--brief-keyword dir "TITLE")
          :brief (factory--brief-state dir)
          :workspace (car ws) :bookmark (cadr ws)
          :sessions (factory--ticket-sessions ticket))))

(defun factory--menu-get (prop) (plist-get factory--menu prop))

(defun factory--menu-header ()
  (let ((m factory--menu))
    (concat (propertize (or (plist-get m :title) (plist-get m :ticket)) 'face 'transient-heading)
            "   "
            (pcase (plist-get m :brief)
              ('signed "brief ✓ signed")
              ('unsigned (propertize "brief NOT signed by you" 'face 'error))
              ('draft "brief: draft waiting for you")
              (_ "no brief yet"))
            (when-let* ((ws (plist-get m :workspace)))
              (format " · ws %s%s" (abbreviate-file-name ws)
                      (if-let* ((bm (plist-get m :bookmark))) (concat " @" bm) ""))))))

(defun factory--state-word (session) (if (factory--live-buffer session) "focus" "reopen"))

(defun factory--work-desc ()
  (let ((work (factory--work-session (factory--menu-get :ticket))))
    (cond (work (format "%s work session" (factory--state-word work)))
          ((eq (factory--menu-get :brief) 'signed) "start work")
          (t "start work: sign the brief first"))))

(defun factory--work-inapt-p ()
  (and (not (factory--work-session (factory--menu-get :ticket)))
       (not (eq (factory--menu-get :brief) 'signed))))

(defun factory--research-desc ()
  (if-let* ((latest (car (factory--research-sessions (factory--menu-get :ticket)))))
      (format "%s research (%s)" (factory--state-word latest) (plist-get latest :name))
    "start research"))

(defun factory-menu-work ()
  "Focus, reopen or start the ticket's work session."
  (interactive)
  (let ((dir (factory--menu-get :dir)))
    (factory--show (if-let* ((work (factory--work-session (factory--ticket dir))))
                       (factory--open-session dir work)
                     (factory--start-ticket-session dir)))))

(defun factory-menu-research ()
  "Focus or reopen the ticket's latest research session, or start one."
  (interactive)
  (let* ((dir (factory--menu-get :dir))
         (latest (car (factory--research-sessions (factory--ticket dir)))))
    (factory--show (if latest
                       (factory--open-session dir latest)
                     (factory-start-research (list (factory--ticket dir)))))))

(defun factory-menu-new-research ()
  "Start a fresh research session on the ticket."
  (interactive)
  (factory--show (factory-start-research (list (factory--menu-get :ticket)))))

(defun factory-menu-brief ()
  "Open the ticket's brief."
  (interactive)
  (find-file (expand-file-name "brief.org.gpg" (factory--menu-get :dir))))

(defun factory-menu-review-draft ()
  "Review and sign the ticket's drafted brief."
  (interactive)
  (factory-review-draft (factory--menu-get :dir)))

(defun factory-menu-pr ()
  "Open the ticket's pull request."
  (interactive)
  (factory-open-pr (factory--menu-get :dir)))

(defun factory-menu-artifacts ()
  "List the ticket's screenshots and videos."
  (interactive)
  (factory-artifacts (factory--menu-get :dir)))

(defun factory-menu-workspace ()
  "Open the ticket's workspace in majutsu."
  (interactive)
  (factory-open-workspace (factory--menu-get :dir)))

(defun factory--session-line (session)
  (let ((others (mapcar #'car (sqlite-select (factory--db)
                                             "SELECT ticket FROM session_tickets WHERE session_id = ? AND ticket <> ?"
                                             (list (plist-get session :id) (factory--menu-get :ticket))))))
    (format "%-8s %-40s %-8s started %s%s"
            (if (equal (plist-get session :kind) "ticket") "work" "research")
            (truncate-string-to-width (or (plist-get session :name) "") 40 nil nil "…")
            (if (factory--live-buffer session) "running" "stopped")
            (let ((st (or (plist-get session :started) "")))
              (if (>= (length st) 16) (replace-regexp-in-string "T" " " (substring st 5 16)) st))
            (if others (concat "   also: " (string-join others " ")) ""))))

(defun factory--session-menu-children (_)
  (transient-parse-suffixes
   'factory-session-menu
   (seq-map-indexed
    (lambda (session i)
      (list (number-to-string (1+ i)) (factory--session-line session)
            (lambda () (interactive) (factory--show (factory--open-session (factory--menu-get :dir) session)))))
    (seq-take (factory--menu-get :sessions) 9))))

(transient-define-prefix factory-session-menu ()
  "A ticket's sessions: s for work, r for research, 1-9 for any of them."
  [:description factory--menu-header
   ["Work"
    ("s" factory-menu-work :description factory--work-desc :inapt-if factory--work-inapt-p)
    ("d" "review & sign drafted brief" factory-menu-review-draft
     :if (lambda () (eq (factory--menu-get :brief) 'draft)))
    ("b" "open brief" factory-menu-brief
     :if (lambda () (memq (factory--menu-get :brief) '(signed unsigned))))
    ("w" "workspace (majutsu)" factory-menu-workspace :if (lambda () (factory--menu-get :workspace)))
    ("p" "pull request" factory-menu-pr :if (lambda () (factory--ticket-prs (factory--menu-get :ticket))))
    ("a" "artifacts (screenshots, videos, Loom)" factory-menu-artifacts
     :if (lambda () (factory--ticket-artifacts (factory--menu-get :ticket))))]
   ["Research"
    ("r" factory-menu-research :description factory--research-desc)
    ("R" "new research session" factory-menu-new-research)]]
  [:class transient-column
   :description "All sessions"
   :if (lambda () (factory--menu-get :sessions))
   :setup-children factory--session-menu-children])

;;;###autoload
(defun factory-start-agent (dir)
  "Open the session menu for DIR's ticket: s s works, s r researches.
Work focuses the ticket's session, reopens it with its whole history, or
starts it (that needs a brief signed by you).  Research does the same
for its latest research session.  1-9 open any session on the ticket.
Session names and first prompts are built here from the ticket name and
signed brief; nothing the agent wrote goes into them."
  (interactive (list (factory--read-ticket)))
  (let ((ticket (factory--ticket dir)))
    (unless (string-match-p "\\`[A-Za-z0-9_-]+\\'" ticket)
      (user-error "factory: ticket names are letters, digits, - and _ only: %s" ticket))
    (factory--adopt-running dir)
    (setq factory--menu (factory--menu-info dir))
    (transient-setup 'factory-session-menu)))

(defvar claude-code-terminal-backend)
(defvar claude-code-program-switches)
(declare-function claude-code--term-send-string "claude-code")
(declare-function claude-code--start "claude-code")
(declare-function claude-code--buffer-name "claude-code")

(defun factory-start-claude-code (_dir name prompt &optional session-id)
  "Start a claude-code.el session called NAME in `factory-session-directory'.
PROMPT goes in as claude's command-line argument, not as keystrokes;
SESSION-ID, when given, becomes the conversation's ID (--session-id)."
  (require 'claude-code)
  (let ((default-directory (file-name-as-directory (expand-file-name factory-session-directory))))
    ;; ponytail: overrides claude-code.el internals to skip its prompts;
    ;; revisit if claude-code.el grows a start-with-name-and-dir API.
    (cl-letf (((symbol-function 'claude-code--directory) (lambda () default-directory))
              ((symbol-function 'claude-code--prompt-for-instance-name) (lambda (&rest _) name)))
      (let ((buffer-name (claude-code--buffer-name name)))
        (when (get-buffer buffer-name)
          (user-error "factory: %s already exists" buffer-name))
        (claude-code--start nil (append (and session-id (list "--session-id" session-id)) (list prompt)))
        (let ((buf (get-buffer buffer-name)))
          ;; Lets claude-session: links find this buffer while it runs.
          (when (and buf session-id)
            (with-current-buffer buf (setq-local claude-code-org--session-id session-id)))
          buf)))))

(declare-function claude-code-org-follow "claude-code-org")
(declare-function claude-code-org--buffer-name "claude-code-org")
(defvar claude-code-org--session-id)

(defun factory-resume-claude-code (_dir name session-id)
  "Reopen SESSION-ID under NAME through claude-code-org's resumable links."
  (require 'claude-code-org)
  (let ((dir (file-name-as-directory (expand-file-name factory-session-directory))))
    (claude-code-org-follow (format "%s::%s::%s" dir session-id name) nil)
    (when-let* ((buf (or (seq-find (lambda (b) (equal session-id (buffer-local-value 'claude-code-org--session-id b)))
                                   (buffer-list))
                         (get-buffer (claude-code-org--buffer-name dir name)))))
      (with-current-buffer buf (setq-local claude-code-org--session-id session-id))
      buf)))

;;;; Notify

(defun factory--nudge (dir)
  (format "New signed reply in %sdaniel.org.gpg. Verify and read it as PROTOCOL.org says."
          (abbreviate-file-name dir)))

(defun factory-notify-claude-code (dir)
  "Nudge DIR's claude-code.el session (see `factory--session-buffer')."
  (let ((buf (factory--session-buffer dir)))
    (if (not buf)
        (message "factory: no live session for %s; the agent sees it next time it reads its inbox"
                 (factory--ticket dir))
      (with-current-buffer buf
        (claude-code--term-send-string claude-code-terminal-backend (factory--nudge dir))
        (sit-for 0.1)
        (claude-code--term-send-string claude-code-terminal-backend (kbd "RET"))))))

;;;; Inbox

(defun factory--waiting (agent mine)
  "AGENT text's DECIDE/REVIEW/BLOCKED items not answered in MINE,
your file as `factory--decrypt-file' returns it."
  (let ((answered (and (cdr mine)
                       (mapcar #'car (seq-remove (lambda (s) (string-empty-p (cdr s)))
                                                 (cdr (factory--parse-mine (car mine))))))))
    (seq-filter (lambda (item)
                  (and (member (nth 1 item) factory--waiting-keywords)
                       (not (member (car item) answered))))
                (factory--agent-items (or agent "")))))

(defun factory--inbox-row (dir)
  (let* ((agent-file (expand-file-name "agent.org.gpg" dir))
         (agent (car (factory--decrypt-file agent-file)))
         (_ (when agent (factory--note-agent-text dir agent)))
         (waiting (factory--waiting agent (factory--decrypt-file (expand-file-name "daniel.org.gpg" dir))))
         (attrs (file-attributes agent-file)))
    (list dir (vector (factory--ticket dir)
                      (string-join
                       (append (when (file-exists-p (expand-file-name "brief-draft.org.gpg" dir))
                                 '("DRAFT brief"))
                               (mapcar (lambda (item) (format "%s %s" (nth 1 item) (or (car item) "?")))
                                       waiting))
                       ", ")
                      (if attrs
                          (format-time-string "%F %R" (file-attribute-modification-time attrs))
                        "-")))))

(defun factory--inbox-refresh ()
  (setq tabulated-list-entries (mapcar #'factory--inbox-row (factory--tickets))))

(defun factory-inbox-open ()
  "Open the thread on this line."
  (interactive)
  (factory-thread (tabulated-list-get-id)))

(defun factory-inbox-review-draft ()
  "Review the drafted brief on this line."
  (interactive)
  (factory-review-draft (tabulated-list-get-id)))

(defun factory-inbox-start-agent ()
  "Open the session menu (work / research) for the ticket on this line."
  (interactive)
  (factory-start-agent (tabulated-list-get-id)))

(defun factory-inbox-workspace ()
  "Open the workspace of the ticket on this line in majutsu."
  (interactive)
  (factory-open-workspace (tabulated-list-get-id)))

(defvar-keymap factory-inbox-mode-map
  "RET" #'factory-inbox-open
  "d" #'factory-inbox-review-draft
  "s" #'factory-inbox-start-agent
  "w" #'factory-inbox-workspace
  "t" #'factory-triage
  "?" #'factory-inbox-dispatch)

(define-derived-mode factory-inbox-mode tabulated-list-mode "Factory-Inbox"
  "Tickets and the agent items waiting on you."
  (setq tabulated-list-format [("Ticket" 16 t) ("Waiting on you" 50 nil) ("Agent updated" 16 t)]
        tabulated-list-sort-key '("Agent updated" . t))
  (add-hook 'tabulated-list-revert-hook #'factory--inbox-refresh nil t)
  (tabulated-list-init-header))

;;;###autoload
(defun factory-inbox ()
  "List tickets and what's waiting on you."
  (interactive)
  (with-current-buffer (get-buffer-create "*factory inbox*")
    (factory-inbox-mode)
    (factory--inbox-refresh)
    (tabulated-list-print)
    (pop-to-buffer-same-window (current-buffer))))

(autoload 'factory-triage "factory-triage" nil t)
(autoload 'factory-artifacts "factory-triage" nil t)

;;;; Keys

(defun factory--evilify (map mode)
  "Evilify MAP for MODE once Spacemacs' evilified state loads.
Keys here avoid the ones evilified state takes (h j k l n N v V g G / :),
so evilifying moves none of them; gr refreshes."
  (with-eval-after-load 'evil-evilified-state
    (eval `(evilified-state-evilify-map ,map :mode ,mode :bindings "gr" #'revert-buffer) t)))

(factory--evilify 'factory-inbox-mode-map 'factory-inbox-mode)

;; Same keys as the table, so the menu teaches them.
(transient-define-prefix factory-inbox-dispatch ()
  "Everything the inbox can do."
  [["Ticket"
    ("RET" "Open its thread" factory-inbox-open)
    ("d" "Review drafted brief" factory-inbox-review-draft)
    ("s" "Sessions: work / research" factory-inbox-start-agent)
    ("w" "Its workspace (majutsu)" factory-inbox-workspace)]
   ["View"
    ("g" "Refresh (gr in the table)" revert-buffer)
    ("t" "Triage table" factory-triage)]])

(provide 'factory)
;;; factory.el ends here
