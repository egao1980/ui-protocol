(in-package #:ui-protocol)

;;; The reconciler (brief: "The reconciler").
;;;
;;; (reconcile mirror tree) -> (values ops mirror)
;;; MIRROR is NIL (nothing mounted) or a mirror RECONCILE returned; it is
;;; opaque and never modified (RECONCILE is a pure function: the same mirror
;;; and tree always give EQUAL ops, however often it is called). TREE is a
;;; view: a WINDOW, a TRAY, or a list of them (NIL: no roots).
;;;
;;; Ops (an op list is a fresh list of fresh lists):
;;;   (:create handle class props)  CLASS the node's class name (a symbol),
;;;                                 PROPS its NODE-PROPS
;;;   (:set handle prop value)
;;;   (:insert parent handle index) parent 0 is the app (roots)
;;;   (:remove parent handle)
;;;   (:destroy handle)
;;; Handles are positive integers, allocated 1, 2, 3, ... in the order of the
;;; :create ops, never reused within the life of a mirror chain (the next
;;; handle is part of the mirror).
;;;
;;; Algorithm (exact; the op order is part of the contract):
;;; DIFF-CHILDREN parent old-children new-children:
;;;   1. Removals, in old order: every old child whose effective key is not
;;;      among the new children's, or whose new namesake has another class:
;;;      (:remove parent h) (:destroy h). Its subtree's handles are forgotten
;;;      (one remove and one destroy for the subtree root only).
;;;   2. Let L be the kept old children in old order. For each new child N at
;;;      index i, in order:
;;;      - kept (same key, same class), handle h: when L[i] is not N's node,
;;;        emit (:remove parent h) (:insert parent h i) and move it to index
;;;        i of L. Then DIFF-NODE h old new.
;;;      - otherwise: BUILD N, emit (:insert parent h i), put it at index i
;;;        of L.
;;; DIFF-NODE h old new: (:set h prop value) for every prop whose value is
;;;   not EQUAL to the mirror's, in prop order; then DIFF-CHILDREN h.
;;; BUILD node: (:create h class props) with a fresh handle h; then for each
;;;   child at index i in order: BUILD child, (:insert h child-h i). (A
;;;   subtree is complete before it is inserted into the live tree.)
;;; Roots are the children of the app: DIFF-CHILDREN 0 old-roots new-roots.
;;;
;;; Consequences the tests pin: an equal view gives NIL; a moved keyed child
;;; is removed and inserted, never re-created; a changed handler is a :set.
;;;
;;; Tree checks (UI-TREE-ERROR, REASON :placement unless said otherwise):
;;; a root that is not a WINDOW or a TRAY; a WINDOW or TRAY below a root;
;;; a MENU-BAR, DIALOG, ALERT or FILE-CHOOSER whose parent is not a WINDOW;
;;; a MENU, MENU-ITEM or MENU-SEPARATOR outside a MENU-BAR, MENU or TRAY;
;;; a child that is not a node (reason :node), CANVAS:LIVE-REGION or
;;; CANVAS:FILE-INPUT (reason :node).
;;; Two siblings with EQUAL effective keys: UI-DUPLICATE-KEY (KEY-PATH the
;;; parent's key path, NIL for roots; KEY the key) with the restart
;;; USE-POSITIONS: every child of that parent gets its positional key
;;; (CLASS-NAME POSITION) for this reconcile.
;;;
;;; Echo suppression (rule 6): the run records in its mirror the value an
;;; event reports (see UI-DISPATCH); a tree that then carries the same value
;;; emits no :set, a different one emits a :set. The tree of the last view,
;;; reconciled again for a fact, does not answer the event: %KEEP-REPORTED
;;; (src/run.lisp, 0.17.2).

;;; ---- Slice UL (0.6.0): linear in the siblings, run keys, CHOOSE ----
;;; The op lists above do not change by one op; what changed is how they are
;;; found, and three additions.
;;;
;;; Normalising. The new tree is walked first (%NORMALISE), parent before
;;; children, into NNODEs (key, node, row index, children). Per parent, in
;;; the 0.5.0 order (%SIBLING-ENTRIES): placement of each child; under a
;;; COLLECTION a row without an explicit key is UI-TREE-ERROR :row-key;
;;; effective keys; UI-DUPLICATE-KEY for the first key, in sibling order,
;;; that another sibling has (by table: %FIRST-DUPLICATE); each CHOOSE is
;;; replaced by the node the run chose for it (RESOLVE; the chosen node is
;;; keyed by the choose's key, (choose POSITION) without :KEY, and placement
;;; is checked for it; no eligible alternative: no node; RECONCILE itself has
;;; no RESOLVE and signals UI-TREE-ERROR :choose); then the run's filter (the
;;; unsupported-node restarts). So every tree condition is signalled before
;;; the first op is computed, in the order 0.5.0 signalled them.
;;;
;;; Linear diff. DIFF-CHILDREN finds a new child's old node by an EQUAL
;;; table of the old children's keys. Step 2 keeps WAITING, the kept old
;;; children not placed yet, in old order: a kept child that is the head of
;;; WAITING is in its place (no op); any other is (:remove) (:insert) and is
;;; marked placed, to be skipped when it reaches the head. That is the list
;;; L of the algorithm above without walking it, so one commit costs time
;;; linear in the siblings of each parent it diffs.
;;;
;;; Run keys (key form (:run-key NAME), src/nodes.lisp). A run-keyed node is
;;; unique in a tree: %NORMALISE collects NAME -> nnode; a second parent with
;;; the same name is UI-DUPLICATE-KEY, reason :duplicate-run-key, key path
;;; that parent's, restart USE-PLAIN-KEYS (no run key moves anything in this
;;; reconcile). Two siblings with one run key are the sibling condition
;;; above. An old node is a MOVER when the new tree holds its run key on a
;;; node of the same class. A run-keyed node that stays under its parent is
;;; an ordinary kept child. Added to the algorithm:
;;;   1. Removals: an old child that is not kept and is a mover:
;;;      (:remove parent h), no :destroy; nothing if it was taken out
;;;      already. An old child that is not kept and is no mover: first every
;;;      mover below it is taken out, in old tree order, without looking
;;;      below a mover ((:remove its-parent h) each), then (:remove parent h)
;;;      (:destroy h).
;;;   2. DIFF-CHILDREN and BUILD, a new child that is no kept child and whose
;;;      run key names a mover: (:remove old-parent h) unless it was taken
;;;      out already, (:insert parent h i), then DIFF-NODE of the mover
;;;      against the new node. No :create.
;;;   3. A mover is taken out once, where the reconciler first meets it.
;;;   4. The same run key on a node of another class: remove and destroy the
;;;      old node, build the new one.
;;; SHELTER holds the old ancestors of the movers, so a destroy looks below
;;; a node only where a mover is; a tree without run keys pays nothing.
;;; The mirror keeps NAME -> mnode (MIRROR-RUNS), each mnode its parent's
;;; handle and, for a row of a COLLECTION, its index (MNODE-ROW).

