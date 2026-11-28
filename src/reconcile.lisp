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
;;; emits no :set, a different one emits a :set.

;;; ---- Mirror ----
;;; A mirror is never modified once RECONCILE returned it. INDEX (handle ->
;;; mnode) is filled while its own mirror is built. OVERRIDES holds the echoed
;;; values ((handle . prop) . value) the run recorded since that reconcile;
;;; %MIRROR-ECHO returns a new mirror, so the one RECONCILE was given stays
;;; as it was.

(defstruct (mnode (:constructor %mnode (handle key class props node children)))
  handle key class props node children)

(defstruct (mirror (:constructor %mirror (next roots index &optional overrides)))
  next roots index overrides)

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

;;; ---- Tree checks and sibling lists (shared with A11Y-VIOLATIONS) ----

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
  "PARENT is :APP (roots) or the parent node. Placement table: src/reconcile.lisp header."
  (unless (%node-p node)
    (error 'ui-tree-error :node node :reason :node))
  (flet ((bad () (error 'ui-tree-error :node node :reason :placement)))
    (cond ((eq parent :app)
           (unless (typep node '(or window tray)) (bad)))
          ((typep node '(or window tray)) (bad))
          ((typep node '(or menu-bar dialog alert file-chooser))
           (unless (typep parent 'window) (bad)))
          ((typep node '(or menu menu-item menu-separator))
           (unless (typep parent '(or menu-bar menu tray)) (bad))))))

(defun %positional-key (node position)
  (list (%node-class node) position))

(defun %effective-key (node position)
  (or (and (typep node 'ui-node) (node-key node))
      (and (typep node 'canvas:component) (canvas:component-id node))
      (%positional-key node position)))

(defun %first-duplicate (keys)
  (loop for (k . rest) on keys
        when (member k rest :test #'equal) return (values k t)))

(defun %view-roots (tree)
  (cond ((null tree) '())
        ((listp tree) (%flatten tree))
        (t (list tree))))

(defun %siblings (parent nodes parent-path filter)
  "NODES (a flat list) under PARENT -> a fresh list of (key . node). Checks
placement and duplicate keys (restart USE-POSITIONS). Keys are computed before
FILTER (node -> node or NIL), so a substituted node keeps its key."
  (dolist (n nodes) (%check-placement parent n))
  (let ((keys (loop for n in nodes for i from 0 collect (%effective-key n i))))
    (multiple-value-bind (dup found) (%first-duplicate keys)
      (when found
        (restart-case (error 'ui-duplicate-key :key-path parent-path :key dup
                                               :reason :duplicate-key)
          (use-positions ()
            :report "Key every child of this parent by its position."
            (setf keys (loop for n in nodes for i from 0 collect (%positional-key n i)))))))
    (loop for n in nodes
          for k in keys
          for n2 = (if filter (funcall filter n) n)
          when n2 collect (cons k n2))))

;;; ---- RECONCILE ----

(defun %insert-at (list item index)
  (append (subseq list 0 (min index (length list))) (list item) (nthcdr index list)))

(defun %reconcile (mirror tree filter)
  "RECONCILE with an optional node FILTER (the run's unsupported-node restarts)."
  (let* ((old (or mirror (%empty-mirror)))
         (next (mirror-next old))
         (index (make-hash-table))
         (ops '()))
    (labels ((emit (&rest op) (push op ops))
             (record (h key node props children)
               (setf (gethash h index)
                     (%mnode h key (%node-class node) (copy-alist props) node children)))
             (child-path (path key) (append path (list key)))
             (build (key node path)
               (let ((h (prog1 next (incf next)))
                     (props (node-props node)))
                 (emit :create h (%node-class node) props)
                 (record h key node props
                         (loop for (k . c) in (%siblings node (node-children node) path filter)
                               for i from 0
                               collect (let ((m (build k c (child-path path k))))
                                         (emit :insert h (mnode-handle m) i)
                                         m)))))
             (diff-node (o key node path)
               (let ((h (mnode-handle o))
                     (props (node-props node)))
                 (loop for (p . v) in props
                       unless (equal v (%current-prop old o p))
                         do (emit :set h p v))
                 (record h key node props
                         (diff-children h (mnode-children o)
                                        (%siblings node (node-children node) path filter)
                                        path))))
             (diff-children (parent olds news path)
               (let ((kept (remove-if-not
                            (lambda (o)
                              (let ((n (assoc (mnode-key o) news :test #'equal)))
                                (and n (eq (mnode-class o) (%node-class (cdr n))))))
                            olds)))
                 ;; 1. removals, in old order
                 (dolist (o olds)
                   (unless (member o kept :test #'eq)
                     (emit :remove parent (mnode-handle o))
                     (emit :destroy (mnode-handle o))))
                 ;; 2. each new child in order (greedy placement)
                 (let ((l (copy-list kept)))
                   (loop for (k . n) in news
                         for i from 0
                         for o = (find k kept :key #'mnode-key :test #'equal)
                         collect (let ((cpath (child-path path k)))
                                   (if o
                                       (progn
                                         (unless (eq (nth i l) o)
                                           (emit :remove parent (mnode-handle o))
                                           (emit :insert parent (mnode-handle o) i)
                                           (setf l (%insert-at (remove o l :test #'eq) o i)))
                                         (diff-node o k n cpath))
                                       (let ((m (build k n cpath)))
                                         (emit :insert parent (mnode-handle m) i)
                                         (setf l (%insert-at l m i))
                                         m))))))))
      (let ((roots (diff-children 0 (mirror-roots old)
                                  (%siblings :app (%view-roots tree) nil filter)
                                  nil)))
        (values (nreverse ops) (%mirror next roots index))))))

(defun reconcile (mirror tree)
  "MIRROR (NIL or a previous result) x TREE (a view) -> (values ops mirror)."
  (%reconcile mirror tree nil))
