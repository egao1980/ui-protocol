(in-package #:ui-protocol)

;;; The rule sets of the run (slice UD; brief: "UD contract", "Where the rules
;;; live"). Workspace rule: rules go through the logic family.
;;;
;;; Four decisions of the run are logic-protocol rule sets, evaluated on
;;; LOGIC-PROTOCOL:*LOGIC-BACKEND* (the Datalog backend, which the system
;;; depends on, sets it when it loads). What stays in Lisp is fact building:
;;; reading the mirror and the kept ops, SUBTYPEP for a class, EQUAL for a key
;;; path. Every evaluation goes through %ANSWERS, a read (QUERY with :ASSUME)
;;; of a program nobody writes after it was made, so it is safe from any
;;; thread.
;;;
;;; 1. The event rules: public data. (ui-event-rules) -> a fresh list of the
;;;    default (rule HEAD :- BODY...) forms; a run takes :EVENT-RULES and
;;;    (ui-run-event-rules run) reads them. RULE is LOGIC-PROTOCOL:RULE;
;;;    logic-protocol matches it and the other reserved words by name, and a
;;;    variable is any symbol whose name starts with ?, so a program appends
;;;    rules read in its own package. The rules derive
;;;    (:refused ID RANK REASON) from the facts the run gives:
;;;      (:event ID VIEW HANDLE NAME COMMIT)  the event being judged
;;;      (:commit N)                 the run's current commit
;;;      (:kept N)                   events made against commit N or later can
;;;                                  still be compared
;;;      (:mounted HANDLE) (:enabled HANDLE)
;;;      (:handler HANDLE NAME)      the node has a handler for that event now:
;;;                                  what UI-DISPATCH would deliver to (an
;;;                                  alert's :button with the label of the
;;;                                  payload; :close on the only window root,
;;;                                  which quits)
;;;      (:handler-set HANDLE NAME N)  kept commit N set the prop that holds
;;;                                  that handler (a :set op on it, or the
;;;                                  :create of the node)
;;;    No :refused fact: the event is applied. Else the reason of the lowest
;;;    rank; a tie gives the first reason in logic-protocol's order. Default
;;;    ranks: 10 :gone, 20 :stale, 30 :disabled, 40 :no-handler.
;;;    The tree facts are built when a view sends, once per commit.
;;; 2. The offline rule (UI-OFFLINE-RULE): of the run's declarations that
;;;    match, the strictest; with none, the default.
;;; 3. Ops or tree (UI-RESYNC): ops while the run keeps every commit after the
;;;    one the view has.
;;; 4. The cancel set (a detach): the mounted requests with a handler, when no
;;;    view is left.
;;; 2 to 4 are internal: one program per run, made with the run, holding the
;;; rules and the facts of the run's offline declarations.

(defun %answers (program pattern &optional facts)
  "The answers of PATTERN on PROGRAM with FACTS assumed, in logic-protocol's
order. A read: any thread. The one call into the logic family."
  (stack-logic:query program pattern :assume facts))

(defun %answer (variable answers)
  "VARIABLE's value in the first of ANSWERS, or NIL."
  (cdr (assoc variable (first answers))))

;;; ---- 1. The event rules ----

(defparameter +event-rules+
  '((stack-logic:rule (:refused ?e 10 :gone)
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
     :- (:event ?e ?v ?h ?n ?c) (:mounted ?h) (not (:handler ?h ?n))))
  "The default event rules (file header).")

(defun ui-event-rules ()
  "A fresh list of the default event rules, as logic-protocol rule forms."
  (copy-tree +event-rules+))

