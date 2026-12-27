(in-package #:ui-protocol/tests)

;;; command-gate-test (slice UC, "The gate"): every message headed by a declared
;;; command, its steps and their order, who may run what, and what the program's
;;; update is told.

(defparameter +uct-rebase+ '((:rebase)) "Every event is tried at once: UCT-VERDICT.")

(deftest gate-normalizes-the-invocation
  (with-uct (run)
    (uct-person-sends run '(uct-rename :title "Draft" :note "42"))
    (uct-person-sends run '(uct-size :n 3))
    (ok (equal '((uct-rename :note 42 :title "Draft") (uct-size :n 3)) (uct-ran run))
        "coerced, in declaration order, without defaults")))

(deftest gate-lets-other-messages-through
  (with-uct (run)
    (uct-send run '(:anything 1) '(uct-not-a-command 2))
    (ok (equal '((:anything 1) (uct-not-a-command 2)) (uct-ran run)))
    (uct-fire run nil :shortcut "Ctrl+j")
    (ok (equal '(:own-shortcut) (first (last (uct-ran run))))
        "the program's own subscription stands beside the mixin's")))

(deftest gate-does-not-call-the-function
  (with-uct (run)
    (let ((before *uct-function-calls*))
      (uct-person-sends run '(uct-plain))
      (ok (equal '((uct-plain)) (uct-ran run)))
      (ok (= before *uct-function-calls*)))))

;; A row: the message, the mode, the principal and the reason (NIL: it ran, a form or
;; an alert is open, whichever SHOWN says).
(deftest-parametrize gate-steps
    ((message mode principal reason shown)
     :ids ("unknown-argument" "misfit" "misfit-of-a-forbidden-one" "forbidden"
           "forbidden-and-incomplete" "forbidden-that-asks" "incomplete" "incomplete-that-asks"
           "asks" "runs" "agent-incomplete" "agent-forbidden-and-incomplete"
           "agent-secret-only" "agent-secret-and-more" "agent-forbidden" "agent-asks")
     ('(uct-rename :nobody 1) "edit" "Ada" :invalid nil)
     ('(uct-rename :note "x" :title "a") "edit" "Ada" :invalid nil)
     ('(uct-rename :note "x") "read-only" "Ada" :invalid nil)
     ('(uct-rename :note 1 :title "a") "read-only" "Ada" :unavailable nil)
     ('(uct-rename) "read-only" "Ada" :unavailable nil)
     ('(uct-erase :note 1) "read-only" "Ada" :unavailable nil)
     ('(uct-rename :note 1) "edit" "Ada" nil :form)
     ('(uct-erase) "edit" "Ada" nil :form)
     ('(uct-erase :note 1) "edit" "Ada" nil :alert)
     ('(uct-rename :note 1 :title "a") "edit" "Ada" nil nil)
     ('(uct-rename :note 1) "edit" '(:agent "eve") :incomplete nil)
     ('(uct-archive) "edit" '(:agent "eve") :unavailable nil)
     ('(uct-login :user "ann") "edit" '(:agent "eve") nil :form)
     ('(uct-login) "edit" '(:agent "eve") :incomplete nil)
     ('(uct-archive :note 1) "edit" '(:agent "eve") :unavailable nil)
     ('(uct-purge) "edit" '(:agent "eve") nil :alert))
  (with-uct (run (uct-program :model (make-uct-model :mode mode)) :stale-rules +uct-rebase+)
    (ok (eq reason (uct-verdict run message principal)))
    (ok (eq shown (uct-shown run)))
    (ok (equal (if (or reason shown) '() (list message)) (uct-ran run)))
    (when reason
      (ok (null (uct-state run)) "the model stays as it was"))))

(deftest gate-refusal-in-a-batch-leaves-the-model
  (with-uct (run (uct-program :model (make-uct-model :mode "read-only")))
    (let ((model (ui-model run)))
      (uct-send run '(uct-rename :note 1 :title "a") '(uct-rename :nobody 1))
      (ok (eq model (ui-model run)))
      (ok (ui-run-live-p run)))))

;;; ---- Callers ----

(deftest gate-tells-the-update-who-it-was
  (with-uct (run)
    (uct-person-sends run '(uct-plain))
    (uct-agent-sends run '(uct-plain))
    (uct-send run '(uct-plain))
    (destructuring-bind (person agent program) (uct-got run)
      (ok (equal '(:person "user") (second person)))
      (ok (eq :user (third person)))
      (ok (equal '((uct-plain) (:agent "bot") :agent "bot") agent))
      (ok (equal '(:program "program") (second program))))))

(deftest gate-caller-is-a-fact
  (with-uct (run (uct-program :body (lambda (model)
                                      (declare (ignore model))
                                      (list (stack-ui-commands:command-button
                                             'uct-archive :arguments '(:note 1))))))
    (uct-act run '("main" "uct-archive") :click)
    (ok (null (uct-ran run)) "the button is enabled, for the person: an agent's click runs nothing")
    (uct-fire run '("main" "uct-archive") :click)
    (ok (equal '((uct-archive :note 1)) (uct-ran run)) "a person's does")
    (uct-send run '(uct-sync))
    (ok (= 1 (length (uct-ran run))) "forbidden for the program")
    (uct-person-sends run '(uct-sync))
    (ok (equal '(uct-sync) (second (uct-ran run))) "and not for the person")))

(deftest gate-agent-of-a-view
  ;; a view whose principal is an agent: *UI-EVENT-ORIGIN* is :USER there
  (with-uct (run nil :stale-rules +uct-rebase+)
    (ok (eq :unavailable (uct-verdict run '(uct-archive :note 1) '(:agent "eve"))))
    (ok (null (uct-ran run))))
  (with-uct (run nil :stale-rules +uct-rebase+ :agent-access :read)
    (ok (eq :not-allowed (uct-verdict run '(uct-plain) '(:agent "eve")))
        "the run's agents may only read")
    (ok (null (uct-verdict run '(uct-plain) "Ada")) "a person's view is not asked")
    (ok (equal '((uct-plain)) (uct-ran run)))))

(deftest gate-takes-the-strictest-answer
  (with-uct (run)
    (uct-agent-sends run '(uct-robot))
    (ok (null (uct-ran run))
        "a rule that permits an agent what the person may not do changes nothing")
    (uct-person-sends run '(uct-careful))
    (ok (equal '((uct-careful)) (uct-ran run)) "permitted for a person")
    (uct-agent-sends run '(uct-careful))
    (ok (eq :alert (uct-shown run)) "asked for an agent")
    (ok (= 1 (length (uct-ran run))))))

(deftest gate-program-is-not-above-the-person
  (with-uct (run (uct-program :model (make-uct-model :mode "read-only")))
    (uct-send run '(uct-rename :note 1 :title "a"))
    (ok (null (uct-ran run)))))

;;; ---- A button that was enabled when the agent read it ----

(deftest gate-judges-now-and-not-what-was-read
  (flet ((body (model)
           (declare (ignore model))
           (list (stack-ui-commands:command-button 'uct-rename
                                                   :arguments '(:note 1 :title "a")))))
    (with-uct (run (uct-program :body #'body))
      ;; the mode changes in the batch that handles the click, before it
      (ui-send '(:mode "read-only") run)
      (uct-act run '("main" "uct-rename") :click)
      (ok (equal "read-only" (uct-mode (ui-model run))))
      (ok (null (uct-ran run))))
    (with-uct (run (uct-program :body #'body))
      ;; the policy changes and no commit is made: the button is still enabled
      (with-uct-policy (uct-can-edit (forbid :id "uct-closed" :feedback "Closed"))
        (ok (eq t (uct-prop run '("main" "uct-rename") :enabled)))
        (uct-act run '("main" "uct-rename") :click)
        (ok (null (uct-ran run)) "an agent")
        (uct-person-sends run '(uct-rename :note 1 :title "a"))
        (ok (null (uct-ran run)) "a person")))))

(deftest gate-no-way-to-a-disabled-or-hidden-command
  (flet ((body (model)
           (declare (ignore model))
           (list (stack-ui-commands:command-button 'uct-rename :key "disabled"
                                                   :arguments '(:note 1 :title "a"))
                 (stack-ui-commands:command-button 'uct-rename :key "hidden" :unavailable :hide
                                                   :arguments '(:note 1 :title "a")))))
    (with-uct (run (uct-program :body #'body :model (make-uct-model :mode "read-only")))
      (ok (eq :disabled (ui-error-reason
                         (refusal (lambda () (uct-act run '("main" "disabled") :click))))))
      (ok (eq :hidden (ui-error-reason
                       (refusal (lambda () (uct-act run '("main" "hidden") :click))))))
      (uct-agent-sends run '(uct-rename :note 1 :title "a"))
      (ok (eq :unavailable
              (uct-refused (lambda ()
                             (uct-run-command run '(uct-rename :note 1 :title "a"))))))
      (uct-open-palette run)
      (uct-act run +uct-line+ :change :value "uct-rename 1 \"a\"")
      (uct-act run +uct-line+ :submit)
      (ok (null (uct-ran run))))))

;;; ---- The access policy of the run ----

(defun uct-access (&rest command-rules)
  "An access policy that lets an agent read and act; COMMAND-RULES say what it runs."
  (stack-policy:make-policy
   :name "uct-access"
   :rules (append command-rules
                  '((permit :id "uct-read" :action "read")
                    (permit :id "uct-click" :action "click")
                    (permit :id "uct-change" :action "change")
                    (permit :id "uct-submit" :action "submit")
                    (permit :id "uct-activate" :action "activate")
                    (permit :id "uct-dismiss" :action "dismiss")
                    (permit :id "uct-close" :action "close")))))

(deftest gate-asks-the-access-policy
  (with-uct (run nil :agent-access (uct-access '(forbid :id "uct-no-plain" :action "command"
                                                 :resource "uct-plain")
                                               '(permit :id "uct-any" :action "command"
                                                 :when (effect "write")))
                     :stale-rules +uct-rebase+)
    (uct-agent-sends run '(uct-plain))
    (ok (null (uct-ran run)) "the click is allowed and the command is not")
    (ok (eq :not-allowed (uct-verdict run '(uct-plain) '(:agent "eve"))))
    (uct-agent-sends run '(uct-note :text "a"))
    (ok (equal '((uct-note :text "a")) (uct-ran run)) "a rule on the effect")
    (uct-agent-sends run '(uct-purge))
    (ok (null (uct-shown run)) "destructive: no rule decides, which is a refusal")
    (uct-person-sends run '(uct-plain))
    (ok (= 2 (length (uct-ran run))) "a person is not asked for it"))
  (with-uct (run nil :agent-access (uct-access '(permit :id "uct-here" :action "command"
                                                 :when (run "uct-run-1")))
                     :name "uct-run-1")
    (uct-agent-sends run '(uct-plain))
    (ok (equal '((uct-plain)) (uct-ran run)) "the run's name is in the context")))

;;; ---- Explained, tried ----

(deftest gate-refusal-is-explained-to-a-view
  (with-uct (run (uct-program :model (make-uct-model :mode "read-only"))
                 :stale-rules +uct-rebase+)
    (multiple-value-bind (reason explanation)
        (uct-verdict run '(uct-rename :note 77123 :title "quagmire"))
      (ok (eq :unavailable reason))
      (ok (eq :refused (getf explanation :status)))
      (ok (eq :unavailable (getf explanation :reason)))
      (ok (plusp (length (getf explanation :text))))
      (ok (not (uct-has "quagmire" explanation)))
      (ok (not (uct-has "77123" explanation))))))

(deftest-parametrize gate-text-of-a-reason
    ((reason own)
     ;; ui-protocol has texts for the first two
     (:invalid nil) (:gone nil)
     (:unavailable t) (:not-allowed t) (:incomplete t) (:person-only t) (:busy t)
     (:unreadable t) (:secret-argument t) (:unknown-command t) (:refused t))
  (with-uct (run)
    (let* ((because (list (list :rejected 1 reason)))
           (text (ui-refusal-text reason because run)))
      (ok (stringp text))
      (ok (plusp (length text)))
      (when own
        (ok (not (search "the update refused the message" text)) "a text of its own")
        (ok (equal text (ui-refusal-text reason nil run)) "a fixed one")))))

(deftest gate-a-trial-has-no-effect
  (with-uct (run nil :stale-rules +uct-rebase+)
    (uct-send run '(:replay (uct-purge)))
    (let* ((view (make-headless-view run :principal "Ada"))
           (model (ui-model run))
           (result (headless-view-fire view '("main" "replay") :click)))
      (ok (eq :applied (getf result :status)))
      (ok (eq model (ui-model run)) "tried, and nothing done")
      (ok (null (uct-state run)))
      (ui-step run)
      (ok (eq :alert (uct-shown run)))
      (uct-answer run "Run")
      (ok (equal '((uct-purge)) (uct-ran run)))
      (ok (null (uct-shown run)) "one question was asked, not two"))))

;;; ---- The declared shortcuts ----

(deftest gate-shortcuts-of-the-commands
  (with-uct (run (uct-program :command-shortcuts t))
    (uct-fire run nil :shortcut "Ctrl+Shift+p")
    (ok (equal '((uct-plain)) (uct-ran run)))
    (uct-fire run nil :shortcut "Ctrl+j")
    (ok (equal '(:own-shortcut) (second (uct-ran run))))
    (uct-fire run nil :shortcut "F2")
    (ok (eq :form (uct-shown run)) "arguments are missing"))
  (with-uct (run)
    (uct-fire run nil :shortcut "Ctrl+Shift+p")
    (ok (null (uct-ran run)) "not by default")))
