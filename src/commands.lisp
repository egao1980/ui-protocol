(in-package #:ui-protocol)

;;; Program GFs, commands and subscriptions (brief: "The model").
;;;
;;; GIVEN: the generic functions. Implemented: their default methods and every
;;; constructor.
;;;
;;; ---- Program ----
;;; (ui-init program) -> (values model command); default (values nil nil).
;;; (ui-update program model message) -> (values model command); default
;;;   (values model nil).
;;; (ui-view program model) -> a WINDOW, a TRAY, or a list of them (the
;;;   roots); no default (a program without a method: NO-APPLICABLE-METHOD,
;;;   wrapped like any other view failure in UI-VIEW-ERROR).
;;; (ui-subscriptions program model) -> a list of subscriptions; default NIL.
;;; UI-VIEW and UI-SUBSCRIPTIONS run once after each batch of messages.
;;;
;;; ---- Commands: values; the constructors return these lists ----
;;; :quit
;;; (tick seconds &key (message :tick))      -> (:tick seconds :message message)
;;;     SECONDS a non-negative real, else TYPE-ERROR.
;;; (batch &rest commands)                    -> (:batch . commands-without-nils)
;;; (task function &key message error-message)
;;;     -> (:task function [:message m] [:error-message e]): a key is present
;;;        only when its value is non-NIL, so (task f) is (:task f), the shape
;;;        tui-protocol's TASK has. FUNCTION a function, else TYPE-ERROR.
;;; (effect function)                         -> (:effect function)
;;; (focus key-path)                          -> (:focus key-path)
;;; (clipboard-write text)                    -> (:clipboard-write text)
;;; (clipboard-read handler)                  -> (:clipboard-read handler)
;;; A command is NIL (nothing), :QUIT, or one of these lists, also written
;;; literally (a NIL inside a literal :BATCH is skipped). Anything else is
;;; signalled as a TYPE-ERROR when the run executes it.
;;;
;;; ---- Executing commands (on the UI thread, in the order returned) ----
;;; :quit            ends the run: no further message of the queue is processed,
;;;                  every root is removed and destroyed (ops (:remove 0 h)
;;;                  (:destroy h), roots in order), the backend commits and
;;;                  BACKEND-QUIT is called. RUN-UI returns the model.
;;; :tick            BACKEND-SCHEDULE seconds; when it fires, the message
;;;                  (append (ensure-list message) (list clock-time)) is queued.
;;; :batch           each command in order.
;;; :task            FUNCTION runs off the UI thread: through
;;;                  EVENT-PROTOCOL:SUBMIT when EVENT-PROTOCOL:*EVENT-BACKEND* and
;;;                  *EVENT-LOOP* are bound, else on a fresh thread. Its result
;;;                  comes back through UI-CALL: a non-NIL result R is queued as
;;;                  (append (ensure-list message) (list R)) when MESSAGE, else
;;;                  as R; NIL queues nothing. A condition C is queued as
;;;                  (append (ensure-list error-message) (list C)) when
;;;                  ERROR-MESSAGE, else signalled again (ERROR C) on the UI
;;;                  thread.
;;; :effect          FUNCTION (no arguments) runs on the UI thread after the
;;;                  current reconcile and commit, with *UI* and *UI-BACKEND*
;;;                  bound to the run and its backend; a non-NIL result is queued
;;;                  as a message.
;;; :focus           after the commit, BACKEND-FOCUS with the handle at KEY-PATH
;;;                  (no node there: nothing).
;;; :clipboard-write BACKEND-CLIPBOARD-WRITE text.
;;; :clipboard-read  queues (append (ensure-list handler) (list text)), TEXT
;;;                  from BACKEND-CLIPBOARD-READ (a string or NIL).
;;; Messages queued while a batch is processed belong to the same batch.
;;;
;;; ---- Subscriptions: values ----
;;; (every seconds message)       -> (:every seconds message); SECONDS a positive
;;;     real, else TYPE-ERROR. Delivers (append (ensure-list message)
;;;     (list clock-time)) every SECONDS, through BACKEND-SCHEDULE.
;;; (app-event kind message)      -> (:app-event kind message); KIND one of
;;;     :appearance :scale :activate :deactivate :reopen :open-files, else
;;;     TYPE-ERROR. Through BACKEND-SUBSCRIBE.
;;; (shortcut chord message)      -> (:shortcut canonical-chord message); CHORD
;;;     canonicalised by CANVAS:KEY-CHORD (an invalid chord signals
;;;     CANVAS:CANVAS-ERROR). Through BACKEND-SUBSCRIBE.
;;; After each batch (and after the first mount) the run calls
;;; UI-SUBSCRIPTIONS and diffs the list against the active one with EQUAL:
;;; subscriptions gone are stopped first (old order: BACKEND-CANCEL-SCHEDULED
;;; or BACKEND-UNSUBSCRIBE), then new ones started (new order). An unchanged
;;; subscription keeps running (an EVERY keeps its phase). Anything else in
;;; the list -> TYPE-ERROR.
;;; Delivery of app events and shortcuts: the backend calls
;;; (ui-dispatch run 0 kind &rest payload) for an app event (handle 0 is the
;;; app) and every active (:app-event KIND m) gets (append (ensure-list m)
;;; payload); (ui-dispatch run 0 :shortcut chord) delivers m of every active
;;; (:shortcut CHORD m) as it is.

;;; Slice UD (0.4.0):
;;; (view-event message)          -> (:view-event message). For each transition
;;;     of a view's link from then on (src/views.lisp) the run queues
;;;     (append (ensure-list message) (list kind view class)) as an ordinary
;;;     message: KIND :attach, :away, :back or :detach, VIEW the view's id,
;;;     CLASS its class. A transition that changes nothing is silent. The
;;;     subscription is the run's own: no backend call starts or stops it.
;;; *UI-EVENT-VIEW* is NIL while UI-UPDATE handles such a report, and the
;;; cancel form of a pending request, (append (ensure-list handler)
;;; '(:cancelled :detached)), queued when the last view is given up on.

(defgeneric ui-init (program)
  (:documentation "-> (values model command)."))

(defgeneric ui-update (program model message)
  (:documentation "-> (values model command)."))

(defgeneric ui-view (program model)
  (:documentation "-> a WINDOW, a TRAY or a list of them. Pure."))

;;; Slice UV (0.7.0): a tree per view class. UI-VIEW keeps its two arguments;
;;; the class is the third argument of UI-VIEW-AS, and a program lists the
;;; classes it has a tree of its own for.

(defgeneric ui-view-classes (program)
  (:documentation "-> the view classes (symbols) PROGRAM has a tree of its own
for, each a class UI-VIEW-AS has a method for. A view of a listed class that is
not the run's own is shown the mirror of its class. Default: none. Asked when
a view attaches.")
  (:method (program)
    (declare (ignore program))
    '()))

(defgeneric ui-view-as (program model class)
  (:documentation "-> the roots PROGRAM shows a view of CLASS (a symbol), as
UI-VIEW returns them. Pure. The default method is (ui-view PROGRAM MODEL),
whatever the class; a program specializes on the class with an EQL
specializer. The run calls it once per mirror after a batch, its own class
first.")
  (:method (program model class)
    (declare (ignore class))
    (ui-view program model)))

(defgeneric ui-subscriptions (program model)
  (:documentation "-> a list of subscriptions. Pure."))

(defmethod ui-init (program)
  (declare (ignore program))
  (values nil nil))

(defmethod ui-update (program model message)
  (declare (ignore program message))
  (values model nil))

(defmethod ui-subscriptions (program model)
  (declare (ignore program model))
  nil)

;;; ---- Command constructors ----

(defun tick (seconds &key (message :tick))
  (check-type seconds (real 0))
  (list :tick seconds :message message))

(defun batch (&rest commands)
  (cons :batch (remove nil commands)))

(defun task (function &key message error-message)
  (check-type function function)
  (append (list :task function)
          (when message (list :message message))
          (when error-message (list :error-message error-message))))

(defun effect (function)
  (list :effect function))

(defun focus (key-path)
  (list :focus key-path))

(defun clipboard-write (text)
  (list :clipboard-write text))

(defun clipboard-read (handler)
  (list :clipboard-read handler))

;;; ---- Subscription constructors ----

(defparameter +app-event-kinds+
  '(:appearance :scale :activate :deactivate :reopen :open-files))

(defun every (seconds message)
  (check-type seconds (real (0)))
  (list :every seconds message))

(defun app-event (kind message)
  (unless (member kind +app-event-kinds+)
    (error 'type-error :datum kind :expected-type (cons 'member +app-event-kinds+)))
  (list :app-event kind message))

(defun shortcut (chord message)
  (list :shortcut (canvas:key-chord chord) message))

(defun view-event (message)
  (list :view-event message))

;;; Slice UL (0.6.0):
;;; (hand-off from to)            -> (:hand-off from to). When the command
;;;     runs: UI-HAND-OFF (src/views.lisp): TO's restoration record becomes
;;;     FROM's entries laid over TO's own, and the backend is told.
;;; (set-fact name value)         -> (:fact name value). The program sets its
;;;     fact (:fact NAME VALUE) in the run's fact base; NIL retracts it. One
;;;     value per name. NAME and VALUE are logic-protocol constants, else the
;;;     command is a TYPE-ERROR. A SET-FACT of an update belongs to its
;;;     batch: the batch's commit decides its chooses with the fact.
;;; (view-fact name message)      -> (:view-fact name message), a
;;;     subscription. Each time a view's fact NAME changes (UI-SET-VIEW-FACT)
;;;     the run queues (append (ensure-list message) (list view value)) as its
;;;     own message; VALUE is NIL for a retraction. Like VIEW-EVENT it is the
;;;     run's own: no backend call starts or stops it.

(defun hand-off (from to)
  (list :hand-off from to))

(defun set-fact (name value)
  (list :fact name value))

(defun view-fact (name message)
  (list :view-fact name message))
