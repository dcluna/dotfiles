;;; homeroom-stack.el --- SPIKE: start vagrant-devenv stacks from Emacs -*- lexical-binding: t; -*-

;; Throwaway spike comparing where start.sh output lives.  Each
;; spike/stack-<runner> branch defines `homeroom-stack--run'.

;;; Code:

(defvar homeroom-stack-root "~/Projects/vagrant-devenv/"
  "Host checkout of vagrant-devenv, bind-mounted at /vagrant.")

(defvar homeroom-stack-container "homeroom-docker")

(defun homeroom-stack-names ()
  "Stack names from worktrees/configs/*.env."
  (mapcar #'file-name-base
          (directory-files (expand-file-name "worktrees/configs" homeroom-stack-root)
                           nil "\\.env\\'")))

(defun homeroom-stack--argv (script tty &rest args)
  "Argv running worktrees/SCRIPT with ARGS inside the container.
TTY non-nil allocates a pseudo-terminal (needed by start.sh --debug)."
  `("docker" "exec" ,@(if tty '("-it") '("-i"))
    "-u" "vagrant" "-e" "SHELL=/bin/bash" ,homeroom-stack-container
    "bash" "-lc"
    ,(mapconcat #'shell-quote-argument
                (cons (concat "/vagrant/worktrees/" script) args) " ")))

(defun homeroom-stack-start (name flags)
  "Start stack NAME with start.sh FLAGS (a string)."
  (interactive
   (let ((name (completing-read "Stack: " (homeroom-stack-names) nil t)))
     (list name (read-string (format "start.sh %s " name) nil
                             'homeroom-stack-flags-history))))
  (homeroom-stack--run name (split-string-and-unquote flags)))

(provide 'homeroom-stack)
;;; homeroom-stack.el ends here
