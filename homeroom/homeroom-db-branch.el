;;; homeroom-db-branch.el --- Table of the db VM's db-branch bases and forks -*- lexical-binding: t; -*-

;; SPIKE.  One row per base, its forks indented under it, with the stack
;; that uses each fork.  Entry point: `homeroom-db-branch-list'.
;; Everything goes through the db-branch CLI as root in the db VM, so it sees
;; and acts on every token's forks.

;;; Code:

(require 'homeroom-stack)
(require 'tabulated-list)
(require 'transient)
(require 'seq)
(require 'cl-lib)
(require 'parse-time)
(require 'sql)

(declare-function evil-set-initial-state "evil-core")

(defconst homeroom-db-branch--buffer "*db-branch*")

(defconst homeroom-db-branch--probe
  "printf '{\"branches\":'; sudo db-branch branch list -o json
printf ',\"bases\":'; sudo db-branch base list -o json
printf ',\"avail\":%s,\"mem\":%s,\"arc\":%s,\"branch_mb\":%s}' \\
  \"$(sudo zfs list -Hp -o avail tank)\" \\
  \"$(awk '/MemTotal/ { print int($2 / 1024) }' /proc/meminfo)\" \\
  \"$(( $(cat /sys/module/zfs/parameters/zfs_arc_max) / 1048576 ))\" \\
  \"$(sudo db-branch settings list | awk '$2 == \"branch.memory_mb\" { print $3 }')\""
  "Prints branches, bases, pool space and the memory figures in one JSON object.")

;; db-branch's placement (internal/domain/placement.go): a node runs as many
;; branch servers as fit in min(0.75 of its memory, memory - ARC cap), each
;; taking branch.memory_mb plus 256 MB.  Paused branches take none.
(defconst homeroom-db-branch--memory-share 0.75)
(defconst homeroom-db-branch--server-overhead-mb 256)

(defvar-local homeroom-db-branch--data nil
  "Last probe result, an alist.")
(defvar-local homeroom-db-branch--flagged nil
  "Names of the forks flagged for deletion.")

;;; Fetching

(defun homeroom-db-branch--stacks-by-port ()
  "Alist of fork port . stack name, from each stack's tmp/db-branch.url."
  (seq-keep (lambda (name)
              (when-let* ((url (ignore-errors (homeroom-stack--db-url name)))
                          ((string-match ":\\([0-9]+\\)/" url)))
                (cons (string-to-number (match-string 1 url)) name)))
            (homeroom-stack-names)))

(defun homeroom-db-branch--fetch (buffer)
  "Probe the db VM in the background and redraw BUFFER with the result."
  (let ((default-directory (expand-file-name homeroom-stack-root))
        (out (generate-new-buffer " *db-branch-probe*"))
        (err (generate-new-buffer " *db-branch-probe-err*")))
    (with-current-buffer buffer
      (setq header-line-format "Loading from the db VM..."))
    (make-process
     :name "db-branch-probe" :buffer out :stderr err :noquery t
     :command (homeroom-stack--db-argv homeroom-db-branch--probe)
     :sentinel
     (lambda (proc _)
       (unless (process-live-p proc)
         (unwind-protect
             (when (buffer-live-p buffer)
               (with-current-buffer buffer
                 (if (zerop (process-exit-status proc))
                     (progn
                       (setq homeroom-db-branch--data
                             (with-current-buffer out
                               (json-parse-string (buffer-string) :object-type 'alist
                                                  :array-type 'list :null-object nil)))
                       (homeroom-db-branch--redraw))
                   (setq header-line-format
                         (format "db VM probe failed: %s"
                                 (with-current-buffer err (string-trim (buffer-string))))))))
           (kill-buffer out)
           (let ((proc-err (get-buffer-process err)))
             (when proc-err (delete-process proc-err)))
           (kill-buffer err)))))))

;;; Rows

(defun homeroom-db-branch--age (time)
  (if (null time) ""
    (let ((secs (float-time (time-subtract nil (parse-iso8601-time-string time)))))
      (cond ((< secs 3600) (format "%dm" (/ secs 60)))
            ((< secs 86400) (format "%dh" (/ secs 3600)))
            (t (format "%dd" (/ secs 86400)))))))

(defun homeroom-db-branch--until (time)
  (if (null time) ""
    (let ((secs (float-time (time-subtract (parse-iso8601-time-string time) nil))))
      (if (< secs 0) (propertize "expired" 'face 'error)
        (format "in %dh" (/ secs 3600))))))

(defun homeroom-db-branch--size (bytes)
  (if bytes (file-size-human-readable bytes) ""))

(defun homeroom-db-branch--status (status)
  (propertize (or status "")
              'face (pcase status
                      ("ready" 'success)
                      ("paused" 'shadow)
                      ((or "failed" "lost") 'error)
                      (_ 'warning))))

(defun homeroom-db-branch--base-row (base)
  (let-alist base
    (list (cons 'base .name)
          (vector (propertize .name 'face 'bold)
                  (homeroom-db-branch--status .status)
                  (or .latest_snapshot "")
                  (format "%s" (or .port ""))
                  "" "" "" "base"
                  (homeroom-db-branch--age (alist-get 'created_at (car (last .snapshots))))
                  .runtime))))

(defun homeroom-db-branch--fork-row (branch latest stacks)
  "Row of fork BRANCH; LATEST is its base's newest snapshot, STACKS maps ports."
  (let-alist branch
    (let ((stack (alist-get .connection.port stacks)))
      (list (cons 'branch .name)
            (vector (concat "  " .name)
                    (homeroom-db-branch--status .status)
                    (if (and latest (not (equal .snapshot latest)))
                        (propertize (concat .snapshot " stale") 'face 'warning
                                    'help-echo (format "The base's newest snapshot is %s; n re-forks it" latest))
                      (or .snapshot ""))
                    (format "%s" (or .connection.port ""))
                    (homeroom-db-branch--size .storage.used)
                    (homeroom-db-branch--size .storage.referenced)
                    (or stack (propertize "orphan" 'face 'font-lock-comment-face
                                          'help-echo "No stack's tmp/db-branch.url names this port"))
                    (or .owner_name "")
                    (homeroom-db-branch--age .created_at)
                    (homeroom-db-branch--until .expires_at))))))

(defun homeroom-db-branch--entries ()
  (let-alist homeroom-db-branch--data
    (let ((stacks (homeroom-db-branch--stacks-by-port))
          (names (mapcar (lambda (b) (alist-get 'name b)) .bases))
          (by-name (lambda (a b) (string< (alist-get 'name a) (alist-get 'name b)))))
      (append
       (mapcan (lambda (base)
                 (let ((latest (alist-get 'latest_snapshot base)))
                   (cons (homeroom-db-branch--base-row base)
                         (mapcar (lambda (b) (homeroom-db-branch--fork-row b latest stacks))
                                 (sort (seq-filter (lambda (b) (equal (alist-get 'base b)
                                                                      (alist-get 'name base)))
                                                   .branches)
                                       by-name)))))
               (sort (copy-sequence .bases) by-name))
       (mapcar (lambda (b) (homeroom-db-branch--fork-row b nil stacks))
               (seq-remove (lambda (b) (member (alist-get 'base b) names)) .branches))))))

(defun homeroom-db-branch--header ()
  (let-alist homeroom-db-branch--data
    (let* ((running (seq-count (lambda (b) (not (equal (alist-get 'status b) "paused"))) .branches))
           (budget (if (> .arc 0)
                       (min (* .mem homeroom-db-branch--memory-share) (- .mem .arc))
                     (* .mem homeroom-db-branch--memory-share)))
           (room (floor budget (+ .branch_mb homeroom-db-branch--server-overhead-mb)))
           (used (apply #'+ (mapcar (lambda (b) (or (let-alist b .storage.used) 0)) .branches))))
      (format " %d fork(s), %s running (room for %d, %d MB each)   forks use %s   pool free %s   %s"
              (length .branches)
              (propertize (number-to-string running) 'face (if (>= running room) 'error 'success))
              room (+ .branch_mb homeroom-db-branch--server-overhead-mb)
              (file-size-human-readable used) (file-size-human-readable .avail)
              (substitute-command-keys "\\[homeroom-db-branch-menu] for commands")))))

(defun homeroom-db-branch--redraw ()
  (setq tabulated-list-entries (homeroom-db-branch--entries)
        header-line-format nil)
  (tabulated-list-print t)
  (setq header-line-format (list (homeroom-db-branch--header) " " tabulated-list--header-string)))

(defun homeroom-db-branch--print-entry (id cols)
  (tabulated-list-print-entry id cols)
  (when (and (eq (car id) 'branch) (member (cdr id) homeroom-db-branch--flagged))
    (save-excursion (forward-line -1) (tabulated-list-put-tag "D"))))

;;; Acting

(defun homeroom-db-branch--id ()
  (or (tabulated-list-get-id) (user-error "No base or fork here")))

(defun homeroom-db-branch--fork ()
  "Name of the fork at point."
  (let ((id (homeroom-db-branch--id)))
    (unless (eq (car id) 'branch) (user-error "%s is a base; this acts on forks" (cdr id)))
    (cdr id)))

(defun homeroom-db-branch--base ()
  "Name of the base at point, or of the fork at point's base."
  (let ((id (homeroom-db-branch--id)))
    (if (eq (car id) 'base) (cdr id)
      (alist-get 'base (homeroom-db-branch--branch (cdr id))))))

(defun homeroom-db-branch--read-base (prompt)
  "The base at point; elsewhere, read one with PROMPT (default dump)."
  (or (ignore-errors (homeroom-db-branch--base))
      (completing-read prompt (or (when-let* ((buf (get-buffer homeroom-db-branch--buffer)))
                                    (mapcar (lambda (b) (alist-get 'name b))
                                            (alist-get 'bases (buffer-local-value 'homeroom-db-branch--data buf))))
                                  '("dump"))
                       nil nil nil nil "dump")))

(defun homeroom-db-branch--branch (name)
  (seq-find (lambda (b) (equal (alist-get 'name b) name))
            (alist-get 'branches homeroom-db-branch--data)))

(defun homeroom-db-branch--stack-of (name)
  "Stack whose api uses fork NAME, or nil."
  (alist-get (let-alist (homeroom-db-branch--branch name) .connection.port)
             (homeroom-db-branch--stacks-by-port)))

(defun homeroom-db-branch-refresh ()
  "Probe the db VM again."
  (interactive)
  (when-let* ((buf (get-buffer homeroom-db-branch--buffer)))
    (homeroom-db-branch--fetch buf)))

(defun homeroom-db-branch--then-refresh (buffer)
  "Refresh the table when BUFFER's process ends."
  (when-let* ((proc (get-buffer-process buffer)))
    (add-function :after (process-sentinel proc)
                  (lambda (p _) (unless (process-live-p p) (homeroom-db-branch-refresh))))))

(defun homeroom-db-branch--cli (title &rest args)
  "Run `sudo db-branch ARGS' in the db VM in a compilation buffer, then refresh."
  (homeroom-db-branch--then-refresh
   (homeroom-stack--db-compile title (mapconcat #'shell-quote-argument
                                                (append '("sudo" "db-branch") args) " "))))

(defun homeroom-db-branch--read-stack (prompt &optional default)
  (completing-read prompt (seq-filter (lambda (s) (homeroom-stack--get s "API_DIR"))
                                      (homeroom-stack-names))
                   nil t nil nil default))

(defun homeroom-db-branch--rake (stack task)
  "Run `rails TASK' in STACK's API dir, then refresh."
  (let ((buf (format "*stack-db: %s %s*" stack task)))
    (homeroom-stack--run buf (lambda (tty)
                               (homeroom-stack--console-argv stack tty nil nil
                                                             (list "bundle" "exec" "rails" task))))
    (homeroom-db-branch--then-refresh buf)))

(defvar homeroom-db-branch--checkout-history nil)

(defun homeroom-db-branch--read-checkout (prompt)
  "Read an api checkout under `homeroom-stack-root' that has the db:base tasks.
Offers the api checkouts there; any directory under the root works, as a
path relative to it or as a host path.  Returns the path relative to it."
  (let* ((root (expand-file-name homeroom-stack-root))
         (dir (file-relative-name
               (expand-file-name (completing-read prompt (homeroom-stack--checkouts "api") nil nil nil
                                                  'homeroom-db-branch--checkout-history
                                                  (car homeroom-db-branch--checkout-history))
                                 root)
               root)))
    (when (string-prefix-p ".." dir)
      (user-error "%s is outside %s, so the VM can't see it" dir root))
    (unless (file-exists-p (expand-file-name "lib/tasks/db_branch.rake" (expand-file-name dir root)))
      (user-error "%s has no db:base tasks (lib/tasks/db_branch.rake)" dir))
    (directory-file-name dir)))

(defun homeroom-db-branch--rake-in (checkout task)
  "Run `rails TASK' in CHECKOUT, relative to the devenv root, then refresh."
  (let ((buf (format "*db-branch: %s %s*" checkout task)))
    (homeroom-stack--run
     buf (lambda (tty)
           (funcall homeroom-stack-command-function tty
                    (concat "export PATH=\"$HOME/.rbenv/shims:$HOME/.rbenv/bin:$PATH\"; cd "
                            (shell-quote-argument (concat "/vagrant/" checkout))
                            " && "
                            (mapconcat #'shell-quote-argument
                                       (append '("env" "DISABLE_SPRING=1") (homeroom-stack--direnv checkout)
                                               (list "bundle" "exec" "rails" task))
                                       " ")))))
    (homeroom-db-branch--then-refresh buf)))

(defun homeroom-db-branch-show ()
  "Show the base and its snapshots, or the fork and its checkpoints."
  (interactive)
  (pcase (homeroom-db-branch--id)
    (`(base . ,name) (homeroom-stack--db-compile (concat "base " name)
                                                 (concat "sudo db-branch base show " (shell-quote-argument name))))
    (`(branch . ,name)
     (let ((n (shell-quote-argument name)))
       (homeroom-stack--db-compile (concat "fork " name)
                                   (format "sudo db-branch branch show %s && echo && sudo db-branch branch checkpoints %s" n n))))))

(defun homeroom-db-branch-reset ()
  "Throw away the fork's changes: back to the snapshot it came from."
  (interactive)
  (let ((fork (homeroom-db-branch--fork)))
    (when (yes-or-no-p (format "Discard every change in %s? " fork))
      (homeroom-db-branch--cli (concat "reset " fork) "branch" "reset" fork))))

(defun homeroom-db-branch-recreate ()
  "Fork the base's newest snapshot again; the fork's changes are lost.
A stack's fork goes through its api's db:branch:recreate, which rewrites
the URL the api reads."
  (interactive)
  (let* ((fork (homeroom-db-branch--fork))
         (stack (homeroom-db-branch--stack-of fork)))
    (when (yes-or-no-p (format "Re-fork %s from the newest snapshot? Its changes are lost. " fork))
      (if stack
          (homeroom-db-branch--rake stack "db:branch:recreate")
        (homeroom-db-branch--cli (concat "recreate " fork) "branch" "recreate" fork)))))

(defun homeroom-db-branch-toggle-pause ()
  "Pause the fork to free its memory, or resume a paused one (same port)."
  (interactive)
  (let ((fork (homeroom-db-branch--fork)))
    (if (equal (alist-get 'status (homeroom-db-branch--branch fork)) "paused")
        (homeroom-db-branch--cli (concat "resume " fork) "branch" "resume" fork)
      (homeroom-db-branch--cli (concat "pause " fork) "branch" "pause" fork))))

(defun homeroom-db-branch-checkpoint (name)
  "Save the fork's current state as checkpoint NAME (empty: the time)."
  (interactive (list (read-string "Checkpoint name (empty for the time): ")))
  (let ((fork (homeroom-db-branch--fork)))
    (apply #'homeroom-db-branch--cli (concat "checkpoint " fork) "branch" "checkpoint" fork
           (and (not (string-empty-p name)) (list "--name" name)))))

(defun homeroom-db-branch-restore ()
  "Put the fork back to a checkpoint; changes since the last one are lost."
  (interactive)
  (let* ((fork (homeroom-db-branch--fork))
         (points (mapcar (lambda (c) (let-alist c
                                       (cons (format "%-24s %s%s" .name .created_at (if .auto "  auto" "")) .name)))
                         (append (json-parse-string
                                  (homeroom-stack--db-output
                                   (concat "sudo db-branch branch checkpoints -o json " (shell-quote-argument fork)))
                                  :object-type 'alist)
                                 nil)))
         (point (cdr (assoc (completing-read (format "Restore %s to: " fork)
                                             (or points (user-error "%s has no checkpoints" fork))
                                             nil t)
                            points))))
    (when (yes-or-no-p (format "Restore %s to %s? Changes after it are lost. " fork point))
      (homeroom-db-branch--cli (concat "restore " fork) "branch" "restore" fork point))))

(defun homeroom-db-branch-extend (ttl)
  "Push the fork's expiry to now + TTL."
  (interactive (list (read-string "Expire in (for example 72h): " "72h")))
  (let ((fork (homeroom-db-branch--fork)))
    (homeroom-db-branch--cli (concat "extend " fork) "branch" "extend" fork ttl)))

(defun homeroom-db-branch-psql ()
  "Open psql on the fork or base at point; the password stays out of argv."
  (interactive)
  (let* ((id (homeroom-db-branch--id))
         (cmd (if (eq (car id) 'branch)
                  (concat "sudo db-branch connect " (shell-quote-argument (cdr id)) " --exec psql")
                (format "psql -h localhost -p %s -U vagrant dashboard_development"
                        (alist-get 'port (seq-find (lambda (b) (equal (alist-get 'name b) (cdr id)))
                                                   (alist-get 'bases homeroom-db-branch--data)))))))
    (homeroom-stack--run (format "*db-branch psql: %s*" (cdr id))
                         (lambda (tty) (append (homeroom-stack--db-argv cmd) (and tty '("-t"))))
                         t)))

;; The VM forwards the fork ports to the Mac's localhost.
(defun homeroom-db-branch--sql-login (id)
  "Login of fork or base ID for psql on the Mac: (USER DATABASE PORT PASSWORD).
The database is the app's; `connect' names postgres."
  (if (eq (car id) 'branch)
      (let-alist (json-parse-string
                  (homeroom-stack--db-output
                   (concat "sudo db-branch connect -o json --reveal " (shell-quote-argument (cdr id))))
                  :object-type 'alist)
        (list .user "dashboard_development" .port .password))
    (list "vagrant" "dashboard_development"
          (alist-get 'port (seq-find (lambda (b) (equal (alist-get 'name b) (cdr id)))
                                     (alist-get 'bases homeroom-db-branch--data)))
          "vagrant")))

(defun homeroom-db-branch--sqli (id)
  "The SQLi buffer on the fork or base ID; start it when it isn't running.
The password goes in through PGPASSWORD, never in argv or the buffer."
  (let ((name (format "db-branch: %s" (cdr id))))
    (if (comint-check-proc (format "*SQL: %s*" name))
        (get-buffer (format "*SQL: %s*" name))
      (pcase-let* ((`(,user ,database ,port ,password) (homeroom-db-branch--sql-login id))
                   (sql-user user) (sql-database database) (sql-server "localhost")
                   (sql-port port) (sql-postgres-login-params nil)
                   (process-environment (cons (concat "PGPASSWORD=" password) process-environment)))
        (save-window-excursion (sql-product-interactive 'postgres name))
        (get-buffer (format "*SQL: %s*" name))))))

(defun homeroom-db-branch-sqli ()
  "Open an SQLi (sql-mode) buffer on the fork or base at point."
  (interactive)
  (pop-to-buffer (homeroom-db-branch--sqli (homeroom-db-branch--id))))

(defun homeroom-db-branch-set-sqli (sql-buf)
  "Point the sql-mode buffer SQL-BUF at the fork or base at point.
Like `sql-set-sqli-buffer': \\[sql-send-paragraph] and friends then go to it."
  (interactive
   (list (read-buffer "Send SQL from buffer: "
                      (seq-find (lambda (b) (eq (buffer-local-value 'major-mode b) 'sql-mode)) (buffer-list))
                      t (lambda (b) (eq (buffer-local-value 'major-mode (get-buffer (if (consp b) (car b) b))) 'sql-mode)))))
  (let ((sqli (homeroom-db-branch--sqli (homeroom-db-branch--id))))
    (with-current-buffer sql-buf
      (sql-set-product 'postgres)
      (setq-local sql-buffer (buffer-name sqli))
      (run-hooks 'sql-set-sqli-hook))
    (message "%s now sends to %s" sql-buf (buffer-name sqli))))

(defun homeroom-db-branch-attach (stack)
  "Point STACK's api at the fork at point, as bin/db-branch-url does."
  (interactive (list (homeroom-db-branch--read-stack "Point stack at this fork: ")))
  (let ((fork (homeroom-db-branch--fork)))
    (homeroom-stack--db-write-url stack (homeroom-db-branch--branch fork))
    (homeroom-db-branch-refresh)))

(defun homeroom-db-branch-flag ()
  "Flag the fork at point for deletion and move down."
  (interactive)
  (let ((fork (homeroom-db-branch--fork)))
    (cl-pushnew fork homeroom-db-branch--flagged :test #'equal)
    (tabulated-list-put-tag "D" t)))

(defun homeroom-db-branch-unflag ()
  "Remove the deletion flag of the row at point and move down."
  (interactive)
  (when-let* ((id (tabulated-list-get-id)))
    (setq homeroom-db-branch--flagged (delete (cdr id) homeroom-db-branch--flagged)))
  (tabulated-list-put-tag "" t))

(defun homeroom-db-branch-flag-orphans ()
  "Flag every fork that no stack's api uses."
  (interactive)
  (let ((ports (mapcar #'car (homeroom-db-branch--stacks-by-port))))
    (dolist (b (alist-get 'branches homeroom-db-branch--data))
      (unless (memq (let-alist b .connection.port) ports)
        (cl-pushnew (alist-get 'name b) homeroom-db-branch--flagged :test #'equal))))
  (tabulated-list-print t)
  (message "%d fork(s) flagged" (length homeroom-db-branch--flagged)))

(defun homeroom-db-branch-delete ()
  "Delete the flagged forks, or the one at point when none are flagged.
A stack's fork also loses its tmp/db-branch.url, so the api uses a local DB
until its next db:prepare."
  (interactive)
  (let* ((forks (or homeroom-db-branch--flagged (list (homeroom-db-branch--fork))))
         (stacks (mapcar (lambda (f) (cons f (homeroom-db-branch--stack-of f))) forks)))
    (when (yes-or-no-p (format "Delete %s and their data? "
                               (mapconcat (lambda (f) (if-let* ((s (cdr f))) (format "%s (stack %s)" (car f) s) (car f)))
                                          stacks ", ")))
      (dolist (f stacks)
        (homeroom-stack--db-output (concat "sudo db-branch branch delete " (shell-quote-argument (car f))))
        (when (cdr f)
          (ignore-errors (delete-file (homeroom-stack--db-url-file (cdr f))))))
      (setq homeroom-db-branch--flagged nil)
      (message "Deleted %s" (mapconcat #'car stacks ", "))
      (homeroom-db-branch-refresh))))

(defun homeroom-db-branch-create (name snapshot)
  "Fork SNAPSHOT of the base at point (or the fork's base) as NAME.
The VM's root owns it.
Worktree tokens can't reach it; attach it to a stack with \\[homeroom-db-branch-attach]."
  (interactive
   (let* ((base (seq-find (lambda (b) (equal (alist-get 'name b) (homeroom-db-branch--base)))
                          (alist-get 'bases homeroom-db-branch--data)))
          (snaps (reverse (mapcar (lambda (s) (alist-get 'name s)) (alist-get 'snapshots base)))))
     (list (read-string "New fork name: ")
           (completing-read "Snapshot: " snaps nil t nil nil (alist-get 'latest_snapshot base)))))
  (homeroom-db-branch--cli (concat "create " name) "branch" "create" name
                           "--base" (homeroom-db-branch--base) "--snapshot" snapshot))

(defun homeroom-db-branch-snapshot (checkout)
  "Snapshot the base; new forks and re-forks start from it.  Runs in api CHECKOUT."
  (interactive (list (homeroom-db-branch--read-checkout "Run db:base:snapshot in api checkout: ")))
  (let ((base (homeroom-db-branch--read-base "Snapshot base: ")))
    (when (yes-or-no-p (format "Snapshot base %s? " base))
      (homeroom-db-branch--rake-in checkout (format "db:base:snapshot[%s]" base)))))

(defun homeroom-db-branch-migrate (checkout)
  "Run api CHECKOUT's migrations on the base, then snapshot it."
  (interactive (list (homeroom-db-branch--read-checkout "Migrate the base with api checkout: ")))
  (let ((base (homeroom-db-branch--read-base "Migrate base: ")))
    (when (yes-or-no-p (format "Migrate base %s with %s's migrations and snapshot it? " base checkout))
      (homeroom-db-branch--rake-in checkout (format "db:base:migrate[%s]" base)))))

(defun homeroom-db-branch-load (checkout tier)
  "Load the base from the TIER dev dump with api CHECKOUT, then snapshot it.
Without a base at point, it asks for one; a new name creates that base."
  (interactive (list (homeroom-db-branch--read-checkout "Load the base with api checkout: ")
                     (completing-read "Tier: " '("minimal" "standard" "full") nil t nil nil "minimal")))
  (let ((base (homeroom-db-branch--read-base "Load base: ")))
    (when (yes-or-no-p (format "Replace base %s with the %s dump? Forks keep their data. " base tier))
      (homeroom-db-branch--rake-in checkout (format "db:base:load[%s,,%s]" tier base)))))

;;; Mode

(defun homeroom-db-branch-vm-menu ()
  "The db menu without a stack: tokens, branches, the base and the pool."
  (interactive)
  (transient-setup 'homeroom-stack-db nil nil :scope nil))


(transient-define-prefix homeroom-db-branch-menu ()
  "Commands of the db-branch table."
  [["Fork at point"
    ("RET" "Show with checkpoints" homeroom-db-branch-show)
    ("r" "Reset to its snapshot" homeroom-db-branch-reset)
    ("n" "Re-fork newest snapshot" homeroom-db-branch-recreate)
    ("p" "Pause / resume" homeroom-db-branch-toggle-pause)
    ("c" "Checkpoint" homeroom-db-branch-checkpoint)
    ("R" "Restore a checkpoint..." homeroom-db-branch-restore)
    ("e" "Extend expiry" homeroom-db-branch-extend)
    ("a" "Point a stack at it" homeroom-db-branch-attach)
    ("s" "psql" homeroom-db-branch-psql)
    ("Q" "SQLi (sql-mode)" homeroom-db-branch-sqli)
    ("b" "Point a sql-mode buffer at it" homeroom-db-branch-set-sqli)]
   ["Delete"
    ("d" "Flag" homeroom-db-branch-flag)
    ("u" "Unflag" homeroom-db-branch-unflag)
    ("O" "Flag orphans" homeroom-db-branch-flag-orphans)
    ("x" "Delete flagged (or at point)" homeroom-db-branch-delete)]
   ["Base"
    ("+" "New fork of it" homeroom-db-branch-create)
    ("S" "Snapshot" homeroom-db-branch-snapshot)
    ("M" "Migrate and snapshot" homeroom-db-branch-migrate)
    ("L" "Load from dump" homeroom-db-branch-load)]
   ["VM"
    ("g" "Refresh" homeroom-db-branch-refresh)
    ("t" "Tokens, branches, pool..." homeroom-db-branch-vm-menu)
    ("z" "Pool status" (lambda () (interactive)
                         (homeroom-stack--db-compile
                          "pool" "sudo zpool status -x tank; sudo zfs list -t all -o name,used,refer -r tank")))]])

(defvar-keymap homeroom-db-branch-mode-map
  :parent tabulated-list-mode-map
  "?" #'homeroom-db-branch-menu
  "h" #'homeroom-db-branch-menu
  "RET" #'homeroom-db-branch-show
  "g" #'homeroom-db-branch-refresh
  "r" #'homeroom-db-branch-reset
  "n" #'homeroom-db-branch-recreate
  "p" #'homeroom-db-branch-toggle-pause
  "c" #'homeroom-db-branch-checkpoint
  "R" #'homeroom-db-branch-restore
  "e" #'homeroom-db-branch-extend
  "a" #'homeroom-db-branch-attach
  "s" #'homeroom-db-branch-psql
  "Q" #'homeroom-db-branch-sqli
  "b" #'homeroom-db-branch-set-sqli
  "d" #'homeroom-db-branch-flag
  "u" #'homeroom-db-branch-unflag
  "O" #'homeroom-db-branch-flag-orphans
  "x" #'homeroom-db-branch-delete
  "+" #'homeroom-db-branch-create
  "S" #'homeroom-db-branch-snapshot
  "M" #'homeroom-db-branch-migrate
  "L" #'homeroom-db-branch-load
  "t" #'homeroom-db-branch-vm-menu)

(define-derived-mode homeroom-db-branch-mode tabulated-list-mode "db-branch"
  "Bases and forks in the db VM.
\\{homeroom-db-branch-mode-map}"
  (setq tabulated-list-format [("Name" 30 nil) ("Status" 8 nil) ("Snapshot" 22 nil)
                               ("Port" 6 nil) ("Used" 8 nil) ("Size" 8 nil)
                               ("Stack" 22 nil) ("Owner" 24 nil) ("Age" 5 nil)
                               ("Expires / runtime" 0 nil)]
        tabulated-list-padding 2
        tabulated-list-sort-key nil
        tabulated-list-printer #'homeroom-db-branch--print-entry)
  (setq-local revert-buffer-function (lambda (&rest _) (homeroom-db-branch-refresh)))
  (tabulated-list-init-header))

;; Spacemacs: evilified state, so hjkl/gg/G// move.  The keys it shadows
;; move: h menu → H, g refresh → gr, n re-fork → F.  Without Spacemacs,
;; plain emacs state keeps the map as is.
(with-eval-after-load 'evil
  (evil-set-initial-state 'homeroom-db-branch-mode 'emacs))
(with-eval-after-load 'evil-evilified-state
  ;; eval: the macro only exists once Spacemacs has loaded it
  (eval '(evilified-state-evilify-map homeroom-db-branch-mode-map
           :mode homeroom-db-branch-mode
           :bindings
           "H" #'homeroom-db-branch-menu
           "gr" #'homeroom-db-branch-refresh
           "F" #'homeroom-db-branch-recreate)
        t))

;;;###autoload
(defun homeroom-db-branch-list ()
  "Table of the db VM's bases and forks, and the stacks that use them."
  (interactive)
  (let ((buf (get-buffer-create homeroom-db-branch--buffer)))
    (pop-to-buffer buf)
    (unless (derived-mode-p 'homeroom-db-branch-mode)
      (homeroom-db-branch-mode))
    (homeroom-db-branch--fetch buf)))

(provide 'homeroom-db-branch)
;;; homeroom-db-branch.el ends here
