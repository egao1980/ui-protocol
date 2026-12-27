(in-package #:ui-protocol)

;;; The wider vocabulary and node state (slice UN, ui-protocol 0.8.0; brief:
;;; "UN contract", "UN contract decisions", "Tests (slice UN, headless)").
;;;
;;; Here: the classes and constructors of the twenty new nodes and their
;;; NODE-PROPS. Elsewhere, each beside what it extends: the extension tail,
;;; the reported props and NODE-OWNED-PROPS (src/nodes.lisp), the diff of the
;;; tail and the placement of rows and context menus (src/reconcile.lisp), the
;;; facts and the selection and drop rules (src/rules.lisp), the events of a
;;; view-owned prop (src/run.lisp, src/views.lisp), the lint
;;; (src/a11y.lisp), roles, names, state, actions and UI-NODE-STATE
;;; (src/agent.lisp).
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
;;; A node of 0.7.0 that uses none of them has the props it had. The pairs
;;; are in one slot of UI-NODE (EXT, written by %EXTEND, src/nodes.lisp). A
;;; prop that goes is a :set to its default.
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
;;;
;;; ---- Checks ----
;;; Canvas's own (CANVAS:VALIDATE-COMPONENT, a CANVAS-ERROR) for the fourteen
;;; canvas subclasses; UI-TREE-ERROR with the reasons :label :handler :a11y of
;;; 0.1.0, UL's :total :offset :indices :window, and :row (a row of a LISTBOX
;;; or a COMBOBOX is an OPTION, of a TREE or a TREE-ITEM a TREE-ITEM),
;;; :selection-mode, :selected, :initial (both P and :INITIAL-P given), and
;;; those of the extension props (:tooltip :context-menu :drag :dismiss
;;; :kind).

;;; ---- Canvas components first (O1, O2): each the ui subclass of the canvas
;;; 0.9.0 class of its name ----

