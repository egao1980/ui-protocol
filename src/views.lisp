(in-package #:ui-protocol)

;;; Commits, views, links and a view's events (slice UD; brief: "UD contract",
;;; with "Async and distributed" and "Offline and reconnect" behind it).
;;;
;;; UD keeps one mirror and one op stream per run. This file is what the run
;;; knows about its views: who is attached, the state of each link, what a
;;; view that fell behind needs, and what became of every event a view sent.
;;; A run nobody attaches a view to does none of it. The decisions (ops or
;;; tree, what is refused and why, the offline rule, which requests a detach
;;; cancels) are rule sets: src/rules.lisp.
;;;
;;; ---- Commits ----
;;; (ui-run-commit run) any thread -> 0 before the first mount, 1 for the first
;;;   mount, one more for each later reconcile that has ops (a batch without
;;;   ops is not a commit, nor is the quit). The number is already the new one
;;;   when BACKEND-COMMIT is called. The run keeps the ops of its last
;;;   :COMMIT-HISTORY commits (default 32; 0 keeps none).
;;; (ui-resync run commit) UI thread -> (values kind ops current): what a view
;;;   that has COMMIT needs to reach the current commit. :OPS and the ops of
;;;   every commit after COMMIT, in order (none when COMMIT is current), while
;;;   the run keeps those commits. Else :TREE and the whole tree: the ops of a
;;;   first mount of the current tree (creates and inserts, in the
;;;   reconciler's order), with the run's handles and the current props,
;;;   echoed values included. COMMIT NIL, or a number the run never reached,
;;;   gets the tree. The ops are fresh lists.
;;;
;;; ---- Views ----
;;; A view is (id class link) in the run: bookkeeping, not a mirror. The id is
;;; an integer, a string or a symbol (not NIL; ids go into facts, so no symbol
;;; that reads as a logic variable); the class defaults to :FULL; the link is
;;; :CONNECTED or :AWAY. A view the run gave up on is forgotten: its link
;;; reads :DETACHED, as does that of an id the run never had. The backend's
;;; own display is not a view. All of these are UI-thread operations
;;; (UI-WRONG-THREAD elsewhere):
;;; (ui-attach-view run &key id class) -> id. A new :CONNECTED view; the
;;;   default id is the smallest positive integer the run has not used as a
;;;   view id, and an id is never used again. An id the run has: that view
;;;   comes back (as UI-VIEW-BACK), with the class it had.
;;; (ui-view-away run view) -> :AWAY, or NIL when it was away already.
;;; (ui-view-back run view) -> :CONNECTED, or NIL when it was connected.
;;; (ui-detach-view run view) -> :DETACHED: closed on purpose, or timed out.
;;;   These three signal UI-UNKNOWN-VIEW for a view the run does not have,
;;;   with the restart USE-VALUE (another view id).
;;; (ui-view-link run view) -> :CONNECTED, :AWAY or :DETACHED.
;;; (ui-views run) -> a fresh list of (:id :class :link), in attach order.
;;; After each transition, in this order: (backend-view-link backend run view
;;; link) with the new link; then, for each active (view-event m)
;;; subscription, the message (append (ensure-list m) (list kind view class))
;;; is queued, KIND :attach, :away, :back or :detach. A transition that
;;; changes nothing does neither. Link reports and cancel forms are the run's
;;; messages: *UI-EVENT-VIEW* is NIL for them.
;;;
;;; ---- Giving a view up ----
;;; :AWAY-TIMEOUT seconds on the run (NIL: away is for ever): each away
;;; schedules a detach through BACKEND-SCHEDULE, on the backend's clock; back
;;; and detach cancel it, and a timer that fires late does nothing. When a
;;; detach leaves the run with no view, each pending request (a mounted ALERT
;;; with :ON-CLOSE, a mounted FILE-CHOOSER with :ON-CANCEL) gets the cancel
;;; form of its message, (append (ensure-list handler) '(:cancelled
;;; :detached)), in tree order, after the :detach report. A request still
;;; mounted is cancelled again the next time the last view goes. A run that
;;; never had a view cancels nothing.
;;;
;;; ---- Events of a view ----
;;; (ui-deliver run view events) UI thread -> one result per event, in order.
;;;   An event: (:id I :commit C :handle H :event NAME :payload LIST); :COMMIT
;;;   NIL or absent is the current commit, :PAYLOAD absent is none. A result:
;;;   (:id I :status :applied) or (:id I :status :refused :reason R).
;;;   - At most once: the result of each (view, id) is kept until the view is
;;;     given up on; an id seen before gets that result again and is not
;;;     applied again, in a later send or in the same one.
;;;   - Applied: the event rules refused nothing and the event went through
;;;     UI-DISPATCH (the echo recorded, the message queued; nothing runs until
;;;     the next batch). While UI-UPDATE handles that message *UI-EVENT-VIEW*
;;;     is the view's id; *UI-EVENT-ORIGIN* is :USER.
;;;   - Refused: the reason of the lowest rank the event rules derive. The
;;;     default ones: :gone, :stale, :disabled, :no-handler. An event the
;;;     rules let through that UI-DISPATCH still drops (a program's rule set
;;;     without the default rules) is refused, :no-handler.
;;;   - A view the run does not have: (:id I :status :refused :reason
;;;     :detached) for every event, a result and not a condition.
;;;   - An :AWAY view that sends is back first.
;;;   A malformed event (an id that is not a logic constant, a handle that is
;;;   not an integer) is the caller's bug: TYPE-ERROR.
;;; UI-DISPATCH itself is unchanged.

