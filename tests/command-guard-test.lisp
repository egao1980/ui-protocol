(in-package #:ui-protocol/tests)

;;; command-guard-test (0.28.0, ui-protocol#129): a form of a command with a secret in it is
;;; the person's to send, also where the refusal :filling-in does not stand in front. The
;;; command program drops an agent's :submit of its own accord.

(defun without-filling-rules ()
  "The default event rules but those of a form a person is filling in: 0.27.1's."
  (remove-if (lambda (rule) (search "FILLING-IN" (prin1-to-string rule))) (ui-event-rules)))

(defun agent-sends-secret-form (run action path)
  "A person fills in the secret form of UCT-LOGIN; the agent does ACTION at PATH."
  (uct-person-sends run '(uct-login :user "ann"))
  (uct-fill run "password" +uct-secret+)
  (funcall action run path))

(defun secret-form-stays (run)
  (ok (null (uct-ran run)) "the command has not run")
  (ok (eq :form (uct-shown run)) "the form is still there")
  (ok (not (uct-secret-p (uct-readable run))) "and tells nothing")
  (uct-submit run)
  (ok (= 1 (length (uct-ran run))) "the person sends it"))

(deftest a-secret-form-behind-an-approval
  (with-uct (run)
    (multiple-value-bind (result questions)
        (approving 'approve (lambda () (agent-sends-secret-form
                                        run (lambda (run path) (uct-act run path :submit)) +uct-form+)))
      (ok (not (typep result 'ui-not-actionable)) "the person let the action through")
      (ok (= 1 (length questions))))
    (secret-form-stays run)))

(deftest a-secret-form-behind-an-excuse
  (with-uct (run nil :event-rules (append (ui-event-rules)
                                          '((stack-logic:rule (:excused ?e)
                                             :- (:event ?e ?v ?h :submit ?c)))))
    (agent-sends-secret-form run (lambda (run path) (uct-act run path :submit)) +uct-form+)
    (secret-form-stays run)))

(deftest a-secret-form-without-the-rules
  (ok (= (- (length (ui-event-rules)) 2) (length (without-filling-rules))))
  (testing "UI-ACT"
    (with-uct (run nil :event-rules (without-filling-rules))
      (agent-sends-secret-form run (lambda (run path) (uct-act run path :submit)) +uct-form+)
      (secret-form-stays run)))
  (testing "an agent that is a view"
    (with-uct (run nil :event-rules (without-filling-rules))
      (agent-sends-secret-form run
                               (lambda (run path)
                                 (headless-view-fire
                                  (make-headless-view run :id :bot :principal '(:agent "bot"))
                                  path :submit)
                                 (ui-step run))
                               +uct-form+)
      (secret-form-stays run))))
