(in-package #:ui-protocol/tests)

;;; thread-test: ui-call, ui-send from many threads, the wrong-thread condition,
;;; float traps.
;;; Brief: "Threading and the loop" (the UI thread, off-thread work, float
;;; traps), "Backend protocol" rules; src/run.lisp and src/threads.lisp headers.
;;; Threads get the run as an argument: special bindings are per thread.

(defun quiet-program ()
  (make-program :model '() :view (lambda (m) (declare (ignore m)) (window nil :key "w"))))

(defun spawn (function)
  "Run FUNCTION on a new thread. -> a function returning (values done-p result status)."
  (let ((lock (bt:make-lock)) (done nil) (result nil) (status nil))
    (bt:make-thread (lambda ()
                      (multiple-value-bind (r s)
                          (handler-case (values (multiple-value-list (funcall function)) :ok)
                            (error (c) (values c :error)))
                        (bt:with-lock-held (lock) (setf result r status s done t))))
                    :name "ui-protocol test worker")
    (lambda () (bt:with-lock-held (lock) (values done result status)))))

(defun pump-until-done (run probe &key (timeout 10))
  (step-until run (lambda () (values (funcall probe))) :timeout timeout))

;;; Brief "Off-thread work": UI-CALL runs FUNCTION on the UI thread.
(deftest ui-call-runs-on-ui-thread
  (let* ((run (make-headless-ui (quiet-program)))
         (ui-thread (bt:current-thread))
         (probe (spawn (lambda () (ui-call (lambda () (values (bt:current-thread) 2 3))
                                           :run run :wait t)))))
    (ok (pump-until-done run probe) "the caller got an answer while the UI thread ran batches")
    (multiple-value-bind (done result status) (funcall probe)
      (declare (ignore done))
      (ok (eq :ok status) (format nil "status ~S ~A" status result))
      (ok (and (listp result) (eq ui-thread (first result))) "FUNCTION ran on the UI thread")
      (ok (and (listp result) (equal '(2 3) (rest result))) ":WAIT T returns every value"))))

(deftest ui-call-on-ui-thread-is-direct
  (let ((run (make-headless-ui (quiet-program))))
    (ok (equal '(42 :x) (multiple-value-list (ui-call (lambda () (values 42 :x)) :run run :wait t)))
        "on the UI thread FUNCTION runs at once (no deadlock)")))

(define-condition worker-failure (error) ())

;;; Brief "Conditions and restarts": "ui-call :wait t re-signals the function's
;;; condition in the calling thread".
(deftest ui-call-wait-resignals
  (let* ((run (make-headless-ui (quiet-program)))
         (probe (spawn (lambda () (ui-call (lambda () (error 'worker-failure)) :run run :wait t)))))
    (ok (pump-until-done run probe))
    (multiple-value-bind (done result status) (funcall probe)
      (declare (ignore done))
      (ok (eq :error status))
      (ok (typep result 'worker-failure) "the caller gets the function's condition"))
    (ok (zerop (ui-step run)) "the UI thread goes on")))

(deftest ui-call-no-wait
  (let* ((run (make-headless-ui (quiet-program)))
         (lock (bt:make-lock)) (ran-on nil)
         (probe (spawn (lambda ()
                         (ui-call (lambda () (bt:with-lock-held (lock) (setf ran-on (bt:current-thread))))
                                  :run run)))))
    (ok (pump-until-done run probe))
    (multiple-value-bind (done result) (funcall probe)
      (declare (ignore done))
      (ok (equal '(nil) result) "without :WAIT, UI-CALL returns NIL"))
    (ok (step-until run (lambda () (bt:with-lock-held (lock) ran-on))))
    (ok (eq (bt:current-thread) (bt:with-lock-held (lock) ran-on)))))

;;; Brief "Messages": UI-SEND is thread-safe; per-thread order is kept.
(deftest ui-send-from-many-threads
  (let* ((run (make-headless-ui (quiet-program)))
         (probes (loop for thread-id below 4
                       collect (let ((id thread-id))
                                 (spawn (lambda ()
                                          (dotimes (i 50) (ui-send (list id i) run))
                                          :sent))))))
    (ok (step-until run (lambda () (cl:every (lambda (p) (values (funcall p))) probes))))
    (ok (step-until run (lambda () (= 200 (length (ui-model run))))) "all 200 messages arrive")
    (let ((model (ui-model run)))
      (ok (loop for id below 4
                always (equal (loop for i below 50 collect (list id i))
                              (remove-if-not (lambda (m) (eql id (first m))) model)))
          "each thread's messages in the order it sent them"))))

;;; Brief "Backend protocol": run work off the UI thread -> UI-WRONG-THREAD.
(deftest wrong-thread
  (let* ((run (make-headless-ui
               (fixed-view (lambda (m) (declare (ignore m))
                             (window (list (button "B" :key "b" :on-click :b)) :key "w")))))
         (ui-thread (bt:current-thread))
         (handle (ui-handle run '("w" "b"))))
    (flet ((off-thread (thunk)
             (let ((probe (spawn thunk)))
               (loop repeat 1000 until (funcall probe) do (sleep 0.01))
               (multiple-value-bind (done result status) (funcall probe)
                 (declare (ignore done))
                 (values result status)))))
      (multiple-value-bind (c status) (off-thread (lambda () (ui-step run)))
        (ok (and (eq status :error) (typep c 'ui-wrong-thread)) "UI-STEP off the UI thread")
        (when (typep c 'ui-wrong-thread)
          (ok (eq ui-thread (ui-error-expected c)) "EXPECTED is the UI thread")
          (ok (not (eq ui-thread (ui-error-thread c))) "THREAD is the caller")))
      (multiple-value-bind (c status) (off-thread (lambda () (ui-dispatch run handle :click)))
        (ok (and (eq status :error) (typep c 'ui-wrong-thread)) "UI-DISPATCH off the UI thread")
        (when (typep c 'ui-wrong-thread)
          (ok (eq 'ui-dispatch (ui-error-operation c)))))
      (multiple-value-bind (c status) (off-thread (lambda () (ui-fire run '("w" "b") :click)))
        (ok (and (eq status :error) (typep c 'ui-wrong-thread)) "UI-FIRE off the UI thread"))
      (multiple-value-bind (c status) (off-thread (lambda () (ui-snapshot run)))
        (ok (and (eq status :error) (typep c 'ui-wrong-thread)) "UI-SNAPSHOT off the UI thread")))
    (ok (zerop (ui-step run)) "nothing was queued")))

;;; UI-MODEL from another thread reads through UI-CALL.
(deftest ui-model-from-another-thread
  (let* ((run (make-headless-ui (quiet-program)))
         (probe (progn (ui-send :one run) (ui-step run)
                       (spawn (lambda () (ui-model run))))))
    (ok (pump-until-done run probe))
    (ok (equal '((:one)) (nth-value 1 (funcall probe))))))

;;; Brief "Float traps": WITH-TOOLKIT-FLOAT-TRAPS masks traps inside only.
(deftest float-traps-masked
  ;; Only the inside is checked: Apple arm64 has no trapping floating point,
  ;; so "traps are back outside" cannot be observed on every runner.
  (let ((inside (with-toolkit-float-traps () (/ 1d0 *zero*))))
    (ok (and (floatp inside) (> inside most-positive-double-float))
        "a float division by zero returns infinity inside"))
  (let ((inside (with-toolkit-float-traps () (* most-positive-double-float (+ 2d0 *zero*)))))
    (ok (and (floatp inside) (> inside most-positive-double-float)) "an overflow too"))
  (ok (equal '(1 2) (multiple-value-list (with-toolkit-float-traps () (values 1 2))))
      "it returns BODY's values"))
