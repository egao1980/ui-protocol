(in-package #:ui-protocol)

;;; Nodes (brief: "The tree").
;;;
;;; GIVEN by the contract: the classes and their slots. Implemented: every
;;; constructor, NODE-PROPS, NODE-CHILDREN, NODE-HANDLER and the validation.
;;;
;;; ---- Node kinds ----
;;; A node is a UI-NODE (the classes below), a plain canvas-protocol COMPONENT
;;; of a class in the ui vocabulary (stack grid card details fieldset tabs
;;; code-block kv-list badge table form text-input textarea number-input
;;; date-input checkbox select-input submit-button) or a plain CANVAS:CHART,
;;; or a string (a TEXT node). Raw html-protocol nodes (CANVAS:EL) are nodes
;;; only for a backend whose BACKEND-CAPABILITIES has :RAW-HTML true; elsewhere
;;; the run signals UI-UNSUPPORTED-NODE. CANVAS:LIVE-REGION, CANVAS:FILE-INPUT
;;; and any other object in a tree -> UI-TREE-ERROR (signalled by RECONCILE).
;;;
;;; Each canvas subclass here (STACK-UI:STACK is a CANVAS:STACK and a UI-NODE,
;;; and so on) is built by a constructor with the canvas constructor's
;;; arguments minus :LINK :TARGET :SWAP, plus :KEY, its handlers, :ENABLED,
;;; :VISIBLE and :A11Y. Canvas's own checks run (CANVAS:VALIDATE-COMPONENT,
;;; CANVAS:VALIDATE-CHART) and signal canvas's conditions unchanged
;;; (CANVAS:CANVAS-ERROR, CANVAS:INVALID-CHART). ui-protocol's checks signal
;;; UI-TREE-ERROR (NODE = the offending value or node, REASON a keyword):
;;; - label-like slots are strings or NIL: card title and footer, details
;;;   summary, fieldset legend, input label, table caption and column
;;;   headers, button / submit-button / menu / menu-item labels, window,
;;;   dialog, alert and file-chooser titles, alert text (required), text
;;;   string (required) -> else :label;
;;; - a handler (the :ON-* arguments, alert button handlers) is NIL, a symbol,
;;;   a number, a string, a character, or a proper list of those (nested lists
;;;   allowed); a function or any other object -> :handler;
;;; - :A11Y is a plist of :LABEL (string) :DESCRIPTION (string) :LIVE
;;;   (:POLITE / :ASSERTIVE / NIL) :HIDDEN :SECRET :MERGE (booleans; :SECRET
;;;   and :MERGE are read by agent access, src/agent.lisp) -> else :a11y;
;;; - the window-level checks listed with each class below -> the reason given.
;;; ui TABS needs no :ID (canvas's tab-button target); canvas's other tabs
;;; checks apply (non-empty, string keys, unique, ACTIVE among them).
;;;
;;; ---- Children ----
;;; NODE-CHILDREN node -> a fresh list: the node's children with NIL dropped,
;;; nested lists flattened and strings turned into TEXT nodes. Leaves -> NIL.
;;; Containers: stack grid card details fieldset form window dialog menu-bar
;;; (its menus) menu (its items) tray (its :MENU, when given); tabs (its
;;; :CONTENT: a node or a list of nodes); plain canvas containers likewise.
;;;
;;; ---- Keys ----
;;; Effective key of a node among its siblings: its :KEY when non-NIL, else
;;; its CANVAS:COMPONENT-ID when non-NIL, else (CLASS-NAME POSITION): the
;;; node's class name and its index among all its siblings (roots: among the
;;; roots), e.g. (STACK-UI:BUTTON 2), (STACK-UI:TEXT 0). Keys compare with
;;; EQUAL. A key path is the list of effective keys from a root down. NODE-KEY
;;; returns the :KEY slot only.
;;;
;;; ---- Props ----
;;; NODE-PROPS node -> a fresh alist ((prop . value) ...) in this fixed order
;;; per class; C stands for the common tail (:enabled :visible :a11y). Values
;;; are the slot values as stored, except where noted. Children, :KEY, :ID and
;;; :ATTRS are not props.
;;;   text           (:string) C
;;;   button         (:label :on-click) C
;;;   stack          (:gap :direction) C
;;;   grid           (:columns :gap) C
;;;   card           (:title :footer) C
;;;   details        (:summary :open :on-toggle) C
;;;   fieldset       (:legend) C
;;;   tabs           (:tabs :active :on-select) C
;;;   code-block     (:text :language) C
;;;   kv-list        (:pairs) C
;;;   badge          (:text :status) C
;;;   table          (:columns :rows :sort :page :page-size :page-count :caption :empty
;;;                   :on-sort :on-page :on-activate) C
;;;   form           (:on-submit) C
;;;   text-input     (:name :label :value :placeholder :required :error :on-change :on-submit) C
;;;   textarea       (:name :label :value :rows :placeholder :required :error :on-change :on-submit) C
;;;   number-input   (:name :label :value :min :max :step :required :error :on-change) C
;;;   date-input     (:name :label :value :min :max :required :error :on-change) C
;;;   checkbox       (:name :label :checked :value :error :on-change) C
;;;   select-input   (:name :options :label :value :required :error :on-change) C
;;;   submit-button  (:label :name :value :on-click) C
;;;   chart          (:kind :title :description :legend :width :height :bins :series :x-axis :y-axis) C
;;;   window         (:title :width :height :min-width :min-height :resizable
;;;                   :on-close :on-resize :on-focus :on-drop) C, then of the
;;;                  extension tail :on-drop-text
;;;   menu-bar       C
;;;   menu           (:label) C
;;;   menu-item      (:label :shortcut :checked :on-click) C
;;;   menu-separator C
;;;   dialog         (:title :modal :on-close) C
;;;   alert          (:text :title :kind :buttons :on-close) C
;;;   file-chooser   (:mode :title :filters :multiple :directory :on-choose :on-cancel) C
;;;   tray           (:icon :tooltip :on-click) C
;;;   drawing-view   C, then of the extension tail :draw-list :width :height
;;;                  :pointer-rate :on-pointer :on-key
;;; Noted values:
;;; - input :ERROR: the CANVAS:COERCION-ERROR-TEXT of the canvas coercion
;;;   error, or NIL.
;;; - table :COLUMNS: one plist per column, (:header H :name N :sortable S
;;;   :align A) (accessors and formats are functions, not props). :ROWS: the
;;;   rows shown, after CANVAS:SORT-ROWS by :SORT and, with :PAGE-SIZE,
;;;   CANVAS:PAGE-ROWS: each (INDEX . CELLS), INDEX the row's position in the
;;;   ROWS argument, CELLS one string per column (canvas's cell text: the
;;;   :FORMAT result, which must be a string, else "" for NIL, the string, or
;;;   its PRINC text). :SORT as given. With :PAGE-SIZE, :PAGE is the clamped
;;;   page number (an integer) and :PAGE-COUNT the number of pages; without,
;;;   both NIL.
;;; - chart :SERIES: one plist per series, (:name N :points P :color C
;;;   :labels L), P and L as lists; :X-AXIS / :Y-AXIS: (:label L :scale S
;;;   :min MIN :max MAX :ticks TICKS). Since 0.27.0 (#117), only when they are not at
;;;   their default: :MARK and :MARKERS of a series, :FORMAT of an axis (a string or a
;;;   function), and in the extension tail :COLOR-AXIS (an axis plist), :ORIENTATION,
;;;   :VALUE-LABELS, :VALUE-LINES.
;;; A plain canvas component's props are those of the ui class of the same
;;; name with every handler NIL and the common tail (t t nil); its class in
;;; the ops is its own (e.g. CANVAS:CARD).
;;; A raw html-protocol node (where allowed) is a leaf: its class in the ops
;;; is its class name, its props ((:html . (canvas:to-html node))).
;;;
;;; ---- Handlers ----
;;; NODE-HANDLER node event -> the node's handler for EVENT, or NIL. Events
;;; and the handler slot they use: :click :on-click, :change :on-change,
;;; :submit :on-submit, :toggle :on-toggle, :select :on-select, :sort :on-sort,
;;; :page :on-page, :activate :on-activate, :choose :on-choose, :cancel
;;; :on-cancel, :close :on-close, :resize :on-resize, :focus :on-focus, :drop
;;; :on-drop. A node without that slot -> NIL. The payload each event carries
;;; and the message rule are in run.lisp (UI-DISPATCH).
;;;
;;; ---- New nodes (constructors and their checks) ----
;;; (button label &key key on-click enabled visible a11y)
;;; (text string &key key enabled visible a11y)
;;; (window children &key key title width height min-width min-height (resizable t)
;;;         on-close on-resize on-focus on-drop enabled visible a11y)
;;;   WIDTH HEIGHT MIN-WIDTH MIN-HEIGHT: NIL or a positive integer (logical
;;;   pixels) -> else :size. A root only (RECONCILE: :placement).
;;; (menu-bar menus &key key enabled visible a11y): MENUS are MENU nodes -> else
;;;   :menu. A child of a WINDOW only (RECONCILE: :placement).
;;; (menu label items &key key enabled visible a11y): ITEMS are MENU-ITEM,
;;;   MENU-SEPARATOR or MENU nodes -> else :menu.
;;; (menu-item label &key key shortcut checked on-click enabled visible a11y):
;;;   SHORTCUT NIL or a key chord, stored as CANVAS:KEY-CHORD's canonical
;;;   string (an invalid chord signals canvas's CANVAS-ERROR).
;;; (menu-separator &key key)
;;; (dialog children &key key title (modal t) on-close enabled visible a11y)
;;; (alert text &key key title (kind :info) buttons on-close enabled visible a11y):
;;;   KIND one of :info :warning :error :question -> else :kind; BUTTONS an
;;;   alist of (label-string . handler) -> else :buttons.
;;; (file-chooser &key key (mode :open) title filters multiple directory
;;;               on-choose on-cancel enabled visible a11y):
;;;   MODE one of :open :save :directory -> else :mode; FILTERS an alist of
;;;   (name-string . list-of-pattern-strings) -> else :filters; DIRECTORY NIL,
;;;   a string, or a pathname (stored as its namestring).
;;; (tray &key key icon tooltip menu on-click enabled visible a11y): ICON NIL or
;;;   an asset name string, MENU NIL or a MENU node -> else :menu. A root only.
;;; (drawing-view &key key draw-list draw-version width height pointer-rate on-pointer on-key
;;;   enabled visible a11y): DRAW-LIST a canvas-protocol draw list, in units from the
;;;   node's upper left corner; the backend checks it (UI-BACKEND-ERROR, cause
;;;   CANVAS:INVALID-DRAW-LIST). DRAW-VERSION, when it is given and EQUAL to the one
;;;   before: the list is taken as unchanged and is not compared; no prop. WIDTH, HEIGHT
;;;   NIL (the width there is; down to the lower end of the drawing) or a real not below
;;;   0 -> else :width, :height. POINTER-RATE a positive real, moves a second at most
;;;   -> else :pointer-rate. Payloads: :pointer (KIND X Y BUTTON MODIFIERS), KIND one of
;;;   :down :up :move :leave; :key (KIND CHORD), KIND one of :press :repeat.
;;; DIALOG, ALERT and FILE-CHOOSER are children of a WINDOW only
;;; (RECONCILE: :placement); each is shown while it is in the tree.
;;; Canvas subclasses (their canvas constructor's positional arguments):
;;; (stack children &key ...) (grid children &key ...) (card children &key ...)
;;; (details summary children &key ...) (fieldset children &key ...)
;;; (tabs tabs &key content ...) (code-block text &key ...) (kv-list pairs &key ...)
;;; (badge text &key ...) (table rows columns &key ...) (form children &key ...)
;;; (text-input name &key ...) (textarea name &key ...) (number-input name &key ...)
;;; (date-input name &key ...) (checkbox name &key ...) (select-input name options &key ...)
;;; (submit-button label &key ...) (chart kind &key ...)

;;; 0.20.0 (ui-protocol#102), one more check of a constructor: a TABLE's :SORT is NIL
;;; or a string ("name", "-name") -> else :sort.

;;; ---- Classes (given) ----

(defclass ui-node ()
  ((key :initarg :key :initform nil :reader node-key)
   (enabled :initarg :enabled :initform t :reader node-enabled-p)
   (visible :initarg :visible :initform t :reader node-visible-p)
   (a11y :initarg :a11y :initform nil :reader node-a11y)
   ;; slice UN (0.8.0), the extension props of every node (src/vocabulary.lisp)
   (tooltip :initarg :tooltip :initform nil)
   (context-menu :initarg :context-menu :initform nil)
   (busy :initarg :busy :initform nil)
   (drag :initarg :drag :initform nil)
   (on-drop :initarg :on-drop :initform nil)
   ;; the view-owned props: a plist, prop -> its initial value (:INITIAL-P)
   (initial :initarg :initial :initform nil)
   ;; the extension tail: the node's extension props that are not at their
   ;; default, as an alist in tail order. Written by %EXTEND only.
   (ext :initform nil :reader %node-ext))
  (:documentation "Mixin of every ui-protocol node: key, enabled, visible, a11y."))

(defclass ui-container (ui-node)
  ((children :initarg :children :initform nil :reader %ui-children))
  (:documentation "A ui-protocol node of its own with children (window, dialog, menus, tray)."))

(defclass on-click-mixin ()
  ((on-click :initarg :on-click :initform nil)))

(defclass on-change-mixin ()
  ((on-change :initarg :on-change :initform nil)))

(defclass on-submit-mixin ()
  ((on-submit :initarg :on-submit :initform nil)))

(defclass on-close-mixin ()
  ((on-close :initarg :on-close :initform nil)))

;;; canvas component subclasses

(defclass stack (canvas:stack ui-node) ())
(defclass grid (canvas:grid ui-node) ())
(defclass card (canvas:card ui-node) ())
(defclass details (canvas:details ui-node)
  ((on-toggle :initarg :on-toggle :initform nil)))
(defclass fieldset (canvas:fieldset ui-node) ())
(defclass tabs (canvas:tabs ui-node)
  ((on-select :initarg :on-select :initform nil)))
(defclass code-block (canvas:code-block ui-node) ())
(defclass kv-list (canvas:kv-list ui-node) ())
(defclass badge (canvas:badge ui-node) ())
(defclass table (canvas:table ui-node)
  ((on-sort :initarg :on-sort :initform nil)
   (on-page :initarg :on-page :initform nil)
   (on-activate :initarg :on-activate :initform nil)
   ;; slice UN: the selection model
   (selection-mode :initarg :selection-mode :initform :none)
   (selected :initarg :selected :initform nil)
   (on-select :initarg :on-select :initform nil)
   ;; 0.21.0: the keys of ROWS, a vector in their order, and key -> index; NIL
   ;; without :ROW-KEY
   (keys :initform nil :accessor %table-keys)
   (key-index :initform nil :accessor %table-key-index)))
(defclass form (canvas:form ui-node on-submit-mixin) ())
(defclass text-input (canvas:text-input ui-node on-change-mixin on-submit-mixin) ())
(defclass textarea (canvas:textarea ui-node on-change-mixin on-submit-mixin) ())
(defclass number-input (canvas:number-input ui-node on-change-mixin) ())
(defclass date-input (canvas:date-input ui-node on-change-mixin) ())
(defclass checkbox (canvas:checkbox ui-node on-change-mixin) ())
(defclass select-input (canvas:select-input ui-node on-change-mixin) ())
(defclass submit-button (canvas:submit-button ui-node on-click-mixin) ())
(defclass chart (canvas:chart ui-node) ()
  ;; canvas's MAKE-CHART fills these; MAKE-INSTANCE alone would leave them unbound
  (:default-initargs :x-axis (canvas:make-axis) :y-axis (canvas:make-axis)
   :color-axis (canvas:make-axis)))

;;; ui-protocol's own nodes

(defclass text (ui-node)
  ((content :initarg :string :reader text-string)))

(defclass button (ui-node on-click-mixin)
  ((label :initarg :label :reader button-label)))

(defclass window (ui-container on-close-mixin)
  ((title :initarg :title :initform nil :reader window-title)
   (width :initarg :width :initform nil :reader window-width)
   (height :initarg :height :initform nil :reader window-height)
   (min-width :initarg :min-width :initform nil :reader window-min-width)
   (min-height :initarg :min-height :initform nil :reader window-min-height)
   (resizable :initarg :resizable :initform t :reader window-resizable-p)
   (on-resize :initarg :on-resize :initform nil)
   (on-focus :initarg :on-focus :initform nil)
   (on-drop :initarg :on-drop :initform nil)
   (on-drop-text :initform nil)))

(defclass menu-bar (ui-container) ())

(defclass menu (ui-container)
  ((label :initarg :label :reader menu-label)
   ;; slice UN: a context menu says which node it was opened on
   (on-open :initarg :on-open :initform nil)))

(defclass menu-item (ui-node on-click-mixin)
  ((label :initarg :label :reader menu-item-label)
   (shortcut :initarg :shortcut :initform nil :reader menu-item-shortcut)
   (checked :initarg :checked :initform nil :reader menu-item-checked-p)
   ;; slice UN: :normal, :check or :radio
   (kind :initarg :kind :initform :normal)))

(defclass menu-separator (ui-node) ())

(defclass dialog (ui-container on-close-mixin)
  ((title :initarg :title :initform nil :reader dialog-title)
   (modal :initarg :modal :initform t :reader dialog-modal-p)
   ;; slice UN: :none, :request or :any
   (dismiss :initarg :dismiss :initform :request)))

(defclass alert (ui-node on-close-mixin)
  ((text :initarg :text :reader alert-text)
   (title :initarg :title :initform nil :reader alert-title)
   (kind :initarg :kind :initform :info :reader alert-kind)
   (buttons :initarg :buttons :initform nil :reader alert-buttons)))

(defclass file-chooser (ui-node)
  ((mode :initarg :mode :initform :open :reader file-chooser-mode)
   (title :initarg :title :initform nil :reader file-chooser-title)
   (filters :initarg :filters :initform nil :reader file-chooser-filters)
   (multiple :initarg :multiple :initform nil :reader file-chooser-multiple-p)
   (initial-directory :initarg :directory :initform nil :reader file-chooser-directory)
   (on-choose :initarg :on-choose :initform nil)
   (on-cancel :initarg :on-cancel :initform nil)))

(defclass tray (ui-container on-click-mixin)
  ((icon :initarg :icon :initform nil :reader tray-icon)
   (tooltip :initarg :tooltip :initform nil :reader tray-tooltip)))

(defclass drawing-view (ui-node)
  ((draw-version :initarg :draw-version :initform nil)
   (on-pointer :initform nil)
   (on-key :initform nil))
  (:documentation "A surface that shows a canvas-protocol draw list; one a11y node."))

;;; ---- Checks ----

(defun %tree-error (node reason)
  (error 'ui-tree-error :node node :reason reason))

(defun %proper-list-p (object)
  (and (listp object) (handler-case (list-length object) (type-error () nil)) t))

(defun %check-label (value)
  "VALUE is a label-like slot: a string or NIL."
  (unless (or (null value) (stringp value))
    (%tree-error value :label))
  value)

(defun %handler-data-p (object)
  (typecase object
    ((or symbol number string character) t)
    (cons (and (%proper-list-p object) (cl:every #'%handler-data-p object)))
    (t nil)))

(defun %check-handler (handler)
  (unless (%handler-data-p handler)
    (%tree-error handler :handler))
  handler)

(defun %check-handlers (&rest handlers)
  (dolist (h handlers) (%check-handler h)))

(defun %check-a11y (a11y)
  (flet ((bad () (%tree-error a11y :a11y)))
    (unless (and (%proper-list-p a11y) (evenp (length a11y)))
      (bad))
    (loop for (key value) on a11y by #'cddr
          do (case key
               ((:label :description) (unless (or (null value) (stringp value)) (bad)))
               (:live (unless (member value '(nil :polite :assertive)) (bad)))
               ;; :secret and :merge: agent access (src/agent.lisp)
               ((:hidden :secret :merge) (unless (member value '(nil t)) (bad)))
               (t (bad))))
    a11y))

(defun %canvas-node (class &rest initargs)
  "Make a CLASS instance (a canvas subclass) and run canvas's own checks.
Slice UN: an input's :ERROR may be the message as a string; canvas is given
its FIELD-ERROR of that message (a coercion error that was not signalled)."
  (let ((error (getf initargs :error)))
    (when (stringp error)
      (setf initargs (list* :error (canvas:field-error (getf initargs :name) error)
                            initargs))))
  (canvas:validate-component (apply #'make-instance class initargs)))

(defun %input-node (class read-only description &rest initargs)
  "%CANVAS-NODE for an input (slice UN). READ-ONLY and DESCRIPTION are given
to canvas only when they are not NIL, which is canvas's own default: an input
that uses neither is made with the initargs of 0.7.0, at 0.7.0's cost."
  (declare (dynamic-extent initargs))
  (if (or read-only description)
      (apply #'%canvas-node class :read-only read-only :description description initargs)
      (apply #'%canvas-node class initargs)))

;;; ---- Slice UN (0.8.0), the additions in this file ----
;;; The file header above describes 0.7.0. Slice UN adds, here:
;;; - the extension tail (below); the constructors of 0.7.0 take :TOOLTIP
;;;   :CONTEXT-MENU :BUSY :DRAG :ON-DROP, and where they apply :READ-ONLY
;;;   :DESCRIPTION (inputs), :DISMISS (dialog), :KIND (menu-item), :ON-OPEN
;;;   (menu), :SELECTION-MODE :SELECTED :ON-SELECT (table) and :INITIAL-P for
;;;   their reported prop;
;;; - two events in +EVENT-SLOTS+: :search (:on-search) and :open (:on-open);
;;;   a node whose :DISMISS is :NONE has no :close handler (NODE-HANDLER);
;;; - an input's :ERROR may be a string (%CANVAS-NODE); CHECKBOX takes
;;;   :CHECKED :MIXED;
;;; - +REPORTED-PROPS+: which prop an event reports on which class
;;;   (%REPORTED-PROP, UI-REPORTED-PROPS), and NODE-OWNED-PROPS.
;;; The new classes are in src/vocabulary.lisp.
;;;
;;; ---- The extension tail (slice UN, 0.8.0) ----
;;; An extension prop is in NODE-PROPS only when it is not its default, after
;;; the common tail, in the order of +EXTENSION-PROPS+ (Reading 1 of the UN
;;; contract). The table is the one place that says which props they are, in
;;; which order, which slot of ours holds each, and how each is checked;
;;; %EXTENSION-DEFAULT is the one place a default of (class, prop) lives. A
;;; constructor ends in %EXTEND, which checks what it was given and writes the
;;; node's tail (the EXT slot) once; %TAIL copies it. A WINDOW's :ON-DROP and a
;;; TRAY's :TOOLTIP are ordinary props of those classes since 0.1.0: their
;;; constructors do not hand them to %EXTEND.

(defparameter +initial-keys+
  '((:value . :initial-value) (:checked . :initial-checked) (:open . :initial-open)
    (:active . :initial-active) (:position . :initial-position)
    (:selected . :initial-selected) (:expanded . :initial-expanded))
  "Reported prop -> the extension prop (:INITIAL-P) that makes it view-owned.")

(defun %tooltip-p (object) (stringp object))

(defun %dismiss-p (object) (and (member object '(:none :request :any)) t))

(defun %item-kind-p (object) (and (member object '(:normal :check :radio)) t))

(defun %selection-mode-p (object) (and (member object '(:none :single :multiple)) t))

(defun %key-data-p (object)
  "May OBJECT be a node's key (compared with EQUAL)? Handler data, not NIL."
  (and object (%handler-data-p object)))

(defconstant +ui-dropped-text-limit+ 1000000
  "How many characters a text dropped on a window has at most (the event :DROP-TEXT). A longer
one is refused whole. A backend need not read more than one character over it.")

(defun %dropped-text-p (payload)
  "Is PAYLOAD, of a :DROP-TEXT, one text within the limit?"
  (and (consp payload) (null (rest payload)) (stringp (first payload))
       (<= (length (first payload)) +ui-dropped-text-limit+)))

(defun %drawing-size-p (object)
  (or (null object) (typep object '(real 0))))

(defun %pointer-rate-p (object)
  (typep object '(real (0))))

(defparameter +extension-props+
  '((:read-only nil nil nil)
    (:description nil nil nil)
    (:dismiss dismiss %dismiss-p :dismiss)
    (:kind kind %item-kind-p :kind)
    (:selection-mode selection-mode %selection-mode-p :selection-mode)
    (:selected selected %proper-list-p :selected)
    (:on-select on-select %handler-data-p :handler)
    (:row-keys nil nil nil)
    (:draw-list nil nil nil)
    (:width nil %drawing-size-p :width)
    (:height nil %drawing-size-p :height)
    (:pointer-rate nil %pointer-rate-p :pointer-rate)
    (:on-pointer on-pointer %handler-data-p :handler)
    (:on-key on-key %handler-data-p :handler)
    (:on-drop-text on-drop-text %handler-data-p :handler)
    (:on-open on-open %handler-data-p :handler)
    (:initial initial nil nil)
    (:tooltip tooltip %tooltip-p :tooltip)
    (:context-menu context-menu %key-data-p :context-menu)
    (:busy busy nil nil)
    (:drag drag %handler-data-p :drag)
    (:on-drop on-drop %handler-data-p :handler))
  "The extension props in tail order: (prop slot check reason). SLOT is the
slot of ours that holds it (NIL: canvas's), CHECK a predicate (NIL: any
value), REASON the UI-TREE-ERROR reason. :INITIAL stands for the :INITIAL-P
props, in the order of +INITIAL-KEYS+.")

(defparameter +tail-order+
  (append (loop for (prop) in +extension-props+
                if (eq prop :initial) append (mapcar #'cdr +initial-keys+)
                  else collect prop)
          ;; a chart's own slots, not the node's: %CHART-OPTIONS (0.27.0)
          '(:color-axis :orientation :value-labels :value-lines))
  "Every extension prop, in tail order.")

(defparameter +extension-defaults+
  '((:dismiss (popover . :any) (t . :request))
    (:kind (t . :normal))
    (:selection-mode (t . :none))
    (:pointer-rate (t . 60))
    (:orientation (t . :vertical)))
  "Extension prop -> ((class . default) ...), the first class that matches
(T: any); a prop that is not here has the default NIL.")

(defun %extension-default (class prop)
  "The default of the extension prop PROP on a node of CLASS (a class name):
what an absent prop means, and what the reconciler sets when it goes."
  (loop for (c . default) in (cdr (assoc prop +extension-defaults+))
        when (or (eq c t)
                 (eq c class)
                 (let ((found (find-class class nil)))
                   (and found (subtypep found c))))
          return default))

(defun %initial (prop value given-p initial)
  "The :INITIAL argument of %EXTEND for the reported prop PROP: NIL when
:INITIAL-PROP was not given, else (PROP INITIAL). Both PROP and :INITIAL-PROP
given -> UI-TREE-ERROR, reason :initial."
  (when given-p
    (when value (%tree-error value :initial))
    (list prop initial)))

(defun %extend (node &rest plist)
  "NODE with the extension props of PLIST (prop value ...): checked, stored
in their slots, and the ones that are not at their default written as the
node's tail. The last form of every constructor. Returns NODE."
  (declare (dynamic-extent plist))
  (let ((given '())
        (class nil))
    (loop for (prop value) on plist by #'cddr
          do (when (if (assoc prop +extension-defaults+)
                       (not (eq value (%extension-default
                                       (or class (setf class (class-name (class-of node))))
                                       prop)))
                       value)
               (push (cons prop value) given)))
    (when given
      (let ((ext '()))
        (loop for (prop slot check reason) in +extension-props+
              for cell = (assoc prop given)
              when cell
                do (let ((value (cdr cell)))
                     (when (and check (not (funcall check value)))
                       (%tree-error value reason))
                     (when slot
                       (setf (slot-value node slot) value))
                     (if (eq prop :initial)
                         (loop for (p initial) on value by #'cddr
                               do (push (cons (cdr (assoc p +initial-keys+)) initial) ext))
                         (push (cons prop value) ext))))
        (setf (slot-value node 'ext) (nreverse ext))))
    node))

;;; ---- MAKE-INSTANCE of a program's class (0.26.0, ui-protocol#113) ----
;;; A constructor makes instances of ui-protocol's own classes; a program that
;;; has a subclass makes it with MAKE-INSTANCE. The initargs that are extension
;;; props of the class go to %EXTEND then, as from the constructor. A
;;; constructor that ends in %EXTEND writes the same tail again.

(declaim (inline %made-extension-p))

(defun %made-extension-p (node key)
  "Is the initarg KEY an extension prop of NODE? On other nodes some are a prop
of their own (a tray's tooltip, an alert's kind). A CASE and no table: every
constructor passes here."
  (case key
    ((:context-menu :busy :drag :initial :dismiss :on-open) t)
    (:tooltip (not (typep node 'tray)))
    (:on-drop (not (typep node 'window)))
    ((:read-only :description) (typep node '(or canvas:input-component combobox)))
    (:kind (typep node 'menu-item))
    ((:selection-mode :selected :on-select) (typep node 'table))))

(defmethod initialize-instance :after ((node ui-node) &rest initargs)
  (declare (dynamic-extent initargs))
  (let ((extension '())
        (secret nil))
    (loop for (key value) on initargs by #'cddr
          do (when value
               (case key
                 (:secret (setf secret t))
                 (t (when (and (%made-extension-p node key) (null (getf extension key)))
                      ;; of an initarg given twice the first counts
                      (setf (getf extension key) (getf initargs key)))))))
    (when extension
      (apply #'%extend node extension))
    ;; canvas's :SECRET of a text input: a secret to a view is said by :A11Y
    (when (and secret (typep node 'canvas:text-input))
      (setf (slot-value node 'a11y) (list* :secret t (node-a11y node))))))

;;; ---- Children ----

(defun %flatten (children)
  "CHILDREN (a node, a string, NIL or a nested list) -> a fresh flat list of nodes."
  (cond ((null children) '())
        ((stringp children) (list (text children)))
        ((consp children) (loop for c in children nconc (%flatten c)))
        (t (list children))))

(defmethod node-children (node)
  (declare (ignore node))
  '())

(defmethod node-children ((node ui-container))
  (%flatten (%ui-children node)))

(defmethod node-children ((node canvas:container-component))
  (%flatten (canvas:component-children node)))

(defmethod node-children ((node canvas:tabs))
  (%flatten (canvas:tabs-content node)))

;;; ---- Handlers ----

(defparameter +event-slots+
  '((:click . on-click) (:change . on-change) (:submit . on-submit) (:toggle . on-toggle)
    (:select . on-select) (:sort . on-sort) (:page . on-page) (:activate . on-activate)
    (:choose . on-choose) (:cancel . on-cancel) (:close . on-close) (:resize . on-resize)
    (:focus . on-focus) (:drop . on-drop) (:range . on-range)
    ;; slice UN: a combobox's :search, a context menu's :open
    (:search . on-search) (:open . on-open)
    (:pointer . on-pointer)
    (:drop-text . on-drop-text)
    (:key . on-key))
  "Event keyword -> the handler slot it uses (protocol data, src/nodes.lisp header).")

(defun %slot-or-nil (node slot)
  (and (typep node 'standard-object)
       (slot-exists-p node slot)
       (slot-boundp node slot)
       (slot-value node slot)))

(defmethod node-handler (node event)
  (let ((slot (cdr (assoc event +event-slots+))))
    (and slot (%slot-or-nil node slot))))

(defun %ext-prop (node prop)
  "NODE's extension prop PROP when it is not its default, else NIL."
  (and (typep node 'ui-node) (cdr (assoc prop (%node-ext node)))))

(defmethod node-handler :around ((node ui-node) (event (eql :close)))
  ;; slice UN, :DISMISS :NONE: no gesture closes the node, so it takes no
  ;; :close at all (no action for an agent, no (:handler H :close) fact)
  (and (not (eq :none (%ext-prop node :dismiss)))
       (call-next-method)))

;;; ---- Reported props (slice UN made the rule a table) ----
;;; An event with a payload reports the new value of one prop of its node: the
;;; run records the echo for it (UI-DISPATCH), a stale rule reads it as the
;;; target, :INITIAL-P makes it view-owned, and a backend's control takes the
;;; value. Which prop that is, for a class and an event, is said here and
;;; nowhere else. The first row whose class the node is and whose event it is
;;; wins; the rows of class T are 0.1.0's rule for every other node.

(defparameter +reported-props+
  '((canvas:checkbox :change :checked)
    (canvas:switch :change :checked)
    (canvas:split :change :position)
    (tree-item :toggle :expanded)
    (listbox :select :selected)
    (tree :select :selected)
    (canvas:table :select :selected)
    (combobox :search :text)
    (t :change :value)
    (t :toggle :open)
    (t :select :active))
  "(class event prop): the prop an EVENT with a payload reports on a node of
CLASS, most specific first.")

(defun %reported-prop (node event)
  "The prop EVENT reports on NODE, or NIL."
  (loop for (class row-event prop) in +reported-props+
        when (and (eq row-event event) (typep node class))
          return prop))

(defun ui-reported-props (class)
  "Any thread. What the events of a node of CLASS (a class name) report: a
fresh list of (EVENT PROP INITIAL-KEY), one per event, the first row of the
protocol's table that fits. PROP is the prop whose new value EVENT's payload
carries, INITIAL-KEY the :INITIAL-P extension prop that makes PROP view-owned
(NIL: it has none). For a backend that keeps a node's class and props and no
node (the headless backend, a remote view): its control takes the value into
PROP, and shows INITIAL-KEY's value first when the props have it. The rows of
the class T are the rule of every class that has no row of its own."
  (let ((found (and (not (eq class t)) (find-class class nil)))
        (rows '()))
    (loop for (c event prop) in +reported-props+
          when (and (or (eq c t) (and found (subtypep found c)))
                    (not (assoc event rows)))
            do (push (list event prop (cdr (assoc prop +initial-keys+))) rows))
    (nreverse rows)))

(defgeneric node-owned-props (node)
  (:documentation "Any thread. The view-owned props of NODE, in prop order: each
reported prop P whose :INITIAL-P the constructor was given (a fresh list; NIL
for a node with none, and for what is no ui node). A view shows the initial
value when it first shows the node and owns the value from then on
(UI-NODE-STATE reads it).")
  (:method (node) (declare (ignore node)) nil)
  (:method ((node ui-node))
    (loop for (prop . initial-key) in +initial-keys+
          when (assoc initial-key (%node-ext node))
            collect prop)))

(defun %owned-prop (node event)
  "The prop EVENT reports on NODE when that prop is view-owned there, or NIL."
  (let ((prop (%reported-prop node event)))
    (and prop
         (typep node 'ui-node)
         (assoc (cdr (assoc prop +initial-keys+)) (%node-ext node))
         prop)))

;;; ---- Props ----

(defun %tail (node)
  ;; slice UN: the extension tail follows the common one, and is absent (no
  ;; cons) for a node with every extension prop at its default
  (if (typep node 'ui-node)
      (let ((ext (%node-ext node)))
        (list* (cons :enabled (node-enabled-p node))
               (cons :visible (node-visible-p node))
               (cons :a11y (node-a11y node))
               (and ext (copy-alist ext))))
      (list (cons :enabled t) (cons :visible t) (cons :a11y nil))))

(defun %props (node &rest plist)
  "A fresh alist of PLIST's pairs, in order, then NODE's common tail."
  (nconc (loop for (key value) on plist by #'cddr collect (cons key value))
         (%tail node)))

(defun %h (node slot) (%slot-or-nil node slot))

(defun %error-text (error)
  "An input's error as its :error prop gives it: the text, or NIL."
  (if (stringp error)
      error
      (and error (canvas:coercion-error-text error))))

(defun %input-error (node)
  (%error-text (canvas:input-error node)))

(defmethod node-props (node)
  (%tree-error node :node))

(defmethod node-props ((n stack-html:html-node))
  (list (cons :html (canvas:to-html n))))

(defmethod node-props ((n text))
  (%props n :string (text-string n)))

(defmethod node-props ((n button))
  (%props n :label (button-label n) :on-click (%h n 'on-click)))

(defmethod node-props ((n canvas:stack))
  (%props n :gap (canvas:layout-gap n) :direction (canvas:stack-direction n)))

(defmethod node-props ((n canvas:grid))
  (%props n :columns (canvas:grid-columns n) :gap (canvas:layout-gap n)))

(defmethod node-props ((n canvas:card))
  (%props n :title (canvas:card-title n) :footer (canvas:card-footer n)))

(defmethod node-props ((n canvas:details))
  (%props n :summary (canvas:details-summary n) :open (canvas:details-open-p n)
            :on-toggle (%h n 'on-toggle)))

(defmethod node-props ((n canvas:fieldset))
  (%props n :legend (canvas:fieldset-legend n)))

(defmethod node-props ((n canvas:tabs))
  (%props n :tabs (canvas:tabs-tabs n) :active (canvas:tabs-active n)
            :on-select (%h n 'on-select)))

(defmethod node-props ((n canvas:code-block))
  (%props n :text (canvas:code-block-text n) :language (canvas:code-block-language n)))

(defmethod node-props ((n canvas:kv-list))
  (%props n :pairs (canvas:kv-list-pairs n)))

(defmethod node-props ((n canvas:badge))
  (%props n :text (canvas:badge-text n) :status (canvas:badge-status n)))

(defmethod node-props ((n canvas:form))
  (%props n :on-submit (%h n 'on-submit)))

(defmethod node-props ((n canvas:text-input))
  (%props n :name (canvas:input-name n) :label (canvas:input-label n)
            :value (canvas:input-value n) :placeholder (canvas:input-placeholder n)
            :required (canvas:input-required-p n) :error (%input-error n)
            :on-change (%h n 'on-change) :on-submit (%h n 'on-submit)))

(defmethod node-props ((n canvas:textarea))
  (%props n :name (canvas:input-name n) :label (canvas:input-label n)
            :value (canvas:input-value n) :rows (canvas:input-rows n)
            :placeholder (canvas:input-placeholder n)
            :required (canvas:input-required-p n) :error (%input-error n)
            :on-change (%h n 'on-change) :on-submit (%h n 'on-submit)))

(defmethod node-props ((n canvas:number-input))
  (%props n :name (canvas:input-name n) :label (canvas:input-label n)
            :value (canvas:input-value n) :min (canvas:input-min n) :max (canvas:input-max n)
            :step (canvas:input-step n) :required (canvas:input-required-p n)
            :error (%input-error n) :on-change (%h n 'on-change)))

(defmethod node-props ((n canvas:date-input))
  (%props n :name (canvas:input-name n) :label (canvas:input-label n)
            :value (canvas:input-value n) :min (canvas:input-min n) :max (canvas:input-max n)
            :required (canvas:input-required-p n) :error (%input-error n)
            :on-change (%h n 'on-change)))

(defmethod node-props ((n canvas:checkbox))
  (%props n :name (canvas:input-name n) :label (canvas:input-label n)
            :checked (canvas:input-checked-p n) :value (canvas:input-value n)
            :error (%input-error n) :on-change (%h n 'on-change)))

(defmethod node-props ((n canvas:select-input))
  (%props n :name (canvas:input-name n) :options (canvas:input-options n)
            :label (canvas:input-label n) :value (canvas:input-value n)
            :required (canvas:input-required-p n) :error (%input-error n)
            :on-change (%h n 'on-change)))

(defmethod node-props ((n canvas:submit-button))
  (%props n :label (canvas:submit-label n) :name (canvas:submit-name n)
            :value (canvas:submit-value n) :on-click (%h n 'on-click)))

;;; table

(defun %cell-text (column row)
  "Canvas's cell text (canvas-protocol's %CELL-CONTENT rule, which it does not
export): the :FORMAT result, which must be a string; else \"\" for NIL, the
string, or its PRINC text."
  (let* ((accessor (canvas:column-accessor column))
         (value (if (keywordp accessor) (getf row accessor) (funcall accessor row)))
         (format (canvas:column-format column)))
    (cond (format
           (let ((text (funcall format value)))
             (unless (stringp text)
               (error 'canvas:canvas-error
                      :message (cl:format nil "a column :format must return a string for ui-protocol, not ~S"
                                          text)))
             text))
          ((null value) "")
          ((stringp value) value)
          (t (princ-to-string value)))))

(defun %table-rows (n)
  "-> (values shown-rows page page-count): shown rows as (index . cells)."
  (let* ((rows (coerce (canvas:table-rows n) 'list))
         (columns (canvas:table-columns n))
         (sorted (canvas:sort-rows rows columns (canvas:table-sort n)))
         (used (make-array (length rows) :initial-element nil))
         (indexed (loop for row in sorted
                        collect (let ((i (loop for r in rows for j from 0
                                               when (and (eq r row) (not (aref used j)))
                                                 return j)))
                                  (setf (aref used i) t)
                                  (cons i row))))
         (size (canvas:table-page-size n)))
    (flet ((cells (pairs)
             (loop for (i . row) in pairs
                   collect (cons i (loop for c in columns collect (%cell-text c row))))))
      (if size
          (multiple-value-bind (shown page count) (canvas:page-rows indexed (canvas:table-page n) size)
            (values (cells shown) page count))
          (values (cells indexed) nil nil)))))

(defmethod node-props ((n canvas:table))
  (multiple-value-bind (rows page count) (%table-rows n)
    (%props n
            :columns (loop for c in (canvas:table-columns n)
                           collect (list :header (canvas:column-header c) :name (canvas:column-name c)
                                         :sortable (canvas:column-sortable-p c)
                                         :align (canvas:column-align c)))
            :rows rows :sort (canvas:table-sort n) :page page
            :page-size (canvas:table-page-size n) :page-count count
            :caption (canvas:table-caption n) :empty (canvas:table-empty n)
            :on-sort (%h n 'on-sort) :on-page (%h n 'on-page) :on-activate (%h n 'on-activate))))

;;; chart

(defun %axis-plist (axis)
  (list* :label (canvas:axis-label axis) :scale (canvas:axis-scale axis)
         :min (canvas:axis-min axis) :max (canvas:axis-max axis) :ticks (canvas:axis-ticks axis)
         (let ((format (canvas:axis-format axis)))
           (and format (list :format format)))))

(defun %series-plist (series)
  (append (list :name (canvas:series-name series)
                :points (coerce (canvas:series-points series) 'list)
                :color (canvas:series-color series)
                :labels (and (canvas:series-labels series)
                             (coerce (canvas:series-labels series) 'list)))
          (let ((mark (canvas:series-mark series)))
            (and mark (list :mark mark)))
          (let ((markers (canvas:series-markers series)))
            (and (not (eq :auto markers)) (list :markers markers)))))

(defun %chart-options (chart)
  "CHART's newer options that are not at their default, for the end of its extension tail
(0.27.0, #117): a chart that uses none has the props it had before."
  (let ((color-axis (%axis-plist (canvas:chart-color-axis chart))))
    (nconc (and (not (equal color-axis (%axis-plist (canvas:make-axis))))
                (list (cons :color-axis color-axis)))
           (and (not (eq :vertical (canvas:chart-orientation chart)))
                (list (cons :orientation (canvas:chart-orientation chart))))
           (and (canvas:chart-value-labels chart) (list (cons :value-labels t)))
           (and (canvas:chart-value-lines chart) (list (cons :value-lines t))))))

(defun %chart-needs (chart)
  "What of CANVAS:CHART-BACKEND-CAPABILITIES a backend must draw to show CHART."
  (append (and (eq :horizontal (canvas:chart-orientation chart)) '(:horizontal-bars))
          (and (canvas:chart-value-labels chart) '(:value-labels))
          (and (canvas:chart-value-lines chart) '(:value-lines))))

(defmethod node-props ((n canvas:chart))
  (nconc (%props n
                 :kind (canvas:chart-kind n) :title (canvas:chart-title n)
                 :description (canvas:chart-description n) :legend (canvas:chart-legend n)
                 :width (canvas:chart-width n) :height (canvas:chart-height n)
                 :bins (canvas:chart-bins n)
                 :series (mapcar #'%series-plist (canvas:chart-series n))
                 :x-axis (%axis-plist (canvas:chart-x-axis n))
                 :y-axis (%axis-plist (canvas:chart-y-axis n)))
         (%chart-options n)))

;;; ui-protocol's own

(defmethod node-props ((n window))
  (%props n :title (window-title n) :width (window-width n) :height (window-height n)
            :min-width (window-min-width n) :min-height (window-min-height n)
            :resizable (window-resizable-p n)
            :on-close (%h n 'on-close) :on-resize (%h n 'on-resize)
            :on-focus (%h n 'on-focus) :on-drop (%h n 'on-drop)))

(defmethod node-props ((n menu-bar)) (%props n))

(defmethod node-props ((n menu))
  (%props n :label (menu-label n)))

(defmethod node-props ((n menu-item))
  (%props n :label (menu-item-label n) :shortcut (menu-item-shortcut n)
            :checked (menu-item-checked-p n) :on-click (%h n 'on-click)))

(defmethod node-props ((n menu-separator)) (%props n))

(defmethod node-props ((n dialog))
  (%props n :title (dialog-title n) :modal (dialog-modal-p n) :on-close (%h n 'on-close)))

(defmethod node-props ((n alert))
  (%props n :text (alert-text n) :title (alert-title n) :kind (alert-kind n)
            :buttons (alert-buttons n) :on-close (%h n 'on-close)))

(defmethod node-props ((n file-chooser))
  (%props n :mode (file-chooser-mode n) :title (file-chooser-title n)
            :filters (file-chooser-filters n) :multiple (file-chooser-multiple-p n)
            :directory (file-chooser-directory n)
            :on-choose (%h n 'on-choose) :on-cancel (%h n 'on-cancel)))

(defmethod node-props ((n tray))
  (%props n :icon (tray-icon n) :tooltip (tray-tooltip n) :on-click (%h n 'on-click)))

(defmethod node-props ((n drawing-view)) (%props n))

;;; ---- Constructors ----

(defun text (string &key key (enabled t) (visible t) a11y
                      tooltip context-menu busy drag on-drop)
  (unless (stringp string) (%tree-error string :label))
  (%check-a11y a11y)
  (%extend
   (make-instance 'text :string string :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun button (label &key key on-click (enabled t) (visible t) a11y
                       tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-click)
  (%check-a11y a11y)
  (%extend
   (make-instance 'button :label label :key key :on-click on-click
                          :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun stack (children &key (gap :m) (direction :vertical) id attrs key
                         (enabled t) (visible t) a11y
                         tooltip context-menu busy drag on-drop)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'stack :children children :gap gap :direction direction :id id :attrs attrs
                        :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun grid (children &key (columns 2) (gap :m) id attrs key (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'grid :children children :columns columns :gap gap :id id :attrs attrs
                       :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun card (children &key title footer id attrs key (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%check-label title)
  (%check-label footer)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'card :children children :title title :footer footer :id id :attrs attrs
                       :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun details (summary children &key open (initial-open nil initial-open-p) id attrs key on-toggle
                                   (enabled t) (visible t) a11y
                                   tooltip context-menu busy drag on-drop)
  (%check-label summary)
  (%check-handlers on-toggle)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'details :summary summary :children children :open open :id id :attrs attrs
                          :key key :on-toggle on-toggle :enabled enabled :visible visible
                          :a11y a11y)
   :initial (%initial :open open initial-open-p initial-open)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun fieldset (children &key legend id attrs key (enabled t) (visible t) a11y
                            tooltip context-menu busy drag on-drop)
  (%check-label legend)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'fieldset :children children :legend legend :id id :attrs attrs
                           :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun tabs (tabs &key id active (initial-active nil initial-active-p) content attrs key on-select
                    (enabled t) (visible t) a11y
                    tooltip context-menu busy drag on-drop)
  (%check-handlers on-select)
  (%check-a11y a11y)
  ;; Canvas's tabs check wants an :id (its tab buttons' hx-target); ui tabs do
  ;; not. Validate with a placeholder id, then put the real (NIL) one back, so
  ;; every other canvas check runs and signals unchanged.
  (let ((node (canvas:validate-component
               (make-instance 'tabs :tabs tabs :id (or id "stack-ui-tabs") :active active
                                    :content content :attrs attrs :key key
                                    :on-select on-select :enabled enabled :visible visible
                                    :a11y a11y))))
    (%extend
     (if id node (reinitialize-instance node :id nil))
     :initial (%initial :active active initial-active-p initial-active)
     :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop)))

(defun code-block (text &key language id attrs key (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (check-type text string)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'code-block :text text :language language :id id :attrs attrs
                             :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun kv-list (pairs &key id attrs key (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (check-type pairs list)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'kv-list :pairs pairs :id id :attrs attrs
                          :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun badge (text &key (status :neutral) id attrs key (enabled t) (visible t) a11y
                     tooltip context-menu busy drag on-drop)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'badge :text text :status status :id id :attrs attrs
                        :key key :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

;;; Row keys (0.21.0, ui-protocol#101). A row of a table is its index in ROWS, and after a
;;; sort, an insert or a removal the index is another record. (table rows columns :row-key f)
;;; gives each record a key, (funcall f row): readable data as a node's key, unique (EQUAL),
;;; else UI-TREE-ERROR with the reason :row-key and, as its node, the indices of the rows
;;; (never the key). Then
;;; - for the program a row is its key: :SELECTED is a list of keys (one with no row is left
;;;   out: its record is gone), and :ON-SELECT and :ON-ACTIVATE send keys;
;;; - so it is for an agent (UI-TREE, UI-NODE-PROPS, UI-ACT and its :SAW), and for the event
;;;   rules' (:selects-key ID KEY). A key with no row is UI-NOT-ACTIONABLE, :missing-row;
;;; - for a backend and a view nothing changes: :ROWS, :SELECTED and the events have indices.
;;;   The extension prop :ROW-KEYS, only there with :ROW-KEY, has the keys of the :ROWS
;;;   shown, in their order, for a backend that keeps one accessible node per record. The
;;;   run turns an index into the key it had in the commit the event was made at, so a
;;;   click made before a sort arrived means the record that was clicked; when that is gone
;;;   the event is refused, :stale (the display's is dropped).
;;; :INITIAL-SELECTED with :ROW-KEY is refused (:row-key): what a view owns is an index in
;;; the view's record, and nobody would move it with the row.
;;; A key is not to be made from a secret, unless the table is one: then no agent or view is
;;; told the keys, and none of them can name a row (refused alike, row or no row).

(defun %row-keys (rows row-key)
  "-> (values keys index): the keys ROW-KEY gives ROWS, checked."
  (let ((keys (map 'vector row-key rows))
        (index (make-hash-table :test 'equal)))
    (loop for key across keys
          for i from 0
          for before = (gethash key index)
          do (unless (%key-data-p key)
               (%tree-error (list i) :row-key))
             (when before
               (%tree-error (list before i) :row-key))
             (setf (gethash key index) i))
    (values keys index)))

(defun %keyed-table-p (node)
  (and (typep node 'table) (%table-keys node) t))

(defun %row-index (node key)
  "The index in NODE, a keyed table, of the row with KEY, or NIL."
  (values (gethash key (%table-key-index node))))

(defun %key-at (node keys index)
  "The one of KEYS, a vector, at INDEX when NODE, a keyed table, has a row with it; else NIL."
  (let ((key (and (typep index '(integer 0)) (< index (length keys)) (aref keys index))))
    (and key (%row-index node key) key)))

(defun %rows-of-keys (node keys)
  "The indices in NODE, a keyed table, of the rows whose key is among KEYS, in their order."
  (loop for key in keys
        for index = (%row-index node key)
        when index collect index))

(defun %keys-of-rows (node indices)
  "The keys in NODE, a keyed table, of the rows at INDICES. Anything else is left out."
  (loop for index in indices
        for key = (%key-at node (%table-keys node) index)
        when key collect key))

(defun %selection-told (node prop value)
  "VALUE of PROP of NODE as the program names it: the :SELECTED of a keyed table in keys."
  (if (and (eq prop :selected) (%proper-list-p value) (%keyed-table-p node))
      (%keys-of-rows node value)
      value))

(defun table (rows columns &key id sort page page-size caption (empty "No rows") attrs
                             key row-key on-sort on-page on-activate
                             (selection-mode :none) selected (initial-selected nil initial-selected-p) on-select
                             (enabled t) (visible t) a11y
                             tooltip context-menu busy drag on-drop)
  (check-type rows sequence)
  (check-type columns list)
  (check-type row-key (or null function symbol))
  (%check-label caption)
  (dolist (c columns)
    (when (typep c 'canvas:table-column)
      (%check-label (canvas:column-header c))))
  ;; :SORT is "name" or "-name", as :ON-SORT sends it (ui-protocol#102)
  (unless (typep sort '(or null string))
    (%tree-error sort :sort))
  (%check-handlers on-sort on-page on-activate)
  (%check-a11y a11y)
  (let ((node (%canvas-node 'table :rows rows :columns columns :id id :sort sort :page page
                                   :page-size page-size :caption caption :empty empty :attrs attrs
                                   :key key :on-sort on-sort :on-page on-page :on-activate on-activate
                                   :enabled enabled :visible visible :a11y a11y))
        (row-keys nil))
    (when row-key
      (when initial-selected-p
        (%tree-error :initial-selected :row-key))
      (unless (%proper-list-p selected)
        (%tree-error selected :selected))
      (setf (values (%table-keys node) (%table-key-index node)) (%row-keys rows row-key)
            selected (%rows-of-keys node selected)
            row-keys (%keys-of-rows node (mapcar #'first (%table-rows node)))))
    (%extend
     node
     ;; slice UN: the selection model, as extension props
     :selection-mode selection-mode :selected selected :on-select on-select :row-keys row-keys
     :initial (%initial :selected selected initial-selected-p initial-selected)
     :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop)))

(defun form (children &key id attrs key on-submit (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%check-handlers on-submit)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'form :children children :id id :attrs attrs :key key :on-submit on-submit
                       :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun text-input (name &key label value (initial-value nil initial-value-p) placeholder required
                          read-only description error id attrs
                          key on-change on-submit (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change on-submit)
  (%check-a11y a11y)
  (%extend
   (%input-node 'text-input read-only description
                :name name :label label :value value :placeholder placeholder
                :required required :error error :id id :attrs attrs
                :key key :on-change on-change :on-submit on-submit
                :enabled enabled :visible visible :a11y a11y)
   :read-only read-only :description description
   :initial (%initial :value value initial-value-p initial-value)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun textarea (name &key label value (initial-value nil initial-value-p) rows placeholder required
                        read-only description error id attrs
                        key on-change on-submit (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change on-submit)
  (%check-a11y a11y)
  (%extend
   (%input-node 'textarea read-only description
                :name name :label label :value value :rows rows
                :placeholder placeholder :required required :error error
                :id id :attrs attrs :key key :on-change on-change
                :on-submit on-submit :enabled enabled :visible visible :a11y a11y)
   :read-only read-only :description description
   :initial (%initial :value value initial-value-p initial-value)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun number-input (name &key label value (initial-value nil initial-value-p) min max step required
                            read-only description error id attrs
                            key on-change (enabled t) (visible t) a11y
                            tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%extend
   (%input-node 'number-input read-only description
                :name name :label label :value value :min min :max max
                :step step :required required :error error :id id
                :attrs attrs :key key :on-change on-change
                :enabled enabled :visible visible :a11y a11y)
   :read-only read-only :description description
   :initial (%initial :value value initial-value-p initial-value)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun date-input (name &key label value (initial-value nil initial-value-p) min max required
                          read-only description error id attrs
                          key on-change (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%extend
   (%input-node 'date-input read-only description
                :name name :label label :value value :min min :max max
                :required required :error error :id id :attrs attrs
                :key key :on-change on-change
                :enabled enabled :visible visible :a11y a11y)
   :read-only read-only :description description
   :initial (%initial :value value initial-value-p initial-value)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun checkbox (name &key label checked (initial-checked nil initial-checked-p) (value "on")
                        read-only description error id attrs
                        key on-change (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%extend
   (%input-node 'checkbox read-only description
                :name name :label label :checked checked :value value
                :error error :id id :attrs attrs
                :key key :on-change on-change
                :enabled enabled :visible visible :a11y a11y)
   :read-only read-only :description description
   :initial (%initial :checked checked initial-checked-p initial-checked)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun select-input (name options &key label value (initial-value nil initial-value-p) required
                                    read-only description error id attrs
                                    key on-change (enabled t) (visible t) a11y
                                    tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%extend
   (%input-node 'select-input read-only description
                :name name :options options :label label :value value
                :required required :error error :id id :attrs attrs
                :key key :on-change on-change
                :enabled enabled :visible visible :a11y a11y)
   :read-only read-only :description description
   :initial (%initial :value value initial-value-p initial-value)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun submit-button (label &key name value id attrs key on-click (enabled t) (visible t) a11y
                              tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-click)
  (%check-a11y a11y)
  (%extend
   (%canvas-node 'submit-button :label label :name name :value value :id id :attrs attrs
                                :key key :on-click on-click
                                :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun chart (kind &key series x-axis y-axis title description (legend :auto)
                     (width 640) height (bins 10) color-axis (orientation :vertical)
                     value-labels value-lines key (enabled t) (visible t) a11y
                     tooltip context-menu busy drag on-drop)
  (%check-label title)
  (%check-label description)
  (%check-a11y a11y)
  (flet ((make (height)
           (canvas:validate-chart
            (make-instance 'chart :kind kind :series series
                                  :x-axis (or x-axis (canvas:make-axis))
                                  :y-axis (or y-axis (canvas:make-axis))
                                  :color-axis (or color-axis (canvas:make-axis))
                                  :title title :description description :legend legend
                                  :width width :height height :bins bins
                                  :orientation orientation :value-labels value-labels
                                  :value-lines value-lines
                                  :key key :enabled enabled :visible visible :a11y a11y))))
    (%extend
     (make (cond (height height)
                 ;; as high as its rows need: canvas works that out
                 ((eq :horizontal orientation)
                  (canvas:chart-height
                   (canvas:make-chart kind :series series :x-axis x-axis :y-axis y-axis
                                           :title title :legend legend :width width :bins bins
                                           :orientation orientation)))
                 (t 360)))
     :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop)))

(defun %check-size (value)
  (unless (or (null value) (typep value '(integer 1)))
    (%tree-error value :size)))

(defun window (children &key key title width height min-width min-height (resizable t)
                          on-close on-resize on-focus on-drop on-drop-text
                          (enabled t) (visible t) a11y
                          tooltip context-menu busy drag)
  (%check-label title)
  (mapc #'%check-size (list width height min-width min-height))
  (%check-handlers on-close on-resize on-focus on-drop)
  (%check-a11y a11y)
  (%extend
   (make-instance 'window :children children :key key :title title :width width :height height
                          :min-width min-width :min-height min-height :resizable resizable
                          :on-close on-close :on-resize on-resize :on-focus on-focus
                          :on-drop on-drop :enabled enabled :visible visible :a11y a11y)
   ;; :ON-DROP is the window's own prop since 0.1.0, not an extension prop
   :on-drop-text on-drop-text
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag))

(defun menu-bar (menus &key key (enabled t) (visible t) a11y
                         tooltip context-menu busy drag on-drop)
  (dolist (m (%flatten menus))
    (unless (typep m 'menu) (%tree-error m :menu)))
  (%check-a11y a11y)
  (%extend
   (make-instance 'menu-bar :children menus :key key :enabled enabled :visible visible
                            :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun menu (label items &key key on-open (enabled t) (visible t) a11y
                           tooltip context-menu busy drag on-drop)
  (%check-label label)
  (dolist (i (%flatten items))
    (unless (typep i '(or menu-item menu-separator menu)) (%tree-error i :menu)))
  (%check-a11y a11y)
  (%extend
   (make-instance 'menu :label label :children items :key key :enabled enabled
                        :visible visible :a11y a11y)
   :on-open on-open
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun menu-item (label &key key shortcut checked (kind :normal) on-click
                          (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-click)
  (%check-a11y a11y)
  (%extend
   (make-instance 'menu-item :label label :key key
                             :shortcut (and shortcut (canvas:key-chord shortcut))
                             :checked checked :on-click on-click
                             :enabled enabled :visible visible :a11y a11y)
   :kind kind
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun menu-separator (&key key)
  (make-instance 'menu-separator :key key))

(defun dialog (children &key key title (modal t) (dismiss :request) on-close
                          (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%check-label title)
  (%check-handlers on-close)
  (%check-a11y a11y)
  (%extend
   (make-instance 'dialog :children children :key key :title title :modal modal
                          :on-close on-close :enabled enabled :visible visible :a11y a11y)
   :dismiss dismiss
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defparameter +alert-kinds+ '(:info :warning :error :question))

(defun %buttons-p (object)
  "Is OBJECT the :BUTTONS of an alert, ((label . handler) ...)?"
  (and (%proper-list-p object)
       (cl:every (lambda (button) (and (consp button) (stringp (car button)))) object)))

(defun alert (text &key key title (kind :info) buttons on-close (enabled t) (visible t) a11y
                     tooltip context-menu busy drag on-drop)
  (unless (stringp text) (%tree-error text :label))
  (%check-label title)
  (unless (member kind +alert-kinds+) (%tree-error kind :kind))
  (unless (%buttons-p buttons)
    ;; ui-protocol#86: the condition of a secret alert does not hold them
    (%tree-error (if (getf (and (%proper-list-p a11y) (evenp (length a11y)) a11y) :secret)
                     :redacted
                     buttons)
                 :buttons))
  (dolist (b buttons) (%check-handler (cdr b)))
  (%check-handlers on-close)
  (%check-a11y a11y)
  (%extend
   (make-instance 'alert :text text :key key :title title :kind kind :buttons buttons
                         :on-close on-close :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defparameter +file-chooser-modes+ '(:open :save :directory))

(defun file-chooser (&key key (mode :open) title filters multiple directory on-choose
                       on-cancel (enabled t) (visible t) a11y
                       tooltip context-menu busy drag on-drop)
  (unless (member mode +file-chooser-modes+) (%tree-error mode :mode))
  (%check-label title)
  (unless (and (%proper-list-p filters)
               (cl:every (lambda (f)
                           (and (consp f) (stringp (car f)) (%proper-list-p (cdr f))
                                (cl:every #'stringp (cdr f))))
                         filters))
    (%tree-error filters :filters))
  (unless (typep directory '(or null string pathname))
    (%tree-error directory :directory))
  (%check-handlers on-choose on-cancel)
  (%check-a11y a11y)
  (%extend
   (make-instance 'file-chooser :key key :mode mode :title title :filters filters
                                :multiple multiple
                                :directory (if (pathnamep directory) (namestring directory) directory)
                                :on-choose on-choose :on-cancel on-cancel
                                :enabled enabled :visible visible :a11y a11y)
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun tray (&key key icon tooltip menu on-click (enabled t) (visible t) a11y
               context-menu busy drag on-drop)
  (unless (or (null icon) (stringp icon)) (%tree-error icon :icon))
  (%check-label tooltip)
  (unless (or (null menu) (typep menu 'menu)) (%tree-error menu :menu))
  (%check-handlers on-click)
  (%check-a11y a11y)
  (%extend
   (make-instance 'tray :key key :icon icon :tooltip tooltip :children (and menu (list menu))
                        :on-click on-click :enabled enabled :visible visible :a11y a11y)
   ;; :TOOLTIP is the tray's own prop since 0.1.0, not an extension prop
   :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

(defun drawing-view (&key key (enabled t) (visible t) a11y
                       draw-list draw-version width height (pointer-rate 60) on-pointer on-key
                       tooltip context-menu busy drag on-drop)
  (%check-a11y a11y)
  (%extend
   (make-instance 'drawing-view :key key :enabled enabled :visible visible :a11y a11y
                                :draw-version draw-version)
   :draw-list draw-list :width width :height height :pointer-rate pointer-rate
   :on-pointer on-pointer :on-key on-key
   :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop))

;;; ---- Slice UL (0.6.0): run keys, the windowed collection, choose ----
;;;
;;; Run keys. (run-key NAME) -> the key form (:RUN-KEY NAME), given as any
;;; node's :KEY. NAME is a logic-protocol constant (a string, a number, a
;;; symbol other than NIL; not a list), compared with EQUAL -> else
;;; UI-TREE-ERROR, REASON :run-key, NODE the name. The effective key of such a
;;; node is the whole form, so it never collides with a plain sibling key. A
;;; node with a run key keeps its handle when the next tree holds the key
;;; under another parent (src/reconcile.lisp, "Movers"). RUN-KEY-P key: is KEY
;;; such a form; RUN-KEY-NAME key: its name, or NIL. No class, slot or prop
;;; changes.
;;;
;;; (collection rows &key total offset indices on-range gap direction id attrs
;;;             key enabled visible a11y)
;;; A window on a list: a subclass of ui STACK (so a CANVAS:STACK), role :list.
;;; ROWS are the rows the program materialised, ordinary nodes. Row i has the
;;; index OFFSET + i (:OFFSET defaults to 0), or (nth i INDICES) when :INDICES
;;; is given in place of :OFFSET. :TOTAL is the number of items, NIL while it
;;; is not known. Props, in order:
;;;   collection     (:gap :direction :total :offset :indices :on-range) C
;;; :OFFSET is NIL when :INDICES is given. Readers COLLECTION-TOTAL,
;;; COLLECTION-OFFSET, COLLECTION-INDICES. Checks, UI-TREE-ERROR, in this
;;; order:
;;;   :total    TOTAL is not NIL or a non-negative integer (NODE the value)
;;;   :offset   OFFSET is not a non-negative integer (NODE the value)
;;;   :indices  INDICES given with OFFSET; not a proper list of strictly
;;;             increasing non-negative integers; not as many as rows
;;;   :window   an index at or beyond a known total
;;;   :handler  ON-RANGE is not handler data
;;; then :a11y and canvas's own. A row has an explicit key (:KEY, or the
;;; component id): a row without one is a UI-TREE-ERROR with REASON :row-key,
;;; signalled by the reconciler, where keys are computed. The event :range
;;; uses the handler :ON-RANGE (payload OFFSET COUNT; src/run.lisp).
;;;
;;; (choose alternatives &key key) is a place in a child list that one of
;;; ALTERNATIVES fills. It is no node: it has no props and no class in an op.
;;; The run resolves it where the reconciler computes keys (src/choose.lisp):
;;; the chosen node is mounted under the choose's key, its :KEY or
;;; (CHOOSE POSITION); the chosen node's own key is not used.
;;; (alternative node &key when name): NODE (a node, a string, or NIL: show
;;; nothing) to mount when WHEN holds. WHEN is a logic-protocol body: one
;;; literal, or a list of literals (atoms, (not atom), built-ins; no
;;; aggregates) over the run's facts and derived relations; none: always
;;; eligible. A symbol named ?VIEW, in any package, stands for the view the
;;; choice is made for. NAME is a constant; the default is the alternative's
;;; index in its choose, from 0, given by CHOOSE (which keeps fresh copies of
;;; its alternatives, so one alternative may stand in two chooses). Readers
;;; CHOOSE-ALTERNATIVES, ALTERNATIVE-NODE, ALTERNATIVE-WHEN (as written),
;;; ALTERNATIVE-NAME. Checks, UI-TREE-ERROR:
;;;   :alternative  an element of a choose that is no ALTERNATIVE; a NODE that
;;;                 is a CHOOSE or no node; two alternatives of one name
;;;                 (EQUAL); a NAME that is no constant
;;;   :when         not such a body; a variable that only a negation or a
;;;                 built-in binds; an aggregate

(defun run-key (name)
  (unless (stack-logic:logic-constant-p name)
    (%tree-error name :run-key))
  (list :run-key name))

(defun run-key-p (key)
  (and (consp key)
       (eq (car key) :run-key)
       (consp (cdr key))
       (null (cddr key))
       (stack-logic:logic-constant-p (cadr key))
       t))

(defun run-key-name (key)
  (and (run-key-p key) (cadr key)))

(defclass collection (stack)
  ((total :initarg :total :initform nil :reader collection-total)
   (offset :initarg :offset :initform 0 :reader collection-offset)
   (indices :initarg :indices :initform nil :reader collection-indices)
   (on-range :initarg :on-range :initform nil))
  (:documentation "A window on a list: the rows the program materialised."))

(defmethod node-props ((n collection))
  (%props n :gap (canvas:layout-gap n) :direction (canvas:stack-direction n)
            :total (collection-total n) :offset (collection-offset n)
            :indices (collection-indices n) :on-range (%h n 'on-range)))

(defun %index-p (object)
  (typep object '(integer 0)))

(defun %increasing-indices-p (indices)
  (and (%proper-list-p indices)
       (cl:every #'%index-p indices)
       (loop for (a b) on indices always (or (null b) (< a b)))))

(defun %window-offset (rows total offset indices)
  "COLLECTION's checks of its window (reasons :total :offset :indices :window),
for it and its subclasses; returns the offset to store (NIL with INDICES)."
  (let ((count (length (%flatten rows))))
    (unless (or (null total) (%index-p total))
      (%tree-error total :total))
    (unless (or (null offset) (%index-p offset))
      (%tree-error offset :offset))
    (when indices
      (unless (and (null offset)
                   (%increasing-indices-p indices)
                   (= (length indices) count))
        (%tree-error indices :indices)))
    (let ((offset (if indices nil (or offset 0))))
      (when (and total (plusp count))
        (let ((last (if indices (car (last indices)) (+ offset count -1))))
          (unless (< last total)
            (%tree-error last :window))))
      offset)))

(defun collection (rows &key total offset indices on-range (gap :m) (direction :vertical)
                          id attrs key (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (let ((offset (%window-offset rows total offset indices)))
    (%check-handlers on-range)
    (%check-a11y a11y)
    (%extend
     (%canvas-node 'collection :children rows :gap gap :direction direction :id id
                               :attrs attrs :total total :offset offset
                               :indices (copy-list indices) :on-range on-range :key key
                               :enabled enabled :visible visible :a11y a11y)
     :tooltip tooltip :context-menu context-menu :busy busy :drag drag :on-drop on-drop)))

(defclass alternative ()
  ((node :initarg :node :initform nil :reader alternative-node)
   (when :initarg :when :initform nil :reader alternative-when)
   (name :initarg :name :initform nil :reader alternative-name)
   (body :initarg :body :initform nil :reader %alternative-body
         :documentation "WHEN as a list of literals, as written."))
  (:documentation "One alternative of a CHOOSE: a node (or NIL) and when it is eligible."))

(defclass choose ()
  ((alternatives :initarg :alternatives :initform nil :reader choose-alternatives)
   (key :initarg :key :initform nil :reader node-key))
  (:documentation "A place in a child list that one of its alternatives fills."))

(defun %view-variable-p (object)
  (and (symbolp object) (string= (symbol-name object) "?VIEW")))

(defun %bind-view (form view)
  "FORM with every symbol named ?VIEW (in any package) replaced by VIEW."
  (cond ((%view-variable-p form) view)
        ((consp form) (cons (%bind-view (car form) view) (%bind-view (cdr form) view)))
        (t form)))

(defun %when-literals (when)
  "WHEN (one literal or a list of literals) -> the list of literals, checked."
  (let ((literals (cond ((and (consp when) (symbolp (car when)) (car when)) (list when))
                        ((and (%proper-list-p when) (cl:every #'consp when)) when)
                        (t (%tree-error when :when)))))
    (let ((rule (handler-case
                    (stack-logic:parse-rule
                     `(stack-logic:rule (:eligible) :- ,@(%bind-view literals :display)))
                  (stack-logic:logic-error () (%tree-error when :when)))))
      (when (or (stack-logic:rule-unsafe-variables rule)
                (some #'stack-logic:aggregate-literal-p (stack-logic:rule-body rule)))
        (%tree-error when :when)))
    literals))

(defun alternative (node &key when name)
  (let ((node (if (stringp node) (text node) node)))
    (unless (or (null node) (and (not (typep node 'choose)) (%alternative-node-p node)))
      (%tree-error node :alternative))
    (unless (or (null name) (stack-logic:logic-constant-p name))
      (%tree-error name :alternative))
    (make-instance 'alternative :node node :when when :name name
                                :body (and when (%when-literals when)))))

(defun %alternative-node-p (object)
  "May OBJECT stand as an alternative's node? Anything that is no CHOOSE and
no ALTERNATIVE: whether it is a node is the reconciler's check, as for a child."
  (not (typep object '(or choose alternative))))

(defun choose (alternatives &key key)
  (unless (%proper-list-p alternatives)
    (%tree-error alternatives :alternative))
  (let ((named (loop for a in alternatives
                     for i from 0
                     do (unless (typep a 'alternative) (%tree-error a :alternative))
                     collect (make-instance 'alternative
                                            :node (alternative-node a)
                                            :when (alternative-when a)
                                            :body (%alternative-body a)
                                            :name (or (alternative-name a) i)))))
    (loop for (a . rest) on named
          do (when (member (alternative-name a) rest :key #'alternative-name :test #'equal)
               (%tree-error a :alternative)))
    (make-instance 'choose :alternatives named :key key)))
