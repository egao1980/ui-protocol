(in-package #:stack-ui-debugger)

;;; ui-protocol/debugger (slice UT; brief: "UT contract", cl-stack#1141): a
;;; debugger and inspector of a running UI, written as ui-protocol programs.
;;;
;;; The rules of this system:
;;; - It is one more program of the protocol. It uses only what ui-protocol
;;;   exports (and CANVAS:COLUMN, as everybody who builds a UI-PROTOCOL table),
;;;   and names no backend.
;;; - An inspection is a second run that reads the first. It is not a view of
;;;   its target, and inspecting changes nothing in the target: no message, no
;;;   UI-UPDATE or UI-VIEW call, no commit, no op, no frame, no fact, no view,
;;;   no watch.
;;; - The snapshot is plain data from the target's public read functions, taken
;;;   in one call on the target's UI thread. No model, no raw props.
;;; - A stop is a HANDLER-BIND inside the signal. The tool offers the restarts
;;;   COMPUTE-RESTARTS gives and never handles the condition itself: when
;;;   nobody chooses, the condition goes on (CLHS 9).
;;; - An agent's restart is the action "restart" on the target's access policy.
;;;
;;; The files: inspection (the object, its lock, its windows), snapshot (reading
;;; the target), stops (the handler and the answers), typed-text (what a person or
;;; an agent types -> a datum), window (the program, its model and messages), panels
;;; (the built-in panels), tool (DEBUG-UI). The macro is here, first, because it
;;; needs nothing.
(defmacro with-ui-debugger ((inspection) &body body)
  "BODY with INSPECTION's handler around it: for a batch the caller drives on this
thread (UI-RUN-STEP, RUN-UI, a headless step). Returns what BODY returns. The run
option :DEBUGGER with UI-INSPECTION-DEBUGGER is the same handler for a run whose loop
the caller does not drive."
  `(call-with-ui-debugger ,inspection (lambda () ,@body)))
