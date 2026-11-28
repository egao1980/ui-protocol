(in-package #:stack-ui-headless)

;;; ui-protocol/headless (brief: "Testing / U0: headless").
;;;
;;; GIVEN: the HEADLESS-BACKEND class, its initargs and readers. STUBBED: its
;;; backend methods and every function.
;;;
;;; HEADLESS-BACKEND is a UI-BACKEND that applies ops to a Lisp tree of its
;;; own ("native state") and logs them, on the caller's thread, with a
;;; virtual clock that starts at 0. No display, same results on every OS.
;;; Initargs:
;;;   :refuse        class names BACKEND-SUPPORTS-P answers NIL for (all others T)
;;;   :fail-ops      op keywords among :create :set :insert :remove :destroy
;;;                  whose BACKEND-* method signals a SIMPLE-ERROR (and applies
;;;                  and logs nothing)
;;;   :capabilities  the BACKEND-CAPABILITIES plist; default
;;;                  (:tray t :multiple-windows t :native-alert t) (no :raw-html)
;;; Readers: HEADLESS-CLIPBOARD (setf-able; what BACKEND-CLIPBOARD-READ returns
;;; and BACKEND-CLIPBOARD-WRITE stores), HEADLESS-FOCUS (the handle of the last
;;; BACKEND-FOCUS, or NIL), HEADLESS-SUBSCRIPTIONS (the subscriptions currently
;;; subscribed through BACKEND-SUBSCRIBE, in subscription order),
;;; HEADLESS-STOP-COUNT (BACKEND-STOP calls).
;;; BACKEND-SCHEDULE runs on the virtual clock; BACKEND-CALL queues the thunk
;;; for the next batch; BACKEND-UI-THREAD-P is true on the run's UI thread;
;;; BACKEND-REQUIRES-MAIN-THREAD-P is NIL. BACKEND-RUN-LOOP (under RUN-UI)
;;; processes batches until the run ends, and between batches waits (without
;;; spinning) for UI-CALL / UI-SEND from other threads; the clock never moves
;;; by itself.
;;;
;;; (make-headless-ui program &key backend) -> a UI-RUN whose UI thread is the
;;;   calling thread. BACKEND defaults to a fresh HEADLESS-BACKEND. Runs
;;;   BACKEND-START, UI-INIT and its command, and the first mount (view,
;;;   reconcile, ops, commit, post-commit commands, subscriptions). It does
;;;   not process the queue: messages queued so far wait for UI-STEP.
;;; (ui-step run) -> the number of messages processed. One batch (run.lisp);
;;;   0 when the queue held no message: then no view and no ops.
;;; (ui-fire run key-path event &rest payload) -> what UI-DISPATCH returns.
;;;   KEY-PATH NIL is the app (handle 0); a path with no mounted node signals
;;;   UI-ERROR. Like a native control, the native state takes the reported
;;;   value first (:change -> :value, checkbox :checked; :toggle -> :open;
;;;   :select -> :active), then UI-DISPATCH runs. With no PAYLOAD, :submit
;;;   computes it: on a FORM the field plist of its input descendants in tree
;;;   order, (intern (string-upcase name) :keyword) -> the current :value
;;;   ("" for NIL); a checkbox only when checked, with its :value; on a
;;;   TEXT-INPUT or TEXTAREA its current :value. "Current" is the native state.
;;;   Does not process the queue (UI-STEP does).
;;; (ui-ops run &key clear) -> a fresh list of the ops applied since the run
;;;   started or the last :CLEAR T (which empties the log after reading),
;;;   in the reconciler's format.
;;; (ui-snapshot run) -> the native state: a list of root snapshots
;;;   (class key props children), KEY the effective key, PROPS the props as
;;;   applied (echoed values included), CHILDREN snapshots in order.
;;; (ui-advance run seconds): moves the clock forward by SECONDS. Each
;;;   scheduled thunk due by then runs in due-time order (ties: scheduling
;;;   order) with the clock set to its due time, and a UI-STEP follows each
;;;   one; the clock ends at the old time + SECONDS.
;;; (ui-quit-p run) -> true once the run has quit (:quit, UI-STOP, the last
;;;   window closed).
;;; UI-STEP, UI-FIRE, UI-ADVANCE and UI-SNAPSHOT are UI-thread operations:
;;; called from another thread they signal STACK-UI:UI-WRONG-THREAD.

(defclass headless-backend (stack-ui:ui-backend)
  ((refuse :initarg :refuse :initform nil)
   (fail-ops :initarg :fail-ops :initform nil)
   (capabilities :initarg :capabilities
                 :initform (list :tray t :multiple-windows t :native-alert t))
   (clipboard :initarg :clipboard :initform nil :accessor headless-clipboard)
   (focus :initform nil :accessor headless-focus)
   (subscriptions :initform nil :accessor headless-subscriptions)
   (stop-count :initform 0 :accessor headless-stop-count))
  (:documentation "A backend that records ops on a Lisp tree, with a virtual clock."))

(defmacro %defstub (name lambda-list)
  `(defun ,name ,lambda-list
     (declare (ignore ,@(stack-ui::%lambda-list-variables lambda-list)))
     (stack-ui::%todo ',name)))

(%defstub make-headless-ui (program &key backend))
(%defstub ui-step (run))
(%defstub ui-fire (run key-path event &rest payload))
(%defstub ui-ops (run &key clear))
(%defstub ui-snapshot (run))
(%defstub ui-advance (run seconds))
(%defstub ui-quit-p (run))
