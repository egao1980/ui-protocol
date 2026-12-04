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
;;; RUNNER on thread 0); if nothing serves it, the runner is started by
;;; interrupting thread 0 (see "CCL" below). An error the run does not handle is
;;; signalled again in the caller (trivial-main-thread's *ON-ERROR*; with
;;; :INTERACTIVE and a Swank or Slynk connection the debugger opens on thread
;;; 0 first, with the run's restarts). The caller's EVENT-PROTOCOL
;;; *EVENT-BACKEND* and *EVENT-LOOP* are bound on thread 0 for the run.
;;;
;;; CCL (ui-protocol#8). Thread 0 is CCL::*INITIAL-PROCESS*. In a terminal
;;; session (ccl, ros, cl-repo test) the REPL and --eval forms run in
;;; listener(1), and thread 0 runs CCL's housekeeping loop (periodic stream
;;; flushing, signal handling) as its toplevel function. With no runner
;;; serving, trivial-main-thread takes thread 0 over with CCL:%SET-TOPLEVEL
;;; and CCL:TOPLEVEL: it unwinds what thread 0 was doing and moves
;;; housekeeping to a new thread. It leaves thread 0's toplevel NIL, so once
;;; the runner stops (TRIVIAL-MAIN-THREAD:STOP-MAIN-RUNNER) CCL's kernel finds
;;; no toplevel and the whole image exits at once, status 0, with no cleanup.
;;; So on CCL the hand-off starts the runner itself (%ENSURE-CCL-RUNNER):
;;; it reads thread 0's toplevel function first and puts it back when the
;;; runner returns, so thread 0 goes back to housekeeping and the image lives
;;; on. This is safe when thread 0 runs housekeeping, the terminal default.
;;; When thread 0 runs something else (a SAVE-APPLICATION :TOPLEVEL-FUNCTION,
;;; an IDE event loop), the takeover unwinds it and restarts it from the top
;;; when the runner stops; such a launcher serves the runner itself
;;; (START-MAIN-RUNNER on thread 0), and then no takeover happens. SBCL and ECL
;;; only interrupt thread 0, which resumes its work when the runner stops.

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

#+ccl
(defvar *ccl-runner-lock* (bt:make-lock "ui-protocol CCL thread 0 runner"))

#+ccl
(defun %ccl-initial-toplevel (&key (timeout 10))
  "Thread 0's current toplevel function, read on thread 0 (CCL:%SET-TOPLEVEL
with no argument reads the calling thread's)."
  (let ((done (ccl:make-semaphore))
        (toplevel nil))
    (ccl:process-interrupt ccl::*initial-process*
                           (lambda ()
                             (setf toplevel (ccl:%set-toplevel))
                             (ccl:signal-semaphore done)))
    (unless (ccl:timed-wait-on-semaphore done timeout)
      (error 'ui-error :message (format nil "thread 0 (~A) did not answer an interrupt in ~A s"
                                        ccl::*initial-process* timeout)))
    toplevel))

#+ccl
(defun %ensure-ccl-runner ()
  "Start trivial-main-thread's runner on thread 0 unless it is already served,
so that thread 0 gets its previous toplevel function back when the runner
stops. See \"CCL\" above."
  (unless (or (trivial-main-thread:main-thread-p)
              trivial-main-thread::*main-runner-running-p*)
    (bt:with-lock-held (*ccl-runner-lock*)
      (unless trivial-main-thread::*main-runner-running-p*
        (let ((previous (%ccl-initial-toplevel)))
          (trivial-main-thread:swap-main-thread
           (lambda ()
             (unwind-protect (trivial-main-thread::main-runner)
               (ccl:%set-toplevel previous)
               ;; STOP-MAIN-RUNNER from another thread already does this;
               ;; any other exit leaves the moved housekeeping thread.
               (let ((h trivial-main-thread::*housekeeping*))
                 (when (and h (not (eq h (bt:current-thread))) (bt:thread-alive-p h))
                   (ignore-errors (bt:destroy-thread h)))))))
          ;; SWAP-MAIN-THREAD returns once thread 0 took the interrupt; wait
          ;; for the runner so CALL-IN-MAIN-THREAD does not start another.
          (loop repeat 200
                until trivial-main-thread::*main-runner-running-p*
                do (sleep 0.05)
                finally (unless trivial-main-thread::*main-runner-running-p*
                          (error 'ui-error
                                 :message "trivial-main-thread's runner did not start on thread 0"))))))))

(defun %call-on-main-thread (function)
  "Run FUNCTION on thread 0 through trivial-main-thread, wait, and return its
values (at once when already on thread 0). The caller's event-protocol loop
specials are bound there."
  (let ((eb event-protocol:*event-backend*)
        (el event-protocol:*event-loop*))
    #+ccl (%ensure-ccl-runner)
    (trivial-main-thread:call-in-main-thread
     (lambda ()
       (let ((event-protocol:*event-backend* eb)
             (event-protocol:*event-loop* el))
         (funcall function)))
     :blocking t)))
