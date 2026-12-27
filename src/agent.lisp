(in-package #:ui-protocol)

;;; Agent access (slice UA; brief: "Agent access").
;;;
;;; An agent reads the mounted tree of a running program as plain data and
;;; drives it by key path, on any backend, under a policy. Everything here is
;;; built on the mirror (src/reconcile.lisp), UI-DISPATCH and the run engine
;;; (src/run.lisp: tickets, commit reports, the watch hub, the registry).
;;;
;;; Threads: every public function is safe from any thread. What reads or
;;; changes the mirror runs on the run's UI thread through UI-CALL with :WAIT T
;;; (at once when the caller is the UI thread) and returns facts as data; every
;;; condition is signalled, the policy is evaluated and the log is written in
;;; the calling thread, so the caller's handlers, restarts and bindings
;;; (*UI-AGENT*, log-protocol's) apply.
;;;
;;; Run designator (the :RUN argument): a UI-RUN, or the name of a live run
;;; (none: UI-ERROR). Default: *UI* when it is a run, else the only live run,
;;; else UI-ERROR.
;;;
;;; (node-role node) (node-name node) (node-actions node): the node as written.
;;; (ui-tree &key run root depth) -> the agent nodes of the roots, or the agent
;;;   node at ROOT. An agent node is a plist, keys in this order: :role, :name
;;;   (when there is one), :class, :path, the state, :actions (always),
;;;   :children or (when DEPTH cut them off) :child-count.
;;; (ui-tree-text tree) -> the outline, one line per node.
;;; (ui-find &key run role name class within) -> key paths, in tree order.
;;; (ui-act key-path action &key value run) -> (:ops N :changed (...) :closed
;;;   (...)), the commit of the action. Steps: actionable? (UI-NOT-ACTIONABLE:
;;;   :missing, :hidden, :disabled, :no-handler), allowed? (the policy; :denied),
;;;   the log, BACKEND-PERFORM, the batch. Restarts: SKIP-ACTION (-> NIL),
;;;   USE-VALUE (another key path, from the first step).
;;; (ui-wait-for spec &key run (timeout 10)) -> the matching key paths, or
;;;   UI-WAIT-TIMEOUT. On the UI thread it drives the run and lets time pass
;;;   with BACKEND-WAIT; elsewhere it checks after each commit, in real time.
;;; (ui-watch function &key run) -> token; (ui-unwatch token) -> true when the
;;;   watch was active. FUNCTION gets each commit plist that has ops, off the UI
;;;   thread, in commit order.
;;; (ui-runs) (find-ui-run name) (ui-run-name run) (ui-run-agent-access run).
;;; (agent-access-policy level) (ui-path-string key-path).
;;; (ui-capture key-path &key run) -> what BACKEND-CAPTURE returns.
;;;
;;; Access: one STACK-POLICY:EVALUATE-POLICY call per check. Action "read" or
;;; the action's name in lower case; resource the key path as a string (none
;;; for a read without a root); context (run "<name>") and, when a node is
;;; mounted there, (role <role>). :PERMIT goes on; :ASK signals
;;; UI-ACTION-NEEDS-APPROVAL (restarts APPROVE, DENY; unhandled: refused);
;;; anything else refuses: UI-NOT-ACTIONABLE with reason :denied.

;;; ---- Slice UL (0.6.0), all additions ----
;;; A node keyed with a run key: its agent node carries :run-key NAME right
;;; after :path; UI-PATH-STRING and UI-TREE-TEXT print the key as @name.
;;; (ui-run-key-path name &key run) -> its key path, or NIL.
;;; A COLLECTION has the role :list and the state :total N (when known),
;;; then :offset N or :indices (…); each row carries :index N after :path
;;; (after :run-key). UI-TREE-TEXT: a rows note after the collection's key
;;; path (rows 40-44 of 100; rows 3, 40-41; no rows), #INDEX after a row's.
;;; (ui-row collection-path index &key run) -> (values key-path total).
;;; The action :range, after :activate in the fixed order, for a collection
;;; with :ON-RANGE: (ui-act path :range :value (offset count)).
;;; UI-ACT and a rooted UI-TREE on a path that is not mounted, when the
;;; deepest mounted node on it is a collection that does not hold all its
;;; items: UI-NOT-ACTIONABLE with the reason :outside-window, and
;;; UI-ERROR-COLLECTION the collection's key path.
;;; The log (ui-protocol#32): UI-ACT writes one record per call that passed
;;; its own checks, by what became of the action: "ui-act" at info when it
;;; was performed; "ui-act refused" at warn with :reason when the policy or
;;; the event rules refused it (:denied, :stale, :invalid).
;;; (ui-choices &key run) is in src/choose.lisp.

;;; Slice UD (0.4.0), all additions: the 0.3.0 plists keep their keys.
;;; - (ui-tree ...) -> (values tree commit): the commit the tree shows, read in
;;;   the same UI-thread call as the tree.
;;; - (ui-act ...) -> (values plist commit): the run's commit number after the
;;;   action (that of the report; the current one when nothing was queued).
;;; - (ui-watch function &key run commit): COMMIT true makes each plist of
;;;   this watch end with :COMMIT N; without it the plist is 0.3.0's.
;;; - UI-WAIT-FOR on the UI thread handles everything that is due at the
;;;   deadline (messages queued, timers due at that very time) and checks
;;;   again before it signals UI-WAIT-TIMEOUT. Off the UI thread it is woken
;;;   after each render and reads the tree itself: a waiter does not make the
;;;   run compute a commit report (ui-protocol#14).
;;;
;;; Slice UR (0.5.0), all additions:
;;; - (ui-act key-path action &key value run commit saw): with :COMMIT (the
;;;   commit the agent's read showed) or :SAW (the value it read), the action
;;;   is judged by the run's event rules before it is performed, as the event
;;;   it dispatches: from the view :AGENT, by the principal (:agent
;;;   *UI-AGENT*), whose default stale rule is :if-unchanged (src/rules.lisp
;;;   header). Judged and performed in one UI-thread call. Without either,
;;;   UI-ACT is 0.4.0's. :FOCUS dispatches no event and is not judged.
;;;   Refused :stale: UI-STALE-CHANGE (a UI-NOT-ACTIONABLE; readers
;;;   UI-STALE-CHANGE-TEXT, -CURRENT, -COMMIT), with the restarts
;;;     USE-CURRENT  do nothing; UI-ACT returns an empty report
;;;     REBASE       judge again with the stale rule :rebase (the update
;;;                  decides)
;;;     FORCE        perform as :last-wins, when the access policy permits the
;;;                  action "force" on the node (else :denied)
;;;   beside SKIP-ACTION and USE-VALUE. REBASE and FORCE are offered once.
;;;   Refused for another reason: UI-NOT-ACTIONABLE with that reason.
;;; - (ui-changes-since commit &key run) any thread, a read ("read" on the
;;;   run) -> (values changes current complete-p): what changed after COMMIT,
;;;   oldest first, one plist per change: (:commit N :change KIND :path
;;;   KEY-PATH [:prop PROP] :by PRINCIPALS :views VIEW-IDS). KIND: :set (a
;;;   prop), :created and :removed (a subtree, by its root; a removed node has
;;;   the key path it had), :echo (a value a display reported; numbered as
;;;   the commit being made). Moves are not reported. COMPLETE-P is NIL, and
;;;   the list empty, when the run no longer keeps every commit after COMMIT:
;;;   read the tree again.

;;; Slice UT (0.9.0), all additions:
;;; - (ui-check-access run action &key resource context) any thread: the
;;;   access check itself, for a tool that lets an agent do something to a run
;;;   beside UI-ACT (ui-protocol/debugger: attaching is "read", a restart is
;;;   "restart"). A read with no root asks through it.
;;; - (ui-act-log &key run) any thread, a read -> the last :ACT-HISTORY records
;;;   of the log above as data, oldest first: (:agent :action :path :payload
;;;   :outcome), then :commit for :performed (left out when the batch did not
;;;   return) or :reason for :refused. (ui-run-act-history run).
;;; - (ui-tree-text tree &key depth): the levels below the nodes given that
;;;   get a line; NIL, all of them.

;;; 0.10.0 (ui-protocol#47, #33): (ui-node-props key-path &key run) -> the
;;; current props of one node, a plist, with T for a handler and :REDACTED for
;;; what a :SECRET node holds. A capture (UI-CAPTURE) is what :CAPTURE names in
;;; the backend's capabilities: an image, or rows of text.
;;;
;;; Secrets (ui-protocol#56): the value of a node marked :A11Y (:SECRET T) goes
;;; to the program and to a display, nowhere else. The mark is :REDACTED in
;;; every read of this file, the act log, the log and the conditions of UI-ACT.
;;; - The program gets it in messages and in its model; a view-owned value with
;;;   UI-RESTORATION, on the UI thread.
;;; - A UI-UPDATE-ERROR on a message that carries one has :REDACTED in
;;;   UI-ERROR-UI-MESSAGE, and its report names the cause by type. The cause
;;;   itself (UI-ERROR-CAUSE) is the program's condition, untouched.
;;; - Ops, frames and restoration records are for displays and hold the value.
;;; - A call of UI-ACT on a key path with no node: the run cannot know that it is
;;;   a secret, so the condition's payload is the caller's value.

;;; ---- Roles ----

(defgeneric node-role (node)
  (:documentation "The role of NODE (a UI-NODE, a plain canvas component, a
plain chart, a raw html node) as a keyword, ARIA names. Anything without a
role of its own is a :GROUP.")
  (:method (node)
    (declare (ignore node))
    :group))

(defmethod node-role ((node collection))
  ;; slice UL: a window on a list
  :list)

(macrolet ((define-roles (&rest table)
             `(progn
                ,@(loop for (role . classes) in table
                        append (loop for class in classes
                                     collect `(defmethod node-role ((node ,class))
                                                ,role))))))
  (define-roles
      (:window window)
      (:dialog dialog file-chooser popover)
    (:alert alert)
    (:button tray button canvas:submit-button)
    (:menubar menu-bar)
    (:menu menu)
    (:separator menu-separator canvas:separator)
    (:textbox canvas:text-input canvas:textarea canvas:date-input)
    (:spinbutton canvas:number-input)
    (:checkbox canvas:checkbox)
    (:combobox canvas:select-input combobox)
    (:tablist canvas:tabs)
    (:table canvas:table)
    (:form canvas:form)
    (:list canvas:kv-list canvas:item-list)
    (:status canvas:badge canvas:status-bar)
    (:code canvas:code-block)
    (:text text)
    (:image canvas:chart drawing-view canvas:image canvas:icon)
    ;; slice UN
    (:heading canvas:heading)
    (:progressbar canvas:progress)
    (:link canvas:link)
    (:toolbar canvas:toolbar)
    (:slider canvas:slider)
    (:switch canvas:switch)
    (:radiogroup canvas:radio-group)
    (:option option)
    (:listbox listbox)
    (:tree tree)
    (:treeitem tree-item)))

(defparameter +menu-item-roles+
  '((:radio . :menuitemradio) (:check . :menuitemcheckbox))
  "Slice UN: a menu-item's :KIND -> its role; :menuitem for the rest.")

(defmethod node-role ((node menu-item))
  (or (cdr (assoc (%ext-prop node :kind) +menu-item-roles+))
      :menuitem))

;;; ---- Names ----

(defun %label (node)
  "The LABEL slot of one of slice UN's own classes."
  (slot-value node 'label))

(defun %written-a11y (node)
  (and (typep node 'ui-node) (node-a11y node)))

(defgeneric node-name (node)
  (:documentation "The accessible name of NODE, a non-empty string, or NIL: its
:A11Y :LABEL, else what its class shows as a name (label, title, summary,
legend, caption, alt, text), else (slice UN) its :TOOLTIP when that is a
string. A node marked :A11Y (:SECRET T) has its public words only (0.13.0): the
:LABEL, else a field's caption, else NIL.")
  (:method (node)
    (declare (ignore node))
    nil)
  (:method :around (node)
    (if (getf (%written-a11y node) :secret)
        (%public-name :own node)
        (or (%non-empty (getf (%written-a11y node) :label))
            (%non-empty (call-next-method))
            (let ((tooltip (%ext-prop node :tooltip)))
              (and (stringp tooltip) (%non-empty tooltip)))))))

(macrolet ((define-names (&rest table)
             `(progn
                ,@(loop for (reader . classes) in table
                        append (loop for class in classes
                                     collect `(defmethod node-name ((node ,class))
                                                (,reader node)))))))
  (define-names
      (button-label button)
      (canvas:submit-label canvas:submit-button)
    (menu-label menu)
    (menu-item-label menu-item)
    (canvas:input-label canvas:input-component)
    (window-title window)
    (dialog-title dialog)
    (file-chooser-title file-chooser)
    (canvas:card-title canvas:card)
    (canvas:chart-title canvas:chart)
    (canvas:details-summary canvas:details)
    (canvas:fieldset-legend canvas:fieldset)
    (canvas:table-caption canvas:table)
    (tray-tooltip tray)
    (text-string text)
    (canvas:badge-text canvas:badge)
    ;; slice UN
    (canvas:heading-text canvas:heading)
    (canvas:progress-label canvas:progress)
    (canvas:image-alt canvas:image)
    (canvas:icon-label canvas:icon)
    (canvas:link-label canvas:link)
    (canvas:toolbar-label canvas:toolbar)
    (canvas:scroll-label canvas:scroll)
    (%label option listbox tree tree-item combobox)))

(defmethod node-name ((node canvas:radio-group))
  ;; its legend is what it shows as a name
  (or (%non-empty (canvas:radio-group-legend node))
      (canvas:input-label node)))

(defmethod node-name ((node alert))
  (or (%non-empty (alert-title node)) (alert-text node)))

;;; ---- Actions ----

(defparameter +agent-actions+
  '(:click :change :toggle :select :sort :page :activate :range :search :drop :menu
    :submit :choose :cancel :dismiss :close :focus)
  "The agent actions, in the order NODE-ACTIONS lists them (slice UN: :search,
:drop, :menu).")

(defparameter +valued-actions+
  '(:change :toggle :select :sort :page :activate :search :choose :dismiss :insert-text)
  "The actions whose payload is (VALUE).")

(defparameter +listed-actions+ '(:range :select-text)
  "The actions whose VALUE, two numbers in a list, is the payload.")

(defgeneric %focusable-p (node)
  (:documentation "Does NODE take the keyboard focus (the :FOCUS action)?")
  (:method (node)
    (declare (ignore node))
    nil))

(macrolet ((define-focusable (&rest classes)
             `(progn
                ,@(loop for class in classes
                        collect `(defmethod %focusable-p ((node ,class)) t)))))
  (define-focusable button canvas:submit-button canvas:text-input canvas:textarea
    canvas:number-input canvas:date-input canvas:checkbox canvas:select-input))

(defmethod %focusable-p ((node drawing-view))
  (and (node-handler node :key) t))

(defun %takes-event-p (node event)
  "Does NODE take EVENT by its handler, or because the prop it reports is view-owned?"
  (or (node-handler node event) (%owned-prop node event)))

(defun %actions (node sole-window &optional menu)
  "The actions NODE's handlers and class give, whatever its enabled, visible and
hidden state. SOLE-WINDOW: closing NODE quits the run, so it takes :CLOSE.
MENU: its :CONTEXT-MENU names a mounted menu, so it takes :MENU. Slice UN: the
action of a view-owned prop is offered without a handler; a window's :on-drop
is the platform's file drop and no action. A :READ-ONLY node takes no action that
reports a new value of a prop (ui-protocol#91): a person cannot change it either."
  (loop with read-only = (%ext-prop node :read-only)
        for action in +agent-actions+
        when (case action
               (:dismiss (and (typep node 'alert) (some #'cdr (alert-buttons node))))
               (:focus (%focusable-p node))
               (:close (or (node-handler node :close) sole-window))
               (:menu menu)
               (:drop (and (not (typep node 'window)) (node-handler node :drop)))
               (t (and (%takes-event-p node action)
                       (not (and read-only (%reported-prop node action))))))
          collect action))

(defgeneric node-actions (node)
  (:documentation "A fresh list of the agent actions NODE takes as written, in
the order of +AGENT-ACTIONS+. NIL for a node that is disabled, invisible or
hidden from agents (:A11Y :HIDDEN).")
  (:method (node)
    (let ((ui (typep node 'ui-node)))
      (and (or (not ui) (and (node-enabled-p node) (node-visible-p node)))
           (not (getf (%written-a11y node) :hidden))
           (%actions node nil)))))

;;; ---- The mounted tree, as agents see it ----

(defun %mnode-on-p (mirror mnode)
  (and (%mnode-flag mirror mnode :enabled) (%mnode-flag mirror mnode :visible)))

(defun %locate (mirror key-path)
  "-> (values mnode ancestors): the node mounted at KEY-PATH and the nodes above
it, root first; NIL when nothing is mounted there."
  (when (and mirror key-path)
    (let ((nodes (mirror-roots mirror))
          (chain '()))
      (dolist (key key-path)
        (let ((mnode (find key nodes :key #'mnode-key :test #'equal)))
          (unless mnode
            (return-from %locate nil))
          (push mnode chain)
          (setf nodes (mnode-children mnode))))
      (values (first chain) (reverse (rest chain))))))

(defun %concealed-p (mnode ancestors)
  "Is MNODE out of the agent tree: :A11Y :HIDDEN (self or ancestor), or below a
:MERGE node?"
  (or (getf (%mnode-a11y mnode) :hidden)
      (some (lambda (ancestor)
              (let ((a11y (%mnode-a11y ancestor)))
                (or (getf a11y :hidden) (getf a11y :merge))))
            ancestors)))

(defun %agent-children (mnode)
  (remove-if (lambda (child) (getf (%mnode-a11y child) :hidden))
             (mnode-children mnode)))

(defun %context-menu (mirror mnode)
  "Slice UN: the mounted MENU that MNODE's :CONTEXT-MENU names, a direct child
of MNODE's window whose key it is, or NIL."
  (let ((key (cdr (assoc :context-menu (mnode-props mnode)))))
    (and key
         (let ((root (loop for m = mnode then (%mirror-node mirror (mnode-parent m))
                           while m
                           when (eql 0 (mnode-parent m)) return m)))
           (and root
                (find-if (lambda (m)
                           (and (typep (mnode-node m) 'menu) (equal key (mnode-key m))))
                         (mnode-children root)))))))

(defun %text-selection (run mnode)
  "UI thread, 0.17.0: BACKEND-TEXT-SELECTION of MNODE -> (values text anchor caret),
or NIL: no text field, or a backend that does not say."
  (let ((backend (ui-run-backend run)))
    (and (typep (mnode-node mnode) '(or canvas:text-input canvas:textarea))
         (getf (backend-capabilities backend) :text-selection)
         (backend-text-selection backend (mnode-handle mnode)))))

(defun %text-actions (run mirror mnode actions)
  "What MNODE, which takes ACTIONS, takes of :SELECT-TEXT and :INSERT-TEXT. An insert
is a change of a field a user can edit. A secret field takes no :SELECT-TEXT:
whether a place is in the text would tell how long it is."
  (when (%text-selection run mnode)
    (append (and (not (%secrecy mirror mnode))
                 (list :select-text))
            (and (member :change actions)
                 (list :insert-text)))))

(defun %actions-now (run mirror mnode off)
  "MNODE's actions right now. OFF: an ancestor is disabled or invisible."
  (let ((node (mnode-node mnode)))
    (and (not off)
         (%mnode-on-p mirror mnode)
         (not (getf (%mnode-a11y mnode) :hidden))
         (let ((actions (%actions node
                                  (and (typep node 'window) (%only-window-root-p mirror mnode))
                                  (and (%context-menu mirror mnode) t))))
           (append actions (%text-actions run mirror mnode actions))))))

(defun %merged-names (mirror mnode mark)
  "The names of the agent nodes below MNODE, in tree order. A secret one with no
public name is MARK, once for all that is below it."
  (labels ((names (parent hidden)
             (loop for child in (%agent-children parent)
                   for secrecy = (%secrecy mirror child)
                   for merged = (getf (%mnode-a11y child) :merge)
                   for name = (%told-name secrecy (mnode-node child))
                   append (cond ((stringp name) (list name))
                                (name (and (not hidden) (list mark)))
                                (merged (names child hidden)))
                   unless merged
                     append (names child (or hidden (and secrecy t))))))
    (names mnode nil)))

(defun %agent-name (mirror mnode secrecy &optional (mark "<redacted>"))
  "The name of MNODE for an agent, or for UI-NODE-NAME (src/engine.lisp)."
  (or (%told-name secrecy (mnode-node mnode))
      (and (getf (%mnode-a11y mnode) :merge)
           (let ((names (%merged-names mirror mnode mark)))
             (and names (format nil "~{~A~^ ~}" names))))))

;;; The state keys per class, from the mirror's current props. GET: prop ->
;;; current value. SECRET: the node's :A11Y has :SECRET.

(defun %present (&rest plist)
  "PLIST without the keys whose value is NIL (a fresh list)."
  (loop for (key value) on plist by #'cddr
        when value
          append (list key value)))

(defun %value-state (get)
  (%present :value (funcall get :value)))

(defun %validity-state (get)
  (%present :required (and (funcall get :required) t)
            :error (funcall get :error)))

(defgeneric %node-state (node get)
  (:documentation "The state part of NODE's agent node (a fresh plist), as it is:
%TOLD-STATE hides what a secret node does not tell.")
  (:method (node get)
    (declare (ignore node get))
    nil))

(macrolet ((define-text-inputs (&rest classes)
             `(progn
                ,@(loop for class in classes
                        collect `(defmethod %node-state ((node ,class) get)
                                   (append (%value-state get)
                                           (%validity-state get)))))))
  (define-text-inputs canvas:text-input canvas:textarea canvas:number-input
    canvas:date-input))

(defmethod %node-state ((node canvas:select-input) get)
  (append (%value-state get)
          (%present :options (funcall get :options))
          (%validity-state get)))

(defmethod %node-state ((node canvas:checkbox) get)
  ;; slice UN: :mixed stays :mixed; a SWITCH is a checkbox here
  (let ((checked (funcall get :checked)))
    (%present :checked (if (eq checked :mixed) :mixed (and checked t))
              :error (funcall get :error))))

(defmethod %node-state ((node menu-item) get)
  (%present :checked (and (funcall get :checked) t)))

(defmethod %node-state ((node canvas:details) get)
  (%present :open (and (funcall get :open) t)))

(defmethod %node-state ((node canvas:tabs) get)
  (%present :active (funcall get :active) :options (funcall get :tabs)))

(defmethod %node-state ((node alert) get)
  (let ((text (funcall get :text)))
    (%present :options (mapcar #'car (funcall get :buttons))
              :text (and (not (equal text (node-name node))) text))))

(defmethod %node-state ((node canvas:code-block) get)
  (%present :text (funcall get :text)))

(defmethod %node-state ((node canvas:kv-list) get)
  (%present :pairs (funcall get :pairs)))

(defmethod %node-state ((node canvas:table) get)
  (%present :columns (funcall get :columns) :rows (funcall get :rows)
            ;; 0.21.0: the keys of the rows, by which :SELECTED and UI-ACT name them
            :row-keys (funcall get :row-keys)
            :sort (funcall get :sort) :page (funcall get :page)
            :page-count (funcall get :page-count)
            ;; slice UN: the selection model, when the table has it
            :selection-mode (funcall get :selection-mode)
            :selected (%selection-told node :selected (funcall get :selected))))

(defmethod %node-state ((node file-chooser) get)
  (list* :mode (funcall get :mode)
         (%present :multiple (and (funcall get :multiple) t))))

(defmethod %node-state ((node collection) get)
  ;; slice UL: the total (when known), then the offset or the indices
  (%present :total (funcall get :total)
            :offset (funcall get :offset)
            :indices (funcall get :indices)))

;;; Slice UN.

(defmethod %node-state ((node canvas:switch) get)
  (%present :checked (and (funcall get :checked) t)
            :error (funcall get :error)))

(defmethod %node-state ((node canvas:heading) get)
  (%present :level (funcall get :level)))

(defmethod %node-state ((node canvas:progress) get)
  (%present :value (funcall get :value) :max (funcall get :max)))

(defmethod %node-state ((node canvas:link) get)
  (%present :href (funcall get :href)))

(defmethod %node-state ((node canvas:split) get)
  (%present :position (funcall get :position)))

(defmethod %node-state ((node canvas:slider) get)
  (append (%value-state get)
          (%present :min (funcall get :min) :max (funcall get :max)
                    :step (funcall get :step))
          (%validity-state get)))

(defmethod %node-state ((node canvas:radio-group) get)
  (append (%value-state get)
          (%present :options (funcall get :options))
          (%validity-state get)))

(defmethod %node-state ((node popover) get)
  (%present :anchor (funcall get :anchor)))

(defun %selection-state (get)
  (%present :selection-mode (funcall get :selection-mode)
            :selected (funcall get :selected)))

(defmethod %node-state ((node listbox) get)
  (append (call-next-method) (%selection-state get)))

(defmethod %node-state ((node tree) get)
  (append (call-next-method) (%selection-state get)))

(defmethod %node-state ((node tree-item) get)
  ;; a leaf (a total of 0) is no window on anything and has no :expanded
  (unless (eql 0 (funcall get :total))
    (append (call-next-method)
            (list :expanded (and (funcall get :expanded) t)))))

(defmethod %node-state ((node combobox) get)
  (append (%value-state get)
          (%present :text (funcall get :text))
          (call-next-method)
          (%validity-state get)))

(defvar *%record* nil
  "The display's restoration record while an agent tree is read (%READ-TREE):
where the value of a view-owned prop is.")

(defun %shown-prop (mirror mnode prop record)
  "MNODE's value of PROP as a view whose restoration record is RECORD shows
it: for a view-owned prop the record's value, else the initial; for any other
prop the current one."
  (let ((initial (assoc (cdr (assoc prop +initial-keys+)) (mnode-props mnode))))
    (if initial
        (let ((state (cdr (assoc (%mirror-path mirror (mnode-handle mnode)) record
                                 :test #'equal))))
          (multiple-value-bind (key value tail) (get-properties state (list prop))
            (declare (ignore key))
            ;; a sealed value was typed in a secret node; the one at this
            ;; key path now may be another, so it stays a secret
            (cond ((null tail) (cdr initial))
                  ((%sealed-p value) :redacted)
                  (t value))))
        (%current-prop mirror mnode prop))))

(defun %tree-line (mirror mnode)
  "-> (values tree path): for the tree-item MNODE, the TREE it is an item of
(NIL when it is under none) and its key path from that tree."
  (let ((path '())
        (m mnode))
    (loop while (and m (typep (mnode-node m) 'tree-item))
          do (push (mnode-key m) path)
             (setf m (%mirror-node mirror (mnode-parent m))))
    (values (and m (typep (mnode-node m) 'tree) m) path)))

(defun %row-state (mirror mnode)
  "The state a row has by where it is: :LEVEL of a tree-item (from 1), and
:SELECTED T for a row whose selection key its listbox or tree has selected. A
secret one does not tell which rows those are."
  (let ((node (mnode-node mnode)))
    (flet ((selected-p (owner key)
             (and (not (%secrecy mirror owner))
                  (member key (%shown-prop mirror owner :selected *%record*) :test #'equal)
                  (list :selected t))))
      (typecase node
        (tree-item
         (multiple-value-bind (tree path) (%tree-line mirror mnode)
           (append (list :level (length path))
                   (and tree (selected-p tree path)))))
        (option
         (let ((owner (%mirror-node mirror (mnode-parent mnode))))
           (and owner (typep (mnode-node owner) 'listbox)
                (selected-p owner (mnode-key mnode)))))))))

(defun %caret-state (run mirror mnode record)
  "UI thread, 0.17.0: (:caret N) of the text field MNODE on the backend's own display,
and :selection (ANCHOR CARET) when something is selected; NIL when the backend
does not say, for a secret field, and while the display shows another text than
the value an agent is told, which the indices would not fit."
  (multiple-value-bind (text anchor caret)
      (and (not (%secrecy mirror mnode))
           (%text-selection run mnode))
    (when (and text (equal text (or (%shown-prop mirror mnode :value record) "")))
      (list* :caret caret
             (and (/= anchor caret)
                  (list :selection (list anchor caret)))))))

(defun %agent-node (run mirror mnode path depth off)
  "MNODE's agent node. PATH: its key path (fresh). DEPTH: NIL, or the levels of
children to show. OFF: an ancestor is disabled or invisible. Slice UL: :RUN-KEY
(the name) right after :PATH for a node with a run key, then :INDEX for a row
of a collection. Slice UN, after the state of the class: :LEVEL and :SELECTED
of a row, :READ-ONLY :DESCRIPTION :BUSY, then :OWNED (the view-owned props,
whose state keys show the display's values). What a secret node tells of these:
src/secrets.lisp."
  (let* ((node (mnode-node mnode))
         (a11y (%mnode-a11y mnode))
         (enabled (%mnode-flag mirror mnode :enabled))
         (visible (%mnode-flag mirror mnode :visible))
         (secrecy (%secrecy mirror mnode))
         (name (%agent-name mirror mnode secrecy))
         (children (and (not (getf a11y :merge)) (%agent-children mnode)))
         (get (lambda (prop)
                ;; also for NIL: a state that is left out would say "not checked"
                (if (and secrecy (member prop +switch-props+))
                    :redacted
                    (%shown-prop mirror mnode prop *%record*))))
         (owned (node-owned-props node)))
    (append (list :role (node-role node))
            (and name (list :name name))
            (list :class (mnode-class mnode) :path path)
            (and (run-key-p (mnode-key mnode))
                 (list :run-key (run-key-name (mnode-key mnode))))
            (and (mnode-row mnode) (list :index (mnode-row mnode)))
            (%told-state secrecy node (%node-state node get))
            (%caret-state run mirror mnode *%record*)
            (%row-state mirror mnode)
            (%told-state secrecy node
                         (%present :read-only (and (funcall get :read-only) t)
                                   :description (funcall get :description)
                                   :busy (and (funcall get :busy) t)))
            (and owned (list :owned owned))
            (and (not enabled) (list :enabled nil))
            (and (not visible) (list :visible nil))
            (list :actions (%actions-now run mirror mnode off))
            (cond ((null children) nil)
                  ((eql depth 0) (list :child-count (length children)))
                  (t (list :children
                           (loop with below = (or off (not enabled) (not visible))
                                 for child in children
                                 collect (%agent-node run mirror child
                                                      (append path (list (mnode-key child)))
                                                      (and depth (1- depth))
                                                      below))))))))

(defun %not-actionable (run action key-path reason &key payload decision collection text)
  (error 'ui-not-actionable :run run :action action :key-path key-path :reason reason
                            :payload payload :decision decision :collection collection
                            :text text))

(defun %window-over (mirror key-path)
  "UI thread, slice UL, for a KEY-PATH that is not mounted: the key path of the
deepest mounted node on it when that is a collection that does not hold all
its items (the total is not known, or is not the number of its rows), else
NIL. The item may exist: the agent asks that collection for a range."
  (when mirror
    (let ((nodes (mirror-roots mirror))
          (deepest nil)
          (depth 0))
      (dolist (key key-path)
        (let ((mnode (find key nodes :key #'mnode-key :test #'equal)))
          (unless mnode (return))
          (setf deepest mnode
                nodes (mnode-children mnode))
          (incf depth)))
      (when (and deepest (typep (mnode-node deepest) 'collection))
        (let ((total (%current-prop mirror deepest :total)))
          (unless (eql total (length (mnode-children deepest)))
            (subseq key-path 0 depth)))))))

(defun %missing (run action key-path &optional payload)
  "Signal UI-NOT-ACTIONABLE for a KEY-PATH that is not mounted: :outside-window
with the collection when a window may hide it, else :missing. Any thread."
  (let ((collection (%on-ui-thread run (lambda () (%window-over (%run-mirror run) key-path)))))
    (%not-actionable run action key-path (if collection :outside-window :missing)
                     :payload payload :collection collection)))

(defun %read-tree (run root depth)
  "UI thread: the agent nodes of the roots (a list), or the one at ROOT."
  (let ((mirror (%run-mirror run))
        (*%record* (gethash :display (%run-restoration run))))
    (if root
        (multiple-value-bind (mnode ancestors) (%locate mirror root)
          (cond ((null mnode) (%missing run :read root))
                ((%concealed-p mnode ancestors) (%not-actionable run :read root :hidden))
                (t (%agent-node run mirror mnode (copy-list root) depth
                                (notevery (lambda (ancestor) (%mnode-on-p mirror ancestor))
                                          ancestors)))))
        (loop for mnode in (and mirror (mirror-roots mirror))
              unless (getf (%mnode-a11y mnode) :hidden)
                collect (%agent-node run mirror mnode (list (mnode-key mnode)) depth nil)))))

(defun %role-at (run key-path)
  "UI thread: the role of the node mounted at KEY-PATH, or NIL."
  (let ((mnode (%locate (%run-mirror run) key-path)))
    (and mnode (node-role (mnode-node mnode)))))

(defun %name-matches-p (criterion name)
  "Does the :NAME of an agent node meet CRITERION? A hidden name meets none."
  (and (stringp name)
       (if (stringp criterion)
           (string= criterion name)
           (search (second criterion) name :test #'char-equal))))

(defun %find (run role name class within)
  "UI thread: the key paths of the agent nodes that match, in tree order."
  (let ((paths '()))
    (labels ((walk (agent-node)
               (when (and (or (null role) (eq role (getf agent-node :role)))
                          (or (null name) (%name-matches-p name (getf agent-node :name)))
                          (or (null class) (subtypep (getf agent-node :class) class)))
                 (push (getf agent-node :path) paths))
               (mapc #'walk (getf agent-node :children))))
      (if within
          (walk (%read-tree run within nil))
          (mapc #'walk (%read-tree run nil nil))))
    (nreverse paths)))

;;; ---- Runs ----

(defun find-ui-run (name)
  "The live run named NAME (a string), or NIL. Any thread."
  (check-type name string)
  (%find-live-run name))

(defun %run-title (run)
  (let* ((mirror (%run-mirror run))
         (window (and mirror
                      (find-if (lambda (root) (typep (mnode-node root) 'window))
                               (mirror-roots mirror)))))
    (and window (%told (%secrecy mirror window) (mnode-node window) :title
                       (%current-prop mirror window :title)))))

(defun ui-runs ()
  "A fresh list, in start order, of one plist per live run: (:name :title
:backend :state :access). Any thread."
  (loop for run in (%live-runs)
        for access = (ui-run-agent-access run)
        collect (list :name (ui-run-name run)
                      :title (%run-title run)
                      :backend (class-name (class-of (ui-run-backend run)))
                      :state (%run-state-told run)
                      :access (if (keywordp access) access :policy))))

(defun %designated-run (run)
  "RUN (a run designator, file header) -> the run."
  (etypecase run
    (ui-run run)
    (string (or (%find-live-run run)
                (error 'ui-error :message (format nil "no live run is named ~S" run))))
    (null (if (typep *ui* 'ui-run)
              *ui*
              (let ((live (%live-runs)))
                (if (and live (null (rest live)))
                    (first live)
                    (error 'ui-error
                           :message (format nil "no run was given and *UI* is not one; ~
                                                 ~D runs are live"
                                            (length live)))))))))

(defun %on-ui-thread (run function)
  "FUNCTION on RUN's UI thread -> its values; its errors are signalled here."
  (ui-call function :run run :wait t))

;;; ---- Access ----

(defparameter +agent-access-none+
  (stack-policy:make-policy :name "ui-agent-access-none"
                            :rules '((forbid :id "agent-access-none")))
  "The policy of :AGENT-ACCESS :NONE: everything is forbidden.")

(defparameter +agent-access-read+
  (stack-policy:make-policy :name "ui-agent-access-read"
                            :rules '((permit :id "agent-access-read" :action "read"))
                            :default '(forbid :id "agent-access-read-only"))
  "The policy of :AGENT-ACCESS :READ: \"read\" is permitted, the rest forbidden.")

(defparameter +agent-access-act+
  (stack-policy:make-policy :name "ui-agent-access-act"
                            :rules '((permit :id "agent-access-act")))
  "The policy of :AGENT-ACCESS :ACT: everything is permitted.")

(defgeneric agent-access-policy (level)
  (:documentation "The policy-protocol policy of an :AGENT-ACCESS value: of the
levels :NONE, :READ and :ACT, or the policy object itself. Anything else is a
TYPE-ERROR.")
  (:method ((level (eql :none))) +agent-access-none+)
  (:method ((level (eql :read))) +agent-access-read+)
  (:method ((level (eql :act))) +agent-access-act+)
  (:method ((policy stack-policy:policy)) policy)
  (:method ((policy stack-policy:layered-policy)) policy)
  (:method (level)
    (error 'type-error :datum level
                       :expected-type '(or (member :none :read :act)
                                        stack-policy:policy stack-policy:layered-policy))))

(defun %key-text (key)
  "KEY as UI-TREE-TEXT and UI-PATH-STRING print it. A run key is @NAME (slice
UL): a string as it is, anything else as PRIN1 prints it."
  (flet ((printed (object)
           (if (stringp object)
               object
               (with-standard-io-syntax
                   (let ((*package* (find-package '#:ui-protocol))
                         (*print-readably* nil))
                     (prin1-to-string object))))))
    (if (run-key-p key)
        (concatenate 'string "@" (printed (run-key-name key)))
        (printed key))))

(defun ui-path-string (key-path)
  "KEY-PATH as one string, the keys joined with /: the resource of a policy
request."
  (check-type key-path list)
  (format nil "~{~A~^/~}" (mapcar #'%key-text key-path)))

(defun %decide (run action key-path role
                &key (policy (agent-access-policy (ui-run-agent-access run)))
                  (context (list (list 'run (ui-run-name run))))
                  (resource (and key-path (ui-path-string key-path))))
  "The one policy evaluation of an access check -> the decision. ACTION is the
request's action string; KEY-PATH NIL: no resource; ROLE NIL: no role fact.
POLICY and CONTEXT (slice UV, the access of a view): the policy asked, the
run's :AGENT-ACCESS by default, and the context facts ROLE is added to.
RESOURCE (slice UT): a resource that is no key path."
  (stack-policy:evaluate-policy
   policy
   (stack-policy:make-policy-request
    :action action
    :resources (and resource (list resource))
    :context (append context (and role (list (list 'role role)))))))

(defun %approved-p (run action key-path payload &key decision reason text)
  "Ask the calling thread's handlers whether the action may be done:
UI-ACTION-NEEDS-APPROVAL with the restarts APPROVE and DENY; when no handler
takes one, nobody was there to say yes. REASON and TEXT: why it is asked, when
that is not (only) the access policy (0.28.0). Signalled, never shown: a
question on the screen is the program's or the agent's harness's."
  (restart-case (signal 'ui-action-needs-approval
                        :run run :action action :key-path key-path
                        :payload payload :decision decision :reason reason :text text)
    (approve ()
      :report "Approve the action."
      t)
    (deny ()
      :report "Deny the action."
      nil)))

(defun %granted-p (run action key-path payload decision &optional reason text)
  "DECISION's effect -> go on (true) or refuse (NIL). :ASK asks (%APPROVED-P, which
is given REASON and TEXT)."
  (case (stack-policy:decision-effect decision)
    (:permit t)
    (:ask (%approved-p run action key-path payload
                       :decision decision :reason reason :text text))
    (t nil)))

(defun ui-check-access (run action &key resource context)
  "Any thread. Ask the :AGENT-ACCESS policy of RUN (a run designator, as UI-TREE's)
for ACTION, a keyword: the request's action is its name in lower case, its
resource RESOURCE (a string, or NIL for none), its context (run NAME) and the
facts CONTEXT, a list -> (values decision run) when it is permitted. :ASK asks the
caller's handlers (UI-ACTION-NEEDS-APPROVAL). Anything but a permit:
UI-NOT-ACTIONABLE with ACTION, the reason :denied, no key path and the decision."
  (check-type action keyword)
  (check-type resource (or null string))
  (check-type context list)
  (let* ((run (%designated-run run))
         (decision (%decide run (string-downcase action) nil nil
                            :resource resource
                            :context (cons (list 'run (ui-run-name run)) context))))
    (unless (%granted-p run action nil nil decision)
      (%not-actionable run action nil :denied :decision decision))
    (values decision run)))

(defun %check-read (run root)
  "The access check of a read on ROOT (a key path, or NIL), before the tree is
looked at: UI-NOT-ACTIONABLE with action :READ and reason :denied when refused."
  (check-type root list)
  (if (null root)
      (ui-check-access run :read)
      (let* ((role (%on-ui-thread run (lambda () (%role-at run root))))
             (decision (%decide run "read" root role)))
        (unless (%granted-p run :read root nil decision)
          (%not-actionable run :read root :denied :decision decision)))))

;;; ---- Reading ----

(defun ui-tree (&key run root depth)
  (check-type depth (or null (integer 0)))
  (let ((run (%designated-run run)))
    (%check-read run root)
    ;; two values: the tree and the commit it shows, read in one UI-thread call
    (%on-ui-thread run (lambda ()
                         (values (%read-tree run root depth) (%run-commit run))))))

(defun ui-find (&key run role name class within)
  (check-type name (or null string (cons (eql :contains) (cons string null))))
  (let ((run (%designated-run run)))
    (%check-read run within)
    (values (%on-ui-thread run (lambda () (%find run role name class within))))))

(defparameter +data-rows+ 20 "The rows or pairs of a node that :DATA T prints.")

(defparameter +data-columns+ 16 "The columns of a table that :DATA prints.")

(defparameter +data-characters+ 60 "The characters of a cell that :DATA prints.")

(defun %data-cell (value)
  "VALUE as text on one line, cut at +DATA-CHARACTERS+: a line break in a cell
must not make a line of the outline."
  (flet ((cut (text)
           (if (> (length text) +data-characters+)
               (concatenate 'string (subseq text 0 +data-characters+) "...")
               text)))
    (let ((text (with-standard-io-syntax
                    (let ((*package* (find-package '#:ui-protocol))
                          (*print-readably* nil)
                          (*print-length* 10)
                          (*print-level* 3))
                      (if (stringp value)
                          (prin1-to-string (cut value))
                          (cut (prin1-to-string value)))))))
      (with-output-to-string (out)
        (loop for char across text
              do (cond ((char= char #\Newline) (write-string "\\n" out))
                       ((or (graphic-char-p char) (char= char #\Space))
                        (write-char char out))
                       (t (format out "\\u~4,'0X" (char-code char)))))))))

(defun %data-flags (agent-node)
  "The notes of a table for the flags of its line: sort, page and rows. None of
a secret one."
  (let ((sort (getf agent-node :sort))
        (page (getf agent-node :page))
        (count (getf agent-node :page-count)))
    (when (consp (getf agent-node :columns))
      (append (and sort (list (format nil "sort ~A" (%data-cell sort))))
              (and page (list (format nil "page ~D~@[ of ~D~]" page count)))
              (list (format nil "~D row~:P" (length (getf agent-node :rows))))))))

(defun %data-lines (agent-node limit)
  "The lines of a table or a kv-list below its own, for at most LIMIT rows or
pairs. None of a secret one, whose data the agent node has as :REDACTED."
  (let ((columns (getf agent-node :columns))
        (pairs (getf agent-node :pairs)))
    (labels ((left (all shown noun)
               (and (> all shown)
                    (list (format nil "~D ~A~P not shown" (- all shown) noun (- all shown)))))
             (cells (values)
               (format nil "~{~A~^ | ~}"
                       (append (loop for value in values repeat +data-columns+
                                     collect (%data-cell value))
                               (left (length values) +data-columns+ "column"))))
             (row (row key keyed selected)
               (format nil "#~D~@[ key ~A~] ~A~:[~; (selected)~]"
                       (first row) (and keyed (%data-cell key)) (cells (rest row)) selected)))
      (cond ((zerop limit) '())
            ((consp pairs)
             (append (loop for (label . value) in pairs repeat limit
                           collect (format nil "~A: ~A" (%data-cell label) (%data-cell value)))
                     (left (length pairs) limit "pair")))
            ((consp columns)
             (let ((rows (getf agent-node :rows))
                   (keys (getf agent-node :row-keys))
                   (selected (getf agent-node :selected)))
               (append (list (format nil "columns ~A"
                                     (cells (mapcar (lambda (column) (getf column :header))
                                                    columns))))
                       (loop for row in rows
                             for i below limit
                             for key = (if keys (nth i keys) (first row))
                             collect (row row key keys
                                          (and (consp selected)
                                               (member key selected :test #'equal))))
                       (left (length rows) limit "row"))))))))

(defun ui-tree-text (tree &key depth data)
  "TREE (one agent node, or a list of them) as an outline: one line per node,
two spaces per level: role, name, [key path], the rows note of a collection,
#index of a row, = value, (flags). The rows note (slice UL): rows A-B for a
window by offset (the children not shown by :DEPTH count), runs separated by
a comma for indices (rows 3, 40-41), no rows for an empty window, then
of TOTAL when the total is known. DEPTH (slice UT): the levels printed below the
nodes given (0: their own lines only); NIL, all. DATA (0.25.0): the rows of a
table and the pairs of a kv-list, as lines below the node's own, and the sort,
the page and the number of rows as flags of a table. An integer is the most rows
or pairs per node, T is 20, NIL (the default) prints none of it."
  (check-type data (or boolean (integer 0)))
  (with-output-to-string (out)
    (labels ((text (object)
               (with-standard-io-syntax
                   (let ((*package* (find-package '#:ui-protocol))
                         (*print-readably* nil))
                     (prin1-to-string object))))
             (value (agent-node)
               ;; -> (value) of the first of these keys the plist has, or NIL
               (loop for (key value) on agent-node by #'cddr
                     when (member key '(:value :active :text))
                       collect (cons key value) into found
                     finally (return (loop for key in '(:value :active :text)
                                           for entry = (assoc key found)
                                           when entry
                                             return (list (cdr entry))))))
             (runs (indices)
               ;; (3 40 41) -> "3, 40-41"
               (let ((runs '()))
                 (dolist (i indices)
                   (if (and runs (eql i (1+ (cdr (first runs)))))
                       (setf (cdr (first runs)) i)
                       (push (cons i i) runs)))
                 (format nil "~{~A~^, ~}"
                         (loop for (from . to) in (nreverse runs)
                               collect (if (eql from to)
                                           (format nil "~D" from)
                                           (format nil "~D-~D" from to))))))
             (rows (agent-node)
               ;; a collection, and since slice UN a node of one of its
               ;; subclasses: the state of a window is what says so (a leaf
               ;; tree-item has none)
               (when (or (eq (getf agent-node :class) 'collection)
                         (getf agent-node :offset)
                         (getf agent-node :indices))
                 (let ((count (or (getf agent-node :child-count)
                                  (length (getf agent-node :children))))
                       (indices (getf agent-node :indices))
                       (offset (getf agent-node :offset))
                       (total (getf agent-node :total)))
                   (format nil "~A~@[ of ~D~]"
                           (cond (indices (format nil "rows ~A" (runs indices)))
                                 ((or (zerop count) (null offset)) "no rows")
                                 (t (format nil "rows ~D-~D" offset (+ offset count -1))))
                           total))))
             (flags (agent-node)
               (let ((cut (getf agent-node :child-count))
                     (expanded (getf agent-node :expanded :absent)))
                 (append (and (getf agent-node :checked)
                              (list (if (eq (getf agent-node :checked) :mixed) "mixed" "checked")))
                         (and (getf agent-node :open) (list "open"))
                         ;; a row's :selected is T; a listbox's is its list
                         (and (eq t (getf agent-node :selected)) (list "selected"))
                         (and (not (eq expanded :absent))
                              (list (if expanded "expanded" "collapsed")))
                         (let ((selection (getf agent-node :selection))
                               (caret (getf agent-node :caret)))
                           (cond (selection (list (format nil "selection ~{~D-~D~}" selection)))
                                 (caret (list (format nil "caret ~D" caret)))))
                         (and (getf agent-node :required) (list "required"))
                         (and (getf agent-node :error) (list "invalid"))
                         (and (getf agent-node :read-only) (list "read-only"))
                         (and (getf agent-node :busy) (list "busy"))
                         (and (getf agent-node :owned) (list "view-owned"))
                         (and (null (getf agent-node :enabled t)) (list "disabled"))
                         (and (null (getf agent-node :visible t)) (list "hidden"))
                         (and cut (list (format nil "~D children not shown" cut)))
                         (and data (%data-flags agent-node)))))
             (line (agent-node level)
               (let ((name (getf agent-node :name))
                     (value (value agent-node)))
                 (dotimes (i level)
                   (write-string "  " out))
                 (format out "~(~A~)~@[ ~A~] [~{~A~^ ~}]~@[ ~A~]~@[ #~D~]~@[ = ~A~]~@[ (~{~A~^, ~})~]~%"
                         (symbol-name (getf agent-node :role))
                         (and name (if (eq name :redacted) "<redacted>" (text name)))
                         (mapcar #'%key-text (getf agent-node :path))
                         (rows agent-node)
                         (getf agent-node :index)
                         (and value (if (eq (first value) :redacted)
                                        "<redacted>"
                                        (text (first value))))
                         (flags agent-node)))
               (when data
                 (dolist (data-line (%data-lines agent-node (if (eq data t) +data-rows+ data)))
                   (dotimes (i (1+ level))
                     (write-string "  " out))
                   (write-line data-line out)))
               (unless (eql level depth)
                 (dolist (child (getf agent-node :children))
                   (line child (1+ level))))))
      (if (keywordp (first tree))
          (line tree 0)
          (dolist (agent-node tree)
            (line agent-node 0))))))

;;; ---- Acting ----

(defun %drag-source (mirror value)
  "Slice UN: the mounted node that the VALUE of a :DROP action, (source-path
position &optional key), names as its source, when it has a :DRAG; else NIL."
  (let ((mnode (and (consp value) (listp (first value)) (%locate mirror (first value)))))
    (and mnode (%current-prop mirror mnode :drag) mnode)))

(defun %act-source-reason (mirror mnode action value)
  "Slice UN: :not-draggable for a :DROP whose source is not mounted or has no
:DRAG. 0.21.0: :missing-row for a :SELECT or :ACTIVATE of a table with row keys that
names a key with no row; of a secret table any key at all, as its keys are not told.
Else NIL. Asked after the target's own reasons."
  (cond ((eq action :drop)
         (and (null (%drag-source mirror value))
              :not-draggable))
        ((and (member action '(:select :activate)) (%keyed-table-p (mnode-node mnode)))
         (let ((keys (if (eq action :select) value (list value))))
           (and keys
                (or (not (%proper-list-p keys))
                    (%secrecy mirror mnode)
                    (notevery (lambda (key) (%row-index (mnode-node mnode) key)) keys))
                :missing-row)))))

(defun %payload (run mirror mnode action value &key shown)
  "The payload list BACKEND-PERFORM gets for ACTION on MNODE. SHOWN: the form of
it for logs and conditions: (:redacted) for a secret node, :REDACTED for a
form's secret fields and for what is dragged from a secret node. :RANGE (slice
UL): VALUE is (offset count), and that is the payload. :DROP (slice UN): VALUE
is (source-path position &optional key), and the payload is the source's :DRAG,
the position and the key."
  (let* ((node (mnode-node mnode))
         (payload (cond ((member action +listed-actions+) (copy-list value))
                        ((eq action :drop)
                         (let ((source (%drag-source mirror value)))
                           (list (and source
                                      (%told (and shown (%secrecy mirror source))
                                             (mnode-node source) :drag
                                             (%current-prop mirror source :drag)))
                                 (second value) (third value))))
                        ((and (not shown) (member action '(:select :activate)) (%keyed-table-p node))
                         ;; the backend has indices
                         (list (if (eq action :select) (%rows-of-keys node value) (%row-index node value))))
                        ((member action +valued-actions+) (list value))
                        ((not (eq action :submit)) nil)
                        ((typep node 'canvas:form) (list (%form-fields run mirror mnode shown)))
                        ((typep node '(or canvas:text-input canvas:textarea))
                         (list (or (%current-prop mirror mnode :value) ""))))))
    (if (and shown payload
             (%payload-hidden-p (%secrecy mirror mnode) node
                                (and (eq action :dismiss) (%button-label-p node value))))
        (list :redacted)
        payload)))

(defun %act-reason (run mirror mnode ancestors action)
  "Why ACTION cannot be done to MNODE now, or NIL: :hidden, :disabled,
:no-handler, checked in that order, ancestors included."
  (let ((line (append ancestors (list mnode))))
    (cond ((or (%concealed-p mnode ancestors)
               (notevery (lambda (m) (%mnode-flag mirror m :visible)) line))
           :hidden)
          ((notevery (lambda (m) (%mnode-flag mirror m :enabled)) line)
           :disabled)
          ((not (member action (%actions-now run mirror mnode nil)))
           :no-handler))))

(defun %act-subjects (mirror mnode action value)
  "(label-p . handles): the nodes whose text the payload of ACTION on MNODE holds.
LABEL-P: it is the label of a button of an alert."
  (let ((source (and (eq action :drop) (%drag-source mirror value))))
    (cons (and (eq action :dismiss) (%button-label-p (mnode-node mnode) value))
          (append (and source (list (mnode-handle source)))
                  (if (eq action :submit)
                      (mapcar #'mnode-handle (%subtree-mnodes mnode))
                      (list (mnode-handle mnode)))))))

(defun %act-facts (run key-path action value)
  "UI thread, step 1 -> (reason role shown-payload collection subjects).
COLLECTION: for the reason :outside-window, the key path of the collection to ask
a range of. SUBJECTS: %ACT-SUBJECTS."
  (let ((mirror (%run-mirror run)))
    (multiple-value-bind (mnode ancestors) (%locate mirror key-path)
      (if mnode
          (list (or (%act-reason run mirror mnode ancestors action)
                    (%act-source-reason mirror mnode action value))
                (node-role (mnode-node mnode))
                (%payload run mirror mnode action value :shown t)
                nil
                (%act-subjects mirror mnode action value))
          (let ((collection (%window-over mirror key-path)))
            (list (if collection :outside-window :missing)
                  nil
                  (cond ((member action +listed-actions+) (copy-list value))
                        ((member action +valued-actions+) (list value)))
                  collection
                  nil))))))

(defun %text-after (run mnode action payload)
  "UI thread: the whole text of the field MNODE after ACTION, :SELECT-TEXT or
:INSERT-TEXT, with PAYLOAD, as its display shows it now."
  (multiple-value-bind (text anchor caret) (%text-selection run mnode)
    (if (eq action :insert-text)
        (concatenate 'string (subseq text 0 (min anchor caret))
                     (first payload)
                     (subseq text (max anchor caret)))
        text)))

(defun %outside-text (run mnode action value)
  "UI thread: :OUTSIDE-TEXT when ACTION is a :SELECT-TEXT whose VALUE names a place that
the text on the display does not have now. Asked only when the access policy has
permitted the action: the answer tells how long the text is."
  (and (eq action :select-text)
       (> (reduce #'max value) (length (%text-selection run mnode)))
       :outside-text))

(defun %saw-rows (mnode action saw)
  "SAW, what an agent read of MNODE before ACTION, as the mirror has it: the selected keys
of a keyed table as indices. A key with no row stays, in a list, and so differs."
  (let ((node (mnode-node mnode)))
    (if (and (eq action :select) (%keyed-table-p node) (%proper-list-p saw))
        (mapcar (lambda (key) (or (%row-index node key) (list key))) saw)
        saw)))

(defun %act-judge (run mnode action payload base agent &optional source)
  "UI thread: the event rules on an agent action that names what it read. BASE:
a plist of :COMMIT (the commit the agent's read showed), :SAW (the value it
read) and :FORCED (the stale rule a restart asked for). The action is judged
as the event it dispatches (BACKEND-PERFORM's default method), from the view
:AGENT, by the principal (:agent AGENT) -> NIL, or (reason text current).
:FOCUS dispatches no event and is not judged. SOURCE (slice UN): the handle of
the node a :DROP drags. 0.17.0: :INSERT-TEXT is judged as the :CHANGE it makes, and
so is :SELECT-TEXT, whose places are of the text the agent read, when the field
takes a :CHANGE; else its text is the program's and nothing is judged."
  (unless (or (eq action :focus)
              (and (eq action :select-text)
                   (not (%takes-event-p (mnode-node mnode) :change))))
    (let* ((handle (mnode-handle mnode))
           (text-p (member action '(:select-text :insert-text)))
           (name (cond ((eq action :dismiss) :button) (text-p :change) (t action)))
           (payload (cond ((eq action :dismiss) (list (first payload)))
                          (text-p (list (%text-after run mnode action payload)))
                          (t payload)))
           (principal (list :agent agent))
           ;; the payload for the program: a keyed table's rows by their keys
           (told (values (%rows-told run (%run-mirror run) mnode name payload)))
           (id :act))
      (%note-principal run principal)
      (destructuring-bind (&key commit (saw nil saw-p) forced) base
        (multiple-value-bind (facts target)
            (apply #'%event-facts run :agent id handle name (or commit (%run-commit run))
                   payload :told told :author agent :forced forced :source source
                   (and saw-p (list :saw (%saw-rows mnode action saw))))
          (multiple-value-bind (reason rank facts)
              (%judge run id facts
                      (lambda ()
                        (multiple-value-bind (kind message)
                            (%event-message (%run-mirror run) handle name told)
                          (and (eq kind :message)
                               (%trial run message :agent agent :principal principal
                                                   :shown (%shown-message (%run-mirror run) handle name told))))))
            (when reason
              (list reason
                    (ui-refusal-text reason (%explain-refusal run id reason rank facts) run)
                    (and target
                         (%selection-told (mnode-node mnode) target (%shown-value run handle target)))))))))))

(defun %act-perform (run key-path action value ticket off-thread &optional base approved)
  "UI thread, steps 4 and 5 -> NIL; or the reason (a keyword) when the node
stopped being actionable since step 1; or, with BASE (UI-ACT's :commit and
:saw), (reason text current) when the event rules refuse the action: judged
and performed in one UI-thread call, so nothing changes between the two. With
a message queued: outside a batch, run the batch here; inside one (a hop from
another thread), give TICKET the box its caller waits on. Slice UN: a :SELECT
on a node with the selection model and a :DROP (%RULED-EVENT-P) are judged
also with no BASE (which selection is accepted and what may be dropped where
are rules). The caller then named nothing it read, so the judgement is given
the stale rule :LAST-WINS as the FORCE restart gives it, and the rules have
no read to find stale; every other action with no BASE is 0.7.0's, unjudged.
:MENU sends the :open of the menu the node's :CONTEXT-MENU names, with the
node's key path, when it has an :ON-OPEN."
  (let ((mirror (%run-mirror run)))
    (multiple-value-bind (mnode ancestors) (%locate mirror key-path)
      (or (if mnode (%act-reason run mirror mnode ancestors action) :missing)
          (%act-source-reason mirror mnode action value)
          (let ((backend (ui-run-backend run))
                (payload (%payload run mirror mnode action value))
                (source (and (eq action :drop) (%drag-source mirror value)))
                (base (or base
                          (and (%ruled-event-p (mnode-node mnode) action)
                               '(:forced :last-wins)))))
            (or (and base
                     (%act-judge run mnode action payload base (%ticket-agent ticket)
                                 (and source (mnode-handle source))))
                (%outside-text run mnode action value)
                (and (not approved)
                     (%filling-refusal run mnode action (%ticket-agent ticket)))
                (progn
                  (let ((*ui* run)
                        (*ui-backend* backend)
                        (*%ticket* ticket))
                    (if (eq action :menu)
                        (let ((menu (%context-menu mirror mnode)))
                          (when (node-handler (mnode-node menu) :open)
                            (backend-perform backend (mnode-handle menu) :open
                                             (list (copy-list key-path)))))
                        (backend-perform backend (mnode-handle mnode) action payload)))
                  (when (eq (%ticket-state ticket) :queued)
                    (cond ((not (eq *%stepping* run))
                           (%run-step run 'ui-act))
                          (off-thread
                           (let ((box (%make-box)))
                             (setf (%ticket-box ticket) box)
                             (bt:with-lock-held ((%run-lock run))
                               (push box (%run-waiters run)))))))
                  ;; what the display knew first was refused, and the action with it
                  (and (%ticket-refused ticket)
                       (list (%ticket-refused ticket) nil nil)))))))))

(defun %note-act (run agent action key-path shown subjects became commit)
  "Slice UT, any thread: the record of one log line of UI-ACT, for UI-ACT-LOG -> its
payload. BECAME: :PERFORMED (COMMIT: the commit the call returns, or NIL), or the
reason of the refusal. SHOWN: the payload as the call began, hidden here when the
action itself made its node secret. The log keeps (SUBJECTS . record): when one of
those nodes becomes secret, the payload is forgotten."
  (let ((history (%run-act-history run))
        (record (list* :agent agent :action action :path (copy-list key-path)
                       :payload shown
                       (if (eq became :performed)
                           (list* :outcome :performed (and commit (list :commit commit)))
                           (list :outcome :refused :reason became)))))
    (bt:with-lock-held ((%run-lock run))
      ;; the mirror is read under the lock: a commit after it forgets by itself
      (let ((entry (%kept-act (%run-mirror run) (cons subjects record))))
        (when (plusp history)
          (let ((log (cons entry (%run-act-log run))))
            (setf (%run-act-log run)
                  (if (> (length log) history) (subseq log 0 history) log))))
        (getf (rest entry) :payload)))))

(defun %act (run key-path action value agent &optional base)
  "UI-ACT's steps for one key path, in the calling thread -> (values plist
commit): the commit report and the run's commit number after the action.
BASE: NIL, or the plist of :COMMIT and :SAW the caller named: the action is
then judged by the run's event rules before it is performed (%ACT-JUDGE). A
:stale refusal is UI-STALE-CHANGE, with the restarts USE-CURRENT, REBASE and
FORCE; any other is UI-NOT-ACTIONABLE with the rules' reason.

The log (ui-protocol#32): one record per call that passed its own checks
(missing, hidden, disabled, handler, outside the window write none), written
when the call ends, by what became of the action: \"ui-act\" at info when it
was performed (also when the batch it ran signalled); \"ui-act refused\" at
warn with :REASON when the access policy refused it (:denied), when the event
rules refused it (their reason), when UI-STALE-CHANGE was not answered or was
answered with USE-CURRENT (:stale), and the reason the action ended with
after REBASE or FORCE."
  (check-type key-path list)
  (destructuring-bind (reason role shown collection subjects)
      (%on-ui-thread run (lambda () (%act-facts run key-path action value)))
    (when reason
      (%not-actionable run action key-path reason :payload shown :collection collection))
    (let ((decision (%decide run
                             ;; an insert is a change: a rule about "change" holds for it
                             (if (eq action :insert-text) "change" (string-downcase action))
                             key-path role))
          (fields (list* :run (ui-run-name run) :key-path key-path :action action
                         :caller agent (and shown (list :payload shown))))
          ;; what became of the action: :PERFORMED, a refusal's reason, or NIL
          ;; (the node stopped being actionable: one of the call's own checks)
          (became :performed)
          ;; true when a person was told that somebody is filling in what the action closes,
          ;; and said yes
          (approved nil))
      (let ((filling (and (eq :ask (stack-policy:decision-effect decision))
                          (%on-ui-thread run
                                         (lambda ()
                                           (%filling-refusal run (%locate (%run-mirror run) key-path)
                                                             action agent))))))
        ;; the policy asks: one question, which also says that a person is filling in
        ;; what the action closes
        (unless (%granted-p run action key-path shown decision (first filling) (second filling))
          (%note-act run agent action key-path shown subjects :denied nil)
          (stack-log:log-record :warn "UI-PROTOCOL" "ui-act refused"
                                (append fields (list :reason :denied)))
          (%not-actionable run action key-path :denied :payload shown :decision decision))
        (setf approved (and filling t)))
      (let ((off-thread (not (%ui-thread-p run)))
            (forced nil)
            (commit nil))
        (unwind-protect
             (loop
               (let* ((ticket (%make-ticket agent action))
                      (judged (and base (append base (and forced (list :forced forced)))))
                      (outcome (%on-ui-thread
                                run (lambda ()
                                      (%act-perform run key-path action value ticket
                                                    off-thread judged approved))))
                      (box (%ticket-box ticket)))
                 (cond ((null outcome)
                        (setf became :performed)
                        (return
                         (multiple-value-bind (plist number)
                             (cond ;; the ticket holds the commit number of its report
                               (box (let ((plist (%box-wait box run 'ui-act)))
                                      (values plist (%ticket-commit ticket))))
                               ((eq (%ticket-state ticket) :done)
                                (values (%ticket-result ticket) (%ticket-commit ticket)))
                               (t (values (list :ops 0 :changed nil :closed nil)
                                          (ui-run-commit run))))
                           (setf commit number)
                           (values plist number))))
                       ((symbolp outcome)
                        (setf became nil)
                        (%not-actionable run action key-path outcome :payload shown))
                       ((eq (first outcome) :filling-in)
                        ;; refused unless a person says yes, also when nobody answers
                        (setf became :filling-in)
                        (let ((text (second outcome)))
                          (unless (%approved-p run action key-path shown
                                               :decision decision :reason :filling-in :text text)
                            (%not-actionable run action key-path :filling-in :payload shown :text text)))
                        (setf approved t))
                       ((not (eq (first outcome) :stale))
                        ;; the rules' own reason, or the update's (after REBASE)
                        (setf became (first outcome))
                        (%not-actionable run action key-path (first outcome) :payload shown))
                       (t
                        (setf became :stale)
                        (destructuring-bind (text current) (rest outcome)
                          (restart-case
                              (error 'ui-stale-change
                                     :run run :action action :key-path key-path :reason :stale
                                     :payload shown :text text :current current
                                     :commit (getf base :commit))
                            (use-current ()
                              :report "Do nothing: keep the current value."
                              (return (values (list :ops 0 :changed nil :closed nil)
                                              (ui-run-commit run))))
                            (rebase ()
                              :report "Judge again with the stale rule :rebase: the update decides."
                              ;; offered once: an action still stale after it is
                              ;; stale for another reason than the value
                              :test (lambda (condition)
                                      (declare (ignore condition))
                                      (null forced))
                              (setf forced :rebase))
                            (force ()
                              :report "Perform the action as :last-wins, if the access policy permits \"force\"."
                              :test (lambda (condition)
                                      (declare (ignore condition))
                                      (null forced))
                              (let ((decision (%decide run "force" key-path role)))
                                (unless (%granted-p run action key-path shown decision)
                                  (setf became :denied)
                                  (%not-actionable run action key-path :denied
                                                   :payload shown :decision decision)))
                              (setf forced :last-wins))))))))
          (when became
            (let ((kept (%note-act run agent action key-path shown subjects became commit)))
              (when shown
                (setf (getf fields :payload) kept))))
          (cond ((eq became :performed)
                 (stack-log:log-record :info "UI-PROTOCOL" "ui-act" fields))
                (became
                 (stack-log:log-record :warn "UI-PROTOCOL" "ui-act refused"
                                       (append fields (list :reason became))))))))))

(defun ui-act (key-path action &key value run commit (saw nil saw-p))
  (check-type action symbol)
  (check-type commit (or null integer))
  (case action
    ;; two numbers: slice UL's window, 0.17.0's anchor and caret
    ((:range :select-text)
     (unless (typep value '(cons (integer 0) (cons (integer 0) null)))
       (error 'type-error :datum value
                          :expected-type '(cons (integer 0) (cons (integer 0) null)))))
    (:insert-text (check-type value string)))
  (let ((run (%designated-run run))
        (agent *ui-agent*)
        ;; what the agent's read showed: with either, the event rules judge
        (base (append (and commit (list :commit commit))
                      (and saw-p (list :saw saw)))))
    (flet ((mine-p (condition)
             ;; offered for UI-ACT's own refusals, not for a program's error
             ;; in the batch this call runs
             (typep condition '(or null ui-not-actionable))))
      (loop
        (restart-case (return (%act run key-path action value agent base))
          (skip-action ()
            :report "Skip the action: UI-ACT returns NIL."
            :test mine-p
            (return nil))
          (use-value (other)
            :report "Act on another key path."
            :interactive (lambda ()
                           (format *query-io* "Key path (evaluated): ")
                           (force-output *query-io*)
                           (list (eval (read *query-io*))))
            :test mine-p
            (setf key-path other)))))))

(defun ui-act-log (&key run)
  "Any thread, a read of RUN (a run designator, as UI-TREE's). The last records of
the act log, oldest first and fresh, one per UI-ACT call that writes a log line:
(:agent NAME :action ACTION :path KEY-PATH :payload LIST :outcome :performed
:commit N), or :outcome :refused :reason REASON. The payload of a secret node is
(:redacted), also of one that became secret after the act. The run keeps
UI-RUN-ACT-HISTORY of them."
  (let ((run (%designated-run run)))
    (%check-read run nil)
    (let ((mirror (%run-mirror run)))
      (copy-tree (mapcar (lambda (entry)
                           (destructuring-bind (subjects . record) entry
                             (%told-act mirror (first subjects) record)))
                         (reverse (bt:with-lock-held ((%run-lock run))
                                    (%run-act-log run))))))))

(defun ui-run-act-history (run)
  "Any thread. How many records of the act log RUN keeps (the run option
:ACT-HISTORY, 32 by default); 0 keeps none."
  (%check-run run 'ui-run-act-history)
  (%run-act-history run))

(defun ui-node-state (key-path &key run (view :display))
  "Any thread, read access. The view-owned props of the node mounted at
KEY-PATH with the values VIEW shows (a view id of the run; :DISPLAY, the
default, is the backend's own display): a fresh plist, prop then value, in
prop order. A value is the one VIEW's restoration record holds under KEY-PATH,
else the initial value the tree gives (:INITIAL-P); :REDACTED for what a node
marked :A11Y (:SECRET T) holds (a program reads that with UI-RESTORATION). NIL
for a node with no view-owned prop. Signals UI-NOT-ACTIONABLE with the reasons
of a rooted UI-TREE (:missing, :outside-window, :hidden, :denied) and
UI-UNKNOWN-VIEW for a view the run does not have. The node is read in the
run's own mirror."
  (check-type key-path list)
  (let ((run (%designated-run run)))
    (%check-read run key-path)
    (%on-ui-thread
     run
     (lambda ()
       (%designated-view run view)
       (let ((mirror (%run-mirror run))
             (record (gethash view (%run-restoration run))))
         (multiple-value-bind (mnode ancestors) (%locate mirror key-path)
           (cond ((null mnode) (%missing run :read key-path))
                 ((%concealed-p mnode ancestors)
                  (%not-actionable run :read key-path :hidden))
                 (t (append
                     (loop for prop in (node-owned-props (mnode-node mnode))
                           collect prop
                           collect (copy-tree
                                    (%told (%secrecy mirror mnode) (mnode-node mnode) prop
                                           (%shown-prop mirror mnode prop record))))
                     (and (eq view :display)
                          (%caret-state run mirror mnode record)))))))))))

(defun %plain-copy (object)
  "A fresh copy of the prop value OBJECT, its lists, strings and vectors
included, with :FUNCTION in the place of each function. Another object is
itself."
  (typecase object
    (cons (let* ((head (list (%plain-copy (car object))))
                 (last head))
            (loop for rest = (cdr object) then (cdr rest)
                  while (consp rest)
                  do (setf last (setf (cdr last) (list (%plain-copy (car rest)))))
                  finally (setf (cdr last) (%plain-copy rest)))
            head))
    (string (copy-seq object))
    (vector (map 'vector #'%plain-copy object))
    (function :function)
    (t object)))

(defun %props-value (secrecy mnode prop value)
  "What UI-NODE-PROPS says for PROP of MNODE, whose current value is VALUE."
  (let ((node (mnode-node mnode)))
    (cond ((and (eq prop :buttons) (typep node 'alert))
           (if secrecy
               (%plain-copy (%told secrecy node prop value))
               (loop for (label . handler) in value
                     collect (cons (%plain-copy label) (and handler t)))))
          ((assoc prop +handler-props+) (and value t))
          (t (%plain-copy (%told secrecy node prop (%selection-told node prop value)))))))

(defun ui-node-props (key-path &key run)
  "Any thread, read access. The current props of the node mounted at KEY-PATH:
a fresh plist, prop then value, with the props NODE-PROPS gives and in their
order. A value is the one the display last reported, else the one the tree
gives. Three things are not given as they are:
- a handler: T when the node has one, else NIL (UI-TREE's :ACTIONS says what an
  agent can do with it); an alert's :BUTTONS are (label . T or NIL);
- a function anywhere else in a value (a node class of another system may hold
  one): :FUNCTION;
- what a secret node holds, one marked :A11Y (:SECRET T) or below such a node:
  :REDACTED for every prop that may hold a text (src/secrets.lisp), or NIL when
  there is none.
A view-owned prop is here as the tree gives it (:INITIAL-P); UI-NODE-STATE
reads what a view shows. Signals UI-NOT-ACTIONABLE as UI-NODE-STATE does
(:missing, :outside-window, :hidden, :denied). The node is read in the run's
own mirror."
  (check-type key-path list)
  (let ((run (%designated-run run)))
    (%check-read run key-path)
    (%on-ui-thread
     run
     (lambda ()
       (let ((mirror (%run-mirror run)))
         (multiple-value-bind (mnode ancestors) (%locate mirror key-path)
           (cond ((null mnode) (%missing run :read key-path))
                 ((%concealed-p mnode ancestors)
                  (%not-actionable run :read key-path :hidden))
                 (t (loop with secrecy = (%secrecy mirror mnode)
                          for (prop) in (mnode-props mnode)
                          collect prop
                          collect (%props-value secrecy mnode prop
                                                (%current-prop mirror mnode prop)))))))))))

(defun ui-changes-since (commit &key run)
  (check-type commit integer)
  (let ((run (%designated-run run)))
    (%check-read run nil)
    (%on-ui-thread run (lambda () (%changes-since run commit)))))

(defun ui-run-key-path (name &key run)
  "Slice UL: the key path of the mounted node whose run key is NAME, or NIL.
Any thread; read access, as UI-TREE."
  (let ((run (%designated-run run)))
    (%check-read run nil)
    (%on-ui-thread run (lambda ()
                         (let* ((mirror (%run-mirror run))
                                (mnode (%mirror-run-node mirror name)))
                           (and mnode (%mirror-path mirror (mnode-handle mnode))))))))

(defun ui-row (collection-path index &key run)
  "Slice UL -> (values key-path total): the key path of the row at INDEX of
the collection mounted at COLLECTION-PATH, or NIL when that row is not
materialised; the collection's total (NIL when not known). Nothing is
materialised to answer. Any thread; read access, as UI-TREE. A path that
names no mounted collection is a UI-ERROR."
  (check-type index (integer 0))
  (let ((run (%designated-run run)))
    (%check-read run collection-path)
    (%on-ui-thread
     run (lambda ()
           (let* ((mirror (%run-mirror run))
                  (mnode (%mirror-lookup mirror collection-path)))
             (unless (and mnode (typep (mnode-node mnode) 'collection))
               (error 'ui-error
                      :message (format nil "ui-protocol: no collection is mounted at ~S"
                                       collection-path)))
             (let ((row (find index (mnode-children mnode) :key #'mnode-row)))
               (values (and row (append collection-path (list (mnode-key row))))
                       (%current-prop mirror mnode :total))))))))

;;; ---- Waiting ----

(defun %wait-timeout (spec seconds)
  (error 'ui-wait-timeout :spec spec :seconds seconds))

(defun %wait-on-ui-thread (run spec timeout matches)
  "Drive RUN until MATCHES (a thunk) returns paths; time is the backend's. At
the deadline everything that is due is handled, and MATCHES asked again,
before the timeout: BACKEND-WAIT with no time left still says whether
something happened (a message queued, a timer due now)."
  (when (eq *%stepping* run)
    (error 'ui-error :message "UI-WAIT-FOR cannot wait inside the run's own batch"))
  (let* ((backend (ui-run-backend run))
         (deadline (+ (backend-clock backend) timeout)))
    (loop
      (%run-step run 'ui-wait-for)
      (let ((paths (funcall matches)))
        (when paths
          (return paths)))
      (unless (%run-live-p run)
        (error 'ui-error :message "the run ended while UI-WAIT-FOR was waiting"))
      (let* ((left (max 0 (- deadline (backend-clock backend))))
             (woke (let ((*ui* run)
                         (*ui-backend* backend))
                     (backend-wait backend run left))))
        (when (and (zerop left) (not woke))
          (%wait-timeout spec timeout))))))

(defun %wait-off-ui-thread (run spec timeout matches)
  "Check after each of RUN's commits until MATCHES returns paths; real time. When RUN's
UI thread ends meanwhile MATCHES signals it, and with ADOPT-RUN the rest of the wait is
%WAIT-ON-UI-THREAD's, on this thread."
  (let ((deadline (+ (get-internal-real-time)
                     (round (* timeout internal-time-units-per-second)))))
    (flet ((left ()
             (/ (- deadline (get-internal-real-time)) internal-time-units-per-second)))
      (loop
        (let ((box (%make-box)))
          ;; registered before the check: a commit after it wakes the box
          (bt:with-lock-held ((%run-lock run))
            (push box (%run-commit-waiters run)))
          (unwind-protect
               (let ((paths (funcall matches)))
                 (when paths
                   (return paths))
                 (when (%ui-thread-p run)
                   (return (%wait-on-ui-thread run spec (max 0 (left)) matches)))
                 (loop
                   (unless (plusp (left))
                     (%wait-timeout spec timeout))
                   (when (or (%box-wait-seconds box (min (left) +thread-check-seconds+))
                             (%thread-ended-p run))
                     (return))))
            (bt:with-lock-held ((%run-lock run))
              (setf (%run-commit-waiters run)
                    (remove box (%run-commit-waiters run))))))))))

(defun ui-wait-for (spec &key run (timeout 10))
  (check-type timeout (real 0))
  (let ((run (%designated-run run)))
    (destructuring-bind (&key role name class within) spec
      (check-type name (or null string (cons (eql :contains) (cons string null))))
      (%check-read run within)
      (flet ((matches ()
               (%on-ui-thread run (lambda () (%find run role name class within)))))
        (if (%ui-thread-p run)
            (%wait-on-ui-thread run spec timeout #'matches)
            (%wait-off-ui-thread run spec timeout #'matches))))))

;;; ---- Watching ----

(defun ui-watch (function &key run commit)
  (check-type function (or function symbol))
  (let ((run (%designated-run run)))
    (%check-read run nil)
    (%hub-add (bt:with-lock-held ((%run-lock run))
                (or (%run-hub run)
                    (setf (%run-hub run) (%make-hub))))
              function
              (and commit t))))

(defun ui-unwatch (token)
  (check-type token %watch)
  (%hub-remove token))

;;; ---- Screenshots ----

(defun ui-capture (key-path &key run)
  "Any thread, read access. A capture of the node mounted at KEY-PATH, as
BACKEND-CAPTURE returns it. What it is, is what :CAPTURE names in the
BACKEND-CAPABILITIES of the run's backend:
  T or :IMAGE  an image-protocol image
  :TEXT        a list of strings, one per row
  NIL          there is none: UI-NOT-ACTIONABLE with the reason :unsupported
UI-NOT-ACTIONABLE also with :denied and :missing."
  (let ((run (%designated-run run)))
    ;; access, then the capability, then the node
    (%check-read run key-path)
    (%on-ui-thread
     run
     (lambda ()
       (let ((backend (ui-run-backend run)))
         (unless (getf (backend-capabilities backend) :capture)
           (%not-actionable run :capture key-path :unsupported))
         (let ((mnode (%locate (%run-mirror run) key-path)))
           (unless mnode
             (%not-actionable run :capture key-path :missing))
           (let ((*ui* run)
                 (*ui-backend* backend))
             (backend-capture backend (mnode-handle mnode)))))))))
