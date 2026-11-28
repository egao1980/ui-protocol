(in-package #:ui-protocol)

;;; FFI and threads (brief: "Threading and the loop", "Float traps").
;;;
;;; (with-toolkit-float-traps (&rest options) &body body): BODY with the
;;; floating-point traps :invalid :divide-by-zero :overflow :inexact masked
;;; (float-features' WITH-FLOAT-TRAPS-MASKED), the previous traps restored on
;;; exit; returns BODY's values. OPTIONS is reserved (must be empty). So
;;; (/ 1d0 0d0) inside returns an infinity instead of signalling
;;; DIVISION-BY-ZERO. Backends wrap BACKEND-RUN-LOOP, every toolkit callback
;;; and every op in it.
;;;
;;; (ui-main-thread-p) -> true on the implementation's initial (main) thread.
;;; The trivial-main-thread hand-off (RUN-ON-MAIN-THREAD) is not in U0's
;;; tests; the cl-stack-systems import is a follow-up.

(defmacro with-toolkit-float-traps ((&rest options) &body body)
  (when options
    (error 'ui-error :message (format nil "WITH-TOOLKIT-FLOAT-TRAPS takes no options yet: ~S"
                                      options)))
  `(float-features:with-float-traps-masked (:invalid :divide-by-zero :overflow :inexact)
     ,@body))

(defvar *load-thread* (bt:current-thread)
  "The thread that loaded ui-protocol: the main-thread guess where the
implementation has no notion of its own.")

(defun %main-thread ()
  #+sbcl (sb-thread:main-thread)
  #+ccl ccl::*initial-process*
  #-(or sbcl ccl) *load-thread*)

(defun ui-main-thread-p ()
  (eq (bt:current-thread) (%main-thread)))
