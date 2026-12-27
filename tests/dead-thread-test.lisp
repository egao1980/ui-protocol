(in-package #:ui-protocol/tests)

;;; dead-thread-test (ui-protocol#17): a run whose UI thread has ended, as every headless
;;; run made in one evaluation of a REPL that gives each its own worker. No call waits
;;; for ever: UI-DEAD-THREAD, with ADOPT-RUN where the backend allows it; the state is
;;; told; START-HEADLESS-UI keeps a run on a thread of its own. Real threads; every wait
;;; has a deadline.

(defclass bound-backend (headless-backend) ()
  (:documentation "A backend whose run stays with its thread, like a toolkit's."))

(defmethod backend-adoptable-p ((backend bound-backend))
  nil)

(defun counting-program (&optional (command nil))
  (make-program :model 0 :command command
                :update (lambda (model message)
                          (case (if (consp message) (first message) message)
                            (:add (1+ model))
                            (t model)))
                :view (lambda (model)
                        (window (list (text (format nil "~D" model) :key "n")
                                      (button "Add" :key "add" :on-click :add))
                                :key "w" :title "Count"))))

(defun stranded-run (&key (backend 'headless-backend) (linger 0) (name (unique-run-name "stranded"))
                       (program (counting-program)))
  "A run whose UI thread lives LINGER seconds after the start and does no batch.
-> (values run thread); with LINGER 0 the thread has ended."
  (let* ((run nil)
         (thread (bt:make-thread
                  (lambda ()
                    (setf run (make-headless-ui program :backend (make-instance backend)
                                                        :name name :agent-access :act))
                    (sleep linger))
                  :name "stranded")))
    (wait-until (lambda () run))
    (when (zerop linger)
      (wait-until (lambda () (not (bt:thread-alive-p thread)))))
    (values run thread)))

(defun bounded (thunk)
  "What THUNK does on a thread of its own, within 20 seconds: (values result status)."
  (call-with-deadline thunk))

(defun adopting (thunk)
  "THUNK, and the restart ADOPT-RUN for each UI-DEAD-THREAD -> (values result adoptions)."
  (let ((count 0))
    (values (handler-bind ((ui-dead-thread (lambda (c)
                                             (declare (ignore c))
                                             (incf count)
                                             (invoke-restart 'adopt-run))))
              (funcall thunk))
            count)))

(deftest no-call-waits-for-a-dead-thread
  (let ((run (stranded-run)))
    (loop for (name . thunk)
            in (list (cons "UI-TREE" (lambda () (ui-tree :run run)))
                     (cons "UI-FIND" (lambda () (ui-find :run run :role :button)))
                     (cons "UI-MODEL" (lambda () (ui-model run)))
                     (cons "UI-CALL" (lambda () (ui-call (lambda () 1) :run run :wait t)))
                     (cons "UI-ACT" (lambda () (ui-act '("w" "add") :click :run run)))
                     (cons "UI-WAIT-FOR" (lambda () (ui-wait-for '(:name "9") :run run)))
                     (cons "UI-NODE-PROPS" (lambda () (ui-node-props '("w") :run run))))
          do (multiple-value-bind (condition status) (bounded thunk)
               (ok (and (eq :error status) (typep condition 'ui-dead-thread)) name)
               (when (typep condition 'ui-dead-thread)
                 (ok (and (eq run (ui-error-run condition))
                          (not (bt:thread-alive-p (ui-error-thread condition))))
                     "it names the run and the thread")
                 (ok (search "ADOPT-RUN" (princ-to-string condition))))))
    (ui-stop run)))

(deftest the-state-of-a-stranded-run
  (let ((run (stranded-run)))
    (flet ((listed ()
             (getf (find (ui-run-name run) (ui-runs) :key (lambda (r) (getf r :name))
                                                     :test #'equal)
                   :state)))
      (ok (eq :thread-ended (listed)) "UI-RUNS")
      (ok (eq :thread-ended (ui-run-state run)) "UI-RUN-STATE")
      (ok (eq run (find-ui-run (ui-run-name run))) "it can be found")
      (ok (search "thread-ended" (princ-to-string run)) "and is printed so")
      (ok (ui-run-live-p run) "it has not ended")
      (ui-adopt-run run)
      (ok (eq :running (listed)))
      (ok (eq (bt:current-thread) (ui-run-ui-thread run)))
      (ui-stop run)
      (ok (eq :done (ui-run-state run)))
      (ok (null (listed))))))

(deftest adopting-goes-on-with-the-run
  (testing "the call that met the dead thread is answered"
    (let ((run (stranded-run)))
      (multiple-value-bind (answer status)
          (bounded (lambda ()
                     (multiple-value-list
                      (adopting (lambda ()
                                  (list (ui-act '("w" "add") :click :run run)
                                        (ui-model run)
                                        (getf (ui-tree :run run :root '("w" "n")) :name)))))))
        (ok (eq :ok status))
        (ok (equal '((:ops 1 :changed (("w" "n")) :closed nil) 1 "1") (first answer)))
        (ok (eql 1 (second answer)) "asked once"))
      (ui-stop run)))
  (testing "what was queued before is not lost"
    (let ((run (stranded-run)))
      (ui-send :add run)
      (ui-send :add run)
      (ui-adopt-run run)
      (ok (eql 2 (ui-step run)))
      (ok (eql 2 (ui-model run)))
      (ui-stop run)))
  (testing "UI-WAIT-FOR waits on, on the backend's clock"
    (let ((run (stranded-run)))
      (ui-send (list :add) run)
      (ok (equal '(("w" "n"))
                 (bounded (lambda ()
                            (values (adopting (lambda () (ui-wait-for '(:name "1") :run run))))))))
      (ui-stop run))))

(deftest a-thread-that-ends-during-the-wait
  (testing "UI-CALL"
    (let ((run (stranded-run :linger 0.6)) (ran nil))
      (multiple-value-bind (condition status)
          (bounded (lambda () (ui-call (lambda () (setf ran t)) :run run :wait t)))
        (ok (and (eq :error status) (typep condition 'ui-dead-thread))))
      (ui-adopt-run run)
      (ui-step run)
      (ok (not ran) "a call its caller gave up does not run later")
      (ui-stop run)))
  (testing "with ADOPT-RUN it runs, once"
    (let ((run (stranded-run :linger 0.6)) (ran 0))
      (ok (eql 1 (bounded (lambda ()
                            (values (adopting
                                     (lambda ()
                                       (ui-call (lambda () (incf ran)) :run run :wait t))))))))
      (ok (eql 1 ran))
      (ui-stop run)))
  (testing "UI-WAIT-FOR, long before its timeout"
    (let ((run (stranded-run :linger 30)) (caller nil))
      ;; the UI thread answers the first question, then ends
      (ui-stop run)
      (setf run nil)
      (let ((thread (bt:make-thread
                     (lambda ()
                       (setf run (make-headless-ui (counting-program) :agent-access :act))
                       (loop repeat 60 do (sleep 0.01) (ui-step run)))
                     :name "steps, then ends")))
        (wait-until (lambda () run))
        (setf caller (multiple-value-list
                      (bounded (lambda () (ui-wait-for '(:name "9") :run run :timeout 15)))))
        (ok (and (eq :error (second caller)) (typep (first caller) 'ui-dead-thread)))
        (ok (not (bt:thread-alive-p thread)))
        (ui-stop run)))))

(deftest a-backend-that-keeps-its-thread
  (let ((run (stranded-run :backend 'bound-backend)))
    (ok (equal '(nil nil)
               (bounded (lambda ()
                          (block nil
                            (handler-bind ((ui-dead-thread
                                             (lambda (c)
                                               (return (list (find-restart 'adopt-run c)
                                                             (search "ADOPT-RUN"
                                                                     (princ-to-string c)))))))
                              (ui-tree :run run))))))
        "no restart that cannot work")
    (ok (signals (ui-adopt-run run) 'ui-error))
    (ok (eq :thread-ended (ui-run-state run)))
    (ok (eq :ok (nth-value 1 (bounded (lambda () (ui-stop run))))))
    (ok (eq :aborted (ui-run-state run)) "UI-STOP ends it all the same")
    (ok (null (find-ui-run (ui-run-name run))))))

(deftest a-run-is-adopted-by-one
  (testing "not while its thread lives"
    (call-with-threaded-run
     (lambda (model) (declare (ignore model)) (window nil :key "w"))
     (lambda (run)
       (ok (signals (ui-adopt-run run) 'ui-error))
       (ok (eq :running (ui-run-state run))))))
  (testing "not when it has ended"
    (let ((run (stranded-run)))
      (bounded (lambda () (ui-stop run)))
      (ok (signals (ui-adopt-run run) 'ui-error))))
  (testing "of many threads that try, one"
    (let* ((run (stranded-run)) (won 0) (lock (bt:make-lock)) (go nil)
           (threads (loop repeat 8
                          collect (bt:make-thread
                                   (lambda ()
                                     (loop until go do (sleep 0.001))
                                     (when (ignore-errors (ui-adopt-run run))
                                       (bt:with-lock-held (lock) (incf won)))
                                     ;; alive until all have tried
                                     (sleep 0.5))))))
      (setf go t)
      (ok (wait-until (lambda () (notany #'bt:thread-alive-p threads))))
      (ok (eql 1 won))
      (ui-stop run))))

(deftest a-call-the-ui-thread-leaves
  (testing "a throw out of the call"
    (let* ((run nil)
           (thread (bt:make-thread
                    (lambda ()
                      (setf run (make-headless-ui (counting-program)))
                      (loop while (ui-run-live-p run)
                            do (catch 'top (ui-step run))
                               (sleep 0.01))))))
      (wait-until (lambda () run))
      (multiple-value-bind (condition status)
          (bounded (lambda () (ui-call (lambda () (throw 'top nil)) :run run :wait t)))
        (ok (and (eq :error status) (typep condition 'ui-error)))
        (ok (not (typep condition 'ui-dead-thread)) "the thread is well"))
      (ok (eql 0 (bounded (lambda () (ui-model run)))) "and the run goes on")
      (ui-stop run)
      (ok (wait-until (lambda () (not (bt:thread-alive-p thread))))))))

;;; ---- START-HEADLESS-UI ----

(deftest a-hosted-run
  (let ((run (start-headless-ui (counting-program) :name (unique-run-name "hosted")
                                                   :agent-access :act)))
    (unwind-protect
         (progn
           (ok (eq :running (ui-run-state run)))
           (ok (not (eq (bt:current-thread) (ui-run-ui-thread run))))
           (ok (equal "0" (getf (bounded (lambda () (ui-tree :run run :root '("w" "n")))) :name))
               "the first mount is done")
           (ok (equal '(:ops 1 :changed (("w" "n")) :closed nil)
                      (bounded (lambda () (values (ui-act '("w" "add") :click :run run))))))
           (ok (eql 1 (bounded (lambda () (ui-model run))))))
      (ui-stop run))
    (ok (wait-until (lambda () (not (bt:thread-alive-p (ui-run-ui-thread run)))))
        "the thread ends with the run")
    (ok (eq :done (ui-run-state run)))))

(deftest a-hosted-run-s-clock-is-real-time
  (let* ((batches 0)
         (run (start-headless-ui
               (make-program :model 0
                             :update (lambda (model message)
                                       (if (eq (first message) :beat) (1+ model) model))
                             :view (lambda (model)
                                     (incf batches)
                                     (window (list (text (format nil "~D" model) :key "n")) :key "w"))
                             :subscriptions (lambda (model)
                                              (declare (ignore model))
                                              (list (every 0.1 :beat))))
               :agent-access :act)))
    (unwind-protect
         (let ((from (bounded (lambda () (ui-model run)))))
           (sleep 1)
           (let ((beats (- (bounded (lambda () (ui-model run))) from)))
             (ok (<= 4 beats 12) (format nil "~D beats of 0.1 s in about a second" beats))
             (ok (<= batches 20) (format nil "~D views: no spinning" batches))))
      (ui-stop run))))

(deftest a-hosted-run-that-does-not-start
  (testing "the error is the caller's"
    (ok (signals (start-headless-ui (make-program :view (lambda (model)
                                                          (declare (ignore model))
                                                          (error 'test-failure))))
            'ui-view-error))
    (ok (signals (start-headless-ui (counting-program) :no-such-option 1) 'error))
    (ok (signals (start-headless-ui (counting-program) :backend 3) 'type-error)))
  (testing "a program that quits at once"
    (let ((run (start-headless-ui (counting-program :quit))))
      (ok (eq :done (ui-run-state run))))))

;;; Issue 17, part 3: the printed forms are short, whatever the slots lead to.
(deftest runs-and-watches-print-shortly
  (let* ((run (agent-mount (counting-program)))
         (token (ui-watch #'identity :run run))
         (*print-circle* nil) (*print-readably* nil) (*print-pretty* t))
    (ok (> 80 (length (prin1-to-string run))))
    (ok (search (ui-run-name run) (prin1-to-string run)))
    (ok (> 80 (length (prin1-to-string token))))
    (ui-unwatch token)
    (ui-stop run)
    (ok (search "done" (prin1-to-string run)))))
