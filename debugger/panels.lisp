(in-package #:stack-ui-debugger)

;;; The built-in panels: methods of DEBUGGER-PANEL over the snapshot and the
;;; panel's own state (brief: "UT contract", the table of the panels).
;;;
;;; - A list that grows with the target is a COLLECTION: at most ROWS rows of it are
;;;   mounted, and a row's key is the identity of its item (a handle, a printed fact).
;;; - Every datum is printed one way (%PRINT); a name or a text is shown as it is; NIL
;;;   is an empty cell.
;;; - Query is read as Value is (typed-text.lisp): standard syntax, no symbol of
;;;   another package, nothing circular, a bounded size. A keyword :?X is no logic
;;;   variable. A text that does not read, or that the logic backend refuses, leaves
;;;   the rows as they were: it is a pattern being typed.
;;; - The answers of a query and of why are asked of the target as the snapshot is:
;;;   there at once on its UI thread, else a message that names what it answers, and
;;;   dropped when that is asked no more. They are asked again with every snapshot.

;;; ---- Printing ----

(defun %print (datum)
  "PRIN1 under standard syntax with *PACKAGE* the KEYWORD package. A datum with no
readable form prints as it does without *PRINT-READABLY*."
  (with-standard-io-syntax
    (let ((*package* (find-package '#:keyword)))
      (handler-case (prin1-to-string datum)
        (print-not-readable ()
          (let ((*print-readably* nil)) (prin1-to-string datum)))))))

(defun %datum (datum)
  (if (null datum) "" (%print datum)))

(defun %path (key-path)
  (if (null key-path) "" (stack-ui:ui-path-string key-path)))

(defun %name (name)
  "A string as it is, any other datum printed."
  (if (stringp name) name (%datum name)))

(defun %lines (data)
  (format nil "~{~A~^~%~}" (mapcar #'%print data)))

;;; ---- Parts ----

(defun %window-of (items state)
  "The rows of ITEMS that STATE's window shows -> (values rows offset total)."
  (let* ((total (length items))
         (offset (min (or (getf state :offset) 0) (max 0 (1- total)))))
    (values (subseq items offset (min total (+ offset (getf state :rows)))) offset total)))

(defun %list-of (items state panel label row)
  "A COLLECTION keyed \"rows\" of the window on ITEMS; ROW makes the node of one."
  (multiple-value-bind (rows offset total) (%window-of items state)
    (stack-ui:collection (mapcar row rows)
                         :key "rows" :total total :offset offset
                         :on-range (list :set panel :offset)
                         :a11y (list :label label))))

(defun %table (key caption columns rows)
  "A table with the headers COLUMNS; ROWS: lists of cell texts in that order."
  (let ((names (loop for column in columns
                     collect (intern (string-upcase column) '#:keyword))))
    (stack-ui:table (loop for row in rows
                          collect (loop for name in names
                                        for cell in row
                                        collect name collect cell))
                    (loop for column in columns
                          for name in names
                          collect (canvas:column column name))
                    :key key :caption caption)))

;;; ---- :tree ----

(defun %nodes (tree)
  "The nodes of an agent tree, in tree order."
  (let ((nodes '()))
    (labels ((walk (node)
               (push node nodes)
               (mapc #'walk (getf node :children))))
      (mapc #'walk tree))
    (nreverse nodes)))

(defun %node-line (node)
  "NODE's line of UI-TREE-TEXT."
  (string-trim '(#\Space #\Newline) (stack-ui:ui-tree-text (list node) :depth 0)))

(defun %node-pairs (node handle)
  (append (list (cons "path" (%path (getf node :path)))
                (cons "handle" (%datum handle))
                (cons "role" (%datum (getf node :role)))
                (cons "name" (%name (getf node :name)))
                (cons "class" (%datum (getf node :class)))
                (cons "actions" (%datum (getf node :actions))))
          (loop for (key value) on node by #'cddr
                unless (member key '(:path :role :name :class :actions :children :child-count))
                  collect (cons (%key key) (%datum value)))))

(defmethod debugger-panel ((name (eql :tree)) snapshot state)
  (let* ((rows (loop for node in (%nodes (getf snapshot :tree))
                     for (nil . handle) in (getf snapshot :handles)
                     collect (cons handle node)))
         (selected (assoc (getf state :selected) rows)))
    (list* (%list-of rows state name "Nodes"
                     (lambda (row)
                       (stack-ui:button (%node-line (cdr row))
                                        :key (car row)
                                        :on-click (list :set name :selected (car row)))))
           (and selected
                (list (stack-ui:kv-list (%node-pairs (cdr selected) (car selected)) :key "node")
                      (stack-ui:code-block
                       (%lines (remove-if-not (lambda (fact) (member (car selected) (rest fact)))
                                              (getf snapshot :facts)))
                       :key "node-facts"))))))

;;; ---- :facts ----

(defun %relations (facts)
  "The names of the relations of FACTS in lower case, sorted."
  (let ((names '()))
    (dolist (fact facts)
      (pushnew (first fact) names))
    (sort (remove-duplicates (mapcar #'%key names) :test #'equal) #'string<)))

(defun %shown-facts (snapshot state)
  "What the panel lists: the answers of the query, or the base, or one relation."
  (let ((relation (getf state :relation)))
    (cond ((getf state :pattern) (getf state :answers))
          ((null relation) (getf snapshot :facts))
          (t (remove relation (getf snapshot :facts)
                     :key (lambda (fact) (%key (first fact))) :test-not #'equal)))))

(defmethod debugger-panel ((name (eql :facts)) snapshot state)
  (list* (stack-ui:select-input "relation" (cons "all" (%relations (getf snapshot :facts)))
                                :key "relation" :label "Relation"
                                :value (or (getf state :relation) "all")
                                :on-change '(:relation))
         (stack-ui:text-input "query" :key "query" :label "Query"
                                      :value (or (getf state :query) "")
                                      :on-change '(:query))
         (%list-of (%shown-facts snapshot state) state name "Facts"
                   (lambda (fact)
                     (let ((text (%print fact)))
                       (stack-ui:button text :key text :on-click (list :why text)))))
         (and (getf state :why)
              (list (stack-ui:code-block (getf state :why) :key "why")))))

(defun %named-variables (pattern)
  "PATTERN with a variable of its own for each anonymous ?, so that an answer is an
instance of all of it."
  (cond ((consp pattern)
         (cons (%named-variables (car pattern)) (%named-variables (cdr pattern))))
        ((and (symbolp pattern) (string= pattern "?")) (gensym "?"))
        (t pattern)))

(defun %answers (run pattern)
  "The target's UI thread. The answers of PATTERN as its instances, or :REFUSED."
  (handler-case
      (let ((pattern (%named-variables pattern)))
        (remove-duplicates (loop for answer in (stack-ui:ui-query run pattern)
                                 collect (sublis answer pattern))
                           :test #'equal :from-end t))
    (error () :refused)))

(defun %why (run fact)
  "The target's UI thread. The text that says why FACT holds."
  (handler-case
      (let ((base (values (stack-ui:ui-why run fact))))
        (cond ((null base) "does not hold")
              ((equal base (list fact)) "a base fact")
              (t (%lines base))))
    (error (condition) (%text-of condition))))

(defun %ask-target (program model function message)
  "FUNCTION of the target run, on its UI thread: MODEL with the answer now, or later
by MESSAGE with the answer at its end."
  (if stack-ui:*ui-speculating*
      model
      (let ((window stack-ui:*ui*)
            (inspection (debugger-inspection program)))
        (multiple-value-bind (value now)
            (%call-target inspection
                          (lambda () (funcall function (ui-inspection-run inspection)))
                          (lambda (value)
                            (stack-ui:ui-send (append message (list value)) window)))
          (if now
              (%panel-update program model (first message) (append (rest message) (list value)))
              model)))))

(defun %ask-query (program model pattern)
  (%ask-target program model (lambda (run) (%answers run pattern)) (list :answers pattern)))

(defun %ask-why (program model fact)
  (%ask-target program model (lambda (run) (%why run fact)) (list :because fact)))

(defun %query (program model text)
  "TEXT is in Query."
  (let ((model (%put-panel model :facts :query text)))
    (if (%blank-p text)
        (%put-panel model :facts :asked nil :pattern nil :answers nil
                                 :offset 0 :fact nil :why nil)
        (let ((pattern (handler-case (%read-text text) (error () nil))))
          (if (consp pattern)
              (%ask-query program (%put-panel model :facts :asked pattern) pattern)
              model)))))

(defun %panels-look (program model)
  "MODEL has a new snapshot: ask again what the panels ask the target besides it."
  (let* ((state (%panel-state model :facts))
         (pattern (getf state :pattern))
         (fact (getf state :fact)))
    (when pattern (setf model (%ask-query program model pattern)))
    (when fact (setf model (%ask-why program model fact)))
    model))

;;; ---- :changes ----

(defmethod debugger-panel ((name (eql :changes)) snapshot state)
  (let ((since (or (getf state :since) 0)))
    (list* (stack-ui:number-input "since" :key "since" :label "Since" :value since
                                          :on-change '(:since))
           (stack-ui:button "Mark" :key "mark"
                                   :on-click (list :since (getf snapshot :commit)))
           (append
            ;; a snapshot that counts from another commit (a stop's) says nothing
            ;; about this one
            (and (getf snapshot :tree)
                 (eql since (getf snapshot :since))
                 (not (getf snapshot :complete))
                 (list (stack-ui:text (format nil "The run no longer keeps every commit since ~D."
                                              since)
                                      :key "incomplete")))
            (list (%table "changes" "Changes" '("Commit" "Change" "Path" "Prop" "By" "Views")
                          (loop for change in (getf snapshot :changes)
                                when (> (getf change :commit) since)
                                  collect (list (%datum (getf change :commit))
                                                (%datum (getf change :change))
                                                (%path (getf change :path))
                                                (%datum (getf change :prop))
                                                (%datum (getf change :by))
                                                (%datum (getf change :views))))))))))

;;; ---- :views, :choices, :log, :stops ----

(defmethod debugger-panel ((name (eql :views)) snapshot state)
  (declare (ignore state))
  (list (%table "views" "Views" '("Id" "Class" "Link" "Principal" "Root" "Transport")
                (loop for view in (getf snapshot :views)
                      collect (list (%name (getf view :id))
                                    (%datum (getf view :class))
                                    (%datum (getf view :link))
                                    (%datum (getf view :principal))
                                    (%path (getf view :root))
                                    (%datum (getf view :transport)))))
        (stack-ui:kv-list (list (cons "view-class" (%datum (getf snapshot :view-class)))
                                (cons "mirrors" (%datum (getf snapshot :mirrors))))
                          :key "run")
        (%table "results" "Results" '("View" "Id" "Status" "Reason" "Text")
                (loop for (view . explanations) in (getf snapshot :results)
                      append (loop for explanation in explanations
                                   collect (list (%name view)
                                                 (%datum (getf explanation :id))
                                                 (%datum (getf explanation :status))
                                                 (%datum (getf explanation :reason))
                                                 (%name (getf explanation :text))))))))

(defmethod debugger-panel ((name (eql :choices)) snapshot state)
  (declare (ignore state))
  (list (%table "choices" "Choices"
                '("Path" "View" "Chosen" "Alternatives" "Depends" "Because")
                (loop for choice in (getf snapshot :choices)
                      collect (list (%path (getf choice :path))
                                    (%name (getf choice :view))
                                    (%datum (getf choice :chosen))
                                    (%datum (getf choice :alternatives))
                                    (%datum (getf choice :depends))
                                    (%datum (getf choice :because)))))))

(defmethod debugger-panel ((name (eql :log)) snapshot state)
  (declare (ignore state))
  (list (%table "acts" "Act log"
                '("Commit" "Agent" "Action" "Path" "Payload" "Outcome" "Reason")
                (loop for act in (getf snapshot :acts)
                      collect (list (%datum (getf act :commit))
                                    (%name (getf act :agent))
                                    (%datum (getf act :action))
                                    (%path (getf act :path))
                                    (%datum (getf act :payload))
                                    (%datum (getf act :outcome))
                                    (%datum (getf act :reason)))))))

(defmethod debugger-panel ((name (eql :stops)) snapshot state)
  (declare (ignore state))
  (list (%table "stops" "Stops" '("Id" "Condition" "Commit" "Outcome")
                (loop for stop in (getf snapshot :stops)
                      collect (list (%datum (getf stop :id))
                                    (%datum (getf stop :condition))
                                    (%datum (getf stop :commit))
                                    (%datum (getf stop :outcome)))))))

;;; ---- The messages of the panels ----

(defun %find-fact (model text)
  "The fact the facts panel lists that prints as TEXT, or NIL."
  (find text (%shown-facts (getf model :snapshot) (%panel-state model :facts))
        :key #'%print :test #'equal))

(defun %panel-update (program model name arguments)
  "MODEL after the message (NAME . ARGUMENTS): (:relation NAME) (:query TEXT) (:why
PRINTED-FACT) (:since COMMIT), and the target's answers, (:answers PATTERN ANSWERS)
and (:because FACT TEXT). Any other message changes nothing."
  (destructuring-bind (&optional first second &rest more) arguments
    (declare (ignore more))
    (case name
      (:relation
       (%put-panel model :facts :relation (if (equal first "all") nil first)
                                :offset 0 :fact nil :why nil))
      (:query (%query program model (or first "")))
      (:answers
       (let ((state (%panel-state model :facts)))
         (cond ((or (eq second :refused) (not (equal first (getf state :asked)))) model)
               ;; the same pattern after a new snapshot keeps the window and the why
               ((equal first (getf state :pattern)) (%put-panel model :facts :answers second))
               (t (%put-panel model :facts :pattern first :answers second
                                           :offset 0 :fact nil :why nil)))))
      (:why
       (let ((fact (%find-fact model first)))
         (if fact
             (%ask-why program (%put-panel model :facts :fact fact :why nil) fact)
             model)))
      (:because
       (if (equal first (getf (%panel-state model :facts) :fact))
           (%put-panel model :facts :why second)
           model))
      (:since
       (if (typep first '(integer 0))
           (%look program (%put-panel model :changes :since first))
           model))
      (t model))))
