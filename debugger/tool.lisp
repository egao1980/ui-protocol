(in-package #:stack-ui-debugger)

;;; Opening a tool window in a live image (brief: "UT contract", Opening one).

;;; The windows of DEBUG-UI on one target are a chain: each inspection keeps, in
;;; BEFORE, the debugger function it found, and its own function calls that one for a
;;; condition that goes on. A window that closes leaves the chain: what was before it
;;; takes its place, in the target or in the window that came after it. So the windows
;;; may close in any order, and a function that is not theirs is never replaced.

(defvar *%tools-lock* (bt:make-lock "ui-protocol debug-ui")
  "Held while a window joins or leaves a chain. An inspection's lock is taken inside
it, never around it.")

(defvar *%tools* '()
  "Under *%TOOLS-LOCK*: the inspections of the DEBUG-UI windows that are open.")

(defun %join-target (inspection)
  "INSPECTION's function is its target's debugger, before the one that is there."
  (let ((run (ui-inspection-run inspection)))
    (bt:with-lock-held (*%tools-lock*)
      (let ((before (stack-ui:ui-run-debugger run)))
        (%with-lock (inspection) (setf (%before inspection) before)))
      (push inspection *%tools*)
      (setf (stack-ui:ui-run-debugger run) (%debugger inspection)))))

(defun %leave-target (inspection)
  "What was before INSPECTION's function takes its place, wherever that is; a function
set since stays."
  (let ((run (ui-inspection-run inspection))
        (own (%debugger inspection)))
    (bt:with-lock-held (*%tools-lock*)
      (setf *%tools* (remove inspection *%tools*))
      (let ((before (%with-lock (inspection) (%before inspection))))
        (when (eq own (stack-ui:ui-run-debugger run))
          (setf (stack-ui:ui-run-debugger run) before))
        (dolist (tool *%tools*)
          (%with-lock (tool)
            (when (eq own (%before tool))
              (setf (%before tool) before))))))))

(defun %run-window (inspection program backend name agent-access failed)
  "The tool window's thread: run it, and take the inspection off its target however it
ends. FAILED gets the error of a start; later errors are this thread's own."
  (unwind-protect
       (block window
         (handler-bind ((error (lambda (condition)
                                 (unless (ui-inspection-windows inspection)
                                   (funcall failed condition)
                                   (return-from window)))))
           (stack-ui:run-ui program :backend backend :name name
                                    :agent-access agent-access)))
    (%leave-target inspection)
    (ui-inspection-close inspection)))

(defun debug-ui (target &key (backend stack-ui:*ui-backend*) panels name
                          (agent-access :act) on-stop)
  "Any thread but TARGET's UI thread (there: a UI-ERROR). Open a tool window on
TARGET, a run or the name of a live run -> (values inspection run), once the
window's run is live.

It attaches (UI-INSPECT, with ON-STOP), makes the inspection's handler the target's
debugger (STACK-UI:UI-RUN-DEBUGGER) and runs the window with RUN-UI on a new thread,
on BACKEND, named NAME (default: as every run), with AGENT-ACCESS. PANELS: as for
MAKE-DEBUGGER. A window that does not start signals its error here.

The debugger function TARGET has already, a program's own or an earlier window's,
keeps working: the new window is asked first, and a condition it gives no restart for
goes on to that function. Closing a window closes its inspection and takes its handler
out; the other windows, in whatever order they close, and the program's function stay
as they were, and after the last window TARGET has the function it had before the
first. A function set since with (setf STACK-UI:UI-RUN-DEBUGGER) is left alone."
  (let* ((inspection (ui-inspect target :on-stop on-stop))
         (run (ui-inspection-run inspection))
         (program (make-debugger inspection :panels panels))
         (failure nil))
    (when (eq (bt:current-thread) (stack-ui:ui-run-ui-thread run))
      (error 'stack-ui:ui-error
             :message "DEBUG-UI on the target's UI thread: a stop would block its own window"))
    (%join-target inspection)
    (bt:make-thread (lambda ()
                      (%run-window inspection program backend name agent-access
                                   (lambda (condition) (setf failure condition))))
                    :name (format nil "ui-protocol debugger of ~A" (stack-ui:ui-run-name run)))
    (loop
      (let ((window (first (ui-inspection-windows inspection))))
        (cond (window (return (values inspection window)))
              ((not (ui-inspection-live-p inspection))
               (error (or failure
                          (make-condition 'stack-ui:ui-error
                                          :message "the tool window ended as it started"))))
              (t (%pause inspection (lambda () (not (%live inspection))))))))))
