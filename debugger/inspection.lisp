(in-package #:stack-ui-debugger)

;;; The inspection: one observer of one run (brief: "UT contract").
;;;
;;; - Everything that changes in an inspection is in its slots, under its one
;;;   lock. The lock is held for slot reads and writes only: never across a call
;;;   of the target, of a window, of ON-STOP, of a policy, or a restart.
;;; - A stop is data (a plist) and never mutated: resolving a stop puts a new
;;;   plist in its place. What the handler needs beside it, the RESTART objects
;;;   and the answer, is in the record (%STOP) and dies with the stop.
;;; - (%pause inspection test) is the one place a thread waits: until %WAKE, and
;;;   for a tenth of a second at most, because the end of a run or of a window
;;;   wakes nobody.

(defclass ui-inspection ()
  ((run :initarg :run :reader ui-inspection-run
        :documentation "Any thread. The target: the run the inspection observes.")
   (agent :initarg :agent :reader %agent)
   (on-stop :initarg :on-stop :reader %on-stop)
   (stops-kept :initarg :stops :reader %stops-kept)
   (lock :initform (bt:make-lock "ui-inspection") :reader %lock)
   ;; the slots below: under the lock
   (waiters :initform '() :accessor %waiters)
   (live :initform t :accessor %live)
   (next-id :initform 1 :accessor %next-id)
   (pending :initform nil :accessor %pending)
   ;; the plists of the resolved stops, newest first
   (resolved :initform '() :accessor %resolved)
   ;; a weak pointer to the condition of the last stop, or NIL: the run option
   ;; and WITH-UI-DEBUGGER may both be there, and one condition is one stop. The
   ;; question is asked only while the condition is being signalled; weak, because
   ;; it holds the model and the message that failed
   (last-condition :initform nil :accessor %last-condition)
   ;; the runs of the tool windows, in start order
   (windows :initform '() :accessor %windows)
   (debugger :initform nil :accessor %debugger)
   ;; the target's debugger function before DEBUG-UI set this one's, or NIL
   ;; (tool.lisp)
   (before :initform nil :accessor %before))
  (:documentation "One observer of one run (UI-INSPECT). Not a view of it: the
target does not know it."))

(setf (documentation 'ui-inspection-run 'function)
      "Any thread. The target of INSPECTION: the run it observes.")

(defmethod print-object ((inspection ui-inspection) stream)
  (print-unreadable-object (inspection stream :type t :identity t)
    (format stream "~A~:[ closed~;~]" (stack-ui:ui-run-name (ui-inspection-run inspection))
            (%live inspection))))

(defstruct (%stop (:constructor %make-stop (plist restarts)))
  "The pending stop. PLIST: the stop, as data. RESTARTS: the restart objects, by
index. SNAPSHOT: the target as it stopped. ANSWER: NIL, :DECLINED, or (NAME
RESTART . ARGUMENTS); the first one stands."
  plist restarts (snapshot nil) (answer nil))

(define-condition ui-stale-stop (stack-ui:ui-error)
  ((run :initarg :run :initform nil :reader stack-ui:ui-error-run)
   (id :initarg :id :initform nil :reader ui-stale-stop-id)
   (outcome :initarg :outcome :initform nil :reader ui-stale-stop-outcome))
  (:report (lambda (condition stream)
             (format stream "ui-protocol: the stop ~S is not pending: ~:[there was none~;it was ~:*~A~]"
                     (ui-stale-stop-id condition)
                     (let ((outcome (ui-stale-stop-outcome condition)))
                       (cond ((consp outcome)
                              (format nil "answered with ~(~A~)" (or (second outcome) "a restart")))
                             (outcome (string-downcase outcome)))))))
  (:documentation "A stop was answered that is not pending. UI-ERROR-RUN: the target.
UI-STALE-STOP-ID: the id. UI-STALE-STOP-OUTCOME: the outcome of a resolved stop,
NIL for an id the inspection never gave. Restart USE-VALUE: another id."))

(setf (documentation 'ui-stale-stop-id 'function)
      "The id a UI-STALE-STOP was signalled for: the stop that is not pending."
      (documentation 'ui-stale-stop-outcome 'function)
      "What became of the stop of a UI-STALE-STOP: (:invoked NAME) or :declined; NIL for
an id the inspection never gave or keeps no more.")

(defmacro %with-lock ((inspection) &body body)
  `(bt:with-lock-held ((%lock ,inspection)) ,@body))

(defun %wake (inspection)
  "The lock is held. Every thread in %PAUSE looks again."
  (mapc #'bt:condition-notify (%waiters inspection)))

(defun %pause (inspection test)
  "Unless TEST (slot reads only, called with the lock held) is true: wait until
%WAKE, at most a tenth of a second."
  (let ((waiter (bt:make-condition-variable)))
    (%with-lock (inspection)
      (unless (funcall test)
        (push waiter (%waiters inspection))
        (unwind-protect (bt:condition-wait waiter (%lock inspection) :timeout 0.1)
          (setf (%waiters inspection) (remove waiter (%waiters inspection))))))))

(defun ui-inspect (target &key (agent stack-ui:*ui-agent*) on-stop (stops 16))
  "Any thread. Attach to TARGET, a run or the name of a live run -> an inspection.

Attaching is one read, the action \"read\" on the target's :AGENT-ACCESS policy for
AGENT (a string): anything but a permit is UI-NOT-ACTIONABLE with the reason
:denied, and nothing is attached. STOPS: how many resolved stops are kept.
ON-STOP: NIL, or a function of (inspection stop), called on the target's UI thread
for each stop; it may answer it (UI-CHOOSE-RESTART, UI-DECLINE-STOP) or return."
  (check-type agent string)
  (check-type on-stop (or null function symbol))
  (check-type stops (integer 0))
  (let ((run (nth-value 1 (let ((stack-ui:*ui-agent* agent))
                            (stack-ui:ui-check-access target :read)))))
    (let ((inspection (make-instance 'ui-inspection
                                     :run run :agent agent :on-stop on-stop :stops stops)))
      (setf (%debugger inspection)
            (lambda (condition run)
              (when (eq run (ui-inspection-run inspection))
                (%on-condition inspection condition)
                ;; it goes on: first to the debugger function DEBUG-UI found
                (let ((before (%with-lock (inspection) (%before inspection))))
                  (when before (funcall before condition run))))))
      inspection)))

(defun ui-inspection-live-p (inspection)
  "Any thread. True until INSPECTION is closed."
  (%with-lock (inspection) (%live inspection)))

(defun ui-inspection-windows (inspection)
  "Any thread. The live runs of INSPECTION's tool windows, in start order."
  (remove-if-not #'stack-ui:ui-run-live-p
                 (%with-lock (inspection) (copy-list (%windows inspection)))))

(defun %ended-p (run)
  (member (stack-ui:ui-run-state run) '(:done :aborted)))

(defun %add-window (inspection window)
  "WINDOW, a run that starts, is a tool window of INSPECTION, the last in its start
order. Those that ended go."
  (let ((ended (remove-if-not #'%ended-p
                              (%with-lock (inspection) (copy-list (%windows inspection))))))
    (%with-lock (inspection)
      (setf (%windows inspection)
            (append (remove-if (lambda (other) (or (eq other window) (member other ended)))
                               (%windows inspection))
                    (list window))))))

(defun %tell-windows (inspection)
  "Any thread. The message (:inspection) to every live window: the pending stop is
not what it was."
  (dolist (window (ui-inspection-windows inspection))
    (stack-ui:ui-send '(:inspection) window)))

(defun ui-inspection-close (inspection)
  "Any thread. End INSPECTION: a pending stop is declined, its handler declines from
now on, its windows are told. A second call does nothing."
  (when (%with-lock (inspection)
          (when (%live inspection)
            (setf (%live inspection) nil)
            (let ((stop (%pending inspection)))
              (when (and stop (null (%stop-answer stop)))
                (setf (%stop-answer stop) :declined)))
            (%wake inspection)
            t))
    (%tell-windows inspection))
  nil)
