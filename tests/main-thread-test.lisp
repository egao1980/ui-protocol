(in-package #:ui-protocol/tests)

;;; main-thread-test: UI-MAIN-THREAD-P and RUN-UI's thread 0 hand-off
;;; (ui-protocol#2). Brief: "Threading and the loop" (macOS and the live
;;; image), "Conditions and restarts" (UI-NOT-MAIN-THREAD, RUN-ON-MAIN-THREAD);
;;; src/threads.lisp and src/run.lisp headers.
;;;
;;; The hand-off tests call RUN-UI from a worker thread and stop
;;; trivial-main-thread's runner after each run; nothing serves the runner
;;; before, so each hand-off starts it on thread 0.
;;;
;;; SBCL, ECL: cl-repo test runs Rove on thread 0, which waits while the
;;; runner interrupts it. Run elsewhere, thread 0 is busy with something the
;;; tests do not know, and they skip.
;;;
;;; CCL (ui-protocol#8): Rove runs in listener(1) and thread 0 (the initial
;;; process) runs CCL's housekeeping loop. The hand-off takes thread 0 over
;;; and gives it back its housekeeping toplevel when the runner stops (src/
;;; threads.lisp, "CCL"); HAND-OFF-GIVES-THREAD-0-BACK checks that the image
;;; lives on. Run on thread 0 itself, the takeover would unwind Rove (CCL
;;; takes over with a throw to toplevel, it does not interrupt and resume),
;;; so the tests skip there; cl-repo test never runs Rove there on CCL.

(defclass main-thread-backend (headless-backend) ()
  (:documentation "A headless backend that says it needs thread 0, like an in-process
macOS toolkit."))

(defmethod backend-requires-main-thread-p ((b main-thread-backend))
  t)

(defun thread-recording-program (box)
  "A program that records the thread of its first UI-VIEW in (CAR BOX), then quits
from its loop: the first mount's effect sends :STOP, whose command is :QUIT."
  (make-program :model '(:ran)
                :command (effect (lambda () :stop))
                :update (lambda (m message)
                          (values m (and (eq message :stop) :quit)))
                :view (lambda (m)
                        (declare (ignore m))
                        (unless (car box) (setf (car box) (bt:current-thread)))
                        (window nil :key "w"))))

(defun on-thread-0-p ()
  (trivial-main-thread:main-thread-p))

(defun hand-off-testable-p ()
  "True where the hand-off tests can start the runner on thread 0 (header)."
  #+ccl (not (on-thread-0-p))
  #-ccl (on-thread-0-p))

(defparameter +no-hand-off+
  #+ccl "on CCL the takeover of thread 0 would unwind the test runner running there"
  #-ccl "the test runner is not on thread 0")

(defun runner-running-p ()
  trivial-main-thread::*main-runner-running-p*)

(defun handing-off (thunk)
  "Call THUNK on a worker while this thread waits; the worker stops
trivial-main-thread's runner when done, and this thread waits until thread 0
left it. -> (values result status)."
  (multiple-value-prog1
      (call-with-deadline
       (lambda ()
         (unwind-protect (funcall thunk)
           (ignore-errors (trivial-main-thread:stop-main-runner))))
       :timeout 30)
    (loop repeat 200 while (runner-running-p) do (sleep 0.05))))

(deftest ui-main-thread-p-is-thread-0
  (ok (eq (and (ui-main-thread-p) t) (and (trivial-main-thread:main-thread-p) t))
      "agrees with trivial-main-thread on this thread")
  (multiple-value-bind (result status) (call-with-deadline (lambda () (list (ui-main-thread-p))))
    (ok (eq :ok status))
    (ok (equal '(nil) result) "false on a fresh thread")))

(deftest not-main-thread-offers-run-on-main-thread
  (multiple-value-bind (result status)
      (call-with-deadline
       (lambda ()
         (let ((box (list nil)))
           (block probe
             (handler-bind ((ui-not-main-thread
                              (lambda (c)
                                (return-from probe
                                  (list :signalled
                                        (and (find-restart 'run-on-main-thread c) t)
                                        (ui-error-operation c)
                                        (eq (ui-error-expected c) (trivial-main-thread:main-thread))
                                        (eq (ui-error-thread c) (bt:current-thread))
                                        (car box))))))
               (run-ui (thread-recording-program box)
                       :backend (make-instance 'main-thread-backend))
               (list :not-signalled))))))
    (ok (eq :ok status) (format nil "status ~S ~A" status result))
    (ok (eq :signalled (first result)) "a backend that needs thread 0, off thread 0")
    (ok (second result) "RUN-ON-MAIN-THREAD is available")
    (ok (eq 'run-ui (third result)) "OPERATION is RUN-UI")
    (ok (fourth result) "EXPECTED is thread 0")
    (ok (fifth result) "THREAD is the caller")
    (ok (null (sixth result)) "nothing ran before the restart")))

(defun run-on-thread-0-here ()
  "RUN-UI with a backend that needs thread 0, called on thread 0.
-> (model view-thread stop-count calling-thread)."
  (let* ((box (list nil))
         (backend (make-instance 'main-thread-backend))
         (model (run-ui (thread-recording-program box) :backend backend)))
    (list model (car box) (headless-stop-count backend) (bt:current-thread))))

(deftest needs-main-thread-on-thread-0-runs-here
  (multiple-value-bind (result status)
      (cond ((on-thread-0-p) (values (run-on-thread-0-here) :ok))
            ;; CCL: get onto thread 0 through the hand-off first.
            ((hand-off-testable-p)
             (handing-off (lambda ()
                            (ui-protocol::%call-on-main-thread #'run-on-thread-0-here))))
            (t (values nil :skip)))
    (if (eq status :skip)
        (skip +no-hand-off+)
        (destructuring-bind (&optional model view-thread stop-count caller) result
          (ok (eq :ok status) (format nil "status ~S ~A" status result))
          (ok (equal '(:ran) model) "RUN-UI returns the model")
          (ok (eq (trivial-main-thread:main-thread) caller) "RUN-UI was called on thread 0")
          (ok (eq caller view-thread) "the view ran on that thread")
          (ok (eql 1 stop-count))))))

(deftest run-on-main-thread-restart-hands-off
  (if (hand-off-testable-p)
      (let ((box (list nil))
            (backend (make-instance 'main-thread-backend))
            (thread-0 (trivial-main-thread:main-thread)))
        (multiple-value-bind (result status)
            (handing-off
             (lambda ()
               (handler-bind ((ui-not-main-thread
                                (lambda (c)
                                  (invoke-restart (find-restart 'run-on-main-thread c)))))
                 (list (run-ui (thread-recording-program box) :backend backend)))))
          (ok (eq :ok status) (format nil "status ~S ~A" status result))
          (ok (equal '((:ran)) result) "the caller gets the run's model")
          (ok (eq thread-0 (car box)) "the view ran on thread 0")
          (ok (= 1 (headless-stop-count backend)) "BACKEND-STOP ran once")))
      (skip +no-hand-off+)))

(deftest on-main-thread-t-hands-off
  (if (hand-off-testable-p)
      (let ((box (list nil))
            (thread-0 (trivial-main-thread:main-thread))
            (signalled nil))
        (multiple-value-bind (result status)
            (handing-off
             (lambda ()
               (handler-bind ((ui-not-main-thread (lambda (c)
                                                    (declare (ignore c))
                                                    (setf signalled t))))
                 (list (run-ui (thread-recording-program box)
                               :backend (make-instance 'headless-backend)
                               :on-main-thread t)))))
          (ok (eq :ok status) (format nil "status ~S ~A" status result))
          (ok (equal '((:ran)) result) "the caller gets the run's model")
          (ok (eq thread-0 (car box)) "the view ran on thread 0")
          (ok (not signalled) ":ON-MAIN-THREAD T signals nothing")))
      (skip +no-hand-off+)))

(define-condition hand-off-failure (error) ())

(deftest hand-off-resignals-in-caller
  (if (hand-off-testable-p)
      (let ((trivial-main-thread:*on-error* :resignal))
        (multiple-value-bind (result status)
            (handing-off
             (lambda ()
               (run-ui (make-program :model nil
                                     :view (lambda (m)
                                             (declare (ignore m))
                                             (error 'hand-off-failure)))
                       :backend (make-instance 'headless-backend)
                       :on-main-thread t)))
          (ok (eq :error status) (format nil "status ~S ~A" status result))
          (ok (typep result 'ui-view-error) "the run's error reaches the caller")
          (ok (and (typep result 'ui-view-error)
                   (typep (ui-error-cause result) 'hand-off-failure)))))
      (skip +no-hand-off+)))

(defun thread-0-toplevel ()
  "Thread 0's toplevel function on CCL, NIL elsewhere."
  #+ccl (ui-protocol::%ccl-initial-toplevel)
  #-ccl nil)

(deftest hand-off-gives-thread-0-back
  ;; ui-protocol#8: on CCL, trivial-main-thread's own takeover left thread 0
  ;; without a toplevel, and stopping the runner ended the image (status 0).
  (if (hand-off-testable-p)
      (let ((before (thread-0-toplevel)))
        (dotimes (round 2)
          (let ((box (list nil)))
            (multiple-value-bind (result status)
                (handing-off
                 (lambda ()
                   (list (run-ui (thread-recording-program box)
                                 :backend (make-instance 'headless-backend)
                                 :on-main-thread t))))
              (ok (eq :ok status) (format nil "round ~D: status ~S ~A" round status result))
              (ok (eq (trivial-main-thread:main-thread) (car box))
                  (format nil "round ~D: the view ran on thread 0" round))
              (ok (not (runner-running-p)) (format nil "round ~D: the runner stopped" round))
              (ok (bt:thread-alive-p (trivial-main-thread:main-thread))
                  (format nil "round ~D: thread 0 lives on" round))
              (ok (eq before (thread-0-toplevel))
                  (format nil "round ~D: thread 0 has its toplevel back" round)))))
        #+ccl
        (let ((h trivial-main-thread::*housekeeping*))
          (ok (not (and h (bt:thread-alive-p h)))
              "the moved housekeeping thread is gone: thread 0 does housekeeping again")))
      (skip +no-hand-off+)))
