(in-package #:ui-protocol)

;;; The run engine, backend-facing (ui-protocol#3; brief: "Backend protocol",
;;; "Threading and the loop").
;;;
;;; A backend implements the BACKEND-* generic functions; the protocol owns the
;;; run: the queue, UI-UPDATE / UI-VIEW, the reconciler, the ops, commands and
;;; subscriptions. These functions are what a backend (or a test driver such
;;; as ui-protocol/headless) calls to drive it. Names marked "UI thread"
;;; signal UI-WRONG-THREAD elsewhere.
;;;
;;; (make-ui-run program backend &key name agent-access) -> a UI-RUN in state
;;;   :NEW whose UI thread is the calling thread. RUN-UI makes its own; a
;;;   driver that does not block in BACKEND-RUN-LOOP (headless
;;;   MAKE-HEADLESS-UI) makes one with this. NAME and AGENT-ACCESS as for
;;;   RUN-UI (src/run.lisp): the name is fixed, and checked against the live
;;;   runs, here; (ui-run-name run) and (ui-run-agent-access run) read them.
;;; (ui-run-start run) -> RUN. UI thread. BACKEND-START, UI-INIT and its
;;;   command, the first mount (view, reconcile, ops, BACKEND-COMMIT,
;;;   post-commit commands, subscriptions). Does not process the queue.
;;; (ui-run-step run &optional (operation 'ui-run-step)) -> the number of
;;;   messages processed. UI thread (OPERATION names the caller in
;;;   UI-WRONG-THREAD). One batch: the queued calls and messages in order,
;;;   then, if a message was processed, one view, reconcile, ops and commit.
;;;   0 and nothing else once the run has ended.
;;; (ui-run-wait run &optional timeout) -> true when something is queued or
;;;   the run has ended, NIL after TIMEOUT seconds (NIL: no limit). UI thread,
;;;   between batches. A Lisp-thread loop is
;;;     (loop while (ui-run-live-p run) do (ui-run-step run) (ui-run-wait run))
;;; (ui-run-enqueue-call run thunk) any thread: queue THUNK for RUN's next
;;;   batch (it runs on the UI thread, in queue order with messages). A
;;;   backend whose BACKEND-CALL has no toolkit hop uses it.
;;; (ui-run-live-p run) -> true while RUN is :RUNNING.
;;; (ui-run-state run) -> :NEW, :RUNNING, :DONE (quit) or :ABORTED.
;;; (ui-run-ui-thread run) -> the run's UI thread.
;;; (check-ui-thread run operation) -> NIL, or UI-WRONG-THREAD (OPERATION,
;;;   THREAD the caller, EXPECTED the UI thread); UI-ERROR when RUN is not a
;;;   UI-RUN.
;;; (ui-handle-key run handle) -> the effective key of the node mounted at
;;;   HANDLE, or NIL. UI thread. The inverse step of UI-HANDLE.
;;; Backend generic functions the engine calls (src/backend.lisp):
;;;   (backend-clock backend) -> seconds, the time a :TICK or EVERY message
;;;   carries. (backend-wake backend run), any thread, after every enqueue:
;;;   a toolkit loop schedules UI-RUN-STEP on its UI thread.
;;; Ending a run: :QUIT and UI-STOP remove and destroy the roots, commit and
;;; call BACKEND-QUIT; ABORT-RUN ends the run and calls BACKEND-QUIT too, so
;;; a toolkit loop exits either way. RUN-UI calls BACKEND-STOP once on every
;;; exit path.

;;; Slice UD (0.4.0): MAKE-UI-RUN also takes :COMMIT-HISTORY, :AWAY-TIMEOUT,
;;; :OFFLINE-RULES and :EVENT-RULES, as RUN-UI does (src/run.lisp header), with
;;; the same checks, in the calling thread. A driver or backend that plays
;;; views calls the view functions of src/views.lisp on the UI thread
;;; (UI-ATTACH-VIEW, UI-VIEW-AWAY, UI-VIEW-BACK, UI-DETACH-VIEW, UI-DELIVER,
;;; UI-RESYNC) and hears of every link transition through
;;; (backend-view-link backend run view link), whose default method does
;;; nothing. (ui-run-commit run), any thread, is already the new number when
;;; BACKEND-COMMIT is called, so a backend may call UI-RESYNC there to send
;;; the commit to its views. The away timeout runs through BACKEND-SCHEDULE,
;;; on the backend's clock. A run nobody attaches a view to, and a backend
;;; that knows nothing of views, work as in 0.3.0.
;;;
;;; Slice UR (0.5.0): MAKE-UI-RUN also takes :STALE-RULES, as RUN-UI does. A
;;; backend that plays views gives each its principal (UI-ATTACH-VIEW's
;;; :PRINCIPAL), marks an event that waited in an outbox with :QUEUED T, and
;;; may send :SAW with it; it reads why an event was refused with UI-EXPLAIN.
;;; The run's fact base (UI-FACTS, UI-QUERY) is read on the UI thread.

;;; Slice UV (0.7.0): MAKE-UI-RUN also takes :VIEW-CLASS, :AUDIENCE-RULES and
;;; :VIEW-ACCESS, as RUN-UI does. UI-HANDLE-KEY answers for a handle of any
;;; mirror of the run. A backend that serves views itself attaches each with
;;; a transport (UI-ATTACH-VIEW's :TRANSPORT, src/transport.lisp) and is
;;; pushed their frames; one that knows nothing of transports, mirrors or
;;; audiences works as in 0.6.0: no backend generic function was added or
;;; changed. A backend that asks for its views' frames in BACKEND-COMMIT, as
;;; 0.4.0 allows, asks with (ui-resync run commit :view id), and hears the end
;;; of the run as a :DETACHED link: while BACKEND-VIEW-LINK is on the stack
;;; for that, the same call answers the view's (:end OPS N) frame.

;;; Slice UT (0.9.0): MAKE-UI-RUN also takes :DEBUGGER and :ACT-HISTORY, as
;;; RUN-UI does (src/run.lisp, src/agent.lisp). No backend generic function was
;;; added or changed.

;;; 0.20.0: UI-NODE-NAME, the name agents are told, joined by :MERGE and all, for a
;;; backend with an accessibility tree of its own (#100); UI-BACKEND-WARN, for one that
;;; is in trouble and goes on (#103).

(defun make-ui-run (program backend &key name (agent-access :read)
                                      (commit-history 32) away-timeout offline-rules
                                      (event-rules (ui-event-rules)) stale-rules
                                      restoration view-rules
                                      (choose-rules (ui-choose-rules))
                                      (view-class :full)
                                      (audience-rules (ui-audience-rules))
                                      (view-access :act)
                                      debugger (act-history 32))
  (check-type backend ui-backend)
  (%make-run program backend :name name :agent-access agent-access
                             :view-options (%view-options :commit-history commit-history
                                                          :away-timeout away-timeout
                                                          :offline-rules offline-rules
                                                          :event-rules event-rules
                                                          :stale-rules stale-rules
                                                          :restoration restoration
                                                          :view-rules view-rules
                                                          :choose-rules choose-rules
                                                          :view-class view-class
                                                          :audience-rules audience-rules
                                                          :view-access view-access
                                                          :debugger debugger
                                                          :act-history act-history)))

(defun ui-run-start (run)
  (check-ui-thread run 'ui-run-start)
  (%run-start run))

(defun ui-run-step (run &optional (operation 'ui-run-step))
  (%run-step run operation))

(defun ui-run-wait (run &optional timeout)
  (check-ui-thread run 'ui-run-wait)
  (check-type timeout (or null (real 0)))
  (if (null timeout)
      (progn (%run-wait run) t)
      (let ((deadline (+ (get-internal-real-time)
                         (round (* timeout internal-time-units-per-second)))))
        (bt:with-lock-held ((%run-lock run))
          (loop
            (when (or (%run-queue run) (not (%run-live-p run)))
              (return t))
            (let ((left (/ (- deadline (get-internal-real-time))
                           internal-time-units-per-second)))
              (when (<= left 0)
                (return nil))
              (bt:condition-wait (%run-cv run) (%run-lock run) :timeout left)))))))

(defun ui-run-enqueue-call (run thunk)
  (%check-run run 'ui-run-enqueue-call)
  (check-type thunk function)
  (%enqueue run (list :call thunk))
  nil)

(defun ui-run-live-p (run)
  (%check-run run 'ui-run-live-p)
  (%run-live-p run))

(defun ui-run-state (run)
  (%check-run run 'ui-run-state)
  (%run-state-told run))

(defun ui-run-ui-thread (run)
  (%check-run run 'ui-run-ui-thread)
  (%run-ui-thread run))

(defun check-ui-thread (run operation)
  (%check-ui-thread run operation)
  nil)

(defun ui-handle-key (run handle)
  (check-ui-thread run 'ui-handle-key)
  ;; slice UV: a handle of any mirror of the run
  (%mirror-handle-key (%handle-mirror run handle) handle))

(defun ui-node-secrecy (run handle)
  "UI thread. Is the node mounted at HANDLE in RUN secret, for a backend that has to
mask it? :OWN, it is marked :A11Y (:SECRET T) itself; :INSIDE, a node above it is;
NIL, neither, or HANDLE is 0. A handle that is not mounted answers :INSIDE."
  (check-ui-thread run 'ui-node-secrecy)
  (if (eql handle 0)
      nil
      (let* ((mirror (%handle-mirror run handle))
             (mnode (%mirror-node mirror handle)))
        (if mnode (%secrecy mirror mnode) :inside))))

(defun ui-told-prop (run handle prop value)
  "UI thread. VALUE, of PROP of the node mounted at HANDLE in RUN, as an agent is told
it in UI-TREE and UI-NODE-PROPS: VALUE, or :REDACTED. The :BUTTONS of an alert that
is marked itself are (label . T or NIL): its labels are public, the messages of its
buttons are not. For BACKEND-CAPTURE, whose picture an agent reads."
  (let ((secrecy (ui-node-secrecy run handle)))
    (if secrecy
        (%told secrecy
               (let ((mnode (%mirror-node (%handle-mirror run handle) handle)))
                 (and mnode (mnode-node mnode)))
               prop value)
        value)))

(defun ui-node-name (run handle &key (mark "<redacted>"))
  "UI thread. The name of the node mounted at HANDLE in RUN as UI-TREE has it, for a
backend with an accessibility tree of its own: a string; :REDACTED for a secret node
with no public name; or NIL (none, or HANDLE is 0 or not mounted). A node marked
:A11Y (:MERGE T) that has no name of its own gets those of the nodes below it that
are not :HIDDEN, joined by a space, and MARK (a string) stands there for a secret
one, once for all that is below it. That the node itself is hidden is not said."
  (check-type mark string)
  (check-ui-thread run 'ui-node-name)
  (let* ((mirror (%handle-mirror run handle))
         (mnode (and mirror (not (eql handle 0)) (%mirror-node mirror handle))))
    (and mnode (%agent-name mirror mnode (%secrecy mirror mnode) mark))))

;;; ---- trouble a backend goes on after (0.20.0, ui-protocol#103) ----

(defun %warn-of-trouble (condition)
  "UI thread, in a batch: WARN of CONDITION. A STREAM-ERROR stops nothing (the text
could not be written, say to a closed stream); any other error of a program's handler
goes on its way."
  (handler-case (warn condition)
    (stream-error () nil)))

(defun ui-backend-warn (run operation &key cause message)
  "Any thread. RUN's backend had trouble in OPERATION (a symbol) and goes on without
what it lost: the program is told with WARN of a UI-BACKEND-WARNING, on the UI thread
in RUN's next batch, so never inside the backend's own work. There a handler around
RUN-UI (or around the step of a driver) may do what it likes: MUFFLE-WARNING, UI-SEND,
UI-STOP, the restart ABORT-RUN. Unhandled it is a text on *ERROR-OUTPUT*.
CAUSE is a condition or NIL. MESSAGE is NIL or a fixed text that says what was lost:
never one with a value, a name or a typed text of the tree in it, and never the text
of CAUSE. Every call warns, so a backend that fails on each frame calls it once.
-> true, or NIL when RUN is not live and nobody is told."
  (check-type operation (and symbol (not null)))
  (check-type cause (or null condition))
  (check-type message (or null string))
  (%check-run run 'ui-backend-warn)
  (when (%run-live-p run)
    (let ((condition (make-condition 'ui-backend-warning
                                     :backend (ui-run-backend run) :operation operation
                                     :cause cause :message message)))
      (ui-run-enqueue-call run (lambda () (%warn-of-trouble condition))))
    t))

;;; ---- a run whose UI thread has ended (0.21.0, ui-protocol#17) ----
;;; (ui-run-state run) -> also :THREAD-ENDED: the run is live (UI-RUN-LIVE-P, UI-RUNS,
;;;   FIND-UI-RUN) and nobody drives it. UI-RUNS says so too.
;;; Whatever waits for the UI thread (UI-CALL with :WAIT T and all that goes through it:
;;;   UI-TREE, UI-FIND, UI-ACT, UI-MODEL, UI-WAIT-FOR, ...) signals UI-DEAD-THREAD, at once
;;;   or within half a second of the thread's end; restart ADOPT-RUN.
;;; (ui-adopt-run run) any thread -> RUN, whose UI thread is now the calling thread, when
;;;   its own has ended and BACKEND-ADOPTABLE-P; else UI-ERROR. What is queued waits for the
;;;   next batch. A no-op on the UI thread.
;;; (ui-stop run) ends such a run on the calling thread: as :quit does (:DONE) where the
;;;   backend can be adopted, else as :ABORTED with no call of the backend.
