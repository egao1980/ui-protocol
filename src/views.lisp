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

;;; ---- Resync ----

(defun %mount-ops (mirror)
  "The ops of a first mount of MIRROR's tree, in the reconciler's order, with
the mirror's handles and the current props (echoed values included)."
  (let ((ops '()))
    (labels ((build (mnode)
               (let ((h (mnode-handle mnode)))
                 (push (list :create h (mnode-class mnode)
                             (loop for (prop . nil) in (mnode-props mnode)
                                   collect (cons prop (%current-prop mirror mnode prop))))
                       ops)
                 (loop for child in (mnode-children mnode)
                       for i from 0
                       do (build child)
                          (push (list :insert h (mnode-handle child) i) ops)))))
      (when mirror
        (loop for root in (mirror-roots mirror)
              for i from 0
              do (build root)
                 (push (list :insert 0 (mnode-handle root) i) ops))))
    (nreverse ops)))

(defun %ops-since (run commit)
  "The ops of RUN's kept commits after COMMIT, in order (fresh lists)."
  (loop for (n . ops) in (reverse (%run-commit-log run))
        when (> n commit)
          append (copy-tree ops)))

(defun ui-resync (run commit)
  (%check-ui-thread run 'ui-resync)
  (check-type commit (or null integer))
  (let ((kind (%resync-kind run commit)))
    (values kind
            (if (eq kind :ops)
                (%ops-since run commit)
                (copy-tree (%mount-ops (%run-mirror run))))
            (%run-commit run))))

;;; ---- Views and links ----

(defstruct (%view (:constructor %make-view (id class)))
  "A view of a run. TIMER, STAMP: the away timer's token and the cell that
names this away (a timer whose stamp is no longer the view's does nothing).
RESULTS: event id -> the result it got."
  id class (link :connected) (timer nil) (stamp nil)
  (results (make-hash-table :test 'equal)))

(deftype %view-designator ()
  '(and (or integer string symbol) (not null) (satisfies stack-logic:logic-constant-p)))

(defun %find-view (run id)
  (find id (%run-views run) :key #'%view-id :test #'equal))

(defun %view-links (run)
  "(id . link) of the views RUN has not given up on, in attach order."
  (loop for view in (%run-views run)
        collect (cons (%view-id view) (%view-link view))))

(defun %known-view (run id)
  "The view ID of RUN, or UI-UNKNOWN-VIEW with the restart USE-VALUE."
  (loop
    (let ((view (%find-view run id)))
      (when view
        (return view))
      (restart-case (error 'ui-unknown-view :run run :view id)
        (use-value (other)
          :report "Use another view id."
          :interactive (lambda ()
                         (format *query-io* "View id (evaluated): ")
                         (force-output *query-io*)
                         (list (eval (read *query-io*))))
          (setf id other))))))

(defun %link-changed (run view kind link)
  "UI thread, after VIEW's transition KIND to LINK: tell the backend, then
queue the report for each VIEW-EVENT subscription -> LINK."
  (%backend-op run 'backend-view-link run (%view-id view) link)
  (let ((*%view* nil)
        (*%ticket* nil))
    (dolist (entry (%run-subscriptions run))
      (destructuring-bind (subscription-kind &rest args) (car entry)
        (when (eq subscription-kind :view-event)
          (ui-send (append (%ensure-list (first args))
                           (list kind (%view-id view) (%view-class view)))
                   run)))))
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
        (mirror (%run-mirror run)))
    (loop for (handle event) in (%cancel-set run (%view-id view))
          for mnode = (%mirror-node mirror handle)
          do (ui-send (append (%ensure-list (node-handler (mnode-node mnode) event))
                              '(:cancelled :detached))
                      run))))

(defun %give-up (run view)
  "UI thread: RUN forgets VIEW -> :DETACHED."
  (setf (%run-views run) (remove view (%run-views run)))
  (%disarm-away-timer run view)
  (setf (%view-link view) :detached)
  (%link-changed run view :detach :detached)
  (%cancel-requests run view)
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
    (setf (%view-link view) :away)
    (%link-changed run view :away :away)))

(defun %back (run view)
  (unless (eq :connected (%view-link view))
    (%disarm-away-timer run view)
    (setf (%view-link view) :connected)
    (%link-changed run view :back :connected)))

(defun %next-view-id (run)
  (loop for n from 1
        unless (gethash n (%run-used-view-ids run))
          return n))

(defun ui-attach-view (run &key id (class :full))
  (%check-ui-thread run 'ui-attach-view)
  (check-type id (or null %view-designator))
  (check-type class symbol)
  (let ((view (and id (%find-view run id))))
    (cond (view
           ;; the same view, back, with the class it had
           (%back run view)
           id)
          (t
           (let* ((id (or id (%next-view-id run)))
                  (view (%make-view id class)))
             (setf (gethash id (%run-used-view-ids run)) t
                   (%run-views run) (append (%run-views run) (list view)))
             (%link-changed run view :attach :connected)
             id)))))

(defun ui-view-away (run view)
  (%check-ui-thread run 'ui-view-away)
  (%away run (%known-view run view)))

(defun ui-view-back (run view)
  (%check-ui-thread run 'ui-view-back)
  (%back run (%known-view run view)))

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

(defun %judge-and-apply (run view event)
  "UI thread: the result of EVENT (a plist) of VIEW, which RUN has."
  (destructuring-bind (&key id commit handle ((:event name)) payload) event
    (check-type id (satisfies stack-logic:logic-constant-p))
    (check-type commit (or null integer))
    (check-type handle integer)
    (check-type name (and symbol (not null)))
    (check-type payload list)
    (let ((reason (%event-refusal run (%view-id view) id handle name
                                  (or commit (%run-commit run)) payload)))
      (cond (reason (list :id id :status :refused :reason reason))
            ((let ((*%view* (%view-id view)))
               (apply #'ui-dispatch run handle name payload))
             (list :id id :status :applied))
            ;; let through by the rules, dropped by UI-DISPATCH all the same
            (t (list :id id :status :refused :reason :no-handler))))))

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
                              (setf (gethash id (%view-results view))
                                    (%judge-and-apply run view event)))))))))
