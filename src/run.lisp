(in-package #:ui-protocol)

;;; The run (brief: "Threading and the loop", "The reconciler" / Events).
;;;
;;; GIVEN: the UI-RUN class and its readers, the variables. Implemented: every
;;; function.
;;;
;;; A run holds the program, the model, the backend, the reconciler's mirror,
;;; a thread-safe queue, the active subscriptions and the UI thread.
;;;
;;; (run-ui program &key backend on-main-thread name agent-access) -> the
;;;   final model. NAME (a string; default: the program's class name
;;;   downcased, -, the smallest N >= 1 no live run has) and AGENT-ACCESS
;;;   (:none, :read (the default), :act or a policy-protocol policy; else a
;;;   TYPE-ERROR) are the run's for agent access (src/agent.lisp). A NAME a
;;;   live run has: UI-ERROR with the restart USE-VALUE (another name). Both
;;;   are checked in the calling thread.
;;;   BACKEND defaults to *UI-BACKEND*; none: UI-NO-BACKEND with USE-VALUE
;;;   (a backend). The calling thread is the UI thread, except off thread 0
;;;   (UI-MAIN-THREAD-P false) when ON-MAIN-THREAD is true or the backend's
;;;   BACKEND-REQUIRES-MAIN-THREAD-P is: ON-MAIN-THREAD true submits the run
;;;   to thread 0 (src/threads.lisp) and returns its model; otherwise
;;;   UI-NOT-MAIN-THREAD (OPERATION RUN-UI, EXPECTED thread 0) is signalled
;;;   with the restart RUN-ON-MAIN-THREAD, which does the same.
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
;;;     :resize width height; :focus focused-p; :drop a list of pathnames (on a WINDOW), or
;;;     payload position key (on another node; the source is *UI-DROP-SOURCE*);
;;;     :drop-text the text dropped on a WINDOW, at most +UI-DROPPED-TEXT-LIMIT+ characters.
;;; - ALERT: (ui-dispatch run h :button label) queues the handler paired with
;;;   LABEL in its :BUTTONS, as it is (NIL or no such label: dropped).
;;; - Echo: before the message is queued, the reported value is recorded in
;;;   the mirror as the node's current prop value: :change -> :value
;;;   (checkbox: :checked), :toggle -> :open, :select -> :active.
;;; - :close on a WINDOW without :ON-CLOSE, when it is the only WINDOW root:
;;;   the run quits (as :quit) and UI-DISPATCH returns :QUIT.
;;;
;;; Agent access (src/agent.lisp) rests on four things here:
;;; - The registry: a run is registered when it starts and taken out when it
;;;   ends (:done or :aborted). It is weak: it keeps no run alive.
;;; - Origin: *UI-EVENT-ORIGIN* is :USER, and :AGENT (with *UI-AGENT* the
;;;   caller) while UI-UPDATE handles the message an agent action queued. Such
;;;   a message is queued as (:message m ticket): UI-SEND takes the ticket
;;;   that is bound while BACKEND-PERFORM runs.
;;; - Commit reports: after a commit (and for a quit) the plist (:ops N
;;;   :changed (key-path ...) :closed (key-path ...)) goes to the tickets of
;;;   the batch, to the run's watches when it has ops, and wakes the
;;;   UI-WAIT-FORs of other threads. Nothing is computed when nobody is owed
;;;   it. A quit counts a remove and a destroy per root and closes the roots;
;;;   then the watches end.
;;; - Agent actions and user events share the one queue, in arrival order.

;;; ---- Slice UL (0.6.0), all additions ----
;;; %RENDER calls UI-VIEW and hands the tree to %COMMIT-TREE, which is the
;;; one place a tree becomes a commit: reconcile (with the unsupported-node
;;; filter and the choose resolver of src/choose.lisp), the commit number and
;;; the fact base, the restoration entries of moved nodes (src/views.lisp),
;;; the ops, BACKEND-COMMIT, the report. A fact that changes a choice calls
;;; %COMMIT-TREE with the kept tree (%RUN-TREE): no UI-UPDATE, no UI-VIEW.
;;; The commit report lists the old path of a re-parented node under :closed,
;;; in op order among the :destroys, and its new path under :changed.
;;; Commands (:hand-off FROM TO) and (:fact NAME VALUE); the subscription
;;; (:view-fact NAME MESSAGE) is the run's own, as (:view-event …) is.
;;; RUN-UI and MAKE-UI-RUN take :RESTORATION, :VIEW-RULES and :CHOOSE-RULES.
;;; After the first mount the backend is handed the record of :DISPLAY
;;; (BACKEND-VIEW-RESTORATION), when there is one.
;;; (ui-dispatch run handle :range offset count) sends a collection's
;;; :ON-RANGE handler with the two numbers appended; it reports no value.

;;; Commits, views and a view's events (slice UD, 0.4.0; src/views.lisp,
;;; src/rules.lisp) rest on five things here:
;;; - Options: RUN-UI (and MAKE-UI-RUN) take :COMMIT-HISTORY N (a non-negative
;;;   integer, default 32: how many commits' ops the run keeps), :AWAY-TIMEOUT
;;;   SECONDS (a positive real, or NIL: away is for ever), :OFFLINE-RULES (a
;;;   list of (rule &key event class key-path), RULE one of :queue :drop
;;;   :block) and :EVENT-RULES (logic-protocol rule forms; default
;;;   (ui-event-rules)). A bad value is a TYPE-ERROR, a bad rule set signals
;;;   logic-protocol's conditions; both in the calling thread. Readers:
;;;   UI-RUN-AWAY-TIMEOUT, UI-RUN-OFFLINE-RULES, UI-RUN-EVENT-RULES.
;;; - The commit number: (ui-run-commit run), any thread. 0 before the first
;;;   mount; a reconcile that has ops makes the next commit, and the number
;;;   (and the log of kept ops) is the new one before the ops reach the
;;;   backend, so it is when BACKEND-COMMIT is called. A batch without ops is
;;;   not a commit; the quit has no number of its own.
;;; - *UI-EVENT-VIEW*: the id of the view whose event UI-UPDATE is handling,
;;;   NIL for every other message. UI-DELIVER binds the sender around
;;;   UI-DISPATCH and UI-SEND queues (:message m ticket view principal);
;;;   *UI-EVENT-ORIGIN* keeps its values.
;;; - The VIEW-EVENT subscription is the run's own: nothing is started on the
;;;   backend for it; a link transition reads the active list.
;;; - A run nobody attaches a view to does no view work: per commit it counts
;;;   and keeps the ops and brings its fact base up to date from them (slice
;;;   UR), nothing else.
;;; Commit reports, as before, are computed only for someone who reads them:
;;; the tickets of the batch and the watches. A UI-WAIT-FOR of another thread
;;; is woken after each batch's render and looks for itself; it does not make
;;; the run build a report (ui-protocol#14).
;;;
;;; Facts, principals and stale rules (slice UR, 0.5.0; src/rules.lisp header)
;;; rest on these here:
;;; - Options: RUN-UI (and MAKE-UI-RUN) take :STALE-RULES, a list of (rule &key
;;;   event class key-path), RULE one of :last-wins :if-unchanged :rebase; a
;;;   bad value is a TYPE-ERROR. Reader: UI-RUN-STALE-RULES. A run made while
;;;   LOGIC-PROTOCOL:*LOGIC-BACKEND* lacks :stratified-negation or :aggregates
;;;   is a UI-ERROR that names the feature.
;;; - The fact base: one logic program per run (the event rules and the
;;;   standing facts), written from the ops of each commit (%NOTE-COMMIT), from
;;;   each echo (UI-DISPATCH) and at the quit. UI thread only.
;;; - Principals. A principal is (KIND NAME): (:person NAME) or (:agent NAME)
;;;   for a view (UI-ATTACH-VIEW's :PRINCIPAL), (:agent NAME) for UI-ACT
;;;   (*UI-AGENT*), (:person "user") for the backend's own display,
;;;   (:program "program") for the run itself (UI-SEND from a command, a
;;;   subscription, a link report, the first mount). *UI-EVENT-PRINCIPAL* is
;;;   the principal of the message UI-UPDATE is handling. A commit is
;;;   attributed to the principals of the messages of its batch, in order,
;;;   once each.
;;; - (ui-refuse &optional (reason :invalid)), inside UI-UPDATE: the message
;;;   is refused. UI-UPDATE does not return; the model stays, no command
;;;   runs. REASON is a non-NIL symbol. Outside UI-UPDATE: UI-ERROR. When the
;;;   run only asks (the stale rule :rebase) *UI-SPECULATING* is true and
;;;   REASON is the reason the event is refused with; an update that needs
;;;   to know may read the variable, and must not act on the world there. An
;;;   error of a trial call is logged (STACK-LOG:DEBUG) and refuses nothing:
;;;   the real call signals it, with the restarts of the run.
;;; - A trial sees what the real call would: the queued messages before it
;;;   are folded first, on a scratch model.

;;; ---- 0.21.0 ----
;;; - A run whose UI thread has ended (ui-protocol#17). No call waits for it: UI-CALL,
;;;   UI-ACT and the reads of other threads signal UI-DEAD-THREAD, whose restart ADOPT-RUN
;;;   is there when the backend may be driven by another thread (BACKEND-ADOPTABLE-P);
;;;   UI-RUN-STATE and UI-RUNS say :THREAD-ENDED; UI-STOP ends the run on the calling
;;;   thread. The rules: src/engine.lisp.
;;; - The rows of a table with :ROW-KEY (ui-protocol#101): a backend sends :SELECT and
;;;   :ACTIVATE with indices as before, the message has the keys. src/nodes.lisp, "Row keys".

(defvar *ui* nil
  "The current run: bound on the UI thread while a run works.")

(defvar *ui-event-origin* :user
  "Who caused the message UI-UPDATE is handling: :USER (a native event, UI-SEND,
a timer; also the global value), or :AGENT while the message an agent action
(UI-ACT) queued is handled.")

(defvar *ui-agent* "agent"
  "The caller of agent actions, a string: an agent harness binds it around its
UI-ACT calls. While UI-UPDATE handles an agent's message it is that caller.")

(defvar *ui-event-view* nil
  "The id of the view whose event UI-UPDATE is handling (an event that came
through UI-DELIVER), and NIL for every other message: a backend's own event,
UI-SEND, timers, link reports, cancel forms.")

(defvar *ui-display-commit* nil
  "The commit of the run that the backend's own display showed when the person made
the event UI-DISPATCH is given, or NIL: the current one. A backend whose display is
behind the run (a page in another process) binds it around UI-DISPATCH, so that a
letter typed before a field was shown as read-only is kept.")

(defvar *ui-drop-source* nil
  "What was dragged in the :drop that UI-DISPATCH is given: the handle of the node; :OUTSIDE,
when it came from outside the program; or NIL, the backend does not say. A backend binds it
around UI-DISPATCH, so that the event rules judge its drops as a view's. A drop on a node
whose source is not known is refused when a rule of the program is about drops.")

(defvar *%view* nil
  "UI thread, around UI-DISPATCH in UI-DELIVER: the id of the sending view.
UI-SEND puts it into the queue item, as it does the agent ticket.")

(defvar *%view-commit* nil
  "UI thread, around UI-DISPATCH in UI-DELIVER: the commit the view's event was made at.")

(defvar *%ticket* nil
  "UI thread, around BACKEND-PERFORM: the ticket of the agent action being
performed. UI-SEND puts it on the queue item of the message it queues.")

(defvar *%stepping* nil
  "The run whose batch (%RUN-STEP) is on this thread's stack, or NIL.")

(defvar *%committing* nil
  "The run that is applying a commit (%COMMIT-TREE: its ops, BACKEND-COMMIT, the
frames of its views) on this thread's stack, or NIL.")

(defvar *ui-event-principal* nil
  "The principal (KIND NAME) whose message UI-UPDATE is handling: a view's, an
agent's (:agent NAME), the backend's own display (:person \"user\") or the run
itself (:program \"program\"). NIL outside UI-UPDATE.")

(defvar *ui-speculating* nil
  "True while UI-UPDATE is called to try a message (the stale rule :rebase):
what it returns, model and command, is dropped.")

(defvar *%sender* nil
  "UI thread, around the UI-SENDs of UI-DISPATCH: the principal of the event.")

(defvar *%refuse* nil
  "Inside a call of UI-UPDATE: the function UI-REFUSE calls with its reason.")

(defvar *%shown-message* nil
  "Around a call of UI-UPDATE: the message as a condition or the log may show it
when it holds what a :SECRET node reported (%SHOWN-MESSAGE), else NIL.")

(defparameter +program-principal+ '(:program "program")
  "The principal of the run's own messages and of the first mount.")

(defparameter +display-principal+ '(:person "user")
  "The principal of the backend's own display.")

(defun %principal-table ()
  "The principals a new run has seen: the program."
  (let ((table (make-hash-table :test 'equal)))
    (setf (gethash +program-principal+ table) t)
    table))

;;; ---- Slice UT (0.9.0), all additions: the debugger seam ----
;;; RUN-UI and MAKE-UI-RUN take :DEBUGGER, a function of (condition run) or
;;; NIL (the default). %WITH-RUN, which every start and every batch passes,
;;; calls it for each UI-ERROR signalled there that no handler nearer to the
;;; signal took: on the UI thread, inside the signal, with *UI* the run and the
;;; restarts live, ABORT-RUN among them. It invokes a restart, or returns and
;;; the condition goes on to the handlers around the run. The function is read
;;; at the condition, so (setf (ui-run-debugger run) function), from any
;;; thread, holds from the next one. A run without one pays a HANDLER-BIND per
;;; batch.
;;; They also take :ACT-HISTORY, how many records of the act log the run keeps
;;; (UI-ACT-LOG, src/agent.lisp).

;;; ---- Slice UV (0.7.0), all additions: several views per run ----
;;; The run keeps its own mirror as before and, in CLASS-MIRRORS, one more per
;;; view class in use that the program lists (src/frames.lisp). What the UV
;;; slots hold:
;;;   VIEW-CLASS      the class of the run's own mirror (:VIEW-CLASS, :FULL)
;;;   AUDIENCE-RULES  the :AUDIENCE-RULES as given (they are in BASE)
;;;   VIEW-ACCESS, VIEW-POLICY  the :VIEW-ACCESS as given, and its policy
;;;   ECHO-RULED      does a rule of BASE derive :echo-to? Read once from the
;;;                   rule forms: without one nobody is owed a reported value,
;;;                   so nothing is recorded and nothing is asked
;;;   NEXT-HANDLE     the one handle sequence of the run: every reconcile of
;;;                   every mirror starts from it (%RECONCILE-NEXT)
;;;   CLASS-MIRRORS   an alist (class . %CLASS-MIRROR), in the order made
;;;   OWED            the values reported since the last commit, oldest first,
;;;                   (handle prop value source class), one per node and prop
;;;   EXTRAS          (n . %EXTRA) of the kept commits that have more than the
;;;                   display's ops, newest first
;;;   LAST-COMMIT     (n ops extra) of the commit just made: what the run
;;;                   pushes to its transports, kept whatever :COMMIT-HISTORY
;;;   END-FRAMES      (view-id . ops) while the run gives its views up at its
;;;                   end: the :end frame each connected view is owed
;;; All of them are the UI thread's. COMMIT-LOG keeps its shape, (n . ops):
;;; OPS is what the display was given (the BACKEND-SET ops of the reported
;;; values it is owed, then the reconcile's ops), and since UV every commit
;;; has an entry, also one with no op for the display.
;;; - %COMMIT-TREE is still the one place a tree becomes a commit. A batch is a
;;;   commit when any mirror has ops or a reported value is owed to someone;
;;;   every connected view is owed a frame for it (BACKEND-COMMIT for the views
;;;   that ask, %PUSH-FRAMES for those with a transport).
;;; - UI-DISPATCH resolves the handle in the mirror of the sending view
;;;   (*%VIEW*); a native event and an agent's action name the run's mirror.
;;; - %QUIT and %ABORT give every view up (%END-VIEWS, src/frames.lisp), the
;;;   quit after the :end frames.
;;; RUN-UI and MAKE-UI-RUN take :VIEW-CLASS, :AUDIENCE-RULES and :VIEW-ACCESS.
;;; A run with no view, no class mirror and the default rules pays three NIL
;;; tests per batch for all of this.

(defstruct (%class-mirror (:constructor %make-class-mirror (mirror tree made-facts)))
  "The mirror of a view class other than the run's (slice UV). TREE: the view
it was last reconciled with. CHOICES: the records of its chooses, as
%RUN-CHOICES has those of the run's tree. MADE-FACTS: the (:handler-set ...)
facts of its first mount, which is no commit and so leaves with no commit:
they go with the mirror."
  mirror tree (choices nil) made-facts)

(defstruct (%extra (:constructor %make-extra (skip mirrors subtrees echoes secrets turns)))
  "What a kept commit has beside the display's ops (slice UV). SKIP: how many
leading ops of its log entry are reported values owed to the display. MIRRORS:
((class . ops) ...) of the class mirrors that have ops. SUBTREES: (((class .
root) . ops) ...), the projection of the commit for each root in use (CLASS
NIL: the run's mirror). ECHOES: ((handle prop value audience) ...), AUDIENCE
a list of view ids and :DISPLAY. SECRETS (0.12.0, 0.14.0): ((handle . %hush) ...)
of the nodes a view is not told all of. TURNS (0.14.0): (((class . root) . ops)
...), the :SETs a view is owed for nodes whose secrecy the commit changed."
  skip mirrors subtrees echoes secrets turns)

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
   (state :initform :new :accessor %run-state)
   ;; agent access
   (name :initarg :name :reader ui-run-name)
   (agent-access :initarg :agent-access :initform :read :reader ui-run-agent-access)
   ;; commits and views (slice UD; src/views.lisp, src/rules.lisp)
   (commit :initform 0 :reader ui-run-commit :accessor %run-commit)
   (commit-history :initarg :commit-history :initform 32 :reader %run-commit-history)
   (commit-log :initform nil :accessor %run-commit-log)
   ;; 0.21.0: (n handle . keys), newest first: until commit N the keyed table
   ;; HANDLE had the row keys KEYS (src/nodes.lisp, "Row keys")
   (old-row-keys :initform nil :accessor %run-old-row-keys)
   ;; handles that heard a :pointer :down and not yet its :leave or :up
   (pressed :initform (make-hash-table :test 'eql) :reader %run-pressed)
   (views :initform nil :accessor %run-views)
   (used-view-ids :initform (make-hash-table :test 'equal) :reader %run-used-view-ids)
   (away-timeout :initarg :away-timeout :initform nil :reader ui-run-away-timeout)
   (offline-rules :initarg :offline-rules :initform nil :reader ui-run-offline-rules)
   (offline-paths :initarg :offline-paths :initform nil :reader %run-offline-paths)
   (event-rules :initarg :event-rules :initform nil :reader ui-run-event-rules)
   (rules-program :initarg :rules-program :initform nil :reader %run-rules-program)
   ;; the fact base, principals and attribution (slice UR; src/rules.lisp)
   (base :initarg :base :initform nil :reader %run-base)
   (stale-rules :initarg :stale-rules :initform nil :reader ui-run-stale-rules)
   (principals :initform (%principal-table) :reader %run-principals)
   (batch-by :initform nil :accessor %run-batch-by)
   (batch-views :initform nil :accessor %run-batch-views)
   (changes :initform nil :accessor %run-changes)
   (echoes :initform nil :accessor %run-echoes)
   ;; restoration records, view rules, choose rules and choices (slice UL;
   ;; src/views.lisp, src/choose.lisp)
   (restoration :initarg :restoration :initform (make-hash-table :test 'equal)
                :reader %run-restoration)
   (view-rules :initarg :view-rules :initform nil :reader ui-run-view-rules)
   (choose-rules :initarg :choose-rules :initform nil :reader ui-run-choose-rules)
   (choices :initform nil :accessor %run-choices)
   (depends :initform nil :accessor %run-depends)
   (node-facts :initform (make-hash-table :test 'equal) :reader %run-node-facts)
   ;; several views (slice UV; src/frames.lisp, src/audience.lisp,
   ;; src/transport.lisp)
   (view-class :initarg :view-class :initform :full :reader ui-run-view-class)
   (audience-rules :initarg :audience-rules :initform nil :reader ui-run-audience-rules)
   (view-access :initarg :view-access :initform :act :reader ui-run-view-access)
   (view-policy :initarg :view-policy :initform nil :reader %run-view-policy)
   (echo-ruled :initarg :echo-ruled :initform nil :reader %run-echo-ruled)
   (derived-facts :initarg :derived-facts :initform nil :reader %run-derived-facts)
   (next-handle :initform 1 :accessor %run-next-handle)
   (class-mirrors :initform nil :accessor %run-class-mirrors)
   (owed :initform nil :accessor %run-owed)
   (extras :initform nil :accessor %run-extras)
   (last-commit :initform nil :accessor %run-last-commit)
   (end-frames :initform nil :accessor %run-end-frames)
   ;; implementation slots
   (cv :initarg :cv :accessor %run-cv)
   (queue-tail :initform nil :accessor %run-queue-tail)
   (post :initform nil :accessor %run-post)
   (dirty :initform nil :accessor %run-dirty)
   (waiters :initform nil :accessor %run-waiters)
   (tickets :initform nil :accessor %run-tickets)
   (hub :initform nil :accessor %run-hub)
   (commit-waiters :initform nil :accessor %run-commit-waiters)
   (debugger :initarg :debugger :initform nil :accessor %run-debugger)
   (act-history :initarg :act-history :initform 32 :reader %run-act-history)
   (act-log :initform nil :accessor %run-act-log)
   ;; what persons typed (src/filling.lisp), newest first
   (typings :initform '() :accessor %run-typings))
  (:documentation "One run of a program on a backend. Slots other than PROGRAM,
BACKEND, NAME and AGENT-ACCESS are the implementation's to use or replace.
STATE: :new, :running, :done (quit) or :aborted. QUEUE: a FIFO of (:message m
ticket view principal) (TICKET: the agent action that queued it, or NIL; VIEW:
the id of the view whose event it is, or NIL; PRINCIPAL: who sent it) and
(:call thunk), touched only under LOCK. WAITERS, COMMIT-WAITERS and the
creation of HUB: under LOCK. COMMIT: written on the UI thread, read from any.
COMMIT-LOG: the kept commits, newest first, (n . ops) each. The options
(COMMIT-HISTORY, AWAY-TIMEOUT, the rules and RULES-PROGRAM) are set once, when
the run is made, and RULES-PROGRAM is never written after. BASE: the standing
fact base, a logic-protocol program made with the run and written only on the
UI thread (src/rules.lisp). PRINCIPALS: the principals seen. BATCH-BY,
BATCH-VIEWS: the principals and view ids of the batch being processed, in the
order of their first message. CHANGES: (n . entries) of the kept commits,
newest first, for UI-CHANGES-SINCE. ECHOES: the reported values, newest first,
(n handle prop path principal view) each. RESTORATION: view designator -> its
restoration record, an alist (key-path . state), kept also for a view the run
gave up on. VIEW-RULES, CHOOSE-RULES: set once, when the run is made (they are
in BASE beside the event rules). CHOICES: one record (key-path path-string
choose index order) per CHOOSE of the tree last reconciled, in tree order.
DEPENDS: the program that reads what a choose depends on from the rule forms,
made when first asked. DEBUGGER: one slot write or read, from any thread.
ACT-LOG: the records of UI-ACT, newest first, at most ACT-HISTORY of them,
under LOCK. TICKETS (the agent tickets of the batch being
processed), VIEWS and everything else: only on the UI thread."))

(setf (documentation 'ui-run-view-class 'function)
      "The view class of RUN itself (:VIEW-CLASS): what the display, the agent
functions and a view of a class the program does not list are shown."
      (documentation 'ui-run-audience-rules 'function)
      "The audience rules of RUN (:AUDIENCE-RULES), as given: who is owed a
reported value, and which view is asked."
      (documentation 'ui-run-view-access 'function)
      "The :VIEW-ACCESS of RUN, as given: :NONE, :READ, :ACT or a policy.")

(defun %make-run (program backend &key name (agent-access :read)
                                    (view-options (%view-options)))
  "VIEW-OPTIONS: what %VIEW-OPTIONS (src/rules.lisp) made of the UD options."
  (apply #'make-instance 'ui-run :program program :backend backend
                                 :name (%resolve-run-name program name)
                                 :agent-access (%check-agent-access agent-access)
                                 :lock (bt:make-lock "ui-protocol run")
                                 :cv (bt:make-condition-variable :name "ui-protocol run")
                                 :ui-thread (bt:current-thread)
         view-options))

(defmethod print-object ((run ui-run) stream)
  ;; also of an instance whose making failed
  (print-unreadable-object (run stream :type t)
    (when (slot-boundp run 'name)
      (format stream "~S ~(~A~)" (ui-run-name run) (%run-state-told run)))))

(defun %run-live-p (run)
  (eq (%run-state run) :running))

(defun %thread-ended-p (run)
  "Any thread: is RUN live with nobody to drive it, its UI thread having ended
(ui-protocol#17)?"
  (and (%run-live-p run)
       (let ((thread (%run-ui-thread run)))
         (and thread (not (bt:thread-alive-p thread))))))

(defun %run-state-told (run)
  "Any thread: RUN's state as it is told, :THREAD-ENDED for a live run whose UI thread
has ended."
  (if (%thread-ended-p run) :thread-ended (%run-state run)))

(defun %run-ended-p (run)
  "Has RUN ended (a quit, a stop or an abort)? A run that was never started
has not."
  (and (member (%run-state run) '(:done :aborted)) t))

(defun %mirror-of (run class)
  "UI thread, slice UV: the mirror of RUN for CLASS, NIL being the run's own;
NIL for a class that has none."
  (if class
      (let ((entry (cdr (assoc class (%run-class-mirrors run)))))
        (and entry (%class-mirror-mirror entry)))
      (%run-mirror run)))

(defun (setf %mirror-of) (mirror run class)
  (if class
      (setf (%class-mirror-mirror (cdr (assoc class (%run-class-mirrors run)))) mirror)
      (setf (%run-mirror run) mirror)))

(defun %handle-mirror (run handle)
  "UI thread, slice UV: the mirror of RUN that holds the node HANDLE (the run's
own first, then the class mirrors in the order made), or NIL. Handles are one
sequence, so at most one does. The cost is a table lookup per mirror."
  (let ((mirror (%run-mirror run)))
    (if (%mirror-node mirror handle)
        mirror
        (loop for (nil . entry) in (%run-class-mirrors run)
              for other = (%class-mirror-mirror entry)
              when (%mirror-node other handle)
                return other))))

(defun %keep-reported (ops old new)
  "OPS took the mirror OLD to NEW with a tree the program made before it heard of
the values reported since (a revalidation, src/choose.lisp) -> (values ops
mirror): without the :SETs that take such a value back, and with the value in the
mirror, for the program's next view to answer (ui-protocol#87). A :SET stays when
the tree says something else of the prop than the mounted one did (the new
alternative of a choose), and when the node was secret and is not any more: what
was typed under the mark is not shown without it."
  (flet ((kept (op)
           (destructuring-bind (kind handle &optional prop value) op
             (when (eq kind :set)
               (let ((report (assoc (cons handle prop) (mirror-overrides old) :test #'equal))
                     (was (%mirror-node old handle)))
                 (when (and report was)
                   (let ((said (assoc prop (mnode-props was))))
                     (and (equal value (if said
                                           (cdr said)
                                           (%extension-default (mnode-class was) prop)))
                          (or (null (%secrecy old was))
                              (%secrecy new (%mirror-node new handle)))
                          report))))))))
    (if (null (mirror-overrides old))
        (values ops new)
        (loop for op in ops
              for report = (kept op)
              if report
                collect report into reports
              else
                collect op into others
              finally (when reports
                        (setf new (copy-mirror new)
                              (mirror-overrides new) reports))
                      (return (values others new))))))

(defun %reconcile-next (run mirror tree filter resolve &optional again)
  "%RECONCILE of MIRROR (NIL: nothing mounted) with TREE, taking handles from
RUN's one sequence -> (values ops mirror). The mirror given is not modified: a
mirror whose counter is behind (another mirror took handles since) is copied
first, which shares its index. AGAIN: TREE is the tree of the last view, not a
new one (%KEEP-REPORTED)."
  (let* ((next (%run-next-handle run))
         (old (cond ((null mirror) (%empty-mirror next))
                    ((= next (mirror-next mirror)) mirror)
                    (t (let ((copy (copy-mirror mirror)))
                         (setf (mirror-next copy) next)
                         copy)))))
    (multiple-value-bind (ops new) (%reconcile old tree filter resolve)
      (setf (%run-next-handle run) (mirror-next new))
      (if again
          (%keep-reported ops old new)
          (values ops new)))))

(defun %ensure-list (x)
  (if (listp x) x (list x)))

;;; ---- The registry of started runs (agent access) ----
;;; Weak on the run: a run that nothing else references (a headless test run
;;; that is never stopped) is not kept alive. The value is the start number.

(defvar *%registry-lock* (bt:make-lock "ui-protocol runs"))
(defvar *%registry* (tg:make-weak-hash-table :weakness :key :test 'eq))
(defvar *%registry-count* 0)

(defun %register-run (run)
  (bt:with-lock-held (*%registry-lock*)
    (setf (gethash run *%registry*) (incf *%registry-count*))))

(defun %unregister-run (run)
  (bt:with-lock-held (*%registry-lock*)
    (remhash run *%registry*)))

(defun %live-runs ()
  "Any thread: a fresh list of the registered :RUNNING runs, in start order."
  (let ((entries '()))
    (bt:with-lock-held (*%registry-lock*)
      (maphash (lambda (run number)
                 (when (%run-live-p run)
                   (push (cons number run) entries)))
               *%registry*))
    (mapcar #'cdr (sort entries #'< :key #'car))))

(defun %find-live-run (name)
  (find name (%live-runs) :key #'ui-run-name :test #'string=))

(defun %default-run-name (program)
  "The program's class name downcased, -, the smallest N >= 1 no live run has."
  (let ((base (string-downcase (class-name (class-of program))))
        (taken (mapcar #'ui-run-name (%live-runs))))
    (loop for n from 1
          for name = (format nil "~A-~D" base n)
          unless (member name taken :test #'string=)
            return name)))

(defun %resolve-run-name (program name)
  "NAME (a string, or NIL for the default) -> the run's name. A name a live run
has: UI-ERROR with the restart USE-VALUE (another name, checked again)."
  (loop
    (when (null name)
      (return (%default-run-name program)))
    (check-type name string)
    (unless (%find-live-run name)
      (return name))
    (setf name (restart-case
                   (error 'ui-error
                          :message (format nil "a live run is already named ~S" name))
                 (use-value (other)
                   :report "Use another name."
                   :interactive (lambda ()
                                  (format *query-io* "Run name (a string, evaluated): ")
                                  (force-output *query-io*)
                                  (list (eval (read *query-io*))))
                   other)))))

(defun %check-agent-access (access)
  (check-type access (or (member :none :read :act)
                         stack-policy:policy stack-policy:layered-policy))
  access)

(defun %ui-thread-p (run)
  (eq (bt:current-thread) (%run-ui-thread run)))

(defun %check-run (run operation)
  (unless (typep run 'ui-run)
    (error 'ui-error :message (format nil "~S needs a run (bind *UI* or pass one), not ~S"
                                      operation run))))

(defun %check-ui-thread (run operation)
  (%check-run run operation)
  (unless (%ui-thread-p run)
    (error 'ui-wrong-thread :operation operation :thread (bt:current-thread)
                            :expected (%run-ui-thread run))))

;;; ---- The queue ----

(defun %enqueue (run item)
  "Any thread: append ITEM to RUN's queue, wake a waiting loop, then BACKEND-WAKE
(outside the lock)."
  (bt:with-lock-held ((%run-lock run))
    (let ((cell (list item)))
      (if (%run-queue run)
          (setf (cdr (%run-queue-tail run)) cell)
          (setf (%run-queue run) cell))
      (setf (%run-queue-tail run) cell))
    (bt:condition-notify (%run-cv run)))
  (backend-wake (ui-run-backend run) run))

(defun %dequeue (run)
  (bt:with-lock-held ((%run-lock run))
    (let ((item (pop (%run-queue run))))
      (unless (%run-queue run) (setf (%run-queue-tail run) nil))
      item)))

(defun %run-wait (run)
  "UI thread, between batches: block until something is queued or the run ended."
  (bt:with-lock-held ((%run-lock run))
    (loop while (and (null (%run-queue run)) (%run-live-p run))
          do (bt:condition-wait (%run-cv run) (%run-lock run)))))

;;; ---- UI-CALL boxes ----

(defstruct (%box (:constructor %make-box ()))
  (lock (bt:make-lock "ui-call box"))
  (cv (bt:make-condition-variable :name "ui-call box"))
  (done nil) (values nil) (condition nil))

(defun %box-finish (box values condition)
  (bt:with-lock-held ((%box-lock box))
    (unless (%box-done box)
      (setf (%box-values box) values (%box-condition box) condition (%box-done box) t)
      (bt:condition-notify (%box-cv box)))))

(defparameter +thread-check-seconds+ 1/4
  "How often a wait for the UI thread looks whether that thread still runs. An answer
wakes the wait at once.")

(defun %box-wait (box run operation)
  "Wait for BOX, which RUN's UI thread is to finish -> its values, or its condition
signalled here. When that thread ends first: UI-DEAD-THREAD for OPERATION. The restart
ADOPT-RUN runs what is queued on this thread, BOX's call too; left without it, BOX is
given up, and its call will not run later behind the caller's back."
  (loop until (%box-wait-seconds box +thread-check-seconds+)
        do (when (and (%thread-ended-p run) (not (%box-done box)))
             (let ((adopted nil))
               (unwind-protect (progn (%adopt-or-fail run operation)
                                 (setf adopted t))
                 (unless adopted
                   (bt:with-lock-held ((%run-lock run))
                     (setf (%run-waiters run) (remove box (%run-waiters run))))
                   (%box-finish box nil nil))))
             (%run-step run operation)))
  (if (%box-condition box)
      (error (%box-condition box))
      (values-list (%box-values box))))

(defun %box-wait-seconds (box seconds)
  "Wait up to SECONDS (real time) for BOX -> true when it is finished."
  (let ((deadline (+ (get-internal-real-time)
                     (round (* seconds internal-time-units-per-second)))))
    (bt:with-lock-held ((%box-lock box))
      (loop
        (when (%box-done box)
          (return t))
        (let ((left (/ (- deadline (get-internal-real-time))
                       internal-time-units-per-second)))
          (when (<= left 0)
            (return nil))
          (bt:condition-wait (%box-cv box) (%box-lock box) :timeout left))))))

(defun %run-end (run state)
  "End RUN (STATE :done or :aborted): wake the loop, fail every UI-CALL (and
agent action) still waiting, wake the UI-WAIT-FORs, end the watches and take
the run out of the registry."
  (let ((waiters (bt:with-lock-held ((%run-lock run))
                   (setf (%run-state run) state)
                   (bt:condition-notify (%run-cv run))
                   (prog1 (%run-waiters run) (setf (%run-waiters run) nil)))))
    (dolist (box waiters)
      (%box-finish box nil (make-condition 'ui-error
                                           :message "the run ended before the UI-CALL ran"))))
  (%wake-commit-waiters run)
  (let ((hub (%run-hub run)))
    (when hub
      (%hub-end hub)))
  (%unregister-run run))

;;; ---- Backend calls ----

(defvar *%op-mirror* nil
  "The mirror whose ops %APPLY-OPS is giving to the backend.")

(defun %told-cause (cause handle)
  "CAUSE, the error of an op on HANDLE, as a condition may hold it: what is wrong with the
draw list of a secret node is said without what the list says."
  (if (and (typep cause 'canvas:invalid-draw-list)
           *%op-mirror*
           (%secrecy *%op-mirror* (%mirror-node *%op-mirror* handle)))
      (make-condition 'canvas:invalid-draw-list
                      :index (canvas:invalid-draw-list-index cause)
                      :reason "the drawing is secret")
      cause))

(defun %backend-op (run gf &rest args)
  "Call the backend GF on RUN's backend -> (values result T). An error is
signalled as UI-BACKEND-ERROR with the restart CONTINUE (skip it: (values NIL
NIL)); ABORT-RUN is the step's."
  (let ((backend (ui-run-backend run)))
    (restart-case
        (handler-bind ((error (lambda (c)
                                (unless (typep c 'ui-error)
                                  (error 'ui-backend-error :backend backend :operation gf
                                                           :cause (%told-cause c (first args)))))))
          (values (apply gf backend args) t))
      (continue ()
        :report "Skip this backend operation."
        (values nil nil)))))

(defun %apply-ops (run ops mirror)
  (let ((skipped '()) (*%op-mirror* mirror))
    (flet ((skip-p (&rest handles)
             (cl:some (lambda (h) (member h skipped)) handles))
           (node (h) (let ((e (%mirror-node mirror h))) (and e (mnode-node e)))))
      (dolist (op ops)
        (destructuring-bind (kind &rest args) op
          (ecase kind
            (:create
             (destructuring-bind (h class props) args
               (declare (ignore class))
               ;; a create that was skipped: its later ops are skipped too
               (unless (nth-value 1 (%backend-op run 'backend-create h (node h) props))
                 (push h skipped))))
            (:set (destructuring-bind (h prop value) args
                    (unless (skip-p h)
                      (%backend-op run 'backend-set h prop value (node h)))))
            (:insert (destructuring-bind (parent h index) args
                       (unless (skip-p parent h)
                         (%backend-op run 'backend-insert parent h index))))
            (:remove (destructuring-bind (parent h) args
                       (unless (skip-p parent h)
                         (%backend-op run 'backend-remove parent h))))
            (:destroy (destructuring-bind (h) args
                        (unless (skip-p h)
                          (%backend-op run 'backend-destroy h))))))))))

;;; ---- Program calls ----

(defun %call-update (run message &optional (model (%run-model run)))
  "UI-UPDATE of RUN's program on MODEL and MESSAGE -> (values model command),
or (values '%REFUSED reason) when the update called UI-REFUSE."
  (let ((program (ui-run-program run))
        (shown *%shown-message*))
    (block refused
      (let ((*%refuse* (lambda (reason)
                         (return-from refused (values '%refused reason)))))
        (handler-bind ((error (lambda (c)
                                (unless (typep c 'ui-update-error)
                                  (error 'ui-update-error :program program
                                                          :ui-message (or shown message)
                                                          :secret (and shown t)
                                                          :cause c)))))
          (ui-update program model message))))))

(defun %process-message (run message)
  (multiple-value-bind (model command)
      (loop (restart-case (return (%call-update run message))
              (retry-message ()
                :report "Call UI-UPDATE again with the same model and message."
                nil)
              (skip-message ()
                :report "Keep the model and go on with the next message."
                (return (values (%run-model run) nil)))))
    ;; UI-REFUSE in a real batch: the message is dropped, the model stays
    (unless (eq model '%refused)
      (setf (%run-model run) model)
      ;; outside the wrapper: a bad command is a TYPE-ERROR
      (%execute run command))))

(defun ui-refuse (&optional (reason :invalid))
  (check-type reason (and symbol (not null) (satisfies stack-logic:logic-constant-p)))
  (if *%refuse*
      (funcall *%refuse* reason)
      (error 'ui-error :message "UI-REFUSE was called outside UI-UPDATE")))

(defun %trial-update (run model message)
  "One trial call of UI-UPDATE on MODEL -> (values kind value): :MODEL and the
model it returned, :REFUSED and the reason of its UI-REFUSE, or :ERROR. An
error in a trial is not a refusal and stays in the trial: the real batch
meets it again, with RETRY-MESSAGE and SKIP-MESSAGE."
  (handler-case
      (multiple-value-bind (new reason) (%call-update run message model)
        (if (eq new '%refused)
            (values :refused reason)
            (values :model new)))
    (error (condition)
      (stack-log:debug "ui-update signalled in a trial"
                       :run (ui-run-name run) :condition (princ-to-string condition))
      (values :error nil))))

(defun %trial (run message &key agent view principal shown)
  "UI thread: try MESSAGE (of the agent AGENT, or of the view VIEW; sent by
PRINCIPAL; SHOWN: its %SHOWN-MESSAGE) against the model it will meet: RUN's
model with the messages already queued applied, in order, by UI-UPDATE -> the
reason the update refuses it with, or NIL. *UI-SPECULATING* is true during
these calls and what they return is dropped: no model is stored, no command
executed, nothing is queued. A queued message the update refuses, or fails on,
leaves the trial's model as it was, as the batch will."
  (let ((model (%run-model run))
        (*ui* run)
        (*ui-backend* (ui-run-backend run))
        (*ui-speculating* t))
    (flet ((try (message agent view principal shown)
             (let ((*ui-event-origin* (if agent :agent :user))
                   (*ui-agent* (or agent *ui-agent*))
                   (*ui-event-view* view)
                   (*ui-event-principal* principal)
                   (*%shown-message* shown))
               (%trial-update run model message))))
      (dolist (item (bt:with-lock-held ((%run-lock run))
                      (copy-list (%run-queue run))))
        (when (eq (first item) :message)
          (destructuring-bind (queued ticket queued-view queued-principal &optional queued-shown)
              (rest item)
            (multiple-value-bind (kind value)
                (try queued (and ticket (%ticket-agent ticket)) queued-view queued-principal
                     queued-shown)
              (when (eq kind :model)
                (setf model value))))))
      (multiple-value-bind (kind value) (try message agent view principal shown)
        (and (eq kind :refused) value)))))

(defun %call-view (run &optional (class (ui-run-view-class run)))
  "UI-VIEW-AS of RUN's program on its model for CLASS (slice UV: the run's own
class, or the class of another mirror) -> the tree."
  (let ((program (ui-run-program run))
        (model (%run-model run)))
    (handler-bind ((error (lambda (c)
                            (unless (typep c 'ui-view-error)
                              (error 'ui-view-error :program program :model model :cause c
                                                    :secret (%secret-mounted-p run))))))
      (ui-view-as program model class))))

;;; ---- Unsupported nodes ----

(defun %ui-class-for (node)
  "The STACK-UI class a plain canvas node stands for (NIL for a ui node)."
  (unless (typep node 'ui-node)
    (let ((symbol (find-symbol (symbol-name (%node-class node)) '#:ui-protocol)))
      (and symbol (not (eq symbol (%node-class node))) (find-class symbol nil) symbol))))

(defun %placeholder (node)
  (let ((label (and (typep node 'ui-node) (getf (node-a11y node) :label))))
    (text (format nil "~(~A~)~@[: ~A~]" (symbol-name (%node-class node)) label))))

(defun %support-filter (run)
  (let* ((backend (ui-run-backend run))
         (capabilities (%backend-op run 'backend-capabilities))
         (raw-html (getf capabilities :raw-html))
         (charts (getf capabilities :charts)))
    (lambda (node)
      (let ((missing (and (typep node 'canvas:chart)
                          (set-difference (%chart-needs node) charts))))
        (if (and (null missing)
                 (if (%raw-node-p node)
                     raw-html
                     (and (backend-supports-p backend (%node-class node))
                          (let ((ui-class (%ui-class-for node)))
                            (or (null ui-class) (backend-supports-p backend ui-class))))))
            node
            (restart-case (error 'ui-unsupported-node :backend backend :node node
                                                      :features missing)
              (use-placeholder ()
                :report "Show a TEXT with the node's class name instead."
                (%placeholder node))
              (skip-node ()
                :report "Leave the node and its subtree out."
                nil)))))))

;;; ---- Commands ----

(defun %bad-command (command)
  (error 'type-error :datum command
                     :expected-type '(or null (eql :quit)
                                      (cons (member :tick :batch :task :effect :focus
                                                    :clipboard-write :clipboard-read)))))

(defun %execute (run command)
  "Run COMMAND on the UI thread (src/commands.lisp header)."
  (cond ((null command))
        ((eq command :quit) (%quit run))
        ((not (and (consp command) (%proper-list-p command))) (%bad-command command))
        (t
         (let ((args (rest command)))
           (case (first command)
             (:batch (dolist (c args)
                       (unless (%run-live-p run) (return))
                       (%execute run c)))
             (:tick (destructuring-bind (seconds &key (message :tick)) args
                      (check-type seconds (real 0))
                      (let ((backend (ui-run-backend run)))
                        (%backend-op run 'backend-schedule seconds
                                     (lambda ()
                                       (ui-send (append (%ensure-list message)
                                                        (list (backend-clock backend)))
                                                run))))))
             (:task (destructuring-bind (function &key message error-message) args
                      (check-type function function)
                      (%start-task run function message error-message)))
             (:effect (destructuring-bind (function) args
                        (setf (%run-post run) (append (%run-post run) (list (list :effect function))))))
             (:focus (destructuring-bind (key-path) args
                       (setf (%run-post run) (append (%run-post run) (list (list :focus key-path))))))
             (:clipboard-write (destructuring-bind (text) args
                                 (%backend-op run 'backend-clipboard-write text)))
             (:clipboard-read (destructuring-bind (handler) args
                                (let ((text (%backend-op run 'backend-clipboard-read)))
                                  (ui-send (append (%ensure-list handler) (list text)) run))))
             ;; slice UL
             (:hand-off (destructuring-bind (from to) args
                          (ui-hand-off run from to)))
             (:fact (destructuring-bind (name value) args
                      (%set-fact run name value)))
             (t (%bad-command command)))))))

(defun %deliver-task (run result condition message error-message)
  "UI thread: the result or condition of a :TASK."
  (cond (condition
         (if error-message
             (ui-send (append (%ensure-list error-message) (list condition)) run)
             (error condition)))
        ((null result))
        (message (ui-send (append (%ensure-list message) (list result)) run))
        (t (ui-send result run))))

(defun %start-task (run function message error-message)
  (flet ((work ()
           ;; capture and transfer: the condition is handed to the UI thread
           (multiple-value-bind (result condition)
               (handler-case (values (funcall function) nil)
                 (error (c) (values nil c)))
             (ui-call (lambda () (%deliver-task run result condition message error-message))
                      :run run))))
    (let ((eb event-protocol:*event-backend*)
          (el event-protocol:*event-loop*))
      (if (and eb el)
          (event-protocol:submit eb el #'work)
          (bt:make-thread #'work :name "ui-protocol task")))))

;;; ---- Post-commit commands and subscriptions ----

(defun %run-posts (run)
  (let ((posts (%run-post run)))
    (setf (%run-post run) nil)
    (dolist (post posts)
      (ecase (first post)
        (:effect (let ((result (funcall (second post))))
                   (when result (ui-send result run))))
        (:focus (let ((handle (ui-handle run (second post))))
                  (when handle (%backend-op run 'backend-focus handle))))))))

(defun %check-subscription (subscription)
  (unless (and (consp subscription) (%proper-list-p subscription)
               (member (first subscription)
                       '(:every :app-event :shortcut :view-event :view-fact)))
    (error 'type-error :datum subscription
                       :expected-type '(cons (member :every :app-event :shortcut
                                                     :view-event :view-fact))))
  subscription)

(defun %start-subscription (run subscription)
  "-> the subscription's state: for EVERY a cell (token stopped-p). A
VIEW-EVENT and a VIEW-FACT are the run's own: nothing starts (src/views.lisp
and src/choose.lisp read the list)."
  (cond ((eq (first subscription) :every)
         (destructuring-bind (seconds message) (rest subscription)
           (let ((cell (list nil nil))
                 (backend (ui-run-backend run)))
             (labels ((arm ()
                        (setf (first cell) (%backend-op run 'backend-schedule seconds #'fire)))
                      (fire ()
                        (unless (second cell)
                          (arm)
                          (ui-send (append (%ensure-list message) (list (backend-clock backend)))
                                   run))))
               (arm)
               cell))))
        ((member (first subscription) '(:view-event :view-fact)) nil)
        (t (%backend-op run 'backend-subscribe subscription)
           nil)))

(defun %stop-subscription (run subscription state)
  (cond ((eq (first subscription) :every)
         (setf (second state) t)
         (when (first state)
           (%backend-op run 'backend-cancel-scheduled (first state))))
        ((eq (first subscription) :view-event) nil)
        (t (%backend-op run 'backend-unsubscribe subscription))))

(defun %update-subscriptions (run)
  (let* ((wanted (remove-duplicates
                  (mapcar #'%check-subscription
                          (ui-subscriptions (ui-run-program run) (%run-model run)))
                  :test #'equal :from-end t))
         (active (%run-subscriptions run)))
    (dolist (entry active)
      (unless (member (car entry) wanted :test #'equal)
        (%stop-subscription run (car entry) (cdr entry))))
    (setf (%run-subscriptions run)
          (loop for s in wanted
                for entry = (assoc s active :test #'equal)
                collect (or entry (cons s (%start-subscription run s)))))))

(defun %stop-subscriptions (run)
  (let ((active (%run-subscriptions run)))
    (setf (%run-subscriptions run) nil)
    (dolist (entry active)
      (%stop-subscription run (car entry) (cdr entry)))))

;;; ---- Commit reports (agent access: UI-ACT, UI-WATCH, UI-WAIT-FOR) ----
;;; A commit has one report, the plist (:ops N :changed (key-path ...) :closed
;;; (key-path ...)), built here and only when someone is owed it: an agent
;;; action whose message this batch handled (a ticket), a watch, or a
;;; UI-WAIT-FOR on another thread. The plist is shared by all of them: nobody
;;; modifies it.

(defstruct (%ticket (:constructor %make-ticket (agent &optional action)))
  "One agent action. STATE: :idle, :queued (UI-SEND queued its message) or :done
(RESULT is the commit plist, COMMIT the run's commit number then). BOX: where
an action from another thread waits. ACTION: UI-ACT's. REFUSED: the reason, when what
the display knew first was refused (UI-DISPATCH-DISPLAY), and the action with it."
  agent action (state :idle) (result nil) (box nil) (commit nil) (refused nil))

(defun %finish-ticket (run ticket plist)
  "UI thread: the commit of TICKET's message is PLIST."
  (unless (eq (%ticket-state ticket) :done)
    (setf (%ticket-result ticket) plist
          (%ticket-commit ticket) (%run-commit run)
          (%ticket-state ticket) :done)
    (let ((box (%ticket-box ticket)))
      (when box
        (bt:with-lock-held ((%run-lock run))
          (setf (%run-waiters run) (remove box (%run-waiters run))))
        (%box-finish box (list plist) nil)))))

(defun %wake-commit-waiters (run)
  (when (%run-commit-waiters run)
    (let ((boxes (bt:with-lock-held ((%run-lock run))
                   (prog1 (%run-commit-waiters run)
                     (setf (%run-commit-waiters run) nil)))))
      (dolist (box boxes)
        (%box-finish box nil nil)))))

;;; The watch hub of a run (made by its first UI-WATCH). It never points at
;;; the run, and its drainer thread holds only the hub, so neither keeps a run
;;; alive. QUEUE: (plist . watches-at-that-commit) entries and :END, oldest
;;; first. WATCHES is only ever replaced by a fresh list, so an entry's
;;; snapshot is a pointer. One drainer thread at a time (DRAINING); it ends
;;; when the queue is empty. Everything under LOCK; watch functions are called
;;; outside it.

(defstruct (%hub (:constructor %make-hub ()))
  (lock (bt:make-lock "ui-protocol watch hub"))
  (queue nil) (watches nil) (draining nil))

(defstruct (%watch (:constructor %make-watch (hub function &optional commit)))
  hub function (active t) (commit nil))

(defmethod print-object ((hub %hub) stream)
  (print-unreadable-object (hub stream :type t :identity t)))

(defmethod print-object ((watch %watch) stream)
  "The token of UI-WATCH. Its slots lead back to it (#17)."
  (print-unreadable-object (watch stream :type t :identity t)))

(defun %hub-add (hub function &optional commit)
  "Any thread -> the new watch (UI-WATCH's token). COMMIT true: its plists end
with :COMMIT N."
  (let ((watch (%make-watch hub function commit)))
    (bt:with-lock-held ((%hub-lock hub))
      (setf (%hub-watches hub) (append (%hub-watches hub) (list watch))))
    watch))

(defun %hub-remove (watch)
  "Any thread -> true when WATCH was active."
  (let ((hub (%watch-hub watch)))
    (bt:with-lock-held ((%hub-lock hub))
      (when (%watch-active watch)
        (setf (%watch-active watch) nil
              (%hub-watches hub) (remove watch (%hub-watches hub)))
        t))))

(defun %call-watch (watch plist commit)
  ;; The contract: an error in a watch function is logged and removes that
  ;; watch; the other watches go on.
  (handler-case (funcall (%watch-function watch)
                         (if (%watch-commit watch)
                             (append plist (list :commit commit))
                             plist))
    (error (c)
      (%hub-remove watch)
      (stack-log:log-error "ui-watch function failed; the watch is removed"
                           :condition (princ-to-string c)))))

(defun %hub-drain (hub)
  (loop
    (let ((entry (bt:with-lock-held ((%hub-lock hub))
                   (when (null (%hub-queue hub))
                     (setf (%hub-draining hub) nil)
                     (return))
                   (pop (%hub-queue hub)))))
      (if (eq entry :end)
          (bt:with-lock-held ((%hub-lock hub))
            (dolist (watch (%hub-watches hub))
              (setf (%watch-active watch) nil))
            (setf (%hub-watches hub) nil))
          (destructuring-bind ((plist . commit) &rest watches) entry
            (dolist (watch watches)
              (when (%watch-active watch)
                (%call-watch watch plist commit))))))))

(defun %hub-enqueue (hub entry)
  "Queue ENTRY (a function of the watches, called under the lock; NIL from it:
nothing to do) and start a drainer when none is running."
  (let ((start nil))
    (bt:with-lock-held ((%hub-lock hub))
      (let ((item (funcall entry (%hub-watches hub))))
        (when item
          (setf (%hub-queue hub) (append (%hub-queue hub) (list item)))
          (unless (%hub-draining hub)
            (setf (%hub-draining hub) t
                  start t)))))
    (when start
      (bt:make-thread (lambda () (%hub-drain hub)) :name "ui-protocol watch"))))

(defun %hub-post (hub plist commit)
  "UI thread: PLIST (the report of commit number COMMIT) for every watch active
now, off the UI thread, in order."
  (%hub-enqueue hub (lambda (watches) (and watches (cons (cons plist commit) watches)))))

(defun %hub-end (hub)
  "The run ended: after what is queued was delivered, its watches end."
  (%hub-enqueue hub (lambda (watches) (and watches :end))))

(defun %observed-p (run)
  "UI thread: is anyone owed the report of RUN's next commit? The tickets of
the batch and the watches read it. A UI-WAIT-FOR of another thread does not:
it is woken (%WAKE-COMMIT-WAITERS) and looks for itself."
  (or (%run-tickets run)
      (let ((hub (%run-hub run)))
        (and hub (%hub-watches hub)))))

(defun %commit-paths (mirror handles minimal)
  "The key paths in MIRROR of the nodes whose handle is in the table HANDLES,
in tree order. MINIMAL: do not descend below a node that is in it."
  (let ((paths '()))
    (labels ((walk (mnodes path)
               (dolist (mnode mnodes)
                 (let ((here (cons (mnode-key mnode) path))
                       (found (gethash (mnode-handle mnode) handles)))
                   (when found
                     (push (cons (mnode-handle mnode) (reverse here)) paths))
                   (unless (and found minimal)
                     (walk (mnode-children mnode) here))))))
      (when mirror
        (walk (mirror-roots mirror) '())))
    (nreverse paths)))

(defun %commit-plist (ops old new)
  "The report of a commit: OPS, the mirror before it (OLD) and after it (NEW).
:CHANGED: the nodes of NEW that got a :set or an :insert, in tree order,
without any below another one. :CLOSED, in op order: the :destroy ops' nodes,
as they were in OLD, and the old path of each node that moved to another
parent (at its :insert; its new path is under :CHANGED)."
  (let ((touched (make-hash-table))
        (closed '()))
    (dolist (op ops)
      (case (first op)
        (:set (setf (gethash (second op) touched) t))
        (:insert (setf (gethash (third op) touched) t)
                 (when (%moved-p old op)
                   (push (third op) closed)))
        (:destroy (push (second op) closed))))
    (list :ops (length ops)
          :changed (and (plusp (hash-table-count touched))
                        (mapcar #'cdr (%commit-paths new touched t)))
          :closed (loop for handle in (nreverse closed)
                        for path = (%mirror-path old handle)
                        when path collect path))))

(defun %report-commit (run plist)
  "UI thread: PLIST to the tickets of this batch, to the watches (when it has
ops) and a wake-up for the UI-WAIT-FORs of other threads."
  (let ((tickets (%run-tickets run)))
    (when tickets
      (setf (%run-tickets run) nil)
      (dolist (ticket tickets)
        (%finish-ticket run ticket plist))))
  (when (plusp (getf plist :ops))
    (let ((hub (%run-hub run)))
      (when hub
        (%hub-post hub plist (%run-commit run)))))
  (%wake-commit-waiters run))

;;; ---- Render, quit, step, start ----

(defun %display-echo-ops (echoes)
  "The ops of the reported values ECHOES ((handle prop value audience) ...)
that the backend's own display is owed."
  (loop for (handle prop value audience) in echoes
        when (member :display audience)
          collect (list :set handle prop value)))

(defun %row-keys-kept (run)
  "The oldest commit of RUN whose row keys are known. They are kept as long as commits
are, and for 32 commits at least: the display may be behind when the run keeps none."
  (- (%run-commit run) (max 32 (%run-commit-history run))))

(defun %note-row-keys (run parts)
  "UI thread, with RUN's new commit: keep the row keys of the keyed tables whose rows
changed. PARTS: (class ops old new) per mirror."
  (loop for (nil ops old new) in parts
        when (and old new)
          do (let ((seen '()))
               (loop for (kind handle prop) in ops
                     when (and (eq kind :set) (member prop '(:rows :row-keys))
                               (not (member handle seen)))
                       do (push handle seen)
                          (let ((before (%mirror-node old handle)))
                            (when (and before (%keyed-table-p (mnode-node before)))
                              (push (list* (%run-commit run) handle
                                           (%table-keys (mnode-node before)))
                                    (%run-old-row-keys run)))))))
  (when (%run-old-row-keys run)
    (let ((kept (%row-keys-kept run)))
      (setf (%run-old-row-keys run)
            (delete-if (lambda (entry) (<= (first entry) kept)) (%run-old-row-keys run))))))

(defun %note-commit (run ops old new &optional parts echoes)
  "UI thread, in %COMMIT-TREE before the ops reach the backend: RUN's next
commit. OPS (possibly none, since slice UV) took the run's mirror from OLD to
NEW; PARTS, (class ops old new) per class mirror, and ECHOES, the reported
values owed ((handle prop value audience) ...), are slice UV's. The number,
the log, the extra of the commit (%COMMIT-EXTRA) and the fact base are the new
ones from here on, so BACKEND-COMMIT (and what it calls, UI-RESYNC for one)
sees them."
  (let* ((n (1+ (%run-commit run)))
         (keep (%run-commit-history run))
         (display (and echoes (%display-echo-ops echoes)))
         (entry (if display (append display ops) ops))
         (extra (and (or parts echoes (%run-views run)
                         ;; a view that comes later may ask for this commit
                         (%hushes ops old new (%secrecy-asker old) (%secrecy-asker new)))
                     (%commit-extra run (length display) ops old new parts echoes)))
         (dropped '())
         (also-dropped '()))
    (when (plusp keep)
      (let ((log (cons (cons n entry) (%run-commit-log run))))
        (when (> (length log) keep)
          (setf dropped (subseq log keep)
                log (subseq log 0 keep)))
        (setf (%run-commit-log run) log))
      (when (or extra (%run-extras run))
        ;; the extras leave with their commits; the class ops among them name
        ;; the (:handler-set ...) facts that leave too
        (let ((floor (- n keep)))
          (setf also-dropped (loop for (m . gone) in (%run-extras run)
                                   when (<= m floor)
                                     append (loop for (nil . class-ops) in (%extra-mirrors gone)
                                                  collect (cons m class-ops)))
                (%run-extras run) (remove-if (lambda (kept) (<= (car kept) floor))
                                             (%run-extras run)))
          (when extra
            (push (cons n extra) (%run-extras run))))))
    (setf (%run-last-commit run) (list n entry extra)
          (%run-commit run) n)
    (%note-row-keys run (cons (list nil ops old new) parts))
    (%base-commit run n ops old new dropped parts also-dropped)))

(defun %commit-tree (run tree &optional decided (class-trees :kept))
  "UI thread: reconcile TREE (a view, or %PREVIOUS: keep the mounted tree)
against RUN's mirror and commit what differs: the commit number (when there
are ops), the fact base, the restoration entries of moved nodes, the ops,
BACKEND-COMMIT, the commit report (when someone is owed it) -> the ops. The
batch is over with it. Called with the view of a batch (%RENDER) and, with
no UI-VIEW call, with the kept tree when a fact changed a choice (slice UL,
src/choose.lisp). Each CHOOSE of TREE is decided here, where the reconciler
computes keys, on the fact base as it stands before this commit; a
revalidation passes DECIDED, the decisions that stand (%CHOICE-RESOLVER).

Slice UV: CLASS-TREES is (class . tree) per class mirror, or :KEPT (each is
reconciled again with its kept tree: a revalidation). The run's mirror is
reconciled first, then the others, all from the one handle sequence. It is a
commit when any mirror has ops or a reported value is owed to someone: the
display is given the values it is owed (BACKEND-SET) before the reconcile's
ops, and after BACKEND-COMMIT every connected view with a transport is pushed
its frame. The ops returned, the report and the watches are about the run's
own mirror."
  (let* ((old (%run-mirror run))
         (new old)
         (committed '())
         (reconciled nil)
         (stale '())
         ;; who is owed the values reported since the last commit: asked on
         ;; the mirrors as they stand, and only when somebody reported
         (echoes (and (%run-owed run) (%owed-echoes run))))
    (unless (eq tree '%previous)
      (multiple-value-bind (resolve choices) (%choice-resolver run decided)
        (multiple-value-bind (ops mirror)
            (%reconcile-next run old tree (%support-filter run) resolve
                             (eq class-trees :kept))
          (setf (%run-mirror run) mirror
                (%run-tree run) tree
                (%run-choices run) (funcall choices)
                new mirror
                committed ops
                reconciled t))))
    (let ((parts (and (%run-class-mirrors run)
                      (%reconcile-classes run class-trees decided))))
      (let ((*%committing* run))
        (when (or reconciled echoes
                  (cl:some (lambda (part) (not (eq (third part) (fourth part)))) parts))
          ;; a commit: ops in some mirror, or a reported value someone is owed
          (let ((commit (or committed echoes (cl:some #'second parts))))
            (when commit
              (%note-commit run committed old new parts echoes)
              (setf stale (append (%drop-node-facts run (cons committed (mapcar #'second parts)))
                                  (%forget-secrets run (cons (cons old committed)
                                                             (loop for (nil ops before) in parts
                                                                   collect (cons before ops))))))
              (%follow-moves run committed old new parts))
            (when echoes
              (%apply-ops run (%display-echo-ops echoes) old))
            (%apply-ops run committed new)
            (%backend-op run 'backend-commit)
            (when (and commit (%run-views run))
              (%push-frames run)))))
      (when (%run-typings run)
        (%typings-after-commit run (append committed
                                           (loop for part in parts append (second part))))))
    (setf (%run-dirty run) nil
          ;; the batch is over: its principals were the commit's, if it made one
          (%run-batch-by run) nil
          (%run-batch-views run) nil)
    (if (%observed-p run)
        (%report-commit run (%commit-plist committed old (%run-mirror run)))
        ;; nobody reads a report: the waiters of other threads are only woken
        (%wake-commit-waiters run))
    ;; facts about nodes that went: a commit of its own when a choice differs
    (%revalidate run stale +program-principal+ nil)
    committed))

(defun %view-tree (run class)
  "The view of RUN for CLASS, with the restarts of a view call -> the tree, or
%PREVIOUS: that mirror keeps its tree in this batch."
  (loop (restart-case (return (%call-view run class))
          (retry-view ()
            :report "Call UI-VIEW again."
            nil)
          (use-previous-view ()
            :report "Keep the previous tree (no ops for this batch)."
            (return '%previous)))))

(defun %render (run)
  "One view per mirror (the run's first), reconcile, the commit number (when
there are ops), the ops, commit, the commit report (when someone is owed it),
post-commit commands, subscriptions."
  (let ((tree (%view-tree run (ui-run-view-class run)))
        (class-trees (loop for (class . nil) in (%run-class-mirrors run)
                           collect (cons class (%view-tree run class)))))
    (%commit-tree run tree nil class-trees)
    (%run-posts run)
    (%update-subscriptions run)))

(defun %quit (run)
  "End RUN as :QUIT does: remove and destroy the roots, commit, BACKEND-QUIT.
The quit is a commit like any other for agent access: its report counts a
remove and a destroy per root and closes every root. It has no commit number
of its own (UI-RUN-COMMIT stays). Slice UV: each connected view is owed one
last frame, (:end OPS N) with the ops that empty what it shows, and then
every view is given up, the away ones too (%END-VIEWS): no :detach message
and no cancel form follows a quit."
  (when (%run-live-p run)
    (let* ((mirror (%run-mirror run))
           (roots (and mirror (mirror-roots mirror)))
           (ticket *%ticket*)
           (report (and (or ticket (%observed-p run))
                        (list :ops (* 2 (length roots))
                              :changed nil
                              :closed (mapcar (lambda (root) (list (mnode-key root))) roots)))))
      ;; what each connected view shows now, before anything is emptied
      (setf (%run-end-frames run) (and (%run-views run) (%end-frames run)))
      (when mirror
        (dolist (root roots)
          (%backend-op run 'backend-remove 0 (mnode-handle root))
          (%backend-op run 'backend-destroy (mnode-handle root)))
        ;; nothing is mounted any more: the fact base says so
        (%base-quit run mirror)
        (setf (%run-mirror run) (%empty-mirror (%run-next-handle run))))
      (setf (%run-class-mirrors run) nil
            (%run-owed run) nil)
      (%backend-op run 'backend-commit)
      (%stop-subscriptions run)
      (%stop-away-timers run)
      (setf (%run-post run) nil)
      (when report
        ;; the action being performed right now (a :close that quits) too
        (when ticket
          (%finish-ticket run ticket report))
        (%report-commit run report))
      (%run-end run :done)
      (%end-views run t)
      (%backend-op run 'backend-quit))))

(defun %abort (run)
  "End RUN as ABORT-RUN does: mark it :aborted, give its views up (slice UV:
as a quit does, without the :end frame), then BACKEND-QUIT (once, if it was
running) so a toolkit loop exits."
  (let ((live (%run-live-p run)))
    (%run-end run :aborted)
    (when live
      (%end-views run nil)
      (%backend-op run 'backend-quit))))

(defun ui-run-debugger (run)
  "Any thread. The function of (condition run) RUN calls for a UI-ERROR of a start
or a batch (the run option :DEBUGGER), or NIL. It is called for a condition that is
signalled while *UI* is RUN, so not for one of a run stepped inside RUN's batch."
  (%check-run run 'ui-run-debugger)
  (%run-debugger run))

(defun (setf ui-run-debugger) (function run)
  "Any thread. FUNCTION, a function of (condition run) or NIL (else a TYPE-ERROR),
holds from RUN's next condition."
  (%check-run run 'ui-run-debugger)
  (check-type function (or null function))
  (setf (%run-debugger run) function))

(defun %call-debugger (run condition)
  "UI thread, inside the signal of CONDITION: RUN's debugger function, read now.
When it returns, or there is none, the condition goes on. A condition signalled
while *UI* is another run, one stepped inside RUN's batch, is not RUN's."
  (let ((function (%run-debugger run)))
    (when (and function (eq *ui* run))
      (funcall function condition run))))

(defmacro %with-run ((run) &body body)
  "BODY with *UI* and *UI-BACKEND* bound, the ABORT-RUN restart and, inside it, the
run's debugger function for every UI-ERROR (slice UT)."
  (let ((r (gensym "RUN")))
    `(let* ((,r ,run)
            (*ui* ,r)
            (*ui-backend* (ui-run-backend ,r)))
       (restart-case
           (handler-bind ((ui-error (lambda (condition) (%call-debugger ,r condition))))
             ,@body)
         (abort-run ()
           :report "End the run."
           (%abort ,r))))))

(defun %run-start (run)
  "BACKEND-START, UI-INIT and its command, the first mount, then the display's
restoration record for the backend (slice UL: once, when it is not empty).
The run is registered (UI-RUNS, FIND-UI-RUN) from here until it ends."
  (%with-run (run)
    (backend-start (ui-run-backend run) run)
    (setf (%run-state run) :running)
    (%register-run run)
    (multiple-value-bind (model command) (ui-init (ui-run-program run))
      (setf (%run-model run) model)
      (%execute run command))
    (when (%run-live-p run)
      (%render run))
    (when (%run-live-p run)
      (%hand-restoration run :display)))
  run)

(defun %batch-note (run principal view)
  "UI thread: the batch being processed handles a message of PRINCIPAL, sent
through VIEW (an id, or NIL). The commit it makes is theirs (attribution)."
  (unless (member principal (%run-batch-by run) :test #'equal)
    (setf (%run-batch-by run) (append (%run-batch-by run) (list principal))))
  (when (and view (not (member view (%run-batch-views run) :test #'equal)))
    (setf (%run-batch-views run) (append (%run-batch-views run) (list view))))
  (%note-principal run principal))

(defun %run-step (run &optional (operation 'ui-step))
  "One batch on the UI thread -> the number of messages processed."
  (%check-ui-thread run operation)
  (let ((count 0)
        (*%stepping* run))
    (%with-run (run)
      (loop
        (unless (%run-live-p run) (return))
        (let ((item (%dequeue run)))
          (unless item (return))
          (ecase (first item)
            (:call (funcall (second item)))
            (:message
             (incf count)
             (setf (%run-dirty run) t)
             ;; (:message m ticket view principal shown): TICKET, an agent
             ;; action's message; VIEW, an event of a view (UI-DELIVER); SHOWN,
             ;; M's %SHOWN-MESSAGE
             (destructuring-bind (message &optional ticket view principal shown) (rest item)
               (let* ((principal (or principal +program-principal+))
                      (*ui-event-origin* (if ticket :agent :user))
                      (*ui-agent* (if ticket (%ticket-agent ticket) *ui-agent*))
                      (*ui-event-view* view)
                      (*ui-event-principal* principal)
                      (*%shown-message* shown))
                 (when ticket
                   (push ticket (%run-tickets run)))
                 (%batch-note run principal view)
                 (%process-message run message)))))))
      (when (and (%run-dirty run) (%run-live-p run))
        (%render run)))
    count))

;;; ---- The run API ----

(defun %run-left (run)
  "UI thread: RUN-UI is being left. A run still live (an error, a throw, a loop
that returned) is ended as :aborted, so nobody waits for a thread that is gone
(ui-protocol#20). An error of a backend that is told so is skipped: the caller
is to hear the first one. No BACKEND-QUIT: the loop has already exited."
  (when (%run-live-p run)
    (%run-end run :aborted)
    (let ((*ui* run)
          (*ui-backend* (ui-run-backend run)))
      (handler-bind ((ui-backend-error (lambda (c) (continue c))))
        (%end-views run nil)))))

(defun %run-ui (program backend name agent-access view-options)
  "The run itself, on the calling thread (the UI thread)."
  (let ((run (%make-run program backend :name name :agent-access agent-access
                                        :view-options view-options)))
    (unwind-protect
         (progn
           (%run-start run)
           (when (%run-live-p run)
             (backend-run-loop backend run))
           (if (eq (%run-state run) :aborted) nil (%run-model run)))
      (unwind-protect (%run-left run)
        (backend-stop backend)))))

(defun run-ui (program &key backend on-main-thread name (agent-access :read)
                         (commit-history 32) away-timeout offline-rules
                         (event-rules (ui-event-rules))
                         stale-rules
                         restoration view-rules (choose-rules (ui-choose-rules))
                         (view-class :full) (audience-rules (ui-audience-rules))
                         (view-access :act)
                         debugger (act-history 32))
  (let ((backend (or backend *ui-backend*
                     (restart-case (error 'ui-no-backend)
                       (use-value (other)
                         :report "Use another backend."
                         :interactive (lambda ()
                                        (format *query-io* "Backend (evaluated): ")
                                        (force-output *query-io*)
                                        (list (eval (read *query-io*))))
                         other))))
        ;; here, in the calling thread, so that its handlers see a duplicate
        ;; name, a bad access level or a bad option whichever thread runs the run
        (name (%resolve-run-name program name))
        (agent-access (%check-agent-access agent-access))
        (view-options (%view-options :commit-history commit-history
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
    (flet ((here () (%run-ui program backend name agent-access view-options))
           (on-main ()
             (%call-on-main-thread
              (lambda () (%run-ui program backend name agent-access view-options)))))
      (cond ((ui-main-thread-p) (here))
            (on-main-thread (on-main))
            ((backend-requires-main-thread-p backend)
             (restart-case (error 'ui-not-main-thread :operation 'run-ui
                                                      :thread (bt:current-thread)
                                                      :expected (%main-thread))
               (run-on-main-thread ()
                 :report "Hand the run to thread 0 (trivial-main-thread) and wait for its model."
                 (on-main))))
            (t (here))))))

(defun %send (run message &optional shown)
  "UI-SEND. SHOWN: MESSAGE's %SHOWN-MESSAGE, or NIL."
  (%check-run run 'ui-send)
  (let ((ticket *%ticket*)
        (view *%view*))
    (when ticket
      ;; queued by an agent action (BACKEND-PERFORM is on the stack)
      (setf (%ticket-state ticket) :queued))
    ;; who sent it: the event's sender (UI-DISPATCH), the agent whose action
    ;; is being performed, else the run itself
    (%enqueue run (list :message message ticket view
                        (or *%sender*
                            (and ticket (list :agent (%ticket-agent ticket)))
                            +program-principal+)
                        shown)))
  nil)

(defun ui-send (message &optional (run *ui*))
  (%send run message))

(defun ui-adopt-run (run)
  (%check-run run 'ui-adopt-run)
  (unless (%ui-thread-p run)
    (let ((refused
            (if (not (backend-adoptable-p (ui-run-backend run)))
                "its backend cannot go on with another UI thread"
                ;; the check and the change are one step: of two threads one gets it
                (bt:with-lock-held ((%run-lock run))
                  (cond ((not (%run-live-p run)) "it is not live")
                        ((not (%thread-ended-p run)) "its UI thread still runs")
                        (t (setf (%run-ui-thread run) (bt:current-thread))
                           nil))))))
      (when refused
        (error 'ui-error :message (format nil "UI-ADOPT-RUN of the run ~S: ~A"
                                          (ui-run-name run) refused)))))
  run)

(defun %adopt-or-fail (run operation)
  "Any thread: RUN's UI thread has ended. Signal it for OPERATION; return when the
restart ADOPT-RUN made this thread the UI thread."
  (restart-case (error 'ui-dead-thread :run run :operation operation
                                       :thread (%run-ui-thread run))
    (adopt-run ()
      :report "Go on with the run on this thread."
      :test (lambda (condition)
              (declare (ignore condition))
              (backend-adoptable-p (ui-run-backend run)))
      (ui-adopt-run run))))

(defun %run-boxed (run box function)
  "UI thread: FUNCTION for the caller that waits on BOX, who gets its values, or its
error to signal again. Left by a throw or a restart (ABORT-RUN, the ABORT of a REPL),
the caller hears of that instead of waiting."
  (bt:with-lock-held ((%run-lock run))
    (setf (%run-waiters run) (remove box (%run-waiters run))))
  (let ((values nil)
        (condition (make-condition 'ui-error
                                   :message "the UI thread left the UI-CALL before it was done")))
    (unwind-protect
         (multiple-value-setq (values condition)
                              (handler-case (values (multiple-value-list (funcall function)) nil)
                                (error (c) (values nil c))))
      (%box-finish box values condition))))

(defun ui-call (function &key (run *ui*) wait)
  (%check-run run 'ui-call)
  (when (and wait (%thread-ended-p run))
    (%adopt-or-fail run 'ui-call))
  (cond ((%ui-thread-p run) (funcall function))
        ((not wait)
         (when (%run-live-p run)
           (backend-call (ui-run-backend run) function))
         nil)
        (t
         (let ((box (%make-box)))
           (unless (bt:with-lock-held ((%run-lock run))
                     (when (%run-live-p run)
                       (push box (%run-waiters run))
                       t))
             (error 'ui-error :message "UI-CALL :WAIT T after the run ended"))
           (backend-call (ui-run-backend run)
                         (lambda ()
                           (unless (%box-done box)
                             (%run-boxed run box function))))
           (%box-wait box run 'ui-call)))))

(defun ui-stop (&optional (run *ui*))
  (%check-run run 'ui-stop)
  (cond ((not (%thread-ended-p run))
         (ui-call (lambda () (%quit run)) :run run))
        ;; nobody would take the call (ui-protocol#17)
        ((backend-adoptable-p (ui-run-backend run))
         (%quit (ui-adopt-run run)))
        (t (%run-end run :aborted)))
  nil)

(defun ui-model (&optional (run *ui*))
  (%check-run run 'ui-model)
  (if (or (%ui-thread-p run) (%run-live-p run))
      (ui-call (lambda () (%run-model run)) :run run :wait t)
      (%run-model run)))

(defun ui-handle (run key-path)
  (%check-ui-thread run 'ui-handle)
  (let ((e (%mirror-lookup (%run-mirror run) key-path)))
    (and e (mnode-handle e))))

(defun %only-window-root-p (mirror mnode)
  (let ((windows (remove-if-not (lambda (r) (typep (mnode-node r) 'window))
                                (mirror-roots mirror))))
    (and (= 1 (length windows)) (eq (first windows) mnode))))

(defun %dispatch-app (run event payload)
  (let ((sent nil))
    (dolist (entry (%run-subscriptions run) sent)
      (destructuring-bind (kind &rest args) (car entry)
        (cond ((and (eq event :shortcut) (eq kind :shortcut)
                    (equal (first args) (first payload)))
               (setf sent (second args))
               (ui-send sent run))
              ((and (eq kind :app-event) (not (eq event :shortcut)) (eq (first args) event))
               (setf sent (append (%ensure-list (second args)) payload))
               (ui-send sent run)))))))

(defun %sender (run)
  "UI thread: the principal of the event UI-DISPATCH is given: the sending
view's (UI-DELIVER binds it), the agent's whose action is being performed, else
the backend's own display."
  (let ((view (and *%view* (%find-view run *%view*))))
    (cond (view (%view-principal view))
          (*%ticket* (list :agent (%ticket-agent *%ticket*)))
          (t +display-principal+))))

(defun %keys-at (run mnode commit)
  "UI thread: the row keys that MNODE, a keyed table, had at COMMIT (NIL: now), or NIL when
that is not known any more."
  (let ((keys (%table-keys (mnode-node mnode))))
    (cond ((null commit) keys)
          ((< commit (%row-keys-kept run)) nil)
          (t (loop for (n handle . old) in (%run-old-row-keys run)
                   while (> n commit)
                   when (eql handle (mnode-handle mnode))
                     do (setf keys old))
             keys))))

(defun %rows-told (run mirror mnode event payload &key commit outsider)
  "UI thread: PAYLOAD of EVENT on MNODE (or NIL) of MIRROR as the program is told it ->
(values payload gone-p). In the :select or :activate of a table with row keys the rows are
their keys, those they had at COMMIT (NIL: now). GONE-P: one of them has no row any more,
or OUTSIDER, a view, names a row of a secret table, whose rows it was not told. Everything
else is PAYLOAD itself."
  (let ((node (and mnode (mnode-node mnode))))
    (if (not (and payload (member event '(:select :activate)) (%keyed-table-p node)))
        (values payload nil)
        (let* ((keys (if (and outsider (%secrecy mirror mnode))
                         nil
                         (%keys-at run mnode commit)))
               (named (if (eq event :select) (first payload) (list (first payload))))
               (told (and (%proper-list-p named)
                          (mapcar (lambda (index) (%key-at node keys index)) named))))
          (values (cons (if (eq event :select) told (first told)) (rest payload))
                  (or (not (%proper-list-p named))
                      (and (member nil told) t)))))))

(defun %pointer-kind (event payload)
  "The KIND of a :POINTER EVENT, or NIL when EVENT is something else."
  (and (eq event :pointer) (consp payload) (first payload)))

(defun %event-message (mirror handle event payload &key press-leave)
  "What UI-DISPATCH does with EVENT on the node HANDLE (not 0) of MIRROR ->
(values kind message prop). KIND: NIL (dropped: not mounted, disabled, no
handler), :QUIT (the :close of the only window root, which has no handler),
:MESSAGE with the message it sends and PROP, the prop whose echo it records
(or NIL), or (slice UN) :STATE for an event that reports a view-owned prop:
PROP is that prop, MESSAGE the message when the node has a handler, else
NIL. PRESS-LEAVE: the node heard a :pointer :down and this is its :leave, which
is delivered even when the node is disabled or hidden by now."
  (let ((e (%mirror-node mirror handle)))
    (when e
      (let ((node (mnode-node e)))
        (cond ((and (not press-leave)
                    (or (null (%current-prop mirror e :enabled))
                        ;; ui-protocol#61: hidden, or inside a disabled or hidden node
                        (%inactive mirror e)))
               nil)
              ((and (eq event :drop-text) (not (%dropped-text-p payload))) nil)
              ((and (eq event :button) (typep node 'alert))
               (let ((handler (cdr (assoc (first payload) (alert-buttons node) :test #'equal))))
                 (and handler (values :message handler nil))))
              ((and (eq event :close) (typep node 'window)
                    (null (node-handler node :close))
                    (%only-window-root-p mirror e))
               :quit)
              (t
               (let ((handler (node-handler node event))
                     (owned (and payload (%owned-prop node event))))
                 (cond (owned
                        (values :state
                                (and handler (append (%ensure-list handler) payload))
                                owned))
                       (handler
                        (values :message
                                (if payload (append (%ensure-list handler) payload) handler)
                                (and payload (%reported-prop node event))))))))))))

(defun %shown-message (mirror handle event payload)
  "The message of %EVENT-MESSAGE as a condition or the log may show it, when it
holds what a secret node does not tell; else NIL. Of a secret node's own event:
the handler's first word and :REDACTED. Of the :submit of a form with a secret
node in it, and of the :drop of something dragged from a secret node: the
handler and :REDACTED."
  (let* ((mnode (%mirror-node mirror handle))
         (handler (and mnode (%ensure-list (node-handler (mnode-node mnode) event)))))
    (flet ((secret-p (mnode) (%secrecy mirror mnode)))
      (cond ((null mnode) nil)
            ((secret-p mnode)
             (and (or payload (rest handler))
                  (append (and handler (symbolp (first handler)) (list (first handler)))
                          (list :redacted))))
            ;; from another program: nobody knows what is in it
            ((eq event :drop-text) (append handler (list :redacted)))
            ((and payload
                  (case event
                    (:submit (cl:some #'secret-p (%subtree-mnodes mnode)))
                    ;; the source is not in the event: any secret node that
                    ;; drags this
                    (:drop (loop for source being the hash-values of (mirror-index mirror)
                                   thereis (and (first payload)
                                                (equal (first payload)
                                                       (%current-prop mirror source :drag))
                                                (secret-p source))))))
             (append handler (list :redacted)))))))

(defun %sender-class (run)
  "UI thread, slice UV: the class of the mirror the event UI-DISPATCH is given
names a node of: that of the sending view when it is shown a class mirror,
else NIL, the run's own."
  (let ((view (and *%view* (%find-view run *%view*))))
    (and view (%view-mclass view))))

(defun %owe (run handle prop value source class)
  "UI thread, slice UV: SOURCE (a view id, or :DISPLAY) reported VALUE for PROP
of the node HANDLE of the mirror of CLASS. Kept until the next commit, one
per node and prop: the last report."
  (setf (%run-owed run)
        (append (remove-if (lambda (owed)
                             (and (eql (first owed) handle) (eq (second owed) prop)))
                           (%run-owed run))
                (list (list handle prop value source class)))))

(defun %ruled-event-p (node event)
  "Slice UN: do the event rules judge EVENT on NODE whoever sends it, also the
backend's own display and an agent that names no :COMMIT? A :select that
reports :SELECTED (a node with the selection model: TABS reports :ACTIVE and
stays 0.1.0's), a :drop on a node that is no WINDOW (a window's is the
platform's file drop, 0.1.0's) and (0.18.0) a new value of a :READ-ONLY node.
The one test for %DISPLAY-REFUSED-P and %ACT-PERFORM, so the two ways in cannot
differ. Every other event is judged as in 0.7.0: a view's, and an agent's that
names what it read."
  (or (and (eq event :select) (eq (%reported-prop node :select) :selected))
      (and (eq event :drop) (not (typep node 'window)))
      (and (%ext-prop node :read-only) (%reported-prop node event) t)))

(defun %display-refused-p (run handle event payload told)
  "UI thread: is EVENT on HANDLE the display's own (no view's, no agent's: they
were judged before UI-DISPATCH), one the rules judge for the display too
(%RULED-EVENT-P), and refused by the run's event rules? It was made at
*UI-DISPLAY-COMMIT*. TOLD: %ROWS-TOLD of PAYLOAD. A :drop whose *UI-DROP-SOURCE* is
the handle of no mounted node is refused before a rule sees it (ui-protocol#110)."
  (and (null *%view*)
       (null *%ticket*)
       (let ((mnode (%mirror-node (%run-mirror run) handle))
             (source (and (eq event :drop) *ui-drop-source*)))
         (or (and (integerp source) (null (%mirror-node (%run-mirror run) source)))
             (and mnode
                  (%ruled-event-p (mnode-node mnode) event)
                  (%refusal run :display
                            (%event-facts run :display :display handle event
                                          (or *ui-display-commit* (%run-commit run))
                                          payload :told told :source source)))))
       t))

(defun %warn-of-dropped-text (run mirror handle)
  "Tell the program that a text dropped on the window HANDLE, which takes one, was refused
-> NIL."
  (let ((mnode (%mirror-node mirror handle)))
    (when (and mnode (node-handler (mnode-node mnode) :drop-text))
      (ui-backend-warn run 'ui-dispatch
                       :message (format nil "what was dropped on a window is not a text of at most ~D characters"
                                        +ui-dropped-text-limit+)))
    nil))

(defun %submit-warned-p (run mirror handle event payload)
  "UI thread: does PAYLOAD, of a :submit the display reports on the form HANDLE of MIRROR,
name no fields of it (%SUBMIT-FAULT)? The program is told by a UI-BACKEND-WARNING. A
view's was judged before UI-DISPATCH."
  (let ((fault (and (null *%view*)
                    (%submit-fault run mirror (%mirror-node mirror handle) event payload
                                   (or *ui-display-commit* (%run-commit run))))))
    (when fault
      (ui-backend-warn run 'ui-dispatch :message (%submit-fault-text run handle fault))
      t)))

(defun ui-dispatch (run handle event &rest payload)
  (%check-ui-thread run 'ui-dispatch)
  (check-type *ui-drop-source* (or null integer (eql :outside)))
  ;; what the display knew first was refused, and with it what this action made of it
  (when (and *%ticket* (null *%view*) (%ticket-refused *%ticket*))
    (return-from ui-dispatch nil))
  (let ((*%sender* (%sender run)))
    (%note-principal run *%sender*)
    (if (eql handle 0)
        (%dispatch-app run event payload)
        ;; slice UV: HANDLE names a node of the sender's mirror: the mirror
        ;; of the sending view's class (UI-DELIVER), else the run's own
        (let* ((class (%sender-class run))
               (mirror (%mirror-of run class))
               (pointer-kind (%pointer-kind event payload))
               (press-leave (and (eq pointer-kind :leave)
                                 (gethash handle (%run-pressed run)))))
          ;; TOLD: the payload for the program, a keyed table's rows by their keys
          (multiple-value-bind (told gone)
              (%rows-told run mirror (%mirror-node mirror handle) event payload
                          :commit (if *%view* *%view-commit* *ui-display-commit*)
                          :outsider (and *%view* t))
            ;; slice UN: the display's own selection or drop is judged by the
            ;; event rules, as a view's and an agent's are, and dropped when refused
            (unless (or gone (%display-refused-p run handle event payload told))
              (let ((shown (%shown-message mirror handle event told)))
                (multiple-value-bind (kind message prop)
                    (%event-message mirror handle event told :press-leave press-leave)
                  (case (if (and kind (%submit-warned-p run mirror handle event payload)) :refused kind)
                    (:quit (%quit run)
                     :quit)
                    (:state
                     ;; slice UN, a view-owned prop: no echo; the sender's view
                     ;; now shows the value, which its restoration record keeps.
                     ;; The message, when there is a handler, goes as usual
                     (%note-report run mirror handle prop t)
                     (%owned-write run (or *%view* :display) (%mirror-path mirror handle)
                                   prop (first payload))
                     (when message
                       (%send run message shown))
                     (values message :state))
                    (:message
                     (when prop
                       (%note-report run mirror handle prop nil)
                       ;; the echo: a change of the commit being made, by the sender
                       (setf (%mirror-of run class)
                             (%mirror-echo (%mirror-of run class) handle prop (first payload)))
                       (%base-echo run handle prop *%sender* *%view* (null class))
                       ;; who else is owed the value is asked with the commit, and
                       ;; only when a rule can owe it to someone
                       (when (%run-echo-ruled run)
                         (%owe run handle prop (first payload) (or *%view* :display) class)))
                     (%send run message shown)
                     (when (eq event :submit)
                       (%note-submit run handle))
                     (case pointer-kind
                       (:down (setf (gethash handle (%run-pressed run)) t))
                       ((:up :leave) (remhash handle (%run-pressed run))))
                     message)
                    ((nil)
                     (when (and (eq event :drop-text) (null *%view*) (not (%dropped-text-p payload)))
                       (%warn-of-dropped-text run mirror handle))))))))))))

(defun %display-refusal (run handle event payload)
  "UI thread: why UI-DISPATCH dropped the display's EVENT on HANDLE, a keyword."
  (if (%mirror-node (%run-mirror run) handle)
      (or (%refusal run :display
                    (%event-facts run :display :display handle event (%run-commit run) payload))
          :no-handler)
      :missing))

(defun ui-dispatch-display (run handle event &rest payload)
  (let ((ticket (and (null *%view*) *%ticket*))
        (*%view* nil))
    (cond ((let ((*%ticket* nil))
             (multiple-value-bind (message kind) (apply #'ui-dispatch run handle event payload)
               (or message (eq kind :state))))
           t)
          (t (when ticket
               (setf (%ticket-refused ticket) (%display-refusal run handle event payload)))
             nil))))
