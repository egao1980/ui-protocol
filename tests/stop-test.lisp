(in-package #:ui-protocol/tests)

;;; stop-test (slice UT; brief: "UT contract", Stops): a condition of the
;;; target's batch held while someone chooses a restart. The inspection offers
;;; what COMPUTE-RESTARTS gives and never handles the condition: unanswered, it
;;; goes on to the caller. Here the answer comes from ON-STOP, with no window;
;;; restart-window-test answers through the tool window.

(defun stop-restart (stop name)
  "The index in STOP of its first restart named NAME."
  (getf (find name (getf stop :restarts) :key (lambda (restart) (getf restart :name)))
        :index))

(defun restart-names (stop &optional (count 3))
  "The names of STOP's first COUNT restarts."
  (loop for restart in (getf stop :restarts)
        repeat count
        collect (getf restart :name)))

(defun answer-with (name &optional seen)
  "An ON-STOP function that answers each stop with its restart NAME. SEEN, a
function, is called first with the inspection and the stop."
  (lambda (inspection stop)
    (when seen
      (funcall seen inspection stop))
    (ui-choose-restart inspection (getf stop :id) (stop-restart stop name))))

;;; ---- An error in the update ----

(deftest update-error-is-a-stop
  (with-bench (run)
    (let* ((tree (ui-tree :run run))
           (during nil)
           (inspection
             (ui-inspect run :on-stop
                         (answer-with 'skip-message
                                      (lambda (inspection stop)
                                        (setf during
                                              (list :stop stop
                                                    :pending (ui-inspection-pending inspection)
                                                    :snapshot (ui-inspection-snapshot inspection)))))))
           (report nil))
      (with-ui-debugger (inspection)
        ;; an inner handler that declines sees the condition first
        (handler-bind ((ui-update-error (lambda (c) (setf report (princ-to-string c)))))
          (send-step run :boom)))
      (let ((stop (getf during :stop)))
        (ok (equal '(:id :condition :commit :report :restarts :outcome) (plist-keys stop))
            "a stop is a plist with these keys, in order")
        (ok (eql 1 (getf stop :id)))
        (ok (eq 'ui-update-error (getf stop :condition)))
        (ok (eql 1 (getf stop :commit)))
        (ok (and report (equal report (getf stop :report))) "the report, as PRINC prints the condition")
        (ok (null (getf stop :outcome)) "pending: no outcome yet")
        (ok (equal '(retry-message skip-message abort-run) (restart-names stop))
            "the restarts COMPUTE-RESTARTS gives, in its order")
        (ok (equal '((:index 0 :name retry-message
                      :report "Call UI-UPDATE again with the same model and message.")
                     (:index 1 :name skip-message
                      :report "Keep the model and go on with the next message."))
                   (subseq (getf stop :restarts) 0 2)))
        (ok (equal stop (getf during :pending)) "it is the pending stop")
        (let ((snapshot (getf during :snapshot)))
          (ok (eql 1 (getf snapshot :stopped)) "the stop's snapshot names the stop")
          (ok (eql 1 (getf snapshot :commit)))
          (ok (equal tree (getf snapshot :tree)) "and shows the target as it stopped")
          (ok (equal (list stop) (getf snapshot :stops)))))
      (ok (null (ui-inspection-pending inspection)))
      (let ((stops (ui-inspection-stops inspection)))
        (ok (= 1 (length stops)))
        (ok (equal '(:invoked skip-message) (getf (first stops) :outcome))))
      (ok (ui-run-live-p run) "the run goes on")
      (ok (equal "0" (bench-count run)) "SKIP-MESSAGE kept the model")
      (send-step run :add)
      (ok (equal "1" (bench-count run))))))

(deftest retry-message-after-a-fix
  (with-bench (run)
    (let* ((*bench-broken* t)
           (inspection (ui-inspect run :on-stop
                                   (answer-with 'retry-message
                                                (lambda (inspection stop)
                                                  (declare (ignore inspection stop))
                                                  ;; the live fix
                                                  (setf *bench-broken* nil))))))
      (with-ui-debugger (inspection)
        (send-step run :boom))
      (ok (equal "100" (bench-count run)) "the message ran again, against the fix")
      (ok (equal '(:invoked retry-message)
                 (getf (first (ui-inspection-stops inspection)) :outcome))))))

;;; A restart of the update's own, with an argument.
(deftest restart-with-an-argument
  (with-bench (run)
    (let* ((names nil)
           (inspection
             (ui-inspect run :on-stop
                         (lambda (inspection stop)
                           (setf names (restart-names stop 4))
                           (ui-choose-restart inspection (getf stop :id)
                                              (stop-restart stop 'use-value)
                                              :arguments '(42))))))
      (with-ui-debugger (inspection)
        (send-step run :ask))
      (ok (equal '(use-value retry-message skip-message abort-run) names)
          "the innermost restart first")
      (ok (equal "42" (bench-count run)) "the restart got its argument"))))

;;; ---- An error in the view ----

(deftest view-error-is-a-stop
  (with-bench (run)
    (let* ((seen nil)
           (inspection (ui-inspect run :on-stop
                                   (answer-with 'use-previous-view
                                                (lambda (inspection stop)
                                                  (declare (ignore inspection))
                                                  (setf seen stop))))))
      (ui-ops run :clear t)
      (let ((*bench-view-broken* t))
        (with-ui-debugger (inspection)
          (send-step run :add)))
      (ok (eq 'ui-view-error (getf seen :condition)))
      (ok (equal '(retry-view use-previous-view abort-run) (restart-names seen)))
      (ok (null (ui-ops run)) "USE-PREVIOUS-VIEW: no ops")
      (ok (equal "0" (bench-count run)) "the previous tree stays")
      (ok (eql 1 (getf (ui-model run) :count)) "the update itself stands"))))

;;; ---- Not swallowed ----

(deftest declined-stop-reaches-the-caller
  (with-bench (run)
    (let ((inspection (ui-inspect run :on-stop (lambda (inspection stop)
                                                 (ui-decline-stop inspection (getf stop :id))))))
      (ok (signals (with-ui-debugger (inspection)
                     (send-step run :boom))
                   'ui-update-error)
          "the condition goes on to the handlers around the run")
      (ok (eq :declined (getf (first (ui-inspection-stops inspection)) :outcome)))
      (ok (null (ui-inspection-pending inspection))))))

(deftest nobody-there-is-a-decline
  (with-bench (run)
    ;; no ON-STOP and no tool window: nobody can answer
    (let ((inspection (ui-inspect run)))
      (ok (signals (with-ui-debugger (inspection)
                     (send-step run :boom))
                   'ui-update-error))
      (ok (equal '(:declined)
                 (mapcar (lambda (stop) (getf stop :outcome)) (ui-inspection-stops inspection)))))))

(deftest on-stop-that-does-not-answer-is-a-decline
  (with-bench (run)
    (let* ((calls 0)
           (inspection (ui-inspect run :on-stop (lambda (inspection stop)
                                                  (declare (ignore inspection stop))
                                                  (incf calls)))))
      (ok (signals (with-ui-debugger (inspection)
                     (send-step run :boom))
                   'ui-update-error))
      (ok (= 1 calls))
      (ok (eq :declined (getf (first (ui-inspection-stops inspection)) :outcome))))))

;;; ---- A stop is addressed by its id and belongs to one stop of the run ----

(deftest stale-stop
  (with-bench (run)
    (let* ((seen nil)
           (inspection
             (ui-inspect run :on-stop
                         (lambda (inspection stop)
                           (let ((id (getf stop :id))
                                 (skip (stop-restart stop 'skip-message)))
                             (when (= id 2)
                               ;; an index the stop does not have
                               (push (handler-case (progn (ui-choose-restart inspection 2 999) :taken)
                                       (type-error () :type-error))
                                     seen)
                               ;; the first stop is resolved: USE-VALUE names this one
                               (handler-bind ((ui-stale-stop
                                                (lambda (c)
                                                  (push (list (ui-stale-stop-id c)
                                                              (ui-stale-stop-outcome c)
                                                              (eq run (ui-error-run c)))
                                                        seen)
                                                  (use-value 2 c))))
                                 (ui-choose-restart inspection 1 skip)))
                             (when (= id 1)
                               (ui-choose-restart inspection 1 skip)))))))
      (with-ui-debugger (inspection)
        (send-step run :boom)
        (send-step run :boom))
      (ok (equal '((1 (:invoked skip-message) t) :type-error) seen)
          "the stale stop says what became of it; an unknown index is a TYPE-ERROR")
      (ok (equal '((1 (:invoked skip-message)) (2 (:invoked skip-message)))
                 (mapcar (lambda (stop) (list (getf stop :id) (getf stop :outcome)))
                         (ui-inspection-stops inspection)))
          "ids count from 1; USE-VALUE answered the pending stop")
      (ok (signals (ui-choose-restart inspection 1 0) 'ui-stale-stop))
      (ok (signals (ui-decline-stop inspection 2) 'ui-stale-stop))
      (let ((unknown (handler-case (progn (ui-decline-stop inspection 7) nil)
                       (ui-stale-stop (c) c))))
        (ok (and unknown (eql 7 (ui-stale-stop-id unknown))))
        (ok (and unknown (null (ui-stale-stop-outcome unknown)))
            "an id the inspection never gave has no outcome")))))

(deftest resolved-stops-are-kept-up-to-the-limit
  (with-bench (run)
    (let ((inspection (ui-inspect run :stops 2 :on-stop (answer-with 'skip-message))))
      (with-ui-debugger (inspection)
        (dotimes (i 3)
          (send-step run :boom)))
      (ok (equal '(2 3) (mapcar (lambda (stop) (getf stop :id))
                                (ui-inspection-stops inspection)))
          "the last two, oldest first"))))

;;; ---- An agent's choice goes through the target's access policy ----

(deftest agent-restart-asks-the-target
  (testing "a target an agent may only read"
    (with-bench (run :access :read)
      (let* ((seen nil)
             (inspection
               (ui-inspect run :on-stop
                           (lambda (inspection stop)
                             (let* ((id (getf stop :id))
                                    (condition
                                      (refusal (lambda ()
                                                 (ui-choose-restart inspection id
                                                                    (stop-restart stop 'skip-message)
                                                                    :agent "claude")))))
                               (setf seen (list (refusal-facts condition)
                                                (and condition (ui-error-decision condition) t)
                                                (getf (ui-inspection-pending inspection) :id)))
                               (ui-decline-stop inspection id))))))
        (ok (signals (with-ui-debugger (inspection)
                       (send-step run :boom))
                     'ui-update-error))
        (ok (equal '((:denied :restart nil) t 1) seen)
            "refused with the decision; the stop stays pending"))))
  (testing "a target an agent may act on"
    (with-bench (run :access :act)
      (let ((inspection
              (ui-inspect run :on-stop
                          (lambda (inspection stop)
                            (ui-choose-restart inspection (getf stop :id)
                                               (stop-restart stop 'skip-message)
                                               :agent "claude")))))
        (with-ui-debugger (inspection)
          (send-step run :boom))
        (ok (equal '(:invoked skip-message)
                   (getf (first (ui-inspection-stops inspection)) :outcome))))))
  (testing "a policy by restart"
    ;; the agent may skip a message and may not end the run
    (let ((policy (stack-policy:make-policy
                   :name "ut-restarts"
                   :rules '((permit :id "read-all" :action "read")
                            (permit :id "may-skip" :action "restart" :resource "skip-message")))))
      (with-bench (run :access policy)
        (let* ((seen nil)
               (inspection
                 (ui-inspect run :on-stop
                             (lambda (inspection stop)
                               (let ((id (getf stop :id)))
                                 (setf seen (refusal-facts
                                             (refusal (lambda ()
                                                        (ui-choose-restart
                                                         inspection id (stop-restart stop 'abort-run)
                                                         :agent "claude")))))
                                 (ui-choose-restart inspection id (stop-restart stop 'skip-message)
                                                    :agent "claude"))))))
          (with-ui-debugger (inspection)
            (send-step run :boom))
          (ok (equal '(:denied :restart nil) seen))
          (ok (ui-run-live-p run) "the run was not ended"))))))

;; An agent's decline is the same question, on the resource "decline".
(deftest-parametrize agent-decline-asks-the-target
    ((access refused) :ids ("read" "act" "by-restart" "by-decline")
     (:read t)
     (:act nil)
     ;; the agent may skip a message and may not give the stop up
     ((stack-policy:make-policy
       :name "ut-skip-only"
       :rules '((permit :id "read-all" :action "read")
                (permit :id "may-skip" :action "restart" :resource "skip-message")))
      t)
     ((stack-policy:make-policy
       :name "ut-decline-only"
       :rules '((permit :id "read-all" :action "read")
                (permit :id "may-decline" :action "restart" :resource "decline")))
      nil))
  (with-bench (run :access access)
    (let* ((seen :none)
           (inspection
             (ui-inspect run :on-stop
                         (lambda (inspection stop)
                           (let* ((id (getf stop :id))
                                  (condition (refusal (lambda ()
                                                        (ui-decline-stop inspection id
                                                                         :agent "claude")))))
                             (setf seen (and condition
                                             (list (refusal-facts condition)
                                                   (and (ui-error-decision condition) t))))
                             (when condition
                               ;; still pending: the person's answer is taken
                               (ui-choose-restart inspection id
                                                  (stop-restart stop 'skip-message))))))))
      (ok (eq (not refused)
              (handler-case (progn (with-ui-debugger (inspection)
                                     (send-step run :boom))
                              nil)
                (ui-update-error () t)))
          "the condition goes on only when the decline was permitted")
      (ok (equal (if refused '((:denied :restart nil) t) nil) seen)
          "refused with the decision")
      (ok (equal (if refused '(:invoked skip-message) :declined)
                 (getf (first (ui-inspection-stops inspection)) :outcome))))))

;;; ---- Whose condition ----

(deftest condition-of-another-run-passes
  (with-bench (target)
    (with-bench (other)
      (let* ((calls 0)
             (inspection (ui-inspect target :on-stop (lambda (inspection stop)
                                                       (declare (ignore inspection stop))
                                                       (incf calls)))))
        (ok (signals (with-ui-debugger (inspection)
                       (send-step other :boom))
                     'ui-update-error)
            "the other run's condition reaches the caller")
        (ok (zerop calls))
        (ok (null (ui-inspection-stops inspection)))))))
