(in-package #:ui-protocol/tests)

;;; subscription-test: every, app-event, shortcut, tick, on the virtual clock.
;;; Brief: "Subscriptions", "Commands" (tick), "Testing / U0: headless"
;;; (ui-advance); src/commands.lisp header.

(defun ticks-of (run)
  (remove-if-not (lambda (m) (and (consp m) (eq (first m) :tick))) (ui-model run)))

(defun toggled-program (subscriptions-when-on)
  "Records messages; :off / :on switch SUBSCRIPTIONS-WHEN-ON (a function of no
arguments) out and in."
  (make-program :model '(:on)
                :update (lambda (m msg)
                          (values (case msg
                                    (:off (cons :off (remove :on m)))
                                    (:on (cons :on (remove :off m)))
                                    (t (append m (list msg))))
                                  nil))
                :subscriptions (lambda (m) (when (member :on m) (funcall subscriptions-when-on)))
                :view (lambda (m) (declare (ignore m)) (window nil :key "w"))))

;;; Brief "Subscriptions": (every seconds message) with the clock time appended.
(deftest every-on-virtual-clock
  (let* ((program (toggled-program (lambda () (list (every 1 :tick)))))
         (run (make-headless-ui program))
         (views-before (views program)))
    (ui-advance run 3)
    (ok (equalp '((:tick 1) (:tick 2) (:tick 3)) (ticks-of run)) "one message per second, in order")
    (ok (= (+ views-before 3) (views program)) "a batch after each firing")
    (ui-advance run 0.5)
    (ok (= 3 (length (ticks-of run))) "nothing before the next second")))

;;; Brief "Subscriptions": started and stopped by an EQUAL diff after each batch.
(deftest subscriptions-diffed
  (let ((run (make-headless-ui (toggled-program (lambda () (list (every 2 :tick)))))))
    (ui-advance run 1)
    (send-step run :unrelated)
    (ui-advance run 1)
    (ok (equalp '((:tick 2)) (ticks-of run))
        "an unchanged subscription keeps its phase across views")
    (send-step run :off)
    (ui-advance run 10)
    (ok (equalp '((:tick 2)) (ticks-of run)) "a subscription gone from the list is stopped")
    (send-step run :on)
    (ui-advance run 2)
    (ok (equalp '((:tick 2) (:tick 14)) (ticks-of run)) "started again, from the time it came back")))

;;; Brief "Subscriptions": app-event and shortcut go through BACKEND-SUBSCRIBE.
(deftest app-events-and-shortcuts
  (let* ((run (make-headless-ui
               (toggled-program (lambda () (list (every 5 :tick)
                                                 (app-event :appearance :theme)
                                                 (shortcut "ctrl+s" :save))))))
         (backend (backend-of run)))
    (ok (equal '((:app-event :appearance :theme) (:shortcut "Ctrl+s" :save))
               (headless-subscriptions backend))
        "app-event and shortcut reach BACKEND-SUBSCRIBE (EVERY does not)")
    (ok (equal '(:theme :dark) (ui-fire run nil :appearance :dark)) "handle 0 is the app")
    (ok (eq :save (ui-fire run nil :shortcut "Ctrl+s")))
    (ok (null (ui-fire run nil :scale 2)) "no subscription for :scale: dropped")
    (ui-step run)
    (ok (equal '(:on (:theme :dark) :save) (ui-model run)))
    (send-step run :off)
    (ok (null (headless-subscriptions backend)) "BACKEND-UNSUBSCRIBE when they leave the list")
    (ok (null (ui-fire run nil :appearance :light)))))

;;; Brief "Commands": tick timing on the virtual clock.
(deftest tick-timing
  (let ((run (make-headless-ui
              (make-program :model '() :command (batch (tick 2 :message :beep) (tick 0.5))
                            :view (lambda (m) (declare (ignore m)) (window nil :key "w"))))))
    (ui-advance run 0.5)
    (ok (equalp '((:tick 0.5)) (ui-model run)) "the default message is :tick")
    (ui-advance run 1)
    (ok (equalp '((:tick 0.5)) (ui-model run)))
    (ui-advance run 0.5)
    (ok (equalp '((:tick 0.5) (:beep 2)) (ui-model run)) "due at 2: the clock time is appended")
    (ui-advance run 5)
    (ok (= 2 (length (ui-model run))) "a tick fires once")))

;;; src/commands.lisp header: subscription values and their checks.
(deftest subscription-shapes
  (ok (equal '(:every 1 :t) (every 1 :t)))
  (ok (equal '(:every 0.25 (:t 1)) (every 0.25 '(:t 1))))
  (ok (signals (every 0 :t) 'type-error))
  (ok (signals (every -1 :t) 'type-error))
  (ok (equal '(:app-event :open-files :files) (app-event :open-files :files)))
  (dolist (kind '(:appearance :scale :activate :deactivate :reopen :open-files))
    (ok (equal (list :app-event kind :m) (app-event kind :m))))
  (ok (signals (app-event :hover :m) 'type-error))
  (ok (equal '(:shortcut "Ctrl+Shift+z" :redo) (shortcut "shift+ctrl+z" :redo)) "canonical chord")
  (ok (signals (shortcut "Ctrl+" :x) 'canvas:canvas-error)))
