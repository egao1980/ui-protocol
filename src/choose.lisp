(in-package #:ui-protocol)

;;; Choose, and facts about views (slice UL, 0.6.0; brief: "UL contract",
;;; Choose (F12)).
;;;
;;; A CHOOSE (src/nodes.lisp) holds alternatives; the run mounts the one its
;;; rules choose. Nothing here decides by code: eligibility is a query of the
;;; alternative's :WHEN body on the run's fact base, the choice is a query of
;;; (:chosen C ?i) with the choose's (:alternative C I) and (:eligible C I)
;;; assumed, what a choose depends on is a query of a second program that
;;; holds facts about the rule forms (+DEPENDS-RULES+), and why is
;;; logic-protocol's proof. The one function that decides is %CHOOSE-INDEX.
;;;
;;; Facts (the base of src/rules.lisp):
;;;   (:view-fact VIEW NAME VALUE)  a fact a view reported about itself; one
;;;                                 value per view and name (UI-SET-VIEW-FACT)
;;;   (:fact NAME VALUE)            a fact of the program's; one value per
;;;                                 name (the command SET-FACT)
;;;   (:view VIEW CLASS), (:link VIEW LINK)
;;;                                 the run's UD views: from the attach, the
;;;                                 link at each transition, both gone when
;;;                                 the view is given up, with its
;;;                                 :view-facts (%VIEW-LINK-FACTS)
;;;   (:alternative C I), (:eligible C I)
;;;                                 assumed while a choose is decided: its
;;;                                 alternatives; those whose :WHEN holds. C
;;;                                 is the choose's key path as
;;;                                 UI-PATH-STRING prints it, I the index
;;;   (:chosen C I)                 what the choose rules derive. Of several
;;;                                 answers the lowest index is mounted;
;;;                                 none: no node
;;; NIL is no value: it retracts. The base keeps no fact about a choice.
;;;
;;; Rules are data on the run: :VIEW-RULES (default none) and :CHOOSE-RULES
;;; (default (ui-choose-rules): the lowest eligible index) are in the base
;;; beside the event rules (%VIEW-OPTIONS), so an alternative names a derived
;;; relation and UI-QUERY reads the same rules.
;;;
;;; Deciding. %COMMIT-TREE (src/run.lisp) gives the reconciler a resolver
;;; (%CHOICE-RESOLVER): where the reconciler computes keys it asks for the
;;; node of each CHOOSE, with the choose's key path. The run decides for the
;;; view :DISPLAY (a symbol named ?VIEW in a :WHEN body is bound to it by
;;; substitution) on the base as it stands before the commit, and keeps one
;;; record per choose of the tree (%RUN-CHOICES, in tree order).
;;;
;;; Revalidation. A change of a fact is no message: no UI-UPDATE, no UI-VIEW;
;;; the run keeps the tree of the last view. After a change outside a batch
;;; (UI-SET-VIEW-FACT, a view's attach or link transition) %REVALIDATE decides
;;; again the chooses whose :DEPENDS covers the changed fact; when a choice
;;; differs from the mounted one it reconciles the kept tree again
;;; (%COMMIT-TREE): a commit, numbered, sent to views, reported, attributed
;;; to the principal of the view that reported. A fact no choose reads, and
;;; one that leaves every choice as it was, cause no commit. A SET-FACT of an
;;; update belongs to its batch: the batch's commit decides with the fact.
;;;
;;; (ui-choices &key run) -> one plist per choose of the current tree, in
;;; tree order (any thread, read access):
;;;   (:path KEY-PATH :view :display :chosen NAME-or-NIL
;;;    :alternatives (NAME…) :depends (…) :because (…))
;;; :DEPENDS is read from the rules, not from a run of them: the base
;;; relations the choose rules and the :WHEN bodies reach through the run's
;;; rules, sorted by SORT-FACTS; (:view-fact NAME) and (:fact NAME) name one
;;; fact, (RELATION) covers a relation. :BECAUSE is the base facts of the
;;; proof of (:chosen C I), without the :alternative facts.

;;; A revalidation commit decides nothing twice: %REVALIDATE hands
;;; %COMMIT-TREE the decisions it made and the kept choice of every choose
;;; that does not read the changed fact, and the resolver takes them as they
;;; are (%CHOICE-RESOLVER, DECIDED). So a choose that reads a fact a commit
;;; wrote (:commit, :mounted) keeps its choice through a revalidation for
;;; another fact; the next batch's commit decides every choose.

;;; ---- 0.10.0: facts about nodes (ui-protocol#47) ----
;;;   (:node-fact VIEW PATH NAME VALUE)  a fact a view reported about a node it
;;;                                 shows (UI-SET-NODE-FACT); one value per
;;;                                 view, node and name. PATH is the key path
;;;                                 as UI-PATH-STRING prints it, as in
;;;                                 (:chosen C I)
;;; They are to a node what the :view-facts are to a view: the same constants,
;;; the same revalidation, and :DEPENDS names one as (:node-fact NAME). A fact
;;; stands while the node it was reported for is mounted at that key path. A
;;; commit that takes the node away, builds it again or moves it retracts the
;;; fact (%DROP-NODE-FACTS), then the chooses that read it are decided again: a
;;; commit of its own, the program's, when a choice differs. A view that is
;;; given up takes its node facts along; a quit takes them all.
;;; The run's NODE-FACTS slot is view id -> node handle -> (key-path path-string
;;; . ((name . value) ...)): which mounted node a fact of the base is about, and
;;; the value to compare a report with, so an unchanged one reads and writes
;;; nothing of the base.

;;; ---- Rules ----

(defparameter +choose-rules+
  '((stack-logic:rule (:outranked ?c ?i) :- (:eligible ?c ?i) (:eligible ?c ?j) (< ?j ?i))
    (stack-logic:rule (:chosen ?c ?i) :- (:eligible ?c ?i) (not (:outranked ?c ?i))))
  "The default choose rules: the lowest eligible index.")

(defun ui-choose-rules ()
  "A fresh list of the default choose rules, as logic-protocol rule forms."
  (copy-tree +choose-rules+))

(defparameter +named-facts+ '((:fact . 0) (:view-fact . 1) (:node-fact . 2))
  "Relation -> the place of the fact's name among its arguments: a literal of
such a relation with a constant there depends on that one fact.")

(defparameter +assumed-relations+ '(:alternative :eligible)
  "The relations a decision assumes: no base fact stands behind them.")

(defparameter +depends-rules+
  '(;; (:reads H R): a rule of head relation H (or the choose H, by its path
    ;; string) has a body literal of relation R. (:names H R N): that literal
    ;; names the fact N. (:covers H R): it may match any fact of R.
    ;; (:derived R): R has a rule, or is assumed.
    (stack-logic:rule (:from ?c ?h) :- (:reads ?c ?h))
    (stack-logic:rule (:from ?c ?r) :- (:from ?c ?h) (:reads ?h ?r))
    (stack-logic:rule (:source ?c ?c) :- (:reads ?c ?r))
    (stack-logic:rule (:source ?c ?h) :- (:from ?c ?h))
    (stack-logic:rule (:depends-on ?c ?r) :- (:source ?c ?h) (:covers ?h ?r) (not (:derived ?r)))
    (stack-logic:rule (:depends-on-fact ?c ?r ?n) :- (:source ?c ?h) (:names ?h ?r ?n)
     (not (:derived ?r)) (not (:depends-on ?c ?r))))
  "What a choose depends on, over facts about rule forms (%LITERAL-FACTS).")

