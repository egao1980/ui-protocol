(in-package #:ui-protocol/commands)

;;; The gate (brief: "UC contract, the ui half", "The gate").
;;;
;;; - The program's update sees the invocation of a declared command only through
;;;   RUN-INVOCATION, which only ENTER calls, after JUDGE said so for the model of that
;;;   moment. A button, a line, a form, an answer and an agent differ in who the caller is,
;;;   in what the message takes from the state, and in how a refusal looks (REFUSED).
;;; - JUDGE has no effect but the kept answers. An update that is only tried
;;;   (*UI-SPECULATING*) tells no waiter and sends nothing.
;;; - An error of the program's update on an invocation with a secret argument is told as
;;;   ui-protocol tells one of a secret form: without the value and without the text of
;;;   the cause.

(defconstant +question-limit+ 8)

;;; ---- Who asks ----

(defun principal-kind (principal)
  (case (and (consp principal) (first principal))
    (:agent "agent")
    (:program "program")
    (t "person")))

(defun current-caller ()
  "The caller of the message that is being handled."
  (make-caller :kind (principal-kind ui-protocol:*ui-event-principal*)
               :principal ui-protocol:*ui-event-principal*
               :origin ui-protocol:*ui-event-origin*
               :agent ui-protocol:*ui-agent*))

(defun agent-p (caller) (string= "agent" (caller-kind caller)))

;;; ---- A call of UI-RUN-COMMAND that waits ----

(defstruct (request (:copier nil))
  "One call of UI-RUN-COMMAND. OUTCOME: (status reason missing), the last one noted on the
UI thread. TOLD: (outcome commit), what the calling thread is told, after the commit."
  (caller nil)
  (invocation nil :read-only t)
  (lock (bt:make-lock "ui-protocol/commands request") :read-only t)
  (condvar (bt:make-condition-variable) :read-only t)
  (outcome nil)
  (told nil))

(defmethod print-object ((request request) stream)
  (print-unreadable-object (request stream :type t)))

(defun note-outcome (request status &optional reason missing)
  "UI thread: what became of REQUEST. Nothing in a trial."
  (unless ui-protocol:*ui-speculating*
    (bt:with-lock-held ((request-lock request))
      (setf (request-outcome request) (list status reason missing)))))

(defun tell-outcome (request)
  "The command that tells the outcome of REQUEST to its caller, after the commit. An outcome
that was told keeps its commit: SETTLE and the fence both tell the first one."
  (let ((run ui-protocol:*ui*))
    (ui-protocol:effect
     (lambda ()
       (bt:with-lock-held ((request-lock request))
         (let ((outcome (request-outcome request)))
           (unless (and outcome (eq outcome (first (request-told request))))
             (setf (request-told request)
                   (list outcome (ui-protocol:ui-run-commit run)))))
         (bt:condition-notify (request-condvar request)))
       nil))))

(defun settle (caller status &optional reason missing)
  "Note what became of CALLER's request -> the command that tells it, or NIL."
  (let ((request (caller-request caller)))
    (when request
      (note-outcome request status reason missing)
      (tell-outcome request))))

(defun both-commands (first second)
  "FIRST, then SECOND; either may be NIL. A :QUIT drops what follows it."
  (if (and first second)
      (ui-protocol:batch first second)
      (or first second)))

;;; ---- The steps ----

(defun judge (program model invocation caller)
  "Steps 3 to 6 for INVOCATION, a normalized one -> (values verdict reason missing).
VERDICT: :refuse with REASON, :form (arguments are missing), :ask or :run. MISSING: the
required arguments that are not supplied."
  (multiple-value-bind (effect reason)
      (strictest-answer program ui-protocol:*ui* (model-facts model) invocation caller)
    (let ((missing (command-protocol:missing-arguments invocation)))
      (cond ((eq effect :forbid) (values :refuse reason))
            ((and missing (agent-p caller) (notevery #'secret-argument-p missing))
             (values :refuse :incomplete missing))
            (missing (values :form nil missing))
            ((eq effect :ask) :ask)
            (t :run)))))

(defun refuse (reason missing)
  "The refusal of a message that no surface shows."
  (declare (ignore missing))
  (ui-protocol:ui-refuse reason))

(defun call-guarding-secrets (function program invocation)
  "FUNCTION; when INVOCATION supplies a secret argument, an error of it tells none."
  (if (supplies-secret-p invocation)
      (handler-bind ((error (lambda (condition)
                              (unless (typep condition 'ui-protocol:ui-update-error)
                                (error 'ui-protocol:ui-update-error
                                       :program program
                                       :ui-message (hide-invocation invocation)
                                       :secret t :cause condition)))))
        (funcall function))
      (funcall function)))

(defun run-invocation (model invocation caller next abandoned)
  "Step 7: NEXT, the program's own update, as CALLER -> (values model command). When it is
left without a value (it refused, or an error was skipped), the message ABANDONED, if any,
is sent: the model is then what it was, and what the person answered must not stay."
  (let ((done nil))
    (unwind-protect
         (multiple-value-bind (new command)
             (let ((ui-protocol:*ui-event-principal* (caller-principal caller))
                   (ui-protocol:*ui-event-origin* (caller-origin caller))
                   (ui-protocol:*ui-agent* (caller-agent caller)))
               (funcall next model invocation))
           (setf done t)
           (values new (both-commands (settle caller :ran) command)))
      (when (and abandoned (not done) (not ui-protocol:*ui-speculating*))
        (ui-protocol:ui-send abandoned)))))

(defun enter (program model state message caller next
              &key approved abandoned (refused #'refuse))
  "MESSAGE, an invocation, of CALLER through the gate -> (values model command). STATE: that
of MODEL without what this message takes from it. NEXT: a function of a model and an
invocation, the program's own update. APPROVED: the person said yes to it. REFUSED: a
function of a reason and the missing arguments -> (values model command), or no return.
ABANDONED: see RUN-INVOCATION."
  (multiple-value-bind (invocation problem) (normalize message)
    (if problem
        (funcall refused problem nil)
        (call-guarding-secrets
         (lambda ()
           (multiple-value-bind (verdict reason missing)
               (judge program model invocation caller)
             (when (and approved (eq verdict :ask))
               (setf verdict :run))
             (ecase verdict
               (:refuse (funcall refused reason missing))
               (:form (if (or (state-form state) (mounted-form program))
                          (funcall refused :busy nil)
                          (open-form program model state invocation caller)))
               (:ask (if (>= (length (state-questions state)) +question-limit+)
                         (funcall refused :busy nil)
                         (ask-person model state invocation caller)))
               (:run (run-invocation (with-state model state) invocation caller next
                                     abandoned)))))
         program invocation))))
