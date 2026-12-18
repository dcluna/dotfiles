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
  (factory-triage--decide "T3" "parked" 1)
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
      (should (string-match-p "T2 +2026-01-01" (thing-at-point 'line)))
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