;;; ---- Slice UR (0.5.0), all additions: the 0.4.0 plists keep their keys ----
;;; (ui-attach-view run &key id class principal): PRINCIPAL is who the view
;;;   acts for: a string (a person's name), (:person NAME) or (:agent NAME);
;;;   NIL is (:person "view-ID"). Anything else: TYPE-ERROR. A view that
;;;   comes back keeps its principal. An id the run gave up on is never
;;;   attached again: UI-UNKNOWN-VIEW, with the restart USE-VALUE (another id).
;;; (ui-view-principal run view) -> the principal (KIND NAME), or NIL for a
;;;   view the run does not have.
;;; An event of UI-DELIVER may also carry :QUEUED T (it waited in an outbox)
;;; and :SAW VALUE (the value of the prop it reports that the sender saw when
;;; it made the event). Both are facts of the event; the stale rule
;;; (src/rules.lisp header) says what they mean. While UI-UPDATE handles an
;;; applied event's message *UI-EVENT-PRINCIPAL* is the view's principal, also
;;; when the event arrives while an agent's action is being performed
;;; (*UI-EVENT-ORIGIN* is :USER then, not :AGENT).
;;; (ui-explain run view id) UI thread -> (values explanation proof), or NIL
;;;   for an id the view never sent. The explanation: the result's keys, then
;;;   :TEXT (UI-REFUSAL-TEXT's, "applied" for an applied event), and for a
;;;   refused one :BECAUSE (the base facts the proof rests on) and, when the
;;;   event reports a value, :CURRENT (the current one; :REDACTED for a
;;;   :SECRET node; for a :READ-ONLY refusal also the value this view owns). The proof is logic-protocol's, of (:refused ID RANK
;;;   REASON); NIL for an applied event. Made when the event was judged, kept
;;;   as long as the result.
;;; (ui-refusal-text reason because run) -> the text, a generic function a
;;;   program adds methods to (src/rules.lisp).
;;; An empty UI-DELIVER brings an :AWAY view back like any other.

;;; ---- Slice UV (0.7.0), all additions: several views per run ----
;;; (ui-attach-view run &key id class principal root transport)
;;;   CLASS: a view whose class the program lists (UI-VIEW-CLASSES) and that
;;;   is not the run's own is shown the mirror of its class (src/frames.lisp);
;;;   any other class is a label, as in UD.
;;;   ROOT: a key path of the view's mirror (a proper, non-empty list, else
;;;   TYPE-ERROR), or NIL. The view is shown the node mounted there as its one
;;;   root; no node there, an empty tree, and the view waits.
;;;   TRANSPORT: a UI-TRANSPORT or NIL (else TYPE-ERROR): the view is pushed
;;;   its frames (src/transport.lisp).
;;;   The attach is the action "read" on the root for the run's :VIEW-ACCESS
;;;   policy, with the context (run NAME) (view-class CLASS) (principal NAME)
;;;   (kind KIND). Anything but a permit: UI-VIEW-DENIED, with the restart
;;;   USE-VALUE (another root, asked again); nothing is attached.
;;;   A live id that attaches again is back, with what it had.
;;; (ui-view-root run view) -> the key path, or NIL (also for a view the run
;;;   does not have). (ui-view-transport run view) -> the transport, or NIL.
;;; (ui-resync run commit &key view) -> (values kind ops current). Without
;;;   VIEW it is 0.5.0's. With VIEW (an id the run has, else UI-UNKNOWN-VIEW):
;;;   the ops of the view's mirror, inside its root, with the reported values
;;;   the view is owed and without those it reported. Every connected view is
;;;   owed one frame per commit, also with no op. A run that has ended answers
;;;   (values :end nil N).
;;; (ui-view-back run view &key commit): COMMIT is the commit the view says it
;;;   has; a view with a transport is pushed what it missed since, else since
;;;   the last frame the run handed to the transport.
;;; An event of a view names a handle of the view's own tree. The run assumes
;;; (:outside ID) for a node that is mounted elsewhere (refused :gone) and
;;; (:denied ID) when the :VIEW-ACCESS policy does not permit the event: the
;;; action is its name ("click"), the resource the node's path, the context
;;; the attach's with (role ROLE). An :ask refuses too: nobody is there to ask.
;;; A request is cancelled when a detach leaves no view that shows its node.
;;; A run that ends gives its views up (%END-VIEWS, src/frames.lisp).
;;; Secrets (0.12.0, #65): the ops for a view hold no value of a secret node
;;; (%WITHOUT-SECRETS, src/frames.lisp); UI-RESYNC without VIEW, the display's
;;; own, does.

;;; ---- Resync ----

(defun %mount-ops (mirror &optional root skip)
  "The ops of a first mount of MIRROR's tree, in the reconciler's order, with
the mirror's handles and the current props (echoed values included). ROOT
(slice UV, an mnode of MIRROR): of the subtree under it alone, ROOT inserted
at 0 as the one root. SKIP (with ROOT; a function of a handle, or NIL): the
nodes below ROOT it is true for are left out, each with what is below it; the
indices are those of the children that are mounted."
  (let ((ops '()))
    (labels ((build (mnode)
               (let ((h (mnode-handle mnode))
                     (i 0))
                 (push (list :create h (mnode-class mnode)
                             (loop for (prop . nil) in (mnode-props mnode)
                                   collect (cons prop (%current-prop mirror mnode prop))))
                       ops)
                 (dolist (child (mnode-children mnode))
                   (unless (and skip (funcall skip (mnode-handle child)))
                     (build child)
                     (push (list :insert h (mnode-handle child) i) ops)
                     (incf i))))))
      (cond (root
             (build root)
             (push (list :insert 0 (mnode-handle root) 0) ops))
            (mirror
             (loop for root in (mirror-roots mirror)
                   for i from 0
                   do (build root)
                      (push (list :insert 0 (mnode-handle root) i) ops)))))
    (nreverse ops)))

(defun %ops-since (run commit)
  "The ops of RUN's kept commits after COMMIT, in order (fresh lists)."
  (loop for (n . ops) in (reverse (%run-commit-log run))
        when (> n commit)
          append (copy-tree ops)))

(defun ui-resync (run commit &key view)
  (%check-ui-thread run 'ui-resync)
  (check-type commit (or null integer))
  (cond ((%run-ended-p run)
         ;; the run gave its views up: (:end nil N) for everyone, but for a
         ;; view it is giving up right now, which is owed the ops that empty
         ;; what it shows (a backend that asks from BACKEND-VIEW-LINK)
         (values :end
                 (and view (copy-tree (cdr (assoc view (%run-end-frames run)
                                                  :test #'equal))))
                 (%run-commit run)))
        ((null view)
         ;; 0.5.0: the run's own mirror, what the display was given
         (let ((kind (%resync-kind run commit)))
           (values kind
                   (if (eq kind :ops)
                       (%ops-since run commit)
                       (copy-tree (%mount-ops (%run-mirror run))))
                   (%run-commit run))))
        (t (%view-resync run (%known-view run view) commit))))

;;; ---- Views and links ----

(defstruct (%view (:constructor %make-view (id class principal
                                               &optional root transport mclass (since 0))))
  "A view of a run. PRINCIPAL: (KIND NAME), who it acts for. TIMER, STAMP: the
away timer's token and the cell that names this away (a timer whose stamp is
no longer the view's does nothing). RESULTS: event id -> the result it got.
EXPLANATIONS: event id -> (explanation . proof), made when the event was
judged. JUDGED: the event ids in the order they were first judged, newest
first (slice UT). All three go with the view. Slice UV: ROOT, the key path of
the subtree it is shown, or NIL; TRANSPORT, what it is pushed its frames
through, or NIL; MCLASS, the class of the mirror it is shown when that is not
the run's own; SINCE, the commit it attached at: no op before it was made for
this view; PUSHED, the commit of the last frame handed to its transport;
DOOMED: the restart DETACH-VIEW asked for it to be given up, done when the run
is through with what it is doing."
  id class principal (link :connected) (timer nil) (stamp nil)
  (results (make-hash-table :test 'equal))
  (explanations (make-hash-table :test 'equal))
  (judged '())
  root transport mclass since (pushed nil) (doomed nil)
  ;; the backend's clock when the view went away, or NIL (0.28.0)
  (away-since nil))

(deftype %view-designator ()
  '(and (or integer string symbol) (not null) (satisfies stack-logic:logic-constant-p)))

(defun %find-view (run id)
  (find id (%run-views run) :key #'%view-id :test #'equal))

(defun %view-links (run)
  "(id . link) of the views RUN has not given up on, in attach order."
  (loop for view in (%run-views run)
        collect (cons (%view-id view) (%view-link view))))

(defun %gave-up-p (run id)
  "Did RUN have a view ID that it gave up on (an id is not used again)?"
  (and (gethash id (%run-used-view-ids run))
       (not (%find-view run id))))

(defun %known-view (run id)
  "The view ID of RUN, or UI-UNKNOWN-VIEW with the restart USE-VALUE. The
condition says whether RUN gave the id up or never saw it (ui-protocol#32)."
  (loop
    (let ((view (%find-view run id)))
      (when view
        (return view))
      (restart-case (error 'ui-unknown-view :run run :view id
                                            :gave-up (%gave-up-p run id))
        (use-value (other)
          :report "Use another view id."
          :interactive (lambda ()
                         (format *query-io* "View id (evaluated): ")
                         (force-output *query-io*)
                         (list (eval (read *query-io*))))
          (setf id other))))))

(defun %link-told (run view link)
  "UI thread: VIEW has LINK now. Tell the backend, then the view's transport
(slice UV), and keep the view's facts -> the keys of what changed, for
%REVALIDATE. No message, no frame, no decision."
  (%backend-op run 'backend-view-link run (%view-id view) link)
  (let ((transport (%view-transport view)))
    (when (and transport
               (eq :detach (%transport-call run transport (%view-id view)
                                            'transport-link link))
               (not (eq link :detached)))
      (setf (%view-doomed view) t)))
  (%view-link-facts run view link))

(defun %link-changed (run view kind link &optional commit)
  "UI thread, after VIEW's transition KIND to LINK: tell the backend and the
view's transport, keep the view's facts (slice UL), push the frame a view
with a transport is owed (slice UV: the tree at the attach; what it missed
when it is back, from COMMIT, else from the last frame it was handed), hand
the backend the view's restoration record when the view is there to take it
(attached, or back), queue the report for each VIEW-EVENT subscription, then
decide again the chooses that read what changed (src/choose.lisp) -> LINK."
  (let ((changed (%link-told run view link)))
    (when (member kind '(:attach :back))
      (%push-link-frame run view kind commit)
      (%hand-restoration run (%view-id view)))
    ;; a link report is the run's own message, whoever is on the stack
    (let ((*%view* nil)
          (*%ticket* nil)
          (*%sender* nil))
      (dolist (entry (%run-subscriptions run))
        (destructuring-bind (subscription-kind &rest args) (car entry)
          (when (eq subscription-kind :view-event)
            (ui-send (append (%ensure-list (first args))
                             (list kind (%view-id view) (%view-class view)))
                     run)))))
    (%revalidate run changed (%view-principal view) (%view-id view)))
  ;; the restart DETACH-VIEW of a transport error on the way
  (%reap-doomed run)
  link)

(defun %disarm-away-timer (run view)
  (let ((token (%view-timer view)))
    (setf (%view-timer view) nil
          (%view-stamp view) nil)
    (when token
      (%backend-op run 'backend-cancel-scheduled token))))

(defun %arm-away-timer (run view)
  "VIEW went away: when RUN has an :AWAY-TIMEOUT, give it up after that long on
the backend's clock, unless it is back, or away again, by then."
  (let ((seconds (ui-run-away-timeout run)))
    (when seconds
      (let ((stamp (list view)))
        (setf (%view-stamp view) stamp
              (%view-timer view)
              (%backend-op run 'backend-schedule seconds
                           (lambda ()
                             ;; the backend runs it on the UI thread; UI-CALL
                             ;; hops for one that does not
                             (ui-call (lambda () (%away-expired run view stamp))
                                      :run run))))))))

(defun %stop-away-timers (run)
  "RUN ends: no away timer is left behind."
  (dolist (view (%run-views run))
    (%disarm-away-timer run view)))

(defun %cancel-requests (run view)
  "UI thread, after the :detach report of VIEW: the cancel form of each request
the rules say is cancelled, in tree order."
  (let ((*%view* nil)
        (*%ticket* nil)
        (*%sender* nil))
    (loop for (handle event) in (%cancel-set run (%view-id view))
          for mnode = (%mirror-node (%handle-mirror run handle) handle)
          do (ui-send (append (%ensure-list (node-handler (mnode-node mnode) event))
                              '(:cancelled :detached))
                      run))))

(defun %give-up (run view)
  "UI thread: RUN forgets VIEW -> :DETACHED. Slice UV: the mirror of its class
goes with the last view of the class, after the cancels."
  (setf (%run-views run) (remove view (%run-views run)))
  (%disarm-away-timer run view)
  (setf (%view-link view) :detached)
  (%link-changed run view :detach :detached)
  (%forget-view-typings run (%view-id view))
  (%cancel-requests run view)
  (%drop-unused-mirror run (%view-mclass view))
  :detached)

(defun %away-expired (run view stamp)
  (when (and (%run-live-p run)
             (eq stamp (%view-stamp view))
             (eq :away (%view-link view))
             (member view (%run-views run)))
    ;; the timer fired: there is nothing to cancel
    (setf (%view-timer view) nil)
    (%give-up run view)))

(defun %away (run view)
  (unless (eq :away (%view-link view))
    ;; the timer first: a backend that cannot schedule signals before
    ;; anything changed
    (%arm-away-timer run view)
    (setf (%view-link view) :away
          (%view-away-since view) (backend-clock (ui-run-backend run)))
    (%link-changed run view :away :away)))

(defun %back (run view &optional commit)
  (unless (eq :connected (%view-link view))
    (%disarm-away-timer run view)
    (setf (%view-link view) :connected
          (%view-away-since view) nil)
    (%link-changed run view :back :connected commit)))

(defun %next-view-id (run)
  (loop for n from 1
        unless (gethash n (%run-used-view-ids run))
          return n))

(defun %principal (designator view-id)
  "DESIGNATOR -> a principal (KIND NAME): a string names a person; a list (kind
name) with kind :person or :agent is taken as it is; NIL is the view itself,
(:person \"view-ID\"). Anything else is a TYPE-ERROR."
  (typecase designator
    (null (list :person (format nil "view-~A" view-id)))
    (string (list :person designator))
    ((cons (member :person :agent) (cons string null)) (copy-list designator))
    (t (error 'type-error
              :datum designator
              :expected-type '(or null string
                               (cons (member :person :agent) (cons string null)))))))

(defun %view-context (run view-class principal)
  "The context of a :VIEW-ACCESS request (slice UV): (run NAME), (view-class
CLASS), (principal NAME), (kind KIND)."
  (list (list 'run (ui-run-name run))
        (list 'view-class view-class)
        (list 'principal (second principal))
        (list 'kind (first principal))))

(defun %attach-root (run asked class principal root)
  "UI thread, slice UV: a view of CLASS for PRINCIPAL asks to attach to RUN
under ROOT (a key path, or NIL: the whole tree); ASKED is the id it asked
for, or NIL -> the root it may attach under. The attach is the action
\"read\" on the root for the run's :VIEW-ACCESS policy; anything but a permit
is UI-VIEW-DENIED, with the restart USE-VALUE: another root, asked again."
  (loop
      (unless (and (listp root) (null (cdr (last root))))
        (error 'type-error :datum root :expected-type '(or null (and list (not null)))))
      (let ((decision (%decide run "read" root nil
                               :policy (%run-view-policy run)
                               :context (%view-context run class principal))))
        (when (eq :permit (stack-policy:decision-effect decision))
          (return (copy-list root)))
        (restart-case (error 'ui-view-denied :run run :view asked :decision decision)
          (use-value (other)
            :report "Attach under another root."
            :interactive (lambda ()
                           (format *query-io* "Root, a key path (evaluated): ")
                           (force-output *query-io*)
                           (list (eval (read *query-io*))))
            (setf root other))))))

(defun ui-attach-view (run &key id (class :full) principal root transport)
  (%check-ui-thread run 'ui-attach-view)
  (check-type class symbol)
  (check-type transport (or null ui-transport))
  (loop
    ;; :DISPLAY names the backend's own display in the restoration functions,
    ;; so it is not a view id (ui-protocol#39): a view under it would be
    ;; handed the display's record, and its reports would replace it
    (check-type id (or null (and %view-designator (not (eql :display)))))
    (let ((view (and id (%find-view run id))))
      (cond (view
             ;; the same view, back, with the class and the principal it had
             (if (eq :connected (%view-link view))
                 ;; a reload: no transition, and the view holds nothing any more
                 (%hand-restoration run id)
                 (%back run view))
             (return id))
            ((and id (gethash id (%run-used-view-ids run)))
             ;; given up on: an id is never used again in a run
             (restart-case (error 'ui-unknown-view :run run :view id :gave-up t)
               (use-value (other)
                 :report "Attach under another view id."
                 :interactive (lambda ()
                                (format *query-io* "View id (evaluated): ")
                                (force-output *query-io*)
                                (list (eval (read *query-io*))))
                 (setf id other))))
            (t
             (let* ((asked id)
                    (id (or id (%next-view-id run)))
                    (principal (%principal principal id))
                    ;; slice UV: the run's :VIEW-ACCESS, asked before anything
                    ;; is attached; USE-VALUE asks again with another root
                    (root (%attach-root run asked class principal root))
                    (mclass (%attach-mirror run class))
                    (view (%make-view id class principal root transport mclass
                                      (%run-commit run))))
               (setf (gethash id (%run-used-view-ids run)) t
                     (%run-views run) (append (%run-views run) (list view)))
               (%note-principal run (%view-principal view))
               (%link-changed run view :attach :connected)
               (return id)))))))

(defun ui-view-principal (run view)
  (%check-ui-thread run 'ui-view-principal)
  (let ((view (%find-view run view)))
    (and view (copy-list (%view-principal view)))))

(defun ui-view-transport (run view)
  "UI thread: the transport VIEW, a view id of RUN, was attached with, or NIL:
none, or no such view."
  (%check-ui-thread run 'ui-view-transport)
  (let ((view (%find-view run view)))
    (and view (%view-transport view))))

(defun ui-view-root (run view)
  "UI thread: the key path of the subtree VIEW, a view id of RUN, is shown (a
fresh list), or NIL: every root, or no such view."
  (%check-ui-thread run 'ui-view-root)
  (let ((view (%find-view run view)))
    (and view (copy-list (%view-root view)))))

(defun ui-view-away (run view)
  (%check-ui-thread run 'ui-view-away)
  (%away run (%known-view run view)))

(defun ui-view-back (run view &key commit)
  (%check-ui-thread run 'ui-view-back)
  (check-type commit (or null integer))
  (%back run (%known-view run view) commit))

(defun ui-detach-view (run view)
  (%check-ui-thread run 'ui-detach-view)
  (%give-up run (%known-view run view)))

(defun ui-view-link (run view)
  (%check-ui-thread run 'ui-view-link)
  (let ((view (%find-view run view)))
    (if view (%view-link view) :detached)))

(defun ui-views (run)
  (%check-ui-thread run 'ui-views)
  (loop for view in (%run-views run)
        collect (list :id (%view-id view) :class (%view-class view)
                      :link (%view-link view))))

;;; ---- Events of a view ----

(defun %sender-facts (run view id handle name holds)
  "UI thread, slice UV: what RUN assumes about the sender of the event ID
(NAME on the node HANDLE) of VIEW. HOLDS: is the node in the view's own tree?
(:outside ID) for a node another tree of the run has; (:denied ID) when the
run's :VIEW-ACCESS policy does not permit the event on a node the view shows:
the action is the event's name, the resource the node's path, the context the
view's with (role ROLE); (:inactive ID REASON BY) for a node that is hidden, or
inside the node BY that is disabled or hidden (ui-protocol#61). A node no tree
has gets none of them: it is :gone by the rules."
  (cond (holds
         (let* ((mirror (%view-mirror run view))
                (mnode (%mirror-node mirror handle))
                (decision (%decide run (string-downcase name)
                                   (%mirror-path mirror handle)
                                   (node-role (mnode-node mnode))
                                   :policy (%run-view-policy run)
                                   :context (%view-context run (%view-class view)
                                                           (%view-principal view)))))
           (multiple-value-bind (reason by) (%inactive mirror mnode)
             (append (unless (eq :permit (stack-policy:decision-effect decision))
                       (list (list :denied id)))
                     ;; its own :enabled is a standing fact
                     (when (and reason (not (and (eq reason :disabled) (eql by handle))))
                       (list (list :inactive id reason by)))))))
        ((%handle-mirror run handle)
         (list (list :outside id)))))

(defun %secret-event-p (mirror handle name)
  "Does the event NAME of the node HANDLE of MIRROR report the value of a secret
node?"
  (let ((mnode (and mirror (%mirror-node mirror handle))))
    (and (%secrecy mirror mnode)
         (member (%reported-prop (mnode-node mnode) name) +secret-props+))))

(defun %judge-and-apply (run view event)
  "UI thread: EVENT (a plist) of VIEW, which RUN has -> (values result
explanation proof). The result is 0.4.0's; the explanation is what UI-EXPLAIN
gives for it. Slice UV: the handle names a node of the view's own tree (its
mirror, under its root). A node that is mounted but not there is assumed
(:outside ID); for a node that is, the run's :VIEW-ACCESS policy is asked, and
anything but a permit is assumed (:denied ID). The rules refuse on both.
Slice UN: a :drop may carry :SOURCE, the handle of the node dragged; an event
on a view-owned prop is applied with or without a handler."
  (destructuring-bind (&key id commit handle ((:event name)) payload queued
                         ((:saw saw) nil saw-p) source)
      event
    (check-type id (satisfies stack-logic:logic-constant-p))
    (check-type commit (or null integer))
    (check-type handle integer)
    (check-type name (and symbol (not null)))
    (check-type payload list)
    (check-type source (or null integer))
    (let* ((view-id (%view-id view))
           (principal (%view-principal view))
           (commit (or commit (%run-commit run)))
           (holds (%view-holds-p run view handle))
           (mirror (and holds (%view-mirror run view)))
           (mnode (and mirror (%mirror-node mirror handle)))
           (edited (and mnode payload (eq name :submit)
                        (%submit-edits run view-id mirror mnode payload commit)))
           (fault (%submit-fault run mirror mnode name payload commit)))
      ;; ui-protocol#110: a drop from a node the view does not have. Refused here, before
      ;; a rule or the update sees it: no rule could tell where it came from
      (when (and source (eq name :drop) (not (%view-holds-p run view source)))
        (let ((result (list :id id :status :refused :reason :gone))
              (because (list (list :event id view-id handle name commit) (list :source-gone id))))
          (return-from %judge-and-apply
            (values result
                    (append result (list :text (ui-refusal-text :gone because run) :because because))
                    nil))))
      (multiple-value-bind (told gone)
          ;; TOLD: the payload for the program, a keyed table's rows by their keys
          (%rows-told run mirror mnode name payload :commit commit :outsider t)
        (multiple-value-bind (facts target)
            (apply #'%event-facts run view-id id handle name commit
                   payload :told told :author (second principal) :queued queued :mirror mirror
                   :source source :edited (mapcar #'mnode-handle edited)
                   ;; no view is told a secret (0.12.0), so what it saw says
                   ;; nothing: such an event is judged by its commit
                   (and saw-p (not (%secret-event-p mirror handle name)) (list :saw saw)))
          (setf facts (append facts (%sender-facts run view id handle name holds)
                              (and (eq :agent (first principal))
                                   (%filling-facts run id mirror mnode name))))
          (multiple-value-bind (reason rank facts)
              (%judge run id facts
                      (lambda ()
                        (multiple-value-bind (kind message)
                            (and (not (or gone fault)) (%event-message mirror handle name told))
                          (and (eq kind :message)
                               (%trial run message :view view-id :principal principal
                                                   :shown (%shown-message mirror handle name told))))))
            (flet ((refused (reason because proof)
                     (let ((result (list :id id :status :refused :reason reason)))
                       (values result
                               (append result
                                       (list :text (ui-refusal-text reason because run)
                                             :because because)
                                       (cond (target
                                              (list :current (%shown-value run handle target)))
                                             ((not (eq reason :read-only)) nil)
                                             (edited
                                              (list :current (%submit-current run view-id mirror
                                                                              mnode edited)))
                                             (t
                                              (list :current (%shown-field-value
                                                              run view-id mirror mnode
                                                              (%owned-prop (mnode-node mnode)
                                                                           name))))))
                               proof))))
              (cond (reason
                     (multiple-value-bind (because proof)
                         (%explain-refusal run id reason rank facts)
                       (refused reason because proof)))
                    (fault (refused :submit (list (first facts) (list* :submit-fault id fault)) nil))
                    ((and (eq name :drop-text) (not (%dropped-text-p payload)))
                     (refused :drop-text (list (first facts)) nil))
                    ;; a row of a keyed table whose record is gone since COMMIT
                    (gone (refused :stale (list (first facts) (list :row-gone id)) nil))
                    ;; the view's event, also inside an agent's action (the
                    ;; ticket of BACKEND-PERFORM is not the view's)
                    ((let ((*%view* view-id)
                           (*%view-commit* commit)
                           (*%ticket* nil))
                       (multiple-value-bind (message kind)
                           (apply #'ui-dispatch run handle name payload)
                         ;; :state: a view-owned prop changed, message or not
                         (or message (eq kind :state))))
                     (let ((result (list :id id :status :applied)))
                       (values result (append result (list :text "applied")) nil)))
                    ;; let through by the rules, dropped by UI-DISPATCH all the same
                    (t (refused :no-handler (list (first facts)) nil))))))))))

(defun ui-deliver (run view events)
  (%check-ui-thread run 'ui-deliver)
  (check-type events list)
  (let ((view (%find-view run view)))
    (cond ((null view)
           ;; a result, not a condition: a view's events always get one
           (loop for event in events
                 collect (list :id (getf event :id) :status :refused :reason :detached)))
          (t
           ;; a view that sends is back, before its events' messages
           (%back run view)
           (loop for event in events
                 for id = (getf event :id)
                 collect (copy-list
                          (or (gethash id (%view-results view))
                              (multiple-value-bind (result explanation proof)
                                  (%judge-and-apply run view event)
                                (push id (%view-judged view))
                                (setf (gethash id (%view-explanations view))
                                      (cons explanation proof)
                                      (gethash id (%view-results view)) result)))))))))

(defun ui-explain (run view id)
  (%check-ui-thread run 'ui-explain)
  (let* ((view (%find-view run view))
         (entry (and view (gethash id (%view-explanations view)))))
    (if entry
        (values (copy-tree (car entry)) (cdr entry))
        (values nil nil))))

(defun ui-view-results (run view)
  "UI thread. The results RUN remembers for the events of VIEW (a view id; one the
run does not have: UI-UNKNOWN-VIEW), in the order the events were first judged:
fresh copies of the plists UI-DELIVER returned. A resend adds none."
  (%check-ui-thread run 'ui-view-results)
  (let ((view (%known-view run view)))
    (loop for id in (reverse (%view-judged view))
          collect (copy-list (gethash id (%view-results view))))))

;;; ---- Slice UL (0.6.0): restoration records and the hand-off ----
;;;
;;; What a view holds apart from the model (a scroll offset, a caret, an open
;;; panel) is its restoration record: an alist (key-path . state), STATE a
;;; plist with keyword keys and values of readable data (the handler data
;;; rule). The run keeps one record per view designator (a view id, or
;;; :DISPLAY for the backend's own display) in an EQUAL table and never
;;; interprets it: a record is not in the mirror, the ops, the fact base or a
;;; commit, and a report causes no message, no UI-VIEW call and no commit. A
;;; record outlives its view (a hand-off from a view that is gone).
;;;
;;; (ui-report-restoration run view entries &key replace) -> the record
;;;     An entry replaces the entry of its key path, whole, in its place; a
;;;     new key path goes at the end; an entry with no state removes its key
;;;     path. :REPLACE T: ENTRIES are the record. A malformed entry is a
;;;     TYPE-ERROR and changes nothing. VIEW: :DISPLAY or a view the run has.
;;; (ui-restoration run view &key secrets) -> a fresh record, NIL when there is
;;;     none. Without the values of secret nodes for a view (0.12.0, below);
;;;     SECRETS true: with them, for the program.
;;; (ui-forget-restoration run view) -> true when there was one
;;; (ui-hand-off run from to) -> TO's record: FROM's entries laid over TO's
;;;     own; NIL, and nothing happens, when FROM has no record. FROM keeps
;;;     its record. The run moves no focus and detaches nothing.
;;; BACKEND-VIEW-RESTORATION is called with a fresh copy, only for a record
;;; that is not empty: after an attach (%LINK-CHANGED; a reload in
;;; UI-ATTACH-VIEW), after a return, after a hand-off (for TO), and for
;;; :DISPLAY once, after the first mount (%RUN-START).
;;; A re-parented node takes its entries with it (%RESTORATION-FOLLOW, from
;;; the commit): an entry at or under the old key path of a moved node gets
;;; the new path. Each entry is rewritten once, from the path it had before
;;; the commit, by the innermost moved node at or above it: when a node
;;; moves out of a node that moves too, its entries follow it, not the outer
;;; one. Entries of nodes that are removed stay.

(defun %restoration-state-p (state)
  "Is STATE a plist with keyword keys and values of readable data? The empty
state (an entry that removes) is one."
  (and (%proper-list-p state)
       (evenp (length state))
       (loop for (key value) on state by #'cddr
             always (and (keywordp key) (%handler-data-p value)))))

(defun %restoration-entry-p (entry)
  "Is ENTRY (key-path . state): a key path that is not empty, a state as
%RESTORATION-STATE-P wants it?"
  (and (consp entry)
       (consp (car entry))
       (%proper-list-p (car entry))
       (%restoration-state-p (cdr entry))))

(defun %restoration-entries (entries)
  "ENTRIES of a report, checked -> a fresh copy. Anything malformed is a
TYPE-ERROR, before a record is touched."
  (unless (%proper-list-p entries)
    (error 'type-error :datum entries :expected-type 'list))
  (dolist (entry entries)
    (unless (%restoration-entry-p entry)
      (error 'type-error :datum entry :expected-type '(satisfies %restoration-entry-p))))
  (copy-tree entries))

(defun %restoration-merge (record entries)
  "RECORD with ENTRIES put in -> a fresh list (the entries are shared): an
entry replaces the one of its key path in its place, a new key path goes at
the end, an entry with no state removes its key path."
  (let ((record (copy-list record)))
    (dolist (entry entries record)
      (let ((cell (member (car entry) record :key #'car :test #'equal)))
        (cond ((null (cdr entry))
               (setf record (remove (car entry) record :key #'car :test #'equal)))
              (cell (setf (car cell) entry))
              (t (setf record (append record (list entry)))))))))

;;; Secrets in a record (0.12.0, #65; every key since 0.16.0, #81): what a view
;;; holds of a secret node is held sealed, so the record still says so when the
;;; node is gone. The program and the backend's own display get it opened; a view
;;; never gets it, its own neither. +TOLD-STATES+ are told.

(defstruct (%sealed (:constructor %seal (value)) (:copier nil) (:predicate %sealed-p))
  "The value of a secret node in a restoration record."
  value)

(defmethod print-object ((sealed %sealed) stream)
  (print-unreadable-object (sealed stream) (write-string "secret" stream)))

(defun %unsealed (value)
  (if (%sealed-p value) (%sealed-value value) value))

(defun %map-states (function entries)
  "ENTRIES with each state (prop value ...) rebuilt from what FUNCTION, called
with key path, prop and value, returns: a list to append (fresh). An entry
with no state left is dropped."
  (loop for (path . state) in entries
        for kept = (loop for (prop value) on state by #'cddr
                         append (funcall function path prop value))
        when kept
          collect (cons (copy-list path) kept)))

(defun %secret-at-p (run view key-path)
  "Is the node at KEY-PATH of what VIEW (a view id, :DISPLAY, or a view that is
gone) shows a secret one now?"
  (let* ((view (%find-view run view))
         (mirror (if view (%view-mirror run view) (%run-mirror run))))
    (and mirror (%secrecy mirror (%mirror-lookup mirror key-path)))))

(defun %seal-entries (run view entries)
  "ENTRIES of VIEW, the values of secret nodes sealed (fresh). An entry with no
state, which removes its key path, stays."
  (loop for entry in entries
        append (if (cdr entry)
                   (%map-states (lambda (path prop value)
                                  (list prop
                                        (if (and (%hidden-state-p prop value)
                                                 (not (%sealed-p value))
                                                 (%secret-at-p run view path))
                                            (%seal value)
                                            value)))
                                (list entry))
                   (list entry))))

(defun %without-edits (run view entries)
  "ENTRIES that VIEW reports, without a new :VALUE or :CHECKED of a read-only field
(ui-protocol#96): it keeps what the record has. The display is not asked."
  (let ((shown (%find-view run view))
        (record (gethash view (%run-restoration run))))
    (flet ((kept (path prop value)
             (let* ((mirror (%view-mirror run shown))
                    (mnode (and mirror (%mirror-lookup mirror path))))
               (if (and mnode (member prop '(:value :checked)) (%owned-field-p mnode prop)
                        (cdr (assoc :read-only (mnode-props mnode))))
                   (let ((had (getf (cdr (assoc path record :test #'equal)) prop record)))
                     (if (eq had record) nil (list prop had)))
                   (list prop value)))))
      (if shown
          (loop for entry in entries
                append (if (cdr entry)
                           (%map-states #'kept (list entry))
                           (list entry)))
          entries))))

(defun %record-without-secrets (run view record)
  "RECORD of VIEW without the values of secret nodes (fresh)."
  (copy-tree
   (%map-states (lambda (path prop value)
                  (unless (or (%sealed-p value)
                              (and (%hidden-state-p prop value) (%secret-at-p run view path)))
                    (list prop value)))
                record)))

(defun %record-for (run view record &optional secrets)
  "RECORD of VIEW as it leaves the run (fresh): whole for :DISPLAY and with
SECRETS, else without the values of secret nodes."
  (if (or secrets (eq view :display))
      (copy-tree (%map-states (lambda (path prop value)
                                (declare (ignore path))
                                (list prop (%unsealed value)))
                              record))
      (%record-without-secrets run view record)))

(defun %owned-write (run view key-path prop value)
  "UI thread, slice UN: VIEW (a view id, or :DISPLAY) now shows VALUE for the
view-owned PROP of the node at KEY-PATH. The run writes that key of the node's
entry in VIEW's restoration record itself and keeps the entry's other keys: a
read and a report of the merged entry, so UL's rule that a report replaces an
entry whole stands for views."
  (let* ((table (%run-restoration run))
         (record (gethash view table))
         (state (copy-list (cdr (assoc key-path record :test #'equal)))))
    (setf (getf state prop) value)
    (setf (gethash view table)
          (%restoration-merge record (%seal-entries run view
                                                    (list (cons (copy-list key-path) state)))))))

(defun %restoration-table (records)
  "The :RESTORATION option of a run, an alist (view . record), checked as a
report is -> the EQUAL table view -> record a run keeps."
  (let ((table (make-hash-table :test 'equal)))
    (unless (%proper-list-p records)
      (error 'type-error :datum records :expected-type 'list))
    (dolist (pair records table)
      (unless (and (consp pair) (typep (car pair) '%view-designator))
        (error 'type-error :datum pair :expected-type '(cons %view-designator list)))
      (let ((record (%restoration-merge nil (%restoration-entries (cdr pair)))))
        (if record
            (setf (gethash (car pair) table) record)
            (remhash (car pair) table))))))

(defun %designated-view (run view)
  "VIEW, a view designator of RUN -> the view it has under that id, or NIL for
the backend's own display (:DISPLAY, when no view attached under that id).
Anything else: UI-UNKNOWN-VIEW, with the restart USE-VALUE."
  (or (%find-view run view)
      (if (eq view :display)
          nil
          (%known-view run view))))

(defun %hand-restoration (run view)
  "UI thread: hand the backend a fresh copy of VIEW's record, without the secrets
of a view, when it is not empty."
  (let ((record (%record-for run view (gethash view (%run-restoration run)))))
    (when record
      (%backend-op run 'backend-view-restoration run view record))))

(defun %restoration-follow (run ops old new &optional class)
  "UI thread, with a commit: OPS took a mirror OLD to NEW. In every record an
entry at or under the old key path of a node that moved to another parent
gets its new path. The moves are collected first and each entry is rewritten
once, from the path it had, by the longest old path that leads it: the entry
of a mover below another mover follows the inner one. CLASS (slice UV): the
class of the mirror, NIL being the run's own; only the records of the views
that are shown that mirror follow it (a record with no view: the run's)."
  (let ((table (%run-restoration run)))
    (when (plusp (hash-table-count table))
      (let ((moves (loop for op in ops
                         when (%moved-p old op)
                           append (let ((from (%mirror-path old (third op)))
                                        (to (%mirror-path new (third op))))
                                    (unless (equal from to)
                                      (list (list (length from) from to)))))))
        (when moves
          ;; the longest old path first: the first one that leads an entry is its move
          (setf moves (sort moves #'> :key #'first))
          (loop for id being the hash-keys of table using (hash-value record)
                for view = (%find-view run id)
                when (eq class (and view (%view-mclass view)))
                  do (dolist (entry record)
                       (let* ((path (car entry))
                              (move (find-if (lambda (move)
                                               (destructuring-bind (depth from to) move
                                                 (declare (ignore to))
                                                 (let ((end (mismatch from path :test #'equal)))
                                                   (or (null end) (= end depth)))))
                                             moves)))
                         (when move
                           (destructuring-bind (depth from to) move
                             (declare (ignore from))
                             (setf (car entry) (append to (nthcdr depth path)))))))))))))

(defun %follow-moves (run ops old new parts)
  "UI thread, with a commit: the restoration records follow the movers of each
mirror: OPS (the run's own, OLD to NEW) and PARTS, (class ops old new) per
class mirror (slice UV)."
  (%restoration-follow run ops old new)
  (loop for (class class-ops class-old class-new) in parts
        when class-ops
          do (%restoration-follow run class-ops class-old class-new class)))

(defun ui-report-restoration (run view entries &key replace)
  (%check-ui-thread run 'ui-report-restoration)
  (%designated-view run view)
  (let* ((entries (%without-edits run view
                                  (%seal-entries run view (%restoration-entries entries))))
         (table (%run-restoration run))
         (record (%restoration-merge (if replace nil (gethash view table)) entries)))
    (if record
        (setf (gethash view table) record)
        (remhash view table))
    (%record-for run view record)))

(defun ui-restoration (run view &key secrets)
  (%check-ui-thread run 'ui-restoration)
  (%record-for run view (gethash view (%run-restoration run)) secrets))

(defun ui-forget-restoration (run view)
  (%check-ui-thread run 'ui-forget-restoration)
  (remhash view (%run-restoration run)))

(defun ui-hand-off (run from to)
  (%check-ui-thread run 'ui-hand-off)
  (%designated-view run to)
  (let* ((table (%run-restoration run))
         (given (gethash from table)))
    (when given
      (let ((record (%restoration-merge (gethash to table)
                                        (if (eq to :display)
                                            (copy-tree given)
                                            (%record-without-secrets run from given)))))
        (when record
          (setf (gethash to table) record)
          (%hand-restoration run to)
          (%record-for run to record))))))
