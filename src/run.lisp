(in-package #:ui-protocol)

;;; The run (brief: "Threading and the loop", "The reconciler" / Events).
;;;
;;; GIVEN: the UI-RUN class and its readers, the variables. STUBBED: every
;;; function.
;;;
;;; A run holds the program, the model, the backend, the reconciler's mirror,
;;; a thread-safe queue, the active subscriptions and the UI thread.
;;;
;;; (run-ui program &key backend on-main-thread) -> the final model.
;;;   BACKEND defaults to *UI-BACKEND*; none: UI-NO-BACKEND with USE-VALUE
;;;   (a backend). The calling thread is the UI thread (ON-MAIN-THREAD and
;;;   UI-NOT-MAIN-THREAD: backends that need thread 0; not exercised in U0).
;;;   Steps: BACKEND-START; UI-INIT and its command; the first mount (view,
;;;   reconcile, ops, BACKEND-COMMIT, post-commit commands, subscriptions);
;;;   BACKEND-RUN-LOOP until :quit, UI-STOP or ABORT-RUN. BACKEND-STOP runs on
;;;   every exit path (UNWIND-PROTECT), exactly once. Returns the model, or
;;;   NIL after ABORT-RUN.
;;; A batch (one step): run the queued UI-CALL thunks and messages in queue
;;; order; each message goes through UI-UPDATE (errors: UI-UPDATE-ERROR) and
;;; its command runs; if at least one message was processed: one UI-VIEW
;;; (errors: UI-VIEW-ERROR), RECONCILE, the ops, BACKEND-COMMIT, the
;;; post-commit commands (:effect, :focus), UI-SUBSCRIPTIONS and the diff.
;;; *UI* is bound to the run during all of it.
;;;
;;; (ui-send message &optional (run *ui*)) any thread: queue MESSAGE. Messages
;;;   sent from one thread are processed in the order sent.
;;; (ui-call function &key (run *ui*) wait) any thread: run FUNCTION on the
;;;   UI thread through BACKEND-CALL. On the UI thread itself it runs at once
;;;   and returns FUNCTION's values. Elsewhere, WAIT NIL returns NIL at once;
;;;   WAIT true blocks until FUNCTION ran, returns its values, and signals
;;;   again (ERROR C) in the calling thread a condition C that FUNCTION
;;;   signalled (the UI thread goes on).
;;; (ui-stop &optional (run *ui*)) any thread: end the run as :quit does.
;;; (ui-model &optional (run *ui*)) any thread: the current model, read
;;;   through UI-CALL with :WAIT T.
;;; (ui-handle run key-path) UI thread: the handle mounted at KEY-PATH, or NIL.
;;;
;;; (ui-dispatch run handle event &rest payload) -> the message queued, or NIL
;;; when the event is dropped. UI thread only (else UI-WRONG-THREAD,
;;; OPERATION UI-DISPATCH). Called by backends (and the headless UI-FIRE).
;;; - HANDLE 0 is the app: app events and shortcuts (commands.lisp).
;;; - Dropped: HANDLE not mounted (stale), the node's handler for EVENT is NIL,
;;;   or the node is disabled (its :ENABLED prop is NIL).
;;; - Message: (append (ensure-list handler) payload) when PAYLOAD is non-empty,
;;;   else HANDLER as it is. Payloads per event (what the backend passes):
;;;     :click none; :change the new value (a string; checkbox: a boolean);
;;;     :submit form: a field plist (keyword -> string, CANVAS:COERCE-FORM's
;;;       params), text-input / textarea: the string; :toggle open-p;
;;;     :select the tab key; :sort the sort string ("name" / "-name");
;;;     :page the page number; :activate the row INDEX of the :ROWS prop;
;;;     :choose a list of pathnames; :cancel none; :close none;
;;;     :resize width height; :focus focused-p; :drop a list of pathnames.
;;; - ALERT: (ui-dispatch run h :button label) queues the handler paired with
;;;   LABEL in its :BUTTONS, as it is (NIL or no such label: dropped).
;;; - Echo: before the message is queued, the reported value is recorded in
;;;   the mirror as the node's current prop value: :change -> :value
;;;   (checkbox: :checked), :toggle -> :open, :select -> :active.
;;; - :close on a WINDOW without :ON-CLOSE, when it is the only WINDOW root:
;;;   the run quits (as :quit) and UI-DISPATCH returns :QUIT.

(defvar *ui* nil
  "The current run: bound on the UI thread while a run works.")

(defclass ui-run ()
  ((program :initarg :program :reader ui-run-program)
   (backend :initarg :backend :reader ui-run-backend)
   (model :initarg :model :initform nil :accessor %run-model)
   (mirror :initform nil :accessor %run-mirror)
   (tree :initform nil :accessor %run-tree)
   (queue :initform nil :accessor %run-queue)
   (lock :initarg :lock :accessor %run-lock)
   (subscriptions :initform nil :accessor %run-subscriptions)
   (ui-thread :initarg :ui-thread :initform nil :accessor %run-ui-thread)
   (state :initform :new :accessor %run-state))
  (:documentation "One run of a program on a backend. Slots other than PROGRAM and
BACKEND are the implementation's to use or replace."))

(%defstub run-ui (program &key backend on-main-thread))
(%defstub ui-send (message &optional (run *ui*)))
(%defstub ui-call (function &key (run *ui*) wait))
(%defstub ui-stop (&optional (run *ui*)))
(%defstub ui-model (&optional (run *ui*)))
(%defstub ui-handle (run key-path))
(%defstub ui-dispatch (run handle event &rest payload))
