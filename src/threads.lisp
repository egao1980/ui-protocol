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
;;; (ui-main-thread-p) -> true on the implementation's initial (main) thread,
;;; as trivial-main-thread finds it (TRIVIAL-MAIN-THREAD:MAIN-THREAD-P).
;;;
;;; Thread 0 hand-off (RUN-UI's RUN-ON-MAIN-THREAD restart and :ON-MAIN-THREAD
;;; T): the run is submitted to trivial-main-thread's task loop on thread 0
;;; (CALL-IN-MAIN-THREAD :BLOCKING T) and the caller waits for its result. The
;;; image's launcher normally serves that loop (TRIVIAL-MAIN-THREAD:START-MAIN-
;;; RUNNER on thread 0); if nothing serves it, trivial-main-thread starts its
;;; runner by interrupting thread 0. An error the run does not handle is
;;; signalled again in the caller (trivial-main-thread's *ON-ERROR*; with
;;; :INTERACTIVE and a Swank or Slynk connection the debugger opens on thread
;;; 0 first, with the run's restarts). The caller's EVENT-PROTOCOL
;;; *EVENT-BACKEND* and *EVENT-LOOP* are bound on thread 0 for the run.

(defmacro with-toolkit-float-traps ((&rest options) &body body)
  (when options
    (error 'ui-error :message (format nil "WITH-TOOLKIT-FLOAT-TRAPS takes no options yet: ~S"
                                      options)))
  `(float-features:with-float-traps-masked (:invalid :divide-by-zero :overflow :inexact)
     ,@body))

(defun %main-thread ()
  (trivial-main-thread:main-thread))

(defun ui-main-thread-p ()
  (trivial-main-thread:main-thread-p))

(defun %call-on-main-thread (function)
  "Run FUNCTION on thread 0 through trivial-main-thread, wait, and return its
values (at once when already on thread 0). The caller's event-protocol loop
specials are bound there."
  (let ((eb event-protocol:*event-backend*)
        (el event-protocol:*event-loop*))
    (trivial-main-thread:call-in-main-thread
     (lambda ()
       (let ((event-protocol:*event-backend* eb)
             (event-protocol:*event-loop* el))
         (funcall function)))
     :blocking t)))
