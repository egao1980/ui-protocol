(in-package #:ui-protocol/commands)

;;; Commands for agents (brief: "UC contract, the ui half", "Agents").
;;;
;;; - Both functions work from any thread; the caller is *UI-AGENT*.
;;; - UI-RUN-COMMAND sends two messages: the request, which goes through the gate, and a
;;;   fence behind it, which tells the outcome after the commit. The queue is in order, so
;;;   the fence sees what the last attempt became, also after a refusal of the program and
;;;   after RETRY-MESSAGE.
;;; - An :ask of the access policy is signalled in the calling thread, as UI-ACT does; the
;;;   yes holds for this call, also through a form and an approval.
;;; - A secret argument is told by its name only and is never taken.
;;; - One log line per call: agent, run, command, outcome. No argument.

(defparameter +check-seconds+ 1/10
  "How often a call that waits looks whether the run still lives.")

(defun designated-run (run)
  "RUN (a run, the name of one, or NIL: the current or the only one) -> the run, whose
program is a COMMAND-PROGRAM."
  (let ((found (etypecase run
                 (ui-protocol:ui-run run)
                 (string (ui-protocol:find-ui-run run))
                 (null (if (typep ui-protocol:*ui* 'ui-protocol:ui-run)
                           ui-protocol:*ui*
                           (let ((live (ui-protocol:ui-runs)))
                             (and live (null (rest live))
                                  (ui-protocol:find-ui-run (getf (first live) :name)))))))))
    (unless found
      (error 'ui-protocol:ui-error
             :message (if run
                          (format nil "no live run is named ~S" run)
                          "no run was given, *UI* is not one, and not exactly one is live")))
    (unless (command-run-p found)
      (error 'ui-protocol:ui-error :message "the program of this run is no COMMAND-PROGRAM"))
    found))

(defun agent-caller (&key granted request)
  (make-caller :kind "agent" :principal (list :agent ui-protocol:*ui-agent*)
               :origin :agent :agent ui-protocol:*ui-agent*
               :granted granted :request request))

;;; ---- UI-COMMANDS ----

(defun argument-listing (argument)
  (let ((default (getf (argument-options argument) :default argument))
        (secret (secret-argument-p argument))
        (documentation (command-protocol:argument-documentation argument)))
    (append (list :name (argument-text-name argument) :type (type-text argument))
            (and (not (command-protocol:argument-optional-p argument)) (list :required t))
            (and secret (list :secret t))
            ;; ARGUMENT itself stands for "none declared"
            (and (not secret) (not (eq default argument)) (list :default default))
            (and documentation (list :description documentation)))))

(defun command-listing (command effect)
  (list :name (command-protocol:command-external-name command)
        :label (command-protocol:command-label command)
        :documentation (command-protocol:command-documentation command)
        :groups (mapcar #'string-downcase (command-protocol:command-groups command))
        :effect (command-protocol:command-effect command)
        :availability effect
        :arguments (mapcar #'argument-listing (command-protocol:command-arguments command))))

(defun ui-commands (&key run)
  "Any thread, read access. The commands of the context's groups that the agent *UI-AGENT*
may run or ask for in RUN (a run, its name, or NIL), a list of plists: :NAME :LABEL
:DOCUMENTATION :GROUPS :EFFECT :AVAILABILITY (:permit or :ask) :ARGUMENTS, each with
:NAME :TYPE and, when there is one, :REQUIRED :SECRET :DEFAULT :DESCRIPTION. What is
forbidden, for the person or for the agent, is not there."
  (let ((run (designated-run run))
        (caller (agent-caller)))
    (ui-protocol:ui-check-access run :read)
    (ui-protocol:ui-call
     (lambda ()
       (let* ((program (ui-protocol:ui-run-program run))
              (model (ui-protocol:ui-model run))
              (facts (model-facts model)))
         (loop for command in (listed-commands model)
               for effect = (strictest-answer
                             program run facts
                             (list (command-protocol:command-name command)) caller)
               unless (eq effect :forbid)
                 collect (command-listing command effect))))
     :run run :wait t)))

;;; ---- UI-RUN-COMMAND ----

(defun read-invocation (invocation)
  "INVOCATION, a line or a list -> (values command invocation problem). COMMAND: the one it
names, or NIL."
  (if (stringp invocation)
      (multiple-value-bind (read problem) (read-line-invocation invocation)
        (values (cond (read (command-protocol:find-command (first read)))
                      ((eq problem :invalid)
                       (values (named-command invocation (command-protocol:all-commands)))))
                read problem))
      (let* ((list (if (consp invocation) invocation (list invocation)))
             (head (first list))
             (command (if (stringp head)
                          (command-protocol:find-command head :errorp nil)
                          (declared-command head))))
        (cond ((null command) (values nil nil :unknown-command))
              ((not (invocation-shape-p list)) (values command nil :invalid))
              (t (multiple-value-bind (read problem)
                     (examine (lambda ()
                                (command-protocol:validate-invocation
                                 (cons (command-protocol:command-name command)
                                       (copy-arguments (rest list)))
                                 :coerce t)))
                   (values command read problem)))))))

(defun ui-thread-p (run)
  (ui-protocol:backend-ui-thread-p (ui-protocol:ui-run-backend run)))

(defun final-p (told)
  "Will nothing more become of a request that was TOLD this?"
  (and told (not (member (first (first told)) '(:asked :form)))))

(defun request-result (request run)
  "What was told -> (values status reason missing commit). When the run ended before that:
:ran if the command ran, else a UI-ERROR."
  (destructuring-bind (outcome told)
      (bt:with-lock-held ((request-lock request))
        (list (request-outcome request) (request-told request)))
    (cond (told
           (destructuring-bind ((status reason missing) commit) told
             (values status reason missing commit)))
          ((eq :ran (first outcome))
           (values :ran nil nil (ui-protocol:ui-run-commit run)))
          (t (error 'ui-protocol:ui-error
                    :message "the run ended before the command was handled")))))

(defun wait-for-request (request run seconds)
  "Not the UI thread: until REQUEST was told what became of it, and then up to SECONDS from
the call (NIL: no longer) for the person. A run that ends, or whose thread has, ends the
wait."
  (let ((deadline (+ (get-internal-real-time)
                     (round (* (or seconds 0) internal-time-units-per-second)))))
    (bt:with-lock-held ((request-lock request))
      (loop
        (let ((told (request-told request))
              (left (/ (- deadline (get-internal-real-time))
                       internal-time-units-per-second)))
          (when (or (final-p told)
                    (and told (<= left 0))
                    (not (eq :running (ui-protocol:ui-run-state run))))
            (return))
          (bt:condition-wait (request-condvar request) (request-lock request)
                             :timeout (if told
                                          (min left +check-seconds+)
                                          +check-seconds+)))))))

(defun send-request (invocation run granted wait)
  "INVOCATION through the gate of RUN -> (values status reason missing commit)."
  (let ((request (make-request :invocation invocation)))
    (setf (request-caller request) (agent-caller :granted granted :request request))
    (ui-protocol:ui-send (list '%request request) run)
    (ui-protocol:ui-send (list '%fence request) run)
    (if (ui-thread-p run)
        (ui-protocol:ui-run-step run)
        (wait-for-request request run wait))
    (request-result request run)))

(defun run-for-agent (invocation run wait)
  "The steps of UI-RUN-COMMAND -> (values command status reason missing commit)."
  (multiple-value-bind (command read problem) (read-invocation invocation)
    (unless (and command
                 (ui-protocol:ui-call
                  (lambda ()
                    (member command (listed-commands (ui-protocol:ui-model run))))
                  :run run :wait t))
      ;; one answer for a command that is not declared and one that is not listed
      (return-from run-for-agent
        (values nil :refused (if (eq problem :unreadable) :unreadable :unknown-command))))
    ;; access first: who may not act is not told which commands take a secret
    (let ((granted
            (handler-case
                (eq :ask (policy-protocol:decision-effect
                          (ui-protocol:ui-check-access
                           run :command
                           :resource (command-protocol:command-external-name command)
                           :context (list (effect-fact command)))))
              (ui-protocol:ui-not-actionable ()
                (return-from run-for-agent (values command :refused :not-allowed))))))
      (cond ((or (eq problem :secret-argument) (and read (supplies-secret-p read)))
             (values command :refused :secret-argument))
            (problem (values command :refused problem))
            (t (multiple-value-call #'values
                                    command (send-request read run granted wait)))))))

(defun ui-run-command (invocation &key run wait)
  "Any thread. Run INVOCATION, a line as the palette reads one or a list (NAME . PLIST), in
RUN (a run, its name, or NIL) as the agent *UI-AGENT* -> (values plist commit). :STATUS in
the plist: :ran; :asked, the person at the window is asked for approval; :form, the person
is asked for a secret argument. With WAIT, seconds, off the UI thread, it waits that long
for the person: :ran or :denied; else :asked or :form as before, and the question stays.

An :ask of the access policy signals UI-ACTION-NEEDS-APPROVAL here. A refusal signals
UI-COMMAND-REFUSED. Inside UI-UPDATE or UI-VIEW it is a UI-ERROR: the model they return
would take the place of the one the command made."
  (check-type wait (or null (real 0)))
  (when *in-program*
    (error 'ui-protocol:ui-error
           :message "UI-RUN-COMMAND was called inside UI-UPDATE or UI-VIEW"))
  (let* ((run (designated-run run))
         (name nil)
         (outcome :error))
    (unwind-protect
         (multiple-value-bind (command status reason missing commit)
             (run-for-agent invocation run wait)
           (setf name (and command (command-protocol:command-external-name command))
                 outcome (or reason status))
           (if (eq status :refused)
               (error 'ui-command-refused :reason reason :command name
                                          :text (reason-text reason run missing))
               (values (list :status status) commit)))
      (log-protocol:log-record (if (member outcome '(:ran :asked :form :denied)) :info :warn)
                               "UI-PROTOCOL/COMMANDS" "ui-run-command"
                               (list :run (ui-protocol:ui-run-name run)
                                     :caller ui-protocol:*ui-agent*
                                     :command name :outcome outcome)))))
