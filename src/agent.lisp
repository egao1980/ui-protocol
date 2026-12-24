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
    (:dialog dialog file-chooser)
    (:alert alert)
    (:button tray button canvas:submit-button)
    (:menubar menu-bar)
    (:menu menu)
    (:menuitem menu-item)
    (:separator menu-separator)
    (:textbox canvas:text-input canvas:textarea canvas:date-input)
    (:spinbutton canvas:number-input)
    (:checkbox canvas:checkbox)
    (:combobox canvas:select-input)
    (:tablist canvas:tabs)
    (:table canvas:table)
    (:form canvas:form)
    (:list canvas:kv-list)
    (:status canvas:badge)
    (:code canvas:code-block)
    (:text text)
    (:image canvas:chart drawing-view)))

;;; ---- Names ----

(defun %non-empty (value)
  (and (stringp value) (plusp (length value)) value))

(defun %written-a11y (node)
  (and (typep node 'ui-node) (node-a11y node)))

(defgeneric node-name (node)
  (:documentation "The accessible name of NODE, a non-empty string, or NIL: its
:A11Y :LABEL, else what its class shows as a name (label, title, summary,
legend, caption, tooltip, text).")
  (:method (node)
    (declare (ignore node))
    nil)
  (:method :around (node)
    (or (%non-empty (getf (%written-a11y node) :label))
        (%non-empty (call-next-method)))))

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
    (canvas:badge-text canvas:badge)))

(defmethod node-name ((node alert))
  (or (%non-empty (alert-title node)) (alert-text node)))

;;; ---- Actions ----

(defparameter +agent-actions+
  '(:click :change :toggle :select :sort :page :activate :range :submit :choose :cancel
    :dismiss :close :focus)
  "The agent actions, in the order NODE-ACTIONS lists them.")

(defparameter +valued-actions+
  '(:change :toggle :select :sort :page :activate :choose :dismiss)
  "The actions whose payload is (VALUE).")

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

(defun %actions (node sole-window)
  "The actions NODE's handlers and class give, whatever its enabled, visible and
hidden state. SOLE-WINDOW: closing NODE quits the run, so it takes :CLOSE."
  (loop for action in +agent-actions+
        when (case action
               (:dismiss (and (typep node 'alert) (some #'cdr (alert-buttons node))))
               (:focus (%focusable-p node))
               (:close (or (node-handler node :close) sole-window))
               (t (node-handler node action)))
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

(defun %mnode-a11y (mnode)
  (cdr (assoc :a11y (mnode-props mnode))))

(defun %mnode-flag (mirror mnode prop)
  "MNODE's current :ENABLED or :VISIBLE; true for a node without that prop."
  (or (null (assoc prop (mnode-props mnode)))
      (and (%current-prop mirror mnode prop) t)))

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

(defun %actions-now (mirror mnode off)
  "MNODE's actions right now. OFF: an ancestor is disabled or invisible."
  (let ((node (mnode-node mnode)))
    (and (not off)
         (%mnode-on-p mirror mnode)
         (not (getf (%mnode-a11y mnode) :hidden))
         (%actions node (and (typep node 'window)
                             (%only-window-root-p mirror mnode))))))

(defun %merged-names (mnode)
  "The names of the agent nodes below MNODE, in tree order."
  (loop for child in (%agent-children mnode)
        for merged = (getf (%mnode-a11y child) :merge)
        for name = (node-name (mnode-node child))
        append (cond (name (list name))
                     (merged (%merged-names child)))
        unless merged
          append (%merged-names child)))

(defun %agent-name (mnode)
  (or (node-name (mnode-node mnode))
      (and (getf (%mnode-a11y mnode) :merge)
           (let ((names (%merged-names mnode)))
             (and names (format nil "~{~A~^ ~}" names))))))

;;; The state keys per class, from the mirror's current props. GET: prop ->
;;; current value. SECRET: the node's :A11Y has :SECRET.

(defun %present (&rest plist)
  "PLIST without the keys whose value is NIL (a fresh list)."
  (loop for (key value) on plist by #'cddr
        when value
          append (list key value)))

(defun %value-state (get secret)
  (let ((value (funcall get :value)))
    (and value (list :value (if secret :redacted value)))))

(defun %validity-state (get)
  (%present :required (and (funcall get :required) t)
            :error (funcall get :error)))

(defgeneric %node-state (node get secret)
  (:documentation "The state part of NODE's agent node (a fresh plist).")
  (:method (node get secret)
    (declare (ignore node get secret))
    nil))

(macrolet ((define-text-inputs (&rest classes)
             `(progn
                ,@(loop for class in classes
                        collect `(defmethod %node-state ((node ,class) get secret)
                                   (append (%value-state get secret)
                                           (%validity-state get)))))))
  (define-text-inputs canvas:text-input canvas:textarea canvas:number-input
    canvas:date-input))

(defmethod %node-state ((node canvas:select-input) get secret)
  (append (%value-state get secret)
          (%present :options (funcall get :options))
          (%validity-state get)))

(defmethod %node-state ((node canvas:checkbox) get secret)
  (declare (ignore secret))
  (%present :checked (and (funcall get :checked) t)
            :error (funcall get :error)))

(defmethod %node-state ((node menu-item) get secret)
  (declare (ignore secret))
  (%present :checked (and (funcall get :checked) t)))

(defmethod %node-state ((node canvas:details) get secret)
  (declare (ignore secret))
  (%present :open (and (funcall get :open) t)))

(defmethod %node-state ((node canvas:tabs) get secret)
  (declare (ignore secret))
  (%present :active (funcall get :active) :options (funcall get :tabs)))

(defmethod %node-state ((node alert) get secret)
  (declare (ignore secret))
  (let ((text (funcall get :text)))
    (%present :options (mapcar #'car (funcall get :buttons))
              :text (and (not (equal text (node-name node))) text))))

(defmethod %node-state ((node canvas:code-block) get secret)
  (declare (ignore secret))
  (%present :text (funcall get :text)))

(defmethod %node-state ((node canvas:kv-list) get secret)
  (declare (ignore secret))
  (%present :pairs (funcall get :pairs)))

(defmethod %node-state ((node canvas:table) get secret)
  (declare (ignore secret))
  (%present :columns (funcall get :columns) :rows (funcall get :rows)
            :sort (funcall get :sort) :page (funcall get :page)
            :page-count (funcall get :page-count)))

(defmethod %node-state ((node file-chooser) get secret)
  (declare (ignore secret))
  (list* :mode (funcall get :mode)
         (%present :multiple (and (funcall get :multiple) t))))

(defmethod %node-state ((node collection) get secret)
  ;; slice UL: the total (when known), then the offset or the indices
  (declare (ignore secret))
  (%present :total (funcall get :total)
            :offset (funcall get :offset)
            :indices (funcall get :indices)))

(defun %agent-node (mirror mnode path depth off)
  "MNODE's agent node. PATH: its key path (fresh). DEPTH: NIL, or the levels of
children to show. OFF: an ancestor is disabled or invisible. Slice UL: :RUN-KEY
(the name) right after :PATH for a node with a run key, then :INDEX for a row
of a collection."
  (let* ((node (mnode-node mnode))
         (a11y (%mnode-a11y mnode))
         (enabled (%mnode-flag mirror mnode :enabled))
         (visible (%mnode-flag mirror mnode :visible))
         (name (%agent-name mnode))
         (children (and (not (getf a11y :merge)) (%agent-children mnode))))
    (append (list :role (node-role node))
            (and name (list :name name))
            (list :class (mnode-class mnode) :path path)
            (and (run-key-p (mnode-key mnode))
                 (list :run-key (run-key-name (mnode-key mnode))))
            (and (mnode-row mnode) (list :index (mnode-row mnode)))
            (%node-state node (lambda (prop) (%current-prop mirror mnode prop))
                         (getf a11y :secret))
            (and (not enabled) (list :enabled nil))
            (and (not visible) (list :visible nil))
            (list :actions (%actions-now mirror mnode off))
            (cond ((null children) nil)
                  ((eql depth 0) (list :child-count (length children)))
                  (t (list :children
                           (loop with below = (or off (not enabled) (not visible))
                                 for child in children
                                 collect (%agent-node mirror child
                                                      (append path (list (mnode-key child)))
                                                      (and depth (1- depth))
                                                      below))))))))

(defun %not-actionable (run action key-path reason &key payload decision collection)
  (error 'ui-not-actionable :run run :action action :key-path key-path :reason reason
                            :payload payload :decision decision :collection collection))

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
  (let ((mirror (%run-mirror run)))
    (if root
        (multiple-value-bind (mnode ancestors) (%locate mirror root)
          (cond ((null mnode) (%missing run :read root))
                ((%concealed-p mnode ancestors) (%not-actionable run :read root :hidden))
                (t (%agent-node mirror mnode (copy-list root) depth
                                (notevery (lambda (ancestor) (%mnode-on-p mirror ancestor))
                                          ancestors)))))
        (loop for mnode in (and mirror (mirror-roots mirror))
              unless (getf (%mnode-a11y mnode) :hidden)
                collect (%agent-node mirror mnode (list (mnode-key mnode)) depth nil)))))

(defun %role-at (run key-path)
  "UI thread: the role of the node mounted at KEY-PATH, or NIL."
  (let ((mnode (%locate (%run-mirror run) key-path)))
    (and mnode (node-role (mnode-node mnode)))))

(defun %name-matches-p (criterion name)
  (and name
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
    (and window (%current-prop mirror window :title))))

(defun ui-runs ()
  "A fresh list, in start order, of one plist per live run: (:name :title
:backend :state :access). Any thread."
  (loop for run in (%live-runs)
        for access = (ui-run-agent-access run)
        collect (list :name (ui-run-name run)
                      :title (%run-title run)
                      :backend (class-name (class-of (ui-run-backend run)))
                      :state :running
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
                  (context (list (list 'run (ui-run-name run)))))
  "The one policy evaluation of an access check -> the decision. ACTION is the
request's action string; KEY-PATH NIL: no resource; ROLE NIL: no role fact.
POLICY and CONTEXT (slice UV, the access of a view): the policy asked, the
run's :AGENT-ACCESS by default, and the context facts ROLE is added to."
  (stack-policy:evaluate-policy
   policy
   (stack-policy:make-policy-request
    :action action
    :resources (and key-path (list (ui-path-string key-path)))
    :context (append context (and role (list (list 'role role)))))))

(defun %granted-p (run action key-path payload decision)
  "DECISION's effect -> go on (true) or refuse (NIL). :ASK asks the calling
thread's handlers: UI-ACTION-NEEDS-APPROVAL with the restarts APPROVE and DENY;
when no handler takes one, nobody was there to say yes."
  (case (stack-policy:decision-effect decision)
    (:permit t)
    (:ask (restart-case (signal 'ui-action-needs-approval
                                :run run :action action :key-path key-path
                                :payload payload :decision decision)
            (approve ()
              :report "Approve the action."
              t)
            (deny ()
              :report "Deny the action."
              nil)))
    (t nil)))

(defun %check-read (run root)
  "The access check of a read on ROOT (a key path, or NIL), before the tree is
looked at: UI-NOT-ACTIONABLE with action :READ and reason :denied when refused."
  (check-type root list)
  (let* ((role (and root (%on-ui-thread run (lambda () (%role-at run root)))))
         (decision (%decide run "read" root role)))
    (unless (%granted-p run :read root nil decision)
      (%not-actionable run :read root :denied :decision decision))))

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

(defun ui-tree-text (tree)
  "TREE (one agent node, or a list of them) as an outline: one line per node,
two spaces per level: role, name, [key path], the rows note of a collection,
#index of a row, = value, (flags). The rows note (slice UL): rows A-B for a
window by offset (the children not shown by :DEPTH count), runs separated by
a comma for indices (rows 3, 40-41), no rows for an empty window, then
of TOTAL when the total is known."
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
               (when (eq (getf agent-node :class) 'collection)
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
               (let ((cut (getf agent-node :child-count)))
                 (append (and (getf agent-node :checked) (list "checked"))
                         (and (getf agent-node :open) (list "open"))
                         (and (getf agent-node :required) (list "required"))
                         (and (getf agent-node :error) (list "invalid"))
                         (and (null (getf agent-node :enabled t)) (list "disabled"))
                         (and (null (getf agent-node :visible t)) (list "hidden"))
                         (and cut (list (format nil "~D children not shown" cut))))))
             (line (agent-node level)
               (let ((name (getf agent-node :name))
                     (value (value agent-node)))
                 (dotimes (i level)
                   (write-string "  " out))
                 (format out "~(~A~)~@[ ~A~] [~{~A~^ ~}]~@[ ~A~]~@[ #~D~]~@[ = ~A~]~@[ (~{~A~^, ~})~]~%"
                         (symbol-name (getf agent-node :role))
                         (and name (text name))
                         (mapcar #'%key-text (getf agent-node :path))
                         (rows agent-node)
                         (getf agent-node :index)
                         (and value (if (eq (first value) :redacted)
                                        "<redacted>"
                                        (text (first value))))
                         (flags agent-node)))
               (dolist (child (getf agent-node :children))
                 (line child (1+ level)))))
      (if (keywordp (first tree))
          (line tree 0)
          (dolist (agent-node tree)
            (line agent-node 0))))))

;;; ---- Acting ----

(defun %form-fields (mirror mnode redact)
  "The field plist of the input descendants of MNODE (a form), in tree order:
(intern (string-upcase name) :keyword) -> the current :VALUE (\"\" for NIL); a
checkbox only when checked. REDACT: :REDACTED for the value of a :SECRET input."
  (let ((fields '()))
    (labels ((walk (parent)
               (dolist (child (mnode-children parent))
                 (let ((node (mnode-node child)))
                   (when (and (typep node 'canvas:input-component)
                              (or (not (typep node 'canvas:checkbox))
                                  (%current-prop mirror child :checked)))
                     (push (intern (string-upcase (%current-prop mirror child :name)) :keyword)
                           fields)
                     (push (if (and redact (getf (%mnode-a11y child) :secret))
                               :redacted
                               (or (%current-prop mirror child :value) ""))
                           fields)))
                 (walk child))))
      (walk mnode))
    (nreverse fields)))

(defun %payload (mirror mnode action value &key shown)
  "The payload list BACKEND-PERFORM gets for ACTION on MNODE. SHOWN: the form of
it for logs and conditions: (:redacted) for a :SECRET node, :REDACTED for a
form's :SECRET fields. :RANGE (slice UL): VALUE is (offset count), and that
is the payload."
  (let* ((node (mnode-node mnode))
         (payload (cond ((eq action :range) (copy-list value))
                        ((member action +valued-actions+) (list value))
                        ((not (eq action :submit)) nil)
                        ((typep node 'canvas:form) (list (%form-fields mirror mnode shown)))
                        ((typep node '(or canvas:text-input canvas:textarea))
                         (list (or (%current-prop mirror mnode :value) ""))))))
    (if (and shown payload (getf (%mnode-a11y mnode) :secret))
        (list :redacted)
        payload)))

(defun %act-reason (mirror mnode ancestors action)
  "Why ACTION cannot be done to MNODE now, or NIL: :hidden, :disabled,
:no-handler, checked in that order, ancestors included."
  (let ((line (append ancestors (list mnode))))
    (cond ((or (%concealed-p mnode ancestors)
               (notevery (lambda (m) (%mnode-flag mirror m :visible)) line))
           :hidden)
          ((notevery (lambda (m) (%mnode-flag mirror m :enabled)) line)
           :disabled)
          ((not (member action (%actions-now mirror mnode nil)))
           :no-handler))))

(defun %act-facts (run key-path action value)
  "UI thread, step 1 -> (reason role shown-payload collection). COLLECTION: for
the reason :outside-window, the key path of the collection to ask a range of."
  (let ((mirror (%run-mirror run)))
    (multiple-value-bind (mnode ancestors) (%locate mirror key-path)
      (if mnode
          (list (%act-reason mirror mnode ancestors action)
                (node-role (mnode-node mnode))
                (%payload mirror mnode action value :shown t)
                nil)
          (let ((collection (%window-over mirror key-path)))
            (list (if collection :outside-window :missing)
                  nil
                  (cond ((eq action :range) (copy-list value))
                        ((member action +valued-actions+) (list value)))
                  collection))))))

(defun %act-judge (run mnode action payload base agent)
  "UI thread: the event rules on an agent action that names what it read. BASE:
a plist of :COMMIT (the commit the agent's read showed), :SAW (the value it
read) and :FORCED (the stale rule a restart asked for). The action is judged
as the event it dispatches (BACKEND-PERFORM's default method), from the view
:AGENT, by the principal (:agent AGENT) -> NIL, or (reason text current).
:FOCUS dispatches no event and is not judged."
  (unless (eq action :focus)
    (let* ((handle (mnode-handle mnode))
           (name (if (eq action :dismiss) :button action))
           (payload (if (eq action :dismiss) (list (first payload)) payload))
           (principal (list :agent agent))
           (id :act))
      (%note-principal run principal)
      (destructuring-bind (&key commit (saw nil saw-p) forced) base
        (multiple-value-bind (facts target)
            (apply #'%event-facts run :agent id handle name (or commit (%run-commit run))
                   payload :author agent :forced forced
                   (and saw-p (list :saw saw)))
          (multiple-value-bind (reason rank facts)
              (%judge run id facts
                      (lambda ()
                        (multiple-value-bind (kind message)
                            (%event-message (%run-mirror run) handle name payload)
                          (and (eq kind :message)
                               (%trial run message :agent agent :principal principal)))))
            (when reason
              (list reason
                    (ui-refusal-text reason (%explain-refusal run id reason rank facts) run)
                    (and target (%shown-value run handle target))))))))))

(defun %act-perform (run key-path action value ticket off-thread &optional base)
  "UI thread, steps 4 and 5 -> NIL; or the reason (a keyword) when the node
stopped being actionable since step 1; or, with BASE (UI-ACT's :commit and
:saw), (reason text current) when the event rules refuse the action: judged
and performed in one UI-thread call, so nothing changes between the two. With
a message queued: outside a batch, run the batch here; inside one (a hop from
another thread), give TICKET the box its caller waits on."
  (let ((mirror (%run-mirror run)))
    (multiple-value-bind (mnode ancestors) (%locate mirror key-path)
      (or (if mnode (%act-reason mirror mnode ancestors action) :missing)
          (let ((backend (ui-run-backend run))
                (payload (%payload mirror mnode action value)))
            (or (and base (%act-judge run mnode action payload base (%ticket-agent ticket)))
                (progn
                  (let ((*ui* run)
                        (*ui-backend* backend)
                        (*%ticket* ticket))
                    (backend-perform backend (mnode-handle mnode) action payload))
                  (when (eq (%ticket-state ticket) :queued)
                    (cond ((not (eq *%stepping* run))
                           (%run-step run 'ui-act))
                          (off-thread
                           (let ((box (%make-box)))
                             (setf (%ticket-box ticket) box)
                             (bt:with-lock-held ((%run-lock run))
                               (push box (%run-waiters run)))))))
                  nil)))))))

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
  (destructuring-bind (reason role shown collection)
      (%on-ui-thread run (lambda () (%act-facts run key-path action value)))
    (when reason
      (%not-actionable run action key-path reason :payload shown :collection collection))
    (let ((decision (%decide run (string-downcase action) key-path role))
          (fields (list* :run (ui-run-name run) :key-path key-path :action action
                         :caller agent (and shown (list :payload shown))))
          ;; what became of the action: :PERFORMED, a refusal's reason, or NIL
          ;; (the node stopped being actionable: one of the call's own checks)
          (became :performed))
      (unless (%granted-p run action key-path shown decision)
        (apply #'stack-log:warn "ui-act refused" (append fields (list :reason :denied)))
        (%not-actionable run action key-path :denied :payload shown :decision decision))
      (let ((off-thread (not (%ui-thread-p run)))
            (forced nil))
        (unwind-protect
             (loop
               (let* ((ticket (%make-ticket agent))
                      (judged (and base (append base (and forced (list :forced forced)))))
                      (outcome (%on-ui-thread
                                run (lambda ()
                                      (%act-perform run key-path action value ticket
                                                    off-thread judged))))
                      (box (%ticket-box ticket)))
                 (cond ((null outcome)
                        (setf became :performed)
                        (return
                         (cond ;; the ticket holds the commit number of its report
                           (box (let ((plist (%box-wait box)))
                                  (values plist (%ticket-commit ticket))))
                           ((eq (%ticket-state ticket) :done)
                            (values (%ticket-result ticket) (%ticket-commit ticket)))
                           (t (values (list :ops 0 :changed nil :closed nil)
                                      (ui-run-commit run))))))
                       ((symbolp outcome)
                        (setf became nil)
                        (%not-actionable run action key-path outcome :payload shown))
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
          (cond ((eq became :performed)
                 (apply #'stack-log:info "ui-act" fields))
                (became
                 (apply #'stack-log:warn "ui-act refused"
                        (append fields (list :reason became))))))))))

(defun ui-act (key-path action &key value run commit (saw nil saw-p))
  (check-type action symbol)
  (check-type commit (or null integer))
  (when (eq action :range)
    ;; slice UL: the two numbers of the event's payload
    (unless (typep value '(cons (integer 0) (cons (integer 0) null)))
      (error 'type-error :datum value
                         :expected-type '(cons (integer 0) (cons (integer 0) null)))))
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
  "Check after each of RUN's commits until MATCHES returns paths; real time."
  (let ((deadline (+ (get-internal-real-time)
                     (round (* timeout internal-time-units-per-second)))))
    (loop
      (let ((box (%make-box)))
        ;; registered before the check: a commit after it wakes the box
        (bt:with-lock-held ((%run-lock run))
          (push box (%run-commit-waiters run)))
        (unwind-protect
             (let ((paths (funcall matches)))
               (when paths
                 (return paths))
               (let ((left (/ (- deadline (get-internal-real-time))
                              internal-time-units-per-second)))
                 (unless (and (plusp left) (%box-wait-seconds box left))
                   (%wait-timeout spec timeout))))
          (bt:with-lock-held ((%run-lock run))
            (setf (%run-commit-waiters run) (remove box (%run-commit-waiters run)))))))))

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
