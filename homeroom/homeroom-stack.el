;;; homeroom-stack.el --- Run vagrant-devenv worktree stacks from Emacs -*- lexical-binding: t; -*-

;; SPIKE.  List, start and stop the stacks in vagrant-devenv/worktrees.
;; Entry points: `homeroom-stack-list' and `homeroom-stack-dispatch'.

;;; Code:

(require 'transient)
(require 'tabulated-list)
(require 'seq)
(require 'ansi-color)

(declare-function vterm-other-window "vterm")
(declare-function ghostel-exec "ghostel")
(declare-function evil-set-initial-state "evil-core")
(defvar vterm-shell)
(defvar vterm-kill-buffer-on-exit)

(defgroup homeroom-stack nil
  "Run vagrant-devenv worktree stacks."
  :group 'tools)

(defcustom homeroom-stack-root "~/Projects/vagrant-devenv/"
  "Host checkout of vagrant-devenv, bind-mounted at /vagrant."
  :type 'directory)

(defcustom homeroom-stack-container "homeroom-docker"
  "Container `homeroom-stack-docker-command' execs into."
  :type 'string)

(defcustom homeroom-stack-command-function #'homeroom-stack-docker-command
  "Function of (TTY SHELL-COMMAND) returning argv that runs it in the VM.
TTY non-nil means allocate a pseudo-terminal.  Called with
`default-directory' bound to `homeroom-stack-root'."
  :type '(choice (function-item homeroom-stack-docker-command)
                 (function-item homeroom-stack-vagrant-command)
                 function))

(defcustom homeroom-stack-runner 'comint
  "Where start.sh output goes.
`compile' uses compilation-mode, and vterm when --debug is on."
  :type '(choice (const comint) (const vterm) (const compile) (const ghostel)))

(defcustom homeroom-stack-args-file (locate-user-emacs-file "homeroom-stack-args.eld")
  "File remembering the last start options of each stack."
  :type 'file)

(defconst homeroom-stack--list-buffer "*homeroom-stacks*")

;;; Running things in the VM

(defun homeroom-stack-docker-command (tty cmd)
  "Argv running CMD in `homeroom-stack-container', with a pty if TTY."
  ;; docker exec leaves USER/LOGNAME unset; .envrc files branch on $USER
  `("docker" "exec" ,(if tty "-it" "-i") "-u" "vagrant"
    "-e" "SHELL=/bin/bash" "-e" "USER=vagrant" "-e" "LOGNAME=vagrant"
    ,homeroom-stack-container "bash" "-lc" ,cmd))

(defun homeroom-stack-vagrant-command (tty cmd)
  "Argv running CMD through `vagrant ssh', with a pty if TTY."
  `("vagrant" "ssh" "--" ,@(and tty '("-t")) ,cmd))

(defun homeroom-stack--script-argv (tty prefix script &rest args)
  "Argv running worktrees/SCRIPT with ARGS in the VM.
PREFIX is a list of words run before the script, such as \"env\" \"K=V\";
it goes inside the remote command so the login shell's profile can't
reset what it sets."
  (funcall homeroom-stack-command-function tty
           (mapconcat #'shell-quote-argument
                      (append prefix (cons (concat "/vagrant/worktrees/" script) args))
                      " ")))

(defun homeroom-stack--direnv (dir &optional name)
  "Words that run a command under DIR's .envrc: direnv exec, or nil.
DIR is relative to `homeroom-stack-root'.  Nil when DIR has no .envrc, or
when stack NAME's config sets USE_DIRENV=false.  A blocked .envrc stops
the command with direnv's error; run `direnv allow' there."
  (and (not (equal (and name (homeroom-stack--get name "USE_DIRENV")) "false"))
       (file-exists-p (expand-file-name ".envrc" (expand-file-name dir homeroom-stack-root)))
       '("direnv" "exec" ".")))

(defun homeroom-stack--refresh-list (&rest _)
  (when-let* ((buf (get-buffer homeroom-stack--list-buffer)))
    (with-current-buffer buf (revert-buffer))))

;;; Stack configs

(defun homeroom-stack--path (&rest parts)
  (expand-file-name (apply #'file-name-concat "worktrees" parts) homeroom-stack-root))

(defun homeroom-stack-names ()
  "Stack names, from worktrees/configs/*.env."
  (mapcar #'file-name-base
          (directory-files (homeroom-stack--path "configs") nil "\\.env\\'")))

(defun homeroom-stack-config (name)
  "Alist of KEY . VALUE from stack NAME's .env file."
  (with-temp-buffer
    (insert-file-contents (homeroom-stack--path "configs" (concat name ".env")))
    (let (alist)
      (while (re-search-forward "^\\([A-Z_][A-Z0-9_]*\\)=\\(.*\\)$" nil t)
        (push (cons (match-string 1) (match-string 2)) alist))
      alist)))

(defun homeroom-stack--get (name key)
  "Value of KEY in stack NAME's config, nil when unset or empty."
  (let ((value (cdr (assoc key (homeroom-stack-config name)))))
    (and value (not (string-empty-p value)) value)))

(defun homeroom-stack--at-directory ()
  "Stack whose API, frontend or e2e dir contains `default-directory'."
  (let ((dir (expand-file-name default-directory)))
    (seq-find (lambda (name)
                (seq-some (lambda (key)
                            (when-let* ((d (homeroom-stack--get name key)))
                              (string-prefix-p
                               (file-name-as-directory (expand-file-name d homeroom-stack-root))
                               dir)))
                          '("API_DIR" "FRONTEND_DIR" "E2E_DIR")))
              (homeroom-stack-names))))

(defun homeroom-stack--current ()
  "Stack to act on: the open menu's, the list row's, or read one."
  (or (transient-scope '(homeroom-stack-dispatch homeroom-stack-start homeroom-stack-stop
                         homeroom-stack-e2e homeroom-stack-console homeroom-stack-majutsu
                         homeroom-stack-shell homeroom-stack-db))
      (and (derived-mode-p 'homeroom-stack-list-mode) (tabulated-list-get-id))
      (completing-read "Stack: " (homeroom-stack-names) nil t nil nil
                       (homeroom-stack--at-directory))))

;;; Status

(defconst homeroom-stack--pids-probe
  "cd /vagrant/worktrees/pids 2>/dev/null || exit 0
ports=$(awk 'NR == FNR { sid[$1] = $2; next } { print sid[$1], $2 }' \\
  <(ps -eo pid=,sid=) \\
  <(ss -tlnpH 2>/dev/null | awk '{ n = split($4, a, \":\"); s = $0
      while (match(s, /pid=[0-9]+/)) { print substr(s, RSTART + 4, RLENGTH - 4), a[n]; s = substr(s, RSTART + RLENGTH) } }') \\
  | sort -k2,2n)
for f in *.pid; do
  [ -f \"$f\" ] || continue
  p=$(cat \"$f\")
  if kill -0 \"$p\" 2>/dev/null; then
    echo \"${f%.pid} up $(echo \"$ports\" | awk -v p=\"$p\" '$1 == p { print $2; exit }')\"
  else
    echo \"${f%.pid} dead\"
  fi
done"
  "Prints \"<stack>-<service> up [PORT]|dead\" for every pid file.
start.sh runs each service under setsid, so PORT is the lowest TCP
port any process of the pid's session listens on.")

;; ponytail: pid files only; a port held without a pid file (status.sh's
;; "orphan?") shows as stopped.  Add an lsof pass if that bites.
(defun homeroom-stack--pid-states ()
  "Hash of \"<stack>-<service>\" to (STATE PORT), in one VM call.
STATE is \"up\" or \"dead\"; PORT is the live listening port or nil."
  (let ((default-directory (expand-file-name homeroom-stack-root))
        (states (make-hash-table :test #'equal)))
    (dolist (line (apply #'process-lines-ignore-status
                         (funcall homeroom-stack-command-function nil
                                  homeroom-stack--pids-probe)))
      (when (string-match "\\`\\(\\S-+\\) \\(up\\|dead\\) ?\\([0-9]*\\)\\'" line)
        (puthash (match-string 1 line)
                 (list (match-string 2 line)
                       (let ((port (match-string 3 line)))
                         (unless (string-empty-p port) port)))
                 states)))
    states))

(defun homeroom-stack--state (states key)
  (pcase (car (gethash key states))
    ("up" (propertize "running" 'face 'success))
    ("dead" (propertize "dead" 'face 'error))
    (_ (propertize "stopped" 'face 'shadow))))

(defun homeroom-stack--ports (states name)
  "Configured \"RAILS/FRONTEND\" ports of NAME, plus the live ones when
they differ (start.sh --reuse-ports runs on 3000/8080)."
  (let* ((cfg (list (homeroom-stack--get name "RAILS_PORT")
                    (homeroom-stack--get name "FRONTEND_PORT")))
         (live (list (cadr (gethash (concat name "-rails") states))
                     (cadr (gethash (concat name "-frontend") states))))
         (shown (format "%s/%s" (or (nth 0 cfg) "") (or (nth 1 cfg) ""))))
    (if (seq-every-p #'identity
                     (seq-mapn (lambda (c l) (or (null l) (equal c l))) cfg live))
        shown
      (propertize (format "%s → %s/%s" shown (or (nth 0 live) "-") (or (nth 1 live) "-"))
                  'face 'warning
                  'help-echo "Configured ports → ports the running services listen on"))))

(defun homeroom-stack--workers (states name)
  "\"UP/TOTAL\" worker processes of stack NAME, or \"\" without workers."
  (let ((re (concat "\\`" (regexp-quote name) "-w[1-9]-"))
        (up 0) (total 0))
    (maphash (lambda (key state)
               (when (string-match-p re key)
                 (setq total (1+ total))
                 (when (equal (car state) "up") (setq up (1+ up)))))
             states)
    (if (zerop total) "" (format "%d/%d" up total))))

(defun homeroom-stack--entries ()
  (let ((states (homeroom-stack--pid-states)))
    (mapcar
     (lambda (name)
       (let ((get (lambda (key) (or (homeroom-stack--get name key) ""))))
         (list name
               (vector name
                       (funcall get "SLOT")
                       (homeroom-stack--state states (concat name "-rails"))
                       (homeroom-stack--state states (concat name "-frontend"))
                       (homeroom-stack--state states (concat name "-sidekiq"))
                       (homeroom-stack--workers states name)
                       (homeroom-stack--ports states name)
                       (funcall get "API_DIR")
                       (funcall get "FRONTEND_DIR")))))
     (homeroom-stack-names))))

(defun homeroom-stack--slot< (a b)
  (< (string-to-number (aref (cadr a) 1)) (string-to-number (aref (cadr b) 1))))

(defvar-local homeroom-stack--expanded nil
  "Stacks whose details show under their row.")

(defun homeroom-stack--details (name)
  "Lines describing stack NAME's checkouts.
A checkout setup.sh would not have picked (<repo>-NAME) shows in
`warning'; one that is not on disk shows in `error'.  A db line
follows with the fork the api reports using."
  (concat
   (mapconcat
    (lambda (repo)
      (let* ((dir (homeroom-stack--get name (concat (upcase repo) "_DIR")))
             (default (concat repo "-" name)))
        (format "    %-9s %s\n" repo
                (cond ((null dir) (propertize "none" 'face 'shadow))
                      ((not (file-directory-p (expand-file-name dir homeroom-stack-root)))
                       (propertize (concat dir "  (missing)") 'face 'error))
                      ((equal dir default) dir)
                      (t (propertize (format "%s  (setup.sh default: %s)" dir default)
                                     'face 'warning))))))
    '("api" "frontend" "e2e")
    "")
   (format "    %-9s %s\n" "db" (homeroom-stack--fork-report-text name))))

;;; Fork in use, as the api reports it

(defvar homeroom-stack--fork-reports (make-hash-table :test #'equal)
  "Stack name to (STATE . TEXT): STATE is `checking', `done' or `failed'.")

(defun homeroom-stack--fork-report-text (name)
  (pcase (gethash name homeroom-stack--fork-reports)
    (`(checking . ,_) (propertize "checking…" 'face 'shadow))
    (`(done . ,text) text)
    (`(failed . ,text) (propertize text 'face 'error))
    (_ (propertize "not checked" 'face 'shadow))))

(defun homeroom-stack--fork-report-argv (name)
  "Argv asking stack NAME's api which db-branch fork it uses.
Runs in the API dir with the env Rails gets there: its .envrc, then the
env options it was last started with.  A
DATABASE_URL that hides the fork from Rails hides it here too."
  (let ((api (concat "/vagrant/" (homeroom-stack--get name "API_DIR")))
        (start-env (homeroom-stack--env-prefix
                    (concat name ".fork-report")
                    (homeroom-stack--saved-args 'homeroom-stack-start name))))
    (funcall homeroom-stack-command-function nil
             (concat "export PATH=\"$HOME/.rbenv/shims:$HOME/.rbenv/bin:$PATH\"; cd "
                     (shell-quote-argument api) " && "
                     (mapconcat
                      #'shell-quote-argument
                      (append (list "env" (concat "BUNDLE_GEMFILE=" api "/Gemfile") "DISABLE_SPRING=1")
                              (homeroom-stack--direnv (homeroom-stack--get name "API_DIR") name)
                              start-env
                              '("bundle" "exec" "rails" "runner"
                                "DbBranch::Fork.new(output: $stdout).report_fork_in_use"))
                      " ")))))

(defun homeroom-stack--check-fork (name)
  "Ask stack NAME's api, in the background, which fork it uses."
  (when (and (homeroom-stack--get name "API_DIR")
             (not (eq (car (gethash name homeroom-stack--fork-reports)) 'checking)))
    (puthash name '(checking) homeroom-stack--fork-reports)
    (let* ((default-directory (expand-file-name homeroom-stack-root))
           (out (generate-new-buffer (format " *stack-fork %s*" name)))
           (err (generate-new-buffer (format " *stack-fork %s stderr*" name)))
           ;; own pipe, so Emacs's "Process ... finished" note stays out of ERR
           (err-pipe (make-pipe-process :name (concat "stack-fork-stderr-" name)
                                        :buffer err :sentinel #'ignore :noquery t)))
      (make-process
       :name (concat "stack-fork-" name)
       :buffer out
       :stderr err-pipe
       :noquery t
       :command (homeroom-stack--fork-report-argv name)
       :sentinel (lambda (proc _event)
                   (unless (process-live-p proc)
                     (puthash name (homeroom-stack--fork-report-result proc out err)
                              homeroom-stack--fork-reports)
                     (kill-buffer out)
                     (kill-buffer err)
                     (homeroom-stack--reprint-list)))))))

(defun homeroom-stack--fork-report-result (proc out err)
  "(STATE . TEXT) from the finished runner PROC's OUT and ERR buffers."
  (let ((report (with-current-buffer out
                  (goto-char (point-min))
                  (and (re-search-forward "^Using the db-branch fork.*$" nil t)
                       (match-string 0)))))
    (cond (report (cons 'done report))
          ((zerop (process-exit-status proc))
           (cons 'done "no fork in use: DATABASE_URL or DEV_DATABASE_URL is set, or there is no tmp/db-branch.url"))
          (t (cons 'failed
                   (with-current-buffer err
                     (goto-char (point-min))
                     (truncate-string-to-width
                      (string-trim
                       (ansi-color-filter-apply
                       (if (re-search-forward "^.*([A-Z][A-Za-z:]*Error[A-Za-z]*)$" nil t)
                           (match-string 0)
                         (car (last (split-string (buffer-string) "\n" t))))))
                      200 nil nil "…")))))))

(defun homeroom-stack--reprint-list ()
  "Reprint the stack list from the entries it already has; no VM call."
  (when-let* ((buf (get-buffer homeroom-stack--list-buffer)))
    (with-current-buffer buf (tabulated-list-print t))))

(defun homeroom-stack--print-entry (id cols)
  "Print the row, then ID's details when it is expanded."
  (tabulated-list-print-entry id cols)
  (when (member id homeroom-stack--expanded)
    ;; same properties as the row, so the stack commands work on these lines
    (insert (propertize (homeroom-stack--details id)
                        'tabulated-list-id id 'tabulated-list-entry cols))))

(defun homeroom-stack-toggle-details ()
  "Show or hide the details of the stack at point."
  (interactive)
  (let ((id (or (tabulated-list-get-id) (user-error "No stack here"))))
    (setq homeroom-stack--expanded
          (if (member id homeroom-stack--expanded)
              (delete id homeroom-stack--expanded)
            (progn (homeroom-stack--check-fork id)
                   (cons id homeroom-stack--expanded))))
    ;; reprint from the entries already fetched; no VM call
    (tabulated-list-print t)))

(defvar-keymap homeroom-stack-list-mode-map
  :parent tabulated-list-mode-map
  "TAB" #'homeroom-stack-toggle-details
  "?" #'homeroom-stack-dispatch
  "h" #'homeroom-stack-dispatch
  "s" #'homeroom-stack-start
  "k" #'homeroom-stack-stop
  "t" #'homeroom-stack-e2e
  "C" #'homeroom-stack-console
  "j" #'homeroom-stack-majutsu
  "T" #'homeroom-stack-shell
  "d" #'homeroom-stack-db
  "N" #'homeroom-stack-new
  "D" #'homeroom-stack-forget
  "c" #'homeroom-stack-visit-config
  "l" #'homeroom-stack-visit-log
  "RET" #'homeroom-stack-visit-api
  "f" #'homeroom-stack-visit-frontend
  "b" #'homeroom-stack-browse-frontend)

(defconst homeroom-stack--columns
  '(("Stack" t) ("Slot" homeroom-stack--slot<)
    ("Rails" t) ("Frontend" t) ("Sidekiq" t) ("Workers" t)
    ("Ports" nil) ("API dir" t) ("Frontend dir" t))
  "Column names and sort predicates of the stack list.")

(defun homeroom-stack--fit-format (entries)
  "Size each column to its widest cell in ENTRIES, with a 3-space gap.
Fixed widths let long stack names and dirs run into the next column."
  (let ((last (1- (length homeroom-stack--columns))))
    (setq tabulated-list-format
          (vconcat
           (seq-map-indexed
            (lambda (col i)
              (list (car col)
                    (if (= i last) 0
                      (apply #'max (string-width (car col))
                             (mapcar (lambda (e) (string-width (aref (cadr e) i)))
                                     entries)))
                    (cadr col)
                    :pad-right 3))
            homeroom-stack--columns)))
    (tabulated-list-init-header)))

(define-derived-mode homeroom-stack-list-mode tabulated-list-mode "Stacks"
  "Stacks in vagrant-devenv/worktrees/configs.
\\{homeroom-stack-list-mode-map}"
  (setq tabulated-list-sort-key '("Slot")
        tabulated-list-printer #'homeroom-stack--print-entry)
  (add-hook 'tabulated-list-revert-hook
            (lambda ()
              (setq tabulated-list-entries (homeroom-stack--entries))
              (homeroom-stack--fit-format tabulated-list-entries)
              (mapc #'homeroom-stack--check-fork homeroom-stack--expanded))
            nil t)
  (homeroom-stack--fit-format nil))

;; Spacemacs: evilified state, so hjkl/gg/G// move.  The keys they shadow
;; move to capitals (k stop → K, j majutsu → J, l log → L, h → H).
;; Without Spacemacs, plain emacs state keeps the map as is.
(with-eval-after-load 'evil
  (evil-set-initial-state 'homeroom-stack-list-mode 'emacs))
(with-eval-after-load 'evil-evilified-state
  ;; eval: the macro only exists once Spacemacs has loaded it
  (eval '(evilified-state-evilify-map homeroom-stack-list-mode-map
           :mode homeroom-stack-list-mode
           :bindings
           ;; in a terminal, evilified binds C-i (= TAB) to evil-jump-forward
           (kbd "TAB") #'homeroom-stack-toggle-details
           "J" #'homeroom-stack-majutsu
           "K" #'homeroom-stack-stop
           "L" #'homeroom-stack-visit-log
           "H" #'homeroom-stack-dispatch
           "N" #'homeroom-stack-new
           "gr" #'revert-buffer)
        t))

;;;###autoload
(defun homeroom-stack-list ()
  "List vagrant-devenv stacks and the state of their services."
  (interactive)
  (pop-to-buffer (get-buffer-create homeroom-stack--list-buffer))
  (unless (derived-mode-p 'homeroom-stack-list-mode)
    (homeroom-stack-list-mode))
  (revert-buffer))

;;; Start

(defun homeroom-stack--read-args-file ()
  (when (file-exists-p homeroom-stack-args-file)
    (with-temp-buffer
      (insert-file-contents homeroom-stack-args-file)
      (and (> (buffer-size) 0) (read (current-buffer))))))

(defun homeroom-stack--saved-args (command name)
  "Last ARGS used with transient COMMAND on stack NAME."
  (alist-get (cons command name) (homeroom-stack--read-args-file) nil nil #'equal))

(defun homeroom-stack--save-args (command name args)
  (let ((all (homeroom-stack--read-args-file)))
    (setf (alist-get (cons command name) all nil nil #'equal) args)
    (with-temp-file homeroom-stack-args-file
      (prin1 all (current-buffer)))))

(defun homeroom-stack--init-saved-args (obj)
  "Transient :init-value restoring OBJ's last args for its stack."
  (oset obj value (homeroom-stack--saved-args (oref obj command) (oref obj scope))))

(transient-define-group homeroom-stack--env-group
  ["Environment"
   ("-E" "Env (NAME=VALUE ...)" "--env=")
   ("-H" "Env file, sourced on the host" "--host-env-file="
    :reader transient-read-existing-file)
   ("-V" "Env file, sourced in the VM" "--vm-env-file="
    :reader transient-read-existing-file)])

(defconst homeroom-stack--env-arg-re "\\`--\\(env\\|host-env-file\\|vm-env-file\\)="
  "Args of `homeroom-stack--env-group', which never reach the scripts.")

(defun homeroom-stack--start-env (args)
  "\"NAME=VALUE\" strings from the --env= option in transient ARGS."
  (let ((env (split-string-and-unquote (or (transient-arg-value "--env=" args) ""))))
    (dolist (pair env env)
      (unless (string-match-p "\\`[A-Za-z_][A-Za-z0-9_]*=" pair)
        (user-error "Env entry %S is not NAME=VALUE" pair)))))

(defun homeroom-stack--host-env (file)
  "\"NAME=VALUE\" strings for the variables FILE sets when bash sources it here."
  (with-temp-buffer
    (let ((status (call-process
                   "bash" nil (list t nil) nil "--noprofile" "--norc" "-c"
                   "env -0; printf '\\0--\\0'; set -a; . \"$1\" >/dev/null || exit; env -0"
                   "_" (expand-file-name file))))
      (unless (eql status 0)
        (user-error "Sourcing %s on the host failed (exit %s)" file status)))
    (pcase-let ((`(,before ,after)
                 (split-string (buffer-string) "\0--\0")))
      (let ((old (split-string before "\0" t)))
        (seq-remove (lambda (pair) (or (member pair old) (string-prefix-p "_=" pair)))
                    (split-string after "\0" t))))))

(defun homeroom-stack--stage-vm-env (tag file)
  "Copy FILE to the shared mount as TAG.vm-env; return its path in the VM."
  (let ((staged (homeroom-stack--path "pids" (concat tag ".vm-env"))))
    (copy-file (expand-file-name file) staged t)
    (set-file-modes staged #o600)
    (concat "/vagrant/worktrees/pids/" tag ".vm-env")))

(defun homeroom-stack--env-prefix (tag args)
  "Words that set the env from transient ARGS before the command they precede.
TAG names the staged VM env file.  Precedence: host env file < VM env
file < --env."
  (let ((host-file (transient-arg-value "--host-env-file=" args))
        (vm-file (transient-arg-value "--vm-env-file=" args))
        (env (homeroom-stack--start-env args)))
    (append
     (when-let* ((host (and host-file (homeroom-stack--host-env host-file))))
       (cons "env" host))
     (and vm-file
          (list "bash" "-c" "set -a; . \"$1\" || exit; set +a; shift; exec \"$@\"" "_"
                (homeroom-stack--stage-vm-env tag vm-file)))
     (and env (cons "env" env)))))

(defun homeroom-stack--start-flags (args)
  "Turn transient ARGS into start.sh's argv."
  (let ((key (transient-arg-value "--load-test-key=" args)))
    (mapcan (lambda (arg)
              (cond ((string-prefix-p "--load-test-key=" arg) nil)
                    ((string-match-p homeroom-stack--env-arg-re arg) nil)
                    ((equal arg "--load-testing") (if key (list arg key) (list arg)))
                    ((string-match "\\`\\(--[a-z0-9-]+\\)=\\(.*\\)\\'" arg)
                     (list (match-string 1 arg) (match-string 2 arg)))
                    (t (list arg))))
            args)))

(defun homeroom-stack--run (bufname make-argv &optional interactive)
  "Run (MAKE-ARGV TTY) in BUFNAME, a `homeroom-stack-runner' buffer.
INTERACTIVE non-nil needs a terminal, so the `compile' runner uses vterm."
  (let* ((default-directory (expand-file-name homeroom-stack-root))
         (runner (if (and interactive (eq homeroom-stack-runner 'compile))
                     'vterm
                   homeroom-stack-runner))
         (argv (funcall make-argv (not (eq runner 'compile))))
         (old (get-buffer bufname)))
    (when old
      (when (and (process-live-p (get-buffer-process old))
                 (not (yes-or-no-p (format "%s is still running; kill it? " bufname))))
        (user-error "Aborted"))
      (let (kill-buffer-query-functions) (kill-buffer old)))
    (pcase runner
      ('comint
       (pop-to-buffer (apply #'make-comint-in-buffer bufname (get-buffer-create bufname)
                             (car argv) nil (cdr argv))))
      ('vterm
       (require 'vterm)
       (let ((vterm-shell (mapconcat #'shell-quote-argument argv " "))
             (vterm-kill-buffer-on-exit nil))
         (vterm-other-window bufname)))
      ('ghostel
       (require 'ghostel)
       (let ((buf (get-buffer-create bufname)))
         ;; display first so ghostel sizes the pty to the window
         (pop-to-buffer buf)
         (ghostel-exec buf (car argv) (cdr argv))))
      ('compile
       (require 'ansi-color)
       (with-current-buffer (compilation-start (mapconcat #'shell-quote-argument argv " ")
                                               nil (lambda (_) bufname))
         (add-hook 'compilation-filter-hook #'ansi-color-compilation-filter nil t))))
    (when-let* ((proc (get-buffer-process bufname)))
      (add-function :after (process-sentinel proc) #'homeroom-stack--refresh-list))))

(defun homeroom-stack--do-start (args)
  "Start the menu's stack with ARGS and remember them for next time."
  (interactive (list (transient-args 'homeroom-stack-start)))
  (let* ((name (transient-scope 'homeroom-stack-start))
         (prefix (homeroom-stack--env-prefix (concat name ".start") args))
         (flags (homeroom-stack--start-flags args)))
    (homeroom-stack--save-args 'homeroom-stack-start name args)
    (homeroom-stack--run (format "*stack: %s*" name)
                         (lambda (tty)
                           (apply #'homeroom-stack--script-argv tty prefix "start.sh" name flags))
                         (member "--debug" flags))))

;;;###autoload (autoload 'homeroom-stack-start "homeroom-stack" nil t)
(transient-define-prefix homeroom-stack-start (name)
  "Start a stack with start.sh, remembering the options per stack."
  :init-value #'homeroom-stack--init-saved-args
  [:description (lambda () (format "start.sh %s" (transient-scope)))
   ["Services"
    ("-o" "Only one service" "--only=" :choices ("rails" "frontend" "sidekiq"))
    ("-F" "No frontend" "--no-frontend")
    ("-S" "With Sidekiq" "--with-sidekiq")
    ("-d" "Debug (Rails in foreground)" "--debug")
    ("-r" "Reuse ports 3000/8080" "--reuse-ports")]
   ["Testing"
    ("-e" "E2E mode" "--e2e")
    ("-w" "E2E workers" "--workers=" :choices ("1" "2" "3" "4" "5" "6" "7" "8" "9"))
    ("-l" "Load testing" "--load-testing")
    ("-k" "Load test key" "--load-test-key=")]
   homeroom-stack--env-group]
  [("s" "Start" homeroom-stack--do-start)]
  (interactive (list (homeroom-stack--current)))
  (transient-setup 'homeroom-stack-start nil nil :scope name))

;;; E2E

(defun homeroom-stack--e2e-dir (name)
  (or (homeroom-stack--get name "E2E_DIR")
      (user-error "%s has no e2e worktree; add one with setup.sh api <branch> --e2e" name)))

(defun homeroom-stack--read-e2e-files (prompt initial-input _history)
  "Read spec files of the menu's e2e worktree, relative to its root."
  (let* ((root (file-name-as-directory
                (expand-file-name (homeroom-stack--e2e-dir (transient-scope 'homeroom-stack-e2e))
                                  homeroom-stack-root)))
         (specs (mapcar (lambda (f) (file-relative-name f root))
                        (directory-files-recursively (expand-file-name "tests" root)
                                                     "\\.test\\.ts\\'")))
         (here (and buffer-file-name (string-prefix-p root buffer-file-name)
                    (file-relative-name buffer-file-name root)))
         (files (completing-read-multiple
                 prompt specs nil t
                 (if initial-input (string-replace " " "," initial-input) here))))
    (and files (string-join files " "))))

(defun homeroom-stack--e2e-argv (name tty prefix args)
  "Argv running the e2e suite of stack NAME with transient ARGS.
direnv loads the worktree's .envrc (its URLs and workers file) first,
so PREFIX's variables override it."
  (let ((files (split-string (or (transient-arg-value "--files=" args) "")))
        (flags (seq-remove (lambda (arg)
                             (or (string-match-p homeroom-stack--env-arg-re arg)
                                 (string-prefix-p "--files=" arg)))
                           args)))
    (funcall homeroom-stack-command-function tty
             (concat "cd " (shell-quote-argument (concat "/vagrant/" (homeroom-stack--e2e-dir name)))
                     " && "
                     (mapconcat #'shell-quote-argument
                                (append (homeroom-stack--direnv (homeroom-stack--e2e-dir name) name) prefix
                                        '("npm" "run" "test" "--") files flags)
                                " ")))))

(defun homeroom-stack--do-e2e (args)
  "Run the menu's stack's e2e suite with ARGS and remember them for next time."
  (interactive (list (transient-args 'homeroom-stack-e2e)))
  (let* ((name (transient-scope 'homeroom-stack-e2e))
         (prefix (homeroom-stack--env-prefix (concat name ".e2e") args)))
    (homeroom-stack--e2e-dir name)
    (homeroom-stack--save-args 'homeroom-stack-e2e name args)
    (homeroom-stack--run (format "*stack-e2e: %s*" name)
                         (lambda (tty) (homeroom-stack--e2e-argv name tty prefix args)))))

;;;###autoload (autoload 'homeroom-stack-e2e "homeroom-stack" nil t)
(transient-define-prefix homeroom-stack-e2e (name)
  "Run a stack's e2e suite (npm run test), remembering the options per stack.
The stack must be running with --e2e or --workers."
  :init-value #'homeroom-stack--init-saved-args
  [:description (lambda () (format "e2e %s" (transient-scope)))
   ["Select"
    ("-f" "Files (all when empty)" "--files=" :reader homeroom-stack--read-e2e-files)
    ("-g" "Grep" "--grep=")
    ("-G" "Grep, fixed string" "--fgrep=")]
   ["Run"
    ("-w" "Workers" "--workers=" :choices ("1" "2" "3" "4" "5" "6" "7" "8" "9"))
    ("-r" "Retries" "--retries=")
    ("-k" "Keep snapshots" "--no-purge-snapshots")
    ("-c" "Capture server logs" "--capture-server-logs")
    ("-b" "Browser logs" "--browser-logs")]
   homeroom-stack--env-group]
  [("t" "Run tests" homeroom-stack--do-e2e)]
  (interactive (list (homeroom-stack--current)))
  (transient-setup 'homeroom-stack-e2e nil nil :scope name))

;;; Console

(defun homeroom-stack--console-argv (name tty prefix args &optional command)
  "Argv running COMMAND (default rails console) in stack NAME's API dir.
Sets the env start.sh gives Rails (REDIS_URL, HOST, ...), then lets the
stack's .envrc override it, then PREFIX overrides both."
  (let* ((get (lambda (key) (homeroom-stack--get name key)))
         (rails (homeroom-stack--live-port name "rails" "RAILS_PORT"))
         (frontend (homeroom-stack--live-port name "frontend" "FRONTEND_PORT"))
         (api (concat "/vagrant/" (funcall get "API_DIR"))))
    (funcall homeroom-stack-command-function tty
             (concat "export PATH=\"$HOME/.rbenv/shims:$HOME/.rbenv/bin:$PATH\"; cd "
                     (shell-quote-argument api) " && "
                     (mapconcat
                      #'shell-quote-argument
                      (append
                       (list "env"
                             (format "REDIS_URL=redis://localhost:6379/%s" (funcall get "REDIS_DB"))
                             (concat "BUNDLE_GEMFILE=" api "/Gemfile")
                             "DISABLE_SPRING=1"
                             (concat "HOST=http://localhost:" frontend)
                             (concat "API_HOST=http://localhost:" rails)
                             (concat "CLIENT_PORT=" frontend))
                       (and (member "--e2e" args) '("E2E_TESTING=ON"))
                       (homeroom-stack--direnv (funcall get "API_DIR") name)
                       prefix
                       (or command
                           (append '("bundle" "exec" "rails" "console")
                                   (and (member "--sandbox" args) '("--sandbox")))))
                      " ")))))

(defun homeroom-stack--do-console (args)
  "Open a Rails console on the menu's stack with ARGS; remember them."
  (interactive (list (transient-args 'homeroom-stack-console)))
  (let* ((name (transient-scope 'homeroom-stack-console))
         (prefix (homeroom-stack--env-prefix (concat name ".console") args)))
    (homeroom-stack--save-args 'homeroom-stack-console name args)
    (homeroom-stack--run (format "*stack-console: %s*" name)
                         (lambda (tty) (homeroom-stack--console-argv name tty prefix args))
                         t)))

;;;###autoload (autoload 'homeroom-stack-console "homeroom-stack" nil t)
(transient-define-prefix homeroom-stack-console (name)
  "Open a Rails console with the env start.sh gives the stack's Rails."
  :init-value #'homeroom-stack--init-saved-args
  [:description (lambda () (format "rails console %s" (transient-scope)))
   ["Console"
    ("-s" "Sandbox (roll back on exit)" "--sandbox")
    ("-e" "E2E mode (E2E_TESTING=ON)" "--e2e")]
   homeroom-stack--env-group]
  [("C" "Console" homeroom-stack--do-console)]
  (interactive (list (homeroom-stack--current)))
  (transient-setup 'homeroom-stack-console nil nil :scope name))

;;; Stop

(defun homeroom-stack--stop (service)
  "Run stop.sh for the menu's stack, or only SERVICE when non-nil."
  (let* ((name (transient-scope 'homeroom-stack-stop))
         (default-directory (expand-file-name homeroom-stack-root))
         (argv (apply #'homeroom-stack--script-argv nil nil "stop.sh" name
                      (and service (list service)))))
    (with-current-buffer (compilation-start (mapconcat #'shell-quote-argument argv " ")
                                            nil (lambda (_) (format "*stack-stop: %s*" name)))
      (add-hook 'compilation-finish-functions #'homeroom-stack--refresh-list nil t))))

;;;###autoload (autoload 'homeroom-stack-stop "homeroom-stack" nil t)
(transient-define-prefix homeroom-stack-stop (name)
  "Stop a stack's services with stop.sh."
  [:description (lambda () (format "stop.sh %s" (transient-scope)))
   ("k" "Everything (with workers)" (lambda () (interactive) (homeroom-stack--stop nil)))
   ("r" "Rails" (lambda () (interactive) (homeroom-stack--stop "rails")))
   ("f" "Frontend" (lambda () (interactive) (homeroom-stack--stop "frontend")))
   ("s" "Sidekiq" (lambda () (interactive) (homeroom-stack--stop "sidekiq")))]
  (interactive (list (homeroom-stack--current)))
  (transient-setup 'homeroom-stack-stop nil nil :scope name))

;;; New stack

(defun homeroom-stack--checkouts (repo)
  "Checkouts of REPO in `homeroom-stack-root'.
REPO itself, REPO-* and REPO_*, when they hold a .git or .jj."
  (seq-filter (lambda (dir)
                (seq-some (lambda (vcs)
                            (file-exists-p (file-name-concat homeroom-stack-root dir vcs)))
                          '(".git" ".jj")))
              (directory-files homeroom-stack-root nil
                               (format "\\`%s\\([-_].*\\)?\\'" repo))))

(defun homeroom-stack--read-checkout (repo prompt initial-input history)
  (completing-read prompt (homeroom-stack--checkouts repo) nil t initial-input history))

(defun homeroom-stack--do-new (args)
  "Run setup.sh with the checkouts in transient ARGS under a name read here."
  (interactive (list (transient-args 'homeroom-stack-new)))
  (let* ((api (or (transient-arg-value "--api-dir=" args) (user-error "Pick an API checkout")))
         (_ (or (transient-arg-value "--frontend-dir=" args) (user-error "Pick a frontend checkout")))
         (name (read-string "Stack name: "
                            (replace-regexp-in-string "\\`api\\([-_]\\|\\'\\)" "" api))))
    (when (member name (homeroom-stack-names))
      (user-error "Stack %s already exists" name))
    (let ((env (seq-filter (lambda (arg) (string-prefix-p "DB_BRANCH" arg)) args)))
      (homeroom-stack--run (format "*stack-new: %s*" name)
                           (lambda (tty)
                             (apply #'homeroom-stack--script-argv tty (and env (cons "env" env))
                                    "setup.sh" "api" name
                                    (homeroom-stack--start-flags (seq-difference args env))))))))

;;;###autoload (autoload 'homeroom-stack-new "homeroom-stack" nil t)
(transient-define-prefix homeroom-stack-new ()
  "Make a stack from checkouts that already exist, with setup.sh --api-dir."
  ["setup.sh: checkouts in vagrant-devenv"
   ("-a" "API" "--api-dir=" :reader (lambda (&rest r) (apply #'homeroom-stack--read-checkout "api" r)))
   ("-f" "Frontend" "--frontend-dir="
    :reader (lambda (&rest r) (apply #'homeroom-stack--read-checkout "frontend" r)))
   ("-e" "E2E (its .envrc gets this stack's ports)" "--e2e-dir="
    :reader (lambda (&rest r) (apply #'homeroom-stack--read-checkout "e2e" r)))]
  ["db-branch: an api with the db-branch code and no fork gets one"
   ("-d" "Fork (off: keep its DB, on: fail without a fork)" "DB_BRANCH=" :choices ("off" "on"))
   ("-N" "Fork name (default: from the checkout's DB suffix)" "DB_BRANCH_NAME=")
   ("-b" "Base to fork (default: dump)" "DB_BRANCH_BASE=")]
  [("n" "Create" homeroom-stack--do-new)])

(defun homeroom-stack-forget (name)
  "Remove stack NAME with teardown.sh --keep-checkouts.
Its checkouts and databases stay."
  (interactive (list (homeroom-stack--current)))
  (unless (yes-or-no-p (format "Stop %s and delete its config, PIDs and logs? " name))
    (user-error "Aborted"))
  (homeroom-stack--run (format "*stack-forget: %s*" name)
                       (lambda (tty) (homeroom-stack--script-argv tty nil "teardown.sh" "api" name "--keep-checkouts"))))

;;; Visiting

;;;###autoload
(defun homeroom-stack-visit-config (name)
  "Open stack NAME's worktrees/configs/NAME.env."
  (interactive (list (homeroom-stack--current)))
  (find-file (homeroom-stack--path "configs" (concat name ".env"))))

;;;###autoload
(defun homeroom-stack-visit-log (name)
  "Tail one of stack NAME's service logs."
  (interactive (list (homeroom-stack--current)))
  (let* ((re (concat "\\`" (regexp-quote name)
                     "-\\(rails\\|frontend\\|sidekiq\\|cloudflared\\|w[1-9]-[a-z]+\\|workers-[a-z-]+\\)\\.log\\'"))
         (logs (directory-files (homeroom-stack--path "logs") nil re)))
    (unless logs (user-error "No logs for %s" name))
    (find-file (homeroom-stack--path "logs" (completing-read "Log: " logs nil t)))
    (auto-revert-tail-mode 1)
    (goto-char (point-max))))

(defun homeroom-stack--visit-dir (name key)
  (dired (expand-file-name (or (homeroom-stack--get name key)
                               (user-error "%s has no %s" name key))
                           homeroom-stack-root)))

(defun homeroom-stack-visit-api (name)
  "Open stack NAME's API worktree."
  (interactive (list (homeroom-stack--current)))
  (homeroom-stack--visit-dir name "API_DIR"))

(defun homeroom-stack-visit-frontend (name)
  "Open stack NAME's frontend worktree."
  (interactive (list (homeroom-stack--current)))
  (homeroom-stack--visit-dir name "FRONTEND_DIR"))

(defun homeroom-stack-visit-e2e (name)
  "Open stack NAME's e2e worktree."
  (interactive (list (homeroom-stack--current)))
  (homeroom-stack--visit-dir name "E2E_DIR"))

(declare-function majutsu-log "majutsu-log")
(declare-function majutsu-toplevel "majutsu-jj")

(defconst homeroom-stack--majutsu-dirs
  '(("--api" . "API_DIR") ("--frontend" . "FRONTEND_DIR") ("--e2e" . "E2E_DIR"))
  "Switches of `homeroom-stack-majutsu' and the config key of their folder.")

(defun homeroom-stack--init-majutsu-args (obj)
  "Last folders picked for OBJ's stack, else all of them."
  (oset obj value (or (homeroom-stack--saved-args (oref obj command) (oref obj scope))
                      (mapcar #'car homeroom-stack--majutsu-dirs))))

(defun homeroom-stack--do-majutsu (args)
  "Open a majutsu log for each stack folder picked in ARGS, side by side."
  (interactive (list (transient-args 'homeroom-stack-majutsu)))
  (require 'majutsu)
  (let* ((name (transient-scope 'homeroom-stack-majutsu))
         (dirs (delq nil (mapcar (lambda (switch)
                                   (when-let* ((dir (homeroom-stack--get
                                                     name (cdr (assoc switch homeroom-stack--majutsu-dirs)))))
                                     (expand-file-name dir homeroom-stack-root)))
                                 args)))
         ;; majutsu-log offers `jj git init' outside a jj repo; skip those instead
         (jj-dirs (seq-filter (lambda (dir) (file-directory-p (expand-file-name ".jj" dir))) dirs))
         (buffers (mapcar (lambda (dir)
                            (save-window-excursion
                              (majutsu-log (file-name-as-directory dir))
                              (window-buffer)))
                          jj-dirs)))
    (homeroom-stack--save-args 'homeroom-stack-majutsu name args)
    (when-let* ((skipped (seq-difference dirs jj-dirs)))
      (message "Not jj workspaces, skipped: %s"
               (mapconcat #'file-name-nondirectory skipped ", ")))
    (when buffers
      (delete-other-windows)
      (switch-to-buffer (car buffers))
      (let ((window (selected-window)))
        (dolist (buffer (cdr buffers))
          (setq window (split-window window nil 'right))
          (set-window-buffer window buffer)))
      (balance-windows))))

(defun homeroom-stack--do-jj-init (args)
  "Run `jj git init --git-repo .' in each folder picked in ARGS that has no .jj."
  (interactive (list (transient-args 'homeroom-stack-majutsu)))
  (let ((name (transient-scope 'homeroom-stack-majutsu))
        results)
    (dolist (switch args)
      (when-let* ((dir (homeroom-stack--get name (cdr (assoc switch homeroom-stack--majutsu-dirs))))
                  (path (expand-file-name dir homeroom-stack-root))
                  ((not (file-directory-p (expand-file-name ".jj" path)))))
        (let ((default-directory (file-name-as-directory path)))
          (push (format "%s: %s" dir (if (zerop (call-process "jj" nil nil nil
                                                              "git" "init" "--git-repo" "."))
                                         "initialized" "failed"))
                results))))
    (message "%s" (if results (string-join (nreverse results) ", ")
                    "Every picked folder already has .jj"))))

;;;###autoload (autoload 'homeroom-stack-majutsu "homeroom-stack" nil t)
(transient-define-prefix homeroom-stack-majutsu (name)
  "Open majutsu logs for some or all of a stack's folders, side by side."
  :init-value #'homeroom-stack--init-majutsu-args
  [:description (lambda () (format "majutsu %s" (transient-scope)))
   ("-a" "API" "--api")
   ("-f" "Frontend" "--frontend")
   ("-e" "E2E" "--e2e")]
  [("j" "Open logs" homeroom-stack--do-majutsu)
   ;; hidden at the default level; C-x l raises it
   ("I" "jj git init --git-repo . (folders without .jj)" homeroom-stack--do-jj-init :level 5)]
  (interactive (list (homeroom-stack--current)))
  (transient-setup 'homeroom-stack-majutsu nil nil :scope name))

;;; Shell

(defun homeroom-stack--shell (key)
  "Open a terminal in the VM, in KEY's folder of the menu's stack.
Reuses a live one; uses vterm unless `homeroom-stack-runner' is ghostel."
  (let* ((name (transient-scope 'homeroom-stack-shell))
         (dir (or (homeroom-stack--get name key) (user-error "%s has no %s" name key)))
         (bufname (format "*stack-shell: %s/%s*" name dir))
         (homeroom-stack-runner (if (eq homeroom-stack-runner 'ghostel) 'ghostel 'vterm)))
    (if (process-live-p (get-buffer-process bufname))
        (pop-to-buffer bufname)
      (homeroom-stack--run bufname
                           (lambda (tty)
                             (funcall homeroom-stack-command-function tty
                                      (concat "cd " (shell-quote-argument (concat "/vagrant/" dir))
                                              " && exec bash -l")))
                           t))))

(transient-define-suffix homeroom-stack--shell-api ()
  "Terminal in the stack's API folder." (interactive) (homeroom-stack--shell "API_DIR"))
(transient-define-suffix homeroom-stack--shell-frontend ()
  "Terminal in the stack's frontend folder." (interactive) (homeroom-stack--shell "FRONTEND_DIR"))
(transient-define-suffix homeroom-stack--shell-e2e ()
  "Terminal in the stack's e2e folder." (interactive) (homeroom-stack--shell "E2E_DIR"))

;;;###autoload (autoload 'homeroom-stack-shell "homeroom-stack" nil t)
(transient-define-prefix homeroom-stack-shell (name)
  "Open a terminal in the VM in one of a stack's folders."
  [:description (lambda () (format "VM shell %s" (transient-scope)))
   ("a" "API" homeroom-stack--shell-api)
   ("f" "Frontend" homeroom-stack--shell-frontend)
   ("e" "E2E" homeroom-stack--shell-e2e)]
  (interactive (list (homeroom-stack--current)))
  (transient-setup 'homeroom-stack-shell nil nil :scope name))

(defun homeroom-stack--live-port (name service key)
  "Port SERVICE of stack NAME listens on, else config KEY's port."
  (or (cadr (gethash (concat name "-" service) (homeroom-stack--pid-states)))
      (homeroom-stack--get name key)))

(defun homeroom-stack-browse-frontend (name)
  "Open stack NAME's frontend in a browser."
  (interactive (list (homeroom-stack--current)))
  (browse-url (format "http://localhost:%s"
                      (homeroom-stack--live-port name "frontend" "FRONTEND_PORT"))))

(defun homeroom-stack-browse-api (name)
  "Open stack NAME's Rails server in a browser."
  (interactive (list (homeroom-stack--current)))
  (browse-url (format "http://localhost:%s"
                      (homeroom-stack--live-port name "rails" "RAILS_PORT"))))

;;; Database branches (the db VM)

;; The optional db VM (vagrant-devenv's Vagrantfile.dbbranch) runs
;; db-branch: a base loaded from the dev dump, and a copy-on-write fork of
;; it per api worktree.  Every worktree reaches the API with the token in
;; .db-branch-token at the devenv root (/vagrant/.db-branch-token).

(defun homeroom-stack--db-argv (cmd)
  "Argv running shell CMD in the db VM."
  (list "vagrant" "ssh" "db" "-c" cmd "--" "-q"))

(defun homeroom-stack--db-output (cmd)
  "Standard output of shell CMD in the db VM; signal an error when it fails.
Standard error stays out: `token create' prints a note there."
  (let ((default-directory (expand-file-name homeroom-stack-root))
        (argv (homeroom-stack--db-argv cmd))
        (err (make-temp-file "homeroom-stack-db")))
    (unwind-protect
        (with-temp-buffer
          (unless (zerop (apply #'call-process (car argv) nil (list t err) nil (cdr argv)))
            (error "db VM: `%s' failed: %s" cmd
                   (string-trim (with-temp-buffer (insert-file-contents err) (buffer-string)))))
          (buffer-string))
      (delete-file err))))

(defun homeroom-stack--db-compile (title cmd)
  "Run shell CMD in the db VM in the compilation buffer *stack-db: TITLE*."
  (let ((default-directory (expand-file-name homeroom-stack-root)))
    (compilation-start (mapconcat #'shell-quote-argument (homeroom-stack--db-argv cmd) " ")
                       nil (lambda (_) (format "*stack-db: %s*" title)))))

(defun homeroom-stack--db-branches ()
  "Branches in the db VM, as alists."
  (append (json-parse-string (homeroom-stack--db-output "sudo db-branch branch list -o json")
                             :object-type 'alist)
          nil))

(defun homeroom-stack--db-read-branch (prompt)
  (completing-read prompt (or (mapcar (lambda (b) (alist-get 'name b)) (homeroom-stack--db-branches))
                              (user-error "The db VM has no branches"))
                   nil t))

(defun homeroom-stack--db-url-file (name)
  "Stack NAME's tmp/db-branch.url, where its api saves its fork's URL."
  (expand-file-name (file-name-concat (or (homeroom-stack--get name "API_DIR")
                                          (user-error "%s has no API checkout" name))
                                      "tmp" "db-branch.url")
                    homeroom-stack-root))

(defun homeroom-stack--db-url (name)
  "Fork URL stack NAME's api uses, nil when it uses a local DB."
  (let ((file (homeroom-stack--db-url-file name)))
    (and (file-exists-p file)
         (string-trim (with-temp-buffer (insert-file-contents file) (buffer-string))))))

(defun homeroom-stack--db-fork (name)
  "Branch whose port stack NAME's fork URL names."
  (let* ((url (or (homeroom-stack--db-url name) (user-error "%s uses a local DB" name)))
         (port (and (string-match ":\\([0-9]+\\)/" url) (string-to-number (match-string 1 url)))))
    (or (alist-get 'name (seq-find (lambda (b) (eql (alist-get 'port (alist-get 'connection b)) port))
                                   (homeroom-stack--db-branches)))
        (user-error "No branch listens on %s; repoint the stack with bin/db-branch-url" port))))

(defun homeroom-stack--db-scope ()
  (or (transient-scope 'homeroom-stack-db) (user-error "Open this menu on a stack")))

(transient-define-suffix homeroom-stack--db-prepare ()
  "Run rails db:prepare in the stack's API dir; it forks when the VM answers."
  (interactive)
  (let ((name (homeroom-stack--db-scope)))
    (homeroom-stack--run (format "*stack-db: %s db:prepare*" name)
                         (lambda (tty)
                           (homeroom-stack--console-argv name tty nil nil
                                                         '("bundle" "exec" "rails" "db:prepare"))))))

(transient-define-suffix homeroom-stack--db-repoint ()
  "Point the stack's api at a fork picked here, as the api's bin/db-branch-url does.
Writes the URL the api reads (tmp/db-branch.url) for the branch's current port;
rerun it when the port moved."
  (interactive)
  (let* ((name (homeroom-stack--db-scope))
         (branches (mapcar (lambda (b)
                             (let-alist b
                               (cons (format "%-28s %-12s %s  port %s" .name .status .base .connection.port)
                                     b)))
                           (or (homeroom-stack--db-branches) (user-error "The db VM has no branches"))))
         (branch (cdr (assoc (completing-read "Point at fork: " branches nil t) branches))))
    (homeroom-stack--db-write-url name branch)))

(defun homeroom-stack--db-write-url (name branch)
  "Write BRANCH's URL (an alist from branch list -o json) to stack NAME's api."
  (let ((file (homeroom-stack--db-url-file name))
        ;; same user and database as DbBranch::Fork#url_for and bin/db-branch-url
        (url (let-alist branch
               (format "postgres://vagrant:vagrant@%s:%s/%s" .connection.host .connection.port
                       (or (getenv "DB_BRANCH_DATABASE") "dashboard_development")))))
    (make-directory (file-name-directory file) t)
    (write-region (concat url "\n") nil file nil 'silent)
    (message "%s now uses %s" name url)))

(transient-define-suffix homeroom-stack--db-reset ()
  "Throw away the stack's fork's changes: back to the snapshot it came from."
  (interactive)
  (let ((fork (homeroom-stack--db-fork (homeroom-stack--db-scope))))
    (when (yes-or-no-p (format "Discard every change in %s? " fork))
      (homeroom-stack--db-compile (concat "reset " fork)
                                  (concat "sudo db-branch branch reset " (shell-quote-argument fork))))))

(transient-define-suffix homeroom-stack--db-delete-fork ()
  "Delete the stack's fork and forget its URL; db:prepare makes a fresh one."
  (interactive)
  (let* ((name (homeroom-stack--db-scope))
         (fork (homeroom-stack--db-fork name)))
    (when (yes-or-no-p (format "Delete %s and its data? " fork))
      (homeroom-stack--db-output (concat "sudo db-branch branch delete " (shell-quote-argument fork)))
      (delete-file (homeroom-stack--db-url-file name))
      (message "Deleted %s; %s uses a local DB until its next db:prepare" fork name))))

(transient-define-suffix homeroom-stack--db-delete-branch ()
  "Delete any branch in the db VM."
  (interactive)
  (let ((branch (homeroom-stack--db-read-branch "Delete branch: ")))
    (when (yes-or-no-p (format "Delete %s and its data? " branch))
      (homeroom-stack--db-compile (concat "delete " branch)
                                  (concat "sudo db-branch branch delete " (shell-quote-argument branch))))))

(defun homeroom-stack--db-token-file ()
  (expand-file-name ".db-branch-token" homeroom-stack-root))

(transient-define-suffix homeroom-stack--db-token-create (token-name)
  "Create an API token named TOKEN-NAME and save it as the worktrees' token.
It replaces .db-branch-token at the devenv root; revoke the old one after."
  (interactive (list (read-string "Token name: " "devenv")))
  (let ((file (homeroom-stack--db-token-file)))
    (when (and (file-exists-p file)
               (not (yes-or-no-p "Replace .db-branch-token (revoke the old token after)? ")))
      (user-error "Aborted"))
    ;; vagrant ssh -c runs in a terminal, so db-branch's note on stderr lands in
    ;; the output too; the token is the one word that starts with dbb_.
    (let* ((output (homeroom-stack--db-output
                    (concat "sudo db-branch token create " (shell-quote-argument token-name))))
           (token (if (string-match "dbb_[A-Za-z0-9_-]+" output)
                      (match-string 0 output)
                    (error "db-branch printed no token"))))
      (with-file-modes #o600
        (write-region (concat token "\n") nil file nil 'silent))
      (message "Saved token %s to %s" token-name file))))

(defun homeroom-stack--db-tokens ()
  "Tokens in the db VM as (\"ID  NAME\" . ID); token list has no JSON output."
  (seq-keep (lambda (line)
              (let ((cols (split-string line)))
                (and (cdr cols) (not (equal (car cols) "ID"))
                     (cons (format "%s  %s" (car cols) (cadr cols)) (car cols)))))
            (split-string (homeroom-stack--db-output "sudo db-branch token list") "\n" t)))

(transient-define-suffix homeroom-stack--db-token-revoke ()
  "Revoke an API token.  Every worktree using it loses db-branch access."
  (interactive)
  (let* ((tokens (or (homeroom-stack--db-tokens) (user-error "The db VM has no tokens")))
         (id (cdr (assoc (completing-read "Revoke token: " tokens nil t) tokens))))
    (when (yes-or-no-p (format "Revoke token %s? " id))
      (homeroom-stack--db-compile (concat "revoke " id)
                                  (concat "sudo db-branch token revoke " (shell-quote-argument id))))))

(defun homeroom-stack--db-worktree-token (flag)
  "Run provision/db-branch-worktree-token.sh for the stack's api, with FLAG.
It runs on the host, and keeps a token the API still accepts, so running it
again is safe."
  (let* ((name (homeroom-stack--db-scope))
         (api (or (homeroom-stack--get name "API_DIR") (user-error "%s has no API checkout" name)))
         (default-directory (expand-file-name homeroom-stack-root)))
    (unless (file-executable-p "provision/db-branch-worktree-token.sh")
      (user-error "This devenv has no provision/db-branch-worktree-token.sh"))
    (compilation-start (mapconcat #'shell-quote-argument
                                  (delq nil (list "./provision/db-branch-worktree-token.sh" api flag))
                                  " ")
                       nil (lambda (_) (format "*stack-db: %s token*" name)))))

(transient-define-suffix homeroom-stack--db-worktree-token-ensure ()
  "Give the stack's api worktree a token of its own; its forks then belong to it alone."
  (interactive)
  (homeroom-stack--db-worktree-token nil))

(transient-define-suffix homeroom-stack--db-worktree-token-revoke ()
  "Revoke the stack's own token; the worktree falls back to the shared one."
  (interactive)
  (when (yes-or-no-p "Revoke this worktree's token? Its fork stays, but only the VM's root can reach it then. ")
    (homeroom-stack--db-worktree-token "--revoke")))

(defun homeroom-stack--db-token-kind (name)
  "Which token stack NAME's api uses."
  (if (ignore-errors (file-exists-p (expand-file-name (file-name-concat (homeroom-stack--get name "API_DIR")
                                                                        "tmp" "db-branch-token")
                                                      homeroom-stack-root)))
      "own token"
    "shared token"))

(transient-define-suffix homeroom-stack--db-recreate ()
  "Fork the base's newest snapshot again as the stack's fork; its changes are lost."
  (interactive)
  (let ((name (homeroom-stack--db-scope)))
    (when (yes-or-no-p (format "Re-fork %s from the newest snapshot? Its changes are lost. "
                               (homeroom-stack--db-fork name)))
      (homeroom-stack--run (format "*stack-db: %s recreate*" name)
                           (lambda (tty)
                             (homeroom-stack--console-argv name tty nil nil
                                                           '("bundle" "exec" "rails" "db:branch:recreate")))))))

(transient-define-suffix homeroom-stack--db-trim ()
  "Trim the ZFS pool so the VM's disk file gives freed space back to the Mac."
  (interactive)
  (let ((branches (length (homeroom-stack--db-branches))))
    (when (yes-or-no-p (format "Trims hung VirtualBox twice and blocked every write; they need the VM started with DB_VM_DISCARD=on. %d branch(es) exist. Trim anyway? "
                               branches))
      (homeroom-stack--db-compile "trim" "sudo zpool trim -w tank && sudo zpool status -t tank"))))

(transient-define-suffix homeroom-stack--db-trim-cancel ()
  "Cancel a running or resumed trim.
ZFS resumes an unfinished trim at boot; with discard off the cancel returns
at once, while a trim stuck on VirtualBox's discards blocks it too."
  (interactive)
  (homeroom-stack--db-compile "trim cancel" "sudo zpool trim -c tank; sudo zpool status -t tank"))

;;;###autoload (autoload 'homeroom-stack-db "homeroom-stack" nil t)
(transient-define-prefix homeroom-stack-db (name)
  "db-branch in the db VM: the stack's fork, branches, API tokens, the base and the pool.
Only the Stack fork commands need a stack.  NAME is the list row's stack or
the one at `default-directory'; with a prefix argument, read one.  Without
one, the Stack fork commands are off."
  [:description (lambda ()
                  (if-let* ((name (transient-scope)))
                      (format "Stack %s: %s, %s" name
                              (or (ignore-errors (homeroom-stack--db-url name)) "local DB")
                              (homeroom-stack--db-token-kind name))
                    "db VM (no stack: C-u for one)"))
   ["Stack fork"
    :inapt-if (lambda () (null (transient-scope)))
    ("p" "Fork the base (rails db:prepare)" homeroom-stack--db-prepare)
    ("u" "Point at a fork..." homeroom-stack--db-repoint)
    ("r" "Reset to its snapshot" homeroom-stack--db-reset)
    ("n" "Re-fork the newest snapshot" homeroom-stack--db-recreate)
    ("x" "Delete fork" homeroom-stack--db-delete-fork)
    ("k" "Own token (create or keep)" homeroom-stack--db-worktree-token-ensure)
    ("K" "Revoke own token" homeroom-stack--db-worktree-token-revoke)]
   ["Branches"
    ("B" "Table of bases and forks" homeroom-db-branch-list)
    ("b" "List" (lambda () (interactive) (homeroom-stack--db-compile "branches" "sudo db-branch branch list")))
    ("X" "Delete one..." homeroom-stack--db-delete-branch)]
   ["API tokens"
    ("c" "Create shared .db-branch-token" homeroom-stack--db-token-create)
    ("t" "List" (lambda () (interactive) (homeroom-stack--db-compile "tokens" "sudo db-branch token list")))
    ("R" "Revoke..." homeroom-stack--db-token-revoke)
    ("P" "Prune tokens of removed worktrees"
     (lambda () (interactive)
       (let ((default-directory (expand-file-name homeroom-stack-root)))
         (compilation-start "./provision/db-branch-worktree-token.sh --prune"
                            nil (lambda (_) "*stack-db: prune tokens*")))))]]
  [["Base and pool"
    ("L" "Load and snapshot (any api checkout)..." homeroom-db-branch-load)
    ("T" "Snapshot (any api checkout)..." homeroom-db-branch-snapshot)
    ("G" "Migrate and snapshot (any api checkout)..." homeroom-db-branch-migrate)
    ("i" "Show base" (lambda () (interactive)
                       (homeroom-stack--db-compile "base" "sudo db-branch base show dump")))
    ("z" "Pool status" (lambda () (interactive)
                         (homeroom-stack--db-compile
                          "pool" "sudo zpool status -x tank; sudo zpool status -t tank; sudo zfs list -t all -o name,used,refer -r tank")))
    ("S" "Scrub (in the background)" (lambda () (interactive)
                                        (homeroom-stack--db-compile
                                         "scrub" "sudo zpool scrub tank && sudo zpool status tank")))
    ("M" "Trim..." homeroom-stack--db-trim)
    ("m" "Cancel trim" homeroom-stack--db-trim-cancel)]]
  (interactive (list (if current-prefix-arg
                         (completing-read "Stack: " (homeroom-stack-names) nil t nil nil
                                          (homeroom-stack--at-directory))
                       (or (transient-scope 'homeroom-stack-dispatch)
                           (and (derived-mode-p 'homeroom-stack-list-mode) (tabulated-list-get-id))
                           (homeroom-stack--at-directory)))))
  (transient-setup 'homeroom-stack-db nil nil :scope name))

;;;###autoload (autoload 'homeroom-db-branch-list "homeroom-db-branch" nil t)
(let ((file (expand-file-name "homeroom-db-branch" (file-name-directory (or load-file-name buffer-file-name)))))
  (dolist (fn '(homeroom-db-branch-list homeroom-db-branch-load homeroom-db-branch-snapshot
                homeroom-db-branch-migrate))
    (autoload fn file nil t)))

;;; Dispatch

;;;###autoload (autoload 'homeroom-stack-dispatch "homeroom-stack" nil t)
(transient-define-prefix homeroom-stack-dispatch (name)
  "Everything you can do to one stack."
  [:description (lambda () (format "Stack %s" (transient-scope)))
   ["Run"
    ("s" "Start..." homeroom-stack-start)
    ("k" "Stop..." homeroom-stack-stop)
    ("t" "E2E tests..." homeroom-stack-e2e)
    ("C" "Rails console..." homeroom-stack-console)
    ("T" "VM shell..." homeroom-stack-shell)
    ("d" "Database branches..." homeroom-stack-db)
    ("L" "List all stacks" homeroom-stack-list)
    ("N" "New stack..." homeroom-stack-new)
    ("D" "Remove stack (keep checkouts)" homeroom-stack-forget)]
   ["Visit"
    ("c" "Config .env" homeroom-stack-visit-config)
    ("l" "Log" homeroom-stack-visit-log)
    ("a" "API dir" homeroom-stack-visit-api)
    ("f" "Frontend dir" homeroom-stack-visit-frontend)
    ("e" "E2E dir" homeroom-stack-visit-e2e)
    ("j" "Majutsu logs..." homeroom-stack-majutsu)]
   ["Browse"
    ("b" "Frontend" homeroom-stack-browse-frontend)
    ("B" "API" homeroom-stack-browse-api)]]
  (interactive (list (homeroom-stack--current)))
  (transient-setup 'homeroom-stack-dispatch nil nil :scope name))

(provide 'homeroom-stack)
;;; homeroom-stack.el ends here
