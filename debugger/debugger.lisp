(in-package #:stack-ui-debugger)

;;; The one form of the skeleton: the macro's shape is the contract's, and the
;;; test files need it to compile. CALL-WITH-UI-DEBUGGER is to be written.
(defmacro with-ui-debugger ((inspection) &body body)
  "BODY with INSPECTION's handler around it (brief: \"UT contract\", Stops)."
  `(call-with-ui-debugger ,inspection (lambda () ,@body)))

;;; ui-protocol/debugger (slice UT; brief: "UT contract", cl-stack#1141): a
;;; debugger and inspector of a running UI, written as ui-protocol programs.
;;;
;;; The rules of this system:
;;; - It is one more program of the protocol. It uses only what ui-protocol
;;;   and policy-protocol export, and names no backend.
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
;;; Skeleton: the contract's exports are in package.lisp; nothing is built yet.