(defparameter +handler-props+
  (append (loop for (event . slot) in +event-slots+
                collect (cons (intern (symbol-name slot) :keyword) event))
          '((:buttons . :button)))
  "Prop -> the event whose handler it holds (:on-click -> :click, ...; an
alert's :buttons hold its :button handlers).")

(defun %tree-facts (run)
  "UI thread: the facts of RUN's mounted tree and kept commits (file header)."
  (let* ((mirror (%run-mirror run))
         (now (%run-commit run))
         (log (%run-commit-log run))
         (facts (list `(:commit ,now) `(:kept ,(- now (length log))))))
    (labels ((fact (&rest fact) (push fact facts))
             (walk (mnode)
               (let ((h (mnode-handle mnode))
                     (node (mnode-node mnode)))
                 (fact :mounted h)
                 (when (%current-prop mirror mnode :enabled)
                   (fact :enabled h))
                 (loop for (event . nil) in +event-slots+
                       when (node-handler node event)
                         do (fact :handler h event))
                 ;; UI-DISPATCH quits there: the event has somewhere to go
                 (when (and (typep node 'window) (null (node-handler node :close))
                            (%only-window-root-p mirror mnode))
                   (fact :handler h :close))
                 (mapc #'walk (mnode-children mnode))))
             (set-fact (h prop n)
               (let ((event (cdr (assoc prop +handler-props+))))
                 (when event
                   (fact :handler-set h event n)))))
      (when mirror
        (mapc #'walk (mirror-roots mirror)))
      (loop for (n . ops) in log
            do (dolist (op ops)
                 (destructuring-bind (kind h &rest args) op
                   (when (eq kind :set)
                     (set-fact h (first args) n))
                   (when (eq kind :create)
                     (loop for (prop . nil) in (second args)
                           do (set-fact h prop n)))))))
    facts))

(defun %judge-program (run)
  "UI thread: RUN's event rules with the tree facts of its current commit.
Built when a view sends, kept until the commit (or the run's state) changes."
  (let ((memo (%run-judge run))
        (now (%run-commit run))
        (state (%run-state run)))
    (if (and memo (eql now (first memo)) (eq state (second memo)))
        (third memo)
        (let ((program (stack-logic:copy-program (%run-event-program run)
                                                 :facts (%tree-facts run))))
          (setf (%run-judge run) (list now state program))
          program))))

(defun %event-facts (run view id handle name commit payload)
  "The facts of one event: the event itself and, for an alert's :button, whether
the label of PAYLOAD has a handler (it depends on the payload)."
  (let* ((mnode (%mirror-node (%run-mirror run) handle))
         (node (and mnode (mnode-node mnode))))
    (list* `(:event ,id ,view ,handle ,name ,commit)
           (and (eq name :button) (typep node 'alert)
                (cdr (assoc (first payload) (alert-buttons node) :test #'equal))
                `((:handler ,handle :button))))))

(defun %event-refusal (run view id handle name commit payload)
  "UI thread: why RUN refuses the event (the reason of the lowest rank), or NIL."
  (%answer '?reason
           (%answers (%judge-program run)
                     `(and (aggregate :min ?rank ?x (:refused ,id ?x ?y))
                           (:refused ,id ?rank ?reason))
                     (%event-facts run view id handle name commit payload))))

;;; ---- 2 to 4. The run's internal rules ----

(defparameter +offline-strictness+ '((:block . 1) (:drop . 2) (:queue . 3))
  "The offline rules, strictest first: rule -> its rank.")

(defparameter +offline-default-drop+ '(:resize :focus :pointer :key)
  "The events that are :drop when no declaration matches; the rest are :queue.")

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
    (stack-logic:rule (:left 1) :- (:view ?v ?l))
    (stack-logic:rule (:cancel ?order ?h ?n)
     :- (:detached ?v) (not (:left 1)) (:node ?order ?h) (:isa-node ?h ?c)
     (:asks ?c ?n) (:handler ?h ?n)))
  "The internal rules of a run (file header, 2 to 4).")

(defun %check-offline-rules (declarations)
  "DECLARATIONS, a list of (rule &key event class key-path), or a TYPE-ERROR."
  (flet ((bad (datum type)
           (error 'type-error :datum datum :expected-type type)))
    (unless (%proper-list-p declarations)
      (bad declarations 'list))
    (dolist (declaration declarations declarations)
      (unless (and (consp declaration) (%proper-list-p declaration)
                   (evenp (length (rest declaration))))
        (bad declaration '(cons (member :queue :drop :block) list)))
      (unless (assoc (first declaration) +offline-strictness+)
        (bad (first declaration) '(member :queue :drop :block)))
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

(defun %view-options (&key (commit-history 32) away-timeout offline-rules
                        (event-rules (ui-event-rules)))
  "The UD options of a run, checked -> the initargs of UI-RUN that hold them.
A bad value is a TYPE-ERROR; a bad event rule set signals logic-protocol's own
conditions, with their restarts. In the calling thread of RUN-UI and
MAKE-UI-RUN."
  (check-type commit-history (integer 0))
  (check-type away-timeout (or null (real (0))))
  (check-type event-rules list)
  (%check-offline-rules offline-rules)
  (let ((paths (%offline-paths offline-rules)))
    (list :commit-history commit-history
          :away-timeout away-timeout
          :offline-rules offline-rules
          :offline-paths paths
          :event-rules event-rules
          :event-program (stack-logic:make-program :rules event-rules)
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

(defun %resync-kind (run commit)
  "UI thread: :OPS when RUN still keeps every commit after COMMIT (an integer,
or NIL: the view has nothing), else :TREE."
  (let ((now (%run-commit run)))
    (%answer '?kind
             (%answers (%run-rules-program run) '(:resync ?kind)
                       (list* `(:commit ,now)
                              `(:kept ,(- now (length (%run-commit-log run))))
                              (and commit `((:has ,commit))))))))

(defun %cancel-set (run view)
  "UI thread, after VIEW (an id) was given up on: (handle event) of each
request to cancel, in tree order."
  (let ((mirror (%run-mirror run))
        (facts (list `(:detached ,view)))
        (order 0))
    (labels ((walk (mnode)
               (let ((h (mnode-handle mnode))
                     (node (mnode-node mnode)))
                 (incf order)
                 (loop for (class . event) in +request-events+
                       when (typep node class)
                         do (push `(:node ,order ,h) facts)
                            (push `(:isa-node ,h ,class) facts)
                            (when (node-handler node event)
                              (push `(:handler ,h ,event) facts)))
                 (mapc #'walk (mnode-children mnode)))))
      (when mirror
        (mapc #'walk (mirror-roots mirror))))
    (loop for (id . link) in (%view-links run)
          do (push `(:view ,id ,link) facts))
    (loop for answer in (%answers (%run-rules-program run) '(:cancel ?order ?h ?n) facts)
          collect (list (cdr (assoc '?h answer)) (cdr (assoc '?n answer))))))
