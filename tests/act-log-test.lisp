(in-package #:ui-protocol/tests)

;;; act-log-test: ui-protocol#32 (slice UL; brief: "UL contract", "The agent
;;; log, and two texts"). UI-ACT writes one log record per call, by what
;;; became of the action: "ui-act" (info) when it was performed, "ui-act
;;; refused" (warn, with :reason) when the access policy or the event rules
;;; refused it. 0.5.0 wrote "ui-act" before the event rules judged, so four
;;; refusals read as performed actions.

(defun act-records (thunk)
  "The agent log records THUNK's UI-ACT calls write: (level message fields)."
  (agent-log-lines (captured-log thunk)))

(defun performed-record-p (record run key-path payload)
  (and (eq :info (first record))
       (equal "ui-act" (second record))
       (plist-same-p (list :run (ui-run-name run) :key-path key-path :action :change
                           :caller "agent" :payload payload)
                     (third record))))

(defun refused-record-p (record run key-path payload reason)
  (and (eq :warn (first record))
       (equal "ui-act refused" (second record))
       (plist-same-p (list :run (ui-run-name run) :key-path key-path :action :change
                           :caller "agent" :payload payload :reason reason)
                     (third record))))

(defun one-record (records)
  "The only record of RECORDS, or NIL."
  (and records (null (rest records)) (first records)))

(deftest stale-change-unhandled-is-logged-as-refused
  (with-desk (run '() :agent-access :act)
    (ada-changes-the-name run "Ada")
    (let ((records (act-records
                    (lambda () (stale-change (lambda () (act-on-name run "Bot" :commit 1)))))))
      (ok (= 1 (length records)) (format nil "one record: ~S" records))
      (ok (refused-record-p (one-record records) run +name+ '("Bot") :stale)
          "refused, :reason :stale: nobody answered UI-STALE-CHANGE")
      (ok (equal "Ada" (desk-name run))))))

(deftest use-current-is-logged-as-refused
  (with-desk (run '() :agent-access :act)
    (ada-changes-the-name run "Ada")
    (let ((records (act-records (lambda () (act-with-restart run 'use-current "Bot" :commit 1)))))
      (ok (= 1 (length records)) (format nil "one record: ~S" records))
      (ok (refused-record-p (one-record records) run +name+ '("Bot") :stale)
          "USE-CURRENT does nothing: the action was not performed"))))

(defun shelf-take (run value restart)
  "The agent takes VALUE from the shelf against commit 1, answering RESTART."
  (handler-bind ((ui-stale-change (lambda (c) (invoke-restart (find-restart restart c)))))
    (ui-act '("main" "take") :change :value value :run run :commit 1)))

(defun ada-takes-three (run)
  (let ((ada (ui-attach-view run :principal "Ada")))
    (ui-deliver run ada (list (uev 1 (desk-handle run "take") :change :payload '("3"))))
    (ui-step run)))

(deftest rebase-refused-by-the-update-is-logged-as-refused
  (with-shelf (run '() :agent-access :act)
    (ada-takes-three run)
    (let ((records (act-records (lambda () (refusal (lambda () (shelf-take run "4" 'rebase)))))))
      (ok (= 1 (length records)) (format nil "one record: ~S" records))
      (ok (refused-record-p (one-record records) run '("main" "take") '("4") :invalid)
          "the reason is the one the action ended with")
      (ok (= 2 (shelf-stock run))))))

(deftest rebase-accepted-is-logged-as-performed
  (with-shelf (run '() :agent-access :act)
    (ada-takes-three run)
    (let ((records (act-records (lambda () (shelf-take run "1" 'rebase)))))
      (ok (= 1 (length records)) (format nil "one record: ~S" records))
      (ok (performed-record-p (one-record records) run '("main" "take") '("1")))
      (ok (= 1 (shelf-stock run))))))

(deftest force-denied-is-logged-as-refused
  (let ((ui (static-run #'policy-view (button-policy))))
    (fire-step ui '("w" "q") :change "typed")
    (let ((records (act-records
                    (lambda ()
                      (refusal
                       (lambda ()
                         (handler-bind ((ui-stale-change
                                          (lambda (c) (invoke-restart (find-restart 'force c)))))
                           (ui-act '("w" "q") :change :value "x" :run ui :commit 1))))))))
      (ok (= 1 (length records)) (format nil "one record: ~S" records))
      (ok (refused-record-p (one-record records) ui '("w" "q") '("x") :denied)
          "the policy permits \"change\" and not \"force\"")
      (ok (equal '((:q "typed")) (ui-model ui))))))

(deftest force-permitted-is-logged-as-performed
  (with-desk (run '() :agent-access :act)
    (ada-changes-the-name run "Ada")
    (let ((records (act-records (lambda () (act-with-restart run 'force "Forced" :commit 1)))))
      (ok (= 1 (length records)) (format nil "one record: ~S" records))
      (ok (performed-record-p (one-record records) run +name+ '("Forced")))
      (ok (equal "Forced" (desk-name run))))))

(deftest performed-action-is-logged-once
  (with-desk (run '() :agent-access :act)
    (let ((records (act-records (lambda () (act-on-name run "Bot" :commit 1)))))
      (ok (= 1 (length records)) (format nil "one record: ~S" records))
      (ok (performed-record-p (one-record records) run +name+ '("Bot")))
      (ok (equal "Bot" (desk-name run))))))

;;; ---- the logger's name (ui-protocol#60) ----

(defclass name-log-backend ()
  ((names :initform '() :accessor name-log-names)))

(defmethod stack-log:backend-log ((backend name-log-backend) level logger-name message
                                  &key fields layout format)
  (declare (ignore fields layout format))
  (push (list level message logger-name) (name-log-names backend)))

(deftest act-log-lines-name-ui-protocol
  (let ((backend (make-instance 'name-log-backend)))
    (flet ((act (access)
             (with-desk (run '() :agent-access access)
               (let ((*package* (find-package '#:common-lisp-user))
                     (stack-log:*log-backend* backend)
                     (stack-log:*log-async* nil)
                     (stack-log:*log-level* :info)
                     (stack-log:*log-filters* nil))
                 (refusal (lambda () (act-on-name run "Bot")))))))
      (act :act)
      (act :read))
    (ok (equal '((:info "ui-act" "UI-PROTOCOL") (:warn "ui-act refused" "UI-PROTOCOL"))
               (reverse (name-log-names backend)))
        "not the package that is current when the action runs")))

;;; ---- the log of an image whose first line fell in a stream that is gone (ui-protocol#23) ----

(deftest act-log-keeps-no-closed-stream
  (let ((stack-log:*log-backend* nil)
        (stack-log:*log-async* nil)
        (stack-log:*log-level* :info)
        (stack-log:*log-filters* nil)
        (first (make-string-output-stream))
        (second (make-string-output-stream))
        (out (make-string-output-stream)))
    (with-desk (run '() :agent-access :act)
      (flet ((act-into (stream name)
               (let ((*standard-output* out)
                     (*error-output* stream))
                 (act-on-name run name)
                 (get-output-stream-string stream))))
        ;; the first line of the image makes the default backend, as in a Rove run
        (ok (search "ui-act" (act-into first "Bot")))
        (close first)
        (ok (search "ui-act" (act-into second "Cid")) "the next line finds a stream that is open")
        (ok (equal "" (get-output-stream-string out)) "never standard output")))))

;;; ---- the text of UI-UNKNOWN-VIEW ----

(defun unknown-view-text (thunk)
  (handler-case (progn (setf *ul-sink* (funcall thunk)) nil)
    (ui-unknown-view (c) (princ-to-string c))))

(deftest unknown-view-text-says-given-up
  (with-desk (run '())
    (let ((name (ui-run-name run)))
      (ui-detach-view run (ui-attach-view run :id "tab-7"))
      (let ((given-up (format nil "ui-protocol: the run ~S gave up the view ~S: a view id is not used again in a run"
                              name "tab-7")))
        (ok (equal given-up (unknown-view-text (lambda () (ui-attach-view run :id "tab-7"))))
            "the run had that view")
        (ok (equal given-up (unknown-view-text (lambda () (ui-detach-view run "tab-7"))))))
      (ok (equal (format nil "ui-protocol: the run ~S has no view ~S" name "tab-9")
                 (unknown-view-text (lambda () (ui-detach-view run "tab-9"))))
          "an id the run never saw keeps the 0.5.0 text"))))

;;; ---- (:handler H :close) of a window without :on-close ----
;;; The fact is the contract (brief: "UR contract", the fact table): closing
;;; the only window root quits the run, so the run handles that event. These
;;; hold on 0.5.0; they are here so that the question of #32 has its test.

(deftest sole-window-handles-close
  (let ((p (make-program :model 2
                         :update (lambda (model message) (declare (ignore message)) (1- model))
                         :view (lambda (model)
                                 (loop for i below model
                                       collect (window (list (text "x" :key "x"))
                                                       :key (format nil "w~D" i)))))))
    (with-agent-run (ui p)
      (let ((w0 (ui-handle ui '("w0")))
            (w1 (ui-handle ui '("w1"))))
        (ok (not (has-fact-p ui (list :handler w0 :close))) "two windows: closing one quits nothing")
        (ok (not (has-fact-p ui (list :handler w1 :close))))
        (ok (not (member :close (getf (ui-tree :run ui :root '("w0") :depth 0) :actions))))
        (send-step ui :close-one)
        (ok (null (ui-handle ui '("w1"))))
        (ok (has-fact-p ui (list :handler w0 :close)) "the window that is left handles :close")
        (ok (member :close (getf (ui-tree :run ui :root '("w0") :depth 0) :actions)))))))
