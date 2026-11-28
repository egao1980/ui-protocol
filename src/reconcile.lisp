(in-package #:ui-protocol)

;;; The reconciler (brief: "The reconciler"). STUBBED.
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

(%defstub reconcile (mirror tree)
  "MIRROR (NIL or a previous result) x TREE (a view) -> (values ops mirror).")
