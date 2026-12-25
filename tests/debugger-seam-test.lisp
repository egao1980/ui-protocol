(in-package #:ui-protocol/tests)

;;; debugger-seam-test (slice UT; brief: "UT contract", What ui-protocol adds):
;;; the four things the debugger needs of ui-protocol that 0.7.0 did not
;;; export: the run's debugger function, UI-WHY, UI-VIEW-RESULTS and the act
;;; log as data. ui-protocol/debugger uses them through these exports.

;;; ---- :DEBUGGER, UI-RUN-DEBUGGER ----

(defun skipping-debugger (record)
  "A debugger function that calls RECORD with the condition and the run, then
invokes SKIP-MESSAGE."
  (lambda (condition run)
    (funcall record condition run)
    (invoke-restart (find 'skip-message (compute-restarts condition) :key #'restart-name))))

(deftest run-takes-a-debugger-function
  (let* ((seen nil)
         (function (skipping-debugger
                    (lambda (condition run)
                      (push (list (type-of condition) run (eq *ui* run)) seen)))))
    (with-bench (run :debugger function)
      (ok (eq function (ui-run-debugger run)))
      ;; no handler around the batch: the run itself calls the function
      (send-step run :boom)
      (ok (equal (list (list 'ui-update-error run t)) seen)
          "called with the condition and the run, inside the signal, *UI* bound")
      (ok (equal "0" (bench-count run)) "its restart was invoked")
      (ok (ui-run-live-p run)))))

(deftest run-has-no-debugger-by-default
  (with-bench (run)
    (ok (null (ui-run-debugger run)))
    (ok (signals (send-step run :boom) 'ui-update-error) "as in 0.7.0")))

(deftest debugger-function-is-set-on-a-live-run
  (with-bench (run)
    (let* ((calls 0)
           (function (skipping-debugger (lambda (condition run)
                                          (declare (ignore condition run))
                                          (incf calls)))))
      (ok (eq function (setf (ui-run-debugger run) function)))
      (ok (eq function (ui-run-debugger run)))
      (send-step run :boom)
      (ok (= 1 calls) "it holds from the next condition")
      (setf (ui-run-debugger run) nil)
      (ok (signals (send-step run :boom) 'ui-update-error) "and is taken off again")
      (ok (= 1 calls)))))

(deftest debugger-function-that-returns-declines
  (let ((calls 0))
    (with-bench (run :debugger (lambda (condition run)
                                 (declare (ignore condition run))
                                 (incf calls)))
      (ok (signals (send-step run :boom) 'ui-update-error)
          "the condition goes on to the caller")
      (ok (= 1 calls)))))

(deftest debugger-sees-a-view-error
  (let ((seen nil))
    (with-bench (run :debugger (lambda (condition run)
                                 (declare (ignore run))
                                 (push (type-of condition) seen)
                                 (invoke-restart (find 'use-previous-view
                                                       (compute-restarts condition)
                                                       :key #'restart-name))))
      (let ((*bench-view-broken* t))
        (send-step run :add))
      (ok (equal '(ui-view-error) seen))
      (ok (equal "0" (bench-count run))))))

(deftest debugger-option-is-checked
  (ok (signals (setf *ut-sink* (make-headless-ui (make-instance 'bench) :debugger 5))
               'type-error)
      "a function or NIL")
  (let ((run (make-ui-run (make-instance 'bench) (make-instance 'headless-backend)
                          :name (unique-run-name "bench") :debugger #'list)))
    (ok (eq #'list (ui-run-debugger run)) "MAKE-UI-RUN takes it too"))
  (with-bench (run)
    (ok (signals (setf (ui-run-debugger run) 5) 'type-error))))

;;; The inspection's function is what a run is given whose loop the caller
;;; does not drive.
(deftest inspection-debugger-serves-the-run
  (with-bench (run)
    (let ((inspection (ui-inspect run :on-stop (answer-with 'skip-message))))
      (setf (ui-run-debugger run) (ui-inspection-debugger inspection))
      ;; no WITH-UI-DEBUGGER
      (send-step run :boom)
      (ok (equal '(:invoked skip-message)
                 (getf (first (ui-inspection-stops inspection)) :outcome)))
      (ok (equal "0" (bench-count run))))))

;;; ---- UI-WHY ----

(deftest why-a-fact-holds
  (let ((run (ut-layout-run)))
    (unwind-protect
         (progn
           (ui-set-view-fact run :display :width 800)
           (multiple-value-bind (base proof) (ui-why run '(:wide :display))
             (ok (equal '((:view-fact :display :width 800)) base)
                 "the base facts of the proof")
             (ok (and proof (equal '(:wide :display) (logic-protocol:proof-fact proof)))
                 "and logic-protocol's proof"))
           (ok (equal '(nil nil) (multiple-value-list (ui-why run '(:wide "nobody"))))
               "a fact that does not hold")
           (ok (equal (list (list :commit (ui-run-commit run)))
                      (ui-why run (list :commit (ui-run-commit run))))
               "a given fact is its own base fact")
           (ok (equal '((:view-fact 7 :width 900))
                      (ui-why run '(:wide 7) :assume '((:view-fact 7 :width 900))))
               "with facts assumed for this read")
           (ok (null (ui-why run '(:wide 7))) "an assumed fact is gone after the read")
           (multiple-value-bind (result status)
               (call-with-deadline (lambda () (ui-why run '(:wide :display))))
             (ok (and (eq :error status) (typep result 'ui-wrong-thread))
                 "a UI-thread function")))
      (ui-stop run))))

;;; ---- UI-VIEW-RESULTS ----

(deftest results-of-a-view
  (with-bench (run)
    (let* ((view (make-headless-view run :id "tab"))
           (applied (headless-view-fire view '("main" "name") :change "Bo"))
           (refused (first (ui-deliver run "tab" '((:id 9 :handle 999 :event :click))))))
      (ok (equal (list applied refused) (ui-view-results run "tab"))
          "the results the run remembers, in the order the events were first judged")
      ;; at most once: a resend is not a new result
      (ui-deliver run "tab" '((:id 9 :handle 999 :event :click)))
      (ok (equal (list applied refused) (ui-view-results run "tab")))
      (ok (null (ui-view-results run (headless-view-id (make-headless-view run))))
          "a view that sent nothing")
      (ok (signals (setf *ut-sink* (ui-view-results run "nobody")) 'ui-unknown-view))
      (multiple-value-bind (result status)
          (call-with-deadline (lambda () (ui-view-results run "tab")))
        (ok (and (eq :error status) (typep result 'ui-wrong-thread)) "a UI-thread function")))))

;;; ---- UI-ACT-LOG ----

(deftest act-log-is-data
  (with-bench (run :access :act)
    (ok (eql 32 (ui-run-act-history run)) "the default")
    (ok (null (ui-act-log :run run)))
    (let ((*ui-agent* "claude"))
      (let ((commit (nth-value 1 (ui-act '("main" "add") :click :run run))))
        (ok (equal `((:agent "claude" :action :click :path ("main" "add") :payload nil
                      :outcome :performed :commit ,commit))
                   (ui-act-log :run run))
            "one record per performed action, with the commit UI-ACT returned"))
      (ui-act '("main" "name") :change :value "Ada" :run run)
      (let ((record (second (ui-act-log :run run))))
        (ok (equal '(:agent "claude" :action :change :path ("main" "name") :payload ("Ada")
                     :outcome :performed)
                   (subseq record 0 10))
            "oldest first; the payload as the action gave it")))
    (ok (equal (ui-act-log :run run) (ui-act-log :run (ui-run-name run)))
        "run designators as UI-TREE")))

(deftest act-log-records-a-refusal
  (with-bench (run :access :read)
    (ok (equal '(:denied :click ("main" "add"))
               (refusal-facts (refusal (lambda () (ui-act '("main" "add") :click :run run))))))
    (ok (equal '((:agent "agent" :action :click :path ("main" "add") :payload nil
                  :outcome :refused :reason :denied))
               (ui-act-log :run run))
        "the caller, the action, and why nothing was done")
    ;; a call that fails its own checks writes no record, as in the log
    (refusal (lambda () (ui-act '("main" "nowhere") :click :run run)))
    (ok (= 1 (length (ui-act-log :run run))))))

(deftest act-history-bounds-the-log
  (with-bench (run :access :act :act-history 1)
    (ok (eql 1 (ui-run-act-history run)))
    (ui-act '("main" "add") :click :run run)
    (ui-act '("main" "name") :change :value "Ada" :run run)
    (ok (equal '(:change) (mapcar (lambda (record) (getf record :action)) (ui-act-log :run run)))
        "the last one"))
  (with-bench (run :access :act :act-history 0)
    (ui-act '("main" "add") :click :run run)
    (ok (null (ui-act-log :run run)) "0 keeps none"))
  (ok (signals (setf *ut-sink* (make-headless-ui (make-instance 'bench) :act-history -1))
               'type-error)))

(deftest act-log-needs-read-access
  (with-bench (run :access :none)
    (ok (equal '(:denied :read nil)
               (refusal-facts (refusal (lambda () (setf *ut-sink* (ui-act-log :run run)))))))))