;;; ---- Mirror ----
;;; A mirror is never modified once RECONCILE returned it. INDEX (handle ->
;;; mnode) is filled while its own mirror is built. OVERRIDES holds the echoed
;;; values ((handle . prop) . value) the run recorded since that reconcile;
;;; %MIRROR-ECHO returns a new mirror, so the one RECONCILE was given stays
;;; as it was.

(defstruct (mnode (:constructor %mnode (handle key class props node children
                                               &optional (parent 0) row)))
  handle key class props node children
  ;; slice UL: the parent's handle (0 for a root); the row's index when the
  ;; parent is a COLLECTION, else NIL
  parent row)

(defstruct (mirror (:constructor %mirror (next roots index &optional overrides runs)))
  next roots index overrides
  ;; slice UL: run key name -> mnode (an EQUAL table), or NIL
  runs)

(defun %empty-mirror (&optional (next 1))
  (%mirror next '() (make-hash-table)))

(defun %current-prop (mirror mnode prop)
  "MNODE's current value of PROP: an echoed value first, else the mounted one."
  (let ((o (assoc (cons (mnode-handle mnode) prop) (mirror-overrides mirror) :test #'equal)))
    (if o (cdr o) (cdr (assoc prop (mnode-props mnode))))))

(defun %mirror-echo (mirror handle prop value)
  (let ((m (copy-mirror mirror)))
    (push (cons (cons handle prop) value) (mirror-overrides m))
    m))

(defun %mirror-node (mirror handle)
  (and mirror (gethash handle (mirror-index mirror))))

(defun %mirror-handle-key (mirror handle)
  (let ((e (%mirror-node mirror handle)))
    (and e (mnode-key e))))

(defun %mirror-lookup (mirror key-path)
  "The mnode mounted at KEY-PATH (a non-empty list of effective keys), or NIL."
  (when (and mirror key-path)
    (let ((nodes (mirror-roots mirror)) (found nil))
      (dolist (key key-path found)
        (setf found (find key nodes :key #'mnode-key :test #'equal))
        (unless found (return nil))
        (setf nodes (mnode-children found))))))

(defun %mirror-path (mirror handle)
  "The key path of the node HANDLE of MIRROR, by its parent chain (the cost
is the depth), or NIL when MIRROR has no such node."
  (let ((path '()))
    (loop for m = (%mirror-node mirror handle) then (%mirror-node mirror (mnode-parent m))
          while m
          do (push (mnode-key m) path))
    path))

(defun %mnode-flag (mirror mnode prop)
  "MNODE's current :ENABLED or :VISIBLE; true for a node without that prop."
  (or (null (assoc prop (mnode-props mnode)))
      (and (%current-prop mirror mnode prop) t)))

(defun %inactive (mirror mnode)
  "Why no user can act on MNODE now -> (values reason handle), or NIL. REASON is
:DISABLED or, when nothing disables it, :HIDDEN; HANDLE is the node that is so:
MNODE or the nearest node above it."
  (flet ((off (prop)
           (loop for m = mnode then (%mirror-node mirror (mnode-parent m))
                 while m
                 unless (%mnode-flag mirror m prop)
                   return (mnode-handle m))))
    (let ((disabled (off :enabled)))
      (if disabled
          (values :disabled disabled)
          (let ((hidden (off :visible)))
            (and hidden (values :hidden hidden)))))))

(defun %mirror-run-node (mirror name)
  "The mnode of MIRROR whose run key is NAME, or NIL."
  (let ((runs (and mirror (mirror-runs mirror))))
    (and runs (values (gethash name runs)))))

(defun %mnode-a11y (mnode)
  (cdr (assoc :a11y (mnode-props mnode))))

(defun %secret-mnode-p (mnode)
  "Is MNODE (or NIL) a node marked :A11Y (:SECRET T)? A class of another system
may leave :A11Y out of its NODE-PROPS: then the node itself says it."
  (and mnode
       (or (getf (%mnode-a11y mnode) :secret)
           (let ((node (mnode-node mnode)))
             (and (typep node 'ui-node) (getf (node-a11y node) :secret))))))

(defun %moved-p (old op)
  "Is OP, an (:insert parent handle index), the arrival of a mover: a node
the mirror OLD holds under another parent?"
  (let ((m (%mirror-node old (third op))))
    (and m (/= (mnode-parent m) (second op)))))

;;; ---- Tree checks and the sibling pass (shared with A11Y-VIOLATIONS) ----

(deftype %canvas-vocabulary ()
  '(or canvas:stack canvas:grid canvas:card canvas:details canvas:fieldset canvas:tabs
    canvas:code-block canvas:kv-list canvas:badge canvas:table canvas:form canvas:text-input
    canvas:textarea canvas:number-input canvas:date-input canvas:checkbox canvas:select-input
    canvas:submit-button canvas:chart))

(defun %node-p (object)
  (typep object '(or ui-node %canvas-vocabulary stack-html:html-node)))

(defun %raw-node-p (object)
  (and (typep object 'stack-html:html-node) (not (typep object 'ui-node))))

(defun %node-class (node)
  (class-name (class-of node)))

(defun %check-placement (parent node)
  "PARENT is :APP (roots) or the parent node. Placement table: src/reconcile.lisp header.
Slice UN: a MENU may be a direct child of a WINDOW (a context menu), and the
rows of a LISTBOX, COMBOBOX, TREE or TREE-ITEM are of their row class (reason
:row), which the constructors check for every row but a resolved CHOOSE."
  (unless (%node-p node)
    (error 'ui-tree-error :node node :reason :node))
  ;; ui-protocol#86: only MAKE-INSTANCE gets there; the condition prints the class alone
  (when (and (typep node 'alert)
             (not (let ((buttons (alert-buttons node)))
                    (and (%proper-list-p buttons) (cl:every #'consp buttons)))))
    (error 'ui-tree-error :node node :reason :buttons))
  (flet ((bad () (error 'ui-tree-error :node node :reason :placement)))
    (cond ((eq parent :app)
           (unless (typep node '(or window tray)) (bad)))
          ((typep node '(or window tray)) (bad))
          ((typep node '(or menu-bar dialog alert file-chooser))
           (unless (typep parent 'window) (bad)))
          ((typep node 'menu)
           (unless (typep parent '(or menu-bar menu tray window)) (bad)))
          ((typep node '(or menu-item menu-separator))
           (unless (typep parent '(or menu-bar menu tray)) (bad)))
          ((typep parent '(or listbox combobox))
           (unless (typep node 'option) (error 'ui-tree-error :node node :reason :row)))
          ((typep parent '(or tree tree-item))
           (unless (typep node 'tree-item)
             (error 'ui-tree-error :node node :reason :row))))))

(defun %positional-key (node position)
  (list (%node-class node) position))

(defun %explicit-key (node)
  "NODE's own key (:KEY, else the component id), or NIL. A CHOOSE: its :KEY."
  (or (and (typep node '(or ui-node choose)) (node-key node))
      (and (typep node 'canvas:component) (canvas:component-id node))))

(defun %effective-key (node position)
  (or (%explicit-key node)
      (%positional-key node position)))

(defun %first-duplicate (keys)
  "The first key, in sibling order, that another sibling has -> (values key t).
By table for a long list (ui-protocol#29): the same key as the pairwise search."
  (if (null (nthcdr 8 keys))
      (loop for (k . rest) on keys
            when (member k rest :test #'equal) return (values k t))
      (let ((count (make-hash-table :test 'equal)))
        (dolist (k keys) (incf (the fixnum (gethash k count 0))))
        (dolist (k keys)
          (when (> (the fixnum (gethash k count)) 1)
            (return (values k t)))))))

(defun %view-roots (tree)
  (cond ((null tree) '())
        ((listp tree) (%flatten tree))
        (t (list tree))))

(defun %sibling-entries (parent nodes parent-path filter resolve)
  "The sibling pass (file header, \"Normalising\"): NODES (a flat list) under
PARENT -> a fresh list of (key node position). Checks placement, row keys and
duplicate keys (restart USE-POSITIONS), resolves each CHOOSE through RESOLVE
(choose key-path position -> node or NIL; NIL as RESOLVE: UI-TREE-ERROR
:choose). Keys are computed before FILTER (node -> node or NIL), so a
substituted node keeps its key; POSITION is the place among NODES as written."
  (dolist (n nodes)
    (unless (typep n 'choose) (%check-placement parent n)))
  (let* ((rows-p (typep parent 'collection))
         (keys (loop for n in nodes
                     for i from 0
                     do (when (and rows-p (not (%explicit-key n)))
                          (error 'ui-tree-error :node n :reason :row-key))
                     collect (%effective-key n i))))
    (multiple-value-bind (dup found) (%first-duplicate keys)
      (when found
        (restart-case (error 'ui-duplicate-key :key-path parent-path :key dup
                                               :reason :duplicate-key)
          (use-positions ()
            :report "Key every child of this parent by its position."
            (setf keys (loop for n in nodes for i from 0 collect (%positional-key n i)))))))
    (flet ((chosen (choose key position)
             (unless resolve
               (error 'ui-tree-error :node choose :reason :choose))
             (let ((node (funcall resolve choose (append parent-path (list key)) position)))
               (when node (%check-placement parent node))
               node)))
      (loop for n in nodes
            for k in keys
            for i from 0
            for n1 = (if (typep n 'choose) (chosen n k i) n)
            for n2 = (if (and n1 filter) (funcall filter n1) n1)
            when n2 collect (list k n2 i)))))

(defstruct (nnode (:constructor %nnode (key node &optional row)))
  "One node of the normalised new tree: its effective key, the node (after
the filter, a choose resolved), its row index under a COLLECTION, its
children (nnodes)."
  key node row children)

(defun %normalise (tree filter resolve)
  "TREE (a view) -> (values roots runs): the normalised tree, a list of
nnodes, and the EQUAL table run key name -> nnode. Every tree condition is
signalled here, in the 0.5.0 order (file header). RESOLVE, when given, is
called for each CHOOSE with the choose, its key path and its place in the
tree as written: the list of sibling positions from the root down (the
sibling pass of a parent comes before its children's, so the calls are not
in tree order; the places are)."
  (let ((runs (make-hash-table :test 'equal))
        (plain nil))
    (labels ((register (nnodes path)
               (dolist (nn nnodes)
                 (let ((key (nnode-key nn)))
                   (when (and (consp key) (run-key-p key))
                     (if (gethash (cadr key) runs)
                         (restart-case (error 'ui-duplicate-key :key-path path :key key
                                                                :reason :duplicate-run-key)
                           (use-plain-keys ()
                             :report "Take run keys as plain keys for this reconcile: nothing moves between parents."
                             (setf plain t)
                             (clrhash runs)
                             (return)))
                         (setf (gethash (cadr key) runs) nn))))))
             (pass (parent nodes path place)
               (when nodes
                 (let* ((collection (and (typep parent 'collection) parent))
                        (indices (and collection (collection-indices collection)
                                      (coerce (collection-indices collection) 'simple-vector)))
                        (offset (and collection (not indices) (collection-offset collection)))
                        (entries (%sibling-entries
                                  parent nodes path filter
                                  (and resolve
                                       (lambda (choose key-path position)
                                         (funcall resolve choose key-path
                                                  (append place (list position)))))))
                        (nnodes (loop for (key node position) in entries
                                      collect (%nnode key node
                                                      (cond (indices (svref indices position))
                                                            (offset (+ offset position)))))))
                   (unless plain (register nnodes path))
                   (loop for nn in nnodes
                         for (nil nil position) in entries
                         do (let ((node (nnode-node nn)))
                              (setf (nnode-children nn)
                                    (pass node (node-children node)
                                          (append path (list (nnode-key nn)))
                                          ;; only a tree with a CHOOSE reads the places
                                          (and resolve (append place (list position)))))))
                   nnodes))))
      (values (pass :app (%view-roots tree) nil nil) runs))))

;;; ---- RECONCILE ----

(defun %reconcile (mirror tree filter &optional resolve)
  "RECONCILE with the run's two hooks: FILTER (the unsupported-node restarts)
and RESOLVE (the choice of a CHOOSE; NIL: a tree with a CHOOSE is refused)."
  (multiple-value-bind (news new-runs) (%normalise tree filter resolve)
    (let* ((old (or mirror (%empty-mirror)))
           (old-runs (mirror-runs old))
           (overrides (mirror-overrides old))
           (movers-p (and old-runs
                          (plusp (hash-table-count old-runs))
                          (plusp (hash-table-count new-runs))))
           (taken (and movers-p (make-hash-table)))
           (shelter (and movers-p (make-hash-table)))
           (next (mirror-next old))
           (index (make-hash-table))
           (runs (make-hash-table :test 'equal))
           (ops '()))
      (labels ((emit (&rest op) (push op ops))
               (class-of-new (nn) (%node-class (nnode-node nn)))
               (record (h nn props children parent)
                 (let* ((key (nnode-key nn))
                        (m (%mnode h key (class-of-new nn) (copy-alist props) (nnode-node nn)
                                   children parent (nnode-row nn))))
                   (when (and (consp key) (run-key-p key) (not (gethash (cadr key) runs)))
                     (setf (gethash (cadr key) runs) m))
                   (setf (gethash h index) m)))
               ;; ---- movers ----
               (old-mover-p (o)
                 (and movers-p
                      (let ((key (mnode-key o)))
                        (and (consp key) (run-key-p key)
                             (eq o (gethash (cadr key) old-runs))
                             (let ((nn (gethash (cadr key) new-runs)))
                               (and nn (eq (mnode-class o) (class-of-new nn))))))))
               (new-mover (nn)
                 (and movers-p
                      (let ((key (nnode-key nn)))
                        (and (consp key) (run-key-p key)
                             (eq nn (gethash (cadr key) new-runs))
                             (let ((o (gethash (cadr key) old-runs)))
                               (and o (eq (mnode-class o) (class-of-new nn)) o))))))
               (take (o)
                 (let ((h (mnode-handle o)))
                   (unless (gethash h taken)
                     (setf (gethash h taken) t)
                     (emit :remove (mnode-parent o) h))))
               (rescue (o)
                 (when (gethash (mnode-handle o) shelter)
                   (dolist (c (mnode-children o))
                     (if (old-mover-p c) (take c) (rescue c)))))
               (take-away (parent o)
                 (cond ((old-mover-p o) (take o))
                       (t (when movers-p (rescue o))
                          (emit :remove parent (mnode-handle o))
                          (emit :destroy (mnode-handle o)))))
               ;; ---- the 0.5.0 algorithm ----
               (build (nn parent)
                 (let* ((h (prog1 next (incf next)))
                        (props (node-props (nnode-node nn))))
                   (emit :create h (class-of-new nn) props)
                   (record h nn props
                           (loop for c in (nnode-children nn)
                                 for i from 0
                                 collect (place-new h c i))
                           parent)))
               (place-new (parent nn i)
                 (let ((o (new-mover nn)))
                   (cond (o (take o)
                            (emit :insert parent (mnode-handle o) i)
                            (diff-node o nn parent))
                         (t (let ((m (build nn parent)))
                              (emit :insert parent (mnode-handle m) i)
                              m)))))
               (diff-node (o nn parent)
                 (let* ((h (mnode-handle o))
                        (props (%props-after o (nnode-node nn)))
                        (olds (mnode-props o))
                        (aligned t)
                        (new-tail '()))
                   ;; the ordinary props, through :a11y (0.7.0's walk). What is
                   ;; left of each list after it is the extension tail (slice
                   ;; UN): NIL on both sides for a tree of 0.7.0.
                   (loop for rest on props
                         for (p . v) = (car rest)
                         for c = (pop olds)
                         for cell = (cond ((eq (car c) p) c)
                                          (t (setf aligned nil)
                                             (assoc p (mnode-props o))))
                         unless (equal v (if overrides (%current-prop old o p) (cdr cell)))
                           do (emit :set h p v)
                         when (eq p :a11y)
                           do (setf new-tail (cdr rest))
                              (loop-finish))
                   (let ((old-tail (if aligned
                                       olds
                                       (cdr (member :a11y (mnode-props o) :key #'car)))))
                     (when (or new-tail old-tail)
                       (diff-tail h (mnode-class o) old-tail new-tail)))
                   (record h nn props
                           (diff-children h (mnode-children o) (nnode-children nn))
                           parent)))
               (diff-tail (h class old-tail new-tail)
                 ;; The extension tail, by presence (an absent prop is its
                 ;; default), in tail order, after the ordinary sets: a prop
                 ;; that appears is a :set with its value, one that changes
                 ;; too, one that goes a :set with the default. An echoed
                 ;; value stands for the old one, as for an ordinary prop.
                 (dolist (p +tail-order+)
                   (let* ((new (assoc p new-tail))
                          (echo (and overrides
                                     (assoc (cons h p) overrides :test #'equal)))
                          (was (or echo (assoc p old-tail))))
                     (cond (new
                            (unless (and was (equal (cdr new) (cdr was)))
                              (emit :set h p (cdr new))))
                           (was
                            (let ((default (%extension-default class p)))
                              (unless (and echo (equal (cdr echo) default))
                                (emit :set h p default))))))))
               (diff-children (parent olds news)
                 (cond
                   ((null olds)
                    (loop for nn in news
                          for i from 0
                          collect (place-new parent nn i)))
                   ((null news)
                    (dolist (o olds) (take-away parent o))
                    '())
                   (t
                    (let ((new-by-key (make-hash-table :test 'equal))
                          (kept-by-key (make-hash-table :test 'equal))
                          (waiting '())
                          (placed nil))
                      (dolist (nn news)
                        (setf (gethash (nnode-key nn) new-by-key) nn))
                      ;; 1. removals, in old order
                      (dolist (o olds)
                        (let ((nn (gethash (mnode-key o) new-by-key)))
                          (cond ((and nn (eq (mnode-class o) (class-of-new nn)))
                                 (setf (gethash (mnode-key o) kept-by-key) o)
                                 (push o waiting))
                                (t (take-away parent o)))))
                      (setf waiting (nreverse waiting))
                      ;; 2. each new child in order (greedy placement). WAITING
                      ;; is the kept children not placed yet, in old order: its
                      ;; head is what 0.5.0 found at index i of L.
                      (loop for nn in news
                            for i from 0
                            for o = (gethash (nnode-key nn) kept-by-key)
                            collect (cond
                                      (o
                                       (when placed
                                         (loop while (and waiting (gethash (car waiting) placed))
                                               do (pop waiting)))
                                       (cond ((eq o (car waiting)) (pop waiting))
                                             (t (emit :remove parent (mnode-handle o))
                                                (emit :insert parent (mnode-handle o) i)
                                                (unless placed
                                                  (setf placed (make-hash-table :test 'eq)))
                                                (setf (gethash o placed) t)))
                                       (diff-node o nn parent))
                                      (t (place-new parent nn i)))))))))
        ;; the shelter: the old ancestors of the movers, so that a destroy
        ;; looks below a node only where a mover is
        (when movers-p
          (maphash (lambda (name nn)
                     (let ((o (gethash name old-runs)))
                       (when (and o (eq (mnode-class o) (class-of-new nn)))
                         (loop for p = (%mirror-node old (mnode-parent o))
                                 then (%mirror-node old (mnode-parent p))
                               while (and p (not (gethash (mnode-handle p) shelter)))
                               do (setf (gethash (mnode-handle p) shelter) t)))))
                   new-runs))
        (let ((roots (diff-children 0 (mirror-roots old) news)))
          (values (nreverse ops)
                  (%mirror next roots index nil
                           (and (plusp (hash-table-count runs)) runs))))))))

(defun %props-after (old node)
  "The props of NODE, which follows the mirrored OLD. A DRAWING-VIEW whose :DRAW-VERSION is
the one OLD had keeps OLD's draw list, so that the two are not compared."
  (let* ((props (node-props node))
         (was (mnode-node old))
         (version (and (typep node 'drawing-view) (typep was 'drawing-view)
                       (slot-value node 'draw-version)))
         (new (and version
                   (equal version (slot-value was 'draw-version))
                   (assoc :draw-list props)))
         (old-list (and new (assoc :draw-list (mnode-props old)))))
    (if old-list
        (substitute old-list new props :test #'eq)
        props)))

(defun reconcile (mirror tree)
  "MIRROR (NIL or a previous result) x TREE (a view) -> (values ops mirror).
A tree with a CHOOSE is a UI-TREE-ERROR, REASON :choose: a choice needs a
run's facts."
  (%reconcile mirror tree nil nil))