;;; 0.21.0 (ui-protocol#101): a table's tail has :ROW-KEYS after :ON-SELECT, the keys of the
;;; :ROWS shown, when the table was given :ROW-KEY (src/nodes.lisp, "Row keys").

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

(defun heading (text &key (level 2) id attrs key (enabled t) (visible t) a11y
                       tooltip context-menu busy drag on-drop)
  "Any thread. A heading: TEXT (a string) at LEVEL 1 to 6 (canvas's check).
Role :heading; agent state :level."
  (unless (stringp text) (%tree-error text :label))
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'heading :text text :level level :id id :attrs attrs
                          :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun separator (&key (orientation :horizontal) id attrs key (enabled t) (visible t) a11y
                    tooltip context-menu busy drag on-drop)
  "Any thread. A rule between its siblings, :horizontal or :vertical. Role
:separator."
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'separator :orientation orientation :id id :attrs attrs
                            :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun progress (&key value (max 1) label id attrs key (enabled t) (visible t) a11y
                   tooltip context-menu busy drag on-drop)
  "Any thread. A progress bar: VALUE of MAX, or indeterminate with no VALUE.
Role :progressbar; agent state :value (absent: indeterminate) and :max."
  (%check-label label)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'progress :value value :max max :label label :id id :attrs attrs
                           :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

;;; Canvas's own check asks an IMAGE for its :alt and a LINK for its target.
;;; Here an image with no alt is built and reported by the lint, and a link
;;; needs no href (it may only send its message): those two skip the check,
;;; which then has nothing else to say about them.

(defun image (source &key alt width height id attrs key (enabled t) (visible t) a11y
                       tooltip context-menu busy drag on-drop)
  "Any thread. An image: SOURCE is an asset name or a URL string. ALT is its
name; A11Y-VIOLATIONS reports an image with neither ALT nor an :A11Y :LABEL
as :unnamed-image. Role :image."
  (unless (stringp source) (%tree-error source :label))
  (%check-label alt)
  (%check-a11y a11y)
  (%extend
   (funcall (if alt #'%canvas-node #'make-instance)
            'image :source source :alt alt :width width :height height :id id
            :attrs attrs :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun icon (name &key label id attrs key (enabled t) (visible t) a11y
                    tooltip context-menu busy drag on-drop)
  "Any thread. An icon by NAME. With a LABEL (or an :A11Y :LABEL) it is an
image of that name; with none it is decoration, hidden from agents and screen
readers as :A11Y (:HIDDEN T) is. Role :image."
  (%check-label label)
  (%check-a11y a11y)
  (let ((a11y (if (or label (getf a11y :label))
                  a11y
                  (list* :hidden t a11y))))
    (%extend
     (%canvas-node 'icon :name name :label label :id id :attrs attrs
                         :key key :enabled enabled :visible visible :a11y a11y)
     :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop)))

(defun link (label &key href on-click id attrs key (enabled t) (visible t) a11y
                     tooltip context-menu busy drag on-drop)
  "Any thread. A link: HREF is a string the view opens (canvas's rules for a
target string), or NIL. With :ON-CLICK the message is sent as well. Role
:link; agent state :href; action :click."
  (%check-label label)
  (%check-label href)
  (%check-handlers on-click)
  (%check-a11y a11y)
  (%extend
   (funcall (if href #'%canvas-node #'make-instance)
            'link :label label :target href :id id :attrs attrs
            :key key :on-click on-click
            :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun item-list (items &key ordered id attrs key (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  "Any thread. A list of ITEMS (its children), numbered when ORDERED: the
canvas LIST under a name that is not CL:LIST. Role :list."
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'item-list :items items :ordered ordered :id id :attrs attrs
                            :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun toolbar (children &key label (orientation :horizontal) id attrs key
                           (enabled t) (visible t) a11y
                           tooltip context-menu busy drag on-drop)
  "Any thread. A bar of controls. Role :toolbar; LABEL is its name."
  (%check-label label)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'toolbar :children children :label label :orientation orientation
                          :id id :attrs attrs
                          :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun status-bar (children &key id attrs key (enabled t) (visible t) a11y
                              tooltip context-menu busy drag on-drop)
  "Any thread. The bar of state at the foot of a window. Role :status."
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'status-bar :children children :id id :attrs attrs
                             :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun scroll (children &key (direction :vertical) label id attrs key
                          (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  "Any thread. A region that scrolls its CHILDREN in DIRECTION. Its offset is
no prop: it is the view's alone (a restoration record's :scroll). Role :group."
  (%check-label label)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'scroll :children children :direction direction :label label
                         :id id :attrs attrs
                         :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun split (children &key (direction :horizontal) position
                         (initial-position nil initial-position-p) on-change
                         id attrs key (enabled t) (visible t) a11y
                         tooltip context-menu busy drag on-drop)
  "Any thread. Two panes with a divider. POSITION is the first pane's share, an
integer 1 to 99 (NIL: the view's choice); :ON-CHANGE gets the new position.
:INITIAL-POSITION makes it view-owned. Role :group; agent state :position;
action :change."
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'split :children children :direction direction :position position
                        :id id :attrs attrs :key key :on-change on-change
                        :enabled enabled :visible visible :a11y a11y)
   :initial (%initial :position position initial-position-p initial-position)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun slider (name &key label value (initial-value nil initial-value-p) min max step required
                      read-only description error on-change id attrs key
                      (enabled t) (visible t) a11y
                      tooltip context-menu busy drag on-drop)
  "Any thread. A number chosen on a track from MIN to MAX in STEPs.
:ON-CHANGE gets the number. :INITIAL-VALUE makes the value view-owned. Role
:slider; agent state :value :min :max :step; action :change."
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%extend
   (%input-node 'slider read-only description
                :name name :label label :value value :min min :max max :step step
                :required required :error error
                :id id :attrs attrs :key key :on-change on-change
                :enabled enabled :visible visible :a11y a11y)
   :read-only read-only :description description
   :initial (%initial :value value initial-value-p initial-value)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun switch (name &key label checked (initial-checked nil initial-checked-p) (value "on")
                      read-only description error on-change id attrs key
                      (enabled t) (visible t) a11y
                      tooltip context-menu busy drag on-drop)
  "Any thread. An on/off control with the props of a CHECKBOX. :ON-CHANGE gets
a boolean. :INITIAL-CHECKED makes it view-owned. Role :switch; agent state
:checked; action :change."
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%extend
   (%input-node 'switch read-only description
                :name name :label label :checked checked :value value
                :error error
                :id id :attrs attrs :key key :on-change on-change
                :enabled enabled :visible visible :a11y a11y)
   :read-only read-only :description description
   :initial (%initial :checked checked initial-checked-p initial-checked)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun radio-group (name options &key legend value (initial-value nil initial-value-p) required
                                   read-only description error on-change id attrs key
                                   (enabled t) (visible t) a11y
                                   tooltip context-menu busy drag on-drop)
  "Any thread. One of OPTIONS (an alist of value string and label, canvas's
shape), under LEGEND. :ON-CHANGE gets the value string. :INITIAL-VALUE makes
the value view-owned. Role :radiogroup; agent state :value :options; action
:change."
  (%check-label legend)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%extend
   (%input-node 'radio-group read-only description
                :name name :options options :legend legend :value value
                :required required :error error
                :id id :attrs attrs :key key :on-change on-change
                :enabled enabled :visible visible :a11y a11y)
   :read-only read-only :description description
   :initial (%initial :value value initial-value-p initial-value)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

;;; The props of the fourteen, before the common tail (file header). The
;;; methods are on the canvas classes, as those of 0.1.0 are.

(defmethod node-props ((n canvas:heading))
  (%props n :text (canvas:heading-text n) :level (canvas:heading-level n)))

(defmethod node-props ((n canvas:separator))
  (%props n :orientation (canvas:separator-orientation n)))

(defmethod node-props ((n canvas:progress))
  (%props n :value (canvas:progress-value n) :max (canvas:progress-max n)
            :label (canvas:progress-label n)))

(defmethod node-props ((n canvas:image))
  (%props n :source (canvas:image-source n) :alt (canvas:image-alt n)
            :width (canvas:image-width n) :height (canvas:image-height n)))

(defmethod node-props ((n canvas:icon))
  (%props n :name (canvas:icon-name n) :label (canvas:icon-label n)))

(defmethod node-props ((n canvas:link))
  (%props n :label (canvas:link-label n) :href (canvas:link-target n)
            :on-click (%h n 'on-click)))

(defmethod node-props ((n canvas:item-list))
  (%props n :ordered (canvas:item-list-ordered-p n)))

(defmethod node-props ((n canvas:toolbar))
  (%props n :label (canvas:toolbar-label n) :orientation (canvas:toolbar-orientation n)))

(defmethod node-props ((n canvas:status-bar))
  (%props n))

(defmethod node-props ((n canvas:scroll))
  (%props n :direction (canvas:scroll-direction n) :label (canvas:scroll-label n)))

(defmethod node-props ((n canvas:split))
  (%props n :direction (canvas:split-direction n) :position (canvas:split-position n)
            :on-change (%h n 'on-change)))

(defmethod node-props ((n canvas:slider))
  (%props n :name (canvas:input-name n) :label (canvas:input-label n)
            :value (canvas:input-value n) :min (canvas:input-min n) :max (canvas:input-max n)
            :step (canvas:input-step n) :required (canvas:input-required-p n)
            :error (%input-error n) :on-change (%h n 'on-change)))

(defmethod node-props ((n canvas:switch))
  (%props n :name (canvas:input-name n) :label (canvas:input-label n)
            :checked (canvas:input-checked-p n) :value (canvas:input-value n)
            :error (%input-error n) :on-change (%h n 'on-change)))

(defmethod node-props ((n canvas:radio-group))
  (%props n :name (canvas:input-name n) :options (canvas:input-options n)
            :legend (canvas:radio-group-legend n) :value (canvas:input-value n)
            :required (canvas:input-required-p n) :error (%input-error n)
            :on-change (%h n 'on-change)))

(defmethod node-children ((node canvas:item-list))
  (%flatten (canvas:item-list-items node)))

;;; ---- Anchored (O4, O5) ----

(defclass popover (ui-container on-close-mixin)
  ((anchor :initarg :anchor :initform nil)
   (dismiss :initarg :dismiss :initform :any))
  (:documentation "A container that is not modal, shown while it is in the tree,
placed at a sibling (ANCHOR, its key) or at its parent."))

(defun popover (children &key anchor (dismiss :any) on-close key (enabled t) (visible t) a11y
                           tooltip context-menu busy drag on-drop)
  "Any thread. A container that is not modal, shown while it is in the tree,
at the sibling whose key is ANCHOR (NIL, or no such sibling: at its parent).
:DISMISS says which gestures ask to close it: :NONE, :REQUEST (Escape, a close
control) or :ANY (a click outside too). Every dismissal is :ON-CLOSE: the
program removes the node. Role :dialog; agent state :anchor; action :close."
  (%check-handlers on-close)
  (%check-a11y a11y)
  (%extend
   (make-instance 'popover :children children :key key :anchor anchor
                           :on-close on-close :enabled enabled :visible visible :a11y a11y)
   :dismiss dismiss
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defmethod node-props ((n popover))
  (%props n :anchor (slot-value n 'anchor) :on-close (%h n 'on-close)))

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

(defun option (label &key description key (enabled t) (visible t) a11y
                       tooltip context-menu busy drag on-drop)
  "Any thread. A row of a LISTBOX or a COMBOBOX: a leaf with a LABEL and a
DESCRIPTION. Its key is its selection key. Role :option."
  (%check-label label)
  (%check-label description)
  (%check-a11y a11y)
  (%extend
   (make-instance 'option :label label :description description :key key
                          :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defmethod node-props ((n option))
  (%props n :label (slot-value n 'label) :description (slot-value n 'description)))

(defun %check-rows (rows class)
  "Every one of ROWS is a CLASS (or a CHOOSE, checked when it is resolved):
else UI-TREE-ERROR, reason :row."
  (dolist (row (%flatten rows))
    (unless (or (typep row class) (typep row 'choose))
      (%tree-error row :row))))

(defun %selecting (class row-class rows total offset indices on-range label selection-mode
                   selected initial-p initial on-select on-activate gap direction
                   id attrs key enabled visible a11y tooltip context-menu busy drag on-drop)
  "LISTBOX and TREE: a collection of ROW-CLASS rows with the selection model."
  (%check-rows rows row-class)
  (let ((offset (%window-offset rows total offset indices)))
    (%check-label label)
    (unless (%selection-mode-p selection-mode) (%tree-error selection-mode :selection-mode))
    (unless (%proper-list-p selected) (%tree-error selected :selected))
    (%check-handlers on-range on-select on-activate)
    (%check-a11y a11y)
    (%extend
     (%canvas-node class :children rows :gap gap :direction direction :id id :attrs attrs
                         :total total :offset offset :indices (copy-list indices)
                         :on-range on-range :label label :selection-mode selection-mode
                         :selected (copy-list selected) :on-select on-select
                         :on-activate on-activate :key key
                         :enabled enabled :visible visible :a11y a11y)
     :initial (%initial :selected selected initial-p initial)
     :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop)))

(defun %selecting-props (n)
  (%props n :gap (canvas:layout-gap n) :direction (canvas:stack-direction n)
            :total (collection-total n) :offset (collection-offset n)
            :indices (collection-indices n) :on-range (%h n 'on-range)
            :label (slot-value n 'label) :selection-mode (slot-value n 'selection-mode)
            :selected (slot-value n 'selected) :on-select (%h n 'on-select)
            :on-activate (%h n 'on-activate)))

(defmethod node-props ((n listbox)) (%selecting-props n))

(defmethod node-props ((n tree)) (%selecting-props n))

(defmethod node-props ((n tree-item))
  (%props n :label (slot-value n 'label)
            :gap (canvas:layout-gap n) :direction (canvas:stack-direction n)
            :total (collection-total n) :offset (collection-offset n)
            :indices (collection-indices n) :on-range (%h n 'on-range)
            :expanded (slot-value n 'expanded) :on-toggle (%h n 'on-toggle)))

(defmethod node-props ((n combobox))
  (%props n :name (slot-value n 'name) :label (slot-value n 'label)
            :value (slot-value n 'value) :placeholder (slot-value n 'placeholder)
            :required (slot-value n 'required) :error (%error-text (slot-value n 'error))
            :on-change (%h n 'on-change)
            :gap (canvas:layout-gap n) :direction (canvas:stack-direction n)
            :total (collection-total n) :offset (collection-offset n)
            :indices (collection-indices n) :on-range (%h n 'on-range)
            :text (slot-value n 'text) :free (slot-value n 'free)
            :on-search (%h n 'on-search)))

(defun listbox (rows &key label total offset indices on-range (selection-mode :single)
                       selected (initial-selected nil initial-selected-p) on-select on-activate
                       (gap :m) (direction :vertical) id attrs key
                       (enabled t) (visible t) a11y
                       tooltip context-menu busy drag on-drop)
  "Any thread. A window on a list of OPTION rows (a COLLECTION: :TOTAL :OFFSET
:INDICES :ON-RANGE are its), with the selection model: :SELECTION-MODE :NONE,
:SINGLE or :MULTIPLE; :SELECTED the list of the selected rows' keys;
:ON-SELECT gets the whole new list as one argument; :ON-ACTIVATE the row's
key. :INITIAL-SELECTED makes the selection view-owned. Role :listbox."
  (%selecting 'listbox 'option rows total offset indices on-range label selection-mode
              selected initial-selected-p initial-selected on-select on-activate gap direction
              id attrs key enabled visible a11y tooltip context-menu busy drag on-drop))

(defun tree (items &key label total offset indices on-range (selection-mode :single)
                     selected (initial-selected nil initial-selected-p) on-select on-activate
                     (gap :m) (direction :vertical) id attrs key
                     (enabled t) (visible t) a11y
                     tooltip context-menu busy drag on-drop)
  "Any thread. The roots of a tree: a COLLECTION of TREE-ITEMs, with the
selection model of LISTBOX. A selection key is an item's key path from the
tree (a list); :ON-ACTIVATE gets that path. Role :tree."
  (%selecting 'tree 'tree-item items total offset indices on-range label selection-mode
              selected initial-selected-p initial-selected on-select on-activate gap direction
              id attrs key enabled visible a11y tooltip context-menu busy drag on-drop))

(defun tree-item (label children &key (total nil total-p) offset indices on-range expanded
                                   (initial-expanded nil initial-expanded-p) on-toggle
                                   (gap :m) (direction :vertical) id attrs key
                                   (enabled t) (visible t) a11y
                                   tooltip context-menu busy drag on-drop)
  "Any thread. An item of a TREE: a COLLECTION of its child items. :TOTAL
defaults to the number of CHILDREN given, so an item with none is a leaf;
:TOTAL NIL says the number is not known (lazy children: a view that expands
the item sends :toggle T, then :range 0 N). The program decides what is
mounted; EXPANDED says whether a view shows it. :ON-TOGGLE gets expanded-p.
:INITIAL-EXPANDED makes the expansion view-owned. Role :treeitem."
  (%check-rows children 'tree-item)
  (let* ((total (if total-p total (length (%flatten children))))
         (offset (%window-offset children total offset indices)))
    (%check-label label)
    (%check-handlers on-range on-toggle)
    (%check-a11y a11y)
    (%extend
     (%canvas-node 'tree-item :children children :gap gap :direction direction :id id
                              :attrs attrs :total total :offset offset
                              :indices (copy-list indices) :on-range on-range
                              :label label :expanded expanded :on-toggle on-toggle :key key
                              :enabled enabled :visible visible :a11y a11y)
     :initial (%initial :expanded expanded initial-expanded-p initial-expanded)
     :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop)))

(defun combobox (name rows &key label value (initial-value nil initial-value-p) text placeholder
                             free total offset indices on-range on-change on-search
                             required read-only description error
                             (gap :m) (direction :vertical) id attrs key
                             (enabled t) (visible t) a11y
                             tooltip context-menu busy drag on-drop)
  "Any thread. A text field with a list of OPTION rows (a COLLECTION). VALUE
is the key of the chosen option, or with :FREE any string; TEXT is what is
typed. :ON-CHANGE gets the option's key or the text; :ON-SEARCH the text
typed: the program filters and re-windows the rows. :INITIAL-VALUE makes the
value view-owned. Role :combobox; agent state :value :text."
  (%check-rows rows 'option)
  (let ((offset (%window-offset rows total offset indices)))
    (%check-label label)
    (%check-label placeholder)
    (%check-label text)
    (%check-label error)
    (%check-handlers on-range on-change on-search)
    (%check-a11y a11y)
    (%extend
     (%canvas-node 'combobox :children rows :gap gap :direction direction :id id
                             :attrs attrs :total total :offset offset
                             :indices (copy-list indices) :on-range on-range
                             :name name :label label :value value :placeholder placeholder
                             :required required :read-only read-only
                             :description description :error error :text text :free free
                             :on-change on-change :on-search on-search :key key
                             :enabled enabled :visible visible :a11y a11y)
     :read-only read-only :description description
     :initial (%initial :value value initial-value-p initial-value)
     :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop)))

;;; ---- The selection model (O8) ----
;;; The rules (UI-SELECTION-RULES) and the facts are in src/rules.lisp.

;;; ---- Node state (O10) ----
;;; NODE-OWNED-PROPS, the reported props and the extension tail are in
;;; src/nodes.lisp; the record write (%OWNED-WRITE) in src/views.lisp;
;;; UI-NODE-STATE and the agent's view of it in src/agent.lisp.
