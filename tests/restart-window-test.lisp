(in-package #:ui-protocol/tests)

;;; restart-window-test (slice UT; brief: "UT contract", The tool window, the
;;; stop card): a stop answered through the tool window. The target and the
;;; headless tool window share one UI thread here, so the window is driven
;;; from inside the stop (ON-STOP), where the restarts are live. The last test
;;; has the target on a thread of its own.

(defun stop-path (&rest keys)
  (list* "debugger" "stop" keys))

(defun restart-button (index)
  (stop-path "restarts" (format nil "r~D" index)))

(defun restart-label (restart)
  "The label of RESTART's button: the name in lower case, a colon, the report."
  (if (getf restart :name)
      (format nil "~A: ~A" (string-downcase (symbol-name (getf restart :name)))
              (getf restart :report))
      (getf restart :report)))

(defun stop-error (window)
  "The text the stop card shows after a refused choice, or NIL."
  (let ((node (snap window "debugger" "stop" "error")))
    (and node (cdr (assoc :string (snap-props node))))))

(defmacro with-stop-window ((window inspection run &rest ui-inspect-keys) &body body)
  "BODY with INSPECTION bound to an inspection of RUN made with UI-INSPECT-KEYS (its
ON-STOP may name WINDOW) and WINDOW to a headless tool window of it, always stopped."
  `(let* ((,window nil)
          (,inspection (ui-inspect ,run ,@ui-inspect-keys)))
     (setf ,window (debugger-run ,inspection))
     (unwind-protect (progn ,@body)
       (when (ui-run-live-p ,window)
         (ui-stop ,window)))))

;;; ---- The card ----

(deftest stop-card-offers-the-restarts
  (with-bench (run :access :act)
    (let ((during nil))
      (with-stop-window (window inspection run
                         :on-stop
                         (lambda (inspection stop)
                           (declare (ignore inspection))
                           (setf during
                                 (list :stop stop
                                       :status (status window)
                                       :card (agent-node window '("debugger" "stop"))
                                       :report (snap-prop window (stop-path "report") :string)
                                       :keys (child-keys window "debugger" "stop" "restarts")
                                       :labels (loop for restart in (getf stop :restarts)
                                                     collect (snap-prop
                                                              window
                                                              (restart-button (getf restart :index))
                                                              :label))
                                       :value (agent-node window (stop-path "value"))
                                       :decline (agent-node window (stop-path "decline"))
                                       :error (stop-error window)))
                           ;; an agent clicks SKIP-MESSAGE
                           (ui-act (restart-button (stop-restart stop 'skip-message))
                                   :click :run window)))
        (with-ui-debugger (inspection)
          (send-step run :boom))
        (let ((stop (getf during :stop)))
          (ok (equal (format nil "~A: stopped, commit 1" (ui-run-name run)) (getf during :status))
              "the status says stopped")
          (ok (eq :group (getf (getf during :card) :role)))
          (ok (equal "Stopped: ui-update-error" (getf (getf during :card) :name)))
          (ok (equal (getf stop :report) (getf during :report)) "the condition's report")
          (ok (equal (loop for restart in (getf stop :restarts)
                           collect (format nil "r~D" (getf restart :index)))
                     (getf during :keys))
              "a button per restart, keyed r and the index")
          (ok (equal (mapcar #'restart-label (getf stop :restarts)) (getf during :labels)))
          (ok (equal '("retry-message: Call UI-UPDATE again with the same model and message."
                       "skip-message: Keep the model and go on with the next message."
                       "abort-run: End the run.")
                     (subseq (getf during :labels) 0 3)))
          (ok (eq :textbox (getf (getf during :value) :role)))
          (ok (equal "Value" (getf (getf during :value) :name)))
          (ok (equal "Decline" (getf (getf during :decline) :name)))
          (ok (null (getf during :error)) "no error text before a choice"))
        (ok (equal '(:invoked skip-message)
                   (getf (first (ui-inspection-stops inspection)) :outcome)))
        (ok (ui-run-live-p run))
        (ok (equal "0" (bench-count run)))
        ;; the window hears that the stop is resolved
        (ui-step window)
        (ok (null (snap window "debugger" "stop")) "the card is gone")
        (ok (equal (format nil "~A: running, commit 1" (ui-run-name run)) (status window)))
        (show-panel window "stops")
        (let ((stops (agent-node window (panel-path "stops" "stops"))))
          (ok (equal '("Id" "Condition" "Commit" "Outcome")
                     (mapcar (lambda (column) (getf column :header)) (getf stops :columns))))
          (ok (equal (list (list 0 "1" (ut-print 'ui-update-error) "1"
                                 (ut-print '(:invoked skip-message))))
                     (getf stops :rows))
              "the stops panel keeps the outcome"))))))

(deftest retry-through-the-window-after-a-fix
  (with-bench (run :access :act)
    (let ((*bench-broken* t))
      (with-stop-window (window inspection run
                         :on-stop (lambda (inspection stop)
                                    (declare (ignore inspection))
                                    (setf *bench-broken* nil)
                                    (ui-act (restart-button (stop-restart stop 'retry-message))
                                            :click :run window)))
        (with-ui-debugger (inspection)
          (send-step run :boom))
        (ok (equal "100" (bench-count run)))))))

;;; A person at the window is not asked about; an agent is judged by the
;;; target's access policy, whatever the tool window's own access.
(deftest person-click-is-not-judged
  (with-bench (run :access :read)
    (with-stop-window (window inspection run
                       :on-stop (lambda (inspection stop)
                                  (declare (ignore inspection))
                                  ;; a native event of the window: a person
                                  (fire-step window (restart-button (stop-restart stop 'skip-message))
                                             :click)))
      (with-ui-debugger (inspection)
        (send-step run :boom))
      (ok (equal '(:invoked skip-message)
                 (getf (first (ui-inspection-stops inspection)) :outcome))))))

(deftest agent-click-is-judged-by-the-target
  (with-bench (run :access :read)
    (let ((during nil))
      (with-stop-window (window inspection run
                         :on-stop (lambda (inspection stop)
                                    (ui-act (restart-button (stop-restart stop 'skip-message))
                                            :click :run window)
                                    (setf during (list :error (stop-error window)
                                                       :pending (getf (ui-inspection-pending inspection)
                                                                      :id)
                                                       :card (and (snap window "debugger" "stop") t)))
                                    (ui-act (stop-path "decline") :click :run window)))
        (ok (signals (with-ui-debugger (inspection)
                       (send-step run :boom))
                     'ui-update-error)
            "declined in the end: the condition goes on")
        (ok (and (stringp (getf during :error))
                 (eql 0 (search "denied:" (getf during :error))))
            "the refusal is shown, the reason first")
        (ok (eql 1 (getf during :pending)) "the stop stayed pending")
        (ok (getf during :card) "and the card stayed")
        (ok (eq :declined (getf (first (ui-inspection-stops inspection)) :outcome)))))))

(deftest agent-decline-click-is-judged-by-the-target
  (with-bench (run :access :read)
    (let ((during nil))
      (with-stop-window (window inspection run
                                :on-stop (lambda (inspection stop)
                                           (ui-act (stop-path "decline") :click :run window)
                                           (setf during (list :error (stop-error window)
                                                              :card (and (snap window "debugger" "stop") t)))
                                           ;; still pending, so a person can answer it
                                           (handler-case
                                               (ui-choose-restart inspection (getf stop :id)
                                                                  (stop-restart stop 'skip-message))
                                             (ui-stale-stop () nil))))
        (ok (handler-case (progn (with-ui-debugger (inspection)
                                   (send-step run :boom))
                            t)
              (ui-update-error () nil))
            "the agent's Decline did not let the condition go on")
        (ok (eql 0 (search "denied:" (or (getf during :error) "")))
            "the refusal is shown, the reason first")
        (ok (getf during :card) "the card stayed")
        (ok (equal '(:invoked skip-message)
                   (getf (first (ui-inspection-stops inspection)) :outcome))
            "the person's answer stands")))))

(deftest person-decline-click-is-not-judged
  (with-bench (run :access :read)
    (let ((error :none))
      (with-stop-window (window inspection run
                                :on-stop (lambda (inspection stop)
                                           (declare (ignore inspection stop))
                                           (fire-step window (stop-path "decline") :click)
                                           (setf error (stop-error window))))
        (ok (signals (with-ui-debugger (inspection)
                       (send-step run :boom))
                     'ui-update-error))
        (ok (null error) "nothing was refused")
        (ok (eq :declined (getf (first (ui-inspection-stops inspection)) :outcome)))))))

;;; The click of a view (UI-DELIVER) is the view's principal's: an agent's view is
;;; judged as the agent's own UI-ACT (ui-protocol#52).

(defun view-click (window principal path)
  "A click on PATH from a new view of WINDOW with PRINCIPAL, and WINDOW's batch."
  (headless-view-fire (make-headless-view window :principal principal) path :click)
  (ui-step window))

(defun answer-during-a-stop (access message click)
  "A stop by MESSAGE of a bench with ACCESS. CLICK, a function of the window and the stop,
answers it; a person then skips the message, if the stop still is pending -> a plist:
:PENDING and the card's :ERROR after CLICK, :OUTCOME, and the bench's :COUNT."
  (with-bench (run :access access)
    (let ((seen nil))
      (with-stop-window (window inspection run
                                :on-stop (lambda (inspection stop)
                                           (funcall click window stop)
                                           (setf seen (list :error (stop-error window)))
                                           (handler-case
                                               (progn
                                                 (ui-choose-restart inspection (getf stop :id)
                                                                    (stop-restart stop 'skip-message))
                                                 (setf seen (list* :pending t seen)))
                                             (ui-stale-stop () nil))))
        (handler-case (with-ui-debugger (inspection)
                        (send-step run message))
          (ui-update-error () nil))
        (list* :outcome (getf (first (ui-inspection-stops inspection)) :outcome)
               :count (bench-count run)
               seen)))))

(defun stop-button (stop name)
  "The path of the button of the restart NAME of STOP, or of Decline for :DECLINE."
  (if (eq name :decline)
      (stop-path "decline")
      (restart-button (stop-restart stop name))))

(deftest-parametrize agent-view-answer-is-judged-as-the-agents-act
    ((name access refused) :ids ("decline-read" "restart-read" "decline-act" "restart-act")
     (:decline :read t)
     ('skip-message :read t)
     (:decline :act nil)
     ('skip-message :act nil))
  (let ((by-view (answer-during-a-stop
                  access :boom
                  (lambda (window stop)
                    (view-click window '(:agent "claude") (stop-button stop name)))))
        (by-act (answer-during-a-stop
                 access :boom
                 (lambda (window stop)
                   (let ((*ui-agent* "claude"))
                     (ui-act (stop-button stop name) :click :run window))))))
    (ok (eq refused (getf by-view :pending)) "pending exactly when refused")
    (ok (eq refused (eql 0 (search "denied:" (or (getf by-view :error) ""))))
        "the refusal is shown, the reason first")
    (ok (equal by-act by-view) "as the same click through UI-ACT")))

(deftest-parametrize person-view-answer-is-not-judged
    ((name outcome) :ids ("decline" "restart")
     (:decline :declined)
     ('use-value '(:invoked use-value)))
  (let ((seen (answer-during-a-stop
               :read :ask
               (lambda (window stop)
                 (headless-view-fire (make-headless-view window :principal "Ada")
                                     (stop-path "value") :change "42")
                 (view-click window "Ada" (stop-button stop name))))))
    (ng (getf seen :pending))
    (ng (getf seen :error))
    (ok (equal outcome (getf seen :outcome)))))

(deftest agent-view-value-restart-is-judged
  (let ((seen (answer-during-a-stop
               :read :ask
               (lambda (window stop)
                 (headless-view-fire (make-headless-view window :principal '(:agent "claude"))
                                     (stop-path "value") :change "42")
                 (view-click window '(:agent "claude") (stop-button stop 'use-value))))))
    (ok (getf seen :pending) "the stop stayed pending")
    (ok (eql 0 (search "denied:" (or (getf seen :error) ""))))
    (ok (equal '(:invoked skip-message) (getf seen :outcome)))))

(deftest decline-button-lets-the-condition-go-on
  (with-bench (run :access :act)
    (with-stop-window (window inspection run
                       :on-stop (lambda (inspection stop)
                                  (declare (ignore inspection stop))
                                  (ui-act (stop-path "decline") :click :run window)))
      (ok (signals (with-ui-debugger (inspection)
                     (send-step run :boom))
                   'ui-update-error))
      (ok (eq :declined (getf (first (ui-inspection-stops inspection)) :outcome))))))

;;; Closing the window gives a pending stop up, so an agent's close is judged as its
;;; Decline is.

(defun close-during-a-stop (run close)
  "A stop of RUN; CLOSE, a function of the window, closes it while the stop is pending;
a person then skips the message, if the stop still is -> what was seen, a plist."
  (let ((seen nil))
    (with-stop-window (window inspection run
                              :on-stop (lambda (inspection stop)
                                         (funcall close window)
                                         (setf seen (list :live (and (ui-run-live-p window) t)
                                                          :error (and (ui-run-live-p window)
                                                                      (stop-error window))))
                                         (when (ui-run-live-p window)
                                           (ui-choose-restart inspection (getf stop :id)
                                                              (stop-restart stop 'skip-message)))))
      (handler-case (with-ui-debugger (inspection)
                      (send-step run :boom))
        (ui-update-error () nil))
      (list* :outcome (getf (first (ui-inspection-stops inspection)) :outcome) seen))))

(deftest-parametrize agent-close-during-a-stop-is-judged-by-the-target
    ((access refused) :ids ("read" "act" "by-restart" "by-decline")
     (:read t)
     (:act nil)
     ((stack-policy:make-policy
       :name "ut-close-skip-only"
       :rules '((permit :id "read-all" :action "read")
                (permit :id "may-skip" :action "restart" :resource "skip-message")))
      t)
     ((stack-policy:make-policy
       :name "ut-close-decline-only"
       :rules '((permit :id "read-all" :action "read")
                (permit :id "may-decline" :action "restart" :resource "decline")))
      nil))
  (with-bench (run :access access)
    (let ((seen (close-during-a-stop
                 run (lambda (window) (ui-act '("debugger") :close :run window)))))
      (ok (eq refused (getf seen :live)) "a refused close leaves the window open")
      (ok (eql (and refused 0) (search "denied:" (or (getf seen :error) "")))
          "the refusal is shown on the card, the reason first")
      (ok (equal (if refused '(:invoked skip-message) :declined) (getf seen :outcome))
          "the stop is given up only by a close that was permitted"))))

(deftest-parametrize view-close-during-a-stop-is-judged-for-an-agent
    ((principal refused) :ids ("agent" "person")
     ('(:agent "claude") t)
     ("Ada" nil))
  (with-bench (run :access :read)
    (let ((seen (close-during-a-stop
                 run (lambda (window)
                       (headless-view-fire
                        (make-headless-view window :id "tab" :principal principal)
                        '("debugger") :close)
                       (when (ui-run-live-p window)
                         (ui-step window))))))
      (ok (eq refused (getf seen :live)))
      (ok (equal (if refused '(:invoked skip-message) :declined) (getf seen :outcome))))))

(deftest person-close-during-a-stop-is-not-judged
  (with-bench (run :access :read)
    (ok (equal '(:outcome :declined :live nil :error nil)
               (close-during-a-stop
                run (lambda (window) (fire-step window '("debugger") :close)))))))

(deftest agent-close-without-a-stop-is-not-judged
  (with-bench (run :access :read)
    (with-stop-window (window inspection run)
      (ok (equal '(:ops 2 :changed nil :closed (("debugger")))
                 (ui-act '("debugger") :close :run window)))
      (ok (not (ui-run-live-p window))))))

;;; ---- A restart that takes a value ----

(deftest value-restart-reads-the-value-field
  (with-bench (run :access :act)
    (let ((during nil))
      (with-stop-window (window inspection run
                         :on-stop
                         (lambda (inspection stop)
                           (let ((use-value (restart-button (stop-restart stop 'use-value))))
                             (flet ((note (key)
                                      (setf during
                                            (append during
                                                    (list key (list (and (stop-error window) t)
                                                                    (getf (ui-inspection-pending
                                                                           inspection)
                                                                          :id)))))))
                               ;; no value: nothing is invoked
                               (ui-act use-value :click :run window)
                               (note :empty)
                               ;; *READ-EVAL* is off
                               (ui-act (stop-path "value") :change :value "#.(+ 40 2)" :run window)
                               (ui-act use-value :click :run window)
                               (note :read-eval)
                               (ui-act (stop-path "value") :change :value "42" :run window)
                               (ui-act use-value :click :run window)))))
        (with-ui-debugger (inspection)
          (send-step run :ask))
        (ok (equal '(:empty (t 1) :read-eval (t 1)) during)
            "an error text each time, and the stop still pending")
        (ok (equal "42" (bench-count run)) "the value was read and given to the restart")
        (ok (equal '(:invoked use-value)
                   (getf (first (ui-inspection-stops inspection)) :outcome)))))))

;;; ---- Two stops that print alike ----

(deftest stops-that-print-alike-are-told-apart-by-id
  (with-bench (run :access :act)
    (let ((seen nil))
      (with-stop-window (window inspection run
                         :on-stop (lambda (inspection stop)
                                    (declare (ignore inspection))
                                    (push (list (getf stop :id) (getf stop :report)
                                                (snap-prop window (stop-path "report") :string))
                                          seen)
                                    (ui-act (restart-button (stop-restart stop 'skip-message))
                                            :click :run window)))
        (with-ui-debugger (inspection)
          (send-step run :boom)
          (send-step run :boom))
        (destructuring-bind (second first) seen
          (ok (equal '(1 2) (list (first first) (first second))))
          (ok (equal (second first) (second second)) "(the two stops have the same report)")
          (ok (equal (second second) (third second)) "the card shows the pending one"))
        (ui-step window)
        (show-panel window "stops")
        (ok (equal (list (list 0 "1" (ut-print 'ui-update-error) "1"
                               (ut-print '(:invoked skip-message)))
                         (list 1 "2" (ut-print 'ui-update-error) "1"
                               (ut-print '(:invoked skip-message))))
                   (table-rows window (panel-path "stops" "stops")))
            "each with its own id and outcome")))))

;;; ---- A live run on its own thread: DEBUG-UI ----

(defun live-update (model message)
  (if (eq message :boom)
      (error 'ut-boom)
      (values (append model (list message)) nil)))

(defun live-view (model)
  (window (list (text (format nil "~D" (length model)) :key "n")) :key "w" :title "Live"))

(defun debug-a-live-run ()
  "DEBUG-UI on a run with its own UI thread: a stop answered through the tool window
from this thread, then the window closed -> what was seen, oldest first."
  (let ((seen nil))
    (call-with-threaded-run
     #'live-view
     (lambda (run)
       (multiple-value-bind (inspection window)
           (debug-ui run :backend (make-instance 'headless-backend))
         (unwind-protect
              (progn
                (push (list :live (and (ui-run-live-p window) t)
                            :debugger (and (functionp (ui-run-debugger run)) t)
                            :windows (equal (list window) (ui-inspection-windows inspection))
                            :access (ui-run-agent-access window)
                            :listed (and (find (ui-run-name window) (ui-runs)
                                               :key (lambda (plist) (getf plist :name))
                                               :test #'equal)
                                         t))
                      seen)
                (ui-send :boom run)
                (let ((paths (ui-wait-for '(:role :button :name (:contains "skip-message"))
                                          :run window :timeout 10)))
                  (push (list :button paths) seen)
                  (ui-act (first paths) :click :run window))
                (ui-send :after run)
                (push (list :model (wait-until (lambda () (equal '(:after) (ui-model run))))
                            :target-live (and (ui-run-live-p run) t)
                            :outcome (getf (first (ui-inspection-stops inspection)) :outcome))
                      seen)
                ;; closing the window closes the inspection and frees the target
                (ui-stop window)
                (push (list :closed (wait-until (lambda () (not (ui-inspection-live-p inspection))))
                            :debugger-off (wait-until (lambda () (null (ui-run-debugger run)))))
                      seen))
           (when (ui-run-live-p window)
             (ui-stop window)))))
     :name (unique-run-name "live") :agent-access :act :update #'live-update)
    (reverse seen)))

(deftest debug-ui-opens-a-tool-window-on-a-live-run
  (multiple-value-bind (seen status) (call-with-deadline #'debug-a-live-run :timeout 60)
    (ok (eq :ok status) "it came back in time, without an error")
    (ok (equal '((:live t :debugger t :windows t :access :act :listed t)
                 (:button (("debugger" "stop" "restarts" "r1")))
                 (:model t :target-live t :outcome (:invoked skip-message))
                 (:closed t :debugger-off t))
               (and (eq :ok status) seen)))))

(defun close-a-live-window ()
  "DEBUG-UI on a live run that agents may only read: an agent's close of the window
during a stop, a person's answer, and the agent's close after it -> what was seen."
  (let ((seen nil))
    (call-with-threaded-run
     #'live-view
     (lambda (run)
       (multiple-value-bind (inspection window)
           (debug-ui run :backend (make-instance 'headless-backend))
         (unwind-protect
              (progn
                (ui-send :boom run)
                (ui-wait-for '(:role :button :name "Decline") :run window :timeout 10)
                (ui-act '("debugger") :close :run window)
                (let ((stop (ui-inspection-pending inspection)))
                  (push (list :refused (and (ui-find :run window :name '(:contains "denied:")) t)
                              :window (and (ui-run-live-p window) t)
                              :inspection (and (ui-inspection-live-p inspection) t)
                              :pending (and stop t))
                        seen)
                  (when stop
                    (ui-choose-restart inspection (getf stop :id)
                                       (stop-restart stop 'skip-message))))
                (push (list :answered (wait-until (lambda ()
                                                    (null (ui-inspection-pending inspection))))
                            :outcome (getf (first (ui-inspection-stops inspection)) :outcome))
                      seen)
                (when (ui-run-live-p window)
                  (ui-act '("debugger") :close :run window))
                (push (list :closed (wait-until (lambda ()
                                                  (not (ui-inspection-live-p inspection)))))
                      seen))
           (when (ui-run-live-p window)
             (ui-stop window)))))
     :name (unique-run-name "live-read") :agent-access :read :update #'live-update)
    (reverse seen)))

(deftest agent-close-of-a-live-window-is-judged-during-a-stop
  (multiple-value-bind (seen status) (call-with-deadline #'close-a-live-window :timeout 60)
    (ok (eq :ok status) "it came back in time, without an error")
    (ok (equal '((:refused t :window t :inspection t :pending t)
                 (:answered t :outcome (:invoked skip-message))
                 (:closed t))
               (and (eq :ok status) seen)))))
