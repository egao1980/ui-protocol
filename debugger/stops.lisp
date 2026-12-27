(in-package #:stack-ui-debugger)

;;; Stops: a condition of the target's batch, held inside its signal while
;;; someone chooses a restart (brief: "UT contract", Stops).
;;;
;;; - %ON-CONDITION is the one handler, for the run option :DEBUGGER and for
;;;   WITH-UI-DEBUGGER. It returns (the condition goes on) or invokes a restart.
;;; - An answer is recorded, from any thread; the handler takes it and invokes the
;;;   restart on the target's UI thread. The first answer stands.
;;; - Who can answer: ON-STOP; a window on this thread, stepped here while it has
;;;   messages; a window on another thread, waited for while one is live. Nobody
;;;   left is a decline.

(defun %text-of (object)
  "OBJECT as PRINC prints it. A report that signals does not break the stop."
  (handler-case (princ-to-string object)
    (error () (format nil "a ~A whose report signals" (type-of object)))))

(defun %local-windows (inspection)
  (remove-if-not (lambda (window)
                   (eq (bt:current-thread) (stack-ui:ui-run-ui-thread window)))
                 (ui-inspection-windows inspection)))

(defun %step-windows (inspection)
  "One batch of every window on this thread -> the number of messages handled."
  (loop for window in (%local-windows inspection)
        sum (stack-ui:ui-run-step window)))

(defun %remote-window-p (inspection)
  "Is there a window on another thread, one that still runs?"
  (find-if (lambda (run)
             (and (not (eq (stack-ui:ui-run-ui-thread run) (bt:current-thread)))
                  (not (eq (stack-ui:ui-run-state run) :thread-ended))))
           (ui-inspection-windows inspection)))

(defun %had-p (inspection condition)
  "The lock is held. Was CONDITION INSPECTION's last stop?"
  (let ((last (%last-condition inspection)))
    (and last (eq condition (trivial-garbage:weak-pointer-value last)))))

(defun %open-stop (inspection condition)
  "The new pending stop of CONDITION, with its snapshot; NIL when this condition is
none of the inspection's: it is closed, inside a stop, or had this one."
  (when (%with-lock (inspection)
          (and (%live inspection)
               (null (%pending inspection))
               (not (%had-p inspection condition))))
    (let* ((restarts (coerce (compute-restarts condition) 'vector))
           (plist (list :condition (class-name (class-of condition))
                        :commit (stack-ui:ui-run-commit (ui-inspection-run inspection))
                        :report (%text-of condition)
                        :restarts (loop for restart across restarts
                                        for index from 0
                                        collect (list :index index
                                                      :name (restart-name restart)
                                                      :report (%text-of restart)))
                        :outcome nil))
           (stop (%with-lock (inspection)
                   (let ((id (%next-id inspection)))
                     (setf (%next-id inspection) (1+ id)
                           (%last-condition inspection)
                           (trivial-garbage:make-weak-pointer condition)
                           (%pending inspection)
                           (%make-stop (list* :id id plist) restarts)))))
           (snapshot (car (%take-snapshot inspection 0 (getf (%stop-plist stop) :id)))))
      (%with-lock (inspection)
        (setf (%stop-snapshot stop) snapshot)
        (%wake inspection))
      stop)))

(defun %outcome (stop)
  "What STOP's answer makes of it: NIL while it has none."
  (let ((answer (%stop-answer stop)))
    (if (consp answer) (list :invoked (first answer)) answer)))

(defun %close-stop (inspection stop finished)
  "STOP is resolved -> the answer. FINISHED: by its answer, or declined when it has
none; else it is left by a non-local exit, and declined whatever was answered."
  (%with-lock (inspection)
    (unless (and finished (%stop-answer stop)) (setf (%stop-answer stop) :declined))
    (let ((plist (copy-list (%stop-plist stop)))
          (kept (%stops-kept inspection)))
      (setf (getf plist :outcome) (%outcome stop)
            (%pending inspection) nil)
      (push plist (%resolved inspection))
      (when (> (length (%resolved inspection)) kept)
        (setf (%resolved inspection) (subseq (%resolved inspection) 0 kept))))
    (%wake inspection)
    (%stop-answer stop)))

(defun %withdraw (inspection stop)
  "STOP was resolved, and is left before its restart is invoked: it is declined."
  (%with-lock (inspection)
    (setf (%resolved inspection)
          (loop with id = (getf (%stop-plist stop) :id)
                for plist in (%resolved inspection)
                collect (if (eql id (getf plist :id))
                            (let ((plist (copy-list plist)))
                              (setf (getf plist :outcome) :declined)
                              plist)
                            plist))))
  (%tell-windows inspection))

(defun %wait-for-answer (inspection stop)
  "Return when STOP has an answer or nobody is left to give one."
  (flet ((answered () (%stop-answer stop)))
    (loop until (%with-lock (inspection) (answered))
          do (cond ((plusp (%step-windows inspection)))
                   ((%remote-window-p inspection) (%pause inspection #'answered))
                   (t (return))))))

(defun %hold (inspection stop)
  "Show STOP, ask, wait -> its answer. A non-local exit from here declines it, also
when it has an answer: no restart is invoked then."
  (let ((answer nil) (finished nil) (shown nil))
    (unwind-protect
         (progn
           (%tell-windows inspection)
           ;; a window on this thread shows the stop before anyone is asked
           (%step-windows inspection)
           (when (%on-stop inspection)
             (funcall (%on-stop inspection) inspection (copy-tree (%stop-plist stop))))
           (%wait-for-answer inspection stop)
           (setf finished t))
      (setf answer (%close-stop inspection stop finished))
      (%tell-windows inspection))
    ;; and shows the outcome before the run goes on
    (unwind-protect (progn (%step-windows inspection)
                      (setf shown t))
      (unless shown (%withdraw inspection stop)))
    answer))

(defun %on-condition (inspection condition)
  "The handler, inside the signal. A UI-ERROR of the target's batch, on its UI
thread, is a stop; every other condition passes. Returns: the condition goes on."
  (let ((run (ui-inspection-run inspection)))
    (when (and (typep condition 'stack-ui:ui-error)
               (eq stack-ui:*ui* run)
               (eq (bt:current-thread) (stack-ui:ui-run-ui-thread run)))
      (let ((stop (%open-stop inspection condition)))
        (when stop
          (let ((answer (%hold inspection stop)))
            (when (consp answer)
              (destructuring-bind (name restart . arguments) answer
                (declare (ignore name))
                (apply #'invoke-restart restart arguments)))))))
    nil))

(defun call-with-ui-debugger (inspection function)
  "WITH-UI-DEBUGGER's function."
  (check-type inspection ui-inspection)
  (handler-bind ((stack-ui:ui-error (lambda (condition) (%on-condition inspection condition))))
    (funcall function)))

(defun ui-inspection-debugger (inspection)
  "INSPECTION's handler as a function of (condition run), the same one at every call:
for the run option :DEBUGGER and (setf STACK-UI:UI-RUN-DEBUGGER), for a run whose
loop the caller does not drive."
  (%debugger inspection))

(defun ui-inspection-stops (inspection)
  "Any thread. The stops, oldest first and fresh: the last resolved ones INSPECTION
keeps, then the pending one. A stop: (:id :condition :commit :report :restarts
:outcome), the outcome NIL while it is pending, (:invoked NAME) or :declined."
  (copy-tree (%with-lock (inspection)
               (append (reverse (%resolved inspection))
                       (let ((stop (%pending inspection)))
                         (and stop (list (%stop-plist stop))))))))

(defun ui-inspection-pending (inspection)
  "Any thread. The pending stop, or NIL."
  (copy-tree (%with-lock (inspection)
               (let ((stop (%pending inspection)))
                 (and stop (%stop-plist stop))))))

(defun %open-p (inspection id)
  "The lock is held. The pending stop when its id is ID and it has no answer."
  (let ((stop (%pending inspection)))
    (and stop (null (%stop-answer stop)) (eql id (getf (%stop-plist stop) :id)) stop)))

(defun %stale (inspection id)
  "Signal that the stop ID is not pending, with what became of it. One that was
answered and is about to be resolved has that outcome already."
  (error 'ui-stale-stop
         :run (ui-inspection-run inspection) :id id
         :outcome (%with-lock (inspection)
                    (let ((stop (%pending inspection)))
                      (if (and stop (eql id (getf (%stop-plist stop) :id)))
                          (%outcome stop)
                          (getf (find id (%resolved inspection)
                                      :key (lambda (plist) (getf plist :id)))
                                :outcome))))))

(defun %answer (inspection id answer)
  "Record ANSWER for the pending stop ID, or signal UI-STALE-STOP -> T."
  (unless (%with-lock (inspection)
            (let ((stop (%open-p inspection id)))
              (when stop
                (setf (%stop-answer stop) answer)
                (%wake inspection)
                t)))
    (%stale inspection id))
  t)

(defun %call-with-stop (id function)
  "FUNCTION on ID, and on the id the restart USE-VALUE gives."
  (loop
    (restart-case (return (funcall function id))
      (use-value (value)
        :report "Answer another stop."
        :interactive (lambda ()
                       (format *query-io* "The id of the stop: ")
                       (force-output *query-io*)
                       (list (parse-integer (read-line *query-io*) :junk-allowed t)))
        (setf id value)))))

(defun %pending-stop (inspection id)
  "The pending stop ID, or signal UI-STALE-STOP."
  (or (%with-lock (inspection) (%open-p inspection id))
      (%stale inspection id)))

(defun %check-answer (inspection stop agent resource)
  "Ask the target's policy whether AGENT may answer STOP with RESOURCE, or signal
UI-NOT-ACTIONABLE. No AGENT: a person's answer, which is not asked about."
  (when agent
    (let ((stack-ui:*ui-agent* agent))
      (stack-ui:ui-check-access
       (ui-inspection-run inspection) :restart
       :resource resource
       :context (list (list 'condition
                            (string-downcase (getf (%stop-plist stop) :condition))))))))

(defun ui-choose-restart (inspection stop index &key arguments agent)
  "Any thread. Answer the pending stop with the id STOP by the restart at INDEX of
its :RESTARTS, called with the list ARGUMENTS -> T. The restart is invoked by the
handler on the target's UI thread, not here.

AGENT (a string): the choice is an agent's, and the target's :AGENT-ACCESS policy is
asked for \"restart\" on the restart's name in lower case, with (run NAME) and
(condition CLASS): anything but a permit is UI-NOT-ACTIONABLE with the reason
:denied, and the stop stays pending.

A stop that is not pending: UI-STALE-STOP, with the restart USE-VALUE. An INDEX the
stop does not have: a TYPE-ERROR."
  (check-type arguments list)
  (check-type agent (or null string))
  (%call-with-stop
   stop
   (lambda (id)
     (let* ((stop (%pending-stop inspection id))
            (restarts (%stop-restarts stop)))
       (unless (typep index `(integer 0 (,(length restarts))))
         (error 'type-error :datum index :expected-type `(integer 0 (,(length restarts)))))
       (let ((name (restart-name (aref restarts index))))
         (%check-answer inspection stop agent (string-downcase name))
         (%answer inspection id (list* name (aref restarts index) arguments)))))))

(defun ui-decline-stop (inspection stop &key agent)
  "Any thread. Give up the pending stop with the id STOP: its condition goes on -> T.

AGENT (a string): the decline is an agent's, and the target's :AGENT-ACCESS policy is
asked as for UI-CHOOSE-RESTART, for \"restart\" on \"decline\": anything but a permit is
UI-NOT-ACTIONABLE with the reason :denied, and the stop stays pending.

A stop that is not pending: UI-STALE-STOP, with the restart USE-VALUE."
  (check-type agent (or null string))
  (%call-with-stop
   stop
   (lambda (id)
     (%check-answer inspection (%pending-stop inspection id) agent "decline")
     (%answer inspection id :declined))))

(defun %check-close (inspection agent)
  "Ask whether AGENT may close a tool window of INSPECTION now, or signal
UI-NOT-ACTIONABLE. While a stop has no answer a close gives it up, so it is judged as
UI-DECLINE-STOP is; else nothing is asked."
  (let ((stop (%with-lock (inspection)
                (let ((pending (%pending inspection)))
                  (and pending (null (%stop-answer pending)) pending)))))
    (when stop
      (%check-answer inspection stop agent "decline"))))
