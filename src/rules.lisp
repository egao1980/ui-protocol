(in-package #:ui-protocol)

;;; The rule sets of the run (slices UD and UR; brief: "UD contract", "UR
;;; contract", "Where the rules live"). Workspace rule: rules go through the
;;; logic family.
;;;
;;; Four decisions of the run are logic-protocol rule sets, evaluated on
;;; LOGIC-PROTOCOL:*LOGIC-BACKEND* (the Datalog backend, which the system
;;; depends on, sets it when it loads; a run made on a backend without
;;; :stratified-negation or :aggregates is a UI-ERROR that names the feature).
;;; What stays in Lisp is fact building: reading the mirror and the ops of a
;;; commit, SUBTYPEP for a class, EQUAL for a key path and for a value.
;;;
;;; 1. The event rules and the standing fact base (slice UR): public data.
;;;    (ui-event-rules) -> a fresh list of the default (rule HEAD :- BODY...)
;;;    forms, UD's six first; a run takes :EVENT-RULES and
;;;    (ui-run-event-rules run) reads them. RULE is LOGIC-PROTOCOL:RULE;
;;;    logic-protocol matches it and the other reserved words by name, and a
;;;    variable is any symbol whose name starts with ?, so a program appends
;;;    rules read in its own package.
;;;
;;;    A run has one logic program for its life, the base: the event rules
;;;    and the standing facts. It is written on the UI thread only, by
;;;    logic-protocol's incremental UPDATE, from the ops of each commit
;;;    (%BASE-COMMIT: the table of what each op changes is its docstring), from
;;;    each echo (%BASE-ECHO) and when a principal is first seen. The cost of a
;;;    write follows the ops, not the tree. Nothing stands beside the base: what
;;;    a write replaces is read back from it. So the base is read on the UI
;;;    thread only too.
;;;      (ui-facts run &optional relation)   the base facts, in
;;;                                  logic-protocol's order, fresh
;;;      (ui-query run pattern &key assume)  logic-protocol's QUERY on the base
;;;    The standing facts:
;;;      (:commit N)                 the run's current commit
;;;      (:kept N)                   events made against commit N or later can
;;;                                  still be compared
;;;      (:mounted HANDLE) (:enabled HANDLE)
;;;      (:handler HANDLE NAME)      the node has a handler for that event now:
;;;                                  what UI-DISPATCH would deliver to (:close
;;;                                  on the only window root, which quits)
;;;      (:handler-set HANDLE NAME N)  kept commit N set the prop that holds
;;;                                  that handler (a :set op on it, or the
;;;                                  :create of the node)
;;;      (:principal NAME KIND)      a principal the run has seen; KIND is
;;;                                  :person, :agent or :program. It stays
;;;                                  when its view goes.
;;;      (:changed HANDLE PROP N AUTHOR)  the last change of PROP of a mounted
;;;                                  node: commit N, by the principal named
;;;                                  AUTHOR; one fact per principal of the
;;;                                  batch. An echo (a value a display
;;;                                  reported) is numbered as the commit being
;;;                                  made, commit + 1.
;;;    The facts of one event are assumed while it is judged (%EVENT-FACTS):
;;;      (:event ID VIEW HANDLE NAME COMMIT)  the event; VIEW is :agent for
;;;                                  UI-ACT, whose ID is :act
;;;      (:handler HANDLE :button)   an alert's :button with the label of the
;;;                                  payload
;;;      (:author ID NAME)           the principal the event is from
;;;      (:queued ID)                the event waited in an outbox (:queued t)
;;;      (:target ID PROP)           the prop whose value the event reports
;;;      (:edits ID F)               it reports a new value of a prop of the node F,
;;;                                  also of one the view owns (0.18.0), or it is a
;;;                                  view's :submit that carries one (0.19.0)
;;;      (:saw ID) (:saw-differs ID) the sender said what value it saw (:saw);
;;;                                  it is not the current one (EQUAL)
;;;      (:stale-declared ID RULE)   a :STALE-RULES entry of the run matches
;;;      (:forced ID RULE)           the caller's stale rule (UI-ACT's REBASE
;;;                                  and FORCE restarts)
;;;      (:rejected ID REASON)       the update refused the message (UI-REFUSE)
;;;                                  when the rules asked it
;;;      (:inactive ID REASON BY)    a view's event on a node that is hidden, or
;;;                                  inside the node BY that is REASON,
;;;                                  :disabled or :hidden
;;;    The rules derive (:refused ID RANK REASON). No :refused fact: the event
;;;    is applied. Else the reason of the lowest rank; a tie gives the first
;;;    reason in logic-protocol's order. Default ranks: 10 :gone, 20 :stale
;;;    (the commit), 25 :stale (the value: the stale rule), 30 :disabled (the
;;;    node or one above it), 35 :hidden (the same), 40 :no-handler, 50 the
;;;    update's own reason.
;;;
;;;    The stale rule of an event, (:stale-rule ID RULE): the forced one, else
;;;    the strictest declared (:if-unchanged, :rebase, :last-wins), else
;;;    :if-unchanged for a queued event and for an agent's, else :last-wins.
;;;      :last-wins     nothing more is refused
;;;      :if-unchanged  refused :stale when the sender's :saw is not the current
;;;                     value; without :saw, when another principal changed the
;;;                     target after the event's commit. A program's rule
;;;                     deriving (:excused ID) lets it through.
;;;      :rebase        when nothing refuses, (:speculate ID) holds and the run
;;;                     asks the update (%TRIAL in run.lisp: UI-UPDATE on a
;;;                     scratch fold of the queue, *UI-SPECULATING* true,
;;;                     nothing stored, no command run). UI-REFUSE there is
;;;                     (:rejected ID REASON), and the event is judged again.
;;;    %JUDGE is the one entry point (UI-DELIVER and UI-ACT). A refusal is
;;;    explained by logic-protocol's EXPLAIN: the proof, and the base facts it
;;;    rests on (:because). UI-REFUSAL-TEXT words it; the wording, and which of
;;;    the facts it reads, is Lisp.
;;; 2. The offline rule (UI-OFFLINE-RULE): of the run's declarations that
;;;    match, the strictest; with none, the default.
;;; 3. Ops or tree (UI-RESYNC, UI-CHANGES-SINCE): ops while the run keeps every
;;;    commit after the one the view has.
;;; 4. The cancel set (a detach): the mounted requests with a handler, when no
;;;    view is left.
;;; 2 to 4 are internal: one program per run, made with the run, holding the
;;; rules and the facts of the run's offline declarations; nobody writes it
;;; after, so a read of it (%ANSWERS) is safe from any thread.
;;;
;;; (ui-changes-since commit &key run) (agent.lisp) reads the changes kept
;;; beside the commit log, one list per kept commit, and the echoes since:
;;; plists (:commit N :change KIND :path KEY-PATH [:prop PROP] :by PRINCIPALS
;;; :views VIEW-IDS), KIND :set, :created, :removed or :echo.

;;; ---- Slice UL (0.6.0), all additions ----
;;; Standing facts: (:run-key H NAME) for each mounted node with a run key;
;;; (:total H N) for a collection with a known total; (:row COLLECTION-H
;;; ROW-H INDEX) for each materialised row; (:view VIEW CLASS), (:link VIEW
;;; LINK), (:view-fact VIEW NAME VALUE) and (:fact NAME VALUE)
;;; (src/choose.lisp). A move to another parent changes no fact of the node.
;;; UI-CHANGES-SINCE gains (:commit N :change :moved :path NEW :from OLD …)
;;; at the place of the mover's :insert; a move among siblings stays
;;; unreported. The base holds the run's :VIEW-RULES and :CHOOSE-RULES beside
;;; the event rules. The offline default of :range is :drop.

;;; 0.18.0 (ui-protocol#92): (:read-only H) stands for a mounted node with the
;;; mark, and rank 45 refuses :READ-ONLY what a person changes there. An event made
;;; before the commit that set the mark is kept. The display's own event is judged
;;; too, at *UI-DISPLAY-COMMIT*. The program's changes are no events: no rule sees
;;; them. 0.19.0 (#96): a view's :submit that carries another value of a read-only
;;; field is an edit of it (src/submits.lisp); (:edits ID F) names the field.

;;; 0.10.0: (:node-fact VIEW PATH NAME VALUE), a fact a view reported about a
;;; node (src/choose.lisp).

(defun %answers (program pattern &optional facts)
  "The answers of PATTERN on PROGRAM with FACTS assumed, in logic-protocol's
order. A read: any thread. The one call into the logic family."
  (stack-logic:query program pattern :assume facts))

(defun %answer (variable answers)
  "VARIABLE's value in the first of ANSWERS, or NIL."
  (cdr (assoc variable (first answers))))

;;; ---- 1. The event rules ----

(defparameter +event-rules+
  '(;; slice UD: the node, the handler and the commit
    (stack-logic:rule (:refused ?e 10 :gone)
                      :- (:event ?e ?v ?h ?n ?c) (not (:mounted ?h)))
    (stack-logic:rule (:refused ?e 20 :stale)
                      :- (:event ?e ?v ?h ?n ?c) (:commit ?now) (> ?c ?now))
    (stack-logic:rule (:refused ?e 20 :stale)
                      :- (:event ?e ?v ?h ?n ?c) (:kept ?k) (< ?c ?k))
    (stack-logic:rule (:refused ?e 20 :stale)
                      :- (:event ?e ?v ?h ?n ?c) (:handler-set ?h ?n ?s) (> ?s ?c))
    (stack-logic:rule (:refused ?e 30 :disabled)
                      :- (:event ?e ?v ?h ?n ?c) (:mounted ?h) (not (:enabled ?h)))
    (stack-logic:rule (:refused ?e 40 :no-handler)
                      :- (:event ?e ?v ?h ?n ?c) (:mounted ?h) (not (:handler ?h ?n)))
    ;; slice UR: the stale rule of an event. The caller's (the REBASE and
    ;; FORCE restarts), else the strictest declared, else the default.
    (stack-logic:rule (:stale-forced ?e) :- (:forced ?e ?r))
    (stack-logic:rule (:stale-rule ?e ?r) :- (:forced ?e ?r))
    (stack-logic:rule (:stale-any-declared ?e) :- (:stale-declared ?e ?r))
    (stack-logic:rule (:stale-rule ?e :if-unchanged)
                      :- (:stale-declared ?e :if-unchanged) (not (:stale-forced ?e)))
    (stack-logic:rule (:stale-rule ?e :rebase)
                      :- (:stale-declared ?e :rebase) (not (:stale-declared ?e :if-unchanged))
                      (not (:stale-forced ?e)))
    (stack-logic:rule (:stale-rule ?e :last-wins)
                      :- (:stale-declared ?e :last-wins) (not (:stale-declared ?e :if-unchanged))
                      (not (:stale-declared ?e :rebase)) (not (:stale-forced ?e)))
    (stack-logic:rule (:stale-default ?e) :- (:queued ?e))
    (stack-logic:rule (:stale-default ?e) :- (:author ?e ?a) (:principal ?a :agent))
    (stack-logic:rule (:stale-rule ?e :if-unchanged)
                      :- (:stale-default ?e) (not (:stale-any-declared ?e)) (not (:stale-forced ?e)))
    (stack-logic:rule (:stale-rule ?e :last-wins)
                      :- (:event ?e ?v ?h ?n ?c) (not (:stale-default ?e))
                      (not (:stale-any-declared ?e)) (not (:stale-forced ?e)))
    ;; :if-unchanged: the value was changed by someone else since. :saw
    ;; decides alone when the sender gave it.
    (stack-logic:rule (:refused ?e 25 :stale)
                      :- (:stale-rule ?e :if-unchanged) (:target ?e ?p)
                      (:saw ?e) (:saw-differs ?e) (:event ?e ?v ?h ?n ?c) (not (:excused ?e)))
    (stack-logic:rule (:refused ?e 25 :stale)
                      :- (:stale-rule ?e :if-unchanged) (:target ?e ?p) (not (:saw ?e))
                      (:event ?e ?v ?h ?n ?c) (:author ?e ?a) (:changed ?h ?p ?m ?b) (> ?m ?c) (/= ?b ?a)
                      (not (:excused ?e)))
    ;; :rebase: the update is asked when nothing else refuses, and its
    ;; refusal is the event's
    (stack-logic:rule (:refused ?e 50 ?reason) :- (:rejected ?e ?reason))
    (stack-logic:rule (:refused-any ?e) :- (:refused ?e ?r ?x))
    (stack-logic:rule (:speculate ?e) :- (:stale-rule ?e :rebase) (not (:refused-any ?e)))
    ;; slice UV: the sender's own tree, and its access. The run assumes
    ;; (:outside ID) for a node that is mounted but not in the sender's tree
    ;; (another mirror, outside its subtree) and (:denied ID) when the run's
    ;; :VIEW-ACCESS policy does not permit the event
    (stack-logic:rule (:refused ?e 10 :gone) :- (:outside ?e))
    (stack-logic:rule (:refused ?e 15 :denied) :- (:denied ?e))
    (stack-logic:rule (:refused ?e 30 :disabled) :- (:inactive ?e :disabled ?by))
    (stack-logic:rule (:refused ?e 35 :hidden) :- (:inactive ?e :hidden ?by)))
  "The default event rules (file header): UD's six, then UR's.")

(defparameter +selection-rules+
  '((stack-logic:rule (:refused ?e 45 :selection)
                      :- (:event ?e ?v ?h :select ?c) (:selection-mode ?h :none))
    (stack-logic:rule (:refused ?e 45 :selection)
                      :- (:event ?e ?v ?h :select ?c) (:selection-mode ?h :single)
                      (:selects ?e ?n) (> ?n 1)))
  "Slice UN: which selection is accepted. (:selection-mode H MODE) stands for
