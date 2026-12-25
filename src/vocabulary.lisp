(in-package #:ui-protocol)

;;; The wider vocabulary and node state (slice UN, ui-protocol 0.8.0; brief:
;;; "UN contract", "UN contract decisions", "Tests (slice UN, headless)").
;;;
;;; THE CONTRACT'S SKELETON. GIVEN: the classes, their slots, the lambda
;;; lists and the exported names. NOT BUILT: everything else. Each constructor
;;; and function below signals UN-PENDING (src/nodes.lisp), and so does a
;;; constructor of 0.7.0 that is given one of the arguments this slice adds
;;; (%UN-KEYS). The tests under tests/ (vocabulary-test, extension-prop-test,
;;; anchored-test, selection-test, tree-node-test, combobox-test,
;;; node-state-test, drag-drop-test, un-gallery-test) are the spec, with
;;; .team-solve/task.md and its Readings.
;;;
;;; ---- The extension tail ----
;;; A prop slice UN adds to a class of 0.7.0, and every prop it adds to all
;;; nodes, is in NODE-PROPS only when it is not its default, after the common
;;; tail (:enabled :visible :a11y), in this order:
;;;   :read-only :description        inputs (NIL)
;;;   :dismiss                       dialog (:request), popover (:any)
;;;   :kind                          menu-item (:normal)
;;;   :selection-mode :selected :on-select   table (:none, NIL, NIL)
;;;   :on-open                       menu (NIL)
;;;   :initial-P                     the node of the reported prop P, whenever
;;;                                  the argument is given (also with NIL)
;;;   :tooltip :context-menu :busy :drag     every node (NIL)
;;;   :on-drop                       every node but WINDOW, which keeps its
;;;                                  0.1.0 :on-drop in its own props
;;; The slots of the last five are on UI-NODE (src/nodes.lisp), with INITIAL,
;;; a plist of view-owned prop -> initial value.
;;;
;;; ---- Props of the new classes, before the common tail ----
;;;   heading      (:text :level)
;;;   separator    (:orientation)
;;;   progress     (:value :max :label)
;;;   image        (:source :alt :width :height)
;;;   icon         (:name :label)
;;;   link         (:label :href :on-click)
;;;   item-list    (:ordered)
;;;   toolbar      (:label :orientation)
;;;   status-bar   ()
;;;   scroll       (:direction :label)
;;;   split        (:direction :position :on-change)
;;;   slider       (:name :label :value :min :max :step :required :error :on-change)
;;;   switch       (:name :label :checked :value :error :on-change)
;;;   radio-group  (:name :options :legend :value :required :error :on-change)
;;;   popover      (:anchor :on-close)
;;;   option       (:label :description)
;;;   listbox,     (:gap :direction :total :offset :indices :on-range
;;;   tree          :label :selection-mode :selected :on-select :on-activate)
;;;   tree-item    (:label :gap :direction :total :offset :indices :on-range
;;;                 :expanded :on-toggle)
;;;   combobox     (:name :label :value :placeholder :required :error :on-change
;;;                 :gap :direction :total :offset :indices :on-range
;;;                 :text :free :on-search)

(defmacro define-pending (name lambda-list)
  "The skeleton of slice UN: NAME with LAMBDA-LIST, signalling UN-PENDING. The
solver replaces each DEFINE-PENDING form with the DEFUN and deletes this macro."
  (flet ((variables ()
           (loop for parameter in lambda-list
                 unless (member parameter lambda-list-keywords)
                   append (if (consp parameter)
                              (remove nil (list (first parameter) (third parameter)))
                              (list parameter)))))
    `(defun ,name ,lambda-list
       (declare (ignorable ,@(variables)))
       (%un-pending ',name))))

;;; ---- Canvas components first (O1, O2): each the ui subclass of the canvas
;;; 0.9.0 class of its name ----

(defclass heading (canvas:heading ui-node) ())
(defclass separator (canvas:separator ui-node) ())
(defclass progress (canvas:progress ui-node) ())
(defclass image (canvas:image ui-node) ())
(defclass icon (canvas:icon ui-node) ())
(defclass link (canvas:link ui-node on-click-mixin) ())
(defclass item-list (canvas:item-list ui-node) ())
(defclass toolbar (canvas:toolbar ui-node) ())
(defclass status-bar (canvas:status-bar ui-node) ())
(defclass scroll (canvas:scroll ui-node) ())
(defclass split (canvas:split ui-node on-change-mixin) ())
(defclass slider (canvas:slider ui-node on-change-mixin) ())
(defclass switch (canvas:switch ui-node on-change-mixin) ())
(defclass radio-group (canvas:radio-group ui-node on-change-mixin) ())

(define-pending heading
    (text &key (level 2) id attrs key (enabled t) (visible t) a11y
          tooltip context-menu busy drag on-drop))

(define-pending separator
    (&key (orientation :horizontal) id attrs key (enabled t) (visible t) a11y
          tooltip context-menu busy drag on-drop))

(define-pending progress
    (&key value (max 1) label id attrs key (enabled t) (visible t) a11y
          tooltip context-menu busy drag on-drop))

(define-pending image
    (source &key alt width height id attrs key (enabled t) (visible t) a11y
            tooltip context-menu busy drag on-drop))

(define-pending icon
    (name &key label id attrs key (enabled t) (visible t) a11y
          tooltip context-menu busy drag on-drop))

(define-pending link
    (label &key href on-click id attrs key (enabled t) (visible t) a11y
           tooltip context-menu busy drag on-drop))

(define-pending item-list
    (items &key ordered id attrs key (enabled t) (visible t) a11y
           tooltip context-menu busy drag on-drop))

(define-pending toolbar
    (children &key label (orientation :horizontal) id attrs key
              (enabled t) (visible t) a11y
              tooltip context-menu busy drag on-drop))

(define-pending status-bar
    (children &key id attrs key (enabled t) (visible t) a11y
              tooltip context-menu busy drag on-drop))

(define-pending scroll
    (children &key (direction :vertical) label id attrs key
              (enabled t) (visible t) a11y
              tooltip context-menu busy drag on-drop))

(define-pending split
    (children &key (direction :horizontal) position (initial-position nil initial-position-p)
              on-change id attrs key (enabled t) (visible t) a11y
              tooltip context-menu busy drag on-drop))

(define-pending slider
    (name &key label value (initial-value nil initial-value-p) min max step required
          read-only description error on-change id attrs key
          (enabled t) (visible t) a11y
          tooltip context-menu busy drag on-drop))

(define-pending switch
    (name &key label checked (initial-checked nil initial-checked-p) (value "on")
          read-only description error on-change id attrs key
          (enabled t) (visible t) a11y
          tooltip context-menu busy drag on-drop))

(define-pending radio-group
    (name options &key legend value (initial-value nil initial-value-p) required
          read-only description error on-change id attrs key
          (enabled t) (visible t) a11y
          tooltip context-menu busy drag on-drop))

;;; ---- Anchored (O4, O5) ----

(defclass popover (ui-container on-close-mixin)
  ((anchor :initarg :anchor :initform nil)
   (dismiss :initarg :dismiss :initform :any))
  (:documentation "A container that is not modal, shown while it is in the tree,
placed at a sibling (ANCHOR, its key) or at its parent."))

(define-pending popover
    (children &key anchor (dismiss :any) on-close key (enabled t) (visible t) a11y
              tooltip context-menu busy drag on-drop))

;;; ---- Collections with rows (O3): subclasses of COLLECTION, not of the
;;; canvas classes of their names ----

(defclass option (ui-node)
  ((label :initarg :label :initform nil)
   (description :initarg :description :initform nil))
  (:documentation "A row of a LISTBOX or a COMBOBOX: a leaf."))

(defclass listbox (collection)
  ((label :initarg :label :initform nil)
   (selection-mode :initarg :selection-mode :initform :single)
   (selected :initarg :selected :initform nil)
   (on-select :initarg :on-select :initform nil)
   (on-activate :initarg :on-activate :initform nil))
  (:documentation "A window on a list of OPTION rows, with the selection model."))

(defclass tree (collection)
  ((label :initarg :label :initform nil)
   (selection-mode :initarg :selection-mode :initform :single)
   (selected :initarg :selected :initform nil)
   (on-select :initarg :on-select :initform nil)
   (on-activate :initarg :on-activate :initform nil))
  (:documentation "The roots of a tree: a collection of TREE-ITEMs, with the
selection model."))

(defclass tree-item (collection)
  ((label :initarg :label :initform nil)
   (expanded :initarg :expanded :initform nil)
   (on-toggle :initarg :on-toggle :initform nil))
  (:documentation "An item of a TREE: a collection of its child items."))

(defclass combobox (collection on-change-mixin)
  ((name :initarg :name)
   (label :initarg :label :initform nil)
   (value :initarg :value :initform nil)
   (placeholder :initarg :placeholder :initform nil)
   (required :initarg :required :initform nil)
   (read-only :initarg :read-only :initform nil)
   (description :initarg :description :initform nil)
   (error :initarg :error :initform nil)
   (text :initarg :text :initform nil)
   (free :initarg :free :initform nil)
   (on-search :initarg :on-search :initform nil))
  (:documentation "A text field with a list of OPTION rows (slice UN)."))

(define-pending option
    (label &key description key (enabled t) (visible t) a11y
           tooltip context-menu busy drag on-drop))

(define-pending listbox
    (rows &key label total offset indices on-range (selection-mode :single) selected
          (initial-selected nil initial-selected-p) on-select on-activate
          (gap :m) (direction :vertical) id attrs key (enabled t) (visible t) a11y
          tooltip context-menu busy drag on-drop))

(define-pending tree
    (items &key label total offset indices on-range (selection-mode :single) selected
           (initial-selected nil initial-selected-p) on-select on-activate
           (gap :m) (direction :vertical) id attrs key (enabled t) (visible t) a11y
           tooltip context-menu busy drag on-drop))

(define-pending tree-item
    (label children &key (total nil total-p) offset indices on-range expanded
           (initial-expanded nil initial-expanded-p) on-toggle
           (gap :m) (direction :vertical) id attrs key (enabled t) (visible t) a11y
           tooltip context-menu busy drag on-drop))

(define-pending combobox
    (name rows &key label value (initial-value nil initial-value-p) text placeholder free
          total offset indices on-range on-change on-search required read-only
          description error (gap :m) (direction :vertical) id attrs key
          (enabled t) (visible t) a11y
          tooltip context-menu busy drag on-drop))

;;; ---- The selection model (O8) ----

(define-pending ui-selection-rules ())

;;; ---- Node state (O10) ----

(define-pending node-owned-props (node))

(define-pending ui-node-state (key-path &key run (view :display)))
