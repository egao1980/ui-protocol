(in-package #:ui-protocol/tests)

;;; engine-test: the backend-facing run engine (ui-protocol#3) and ABORT-RUN
;;; calling BACKEND-QUIT (ui-protocol#4). src/engine.lisp header.
;;;
;;; ENGINE-BACKEND is a backend outside ui-protocol/headless written only
;;; with exported names, the way a U1 or U2 backend is: if it runs a program,
;;; the exported interface is enough to drive the engine.

(defparameter +engine-exports+
  '("MAKE-UI-RUN" "UI-RUN-START" "UI-RUN-STEP" "UI-RUN-WAIT" "UI-RUN-ENQUEUE-CALL"
    "UI-RUN-LIVE-P" "UI-RUN-STATE" "UI-RUN-UI-THREAD" "CHECK-UI-THREAD" "UI-HANDLE-KEY"
    "BACKEND-CLOCK" "BACKEND-WAKE"))

(defclass engine-backend (ui-backend)
  ((run :initform nil :accessor engine-run)
   (ops :initform nil :accessor engine-ops)
   (lock :initform (bt:make-lock "engine-backend") :reader engine-lock)
   (wakes :initform 0 :accessor engine-wakes)
   (quits :initform 0 :accessor engine-quits)
   (stops :initform 0 :accessor engine-stops))
  (:documentation "A recording backend that uses only STACK-UI's exported names."))

(defmethod backend-start ((b engine-backend) run) (setf (engine-run b) run))
(defmethod backend-run-loop ((b engine-backend) run)
  (loop while (ui-run-live-p run)
        do (ui-run-step run 'backend-run-loop)
           (ui-run-wait run)))
(defmethod backend-quit ((b engine-backend)) (incf (engine-quits b)))
(defmethod backend-stop ((b engine-backend)) (incf (engine-stops b)))
(defmethod backend-call ((b engine-backend) thunk) (ui-run-enqueue-call (engine-run b) thunk))
(defmethod backend-wake ((b engine-backend) run)
  (declare (ignore run))
  (bt:with-lock-held ((engine-lock b)) (incf (engine-wakes b))))
(defmethod backend-ui-thread-p ((b engine-backend))
  (eq (bt:current-thread) (ui-run-ui-thread (engine-run b))))
(defmethod backend-supports-p ((b engine-backend) class)
  (declare (ignore class))
  t)
(defmethod backend-create ((b engine-backend) handle node props)
  (declare (ignore node props))
  (push (list :create handle) (engine-ops b)))
(defmethod backend-set ((b engine-backend) handle prop value node)
  (declare (ignore node))
  (push (list :set handle prop value) (engine-ops b)))
(defmethod backend-insert ((b engine-backend) parent handle index)
  (push (list :insert parent handle index) (engine-ops b)))
(defmethod backend-remove ((b engine-backend) parent handle)
  (push (list :remove parent handle) (engine-ops b)))
(defmethod backend-destroy ((b engine-backend) handle)
  (push (list :destroy handle) (engine-ops b)))
(defmethod backend-commit ((b engine-backend))
  (push (list :commit) (engine-ops b)))

(defun counter-window-program (&key quit-at)
  "Model: an integer. :INC adds one; at QUIT-AT the command is :QUIT."
  (make-program :model 0
                :update (lambda (m message)
                          (let ((m (if (eq message :inc) (1+ m) m)))
                            (values m (and quit-at (>= m quit-at) :quit))))
                :view (lambda (m)
                        (window (list (text (princ-to-string m) :key "n")) :key "w"))))

(deftest engine-names-are-exported
  (dolist (name +engine-exports+)
    (ok (eq :external (nth-value 1 (find-symbol name '#:stack-ui))) name)))

(deftest engine-drives-a-run-by-hand
  (let* ((backend (make-instance 'engine-backend))
         (run (make-ui-run (counter-window-program) backend)))
    (ok (typep run 'ui-run))
    (ok (eq :new (ui-run-state run)) "a fresh run is :NEW")
    (ok (not (ui-run-live-p run)))
    (ok (eq (bt:current-thread) (ui-run-ui-thread run)) "the caller is the UI thread")
    (ok (eq run (ui-run-start run)) "UI-RUN-START returns the run")
    (ok (eq :running (ui-run-state run)))
    (ok (ui-run-live-p run))
    (ok (member '(:create 1) (engine-ops backend) :test #'equal) "the first mount reached the backend")
    (ok (equal "w" (ui-handle-key run (ui-handle run '("w")))) "UI-HANDLE-KEY inverts UI-HANDLE")
    (ok (equal "n" (ui-handle-key run (ui-handle run '("w" "n")))))
    (ok (null (ui-handle-key run 999)) "an unmounted handle has no key")
    (ok (zerop (ui-run-step run)) "an empty queue: no messages")
    (ui-send :inc run)
    (ui-send :inc run)
    (setf (engine-ops backend) nil)
    (ok (= 2 (ui-run-step run)) "UI-RUN-STEP returns the messages processed")
    (ok (equal '(:commit) (first (engine-ops backend))) "one commit for the batch")
    (ok (member '(:set 2 :string "2") (engine-ops backend) :test #'equal))
    (ok (= 2 (ui-model run)))))

(deftest engine-enqueue-call-and-wait
  (let* ((backend (make-instance 'engine-backend))
         (run (ui-run-start (make-ui-run (counter-window-program) backend)))
         (ran nil))
    (ok (null (ui-run-wait run 0.05)) "nothing queued: NIL after the timeout")
    (ok (null (ui-run-enqueue-call run (lambda () (setf ran (bt:current-thread))))))
    (ok (null ran) "the thunk waits for the next batch")
    (ok (eq t (ui-run-wait run 0.05)) "something queued: true")
    (ok (zerop (ui-run-step run)) "a call is not a message")
    (ok (eq (bt:current-thread) ran) "it ran on the UI thread")
    (let ((probe (spawn (lambda () (sleep 0.05) (ui-send :inc run) :sent))))
      (ok (eq t (ui-run-wait run 10)) "a send from another thread wakes the wait")
      (ok (pump-until-done run probe)))
    (ok (= 1 (ui-model run)))))

(deftest engine-wrong-thread
  (let ((run (ui-run-start (make-ui-run (counter-window-program)
                                        (make-instance 'engine-backend)))))
    (ok (null (check-ui-thread run 'probe)) "on the UI thread: NIL")
    (ok (signals (check-ui-thread :not-a-run 'probe) 'ui-error))
    (multiple-value-bind (result status)
        (call-with-deadline
         (lambda ()
           (handler-case (progn (check-ui-thread run 'probe) :no-error)
             (ui-wrong-thread (c) (list (ui-error-operation c)
                                        (eq (ui-error-expected c) (ui-run-ui-thread run)))))))
      (ok (eq :ok status))
      (ok (equal '(probe t) result) "off the UI thread: UI-WRONG-THREAD naming the operation"))
    (dolist (f (list (lambda () (ui-run-step run))
                     (lambda () (ui-run-wait run 0))
                     (lambda () (ui-handle-key run 1))))
      (multiple-value-bind (result status)
          (call-with-deadline (lambda () (handler-case (funcall f) (ui-wrong-thread () :signalled))))
        (ok (and (eq :ok status) (eq :signalled result)) "UI-thread functions check the thread")))))

(deftest engine-backend-wake
  (let* ((backend (make-instance 'engine-backend))
         (run (ui-run-start (make-ui-run (counter-window-program) backend)))
         (before (bt:with-lock-held ((engine-lock backend)) (engine-wakes backend)))
         (probe (spawn (lambda () (ui-send :inc run) (ui-send :inc run) :sent))))
    (ok (pump-until-done run probe))
    (ok (= (+ before 2) (bt:with-lock-held ((engine-lock backend)) (engine-wakes backend)))
        "BACKEND-WAKE once per UI-SEND from another thread")
    (ui-run-enqueue-call run (lambda () nil))
    (ok (= (+ before 3) (bt:with-lock-held ((engine-lock backend)) (engine-wakes backend)))
        "and per UI-RUN-ENQUEUE-CALL")
    (ok (null (backend-wake (make-instance 'headless-backend) run)) "the default does nothing")))

(deftest engine-backend-clock
  (let ((clock (backend-clock (make-instance 'engine-backend)))
        (now (/ (get-internal-real-time) internal-time-units-per-second)))
    (ok (realp clock))
    (ok (<= (abs (- now clock)) 1) "the default is real time in seconds"))
  (let ((run (make-headless-ui (counter-window-program))))
    (ok (eql 0 (backend-clock (ui-run-backend run))) "headless: the virtual clock starts at 0")
    (ui-advance run 5)
    (ok (eql 5 (backend-clock (ui-run-backend run))) "and moves with UI-ADVANCE")))

(deftest engine-run-ui-with-an-exported-only-backend
  (let ((backend (make-instance 'engine-backend)))
    (multiple-value-bind (result status)
        (call-with-deadline
         (lambda ()
           (run-ui (make-program :model 0
                                 :command (effect (lambda () :inc))
                                 :update (lambda (m message)
                                           (declare (ignore message))
                                           (values (1+ m) (and (>= m 2) :quit)))
                                 :view (lambda (m)
                                         (when (< m 3) (ui-send :inc))
                                         (window (list (text (princ-to-string m) :key "n")) :key "w")))
                   :backend backend)))
      (ok (and (eq :ok status) (eql 3 result)) (format nil "RUN-UI returns the model: ~S ~S" status result))
      (ok (= 1 (engine-quits backend)) ":QUIT calls BACKEND-QUIT once")
      (ok (= 1 (engine-stops backend)) "BACKEND-STOP once"))))

(define-condition engine-update-failure (error) ())

;;; ui-protocol#4: ABORT-RUN calls BACKEND-QUIT, so a toolkit loop exits.
(deftest abort-run-calls-backend-quit
  (let* ((backend (make-instance 'engine-backend))
         (run (ui-run-start
               (make-ui-run (make-program :model 0
                                          :update (lambda (m message)
                                                    (declare (ignore m message))
                                                    (error 'engine-update-failure))
                                          :view (lambda (m) (declare (ignore m)) (window nil :key "w")))
                            backend))))
    (ui-send :boom run)
    (handler-bind ((ui-update-error (lambda (c) (declare (ignore c)) (invoke-restart 'abort-run))))
      (ui-run-step run))
    (ok (eq :aborted (ui-run-state run)) "ABORT-RUN ends the run")
    (ok (= 1 (engine-quits backend)) "and calls BACKEND-QUIT once")
    (ok (eq t (ui-run-wait run 0)) "an ended run does not block UI-RUN-WAIT")
    (ok (zerop (ui-run-step run)) "an ended run steps nothing")
    (ui-stop run)
    (ok (= 1 (engine-quits backend)) "UI-STOP after the abort does not quit again"))
  (let ((backend (make-instance 'engine-backend)))
    (multiple-value-bind (result status)
        (call-with-deadline
         (lambda ()
           (handler-bind ((ui-update-error (lambda (c) (declare (ignore c))
                                             (invoke-restart 'abort-run))))
             (run-ui (make-program :model 0
                                   :command (effect (lambda () :boom))
                                   :update (lambda (m message)
                                             (declare (ignore m message))
                                             (error 'engine-update-failure))
                                   :view (lambda (m) (declare (ignore m)) (window nil :key "w")))
                     :backend backend))))
      (ok (and (eq :ok status) (null result)) "RUN-UI returns NIL after ABORT-RUN")
      (ok (= 1 (engine-quits backend)) "BACKEND-QUIT ran")
      (ok (= 1 (engine-stops backend)) "BACKEND-STOP ran"))))

(defun run-listed-p (run)
  "Whether UI-RUNS, a list of plists, names RUN."
  (and (find (ui-run-name run) (ui-runs) :key (lambda (entry) (getf entry :name)) :test #'equal)
       t))

;;; ui-protocol#20: a run whose thread leaves the loop without an end.
(defclass dying-backend (engine-backend)
  ((leave :initarg :leave :reader dying-leave
          :documentation "What the loop does after its first step: a function.")
   (go :initform nil :accessor dying-go))
  (:documentation "An ENGINE-BACKEND whose loop stops while the run is live."))

(defmethod backend-run-loop ((b dying-backend) run)
  (ui-run-step run 'backend-run-loop)
  ;; until the test has its UI-CALL waiting
  (loop until (bt:with-lock-held ((engine-lock b)) (dying-go b)) do (sleep 0.01))
  (funcall (dying-leave b)))

(deftest-parametrize a-run-that-left-its-loop-is-ended
    ((label leave)
     ("an error" (lambda () (error "the toolkit died")))
     ("a throw" (lambda () (throw 'left nil)))
     ("a loop that returns" (lambda () nil)))
  (let* ((backend (make-instance 'dying-backend :leave leave))
         (thread (bt:make-thread
                  (lambda ()
                    (catch 'left
                      (handler-case (run-ui (counter-window-program) :backend backend)
                        (error (c) (princ-to-string c)))))
                  :name "ui-protocol test: dying run"))
         (run (loop for run = (engine-run backend)
                    until (and run (ui-run-live-p run)) do (sleep 0.01)
                    finally (return run))))
    (multiple-value-bind (result status)
        (call-with-deadline
         (lambda ()
           ;; it waits when the loop dies: BACKEND-WAKE lets the loop go on
           (bt:make-thread (lambda ()
                             (sleep 0.2)
                             (bt:with-lock-held ((engine-lock backend))
                               (setf (dying-go backend) t)))
                           :name "ui-protocol test: end the loop")
           (ui-call (lambda () 1) :run run :wait t))
         :timeout 5)
      (ok (eq :error status) (format nil "~A: the waiting UI-CALL returns" label))
      (ok (typep result 'ui-error)))
    (if (equal label "an error")
        (ok (equal "the toolkit died" (bt:join-thread thread)) "the caller of RUN-UI gets the error")
        (bt:join-thread thread))
    (ok (eq :aborted (ui-run-state run)))
    (ok (not (ui-run-live-p run)))
    (ok (not (run-listed-p run)) "out of the registry")
    (ok (= 1 (engine-stops backend)) "BACKEND-STOP ran once")
    (multiple-value-bind (result status)
        (call-with-deadline (lambda () (ui-call (lambda () 1) :run run :wait t)) :timeout 5)
      (ok (and (eq :error status) (typep result 'ui-error)) "a later UI-CALL is refused"))))

(deftest a-first-view-that-fails-ends-the-run
  (let ((backend (make-instance 'engine-backend)))
    (ok (signals (run-ui (make-program :model 0 :view (lambda (m) (declare (ignore m)) (error "no view")))
                         :backend backend)
                 'ui-error))
    (ok (eq :aborted (ui-run-state (engine-run backend))))
    (ok (not (run-listed-p (engine-run backend))))
    (ok (= 1 (engine-stops backend)))))

;;; ui-protocol#22: BACKEND-QUIT called by itself, as a toolkit's own quit would be.
(defclass quitting-backend (engine-backend)
  ((quit :initform nil :accessor quitting-quit-p))
  (:documentation "An ENGINE-BACKEND whose loop returns after BACKEND-QUIT."))

(defmethod backend-quit :after ((b quitting-backend))
  (bt:with-lock-held ((engine-lock b)) (setf (quitting-quit-p b) t)))

(defmethod backend-run-loop ((b quitting-backend) run)
  (ui-run-step run 'backend-run-loop)
  (loop until (bt:with-lock-held ((engine-lock b)) (quitting-quit-p b)) do (sleep 0.01)))

(deftest a-bare-backend-quit-ends-the-run
  (let* ((backend (make-instance 'quitting-backend))
         (thread (bt:make-thread
                  (lambda () (run-ui (counter-window-program) :backend backend :name "bare quit"))
                  :name "ui-protocol test: bare quit"))
         (run (loop for run = (engine-run backend)
                    until (and run (ui-run-live-p run)) do (sleep 0.01)
                    finally (return run))))
    (ok (run-listed-p run) "listed while it runs")
    (backend-quit backend)
    (multiple-value-bind (result status)
        (call-with-deadline (lambda () (bt:join-thread thread)) :timeout 5)
      (declare (ignore result))
      (ok (eq :ok status) "RUN-UI returns"))
    (ok (eq :aborted (ui-run-state run)))
    (ok (not (run-listed-p run)) "out of the registry")
    (ok (= 1 (engine-stops backend)) "BACKEND-STOP ran once")
    (multiple-value-bind (result status)
        (call-with-deadline (lambda () (ui-call (lambda () 1) :run run :wait t)) :timeout 5)
      (ok (and (eq :error status) (typep result 'ui-error)) "a later UI-CALL is refused"))))
