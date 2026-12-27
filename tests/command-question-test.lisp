(in-package #:ui-protocol/tests)

;;; command-question-test (#131): each question of the approval queue is an alert of its own,
;;; so an answer reaches the question it was meant for.

(defun uct-choice (run)
  "The answers of the alert that is shown, the first one first."
  (mapcar #'first (uct-prop run (uct-alert run) :buttons)))

(deftest a-question-has-a-key-of-its-own
  (with-uct (run)
    (ok (null (stack-ui-commands:command-approval-key (ui-model run))) "nothing asks")
    ;; twice the same words
    (uct-agent-sends run '(uct-purge))
    (uct-agent-sends run '(uct-purge))
    (let ((first (uct-alert run)) (text (uct-alert-text run)))
      (ok (apply #'snap run first))
      (uct-send run '(:replay nil))
      (ok (equal first (uct-alert run)) "a redraw asks the same question")
      (uct-answer run "Do not run")
      (ok (equal text (uct-alert-text run)))
      (ng (equal first (uct-alert run)) "the next one is another node")
      (ng (apply #'snap run first)))
    (uct-answer run "Do not run")
    (ok (null (stack-ui-commands:command-approval-key (ui-model run))))))

(deftest a-form-hides-the-question
  (with-uct (run)
    (uct-agent-sends run '(uct-purge))
    (uct-person-sends run '(uct-tag))
    (ok (eq :form (uct-shown run)))
    (ok (null (stack-ui-commands:command-approval-key (ui-model run)))
        "no alert is shown, so there is no key")))

(deftest an-answer-to-a-question-that-is-gone
  (with-uct (run)
    (dotimes (i 2) (uct-agent-sends run '(uct-purge)))
    (let ((first (uct-alert run)))
      (uct-answer run "Do not run")
      (testing "an agent"
        (dolist (action '((:dismiss :value "Run") (:close)))
          (ok (signals (apply #'uct-act run first action) 'ui-not-actionable))))
      (testing "a person"
        (ignore-errors (uct-fire run first :button "Run")))
      (ok (null (uct-ran run)) "nothing was approved")
      (ok (eq :alert (uct-shown run)) "the next question waits for its own answer")
      (uct-answer run "Run")
      (ok (equal '((uct-purge)) (uct-ran run))))))

(deftest the-safe-answer-is-first
  (with-uct (run)
    (dotimes (i 2) (uct-agent-sends run '(uct-purge)))
    (dotimes (i 2)
      (ok (equal "Do not run" (first (uct-choice run))))
      (uct-answer run "Do not run"))))

(deftest a-redraw-of-the-same-question-changes-no-node
  (with-uct (run)
    (uct-agent-sends run '(uct-purge))
    (let ((handle (ui-handle run (uct-alert run))) (buttons (uct-prop run (uct-alert run) :buttons)))
      ;; the program makes the handlers anew at each redraw, and they are equal
      (dotimes (i 3)
        (uct-send run '(:replay nil))
        (ok (eql handle (ui-handle run (uct-alert run))))
        (ok (eq buttons (uct-prop run (uct-alert run) :buttons)) "no op replaced them")))))
