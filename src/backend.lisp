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
;;; - Agent access (at the end of this file): BACKEND-PERFORM, BACKEND-WAIT
;;;   and BACKEND-CAPTURE, with default methods for the first two.

;;; Slice UL (0.6.0) adds BACKEND-VIEW-RESTORATION, with a default method
;;; that does nothing: a backend written for 0.5.0 needs no change. A
;;; COLLECTION is a STACK to a backend that does not know it; one that does
;;; places rows by index and reports :range.

;;; - Views (slice UD, 0.4.0): BACKEND-VIEW-LINK backend run view link, on the
;;;   UI thread after each transition of a view's link, with the new link
;;;   (:connected for attach and back, :away, :detached). It has a default
;;;   method that does nothing: a backend written for 0.3.0 needs no change.
;;;   A backend that carries views calls UI-DELIVER for their events and
;;;   UI-RESYNC for what they need (src/views.lisp), on the UI thread; the
;;;   run's commit number is already the new one in BACKEND-COMMIT.
;;; - Secrets (0.14.0): the ops give the backend's own display every value, so
;;;   the backend masks them. (UI-NODE-SECRECY run handle), on the UI thread,
;;;   inside an op too, answers :OWN, :INSIDE or NIL. A node below a mark is
;;;   as secret as the marked one and has no mark of its own, so do not read
;;;   :A11Y. No op tells the nodes below: a :SET of :A11Y on a container, and
;;;   the :INSERT of a node that was mounted elsewhere, concern every node
;;;   below. Ask again for those at BACKEND-COMMIT, or whenever you draw.
;;;   On a person's own screen marks stand for the text; what BACKEND-CAPTURE
;;;   returns is read by agents, so it hides what UI-TREE hides: names,
;;;   options and the length too (UI-TOLD-PROP run handle prop value).
;;; - Charts (0.27.0, #117): :CHARTS in BACKEND-CAPABILITIES lists what the backend draws
;;;   of :HORIZONTAL-BARS, :VALUE-LABELS and :VALUE-LINES (the words of
;;;   CANVAS:CHART-BACKEND-CAPABILITIES). A chart that needs another one is a
;;;   UI-UNSUPPORTED-NODE; UI-ERROR-FEATURES names what is missing.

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

(defgeneric backend-adoptable-p (backend)
  (:documentation "0.21.0 (ui-protocol#17). Any thread: can another thread go on as the UI
thread of BACKEND's run when the first one has ended (UI-ADOPT-RUN)? True only of a
backend that holds nothing of its thread and whose BACKEND-CALL is
UI-RUN-ENQUEUE-CALL. Default: NIL, as a toolkit's windows belong to their thread.")
  (:method ((backend ui-backend)) nil))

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

;;; Views (slice UD; src/views.lisp): the one backend GF of the slice.

(defgeneric backend-view-link (backend run view link)
  (:documentation "UI thread, after each transition of a view of RUN: VIEW (its
id) now has LINK, :CONNECTED (attached, or back), :AWAY or :DETACHED (closed on
purpose, or given up on after the run's :AWAY-TIMEOUT: a backend hears of a
timeout this way). Not called for a transition that changes nothing. Default:
nothing, so a backend that knows nothing of views needs no method.")
  (:method (backend run view link)
    (declare (ignore backend run view link))
    nil))

(defgeneric backend-view-restoration (backend run view record)
  (:documentation "Slice UL (0.6.0). UI thread: RECORD is the restoration record
of VIEW (a view id of RUN, or :DISPLAY for the backend's own display): a fresh
alist (key-path . state), STATE a plist of what the view held apart from the
model (a scroll offset, a caret, an open panel). The backend restores what it
can; the run promises nothing about an entry. Called only with a record that
is not empty: after a view attaches (a new id that has a record, after its
BACKEND-VIEW-LINK; a live id that attaches again), after a view comes back
(:AWAY to :CONNECTED, after its BACKEND-VIEW-LINK), after a hand-off (for the
view that received), and for :DISPLAY once, after the first mount. Default:
nothing, so a backend written for 0.5.0 needs no method.")
  (:method (backend run view record)
    (declare (ignore backend run view record))
    nil))

;;; Agent access (slice UA; src/agent.lisp): what UI-ACT, UI-WAIT-FOR and
;;; UI-CAPTURE ask of a backend. All three are called on the UI thread.

;; *UI* is defined in src/run.lisp, which comes after this file.
(declaim (special *ui*))

(defgeneric backend-perform (backend handle action payload)
  (:documentation "UI thread, *UI* bound to the run: do what a user would do to the
node mounted at HANDLE. ACTION is one of UI-ACT's actions, PAYLOAD a list (NIL,
or the one value). The default method (on UI-BACKEND): :FOCUS calls
(BACKEND-FOCUS BACKEND HANDLE); :DISMISS calls (UI-DISPATCH *UI* HANDLE :BUTTON
LABEL); every other action calls (APPLY #'UI-DISPATCH *UI* HANDLE ACTION
PAYLOAD), which records the echo. It returns what that call returned. A backend
specializes it where native state must follow first, then calls the next
method.

0.17.0: a backend with BACKEND-TEXT-SELECTION does these two itself, on the text
its field shows NOW, which may be newer than what the agent read:
- :SELECT-TEXT (ANCHOR CARET): select that. It sends no event. The run has checked
  that both are in the text; a caret that cannot stand there goes to the nearest
  place where it can.
- :INSERT-TEXT (STRING): put STRING in place of the selection, at the caret when
  there is none, and the caret behind it, as if it had been pasted. It is one step
  for the field's own undo and one (UI-DISPATCH *UI* HANDLE :CHANGE TEXT) with the
  whole new text, also when that is the text there was.
The default method signals a UI-ERROR for them.

0.28.0 (ui-protocol#118): a field may show text of the person that was not reported yet.
The method reports it first, as the person's, and does its part only when the run took it:
  (when (or (equal known shown) (ui-dispatch-display *ui* handle :change shown))
    (ui-dispatch *ui* handle :change new))
After NIL it puts back what the program has, and the agent's action is refused.")
  (:method ((backend ui-backend) handle action payload)
    (case action
      (:focus (backend-focus backend handle))
      (:dismiss (ui-dispatch *ui* handle :button (first payload)))
      ((:select-text :insert-text)
       (error 'ui-error
              :message (format nil "~S reports a text selection and has no method for ~S"
                               backend action)))
      (t (apply #'ui-dispatch *ui* handle action payload)))))

(defgeneric backend-text-selection (backend handle)
  (:documentation "UI thread, 0.17.0: where the caret of the text-input or textarea
mounted at HANDLE is on the backend's own display -> (values text anchor caret), or
NIL when the backend does not know (the default). TEXT is the string the field
shows, \"\" when it is empty; ANCHOR and CARET are indices into it, in Lisp
characters (CHAR TEXT I is the one behind index I), not UTF-16 units, bytes or
what a user calls a character. The selection is the text between them; they are
equal when nothing is selected. Never a guess: NIL for a place that is not known.

It is called only when BACKEND-CAPABILITIES has :TEXT-SELECTION true. With it an
agent reads :CARET and :SELECTION and may do :SELECT-TEXT and :INSERT-TEXT
(BACKEND-PERFORM). It answers for a secret field too: the run tells nobody.")
  (:method ((backend ui-backend) handle)
    (declare (ignore handle))
    nil))

(defgeneric backend-wait (backend run seconds)
  (:documentation "UI thread, between batches: let up to SECONDS pass on the
backend's clock (BACKEND-CLOCK), returning early (true) when something is
queued for RUN; NIL when the time passed. Default: (UI-RUN-WAIT RUN SECONDS),
real time. The headless backend moves its virtual clock instead.")
  (:method ((backend ui-backend) run seconds)
    (ui-run-wait run seconds)))

(defgeneric backend-capture (backend handle)
  (:documentation "UI thread: a capture of the node mounted at HANDLE, for a
backend whose BACKEND-CAPABILITIES has :CAPTURE. What the method returns is
what that capability names: T or :IMAGE, an image-protocol image; :TEXT, a list
of strings, one per row. With :CAPTURE NIL it is not called: UI-CAPTURE signals
UI-NOT-ACTIONABLE with the reason :unsupported. UI-CAPTURE returns the capture
as it is. No default method."))
