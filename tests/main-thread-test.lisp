(in-package #:ui-protocol/tests)

;;; main-thread-test: UI-MAIN-THREAD-P and RUN-UI's thread 0 hand-off
;;; (ui-protocol#2). Brief: "Threading and the loop" (macOS and the live
;;; image), "Conditions and restarts" (UI-NOT-MAIN-THREAD, RUN-ON-MAIN-THREAD);
;;; src/threads.lisp and src/run.lisp headers.
;;;
;;; The hand-off tests need the test runner on thread 0 (cl-repo test runs
;;; Rove there) and are skipped elsewhere. They let trivial-main-thread start
;;; its runner by interrupting thread 0 while it waits, and stop it after.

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

(defun handing-off (thunk)
  "Call THUNK on a worker while this thread (thread 0) waits; the worker stops
trivial-main-thread's runner when done. -> (values result status)."
  (call-with-deadline
   (lambda ()
     (unwind-protect (funcall thunk)
       (ignore-errors (trivial-main-thread:stop-main-runner))))
   :timeout 30))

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

(deftest needs-main-thread-on-thread-0-runs-here
  (if (on-thread-0-p)
      (let* ((box (list nil))
             (backend (make-instance 'main-thread-backend))
             (model (run-ui (thread-recording-program box) :backend backend)))
        (ok (equal '(:ran) model) "RUN-UI returns the model")
        (ok (eq (bt:current-thread) (car box)) "the view ran on this thread")
        (ok (= 1 (headless-stop-count backend))))
      (skip "the test runner is not on thread 0")))

(deftest run-on-main-thread-restart-hands-off
  (if (on-thread-0-p)
      (let ((box (list nil))
            (backend (make-instance 'main-thread-backend))
            (thread-0 (bt:current-thread)))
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
      (skip "the test runner is not on thread 0")))

(deftest on-main-thread-t-hands-off
  (if (on-thread-0-p)
      (let ((box (list nil))
            (thread-0 (bt:current-thread))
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
      (skip "the test runner is not on thread 0")))

(define-condition hand-off-failure (error) ())

(deftest hand-off-resignals-in-caller
  (if (on-thread-0-p)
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
      (skip "the test runner is not on thread 0")))
