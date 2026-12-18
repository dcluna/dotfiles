;;; loaddefs.el --- automatically extracted autoloads
;;
;;; Code:


;;;### (autoloads nil "tmux-utils" "tmux-utils.el" (0 0 0 0))
;;; Generated autoloads from tmux-utils.el

(autoload 'tmux-utils/visidata-open-files-in-new-windows "tmux-utils" "\
Opens each marked file in dired on a new tmux window, named after the file.

\(fn SESSION)" t nil)

(autoload 'tmux-utils/visidata-open-all-in-new-window "tmux-utils" "\
Opens all marked files in dired on one visidata session in a new tmux window, named as 'WINDOW-NAME'.

\(fn SESSION WINDOW-NAME)" t nil)

(register-definition-prefixes "tmux-utils" '("tmux-utils"))

;;;***

;;;### (autoloads nil "vterm-tmux-navigator" "vterm-tmux-navigator.el"
;;;;;;  (0 0 0 0))
;;; Generated autoloads from vterm-tmux-navigator.el

(autoload 'vterm-tmux-navigator/vterm-navigate-down "vterm-tmux-navigator" nil t nil)

(autoload 'vterm-tmux-navigator/vterm-navigate-up "vterm-tmux-navigator" nil t nil)

(autoload 'vterm-tmux-navigator/vterm-navigate-left "vterm-tmux-navigator" nil t nil)

(autoload 'vterm-tmux-navigator/vterm-navigate-right "vterm-tmux-navigator" nil t nil)

(autoload 'vterm-tmux-navigator/vterm-navigate-left-window "vterm-tmux-navigator" nil t nil)

(autoload 'vterm-tmux-navigator/vterm-navigate-right-window "vterm-tmux-navigator" nil t nil)

(register-definition-prefixes "vterm-tmux-navigator" '("vterm-tmux-navigator/vterm-send-prefix"))

;;;***


;;; Generated autoloads from claude-forge-pr.el

(autoload 'claude-forge-pr "claude-forge-pr")
"Run Claude /forge-pr skill asynchronously.
Prompts for SOURCE-BRANCH, BASE-BRANCH, and TARGET-BUFFER.
Defaults to magit Head and Merge/Rebase branches when in a magit buffer.
Forge-post buffers are prioritized in buffer selection.
With prefix argument, edit the shell command before running.
Output streams to the *Claude PR Generator* buffer.

(fn SOURCE-BRANCH BASE-BRANCH TARGET-BUFFER &optional EDIT-CMD)" t
(register-definition-prefixes "claude-forge-pr" '("claude-forge-pr-"))


;;; Generated autoloads from ediff-merge-utils.el

(autoload 'ediff-merge-buffers-writeback "ediff-merge-utils")
"Merge BUFFER-A and BUFFER-B, writing the result into TARGET-BUFFER.
Creates a temporary ancestor buffer from TARGET-BUFFER's content
so that TARGET-BUFFER itself is never passed to ediff (avoids
corrupting ediff state on read-only or special-mode buffers).

When the user quits ediff:
- If no unresolved conflicts, write merge result into TARGET-BUFFER.
- If unresolved conflicts remain, warn and leave TARGET-BUFFER untouched.

(fn BUFFER-A BUFFER-B TARGET-BUFFER)" t
(register-definition-prefixes "ediff-merge-utils" '("ediff-merge-utils--"))


;;; Generated autoloads from factory.el

(autoload 'factory-thread "factory")
"Show DIR's agent and reply files as one buffer.

(fn DIR)" t
(autoload 'factory-new-ticket "factory")
"Create TICKET's directory and open its brief.

(fn TICKET)" t
(autoload 'factory-review-draft "factory")
"Open DIR's agent-drafted brief as your brief; saving signs it.
Read it all before saving: once signed, the agent treats Goal and
Constraints as your instructions.

(fn DIR)" t
(autoload 'factory-start-agent "factory")
"Open the session menu for DIR's ticket: s s works, s r researches.
Work focuses the ticket's session, reopens it with its whole history, or
starts it (that needs a brief signed by you).  Research does the same
for its latest research session.  1-9 open any session on the ticket.
Session names and first prompts are built here from the ticket name and
signed brief; nothing the agent wrote goes into them.

(fn DIR)" t
(autoload 'factory-inbox "factory")
"List tickets and what's waiting on you." t
(register-definition-prefixes "factory" '("factory-"))


;;; Generated autoloads from factory-tests.el

(register-definition-prefixes "factory-tests" '("factory-test--"))


;;; Generated autoloads from factory-triage.el

(autoload 'factory-triage-fetch "factory-triage")
"Fetch the untriaged view into the table.  No model runs." t
(autoload 'factory-triage-tickets "factory-triage")
"Fetch just IDS and show only them.  No model runs.
Empty input shows everything.

(fn IDS)" t
(autoload 'factory-triage "factory-triage")
"Show graded tickets, most urgent first.  F fetches, a grades." t
(register-definition-prefixes "factory-triage" '("factory-triage-"))


;;; Generated autoloads from factory-triage-tests.el

(register-definition-prefixes "factory-triage-tests" '("factory-triage-test--"))


;;; Generated autoloads from majutsu-org.el

(register-definition-prefixes "majutsu-org" '("majutsu-org-"))

;;;### (autoloads nil "claude-forge-pr" "claude-forge-pr.el" (0 0 0 0))
;;; Generated autoloads from claude-forge-pr.el

(autoload 'claude-forge-pr "claude-forge-pr" "\
Run Claude /forge-pr skill asynchronously.
Prompts for SOURCE-BRANCH, BASE-BRANCH, and TARGET-BUFFER.
Forge-post buffers are prioritized in buffer selection.
Output goes to the *Claude PR Generator* buffer.

\(fn SOURCE-BRANCH BASE-BRANCH TARGET-BUFFER)" t nil)

(register-definition-prefixes "claude-forge-pr" '("claude-forge-pr"))

;;;***

(provide 'loaddefs)
;; Local Variables:
;; version-control: never
;; no-byte-compile: t
;; no-update-autoloads: t
;; coding: utf-8
;; End:
;;; loaddefs.el ends here
