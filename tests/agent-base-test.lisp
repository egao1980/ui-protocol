(in-package #:ui-protocol/tests)

;;; agent-base-test (slice UR, .team-solve/task.md; brief: "UR contract"):
;;; UI-ACT with the commit the agent read (:commit) or the value it saw
;;; (:saw), UI-STALE-CHANGE and its restarts. An agent's event is
;;; :if-unchanged by default (X2).
;;; The desk is in view-link-test; UEV, HAS-FACT-P in fact-base-test;
;;; DESK-NAME in stale-rule-test; BUTTON-POLICY, POLICY-VIEW and STATIC-RUN in
;;; agent-policy-test.

(defparameter +name+ '("main" "name"))

(defun act-on-name (run value &rest keys)
  "(ui-act name :change :value VALUE . KEYS) on the desk -> its values, as a list."
  (multiple-value-list (apply #'ui-act +name+ :change :value value :run run keys)))

(defun act-with-restart (run restart value &rest keys)
  "ACT-ON-NAME, answering UI-STALE-CHANGE with RESTART (a symbol)."
  (handler-bind ((ui-stale-change
                   (lambda (c) (invoke-restart (find-restart restart c)))))
    (apply #'act-on-name run value keys)))

(defun stale-change (thunk)
  "Call THUNK -> the UI-STALE-CHANGE it signals, or NIL."
  (handler-case (progn (funcall thunk) nil)
    (ui-stale-change (c) c)))

(defun ada-changes-the-name (run value)
  "A view of Ada's reports VALUE for the name field; the batch runs."
  (let ((ada (ui-attach-view run :principal "Ada")))
    (ui-deliver run ada (list (uev 1 (desk-handle run "name") :change :payload (list value))))
    (ui-step run)))

(deftest act-against-the-commit-read
  (with-desk (run '() :agent-access :act)
    (let ((commit (nth-value 1 (ui-tree :run run :root +name+))))
      (ok (eql 1 commit))
      (ada-changes-the-name run "Ada")
      (let ((c (stale-change (lambda () (act-on-name run "Bot" :commit commit)))))
        (ok (typep c 'ui-stale-change))
        (ok (typep c 'ui-not-actionable) "a UI-NOT-ACTIONABLE, so 0.4.0 handlers see it")
        (ok (equal (list :stale :change +name+) (refusal-facts c)))
        (ok (equal "stale: \"Ada\" changed :value of main/name since commit 1, which the event was made against"
                   (ui-stale-change-text c))
            "the text UI-EXPLAIN gives")
        (ok (equal "Ada" (ui-stale-change-current c)) "the value now")
        (ok (eql 1 (ui-stale-change-commit c)) "the commit the action named"))
      (ok (equal "Ada" (desk-name run)) "nothing was done")
      (ok (equal '((:name "Ada")) (desk-log run))))))

(deftest act-without-a-base-is-0.4.0
  (with-desk (run '() :agent-access :act)
    (ada-changes-the-name run "Ada")
    (ok (equal '((:ops 0 :changed nil :closed nil) 1) (act-on-name run "Bot"))
        "no :commit and no :saw: nothing to compare")
    (ok (equal "Bot" (desk-name run)))
    (ok (has-fact-p run `(:changed ,(desk-handle run "name") :value 2 "agent"))
        "the agent's change is attributed to *UI-AGENT*")
    (ok (equal '((:ops 0 :changed nil :closed nil) 1) (act-on-name run "Bot 2" :commit 1))
        "the last change is the agent's own")))

(deftest act-with-the-value-seen
  (with-desk (run '() :agent-access :act)
    (ada-changes-the-name run "Ada")
    (ok (equal '((:ops 0 :changed nil :closed nil) 1)
               (act-on-name run "Bot" :commit 1 :saw "Ada"))
        "the agent read Ada's value at commit 1: :saw decides")
    (ok (equal "Bot" (desk-name run)))
    (let ((c (stale-change (lambda () (act-on-name run "Bot 2" :saw "Ada")))))
      (ok (typep c 'ui-stale-change))
      (ok (equal "stale: :value of main/name is no longer the value the sender saw"
                 (ui-stale-change-text c)))
      (ok (equal "Bot" (ui-stale-change-current c))))
    (ok (equal "Bot" (desk-name run)))))

(deftest stale-change-restarts
  (with-desk (run '() :agent-access :act)
    (ada-changes-the-name run "Ada")
    (let ((names (block names
                   (handler-bind ((ui-stale-change
                                    (lambda (c)
                                      (return-from names
                                        (mapcar #'restart-name (compute-restarts c))))))
                     (act-on-name run "Bot" :commit 1)
                     nil))))
      (ok (subsetp '(use-current rebase force skip-action use-value) names)
          "the restarts of UI-STALE-CHANGE, with UI-ACT's own two"))
    (ok (equal '((:ops 0 :changed nil :closed nil) 1)
               (act-with-restart run 'use-current "Bot" :commit 1))
        "USE-CURRENT: nothing is done")
    (ok (equal "Ada" (desk-name run)))
    (ok (equal '((:ops 0 :changed nil :closed nil) 1)
               (act-with-restart run 'force "Forced" :commit 1))
        "FORCE: sent as :last-wins")
    (ok (equal "Forced" (desk-name run)))))

(deftest stale-change-rebase
  (with-shelf (run '() :agent-access :act)
    (let ((ada (ui-attach-view run :principal "Ada"))
          (take (desk-handle run "take")))
      (ui-deliver run ada (list (uev 1 take :change :payload '("3"))))
      (ui-step run)
      (flet ((take (value restart)
               (handler-bind ((ui-stale-change
                                (lambda (c) (invoke-restart (find-restart restart c)))))
                 (ui-act '("main" "take") :change :value value :run run :commit 1))))
        (let ((c (refusal (lambda () (take "4" 'rebase)))))
          (ok (equal '(:invalid :change ("main" "take")) (refusal-facts c))
              "REBASE: the update is asked, and refuses 4 of the 2 left")
          (ok (not (typep c 'ui-stale-change))))
        (ok (= 2 (shelf-stock run)))
        (ok (equal '(:ops 1 :changed (("main" "stock")) :closed nil) (take "1" 'rebase))
            "REBASE: the update accepts 1")
        (ok (= 1 (shelf-stock run)))))))

;;; FORCE is an action of its own for the access policy: "force".
(deftest force-needs-the-policy
  (let ((ui (static-run #'policy-view (button-policy))))
    (fire-step ui '("w" "q") :change "typed")
    (let ((c (refusal
              (lambda ()
                (handler-bind ((ui-stale-change
                                 (lambda (c) (invoke-restart (find-restart 'force c)))))
                  (ui-act '("w" "q") :change :value "x" :run ui :commit 1))))))
      (ok (equal '(:denied :change ("w" "q")) (refusal-facts c))
          "the policy permits \"change\" there, and says nothing of \"force\"")
      (ok (equal '((:q "typed")) (ui-model ui))))))
