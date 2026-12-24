(in-package #:ui-protocol/tests)

;;; wait-deadline-test (ui-protocol#14, folded into slice UD): UI-WAIT-FOR on
;;; the UI thread handles everything that is due at the deadline, and checks
;;; again, before it signals UI-WAIT-TIMEOUT.

(defun two-timers-program ()
  "Two ticks due at 5 seconds. The view says \"done\" once the second one arrived."
  (make-program :command (batch (tick 5 :message :first) (tick 5 :message :second))
                :update (lambda (model message)
                          (values (append model (list (first message))) nil))
                :view (lambda (model)
                        (window (list (text (if (member :second model) "done" "waiting")
                                            :key "state"))
                                :key "w"))))

(deftest wait-handles-everything-due-at-the-deadline
  (let ((run (make-headless-ui (two-timers-program))))
    (unwind-protect
         (progn
           (ok (equal '(("w" "state")) (ui-wait-for '(:name "done") :run run :timeout 5))
               "the second timer due at the deadline makes the spec match")
           (ok (= 5 (backend-clock (backend-of run))) "the clock stands at the deadline")
           (ok (equal '(:first :second) (ui-model run))))
      (ui-stop run))))

(deftest wait-times-out-after-what-was-due
  (let ((run (make-headless-ui (two-timers-program))))
    (unwind-protect
         (progn
           (ok (signals (ui-wait-for '(:name "never") :run run :timeout 5) 'ui-wait-timeout))
           (ok (= 5 (backend-clock (backend-of run))) "the clock moved by exactly the timeout")
           (ok (equal '(:first :second) (ui-model run))
               "both timers due at the deadline were handled first"))
      (ui-stop run))))
