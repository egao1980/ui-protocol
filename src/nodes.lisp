(in-package #:ui-protocol)

;;; Nodes (brief: "The tree").
;;;
;;; GIVEN by the contract: the classes and their slots. STUBBED: every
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
;;;   (:POLITE / :ASSERTIVE / NIL) :HIDDEN (boolean) -> else :a11y;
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
;;;                   :on-close :on-resize :on-focus :on-drop) C
;;;   menu-bar       C
;;;   menu           (:label) C
;;;   menu-item      (:label :shortcut :checked :on-click) C
;;;   menu-separator C
;;;   dialog         (:title :modal :on-close) C
;;;   alert          (:text :title :kind :buttons :on-close) C
;;;   file-chooser   (:mode :title :filters :multiple :directory :on-choose :on-cancel) C
;;;   tray           (:icon :tooltip :on-click) C
;;;   drawing-view   C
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
;;;   :min MIN :max MAX :ticks TICKS).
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
;;; (drawing-view &key key enabled visible a11y): reserved for U4.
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

;;; ---- Classes (given) ----

(defclass ui-node ()
  ((key :initarg :key :initform nil :reader node-key)
   (enabled :initarg :enabled :initform t :reader node-enabled-p)
   (visible :initarg :visible :initform t :reader node-visible-p)
   (a11y :initarg :a11y :initform nil :reader node-a11y))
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
   (on-activate :initarg :on-activate :initform nil)))
(defclass form (canvas:form ui-node on-submit-mixin) ())
(defclass text-input (canvas:text-input ui-node on-change-mixin on-submit-mixin) ())
(defclass textarea (canvas:textarea ui-node on-change-mixin on-submit-mixin) ())
(defclass number-input (canvas:number-input ui-node on-change-mixin) ())
(defclass date-input (canvas:date-input ui-node on-change-mixin) ())
(defclass checkbox (canvas:checkbox ui-node on-change-mixin) ())
(defclass select-input (canvas:select-input ui-node on-change-mixin) ())
(defclass submit-button (canvas:submit-button ui-node on-click-mixin) ())
(defclass chart (canvas:chart ui-node) ())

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
   (on-drop :initarg :on-drop :initform nil)))

(defclass menu-bar (ui-container) ())

(defclass menu (ui-container)
  ((label :initarg :label :reader menu-label)))

(defclass menu-item (ui-node on-click-mixin)
  ((label :initarg :label :reader menu-item-label)
   (shortcut :initarg :shortcut :initform nil :reader menu-item-shortcut)
   (checked :initarg :checked :initform nil :reader menu-item-checked-p)))

(defclass menu-separator (ui-node) ())

(defclass dialog (ui-container on-close-mixin)
  ((title :initarg :title :initform nil :reader dialog-title)
   (modal :initarg :modal :initform t :reader dialog-modal-p)))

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

(defclass drawing-view (ui-node) ()
  (:documentation "Reserved for U4: a GPU drawing surface, one a11y node."))

;;; ---- Protocol (stubbed) ----

(defgeneric node-props (node)
  (:documentation "NODE's props: a fresh alist in its class's fixed order (header)."))

(defgeneric node-children (node)
  (:documentation "NODE's children: NIL dropped, lists flattened, strings -> TEXT nodes."))

(defgeneric node-handler (node event)
  (:documentation "NODE's handler for the event keyword EVENT, or NIL."))

(defmethod node-props (node)
  (declare (ignore node))
  (%todo 'node-props))

(defmethod node-children (node)
  (declare (ignore node))
  (%todo 'node-children))

(defmethod node-handler (node event)
  (declare (ignore node event))
  (%todo 'node-handler))

;;; ---- Constructors (stubbed) ----

(%defstub text (string &key key (enabled t) (visible t) a11y))
(%defstub button (label &key key on-click (enabled t) (visible t) a11y))

(%defstub stack (children &key (gap :m) (direction :vertical) id attrs key
                          (enabled t) (visible t) a11y))
(%defstub grid (children &key (columns 2) (gap :m) id attrs key (enabled t) (visible t) a11y))
(%defstub card (children &key title footer id attrs key (enabled t) (visible t) a11y))
(%defstub details (summary children &key open id attrs key on-toggle
                           (enabled t) (visible t) a11y))
(%defstub fieldset (children &key legend id attrs key (enabled t) (visible t) a11y))
(%defstub tabs (tabs &key id active content attrs key on-select (enabled t) (visible t) a11y))
(%defstub code-block (text &key language id attrs key (enabled t) (visible t) a11y))
(%defstub kv-list (pairs &key id attrs key (enabled t) (visible t) a11y))
(%defstub badge (text &key (status :neutral) id attrs key (enabled t) (visible t) a11y))
(%defstub table (rows columns &key id sort page page-size caption (empty "No rows") attrs
                      key on-sort on-page on-activate (enabled t) (visible t) a11y))
(%defstub form (children &key id attrs key on-submit (enabled t) (visible t) a11y))
(%defstub text-input (name &key label value placeholder required error id attrs
                           key on-change on-submit (enabled t) (visible t) a11y))
(%defstub textarea (name &key label value rows placeholder required error id attrs
                         key on-change on-submit (enabled t) (visible t) a11y))
(%defstub number-input (name &key label value min max step required error id attrs
                             key on-change (enabled t) (visible t) a11y))
(%defstub date-input (name &key label value min max required error id attrs
                           key on-change (enabled t) (visible t) a11y))
(%defstub checkbox (name &key label checked (value "on") error id attrs
                         key on-change (enabled t) (visible t) a11y))
(%defstub select-input (name options &key label value required error id attrs
                             key on-change (enabled t) (visible t) a11y))
(%defstub submit-button (label &key name value id attrs key on-click (enabled t) (visible t) a11y))
(%defstub chart (kind &key series x-axis y-axis title description (legend :auto)
                      (width 640) (height 360) (bins 10) key (enabled t) (visible t) a11y))

(%defstub window (children &key key title width height min-width min-height (resizable t)
                           on-close on-resize on-focus on-drop (enabled t) (visible t) a11y))
(%defstub menu-bar (menus &key key (enabled t) (visible t) a11y))
(%defstub menu (label items &key key (enabled t) (visible t) a11y))
(%defstub menu-item (label &key key shortcut checked on-click (enabled t) (visible t) a11y))
(%defstub menu-separator (&key key))
(%defstub dialog (children &key key title (modal t) on-close (enabled t) (visible t) a11y))
(%defstub alert (text &key key title (kind :info) buttons on-close (enabled t) (visible t) a11y))
(%defstub file-chooser (&key key (mode :open) title filters multiple directory on-choose
                             on-cancel (enabled t) (visible t) a11y))
(%defstub tray (&key key icon tooltip menu on-click (enabled t) (visible t) a11y))
(%defstub drawing-view (&key key (enabled t) (visible t) a11y))
