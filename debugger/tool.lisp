(in-package #:stack-ui-debugger)

;;; Opening a tool window in a live image (brief: "UT contract", Opening one).

(defun %run-window (inspection program backend name agent-access failed)
  "The tool window's thread: run it, and take the inspection off its target however it
ends. FAILED gets the error of a start; later errors are this thread's own."
  (let ((target (ui-inspection-run inspection)))
    (unwind-protect
         (block window
           (handler-bind ((error (lambda (condition)
                                   (unless (ui-inspection-windows inspection)
                                     (funcall failed condition)
                                     (return-from window)))))
             (stack-ui:run-ui program :backend backend :name name
                                      :agent-access agent-access)))
      (when (eq (stack-ui:ui-run-debugger target) (ui-inspection-debugger inspection))
        (setf (stack-ui:ui-run-debugger target) nil))
      (ui-inspection-close inspection))))

(defun debug-ui (target &key (backend stack-ui:*ui-backend*) panels name
                          (agent-access :act) on-stop)
  "Any thread but TARGET's UI thread (there: a UI-ERROR). Open a tool window on
TARGET, a run or the name of a live run -> (values inspection run), once the
window's run is live.

It attaches (UI-INSPECT, with ON-STOP), makes the inspection's handler the target's
debugger (STACK-UI:UI-RUN-DEBUGGER) and runs the window with RUN-UI on a new thread,
on BACKEND, named NAME (default: as every run), with AGENT-ACCESS. PANELS: as for
MAKE-DEBUGGER. Closing the window closes the inspection and takes the debugger off
the target. A window that does not start signals its error here."
  (let* ((inspection (ui-inspect target :on-stop on-stop))
         (run (ui-inspection-run inspection))
         (program (make-debugger inspection :panels panels))
         (failure nil))
    (when (eq (bt:current-thread) (stack-ui:ui-run-ui-thread run))
      (error 'stack-ui:ui-error
             :message "DEBUG-UI on the target's UI thread: a stop would block its own window"))
    (setf (stack-ui:ui-run-debugger run) (ui-inspection-debugger inspection))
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
