(in-package #:ui-protocol/tests)

;;; debugger-window-test (slice UT; brief: "UT contract", The tool window): the
;;; tool window is an ordinary program on an ordinary run, so these tests read
;;; and drive it through agent access (UI-TREE, UI-FIND, UI-ACT) and the
;;; headless snapshot, by the key paths the contract gives.

(defun debugger-run (inspection &rest keys)
  "A headless run, with :AGENT-ACCESS :ACT, of a tool window of INSPECTION. KEYS are
MAKE-DEBUGGER's; without :FOLLOW the window does not follow."
  (agent-mount (apply #'make-debugger inspection (append keys '(:follow nil)))))

(defmacro with-debugger ((var inspection &rest keys) &body body)
  "BODY with VAR bound to a DEBUGGER-RUN that is always stopped."
  `(let ((,var (debugger-run ,inspection ,@keys)))
     (unwind-protect (progn ,@body)
       (when (ui-run-live-p ,var)
         (ui-stop ,var)))))

(defun panel-path (panel &rest keys)
  (list* "debugger" "panels" panel keys))

(defun show-panel (window panel)
  (ui-act '("debugger" "panels") :select :value panel :run window))

(defun refresh (window)
  (ui-act '("debugger" "bar" "refresh") :click :run window))

(defun status (window)
  (snap-prop window '("debugger" "bar" "status") :string))

(defun agent-node (window path)
  "The agent node at PATH of WINDOW, or NIL when nothing is mounted there."
  (handler-case (ui-tree :run window :root path)
    (ui-not-actionable () nil)))

(defun panel-row-keys (window panel)
  (apply #'child-keys window (panel-path panel "rows")))

(defun table-rows (window path)
  "The rows of the table at PATH, as the agent tree gives them: (index cell ...)."
  (getf (agent-node window path) :rows))

(defun tree-lines (run)
  "The lines of RUN's UI-TREE-TEXT without their indentation."
  (loop for line in (uiop:split-string (ui-tree-text (ui-tree :run run))
                                       :separator '(#\Newline))
        for trimmed = (string-left-trim " " line)
        unless (equal trimmed "")
          collect trimmed))

(defun snapshot-handles (run)
  "The handles of RUN's agent nodes, in tree order."
  (mapcar #'cdr (getf (ui-inspection-snapshot (ui-inspect run)) :handles)))

;;; ---- The window ----

(deftest debugger-window-tree
  (with-bench (run)
    (let* ((inspection (ui-inspect run))
           (program (make-debugger inspection :follow nil))
           (window (agent-mount program)))
      (unwind-protect
           (progn
             (ok (typep program 'debugger))
             (ok (equal (list window) (ui-inspection-windows inspection))
                 "the inspection knows its window")
             (ok (equal (format nil "Debugger: ~A" (ui-run-name run))
                        (getf (first (ui-tree :run window :depth 0)) :name)))
             (ok (equal '(("debugger")) (ui-find :run window :role :window)))
             (ok (equal (format nil "~A: running, commit 1" (ui-run-name run)) (status window)))
             (ok (equal '(("debugger" "bar" "refresh"))
                        (ui-find :run window :role :button :name "Refresh")))
             (ok (null (snap window "debugger" "stop")) "no stop card while nothing is pending")
             (let ((tabs (agent-node window '("debugger" "panels"))))
               (ok (eq :tablist (getf tabs :role)))
               (ok (equal "tree" (getf tabs :active)) "the first panel is shown")
               (ok (equal '(("tree" . "Tree") ("facts" . "Facts") ("changes" . "Changes")
                            ("views" . "Views") ("choices" . "Choices") ("log" . "Log")
                            ("stops" . "Stops"))
                          (getf tabs :options))
                   "a tab per panel: the name in lower case, the label capitalised"))
             (ok (equal '("tree") (child-keys window "debugger" "panels"))
                 "only the active panel is mounted")
             (ok (null (a11y-violations (ui-view program (ui-model window))))
                 "the window names every control"))
        (ui-stop window))
      (ok (null (ui-inspection-windows inspection)) "a window that ended is not listed"))))

(deftest built-in-panels
  (ok (equal '(:tree :facts :changes :views :choices :log :stops) (debugger-panels))))

(deftest panels-option-chooses-the-tabs
  (with-bench (run)
    (with-debugger (window (ui-inspect run) :panels '(:stops :facts))
      (let ((tabs (agent-node window '("debugger" "panels"))))
        (ok (equal '(("stops" . "Stops") ("facts" . "Facts")) (getf tabs :options)))
        (ok (equal "stops" (getf tabs :active))))
      (show-panel window "facts")
      (ok (equal '("facts") (child-keys window "debugger" "panels"))))))

;;; ---- Status, refresh, follow ----

(deftest refresh-shows-the-target
  (with-bench (run)
    (with-debugger (window (ui-inspect run))
      (send-step run :add)
      (ok (search "commit 1" (status window)) "without follow the window keeps its snapshot")
      (refresh window)
      (ok (equal (format nil "~A: running, commit 2" (ui-run-name run)) (status window)))
      (ok (equal "text \"1\" [main count]"
                 (snap-prop window (panel-path "tree" "rows" (ui-handle run '("main" "count")))
                            :label))
          "the tree panel shows the new count"))))

(deftest follow-refreshes-on-the-clock
  (with-bench (run)
    (with-debugger (window (ui-inspect run) :follow 1)
      (send-step run :add)
      (ok (search "commit 1" (status window)))
      (ui-advance window 1)
      (ok (search "commit 2" (status window)) "the follow timer saw the new commit")
      (ui-ops window :clear t)
      (ui-advance window 3)
      (ok (null (ui-ops window)) "a target that did not change costs the window no op"))))

(deftest ended-target-is-shown-and-refresh-is-off
  (with-bench (run)
    (with-debugger (window (ui-inspect run) :follow 1)
      (ok (snap-prop window '("debugger" "bar" "refresh") :enabled))
      (ui-stop run)
      (ui-advance window 1)
      (ok (equal (format nil "~A: done, commit ~D" (ui-run-name run) (ui-run-commit run))
                 (status window)))
      (ok (null (snap-prop window '("debugger" "bar" "refresh") :enabled))
          "nothing to refresh from"))))

;;; ---- The tree panel ----

(deftest tree-panel-rows-are-the-nodes
  (with-bench (run)
    (with-debugger (window (ui-inspect run))
      (let ((rows (agent-node window (panel-path "tree" "rows")))
            (handles (snapshot-handles run)))
        (ok (eq :list (getf rows :role)))
        (ok (equal "Nodes" (getf rows :name)))
        (ok (eql 5 (getf rows :total)))
        (ok (eql 0 (getf rows :offset)))
        (ok (equal handles (panel-row-keys window "tree")) "a row is keyed by its node's handle")
        (ok (equal (tree-lines run)
                   (loop for handle in handles
                         collect (snap-prop window (panel-path "tree" "rows" handle) :label)))
            "and labelled with the node's line of UI-TREE-TEXT")
        (ok (null (snap window "debugger" "panels" "tree" "node")) "nothing selected yet")))))

(deftest selecting-a-node-shows-it
  (with-bench (run)
    (with-debugger (window (ui-inspect run))
      (let ((handle (ui-handle run '("main" "add"))))
        (ui-act (panel-path "tree" "rows" handle) :click :run window)
        (let ((pairs (snap-prop window (panel-path "tree" "node") :pairs)))
          (ok (equal '("path" "handle" "role" "name" "class" "actions")
                     (mapcar #'car (subseq pairs 0 (min 6 (length pairs)))))
              "the first pairs, in order")
          (ok (equal "main/add" (cdr (assoc "path" pairs :test #'equal))))
          (ok (equal (ut-print handle) (cdr (assoc "handle" pairs :test #'equal))))
          (ok (equal (ut-print :button) (cdr (assoc "role" pairs :test #'equal))))
          (ok (equal "Add" (cdr (assoc "name" pairs :test #'equal))))
          (ok (equal (ut-print 'button) (cdr (assoc "class" pairs :test #'equal))))
          (ok (equal (ut-print '(:click :focus)) (cdr (assoc "actions" pairs :test #'equal)))))
        (let ((text (getf (agent-node window (panel-path "tree" "node-facts")) :text)))
          (ok (equal (format nil "~{~A~^~%~}"
                             (mapcar #'ut-print
                                     (remove-if-not (lambda (fact) (member handle (rest fact)))
                                                    (ui-facts run))))
                     text)
              "the facts that name the handle, one per line")
          (ok (search (ut-print (list :handler handle :click)) text))))
      (fire-step run '("main" "name") :change "Ada")
      (refresh window)
      ;; a state key of the node comes after the fixed pairs
      (ui-act (panel-path "tree" "rows" (ui-handle run '("main" "name"))) :click :run window)
      (ok (equal (ut-print "Ada")
                 (cdr (assoc "value" (snap-prop window (panel-path "tree" "node") :pairs)
                             :test #'equal)))
          "the node's state, after the fixed pairs"))))

(defun wide-program (count)
  "A window with COUNT texts."
  (make-program
   :view (lambda (model)
           (declare (ignore model))
           (window (list (stack (loop for i below count
                                      collect (text (format nil "t~D" i) :key (format nil "t~D" i)))
                                :key "items"))
                   :key "w" :title "Wide"))))

;;; Large trees go through COLLECTION: the tool window mounts a window of rows,
;;; not a row per node of the target.
(deftest large-target-is-windowed
  (with-agent-run (run (wide-program 300) :access :read :name (unique-run-name "wide"))
    (let ((handles (snapshot-handles run))
          (rows-path (panel-path "tree" "rows")))
      (ok (= 302 (length handles)))
      (with-debugger (window (ui-inspect run) :rows 20)
        (ok (eql 302 (getf (agent-node window rows-path) :total)))
        (ok (equal (subseq handles 0 20) (panel-row-keys window "tree")) "the first twenty rows")
        (ok (< (length (ui-facts window :mounted)) 60)
            "the tool window's own tree does not grow with the target")
        (ui-act rows-path :range :value '(100 20) :run window)
        (ok (eql 100 (getf (agent-node window rows-path) :offset)))
        (ok (equal (subseq handles 100 120) (panel-row-keys window "tree")) "the window moved")
        (multiple-value-bind (path total) (ui-row rows-path 100 :run window)
          (ok (equal (append rows-path (list (nth 100 handles))) path))
          (ok (eql 302 total)))
        (ok (null (ui-row rows-path 5 :run window)) "a row outside the window is not mounted")))))

;;; ---- The facts panel ----

(defun relation-options (facts)
  (cons "all" (sort (remove-duplicates (mapcar (lambda (fact) (string-downcase (first fact))) facts)
                                       :test #'equal)
                    #'string<)))

(deftest facts-panel-shows-the-base
  (with-bench (run)
    (with-debugger (window (ui-inspect run))
      (show-panel window "facts")
      (let ((facts (ui-facts run))
            (rows (agent-node window (panel-path "facts" "rows")))
            (relation (agent-node window (panel-path "facts" "relation"))))
        (ok (equal "Facts" (getf rows :name)))
        (ok (eql (length facts) (getf rows :total)))
        (ok (equal (mapcar #'ut-print facts) (panel-row-keys window "facts"))
            "a row is keyed by its printed fact, in UI-FACTS' order")
        (ok (equal (ut-print (first facts))
                   (snap-prop window (panel-path "facts" "rows" (ut-print (first facts))) :label)))
        (ok (equal "Relation" (getf relation :name)))
        (ok (equal "all" (getf relation :value)))
        (ok (equal (relation-options facts) (getf relation :options))))
      (ui-act (panel-path "facts" "relation") :change :value "handler" :run window)
      (ok (equal (mapcar #'ut-print (ui-facts run :handler)) (panel-row-keys window "facts"))
          "one relation")
      (ok (eql (length (ui-facts run :handler))
               (getf (agent-node window (panel-path "facts" "rows")) :total))))))

(deftest facts-panel-answers-a-query-and-says-why
  (let ((run (ut-layout-run)))
    (unwind-protect
         (progn
           (ui-set-view-fact run :display :width 800)
           (with-debugger (window (ui-inspect run))
             (show-panel window "facts")
             (ok (equal "Query" (getf (agent-node window (panel-path "facts" "query")) :name)))
             (ui-act (panel-path "facts" "query") :change :value "(:wide ?v)" :run window)
             (ok (equal (list (ut-print '(:wide :display))) (panel-row-keys window "facts"))
                 "the answers, as instances of the pattern")
             (ok (null (snap window "debugger" "panels" "facts" "why")) "nothing asked yet")
             ;; why a derived fact holds: the base facts of its proof
             (ui-act (panel-path "facts" "rows" (ut-print '(:wide :display))) :click :run window)
             (ok (equal (ut-print '(:view-fact :display :width 800))
                        (getf (agent-node window (panel-path "facts" "why")) :text)))
             ;; an empty query shows the base again; a given fact is its own reason
             (ui-act (panel-path "facts" "query") :change :value "" :run window)
             (ui-act (panel-path "facts" "rows" (ut-print '(:view-fact :display :width 800)))
                     :click :run window)
             (ok (equal "a base fact"
                        (getf (agent-node window (panel-path "facts" "why")) :text)))))
      (ui-stop run))))

;;; ---- Changes, views, the log ----

(deftest changes-panel-counts-from-a-commit
  (with-bench (run)
    (send-step run :add)
    (with-debugger (window (ui-inspect run))
      (show-panel window "changes")
      (let ((changes (ui-changes-since 0 :run run))
            (table (agent-node window (panel-path "changes" "changes"))))
        (ok (equal '("Commit" "Change" "Path" "Prop" "By" "Views")
                   (mapcar (lambda (column) (getf column :header)) (getf table :columns))))
        (ok (= (length changes) (length (getf table :rows))) "a row per change")
        (ok (equal '("1" ":CREATED" "main")
                   (subseq (rest (first (getf table :rows))) 0 3))
            "the commit, the change, the key path as a path string"))
      (ok (eql 0 (getf (agent-node window (panel-path "changes" "since")) :value)))
      (ok (null (snap window "debugger" "panels" "changes" "incomplete")))
      ;; Mark: count from the snapshot's commit
      (ui-act (panel-path "changes" "mark") :click :run window)
      (ok (eql 2 (getf (agent-node window (panel-path "changes" "since")) :value)))
      (ok (null (table-rows window (panel-path "changes" "changes"))))
      (send-step run :add)
      (refresh window)
      (ok (= (length (ui-changes-since 2 :run run))
             (length (table-rows window (panel-path "changes" "changes"))))
          "what changed since the mark")
      (ui-act (panel-path "changes" "since") :change :value 1 :run window)
      (ok (= (length (ui-changes-since 1 :run run))
             (length (table-rows window (panel-path "changes" "changes"))))))))

(deftest changes-panel-says-when-the-run-forgot
  (with-bench (run :commit-history 1)
    (send-step run :add)
    (send-step run :add)
    (with-debugger (window (ui-inspect run))
      (show-panel window "changes")
      (ok (null (nth-value 2 (ui-changes-since 0 :run run))) "(the run keeps one commit)")
      (ok (snap window "debugger" "panels" "changes" "incomplete")
          "the panel says the commits asked for are gone"))))

(deftest views-panel-shows-views-and-results
  (with-bench (run)
    (let ((view (make-headless-view run :id "tab" :class :compact :principal "Ada")))
      (headless-view-fire view '("main" "name") :change "Bo")
      (ui-deliver run "tab" '((:id 9 :handle 999 :event :click))))
    (with-debugger (window (ui-inspect run))
      (show-panel window "views")
      (let ((views (agent-node window (panel-path "views" "views"))))
        (ok (equal '("Id" "Class" "Link" "Principal" "Root" "Transport")
                   (mapcar (lambda (column) (getf column :header)) (getf views :columns))))
        (ok (equal (list (list 0 "tab" (ut-print :compact) (ut-print :connected)
                               (ut-print '(:person "Ada")) "" ""))
                   (getf views :rows))
            "a row per view; no root and no transport are empty cells"))
      (let ((pairs (snap-prop window (panel-path "views" "run") :pairs)))
        (ok (equal (list (cons "view-class" (ut-print :full))
                         (cons "mirrors" (ut-print '(:full))))
                   pairs)))
      (let ((results (agent-node window (panel-path "views" "results"))))
        (ok (equal '("View" "Id" "Status" "Reason" "Text")
                   (mapcar (lambda (column) (getf column :header)) (getf results :columns))))
        (ok (= 2 (length (getf results :rows))))
        (ok (equal (list "tab" (ut-print 9) (ut-print :refused) (ut-print :gone)
                         (getf (ui-explain run "tab" 9) :text))
                   (rest (second (getf results :rows))))
            "the refusal, with UI-EXPLAIN's text as it is")))))

(deftest log-panel-shows-the-act-log
  (with-bench (run :access :act)
    (let ((*ui-agent* "claude"))
      (ui-act '("main" "add") :click :run run))
    (with-debugger (window (ui-inspect run))
      (show-panel window "log")
      (let ((acts (agent-node window (panel-path "log" "acts"))))
        (ok (equal '("Commit" "Agent" "Action" "Path" "Payload" "Outcome" "Reason")
                   (mapcar (lambda (column) (getf column :header)) (getf acts :columns))))
        (ok (equal (list (list 0 "2" "claude" (ut-print :click) "main/add" "" (ut-print :performed) ""))
                   (getf acts :rows)))))))

(deftest choices-panel-shows-each-choose
  (let ((run (ut-layout-run)))
    (unwind-protect
         (progn
           (ui-set-view-fact run :display :width 800)
           (with-debugger (window (ui-inspect run) :panels '(:choices))
             (let ((choices (agent-node window (panel-path "choices" "choices"))))
               (ok (equal '("Path" "View" "Chosen" "Alternatives" "Depends" "Because")
                          (mapcar (lambda (column) (getf column :header)) (getf choices :columns))))
               (ok (equal (list (list 0 "w/layout" (ut-print :display) (ut-print :wide)
                                      (ut-print '(:wide :narrow))
                                      (ut-print (getf (first (ui-choices :run run)) :depends))
                                      (ut-print '((:view-fact :display :width 800)))))
                          (getf choices :rows))))))
      (ui-stop run))))

;;; ---- Panels are parts ----

(defmethod debugger-panel ((name (eql :ut-notes)) snapshot state)
  (declare (ignore state))
  (list (text (format nil "commit ~D" (getf snapshot :commit)) :key "note")))

(deftest a-program-adds-its-own-panel
  (with-bench (run)
    (with-debugger (window (ui-inspect run) :panels '(:tree :ut-notes))
      (ok (equal '(("tree" . "Tree") ("ut-notes" . "Ut-Notes"))
                 (getf (agent-node window '("debugger" "panels")) :options)))
      (show-panel window "ut-notes")
      (ok (equal "commit 1" (snap-prop window (panel-path "ut-notes" "note") :string))
          "the panel's nodes, under the panel's name")
      (send-step run :add)
      (refresh window)
      (ok (equal "commit 2" (snap-prop window (panel-path "ut-notes" "note") :string))
          "a panel is a function of the snapshot"))))
