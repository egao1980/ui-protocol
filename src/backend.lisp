(in-package #:ui-protocol)

;;; Backend protocol (brief: "Backend protocol").
;;;
;;; GIVEN: the class, the variable and the generic functions. Implemented: the
;;; default methods (BACKEND-SUPPORTS-P -> NIL, BACKEND-CAPABILITIES -> NIL,
;;; BACKEND-SCHEDULE / BACKEND-CANCEL-SCHEDULED through event-protocol's
;;; SLEEP* / CANCEL on *EVENT-LOOP*).
;;;
;;; Rules:
;;; - Every op GF and service GF is called on the UI thread (the run checks
;;;   its own entry points and signals UI-WRONG-THREAD).
;;; - The ops: (backend-create b handle node props), (backend-set b handle prop
;;;   value node), (backend-insert b parent handle index), (backend-remove b
;;;   parent handle), (backend-destroy b handle) -- one call per op of the
;;;   reconciler's op list, in order -- then (backend-commit b). Parent 0 is
;;;   the app (roots).
;;; - A backend calls UI-DISPATCH only on the UI thread, never inside an op.
;;; - Reconcile is never re-entered; a nested modal loop runs from
;;;   BACKEND-CALL after BACKEND-COMMIT, and the run queues messages meanwhile.
;;; - A backend may coarsen ops, but each commit ends in the state the op log
;;;   describes.
;;; - An error inside an op or service GF is signalled as UI-BACKEND-ERROR
;;;   (OPERATION = the GF name, CAUSE = the error) with the restarts CONTINUE
;;;   (skip that op and go on) and ABORT-RUN.
;;; - BACKEND-SUPPORTS-P backend class-name: before ops reach the backend, a
;;;   node whose class (or the class of the ui node it stands for) is not
;;;   supported signals UI-UNSUPPORTED-NODE with the restarts USE-PLACEHOLDER
;;;   (the node becomes (text "<class name in lower case>[: <a11y label>]"),
;;;   e.g. "chart: Sales", keeping the node's key) and SKIP-NODE (the node and
;;;   its subtree are left out of the tree).
;;; - BACKEND-SCHEDULE backend seconds thunk -> token; THUNK runs on the UI
;;;   thread once, SECONDS later. BACKEND-CANCEL-SCHEDULED backend token.
;;; - BACKEND-SUBSCRIBE / BACKEND-UNSUBSCRIBE get :app-event and :shortcut
;;;   subscriptions only (EVERY goes through BACKEND-SCHEDULE).

(defclass ui-backend () ()
  (:documentation "Where a ui-protocol run shows its tree: a toolkit, a webview, a recorder."))

(defvar *ui-backend* nil
  "The backend RUN-UI uses when no :BACKEND is given.")

;;; lifecycle and threads
(defgeneric backend-start (backend run))
(defgeneric backend-run-loop (backend run))
(defgeneric backend-quit (backend))
(defgeneric backend-stop (backend))
(defgeneric backend-call (backend thunk))
(defgeneric backend-ui-thread-p (backend))
(defgeneric backend-requires-main-thread-p (backend))

;;; the five ops
(defgeneric backend-create (backend handle node props))
(defgeneric backend-set (backend handle prop value node))
(defgeneric backend-insert (backend parent handle index))
(defgeneric backend-remove (backend parent handle))
(defgeneric backend-destroy (backend handle))
(defgeneric backend-commit (backend))

;;; what the backend can do
(defgeneric backend-supports-p (backend class))
(defgeneric backend-capabilities (backend))

;;; services
(defgeneric backend-schedule (backend seconds thunk))
(defgeneric backend-cancel-scheduled (backend token))
(defgeneric backend-subscribe (backend subscription))
(defgeneric backend-unsubscribe (backend subscription))
(defgeneric backend-clipboard-read (backend))
(defgeneric backend-clipboard-write (backend text))
(defgeneric backend-focus (backend handle))

(defmethod backend-supports-p ((backend ui-backend) class)
  (declare (ignore class))
  nil)

(defmethod backend-capabilities ((backend ui-backend))
  nil)

(defmethod backend-requires-main-thread-p ((backend ui-backend))
  nil)

(defun %event-specials (operation)
  (unless (and event-protocol:*event-backend* event-protocol:*event-loop*)
    (error 'ui-error
           :message (format nil "~S needs EVENT-PROTOCOL:*EVENT-BACKEND* and *EVENT-LOOP* bound"
                            operation)))
  (values event-protocol:*event-backend* event-protocol:*event-loop*))

(defmethod backend-schedule ((backend ui-backend) seconds thunk)
  (multiple-value-bind (eb el) (%event-specials 'backend-schedule)
    ;; The timer fires on the event loop's thread; BACKEND-CALL brings THUNK
    ;; to the UI thread.
    (event-protocol:sleep* eb el seconds :callback (lambda () (backend-call backend thunk)))))

(defmethod backend-cancel-scheduled ((backend ui-backend) token)
  (multiple-value-bind (eb el) (%event-specials 'backend-cancel-scheduled)
    (declare (ignore el))
    (event-protocol:cancel eb token)))

;;; The engine-facing services (src/engine.lisp header): BACKEND-CLOCK, the
;;; time a timer message carries, and BACKEND-WAKE, the queue's hook.
(defgeneric backend-clock (backend)
  (:documentation "The backend's clock time in seconds: what a :TICK or EVERY message
carries. Default: real time (GET-INTERNAL-REAL-TIME in seconds). The headless
backend returns its virtual clock.")
  (:method (backend)
    (declare (ignore backend))
    (/ (get-internal-real-time) internal-time-units-per-second)))

(defgeneric backend-wake (backend run)
  (:documentation "Any thread, called after something was queued on RUN (UI-SEND,
UI-RUN-ENQUEUE-CALL): a toolkit backend asks its UI thread to call UI-RUN-STEP
soon (webview_dispatch, IupPostMessage). Default: nothing, for a loop that
blocks in UI-RUN-WAIT, which the queue wakes by itself. Never called with the
run's lock held.")
  (:method (backend run)
    (declare (ignore backend run))
    nil))