(defun %check-constant (object)
  (unless (stack-logic:logic-constant-p object)
    (error 'type-error :datum object
                       :expected-type '(satisfies stack-logic:logic-constant-p)))
  object)

;;; ---- Facts about rule forms, and what a choose depends on ----

(defun %literal-atoms (literal)
  "The atoms LITERAL (a body literal) reads: its own, a negation's, an
aggregate's; none for a built-in."
  (cond ((stack-logic:builtin-literal-p literal) nil)
        ((stack-logic:aggregate-literal-p literal)
         (loop for inner in (stack-logic:aggregate-body literal)
               append (%literal-atoms inner)))
        ((stack-logic:logic-atom-p literal) (list literal))
        ((and (consp literal) (eq (first literal) 'not))
         (%literal-atoms (second literal)))))

(defun %literal-facts (head literals)
  "The facts of +DEPENDS-RULES+ for LITERALS, the body of HEAD (a relation,
or a choose's path string)."
  (loop for literal in literals
        append (loop for atom in (%literal-atoms literal)
                     for relation = (stack-logic:atom-relation atom)
                     for args = (stack-logic:atom-args atom)
                     for place = (cdr (assoc relation +named-facts+))
                     for name = (and place (nth place args))
                     collect (list :reads head relation)
                     collect (if (and place (< place (length args))
                                      (stack-logic:logic-constant-p name))
                                 (list :names head relation name)
                                 (list :covers head relation)))))

(defun %depends-program (run)
  "UI thread: the program that answers what a choose of RUN depends on: the
facts about RUN's rules (they never change) under +DEPENDS-RULES+. Made when
first asked."
  (or (%run-depends run)
      (setf (%run-depends run)
            (let ((rules (stack-logic:program-rules (%run-base run))))
              (stack-logic:make-program
               :rules +depends-rules+
               :facts (remove-duplicates
                       (append (loop for relation in +assumed-relations+
                                     collect (list :derived relation))
                               (loop for rule in rules
                                     append (loop for head in (stack-logic:rule-head-atoms rule)
                                                  for relation = (stack-logic:atom-relation head)
                                                  collect (list :derived relation)
                                                  append (%literal-facts
                                                          relation
                                                          (stack-logic:rule-body rule)))))
                       :test #'equal))))))

(defstruct (%choice (:constructor %make-choice (path string choose index place)))
  "A CHOOSE of the tree last reconciled. PATH: its key path; STRING: the path
as the rules see it; INDEX: the alternative mounted, or NIL; PLACE: the
sibling positions from the root down; DEPENDS: :DEPENDS of UI-CHOICES, read
when first asked."
  path string choose index place (depends :unread))

(defun %alternative-literals (alternative)
  "ALTERNATIVE's :WHEN body for the view the run decides for."
  (%bind-view (%alternative-body alternative) :display))

(defun %choice-reads (run choice)
  "UI thread: :DEPENDS of CHOICE (fresh)."
  (when (eq :unread (%choice-depends choice))
    (let* ((c (%choice-string choice))
           (assumed (cons (list :reads c :chosen)
                          (loop for alternative in (choose-alternatives (%choice-choose choice))
                                append (%literal-facts c (%alternative-literals alternative)))))
           (program (%depends-program run)))
      (setf (%choice-depends choice)
            (stack-logic:sort-facts
             (append (loop for answer in (%answers program (list :depends-on c '?r) assumed)
                           collect (list (cdr (assoc '?r answer))))
                     (loop for answer in (%answers program (list :depends-on-fact c '?r '?n)
                                                   assumed)
                           collect (list (cdr (assoc '?r answer)) (cdr (assoc '?n answer)))))))))
  (copy-tree (%choice-depends choice)))

;;; ---- The decision ----

(defun %alternative-facts (choose string)
  (loop for nil in (choose-alternatives choose)
        for i from 0
        collect (list :alternative string i)))

(defun %choose-index (run choose string)
  "UI thread: the decision. The index of the alternative of CHOOSE (STRING:
its key path as the rules see it) that RUN's rules choose on the fact base as
it stands, or NIL."
  (let* ((base (%run-base run))
         (alternatives (choose-alternatives choose))
         (eligible (loop for alternative in alternatives
                         for i from 0
                         for body = (%alternative-literals alternative)
                         when (or (null body) (%answers base (cons 'and body)))
                           collect (list :eligible string i)))
         (indices (loop for answer in (%answers base (list :chosen string '?i)
                                                (append (%alternative-facts choose string)
                                                        eligible))
                        for i = (cdr (assoc '?i answer))
                        when (and (integerp i) (< -1 i (length alternatives)))
                          collect i)))
    (and indices (reduce #'min indices))))

(defun %place< (a b)
  "Tree order of two places (lists of sibling positions)."
  (loop
    (cond ((null b) (return nil))
          ((null a) (return t))
          ((< (first a) (first b)) (return t))
          ((> (first a) (first b)) (return nil)))
    (pop a)
    (pop b)))

(defun %choice-resolver (run &optional decided)
  "UI thread -> (values resolve choices): RESOLVE is what %RECONCILE asks for
the node of a CHOOSE (choose key-path place -> node or NIL); CHOICES, called
after the reconcile, gives the records of the chooses it asked for, in tree
order. DECIDED (a revalidation, %REVALIDATE): an EQUAL table, key path string
-> (choose . index), of decisions that stand; a choose found there is not
decided again."
  (let ((choices '()))
    (values (lambda (choose key-path place)
              (let* ((string (ui-path-string key-path))
                     (stands (and decided (gethash string decided)))
                     (index (if (and stands (eq choose (car stands)))
                                (cdr stands)
                                (%choose-index run choose string))))
                (push (%make-choice key-path string choose index place) choices)
                (and index (alternative-node (nth index (choose-alternatives choose))))))
            (lambda ()
              (sort choices #'%place< :key #'%choice-place)))))

(defun %concerned-p (run choice changed)
  "Does CHOICE read one of CHANGED: (RELATION NAME) for one fact, (RELATION)
for a relation?"
  (let ((depends (%choice-reads run choice)))
    (loop for key in changed
            thereis (or (member key depends :test #'equal)
                        (member (list (first key)) depends :test #'equal)))))

(defun %revalidate (run changed principal view)
  "UI thread, after facts changed outside a batch (CHANGED: the keys, as
%CONCERNED-P reads them): decide again, once, the chooses that read them;
when a choice differs from the mounted one, reconcile the kept tree and
commit, for PRINCIPAL through VIEW (an id, or NIL). The commit takes the
decisions made here and keeps the choice of every choose that does not read
CHANGED; only a choose the new choice brings into the tree is decided by it.
A batch that still has to render decides with its own commit. Slice UV: a
choose of a class mirror that reads CHANGED and would choose otherwise makes
the commit too; the commit decides the chooses of the class mirrors again."
  (when (and changed
             (%run-live-p run)
             (%run-mirror run)
             (not (%run-dirty run)))
    (let ((decided (make-hash-table :test 'equal))
          (differs nil))
      (dolist (choice (%run-choices run))
        (let* ((mounted (%choice-index choice))
               (index (if (%concerned-p run choice changed)
                          (%choose-index run (%choice-choose choice) (%choice-string choice))
                          mounted)))
          (unless (eql index mounted)
            (setf differs t))
          (setf (gethash (%choice-string choice) decided)
                (cons (%choice-choose choice) index))))
      (loop for (nil . entry) in (%run-class-mirrors run)
            do (dolist (choice (%class-mirror-choices entry))
                 (when (and (%concerned-p run choice changed)
                            (not (eql (%choice-index choice)
                                      (%choose-index run (%choice-choose choice)
                                                     (%choice-string choice)))))
                   (setf differs t))))
      (when differs
        (let ((by (%run-batch-by run))
              (views (%run-batch-views run)))
          (setf (%run-batch-by run) nil
                (%run-batch-views run) nil)
          (%batch-note run principal view)
          (unwind-protect (%commit-tree run (%run-tree run) decided)
            (setf (%run-batch-by run) by
                  (%run-batch-views run) views)))))))

;;; ---- Facts ----

(defun %view-link-facts (run view link)
  "UI thread, from %LINK-CHANGED: VIEW has LINK now. Keep (:view ID CLASS) and
(:link ID LINK); a view that is given up leaves no fact, its :view-facts and
:node-facts included -> the keys of what changed, for %REVALIDATE."
  (let* ((id (%view-id view))
         (gone (eq link :detached))
         (mine (lambda (relation place)
                 (remove id (%base-relation run relation)
                         :key (lambda (fact) (nth place fact)) :test-not #'equal)))
         (links (funcall mine :link 1))
         (views (funcall mine :view 1))
         (reported (and gone (funcall mine :view-fact 1)))
         (nodes (and gone (funcall mine :node-fact 1)))
         (view-fact (list :view id (%view-class view))))
    (%base-update run
                  (unless gone
                    (list (list :link id link) view-fact))
                  (append links reported nodes (and gone views)))
    (when gone
      (remhash id (%run-node-facts run)))
    (append (list (list :link))
            (when (or gone (not (member view-fact views :test #'equal)))
              (list (list :view)))
            (loop for fact in reported collect (list :view-fact (third fact)))
            (%node-fact-keys nodes))))

(defun ui-set-view-fact (run view name value)
  (%check-ui-thread run 'ui-set-view-fact)
  (%check-constant name)
  (when value (%check-constant value))
  (let* ((known (%designated-view run view))
         (id (if known (%view-id known) view))
         (old (find-if (lambda (fact)
                         (and (equal id (second fact)) (equal name (third fact))))
                       (%base-relation run :view-fact))))
    (unless (equal value (fourth old))
      (%base-update run
                    (and value (list (list :view-fact id name value)))
                    (and old (list old)))
      ;; the report of a fact is the run's own message, whoever is on the stack
      (let ((*%view* nil)
            (*%ticket* nil)
            (*%sender* nil))
        (dolist (entry (%run-subscriptions run))
          (destructuring-bind (kind &rest args) (car entry)
            (when (and (eq kind :view-fact) (equal name (first args)))
              (ui-send (append (%ensure-list (second args)) (list id value)) run)))))
      (%revalidate run (list (list :view-fact name))
                   (if known (%view-principal known) +display-principal+)
                   (and known id)))
    value))

(defun ui-view-facts (run &optional view)
  (%check-ui-thread run 'ui-view-facts)
  (let ((facts (%base-relation run :view-fact)))
    (if view
        (remove view facts :key #'second :test-not #'equal)
        facts)))

(defun %node-fact-keys (facts)
  "The keys of FACTS, (:node-fact VIEW PATH NAME VALUE) each, as %CONCERNED-P
reads them."
  (remove-duplicates (loop for fact in facts collect (list :node-fact (fourth fact)))
                     :test #'equal))

(defun %drop-node-facts (run op-lists)
  "UI thread, from %COMMIT-TREE: a commit of OP-LISTS, the ops of each mirror,
is in RUN's mirrors. Retract the node facts whose node is not mounted at their
key path any more -> their keys, for %REVALIDATE. A node leaves its key path by
a :remove of it or of a node above it only, so nothing is looked at without
one; else the cost is the nodes that have facts."
  (let ((table (%run-node-facts run))
        (gone '()))
    (when (and (plusp (hash-table-count table))
               (cl:some (lambda (ops) (find :remove ops :key #'first)) op-lists))
      (maphash
       (lambda (id subjects)
         (let* ((view (%find-view run id))
                (mirror (if view (%view-mirror run view) (%run-mirror run))))
           (maphash (lambda (handle subject)
                      (destructuring-bind (path string &rest values) subject
                        (unless (equal path (%mirror-path mirror handle))
                          (loop for (name . value) in values
                                do (push (list :node-fact id string name value) gone))
                          (remhash handle subjects))))
                    subjects)))
       table)
      (%base-update run nil gone))
    (%node-fact-keys gone)))

(defun %forget-acts (run)
  "UI thread: hide the payloads in the act log that hold the text of a node that is
secret now."
  (let ((mirror (%run-mirror run)))
    (flet ((secret-p (mnode) (%secrecy mirror mnode)))
      (bt:with-lock-held ((%run-lock run))
        (setf (%run-act-log run)
              (loop for (subjects . record) in (%run-act-log run)
                    for mnode = (%mirror-lookup mirror (getf record :path))
                    collect (cons subjects
                                  (if (and (getf record :payload)
                                           (or (loop for handle in subjects
                                                       thereis (secret-p (%mirror-node
                                                                          mirror handle)))
                                               ;; a form built again
                                               (and mnode
                                                    (eq :submit (getf record :action))
                                                    (cl:some #'secret-p
                                                             (%subtree-mnodes mnode)))))
                                      (%without-payload record)
                                      (%told-act mirror record)))))))))

(defun %forget-kept-commits (run)
  "UI thread: note in each kept commit the nodes that are secret now, so that
%VIEW-FRAME-OPS leaves out what they held then."
  (let ((askers (loop for mirror in (%all-mirrors run)
                      collect (cons mirror (%secrecy-asker mirror)))))
    (loop for (n . ops) in (%run-commit-log run)
          for extra = (cdr (assoc n (%run-extras run)))
          for all = (append ops
                            (and extra
                                 (append
                                  (loop for (handle prop value) in (%extra-echoes extra)
                                        collect (list :set handle prop value))
                                  (loop for (nil . more) in (append (%extra-mirrors extra)
                                                                    (%extra-subtrees extra)
                                                                    (%extra-turns extra))
                                        append more))))
          for hushes = (loop for (mirror . is) in askers
                             append (%hushes all nil mirror (constantly nil) is))
          when hushes
            do (unless extra
                 (setf extra (%make-extra 0 nil nil nil nil nil))
                 (push (cons n extra) (%run-extras run)))
               (loop for (handle . hush) in hushes
                     for known = (cdr (assoc handle (%extra-secrets extra)))
                     do (cond ((null known)
                               (push (cons handle hush) (%extra-secrets extra)))
                              ;; the stricter one stays
                              ((not (eq (%hush-secrecy known) :inside))
                               (setf (%hush-secrecy known) (%hush-secrecy hush))))))))

(defun %forget-node-facts (run)
  "UI thread: retract the node facts that hold a string about a node that is secret
now -> their keys."
  (let ((gone '()))
    (loop for id being the hash-keys of (%run-node-facts run) using (hash-value subjects)
          for view = (%find-view run id)
          for mirror = (if view (%view-mirror run view) (%run-mirror run))
          do (loop for handle being the hash-keys of subjects using (hash-value subject)
                   when (%secrecy mirror (%mirror-node mirror handle))
                     do (destructuring-bind (string &rest values) (rest subject)
                          (setf (cddr subject)
                                (loop for entry in values
                                      if (stringp (cdr entry))
                                        do (push (list :node-fact id string (car entry)
                                                       (cdr entry))
                                                 gone)
                                      else
                                        collect entry)))))
    (when gone
      (%base-update run nil gone))
    (%node-fact-keys gone)))

(defun %forget-secrets (run commits)
  "UI thread, from %COMMIT-TREE: a commit is in RUN's mirrors; COMMITS is (old .
ops) per mirror. When one of its ops may have made a node secret, forget what was
kept from when it was public: payloads in the act log, values in the commits a
view may still ask for, the current values in explained refusals (all of them:
they do not say whose they are), and the node facts that hold a string -> the
keys of those, for %REVALIDATE."
  (when (loop for (old . ops) in commits
                thereis (loop for op in ops
                                thereis (case (first op)
                                          (:set (and (eq (third op) :a11y)
                                                     (getf (fourth op) :secret)))
                                          (:create (loop for mirror in (%all-mirrors run)
                                                           thereis (%secret-mnode-p
                                                                    (%mirror-node
                                                                     mirror (second op)))))
                                          (:insert (%moved-p old op)))))
    (%forget-acts run)
    (%forget-kept-commits run)
    (dolist (view (%run-views run))
      (loop for entry being the hash-values of (%view-explanations view)
            when (getf (car entry) :current)
              do (setf (car entry) (copy-list (car entry))
                       (getf (car entry) :current) :redacted)))
    (%forget-node-facts run)))

(defun ui-set-node-fact (run view key-path name value)
  "UI thread. VIEW (a view id of RUN, or :DISPLAY, the backend's own display)
reports a fact about the node it shows at KEY-PATH, its width for one:
(:node-fact VIEW PATH NAME VALUE) is in the fact base, PATH being the key path
as UI-PATH-STRING prints it. One value per view, node and name; a VALUE of NIL
retracts it. NAME and VALUE are constants of logic-protocol, as for
UI-SET-VIEW-FACT (a list or a float is a TYPE-ERROR). -> VALUE.

It is a fact, not a message: the chooses that read NAME are decided again, and
there is a commit when a choice differs. The value the fact has already does
nothing at all. The fact goes when the node leaves KEY-PATH (removed, built
again, or moved to another parent: report it again there) and when VIEW is
given up.

Signals UI-UNKNOWN-VIEW, and UI-NOT-ACTIONABLE with the action :node-fact and
the reason :missing when VIEW shows no node at KEY-PATH (NIL is then nothing to
retract). A backend does not call it inside an op or BACKEND-COMMIT, where no
choose is decided again: it queues the report with UI-CALL, and the node may be
gone when that runs."
  (%check-ui-thread run 'ui-set-node-fact)
  (check-type key-path list)
  (%check-constant name)
  (when value (%check-constant value))
  (let* ((known (%designated-view run view))
         (id (if known (%view-id known) view))
         (mirror (if known (%view-mirror run known) (%run-mirror run)))
         (mnode (%mirror-lookup mirror key-path))
         (handle (and mnode (mnode-handle mnode)))
         (table (%run-node-facts run)))
    (if (and mnode (or (null known) (%view-holds-p run known handle)))
        (let* ((subjects (gethash id table))
               (subject (and subjects (gethash handle subjects)))
               (old (assoc name (cddr subject) :test #'equal))
               ;; what a view says about a secret node is no road for its text
               (told (if (and (stringp value) (%secrecy mirror mnode)) :redacted value)))
          (unless (equal told (cdr old))
            (unless subjects
              (setf subjects (setf (gethash id table) (make-hash-table))))
            (unless subject
              (setf subject (list (%mirror-path mirror handle) (ui-path-string key-path))
                    (gethash handle subjects) subject))
            (flet ((fact (entry)
                     (list :node-fact id (second subject) (car entry) (cdr entry))))
              ;; the caller keeps its strings
              (let ((new (and told (cons (%plain-copy name) (%plain-copy told)))))
                (%base-update run
                              (and new (list (fact new)))
                              (and old (list (fact old))))
                (setf (cddr subject) (if new
                                         (cons new (remove old (cddr subject)))
                                         (remove old (cddr subject))))))
            (%revalidate run (list (list :node-fact name))
                         (if known (%view-principal known) +display-principal+)
                         (and known id))))
        (when value
          (%not-actionable run :node-fact key-path :missing)))
    value))

(defun ui-node-facts (run &optional view key-path)
  "UI thread. The facts views reported about their nodes, (:node-fact VIEW PATH
NAME VALUE) each, PATH being the key path as UI-PATH-STRING prints it: all of
them, or those of VIEW (a view id, or :DISPLAY) and of the node at KEY-PATH. A
fresh list."
  (%check-ui-thread run 'ui-node-facts)
  (check-type key-path list)
  (let ((path (and key-path (ui-path-string key-path))))
    (%plain-copy
     (remove-if-not (lambda (fact)
                      (and (or (null view) (equal view (second fact)))
                           (or (null path) (equal path (third fact)))))
                    (%base-relation run :node-fact)))))

(defun %set-fact (run name value)
  "UI thread, the command (:fact NAME VALUE): the program's fact NAME is VALUE
now; NIL retracts it. No commit of its own: the batch's decides with it."
  (%check-constant name)
  (when value (%check-constant value))
  (let ((old (find name (%base-relation run :fact) :key #'second :test #'equal)))
    (unless (equal value (third old))
      (%base-update run
                    (and value (list (list :fact name value)))
                    (and old (list old))))
    value))

;;; ---- The read ----

(defun %choice-because (run choice)
  "UI thread: the base facts CHOICE's alternative stands on: those of the
proof of (:chosen C I) on a copy of the base that has each alternative's
:WHEN body as the rule of its (:eligible C I)."
  (let ((index (%choice-index choice)))
    (when index
      (let* ((c (%choice-string choice))
             (choose (%choice-choose choice))
             (program (stack-logic:copy-program (%run-base run))))
        (stack-logic:add-rules
         program
         (loop for alternative in (choose-alternatives choose)
               for i from 0
               collect `(stack-logic:rule (:eligible ,c ,i) :- (:alternative ,c ,i)
                                          ,@(%alternative-literals alternative))))
        (let ((proof (stack-logic:explain program (list :chosen c index)
                                          :assume (%alternative-facts choose c))))
          (when (typep proof 'stack-logic:proof)
            (stack-logic:sort-facts
             (copy-tree (remove-if (lambda (fact) (member (first fact) +assumed-relations+))
                                   (stack-logic:proof-base-facts proof))))))))))

(defun %choice-plist (run choice)
  (let* ((alternatives (choose-alternatives (%choice-choose choice)))
         (index (%choice-index choice)))
    (list :path (copy-list (%choice-path choice))
          :view :display
          :chosen (and index (alternative-name (nth index alternatives)))
          :alternatives (mapcar #'alternative-name alternatives)
          :depends (%choice-reads run choice)
          :because (%choice-because run choice))))

(defun ui-run-choices (run)
  "UI thread. What UI-CHOICES says of RUN, a run object, for its backend: no
agent access is asked, so a run with :AGENT-ACCESS :NONE answers too. A backend
reads in :DEPENDS which facts about nodes a choose wants (UI-SET-NODE-FACT)."
  (%check-ui-thread run 'ui-run-choices)
  (loop for choice in (%run-choices run)
        collect (%choice-plist run choice)))

(defun ui-choices (&key run)
  (let ((run (%designated-run run)))
    (%check-read run nil)
    (%on-ui-thread run (lambda () (ui-run-choices run)))))
