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
   (a11y :initarg :a11y :initform nil :reader node-a11y)
   ;; slice UN (0.8.0), the extension props of every node (src/vocabulary.lisp)
   (tooltip :initarg :tooltip :initform nil)
   (context-menu :initarg :context-menu :initform nil)
   (busy :initarg :busy :initform nil)
   (drag :initarg :drag :initform nil)
   (on-drop :initarg :on-drop :initform nil)
   ;; the view-owned props: a plist, prop -> its initial value (:INITIAL-P)
   (initial :initarg :initial :initform nil))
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
   (on-select :initarg :on-select :initform nil)))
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

(defclass drawing-view (ui-node) ()
  (:documentation "Reserved for U4: a GPU drawing surface, one a11y node."))

;;; ---- Checks ----

(defun %tree-error (node reason)
  (error 'ui-tree-error :node node :reason reason))

;;; Slice UN (0.8.0), the contract's skeleton: what is not built yet signals
;;; UN-PENDING, a plain ERROR and none of the conditions of conditions.lisp,
;;; so that no test of a refusal passes by accident. The solver replaces
;;; every call of %UN-PENDING and %UN-KEYS and then deletes the three forms.

(define-condition un-pending (error)
  ((what :initarg :what :reader un-pending-what))
  (:report (lambda (condition stream)
             (format stream "ui-protocol 0.8.0 (slice UN) is not built yet: ~S"
                     (un-pending-what condition)))))

(defun %un-pending (what)
  (error 'un-pending :what what))

(defun %un-keys (constructor &rest values)
  "A constructor of 0.7.0 was given one of the arguments slice UN adds."
  (when (some #'identity values)
    (%un-pending constructor)))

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
  "Make a CLASS instance (a canvas subclass) and run canvas's own checks."
  (canvas:validate-component (apply #'make-instance class initargs)))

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
    (:focus . on-focus) (:drop . on-drop) (:range . on-range))
  "Event keyword -> the handler slot it uses (protocol data, src/nodes.lisp header).")

(defun %slot-or-nil (node slot)
  (and (typep node 'standard-object)
       (slot-exists-p node slot)
       (slot-boundp node slot)
       (slot-value node slot)))

(defmethod node-handler (node event)
  (let ((slot (cdr (assoc event +event-slots+))))
    (and slot (%slot-or-nil node slot))))

;;; ---- Props ----

(defun %tail (node)
  (if (typep node 'ui-node)
      (list (cons :enabled (node-enabled-p node))
            (cons :visible (node-visible-p node))
            (cons :a11y (node-a11y node)))
      (list (cons :enabled t) (cons :visible t) (cons :a11y nil))))

(defun %props (node &rest plist)
  "A fresh alist of PLIST's pairs, in order, then NODE's common tail."
  (nconc (loop for (key value) on plist by #'cddr collect (cons key value))
         (%tail node)))

(defun %h (node slot) (%slot-or-nil node slot))

(defun %input-error (node)
  (let ((e (canvas:input-error node)))
    (and e (canvas:coercion-error-text e))))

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
  (list :label (canvas:axis-label axis) :scale (canvas:axis-scale axis)
        :min (canvas:axis-min axis) :max (canvas:axis-max axis) :ticks (canvas:axis-ticks axis)))

(defmethod node-props ((n canvas:chart))
  (%props n :kind (canvas:chart-kind n) :title (canvas:chart-title n)
            :description (canvas:chart-description n) :legend (canvas:chart-legend n)
            :width (canvas:chart-width n) :height (canvas:chart-height n)
            :bins (canvas:chart-bins n)
            :series (loop for s in (canvas:chart-series n)
                          collect (list :name (canvas:series-name s)
                                        :points (coerce (canvas:series-points s) 'list)
                                        :color (canvas:series-color s)
                                        :labels (and (canvas:series-labels s)
                                                     (coerce (canvas:series-labels s) 'list))))
            :x-axis (%axis-plist (canvas:chart-x-axis n))
            :y-axis (%axis-plist (canvas:chart-y-axis n))))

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
  (%un-keys 'text tooltip context-menu busy drag on-drop)
  (unless (stringp string) (%tree-error string :label))
  (%check-a11y a11y)
  (make-instance 'text :string string :key key :enabled enabled :visible visible :a11y a11y))

(defun button (label &key key on-click (enabled t) (visible t) a11y
                       tooltip context-menu busy drag on-drop)
  (%un-keys 'button tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-click)
  (%check-a11y a11y)
  (make-instance 'button :label label :key key :on-click on-click
                         :enabled enabled :visible visible :a11y a11y))

(defun stack (children &key (gap :m) (direction :vertical) id attrs key
                         (enabled t) (visible t) a11y
                         tooltip context-menu busy drag on-drop)
  (%un-keys 'stack tooltip context-menu busy drag on-drop)
  (%check-a11y a11y)
  (%canvas-node 'stack :children children :gap gap :direction direction :id id :attrs attrs
                       :key key :enabled enabled :visible visible :a11y a11y))

(defun grid (children &key (columns 2) (gap :m) id attrs key (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%un-keys 'grid tooltip context-menu busy drag on-drop)
  (%check-a11y a11y)
  (%canvas-node 'grid :children children :columns columns :gap gap :id id :attrs attrs
                      :key key :enabled enabled :visible visible :a11y a11y))

(defun card (children &key title footer id attrs key (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%un-keys 'card tooltip context-menu busy drag on-drop)
  (%check-label title)
  (%check-label footer)
  (%check-a11y a11y)
  (%canvas-node 'card :children children :title title :footer footer :id id :attrs attrs
                      :key key :enabled enabled :visible visible :a11y a11y))

(defun details (summary children &key open (initial-open nil initial-open-p) id attrs key on-toggle
                                   (enabled t) (visible t) a11y
                                   tooltip context-menu busy drag on-drop)
  (%un-keys 'details initial-open initial-open-p tooltip context-menu busy drag on-drop)
  (%check-label summary)
  (%check-handlers on-toggle)
  (%check-a11y a11y)
  (%canvas-node 'details :summary summary :children children :open open :id id :attrs attrs
                         :key key :on-toggle on-toggle :enabled enabled :visible visible
                         :a11y a11y))

(defun fieldset (children &key legend id attrs key (enabled t) (visible t) a11y
                            tooltip context-menu busy drag on-drop)
  (%un-keys 'fieldset tooltip context-menu busy drag on-drop)
  (%check-label legend)
  (%check-a11y a11y)
  (%canvas-node 'fieldset :children children :legend legend :id id :attrs attrs
                          :key key :enabled enabled :visible visible :a11y a11y))

(defun tabs (tabs &key id active (initial-active nil initial-active-p) content attrs key on-select
                    (enabled t) (visible t) a11y
                    tooltip context-menu busy drag on-drop)
  (%un-keys 'tabs initial-active initial-active-p tooltip context-menu busy drag on-drop)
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
    (if id node (reinitialize-instance node :id nil))))

(defun code-block (text &key language id attrs key (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%un-keys 'code-block tooltip context-menu busy drag on-drop)
  (check-type text string)
  (%check-a11y a11y)
  (%canvas-node 'code-block :text text :language language :id id :attrs attrs
                            :key key :enabled enabled :visible visible :a11y a11y))

(defun kv-list (pairs &key id attrs key (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%un-keys 'kv-list tooltip context-menu busy drag on-drop)
  (check-type pairs list)
  (%check-a11y a11y)
  (%canvas-node 'kv-list :pairs pairs :id id :attrs attrs
                         :key key :enabled enabled :visible visible :a11y a11y))

(defun badge (text &key (status :neutral) id attrs key (enabled t) (visible t) a11y
                     tooltip context-menu busy drag on-drop)
  (%un-keys 'badge tooltip context-menu busy drag on-drop)
  (%check-a11y a11y)
  (%canvas-node 'badge :text text :status status :id id :attrs attrs
                       :key key :enabled enabled :visible visible :a11y a11y))

(defun table (rows columns &key id sort page page-size caption (empty "No rows") attrs
                             key on-sort on-page on-activate
                             (selection-mode :none) selected (initial-selected nil initial-selected-p) on-select
                             (enabled t) (visible t) a11y
                             tooltip context-menu busy drag on-drop)
  (%un-keys 'table (not (eq selection-mode :none)) selected initial-selected initial-selected-p
            on-select tooltip context-menu busy drag on-drop)
  (check-type rows sequence)
  (check-type columns list)
  (%check-label caption)
  (dolist (c columns)
    (when (typep c 'canvas:table-column)
      (%check-label (canvas:column-header c))))
  (%check-handlers on-sort on-page on-activate)
  (%check-a11y a11y)
  (%canvas-node 'table :rows rows :columns columns :id id :sort sort :page page
                       :page-size page-size :caption caption :empty empty :attrs attrs
                       :key key :on-sort on-sort :on-page on-page :on-activate on-activate
                       :enabled enabled :visible visible :a11y a11y))

(defun form (children &key id attrs key on-submit (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%un-keys 'form tooltip context-menu busy drag on-drop)
  (%check-handlers on-submit)
  (%check-a11y a11y)
  (%canvas-node 'form :children children :id id :attrs attrs :key key :on-submit on-submit
                      :enabled enabled :visible visible :a11y a11y))

(defun text-input (name &key label value (initial-value nil initial-value-p) placeholder required
                          read-only description error id attrs
                          key on-change on-submit (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%un-keys 'text-input initial-value initial-value-p read-only description
            tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change on-submit)
  (%check-a11y a11y)
  (%canvas-node 'text-input :name name :label label :value value :placeholder placeholder
                            :required required :error error :id id :attrs attrs
                            :key key :on-change on-change :on-submit on-submit
                            :enabled enabled :visible visible :a11y a11y))

(defun textarea (name &key label value (initial-value nil initial-value-p) rows placeholder required
                        read-only description error id attrs
                        key on-change on-submit (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%un-keys 'textarea initial-value initial-value-p read-only description
            tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change on-submit)
  (%check-a11y a11y)
  (%canvas-node 'textarea :name name :label label :value value :rows rows
                          :placeholder placeholder :required required :error error
                          :id id :attrs attrs :key key :on-change on-change
                          :on-submit on-submit :enabled enabled :visible visible :a11y a11y))

(defun number-input (name &key label value (initial-value nil initial-value-p) min max step required
                            read-only description error id attrs
                            key on-change (enabled t) (visible t) a11y
                            tooltip context-menu busy drag on-drop)
  (%un-keys 'number-input initial-value initial-value-p read-only description
            tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%canvas-node 'number-input :name name :label label :value value :min min :max max
                              :step step :required required :error error :id id
                              :attrs attrs :key key :on-change on-change
                              :enabled enabled :visible visible :a11y a11y))

(defun date-input (name &key label value (initial-value nil initial-value-p) min max required
                          read-only description error id attrs
                          key on-change (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%un-keys 'date-input initial-value initial-value-p read-only description
            tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%canvas-node 'date-input :name name :label label :value value :min min :max max
                            :required required :error error :id id :attrs attrs
                            :key key :on-change on-change
                            :enabled enabled :visible visible :a11y a11y))

(defun checkbox (name &key label checked (initial-checked nil initial-checked-p) (value "on")
                        read-only description error id attrs
                        key on-change (enabled t) (visible t) a11y
                        tooltip context-menu busy drag on-drop)
  (%un-keys 'checkbox initial-checked initial-checked-p read-only description
            tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%canvas-node 'checkbox :name name :label label :checked checked :value value
                          :error error :id id :attrs attrs :key key :on-change on-change
                          :enabled enabled :visible visible :a11y a11y))

(defun select-input (name options &key label value (initial-value nil initial-value-p) required
                                    read-only description error id attrs
                                    key on-change (enabled t) (visible t) a11y
                                    tooltip context-menu busy drag on-drop)
  (%un-keys 'select-input initial-value initial-value-p read-only description
            tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-change)
  (%check-a11y a11y)
  (%canvas-node 'select-input :name name :options options :label label :value value
                              :required required :error error :id id :attrs attrs
                              :key key :on-change on-change
                              :enabled enabled :visible visible :a11y a11y))

(defun submit-button (label &key name value id attrs key on-click (enabled t) (visible t) a11y
                              tooltip context-menu busy drag on-drop)
  (%un-keys 'submit-button tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-click)
  (%check-a11y a11y)
  (%canvas-node 'submit-button :label label :name name :value value :id id :attrs attrs
                               :key key :on-click on-click
                               :enabled enabled :visible visible :a11y a11y))

(defun chart (kind &key series x-axis y-axis title description (legend :auto)
                     (width 640) (height 360) (bins 10) key (enabled t) (visible t) a11y
                     tooltip context-menu busy drag on-drop)
  (%un-keys 'chart tooltip context-menu busy drag on-drop)
  (%check-label title)
  (%check-label description)
  (%check-a11y a11y)
  (canvas:validate-chart
   (make-instance 'chart :kind kind :series series
                         :x-axis (or x-axis (canvas:make-axis))
                         :y-axis (or y-axis (canvas:make-axis))
                         :title title :description description :legend legend
                         :width width :height height :bins bins
                         :key key :enabled enabled :visible visible :a11y a11y)))

(defun %check-size (value)
  (unless (or (null value) (typep value '(integer 1)))
    (%tree-error value :size)))

(defun window (children &key key title width height min-width min-height (resizable t)
                          on-close on-resize on-focus on-drop (enabled t) (visible t) a11y
                          tooltip context-menu busy drag)
  (%un-keys 'window tooltip context-menu busy drag)
  (%check-label title)
  (mapc #'%check-size (list width height min-width min-height))
  (%check-handlers on-close on-resize on-focus on-drop)
  (%check-a11y a11y)
  (make-instance 'window :children children :key key :title title :width width :height height
                         :min-width min-width :min-height min-height :resizable resizable
                         :on-close on-close :on-resize on-resize :on-focus on-focus
                         :on-drop on-drop :enabled enabled :visible visible :a11y a11y))

(defun menu-bar (menus &key key (enabled t) (visible t) a11y
                         tooltip context-menu busy drag on-drop)
  (%un-keys 'menu-bar tooltip context-menu busy drag on-drop)
  (dolist (m (%flatten menus))
    (unless (typep m 'menu) (%tree-error m :menu)))
  (%check-a11y a11y)
  (make-instance 'menu-bar :children menus :key key :enabled enabled :visible visible
                           :a11y a11y))

(defun menu (label items &key key on-open (enabled t) (visible t) a11y
                           tooltip context-menu busy drag on-drop)
  (%un-keys 'menu on-open tooltip context-menu busy drag on-drop)
  (%check-label label)
  (dolist (i (%flatten items))
    (unless (typep i '(or menu-item menu-separator menu)) (%tree-error i :menu)))
  (%check-a11y a11y)
  (make-instance 'menu :label label :children items :key key :enabled enabled
                       :visible visible :a11y a11y))

(defun menu-item (label &key key shortcut checked (kind :normal) on-click
                          (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%un-keys 'menu-item (not (eq kind :normal)) tooltip context-menu busy drag on-drop)
  (%check-label label)
  (%check-handlers on-click)
  (%check-a11y a11y)
  (make-instance 'menu-item :label label :key key
                            :shortcut (and shortcut (canvas:key-chord shortcut))
                            :checked checked :on-click on-click
                            :enabled enabled :visible visible :a11y a11y))

(defun menu-separator (&key key)
  (make-instance 'menu-separator :key key))

(defun dialog (children &key key title (modal t) (dismiss :request) on-close
                          (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%un-keys 'dialog (not (eq dismiss :request)) tooltip context-menu busy drag on-drop)
  (%check-label title)
  (%check-handlers on-close)
  (%check-a11y a11y)
  (make-instance 'dialog :children children :key key :title title :modal modal
                         :on-close on-close :enabled enabled :visible visible :a11y a11y))

(defparameter +alert-kinds+ '(:info :warning :error :question))

(defun alert (text &key key title (kind :info) buttons on-close (enabled t) (visible t) a11y
                     tooltip context-menu busy drag on-drop)
  (%un-keys 'alert tooltip context-menu busy drag on-drop)
  (unless (stringp text) (%tree-error text :label))
  (%check-label title)
  (unless (member kind +alert-kinds+) (%tree-error kind :kind))
  (unless (and (%proper-list-p buttons)
               (cl:every (lambda (b) (and (consp b) (stringp (car b)))) buttons))
    (%tree-error buttons :buttons))
  (dolist (b buttons) (%check-handler (cdr b)))
  (%check-handlers on-close)
  (%check-a11y a11y)
  (make-instance 'alert :text text :key key :title title :kind kind :buttons buttons
                        :on-close on-close :enabled enabled :visible visible :a11y a11y))

(defparameter +file-chooser-modes+ '(:open :save :directory))

(defun file-chooser (&key key (mode :open) title filters multiple directory on-choose
                       on-cancel (enabled t) (visible t) a11y
                       tooltip context-menu busy drag on-drop)
  (%un-keys 'file-chooser tooltip context-menu busy drag on-drop)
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
  (make-instance 'file-chooser :key key :mode mode :title title :filters filters
                               :multiple multiple
                               :directory (if (pathnamep directory) (namestring directory) directory)
                               :on-choose on-choose :on-cancel on-cancel
                               :enabled enabled :visible visible :a11y a11y))

(defun tray (&key key icon tooltip menu on-click (enabled t) (visible t) a11y
               context-menu busy drag on-drop)
  (%un-keys 'tray context-menu busy drag on-drop)
  (unless (or (null icon) (stringp icon)) (%tree-error icon :icon))
  (%check-label tooltip)
  (unless (or (null menu) (typep menu 'menu)) (%tree-error menu :menu))
  (%check-handlers on-click)
  (%check-a11y a11y)
  (make-instance 'tray :key key :icon icon :tooltip tooltip :children (and menu (list menu))
                       :on-click on-click :enabled enabled :visible visible :a11y a11y))

(defun drawing-view (&key key (enabled t) (visible t) a11y
                       tooltip context-menu busy drag on-drop)
  (%un-keys 'drawing-view tooltip context-menu busy drag on-drop)
  (%check-a11y a11y)
  (make-instance 'drawing-view :key key :enabled enabled :visible visible :a11y a11y))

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

(defun collection (rows &key total offset indices on-range (gap :m) (direction :vertical)
                          id attrs key (enabled t) (visible t) a11y
                          tooltip context-menu busy drag on-drop)
  (%un-keys 'collection tooltip context-menu busy drag on-drop)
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
      (%check-handlers on-range)
      (%check-a11y a11y)
      (%canvas-node 'collection :children rows :gap gap :direction direction :id id
                                :attrs attrs :total total :offset offset
                                :indices (copy-list indices) :on-range on-range :key key
                                :enabled enabled :visible visible :a11y a11y))))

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