a mounted node with the selection model; (:selects ID N) and (:selects-key ID
KEY) are assumed while a :select event is judged. After :no-handler (40).")

(defparameter +drop-rules+
  '((stack-logic:rule (:refused ?e 45 :drop)
                      :- (:event ?e ?v ?h :drop ?c) (:drop ?e ?h ?p)))
  "Slice UN: a node is not dropped on itself. (:drop ID SOURCE-H POSITION) is
assumed for a drop whose source is known.")

(defparameter +drop-source-rules+
  '((stack-logic:rule (:refused ?e 46 :drop-source) :- (:drop-source-unknown ?e)))
  "0.23.0: beside the rules of a program that are about drops (%DROP-RULED-P), so that a drop
that does not say what is dropped does not pass them by.")

(defun %drop-ruled-p (rules)
  "Is one of RULES, beside the default one, about the source or position of a drop?"
  (labels ((about-drop-p (form)
             (and (consp form)
                  (or (and (eq (first form) :drop) (%proper-list-p form) (= 4 (length form)))
                      (cl:some #'about-drop-p
                               (loop for tail = form then (rest tail)
                                     while (consp tail)
                                     collect (first tail)))))))
    (cl:some (lambda (rule)
               (and (not (member rule +drop-rules+ :test #'equal)) (about-drop-p rule)))
             rules)))

(defparameter +read-only-rules+
  '((stack-logic:rule (:before-mark ?e ?f)
                      :- (:event ?e ?v ?h ?n ?c) (:edits ?e ?f) (:changed ?f :read-only ?m ?b)
                      (< ?c ?m))
    (stack-logic:rule (:refused ?e 45 :read-only)
                      :- (:event ?e ?v ?h ?n ?c) (:edits ?e ?f) (:read-only ?f)
                      (not (:before-mark ?e ?f))))
  "ui-protocol#92, #96: the program changes a read-only field, a person does not.
(:read-only F) stands for a mounted node with the mark; (:edits ID F) is assumed for an
event that reports a new value of a prop of F, and for a view's :submit that carries
one. An event made before the commit that set the mark is kept: the person could not
know.")

(defun ui-selection-rules ()
  "Any thread. A fresh list of the default selection rules, as logic-protocol
rule forms, part of what UI-EVENT-RULES returns: a :select is refused with the
reason :selection (rank 45) on a node whose :SELECTION-MODE is :NONE, and on
one whose mode is :SINGLE when it names more than one key. A program adds its
own to its run's :EVENT-RULES, over the facts (:selection-mode H MODE),
(:selects ID N) and (:selects-key ID KEY). They judge a view's event, UI-ACT
and the display's own UI-DISPATCH alike."
  (copy-tree +selection-rules+))

(defun %filling-rules (away)
  "0.28.0 (ui-protocol#129): an agent does not close, or send, what a person is filling in
(src/filling.lisp has the facts). A view that has been away for more than AWAY seconds does
not count. A program adds rules that conclude (:closes ID H), for a button that closes the
node H by a message of its own, or (:excused ID), to let an agent's event through."
  (copy-tree
   `((stack-logic:rule (:filling-in ?e ?h)
                       :- (:closes ?e ?h) (:typed ?e ?h ?s) (<= ?s ,away))
     (stack-logic:rule (:refused ?e 47 :filling-in)
                       :- (:filling-in ?e ?h) (:author ?e ?a) (:principal ?a :agent)
                       (not (:excused ?e))))))

(defun ui-event-rules (&key (filling-away 600))
  "A fresh list of the default event rules, as logic-protocol rule forms:
UD's, UR's and UV's, then the selection rules (UI-SELECTION-RULES), the
drop rule of slice UN, the rule of a read-only field (0.18.0) and that of a form a
person is filling in (0.28.0): a view that is away counts there for FILLING-AWAY seconds."
  (check-type filling-away (real 0))
  (append (copy-tree +event-rules+) (ui-selection-rules) (copy-tree +drop-rules+)
          (copy-tree +read-only-rules+) (%filling-rules filling-away)))

(defparameter +handler-props+
  (append (loop for (event . slot) in +event-slots+
                collect (cons (intern (symbol-name slot) :keyword) event))
          '((:buttons . :button)))
  "Prop -> the event whose handler it holds (:on-click -> :click, ...; an
alert's :buttons hold its :button handlers).")

(defun %collection-mnode-p (mnode)
  (and mnode (typep (mnode-node mnode) 'collection)))

(defun %row-fact (mnode)
  "(:row COLLECTION-H ROW-H INDEX) of the row MNODE (slice UL)."
  `(:row ,(mnode-parent mnode) ,(mnode-handle mnode) ,(mnode-row mnode)))

(defparameter +own-fact-props+
  (list* :total :selection-mode :busy :drag :read-only (mapcar #'cdr +initial-keys+))
  "The props %OWN-FACTS reads: a :set of one replaces the node's own facts.")

(defun %own-facts (mnode)
  "The standing facts of slices UL and UN that a mounted node carries by
itself, read from MNODE alone (so a retraction needs no read of the base):
(:run-key H NAME) for a run key, (:total H N) for a collection with a known
total; slice UN: (:selection-mode H MODE) for a node with the selection
model, (:busy H), (:drag H) and (:owned H PROP) per view-owned prop; (:read-only H)."
  (let ((h (mnode-handle mnode))
        (key (mnode-key mnode))
        (props (mnode-props mnode)))
    (append (and (run-key-p key) `((:run-key ,h ,(run-key-name key))))
            (and (%collection-mnode-p mnode)
                 (let ((total (cdr (assoc :total props))))
                   (and total `((:total ,h ,total)))))
            (let ((mode (assoc :selection-mode props)))
              (and mode `((:selection-mode ,h ,(cdr mode)))))
            (and (cdr (assoc :busy props)) `((:busy ,h)))
            (and (cdr (assoc :drag props)) `((:drag ,h)))
            (and (cdr (assoc :read-only props)) `((:read-only ,h)))
            (loop for (prop . initial-key) in +initial-keys+
                  when (assoc initial-key props)
                    collect `(:owned ,h ,prop)))))

(defun %node-facts (mirror mnode)
  "The standing facts of one mounted node: what a node is in the base. The
implied :close of the only window root is not here (%BASE-COMMIT's pass over
the roots): it depends on the other roots. Nor is a row's (:row ...) fact:
it depends on the collection's window (%BASE-COMMIT's pass over the touched
collections)."
  (let ((h (mnode-handle mnode))
        (node (mnode-node mnode)))
    (list* `(:mounted ,h)
           (append (and (%current-prop mirror mnode :enabled) `((:enabled ,h)))
                   (loop for (event . nil) in +event-slots+
                         when (node-handler node event)
                           collect `(:handler ,h ,event))
                   (%own-facts mnode)))))

(defun %node-fact-space (handle)
  "Every fact %NODE-FACTS, or the implied :close, can give for HANDLE: what a
retraction names (retracting a fact the base does not hold does nothing)."
  (list* `(:mounted ,handle) `(:enabled ,handle)
         (loop for (event . nil) in +event-slots+
               collect `(:handler ,handle ,event))))

(defun %handler-set-facts (n ops)
  "(:handler-set HANDLE EVENT N) for each handler prop the OPS of commit N set:
a :set op on it, or the :create of the node. The same function says what a
commit asserts and what leaves with it."
  (loop for (kind h . args) in ops
        append (loop for prop in (case kind
                                   (:set (list (first args)))
                                   (:create (mapcar #'car (second args))))
                     for event = (cdr (assoc prop +handler-props+))
                     when event
                       collect `(:handler-set ,h ,event ,n))))

(defun %subtree-mnodes (mnode)
  "MNODE and every node below it, parents first."
  (let ((found '()))
    (labels ((walk (m)
               (push m found)
               (mapc #'walk (mnode-children m))))
      (walk mnode))
    (nreverse found)))

(defun %check-logic-backend ()
  "A run's rules need stratified negation and aggregates: a UI-ERROR that names
the feature LOGIC-PROTOCOL:*LOGIC-BACKEND* lacks (ui-protocol#18, 4)."
  (let* ((backend stack-logic:*logic-backend*)
         (features (stack-logic:backend-features backend)))
    (dolist (feature '(:stratified-negation :aggregates))
      (unless (member feature features)
        (error 'ui-error
               :message (format nil "the logic backend ~S lacks the feature ~S, which the rules of a run need"
                                backend feature))))))

(defun %make-base (event-rules)
  "The standing fact base of a new run: EVENT-RULES and the facts of a run
that has mounted nothing."
  (stack-logic:make-program
   :rules event-rules
   :facts (list (list :commit 0) (list :kept 0)
                (list :principal (second +program-principal+) (first +program-principal+)))))

(defun %base-update (run assert retract)
  "UI thread: the one write into RUN's fact base (logic-protocol's incremental
UPDATE; retractions first, so a fact in both lists stays)."
  (when (or assert retract)
    (stack-logic:update (%run-base run) :assert assert :retract retract)))

(defun %base-relation (run relation)
  "UI thread: the facts of RELATION the base holds (a fresh list)."
  (copy-tree (stack-logic:program-base-facts (%run-base run) :relation relation)))

(defun %base-fact (run relation &rest keys)
  "UI thread: the base fact (RELATION . KEYS VALUE), or NIL. For a relation with one VALUE
for its KEYS. A lookup, whatever number of facts there is (0.27.1, #124): %BASE-RELATION
reads and sorts them all, so only a fact that a rule of the program may have derived is
looked for there."
  (let ((answers (%answers (%run-base run) `(,relation ,@keys ?value))))
    (cond ((null answers) nil)
          ((member relation (%run-derived-facts run))
           (find keys (%base-relation run relation)
                 :key (lambda (fact) (butlast (rest fact))) :test #'equal))
          (t `(,relation ,@keys ,(%answer '?value answers))))))

(defun %changed-facts (run handle &optional prop)
  "UI thread: the (:changed HANDLE PROP N AUTHOR) facts the base holds, of
every prop when PROP is NIL: read back, so no table stands beside the base."
  (loop for answer in (%answers (%run-base run)
                                `(:changed ,handle ,(or prop '?prop) ?n ?author))
        collect `(:changed ,handle ,(or prop (cdr (assoc '?prop answer)))
                           ,(cdr (assoc '?n answer)) ,(cdr (assoc '?author answer)))))

(defun %note-principal (run principal)
  "UI thread: RUN has seen PRINCIPAL (KIND NAME) -> (:principal NAME KIND),
once. A principal outlives its view."
  (unless (gethash principal (%run-principals run))
    (setf (gethash principal (%run-principals run)) t)
    (%base-update run (list (list :principal (second principal) (first principal))) nil)))

(defun %resolve-echoes (run mirror)
  "UI thread: give each recorded echo that has none yet its key path in
MIRROR. An echo costs no tree walk when it is reported: its path is found
here, by the parent chain, before a commit changes the tree or when someone
reads the changes."
  (dolist (echo (%run-echoes run))
    (unless (fourth echo)
      (setf (fourth echo) (%mirror-path mirror (second echo))))))

(defun %commit-changes (n ops old new by views)
  "The entries of UI-CHANGES-SINCE for commit N, in op order: :set per :set
op, :created and :removed per subtree root (a removed node keeps the key path
it had in OLD), :moved (with :from, the path in OLD) at the :insert of a node
that OLD holds under another parent. A move among siblings is not reported.
Paths are read by the parent chain: the cost follows the ops."
  (let ((created (make-hash-table)))
    (dolist (op ops)
      (when (eq (first op) :create)
        (setf (gethash (second op) created) t)))
    (flet ((subtree-root-p (op)
             ;; an :insert of a node created in this commit under one that was not
             (and (gethash (third op) created) (not (gethash (second op) created))))
           (entry (kind path &rest more)
             (append (list :commit n :change kind :path path)
                     more
                     (list :by by :views views))))
      (loop for op in ops
            for entry = (case (first op)
                          (:set (entry :set (%mirror-path new (second op)) :prop (third op)))
                          (:insert
                           (cond ((subtree-root-p op)
                                  (entry :created (%mirror-path new (third op))))
                                 ((%moved-p old op)
                                  (entry :moved (%mirror-path new (third op))
                                         :from (%mirror-path old (third op))))))
                          (:destroy (entry :removed (%mirror-path old (second op)))))
            when entry
              collect entry))))

(defun %base-apply (run delta)
  "UI thread: write DELTA (fact -> :assert or :retract) into RUN's fact base,
one UPDATE."
  (%base-update run
                (loop for fact being the hash-keys of delta using (hash-value word)
                      when (eq word :assert) collect fact)
                (loop for fact being the hash-keys of delta using (hash-value word)
                      when (eq word :retract) collect fact)))

(defun %base-part (run n ops old new class by history assert retract)
  "The facts the OPS of commit N change for one mirror of RUN: from OLD to NEW,
CLASS its view class (NIL: the run's own mirror; slice UV). ASSERT and RETRACT
are called with each fact; BY: the principals of the batch; HISTORY: does the
run keep commits. The cost follows the ops, not the tree.

  :create h      the node's facts (%NODE-FACTS); (:handler-set h EV N) per
                 handler prop; (:mirror h CLASS) in a class mirror
  :set h prop    (:changed h prop N AUTHOR) per principal of the batch replaces
                 the last change; :enabled or a handler prop: the node's facts
                 again; a handler prop: (:handler-set h EV N); :total of a
                 collection: (:total h N) replaces the one before
  :destroy h     for h and every node below it in OLD that NEW no longer has:
                 its node facts, its own facts (%OWN-FACTS), its row fact, its
                 (:mirror ...) fact and its (:changed ...) facts go
                 ((:handler-set ...) leave with their commit, as in UD). A
                 mover rescued from below h is still in NEW: it keeps every
                 fact but the row fact of a collection that is gone
  :insert, :remove   a move changes no fact of the node. Under a collection
                 they touch it (below)
  a touched collection (an :insert or a :remove under it, a :set of its
                 :offset or :indices): its (:row c r i) facts are the rows of
                 NEW: those of OLD go, those of NEW come. The cost is the
                 window of a touched collection, never the total, and nothing
                 for a collection no op names
  the roots      (:handler r :close) for a window root with :on-close, and for
                 the only window root of the mirror (UI-DISPATCH quits there)"
  (let ((touched (make-hash-table)))
    (flet ((assert! (fact) (funcall assert fact))
           (retract! (fact) (funcall retract fact))
           (touch (parent)
             (when (or (%collection-mnode-p (%mirror-node new parent))
                       (%collection-mnode-p (%mirror-node old parent)))
               (setf (gethash parent touched) t))))
      (when history
        (mapc #'assert! (%handler-set-facts n ops)))
      (dolist (op ops)
        (destructuring-bind (kind h &rest args) op
          (case kind
            (:create
             (mapc #'assert! (%node-facts new (%mirror-node new h)))
             (when class
               (assert! `(:mirror ,h ,class))))
            (:set
             (let ((prop (first args)))
               (mapc #'retract! (%changed-facts run h prop))
               (dolist (principal by)
                 (assert! `(:changed ,h ,prop ,n ,(second principal))))
               (when (or (member prop '(:enabled :dismiss)) (assoc prop +handler-props+))
                 ;; :dismiss (slice UN): :none takes the node's :close away
                 (mapc #'retract! (%node-fact-space h))
                 (mapc #'assert! (%node-facts new (%mirror-node new h))))
               (progn
                 (when (member prop +own-fact-props+)
                   (let ((before (%mirror-node old h)))
                     (when before (mapc #'retract! (%own-facts before))))
                   (mapc #'assert! (%own-facts (%mirror-node new h))))
                 (when (and (member prop '(:offset :indices))
                            (%collection-mnode-p (%mirror-node new h)))
                   (setf (gethash h touched) t)))))
            ((:insert :remove)
             ;; here H is the parent
             (touch h))
            (:destroy
             (dolist (gone (%subtree-mnodes (%mirror-node old h)))
               (let ((g (mnode-handle gone)))
                 (cond ((%mirror-node new g)
                        ;; a rescued mover, or a node below one
                        (when (and (mnode-row gone)
                                   (not (%mirror-node new (mnode-parent gone))))
                          (retract! (%row-fact gone))))
                       (t
                        (mapc #'retract! (%node-fact-space g))
                        (mapc #'retract! (%own-facts gone))
                        (when (mnode-row gone)
                          (retract! (%row-fact gone)))
                        (when class
                          (retract! `(:mirror ,g ,class)))
                        (mapc #'retract! (%changed-facts run g))))))))))
      (maphash (lambda (c value)
                 (declare (ignore value))
                 (let ((before (%mirror-node old c))
                       (after (%mirror-node new c)))
                   (when before
                     (dolist (row (mnode-children before))
                       (when (mnode-row row) (retract! (%row-fact row)))))
                   (when after
                     (dolist (row (mnode-children after))
                       (when (mnode-row row) (assert! (%row-fact row)))))))
               touched)
      (dolist (root (mirror-roots new))
        (let ((node (mnode-node root))
              (h (mnode-handle root)))
          (when (typep node 'window)
            (if (or (node-handler node :close) (%only-window-root-p new root))
                (assert! `(:handler ,h :close))
                (retract! `(:handler ,h :close)))))))))

(defun %base-commit (run n ops old new dropped &optional parts also-dropped)
  "UI thread, from %NOTE-COMMIT: bring RUN's fact base up to date from the OPS
of its commit N (the mirror OLD before it, NEW after it; DROPPED: the log
entries (m . ops) that left the kept commits), and record the commit's
changes and attribution. One UPDATE; its size follows the ops, not the tree.
What each op changes is %BASE-PART's table; beside it:

  every commit   (:commit N), (:kept K) replace the ones before
  DROPPED        their (:handler-set ...) facts go

Slice UV: PARTS, (class ops old new) per class mirror, are written by the
same table, each node of theirs with (:mirror H CLASS) too; ALSO-DROPPED are
the (m . ops) of class mirrors that left the kept commits. The changes of
UI-CHANGES-SINCE stay those of the run's own mirror."
  (let* ((delta (make-hash-table :test 'equal))
         (by (or (%run-batch-by run) (list +program-principal+)))
         (views (%run-batch-views run))
         (history (plusp (%run-commit-history run)))
         (kept (- n (length (%run-commit-log run)))))
    ;; fact -> :assert or :retract; the last word on a fact wins, so the
    ;; result does not depend on the order UPDATE applies its two lists in
    (flet ((assert! (fact) (setf (gethash fact delta) :assert))
           (retract! (fact) (setf (gethash fact delta) :retract)))
      (retract! `(:commit ,(1- n)))
      ;; the commits before this one were one fewer, and so many more kept
      (retract! `(:kept ,(1- kept)))
      (retract! `(:kept ,(- kept (length dropped))))
      (assert! `(:commit ,n))
      (assert! `(:kept ,kept))
      (loop for (m . m-ops) in dropped
            do (mapc #'retract! (%handler-set-facts m m-ops)))
      (loop for (m . m-ops) in also-dropped
            do (mapc #'retract! (%handler-set-facts m m-ops)))
      (%base-part run n ops old new nil by history #'assert! #'retract!)
      (loop for (class class-ops class-old class-new) in parts
            when class-ops
              do (%base-part run n class-ops class-old class-new class by history
                             #'assert! #'retract!)))
    (%base-apply run delta)
    ;; UI-CHANGES-SINCE: the echoes numbered after the kept commits stay, and
    ;; get their key paths while the tree they were reported on is at hand
    (setf (%run-echoes run) (remove-if (lambda (echo) (<= (first echo) kept))
                                       (%run-echoes run)))
    (%resolve-echoes run old)
    (when history
      (let ((changes (cons (cons n (%commit-changes n ops old new by views))
                           (%run-changes run)))
            (keep (%run-commit-history run)))
        (setf (%run-changes run)
              (if (> (length changes) keep) (subseq changes 0 keep) changes))))
    n))

(defun %base-mount (run class ops new)
  "UI thread, slice UV: the mirror NEW of CLASS was made, by OPS, from
nothing. That is no commit: its nodes enter RUN's fact base as %BASE-PART
writes a first mount, numbered as the run's current commit -> the
(:handler-set ...) facts asserted, which no commit holds and so leave with
the mirror (%BASE-UNMOUNT)."
  (let ((delta (make-hash-table :test 'equal))
        (n (%run-commit run))
        (history (plusp (%run-commit-history run))))
    (%base-part run n ops nil new class (list +program-principal+) history
                (lambda (fact) (setf (gethash fact delta) :assert))
                (lambda (fact) (setf (gethash fact delta) :retract)))
    (%base-apply run delta)
    (and history (%handler-set-facts n ops))))

(defun %base-unmount (run class mirror made-facts)
  "UI thread, slice UV: MIRROR, the mirror of CLASS, is dropped (its last view
was given up on). That is no commit: every fact of its nodes leaves RUN's
fact base, the (:handler-set ...) and (:changed ...) facts that name them and
MADE-FACTS (%BASE-MOUNT's) too."
  (let ((index (mirror-index mirror))
        (retract (copy-list made-facts)))
    (maphash (lambda (h mnode)
               (setf retract
                     (append (%node-fact-space h)
                             (%own-facts mnode)
                             (and (mnode-row mnode) (list (%row-fact mnode)))
                             (list `(:mirror ,h ,class))
                             retract)))
             index)
    (dolist (relation '(:handler-set :changed))
      (dolist (fact (%base-relation run relation))
        (when (gethash (second fact) index)
          (push fact retract))))
    (%base-update run nil retract)))

(defun %base-echo (run handle prop principal view &optional (record t))
  "UI thread, from UI-DISPATCH: PRINCIPAL reported a value of PROP of the node
HANDLE (through the view VIEW, an id or NIL). An echo makes no commit: it is
a change numbered as the commit being made, and replaces the last change.
RECORD NIL (slice UV, a node of a class mirror): the fact only, no entry for
UI-CHANGES-SINCE, which is about the run's own mirror."
  (let ((n (1+ (%run-commit run))))
    (%base-update run
                  (list `(:changed ,handle ,prop ,n ,(second principal)))
                  (%changed-facts run handle prop))
    ;; of several reports of one prop under one number, the last
    (when record
      (setf (%run-echoes run)
            (cons (list n handle prop nil principal view)
                  (remove-if (lambda (echo)
                               (and (eql (first echo) n) (eql (second echo) handle)
                                    (eq (third echo) prop)))
                             (%run-echoes run)))))
    n))

(defun %base-quit (run mirror)
  "UI thread, from %QUIT, before MIRROR is emptied (the quit is no commit):
nothing is mounted any more, in any mirror (slice UV)."
  (%resolve-echoes run mirror)
  (clrhash (%run-node-facts run))
  (%base-update run nil (loop for relation in '(:mounted :enabled :handler :changed
                                                :run-key :total :row :mirror :node-fact)
                              append (%base-relation run relation))))

(defun ui-facts (run &optional relation)
  (%check-ui-thread run 'ui-facts)
  (check-type relation (or null keyword))
  (copy-tree (if relation
                 (stack-logic:program-base-facts (%run-base run) :relation relation)
                 (stack-logic:program-base-facts (%run-base run)))))

(defun ui-query (run pattern &key assume)
  (%check-ui-thread run 'ui-query)
  (check-type assume list)
  (%answers (%run-base run) pattern assume))

(defun ui-why (run fact &key assume)
  "UI thread. Why FACT, a ground atom, holds on RUN's fact base and rules, with the
facts ASSUME (a list) added for this read -> (values base-facts proof): the base
facts logic-protocol's proof rests on, and that proof; NIL and NIL when FACT does
not hold. A given fact is its own base fact."
  (%check-ui-thread run 'ui-why)
  (check-type assume list)
  (let ((proof (stack-logic:explain (%run-base run) fact :assume assume)))
    (if (typep proof 'stack-logic:proof)
        (values (copy-tree (stack-logic:proof-base-facts proof)) proof)
        (values nil nil))))

(defun %changes-since (run commit)
  "UI thread -> (values changes current complete-p): UI-CHANGES-SINCE."
  (let ((current (%run-commit run)))
    (cond ((eq :ops (%resync-kind run commit))
           (%resolve-echoes run (%run-mirror run))
           (let ((echoes (reverse (%run-echoes run)))
                 (changes (%run-changes run)))
             (values
              (copy-tree
               ;; an echo is numbered as the commit being made: one past CURRENT
               (loop for n from (1+ commit) to (1+ current)
                     append (loop for (number nil prop path principal view) in echoes
                                  when (eql number n)
                                    collect (list :commit n :change :echo :path path :prop prop
                                                  :by (list principal)
                                                  :views (and view (list view))))
                     append (cdr (assoc n changes))))
              current t)))
          (t (values nil current nil)))))

(defparameter +stale-rules+ '(:if-unchanged :rebase :last-wins)
  "The stale rules a run's :STALE-RULES may declare, strictest first (the
strictness itself is in the event rules).")

(defun %stale-declared (run mnode name &optional (mirror (%run-mirror run)))
  "The stale rules RUN's :STALE-RULES declare for the event NAME on MNODE (NIL:
not mounted), each once. Matching is fact building, as for the offline rules:
EQ for the event, SUBTYPEP for the class, the node mounted at the key path of
MIRROR (slice UV: the sender's mirror)."
  (remove-duplicates
   (loop for (rule . criteria) in (ui-run-stale-rules run)
         for event = (getf criteria :event)
         for class = (getf criteria :class)
         for path = (getf criteria :key-path)
         when (and (or (null event) (eq event name))
                   (or (null class)
                       (and mnode (%class-matches-p (mnode-class mnode) class)))
                   (or (null path)
                       (and mnode (eq mnode (%mirror-lookup mirror path)))))
           collect rule)))

(defun %drop-source-known-p (mirror source payload)
  "Did PAYLOAD, of a :DROP, come from SOURCE: :OUTSIDE, or the handle of a node of MIRROR
that drags it?"
  (or (eq source :outside)
      (let* ((mnode (and source (%mirror-node mirror source)))
             (drag (and mnode (%current-prop mirror mnode :drag))))
        (and drag (equal drag payload)))))

(defun %event-facts (run view id handle name commit payload
                     &key author queued (saw nil saw-p) forced source edited
                       (mirror (%run-mirror run))
                       (told payload))
  "The facts of one event, assumed while it is judged (file header) -> (values
facts target): TARGET is the prop whose value the event reports, or NIL.
MIRROR (slice UV): the mirror HANDLE names a node of, the sender's; NIL for an
event whose node is not in the sender's tree. Slice UN: an event that reports
a view-owned prop has no target and is assumed its handler ((:handler H
NAME): it changes the view's state with or without one); so is a :menu on a
node whose :CONTEXT-MENU names a mounted menu (the agent's action: it opens
that menu); an event that reports a prop is assumed (:edits ID HANDLE), and
(:edits ID F) per handle F of EDITED (%SUBMIT-EDITS); a :select is assumed
(:selects ID N) and (:selects-key ID KEY) per key that is a logic constant; a
:drop whose SOURCE (a handle) is known (:drop ID SOURCE POSITION)."
  (let* ((mnode (%mirror-node mirror handle))
         (node (and mnode (mnode-node mnode)))
         (owned (and node payload (%owned-prop node name)))
         (target (and node payload (not owned) (%reported-prop node name)))
         (facts (list `(:event ,id ,view ,handle ,name ,commit))))
    (flet ((fact (&rest fact) (push fact facts)))
      ;; an alert's :button has a handler or not by the label of the payload
      (when (and (eq name :button) (typep node 'alert)
                 (cdr (assoc (first payload) (alert-buttons node) :test #'equal)))
        (fact :handler handle :button))
      (when owned
        (fact :handler handle name))
      ;; an agent's :menu is the :open of the menu the node's :CONTEXT-MENU
      ;; names: it has a handler while that menu is mounted
      (when (and (eq name :menu) mnode (%context-menu mirror mnode))
        (fact :handler handle :menu))
      (when (and (eq name :select) payload (%proper-list-p (first payload)))
        (fact :selects id (length (first payload)))
        (dolist (key (first told))
          (when (stack-logic:logic-constant-p key)
            (fact :selects-key id key))))
      (when (and (eq name :drop) node (not (typep node 'window)))
        (let ((constant-p (stack-logic:logic-constant-p (second payload))))
          (when (and source constant-p)
            (fact :drop id source (second payload)))
          (unless (and constant-p (%drop-source-known-p mirror source (first payload)))
            (fact :drop-source-unknown id))))
      (when author
        (fact :author id author))
      (when queued
        (fact :queued id))
      (when target
        (fact :target id target))
      (when (or owned target)
        (fact :edits id handle))
      (dolist (field edited)
        (fact :edits id field))
      (when saw-p
        (fact :saw id)
        ;; a secret value differs from whatever the sender names: the answer must
        ;; not tell a right guess
        (when (and target
                   (let ((value (%current-prop mirror mnode target)))
                     (or (not (equal saw value))
                         (and (%secrecy mirror mnode) (not (%open-p target value))))))
          (fact :saw-differs id)))
      (dolist (rule (%stale-declared run mnode name mirror))
        (fact :stale-declared id rule))
      (when forced
        (fact :forced id forced)))
    (values (nreverse facts) target)))

(defun %refusal (run id facts)
  "UI thread: why RUN refuses the event ID whose facts are FACTS -> (values
reason rank), the refusal of the lowest rank, or NIL. One read of the base."
  (let ((answers (%answers (%run-base run)
                           `(and (aggregate :min ?rank ?x (:refused ,id ?x ?y))
                                 (:refused ,id ?rank ?reason))
                           facts)))
    (values (%answer '?reason answers) (%answer '?rank answers))))

(defun %judge (run id facts trial)
  "UI thread: the one entry point for judging an event (UI-DELIVER and UI-ACT)
-> (values reason rank facts): the refusal, or NIL, and the facts it was
judged with. When nothing refuses and the rules say (:speculate ID) (the stale
rule :rebase), TRIAL (a thunk) asks the update: the reason it returns is the
fact (:rejected ID REASON), and the event is judged again."
  (multiple-value-bind (reason rank) (%refusal run id facts)
    (let ((rejected (and (null reason)
                         (%answers (%run-base run) `(:speculate ,id) facts)
                         (funcall trial))))
      (if rejected
          (let ((facts (append facts (list `(:rejected ,id ,rejected)))))
            (multiple-value-bind (reason rank) (%refusal run id facts)
              (values reason rank facts)))
          (values reason rank facts)))))

(defun %explain-refusal (run id reason rank facts)
  "UI thread -> (values because proof): logic-protocol's proof of (:refused ID
RANK REASON) with FACTS assumed, and the base facts it rests on. A proof that
rests on what the run assumed about the sender alone ((:outside ID), (:denied
ID); slice UV) is given the event's own fact first, so a text can name the
node and the view."
  (let ((proof (stack-logic:explain (%run-base run) (list :refused id rank reason)
                                    :assume facts)))
    (if (typep proof 'stack-logic:proof)
        (let ((because (copy-tree (stack-logic:proof-base-facts proof))))
          (values (if (and (not (%because because :event))
                           (or (%because because :outside) (%because because :denied)
                               (%because because :inactive)))
                      (cons (copy-tree (first facts)) because)
                      because)
                  proof))
        (values (list (first facts)) nil))))

(defun %shown-value (run handle prop)
  "UI thread: the current value of PROP of the mounted node HANDLE (of any
mirror of RUN) as an explanation shows it: :REDACTED for a :SECRET node, as
the agent tree does."
  (let* ((mirror (%handle-mirror run handle))
         (mnode (%mirror-node mirror handle)))
    (let ((value (%current-prop mirror mnode prop)))
      (if (and (%secrecy mirror mnode) (not (%open-p prop value)))
          :redacted
          value))))

(defun %because (because relation)
  "The first fact of RELATION among BECAUSE, or NIL."
  (find relation because :key #'first))

(defun %node-text (run handle)
  "The node HANDLE (of any mirror of RUN) as a refusal text names it: its key
path, as UI-PATH-STRING prints it."
  (let ((table (make-hash-table)))
    (setf (gethash handle table) t)
    (let ((path (cdr (first (%commit-paths (or (%handle-mirror run handle) (%run-mirror run))
                                           table nil)))))
      (if path
          (ui-path-string path)
          (format nil "node ~D" handle)))))

(defgeneric ui-refusal-text (reason because run)
  (:documentation "The text of a refusal for a person: REASON (a keyword), the
facts it rests on (BECAUSE, the base facts of the proof) and the run. A
program adds methods (EQL on the reason) for the reasons of its own rules.
The default method: the reason's name in lower case, a colon, a space and the
facts; for a reason the update gave (a (:rejected ID REASON) fact), \"REASON:
the update refused the message\". No text contains a value.")
  (:method (reason because run)
    (declare (ignore run))
    (if (%because because :rejected)
        (format nil "~(~A~): the update refused the message" reason)
        (format nil "~(~A~): ~{~S~^ ~}" reason because)))
  (:method ((reason (eql :gone)) because run)
    (declare (ignore run))
    (let ((event (%because because :event)))
      (cond ((or (null event) (%because because :rejected))
             (call-next-method))
            ((%because because :source-gone)
             (format nil "gone: view ~A has no such node as the one that was dragged" (third event)))
            ;; slice UV: mounted, but not in the sender's tree
            ((%because because :outside)
             (format nil "gone: node ~D is not in the tree of view ~A"
                     (fourth event) (third event)))
            (t (format nil "gone: node ~D is not mounted" (fourth event))))))
  (:method ((reason (eql :denied)) because run)
    ;; slice UV: the run's :VIEW-ACCESS policy did not permit the event
    (let ((event (%because because :event)))
      (if (and event (%because because :denied))
          (format nil "denied: view ~A may not ~(~A~) ~A"
                  (third event) (fifth event) (%node-text run (fourth event)))
          (call-next-method))))
  (:method ((reason (eql :stale)) because run)
    ;; which of the stale texts: the relation the proof rests on (wording)
    (let ((event (%because because :event))
          (target (%because because :target))
          (changed (%because because :changed))
          (handler-set (%because because :handler-set))
          (kept (%because because :kept))
          (commit (%because because :commit)))
      (cond ((or (null event) (%because because :rejected))
             (call-next-method))
            ((%because because :row-gone)
             (format nil "stale: a row of ~A that the event names is gone"
                     (%node-text run (fourth event))))
            ((and target (%because because :saw-differs))
             (format nil "stale: ~(~S~) of ~A is no longer the value the sender saw"
                     (third target) (%node-text run (fourth event))))
            (changed
             (format nil "stale: ~S changed ~(~S~) of ~A since commit ~D, which the event was made against"
                     (fifth changed) (third changed) (%node-text run (fourth event))
                     (sixth event)))
            (handler-set
             (format nil "stale: the ~(~S~) handler of ~A was set in commit ~D; the event was made against commit ~D"
                     (third handler-set) (%node-text run (fourth event))
                     (fourth handler-set) (sixth event)))
            (kept
             (format nil "stale: the event was made against commit ~D; the run keeps commits after ~D"
                     (sixth event) (second kept)))
            (commit
             (format nil "stale: the event names commit ~D; the run is at commit ~D"
                     (sixth event) (second commit)))
            (t (call-next-method)))))
  (:method ((reason (eql :disabled)) because run)
    (let ((event (%because because :event))
          (inactive (%because because :inactive)))
      (cond ((or (null event) (%because because :rejected))
             (call-next-method))
            (inactive
             (format nil "disabled: ~A is inside ~A, which is disabled"
                     (%node-text run (fourth event)) (%node-text run (fourth inactive))))
            (t (format nil "disabled: ~A is disabled" (%node-text run (fourth event)))))))
  (:method ((reason (eql :hidden)) because run)
    (let ((event (%because because :event))
          (inactive (%because because :inactive)))
      (cond ((or (null event) (null inactive))
             (call-next-method))
            ((eql (fourth event) (fourth inactive))
             (format nil "hidden: ~A is hidden" (%node-text run (fourth event))))
            (t (format nil "hidden: ~A is inside ~A, which is hidden"
                       (%node-text run (fourth event))
                       (%node-text run (fourth inactive)))))))
  (:method ((reason (eql :no-handler)) because run)
    (let ((event (%because because :event)))
      (if (and event (not (%because because :rejected)))
          (format nil "no-handler: ~A has no ~(~S~) handler"
                  (%node-text run (fourth event)) (fifth event))
          (call-next-method)))))

;;; Slice UN: the texts of the two reasons its default rules give.

(defmethod ui-refusal-text ((reason (eql :selection)) because run)
  (let ((event (%because because :event))
        (mode (%because because :selection-mode))
        (selects (%because because :selects)))
    (cond ((or (null event) (null mode) (%because because :rejected))
           (call-next-method))
          (selects
           (format nil "selection: ~A takes one key (its mode is ~(~S~)); the selection names ~D"
                   (%node-text run (fourth event)) (third mode) (third selects)))
          (t (format nil "selection: ~A takes no selection (its mode is ~(~S~))"
                     (%node-text run (fourth event)) (third mode))))))

(defmethod ui-refusal-text ((reason (eql :drop)) because run)
  (let ((event (%because because :event))
        (drop (%because because :drop)))
    (if (and event drop (eql (third drop) (fourth event))
             (not (%because because :rejected)))
        (format nil "drop: ~A is not dropped on itself" (%node-text run (fourth event)))
        (call-next-method))))

(defmethod ui-refusal-text ((reason (eql :drop-source)) because run)
  (declare (ignore because run))
  "drop: the program has rules about drops, and the source of this one is not known")

(defmethod ui-refusal-text ((reason (eql :drop-text)) because run)
  (declare (ignore because run))
  (format nil "drop-text: not a text of at most ~D characters" +ui-dropped-text-limit+))

(defmethod ui-refusal-text ((reason (eql :read-only)) because run)
  (let ((field (second (%because because :read-only))))
    (if (and field (not (%because because :rejected)))
        (format nil "read-only: ~A is read-only: the program changes it, a person does not"
                (%node-text run field))
        (call-next-method))))

;;; ---- 2 to 4. The run's internal rules ----

(defparameter +offline-strictness+ '((:block . 1) (:drop . 2) (:queue . 3))
  "The offline rules, strictest first: rule -> its rank.")

(defparameter +offline-default-drop+ '(:resize :focus :pointer :key :range :search :drop-text)
  "The events that are :drop when no declaration matches; the rest are :queue.
Slice UN: a combobox's :search (what was typed while away is not worth
sending later).")

(defparameter +request-events+ '((alert . :close) (file-chooser . :cancel))
  "The nodes that ask a view a question: class -> the event whose handler gets
the cancel form.")

(defparameter +run-rules+
  '(;; 2. the offline rule. Asked with (:ask EVENT PATH) and (:isa CLASS).
    (stack-logic:rule (:event-ok ?i) :- (:any-event ?i))
    (stack-logic:rule (:event-ok ?i) :- (:decl-event ?i ?e) (:ask ?e ?p))
    (stack-logic:rule (:class-ok ?i) :- (:any-class ?i))
    (stack-logic:rule (:class-ok ?i) :- (:decl-class ?i ?c) (:isa ?c))
    (stack-logic:rule (:path-ok ?i) :- (:any-path ?i))
    (stack-logic:rule (:path-ok ?i) :- (:decl-path ?i ?p) (:ask ?e ?p))
    (stack-logic:rule (:match ?i)
     :- (:decl ?i ?r) (:event-ok ?i) (:class-ok ?i) (:path-ok ?i))
    (stack-logic:rule (:matched 1) :- (:match ?i))
    (stack-logic:rule (:candidate ?s ?r) :- (:match ?i) (:decl ?i ?r) (:strict ?r ?s))
    (stack-logic:rule (:candidate ?s :drop)
     :- (:ask ?e ?p) (:default-drop ?e) (not (:matched 1)) (:strict :drop ?s))
    (stack-logic:rule (:candidate ?s :queue)
     :- (:ask ?e ?p) (not (:default-drop ?e)) (not (:matched 1)) (:strict :queue ?s))
    (stack-logic:rule (:offline ?r)
     :- (aggregate :min ?s ?x (:candidate ?x ?y)) (:candidate ?s ?r))
    ;; 3. ops or tree. Asked with (:commit NOW) (:kept K) and, when the view
    ;; named a commit, (:has C).
    (stack-logic:rule (:since ?c)
     :- (:has ?c) (:commit ?now) (:kept ?k) (>= ?c ?k) (<= ?c ?now))
    (stack-logic:rule (:has-since 1) :- (:since ?c))
    (stack-logic:rule (:resync :ops) :- (:since ?c))
    (stack-logic:rule (:resync :tree) :- (:commit ?now) (not (:has-since 1)))
    ;; 4. the cancel set. Asked with (:detached VIEW), (:view ID LINK) per view
    ;; left and, per mounted node of an asking class, (:node ORDER HANDLE)
    ;; (:isa-node HANDLE CLASS) (:handler HANDLE EVENT).
    (stack-logic:rule (:shown ?h) :- (:view-shows ?v ?h))
    (stack-logic:rule (:cancel ?order ?h ?n)
                      :- (:detached ?v) (:node ?order ?h) (not (:shown ?h)) (:isa-node ?h ?c)
                      (:asks ?c ?n) (:handler ?h ?n)))
  "The internal rules of a run (file header, 2 to 4).")

(defun %check-declarations (declarations rules)
  "DECLARATIONS, a list of (rule &key event class key-path) with RULE one of
RULES, or a TYPE-ERROR."
  (flet ((bad (datum type)
           (error 'type-error :datum datum :expected-type type)))
    (unless (%proper-list-p declarations)
      (bad declarations 'list))
    (dolist (declaration declarations declarations)
      (unless (and (consp declaration) (%proper-list-p declaration)
                   (evenp (length (rest declaration))))
        (bad declaration `(cons (member ,@rules) list)))
      (unless (member (first declaration) rules)
        (bad (first declaration) `(member ,@rules)))
      (loop for (key value) on (rest declaration) by #'cddr
            do (case key
                 ((:event :class)
                  (unless (and (symbolp value)
                               (or (null value) (stack-logic:logic-constant-p value)))
                    (bad value 'symbol)))
                 (:key-path
                  (unless (%proper-list-p value)
                    (bad value 'list)))
                 (t (bad key '(member :event :class :key-path))))))))

(defun %check-offline-rules (declarations)
  "DECLARATIONS, a list of (rule &key event class key-path), or a TYPE-ERROR."
  (%check-declarations declarations (mapcar #'car +offline-strictness+)))

(defun %offline-paths (declarations)
  "The key paths DECLARATIONS name, each once. A key path is a list, which is
not a logic constant: in the facts it is its position here, from 1."
  (remove-duplicates (loop for declaration in declarations
                           for path = (getf (rest declaration) :key-path)
                           when path collect path)
                     :test #'equal :from-end t))

(defun %path-constant (paths key-path)
  (let ((position (position key-path paths :test #'equal)))
    (if position (1+ position) 0)))

(defun %run-facts (declarations paths)
  "The standing facts of a run's internal program: the fixed tables and the
offline DECLARATIONS, numbered from 1."
  (append
   (loop for (rule . rank) in +offline-strictness+ collect `(:strict ,rule ,rank))
   (loop for event in +offline-default-drop+ collect `(:default-drop ,event))
   (loop for (class . event) in +request-events+ collect `(:asks ,class ,event))
   (loop for (rule . criteria) in declarations
         for i from 1
         for event = (getf criteria :event)
         for class = (getf criteria :class)
         for path = (getf criteria :key-path)
         append (list `(:decl ,i ,rule)
                      (if event `(:decl-event ,i ,event) `(:any-event ,i))
                      (if class `(:decl-class ,i ,class) `(:any-class ,i))
                      (if path
                          `(:decl-path ,i ,(%path-constant paths path))
                          `(:any-path ,i))))))

;;; ---- 5. The audience rules (slice UV; brief: "UV contract") ----
;;; Who is owed a value a view, the display or an agent reported, and which
;;; view is asked a question about a node, are a rule set of the run:
;;; :AUDIENCE-RULES, public data like the event rules, in the base beside them.
;;;   (ui-audience-rules &key (echo :run)) -> a fresh list of the default rules
;;;   (ui-run-audience-rules run)
;;; Assumed while one reported value is judged (%OWED-ECHOES,
;;; src/audience.lisp): (:echo SOURCE HANDLE PROP), SOURCE the reporting view's
;;; id or :DISPLAY; (:shows V) for each view not given up on whose tree holds
;;; the node, and for :DISPLAY when the run's mirror does. The rules derive
;;; (:echo-to V). The default rules derive none (0.5.0: per-view echo is
;;; opt-in); ECHO :PER-VIEW adds the one rule that owes it to everyone else.
;;; Assumed while a view is chosen for a question (UI-REQUEST-VIEW): (:shows V)
;;; for each connected view, and :DISPLAY, that shows the node; (:causing V)
;;; for the view that caused the message; (:turn V N), the display 0, then the
;;; views in attach order. The rules derive (:ask RANK V); +ASK-RULES+, fixed
;;; and beside them in the base, pick the lowest rank and within it the first
;;; turn: (:ask-first V).

(defparameter +audience-rules+
  '((stack-logic:rule (:ask 20 ?v) :- (:causing ?v) (:shows ?v))
    (stack-logic:rule (:ask 40 ?v) :- (:shows ?v)))
  "The default audience rules: the view that caused the message is asked when
it shows the node, else whoever shows it. Nobody is owed a reported value.")

(defparameter +echo-per-view-rule+
  '(stack-logic:rule (:echo-to ?v) :- (:echo ?s ?h ?p) (:shows ?v) (/= ?v ?s))
  "The audience rule of :ECHO :PER-VIEW: a reported value is owed to everyone
who shows the node but the one who reported it.")

(defparameter +ask-rules+
  '((stack-logic:rule (:ask-rank ?r) :- (aggregate :min ?r ?x (:ask ?x ?y)))
    (stack-logic:rule (:ask-turn ?n ?v) :- (:ask-rank ?r) (:ask ?r ?v) (:turn ?v ?n))
    (stack-logic:rule (:ask-first ?v)
                      :- (aggregate :min ?n ?x (:ask-turn ?x ?y)) (:ask-turn ?n ?v)))
  "The selection among the (:ask RANK V) the audience rules derive: the lowest
rank, and within it the first turn. Fixed, in the base of every run.")

(defun ui-audience-rules (&key (echo :run))
  "A fresh list of the default audience rules of a run, as logic-protocol rule
forms (slice UV): who is owed a reported value, and which view is asked.
ECHO :RUN (the default): nobody is owed a value a view, the display or an
agent reported, as in 0.5.0. ECHO :PER-VIEW: the same rules and one more,
last: the value is owed to every other audience that shows the node. Anything
else is a TYPE-ERROR. A run takes them as :AUDIENCE-RULES."
  (check-type echo (member :run :per-view))
  (copy-tree (if (eq echo :per-view)
                 (append +audience-rules+ (list +echo-per-view-rule+))
                 +audience-rules+)))

(defun %derives-p (rules relation)
  "Does a rule form of RULES have RELATION as the relation of its head? Read
from the forms, once, when a run is made: what no rule derives is not asked."
  (and (cl:some (lambda (rule)
                  (and (consp rule) (consp (cdr rule)) (consp (second rule))
                       (eq relation (first (second rule)))))
                rules)
       t))

(defun %view-options (&key (commit-history 32) away-timeout offline-rules
                        (event-rules (ui-event-rules)) stale-rules
                        restoration view-rules (choose-rules (ui-choose-rules))
                        (view-class :full) (audience-rules (ui-audience-rules))
                        (view-access :act) debugger (act-history 32))
  "The UD, UR, UL and UV options of a run, checked -> the initargs of UI-RUN
that hold them. A bad value is a TYPE-ERROR; a logic backend without the
features the rules need is a UI-ERROR; a bad rule set signals logic-protocol's
own conditions, with their restarts. In the calling thread of RUN-UI and
MAKE-UI-RUN. VIEW-RULES and CHOOSE-RULES (slice UL) and AUDIENCE-RULES with
the selection rules of :ask (slice UV) go into the base beside the event
rules, so one program serves the event rules, the chooses, the audiences and
UI-QUERY. RESTORATION: an alist (view . record), checked as a report is.
VIEW-ACCESS: a level or a policy, as AGENT-ACCESS-POLICY takes them."
  (check-type commit-history (integer 0))
  (check-type away-timeout (or null (real (0))))
  (check-type debugger (or null function))
  (check-type act-history (integer 0))
  (check-type event-rules list)
  (check-type view-rules list)
  (check-type choose-rules list)
  (check-type view-class (and symbol (not null)))
  (check-type audience-rules list)
  (%check-offline-rules offline-rules)
  (%check-declarations stale-rules +stale-rules+)
  (%check-logic-backend)
  (let ((paths (%offline-paths offline-rules))
        (rules (append event-rules view-rules choose-rules audience-rules +ask-rules+)))
    (list :commit-history commit-history
          :away-timeout away-timeout
          :offline-rules offline-rules
          :offline-paths paths
          :event-rules event-rules
          :stale-rules stale-rules
          :view-rules view-rules
          :choose-rules choose-rules
          :restoration (%restoration-table restoration)
          :view-class view-class
          :audience-rules audience-rules
          :view-access view-access
          ;; the TYPE-ERROR of a bad level is AGENT-ACCESS-POLICY's
          :view-policy (agent-access-policy view-access)
          :echo-ruled (%derives-p rules :echo-to)
          :derived-facts
          (remove-if-not (lambda (relation) (%derives-p rules relation))
                         '(:view-fact :fact))
          ;; slice UT
          :debugger debugger
          :act-history act-history
          :base (%make-base (if (%drop-ruled-p rules)
                                (append rules (copy-tree +drop-source-rules+))
                                rules))
          :rules-program (stack-logic:make-program
                          :rules +run-rules+
                          :facts (%run-facts offline-rules paths)))))

(defun %class-matches-p (class declared)
  "Is CLASS (a symbol) DECLARED or one of its subclasses, as for UI-FIND?"
  (or (eq class declared)
      (and (find-class class nil) (find-class declared nil)
           (subtypep class declared))))

(defun ui-offline-rule (run class key-path event)
  "What a view does with EVENT on a node of CLASS at KEY-PATH while its link is
away: :QUEUE, :DROP or :BLOCK. Any thread."
  (%check-run run 'ui-offline-rule)
  (check-type class symbol)
  (check-type key-path list)
  (check-type event (and symbol (not null)))
  (%answer '?rule
           (%answers (%run-rules-program run) '(:offline ?rule)
                     (cons `(:ask ,event ,(%path-constant (%run-offline-paths run) key-path))
                           (loop for declared in (remove-duplicates
                                                  (loop for declaration in (ui-run-offline-rules run)
                                                        for c = (getf (rest declaration) :class)
                                                        when c collect c))
                                 when (%class-matches-p class declared)
                                   collect `(:isa ,declared))))))

(defun %resync-kind (run commit &optional (kept (- (%run-commit run)
                                                   (length (%run-commit-log run)))))
  "UI thread: :OPS when RUN still keeps every commit after COMMIT (an integer,
or NIL: the view has nothing), else :TREE. KEPT (slice UV): the commit from
which the asker's ops are kept, when that is later than the run's (a view
attached since: UI-RESYNC's :VIEW)."
  (%answer '?kind
           (%answers (%run-rules-program run) '(:resync ?kind)
                     (list* `(:commit ,(%run-commit run))
                            `(:kept ,kept)
                            (and commit `((:has ,commit)))))))

(defun %cancel-set (run view)
  "UI thread, after VIEW (an id) was given up on: (handle event) of each
request to cancel, in tree order (the run's mirror, then the class mirrors).
Slice UV: a request is cancelled when no view that is left shows its node:
(:view-shows ID HANDLE) per view left and request in its tree."
  (let ((facts (list `(:detached ,view)))
        (requests '())
        (order 0))
    (labels ((walk (class mnode)
               (let ((h (mnode-handle mnode))
                     (node (mnode-node mnode)))
                 (incf order)
                 (loop for (request . event) in +request-events+
                       when (typep node request)
                         do (push `(:node ,order ,h) facts)
                            (push `(:isa-node ,h ,request) facts)
                            (pushnew (cons class h) requests :test #'equal)
                            (when (node-handler node event)
                              (push `(:handler ,h ,event) facts)))
                 (dolist (child (mnode-children mnode))
                   (walk class child)))))
      (let ((mirror (%run-mirror run)))
        (when mirror
          (dolist (root (mirror-roots mirror))
            (walk nil root))))
      (loop for (class . entry) in (%run-class-mirrors run)
            do (dolist (root (mirror-roots (%class-mirror-mirror entry)))
                 (walk class root))))
    (when requests
      (dolist (left (%run-views run))
        (loop for (class . h) in requests
              when (and (eq class (%view-mclass left)) (%view-holds-p run left h))
                do (push `(:view-shows ,(%view-id left) ,h) facts))))
    (loop for answer in (%answers (%run-rules-program run) '(:cancel ?order ?h ?n) facts)
          collect (list (cdr (assoc '?h answer)) (cdr (assoc '?n answer))))))
