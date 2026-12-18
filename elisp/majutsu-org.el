;;; majutsu-org.el --- Org links for Majutsu buffers  -*- lexical-binding: t; -*-

;; Minimal orgit-style links for majutsu (https://github.com/0WD0/majutsu/issues/76):
;;
;;   majutsu:/path/to/repo/           opens the Majutsu log for that repo
;;   majutsu-rev:/path/to/repo/::REV  opens REV via `majutsu-diff-revset';
;;                                    with C-u, jumps to REV in the log

;;; Code:

(require 'ol)
(require 'majutsu)

(defun majutsu-org--split (path)
  "Split PATH of the form REPO::REV into (REPO . REV)."
  (if (string-match "\\`\\(.*?\\)::\\(.+\\)\\'" path)
      (cons (match-string 1 path) (match-string 2 path))
    (user-error "Malformed majutsu-rev link: %s" path)))

(defun majutsu-org-store-link ()
  "Store a majutsu or majutsu-rev link from a Majutsu buffer."
  (when (derived-mode-p 'majutsu-mode)
    (let ((repo (abbreviate-file-name (majutsu--toplevel-safe)))
          (rev (ignore-errors (majutsu-revision-at-point))))
      (if rev
          (let ((rev (substring-no-properties rev)))
            (org-link-store-props
             :type "majutsu-rev"
             :link (format "majutsu-rev:%s::%s" repo rev)
             :description (format "%s (%s)" rev
                                  (file-name-nondirectory
                                   (directory-file-name repo)))))
        (org-link-store-props
         :type "majutsu"
         :link (concat "majutsu:" repo)
         :description (format "jj log (%s)"
                              (file-name-nondirectory
                               (directory-file-name repo))))))))

(defun majutsu-org-follow (path _)
  "Open the Majutsu log for repo PATH."
  (majutsu-log (file-name-as-directory (expand-file-name path))))

(defun majutsu-org-rev-follow (path arg)
  "Open the revision in PATH (REPO::REV) in a Majutsu diff buffer.
With prefix ARG, jump to REV in the Majutsu log instead."
  (pcase-let ((`(,repo . ,rev) (majutsu-org--split path)))
    (let ((default-directory (file-name-as-directory (expand-file-name repo))))
      (if arg
          ;; Falls back to @ when REV is outside the log's revset.
          (majutsu-log-setup-buffer rev)
        ;; Default diff args (--git etc.); without them only the header shows.
        (apply #'majutsu-diff-revset rev (majutsu-diff-arguments))))))

(defun majutsu-org-complete (&optional _)
  "Complete a majutsu: link."
  (concat "majutsu:"
          (abbreviate-file-name (read-directory-name "Repository: "))))

(org-link-set-parameters "majutsu"
                         :store #'majutsu-org-store-link
                         :follow #'majutsu-org-follow
                         :complete #'majutsu-org-complete)

;; Storing goes through the "majutsu" entry, which emits either type.
(org-link-set-parameters "majutsu-rev"
                         :follow #'majutsu-org-rev-follow)

(provide 'majutsu-org)
;;; majutsu-org.el ends here
