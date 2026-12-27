(in-package #:ui-protocol/tests)

;;; secret-names-test (0.13.0, ui-protocol#71): what a node marked :A11Y
;;; (:SECRET T), or a node below one, may tell anyone but the program and a
;;; display. The rule is the header of src/secrets.lisp. The first part is a
;;; property over the vocabulary, whose classes are read from the package: every
;;; prop of every class holds the secret, and no road of an agent gives it.

(defun leak-p (object)
  "Is the secret in OBJECT, printed, in any case and at any depth?"
  (let ((text (with-standard-io-syntax
                (let ((*print-readably* nil))
                  (prin1-to-string object)))))
    (and (search +secret+ text :test #'char-equal) t)))

(defun condition-parts (condition)
  "What a caller can read of CONDITION: its text and its values."
  (list (princ-to-string condition)
        (and (typep condition 'ui-not-actionable)
             (list (ui-error-payload condition) (ui-error-reason condition)))
        (and (typep condition 'ui-stale-change)
             (list (ui-stale-change-text condition) (ui-stale-change-current condition)))
        (and (typep condition 'ui-update-error)
             (ui-error-ui-message condition))))

(defun answer (thunk)
  "The values of THUNK as a list, or what can be read of its UI-ERROR."
  (handler-case (multiple-value-list (funcall thunk))
    (ui-error (condition) (condition-parts condition))))

;;; ---- The vocabulary ----

(defun vocabulary ()
  "The names of the node classes UI-PROTOCOL exports, sorted."
  (let ((classes '()))
    (do-external-symbols (symbol '#:ui-protocol)
      (let ((class (find-class symbol nil)))
        (when (and class (fboundp symbol)
                   (subtypep class 'ui-node))
          (push symbol classes))))
    (sort classes #'string<)))

(defun sample-node (class s a11y)
  "A node of CLASS with the string S wherever its constructor takes a text."
  (flet ((leaf () (text "leaf" :key "leaf")))
    (ecase class
      (alert (alert s :title (format nil "~A title" s)
                    ;; the labels of an alert marked itself are public (#80)
                      :buttons (list (cons (if (getf a11y :secret) "Label" s) (list :b s)))
                      :key "n" :a11y a11y))
      (badge (badge s :key "n" :a11y a11y :tooltip s))
      (button (button s :on-click :b :key "n" :a11y a11y))
      (card (card (leaf) :title s :footer s :key "n" :a11y a11y))
      (chart (chart :line :series (one-series) :title s :description s :key "n" :a11y a11y))
      (checkbox (checkbox "f" :label "Label" :value s :description s :error s
                              :key "n" :a11y a11y))
      (code-block (code-block s :language s :key "n" :a11y a11y))
      (collection (collection (list (leaf)) :key "n" :a11y a11y :tooltip s))
      (combobox (combobox "f" (list (option s :key "o" :description s))
                          :label "Label" :value s :text s :placeholder s :description s
                          :error s :free t :key "n" :a11y a11y))
      (date-input (date-input "f" :label "Label" :value s :description s :error s
                                  :key "n" :a11y a11y))
      (details (details s (leaf) :key "n" :a11y a11y))
      (dialog (dialog (leaf) :title s :key "n" :a11y a11y))
      (drawing-view (drawing-view :key "n" :a11y a11y :tooltip s))
      (fieldset (fieldset (leaf) :legend s :key "n" :a11y a11y))
      (file-chooser (file-chooser :title s :directory s :key "n" :a11y a11y))
      (form (form (text-input "g" :label "In" :value s :key "in" :a11y a11y)
                  :key "n" :a11y a11y :tooltip s))
      (grid (grid (leaf) :key "n" :a11y a11y :tooltip s))
      (heading (heading s :key "n" :a11y a11y))
      (icon (icon s :label s :key "n" :a11y a11y))
      (image (image s :alt s :key "n" :a11y a11y))
      (item-list (item-list (list (leaf)) :key "n" :a11y a11y :tooltip s))
      (kv-list (kv-list (list (cons s s)) :key "n" :a11y a11y))
      (link (link s :href (format nil "https://example.org/~A" s) :key "n" :a11y a11y))
      (listbox (listbox (list (option s :key "o")) :label s :selected '("o")
                                                   :on-select :s :key "n" :a11y a11y))
      (menu (menu s (menu-item "Item" :key "i") :key "n" :a11y a11y))
      (menu-bar (menu-bar (menu "Menu" (menu-item "Item" :key "i") :key "m")
                          :key "n" :a11y a11y :tooltip s))
      (menu-item (menu-item s :on-click :b :key "n" :a11y a11y))
      (menu-separator (menu-separator :key "n"))
      (number-input (number-input "f" :label "Label" :value 7 :description s :error s
                                      :key "n" :a11y a11y))
      (option (option s :description s :key "n" :a11y a11y))
      (popover (popover (leaf) :key "n" :a11y a11y :tooltip s))
      (progress (progress :value 3 :max 7 :label s :key "n" :a11y a11y))
      (radio-group (radio-group "f" (list (cons s s)) :legend "Legend" :value s
                                                      :description s :error s
                                                      :key "n" :a11y a11y))
      (scroll (scroll (leaf) :label s :key "n" :a11y a11y))
      (select-input (select-input "f" (list (cons s s)) :label "Label" :value s
                                                        :description s :error s
                                                        :key "n" :a11y a11y))
      (separator (separator :key "n" :a11y a11y :tooltip s))
      (slider (slider "f" :label "Label" :value 7 :min 0 :max 9 :description s :error s
                          :key "n" :a11y a11y))
      (split (split (list (leaf) (text "right" :key "right")) :key "n" :a11y a11y :tooltip s))
      (stack (stack (leaf) :key "n" :a11y a11y :tooltip s))
      (status-bar (status-bar (leaf) :key "n" :a11y a11y :tooltip s))
      (submit-button (submit-button s :name s :value s :key "n" :a11y a11y))
      (switch (switch "f" :label "Label" :value s :description s :error s
                          :key "n" :a11y a11y))
      (table (table (list (list :c s)) (list (col s :c :name s)) :caption s :empty s
                                                                 :key "n" :a11y a11y))
      (tabs (tabs (list (cons s s)) :active s :key "n" :a11y a11y))
      (text (text s :key "n" :a11y a11y))
      (text-input (text-input "f" :label "Label" :value s :placeholder s :description s
                                  :error s :key "n" :a11y a11y))
      (textarea (textarea "f" :label "Label" :value s :placeholder s :description s
                              :error s :key "n" :a11y a11y))
      (toolbar (toolbar (leaf) :label s :key "n" :a11y a11y))
      (tray (tray :icon s :tooltip s :key "n" :a11y a11y))
      (tree (tree (tree-item s nil :key "o") :label s :selected '(("o")) :on-select :s
                                             :key "n" :a11y a11y))
      (tree-item (tree-item s (tree-item s nil :key "o") :key "n" :a11y a11y))
      (window (window (leaf) :title s :key "n" :a11y a11y)))))

(defun sample-view (class s mode)
  "-> (values view key-path): the sample of CLASS where it may stand. MODE: :OWN,
the node is marked secret; :INSIDE, the window it is in is; else nothing is."
  (let* ((mark '(:secret t))
         (node (sample-node class s (and (eq mode :own) mark))))
    (flet ((in-window (child &rest keys)
             (values (window (list child) :key "w" :a11y (and (eq mode :inside) mark))
                     (append '("w") keys '("n")))))
      (case class
        ((window tray) (values node '("n")))
        (menu (in-window (menu-bar node :key "b") "b"))
        ((menu-item menu-separator)
         (in-window (menu-bar (menu "Menu" node :key "m") :key "b") "b" "m"))
        (option (in-window (listbox (list node) :label "Rows" :key "b") "b"))
        (tree-item (in-window (tree node :label "Tree" :key "b") "b"))
        (t (in-window node))))))

;;; A prop that a sample does not fill is filled here, also one that a class gets
;;; later: NODE-PROPS of every node says the secret for each prop that is not of
;;; the kinds below, which the engine reads itself.

(defvar *poison* nil "The string every prop holds while a sample is mounted, or NIL.")
(defvar *poison-captions* nil "True: the caption and the name of an input hold it too.")

(defparameter +engine-props+
  '(:enabled :visible :a11y :buttons :total :offset :indices :selection-mode :selected
    :busy :key))

(defmethod node-props :around ((node ui-node))
  (let ((props (call-next-method)))
    (if (and *poison*
             (or *poison-captions* (getf (node-a11y node) :secret)))
        (loop for (prop . value) in props
              collect (cons prop
                            (if (or (member prop +engine-props+)
                                    (eql 0 (search "ON-" (symbol-name prop)))
                                    (and (not *poison-captions*)
                                         (typep node '(or text-input textarea number-input
                                                       date-input checkbox select-input
                                                       slider switch radio-group combobox))
                                         (member prop '(:label :legend :name))))
                                value
                                *poison*)))
        props)))

(defun agent-roads (run path)
  "What an agent can get out of RUN about the node at PATH, by every read and by
acting on it."
  (let ((log nil) (acts '()))
    (setf log (captured-debug-log
               (lambda ()
                 (dolist (action '(:focus :change :select :toggle :activate :sort :button
                                   :submit :dismiss :drop))
                   (push (answer (lambda () (ui-act path action :value nil :run run)))
                         acts)))))
    (list :tree (answer (lambda () (ui-tree :run run)))
          :rooted (answer (lambda () (ui-tree :run run :root path)))
          :text (ui-tree-text (ui-tree :run run))
          :found (list (ui-find :run run :name +secret+)
                       (ui-find :run run :name (list :contains (subseq +secret+ 0 3))))
          :waited (answer (lambda ()
                            (ui-wait-for '(:name (:contains "unter")) :run run :timeout 0)))
          :props (answer (lambda () (ui-node-props path :run run)))
          :state (answer (lambda () (ui-node-state path :run run)))
          :runs (find (ui-run-name run) (ui-runs) :key (lambda (row) (getf row :name))
                                                  :test #'equal)
          :facts (ui-facts run)
          :changes (answer (lambda () (ui-changes-since 0 :run run)))
          :choices (ui-choices :run run)
          :acts acts :log log :act-log (ui-act-log :run run)
          :snapshot (let ((inspection (ui-inspect run)))
                      (unwind-protect (ui-inspection-snapshot inspection)
                        (ui-inspection-close inspection))))))

(defun sample-roads (class s mode)
  "AGENT-ROADS of the sample of CLASS that says S."
  (let ((*poison* s)
        (*poison-captions* (eq mode :inside)))
    (multiple-value-bind (view path) (sample-view class s mode)
      (with-agent-run (ui (fixed-view (lambda (model) (declare (ignore model)) view)))
        (agent-roads ui path)))))

(deftest the-vocabulary-is-sampled
  (ok (< 45 (length (vocabulary))))
  (dolist (class (vocabulary))
    (ok (typep (ignore-errors (sample-node class "x" nil)) class)
        (format nil "~(~A~) has a sample: add one for a new class" class))))

(deftest no-class-tells-its-secret
  (dolist (class (remove 'menu-separator (vocabulary))) ; which takes no :A11Y
    (ok (null (loop for (road answer) on (sample-roads class +secret+ :own) by #'cddr
                    when (leak-p answer) collect road))
        (string-downcase class))))

(deftest no-class-tells-the-secret-of-a-container
  (dolist (class (set-difference (vocabulary) '(window tray)))
    (ok (null (loop for (road answer) on (sample-roads class +secret+ :inside) by #'cddr
                    when (leak-p answer) collect road))
        (string-downcase class))))

(deftest two-secrets-give-one-answer
  ;; neither the text nor its length can be told from what an agent gets
  (flet ((answers (class secret)
           (loop for (road answer) on (sample-roads class secret :own) by #'cddr
                 ;; these name the run and the time
                 unless (member road '(:runs :log :snapshot))
                   append (list road (princ-to-string answer)))))
    (dolist (class (remove 'menu-separator (vocabulary)))
      (ok (equal (answers class +secret+) (answers class "another-longer-secret"))
          (string-downcase class)))))

;;; ---- Names ----

(defun secret-run-view (&rest children)
  (let ((view (window children :key "w" :title "T")))
    (fixed-view (lambda (model) (declare (ignore model)) view))))

(deftest the-name-of-a-secret
  (with-agent-run (ui (secret-run-view
                       (badge +secret+ :key "a" :a11y '(:secret t))
                       (badge +secret+ :key "b" :a11y '(:secret t :label "One-time code"))
                       (badge "" :key "c" :a11y '(:secret t))
                       (button +secret+ :key "d" :on-click :go :a11y '(:secret t))
                       (text-input "p" :label "Password" :value +secret+ :key "p"
                                       :a11y '(:secret t))
                       (badge "open" :key "o")))
    (flet ((node (key) (ui-tree :run ui :root (list "w" key))))
      (ok (equal '(:role :status :name :redacted :class badge :path ("w" "a") :actions nil)
                 (node "a")))
      (ok (equal "One-time code" (getf (node "b") :name)) "the program's own public words")
      (ok (eq :redacted (getf (node "c") :name)) "an empty text is not told either")
      (ok (equal '(:click :focus) (getf (node "d") :actions)) "it can still be used")
      (ok (equal "Password" (getf (node "p") :name)) "a field's label is public")
      (ok (equal "open" (getf (node "o") :name)))
      (ok (equal (text-lines "status <redacted> [w a]") (ui-tree-text (node "a")))))
    (ok (equal '(("w" "d")) (ui-find :run ui :role :button)) "found by its role")))

(deftest a-search-is-no-oracle
  (flet ((answers (secret)
           (with-agent-run (ui (secret-run-view
                                (badge secret :key "a" :a11y '(:secret t))
                                (badge "plain" :key "b")))
             (loop for name in (list +secret+ (list :contains "hunt") (list :contains "")
                                     "redacted" (list :contains "redacted") "plain")
                   collect (ui-find :run ui :name name)))))
    (ok (equal (answers +secret+) (answers "something else")))
    (ok (null (first (answers +secret+))))))

(deftest a-merged-name-holds-no-secret
  (with-agent-run (ui (secret-run-view
                       (stack (list (text "Code" :key "t")
                                    (badge +secret+ :key "s" :a11y '(:secret t))
                                    (stack (text +secret+ :key "u") :key "v"
                                                                    :a11y '(:secret t))
                                    (badge +secret+ :key "l"
                                                    :a11y '(:secret t :label "PIN")))
                              :key "m" :a11y '(:merge t))
                       (stack (text +secret+ :key "t")
                              :key "n" :a11y '(:merge t :secret t))))
    (let ((name (getf (ui-tree :run ui :root '("w" "m")) :name)))
      (ok (not (leak-p name)))
      (ok (eql 0 (search "Code" name)))
      (ok (search "PIN" name)))
    (ok (eq :redacted (getf (ui-tree :run ui :root '("w" "n")) :name)))))

;;; ui-protocol#100: the name UI-TREE gives a node, for a backend with a tree of its own.
(deftest the-name-for-a-backend
  (with-agent-run (ui (secret-run-view
                       (stack (list (text "Code" :key "t")
                                    (badge +secret+ :key "s" :a11y '(:secret t))
                                    (text "gone" :key "h" :a11y '(:hidden t))
                                    (stack (list (text "deep" :key "d")) :key "q"))
                              :key "m" :a11y '(:merge t))
                       (stack (text "own" :key "o") :key "l" :a11y '(:merge t :label "Mine"))
                       (stack (text "not joined" :key "p") :key "n")
                       (stack (text +secret+ :key "x") :key "z" :a11y '(:merge t :secret t))))
    (flet ((name (&rest path) (ui-node-name ui (ui-handle ui path)))
           (told (&rest path) (getf (ui-tree :run ui :root path) :name)))
      (dolist (path '(("w") ("w" "m") ("w" "l") ("w" "n") ("w" "z")))
        (ok (equal (apply #'told path) (apply #'name path))
            (format nil "~S as in UI-TREE" path)))
      (ok (equal "Code" (name "w" "m" "t")) "also of a node that UI-TREE leaves to its parent")
      (ok (eq :redacted (name "w" "m" "s")))
      (ok (equal "Code <redacted> deep" (name "w" "m")))
      (ok (equal "Mine" (name "w" "l")) "its own name goes first")
      (ok (null (name "w" "n")) "no :MERGE, no name")
      (ok (eq :redacted (name "w" "z")))
      (ok (equal "Code *** deep" (ui-node-name ui (ui-handle ui '("w" "m")) :mark "***"))
          "the word for a secret is the backend's")
      (ok (null (ui-node-name ui 0)) "the app")
      (ok (null (ui-node-name ui 4711)) "not mounted"))
    (ok (eq :error (nth-value 1 (call-with-deadline (lambda () (ui-node-name ui 1)))))
        "UI thread only")))

(deftest node-name-of-a-secret
  (ok (null (node-name (badge +secret+ :a11y '(:secret t)))))
  (ok (null (node-name (stack nil :tooltip +secret+ :a11y '(:secret t)))))
  (ok (null (node-name (text-input "p" :tooltip +secret+ :a11y '(:secret t)))))
  (ok (equal "L" (node-name (badge +secret+ :a11y '(:secret t :label "L")))))
  (ok (equal "P" (node-name (text-input "p" :label "P" :a11y '(:secret t))))))

(deftest a-secret-container
  (with-agent-run (ui (secret-run-view
                       (card (list (text +secret+ :key "t")
                                   (text-input "f" :label +secret+ :value +secret+ :key "f"
                                                   :on-change :f)
                                   (badge +secret+ :key "b" :a11y '(:label "Balance")))
                             :key "c" :a11y '(:secret t))))
    (ok (not (leak-p (ui-tree :run ui))))
    (ok (equal "Balance" (getf (ui-tree :run ui :root '("w" "c" "b")) :name)))
    (ok (equal '(:change :focus) (getf (ui-tree :run ui :root '("w" "c" "f")) :actions)))
    (ui-act '("w" "c" "f") :change :value +secret+ :run ui)
    (ok (equal '((:redacted)) (mapcar (lambda (act) (getf act :payload))
                                      (ui-act-log :run ui))))))

(deftest a-secret-window-title
  (with-agent-run (ui (fixed-view (lambda (model)
                                    (declare (ignore model))
                                    (window nil :key "w" :title +secret+ :a11y '(:secret t)))))
    (let ((row (find (ui-run-name ui) (ui-runs)
                     :key (lambda (row) (getf row :name)) :test #'equal)))
      (ok row)
      (ok (eq :redacted (getf row :title))))))

;;; ---- Node classes of another system (#47) ----

(defclass vault-node (ui-node)
  ((held :initarg :held :reader vault-node-held)))
(defmethod node-props ((node vault-node))
  (list (cons :balance (vault-node-held node)) (cons :level (vault-node-held node))
        (cons :rows (list (vault-node-held node))) (cons :enabled t) (cons :visible t)
        (cons :a11y (node-a11y node))))
(defmethod node-name ((node vault-node)) (vault-node-held node))

(deftest an-extension-class-leaks-nothing-by-being-forgotten
  (with-agent-run (ui (secret-run-view (make-instance 'vault-node :key "n" :held +secret+
                                                                  :a11y '(:secret t))
                                       (make-instance 'vault-node :key "o" :held "open")))
    (ok (not (leak-p (agent-roads ui '("w" "n")))))
    (ok (eq :redacted (getf (ui-tree :run ui :root '("w" "n")) :name)))
    (ok (eq :redacted (getf (ui-node-props '("w" "n") :run ui) :balance)))
    (ok (equal "open" (getf (ui-node-props '("w" "o") :run ui) :balance)))))

;;; ---- Props, descriptions ----

(deftest only-the-label-of-the-a11y-plist-is-public
  (with-agent-run (ui (secret-run-view
                       (text "x" :key "a" :a11y (list :secret t :label "L" :live :polite
                                                        :description +secret+))))
    (let ((a11y (getf (ui-node-props '("w" "a") :run ui) :a11y)))
      (ok (equal "L" (getf a11y :label)))
      (ok (eq :polite (getf a11y :live)))
      (ok (eq t (getf a11y :secret)))
      (ok (eq :redacted (getf a11y :description))))))

(deftest the-row-chosen-in-a-secret-list
  (with-agent-run (ui (secret-run-view
                       (listbox (list (option "A" :key "a") (option "B" :key "b"))
                                :label "L" :selected '("b") :on-select :s :key "l"
                                :a11y '(:secret t))))
    (let ((tree (ui-tree :run ui :root '("w" "l"))))
      (ok (eq :redacted (getf tree :selected)))
      (ok (notany (lambda (row) (getf row :selected)) (getf tree :children))))))

;;; ---- Acting ----

(deftest what-an-agent-saw-is-no-oracle
  (flet ((outcome (guess)
           (with-agent-run (ui (secret-run-view
                                (text-input "p" :label "P" :value +secret+ :on-change :p
                                                :key "p" :a11y '(:secret t))))
             (answer (lambda ()
                       (ui-act '("w" "p") :change :value "new" :saw guess :run ui))))))
    (ok (equal (outcome +secret+) (outcome "wrong")))
    (ok (equal (outcome +secret+) (outcome :redacted)))))

(deftest a-drop-from-a-secret-node
  (with-agent-run (ui (secret-run-view
                       (text "x" :key "s" :drag (list :held +secret+) :a11y '(:secret t))
                       (stack nil :key "t" :on-drop :dropped)))
    (ui-act '("w" "t") :drop :value '(("w" "s") :inside) :run ui)
    (ok (leak-p (ui-model ui)) "the program gets what was dragged")
    (ok (= 1 (length (ui-act-log :run ui))))
    (ok (not (leak-p (ui-act-log :run ui))))))

(deftest a-failed-message-of-a-secret-node
  (flet ((failure (view path action &rest value)
           (with-agent-run (ui (make-program
                                :update (lambda (model message)
                                          (declare (ignore model))
                                          (error "cannot do ~S" message))
                                :view (lambda (model) (declare (ignore model)) view)))
             (handler-bind ((ui-update-error
                              (lambda (condition)
                                (return-from failure (condition-parts condition)))))
               (apply #'ui-act path action :run ui value)))))
    (ok (not (leak-p (failure (window (button "x" :key "b" :on-click (list :copy +secret+)
                                                      :a11y '(:secret t))
                                      :key "w")
                              '("w" "b") :click)))
        "the handler of a secret node")
    (ok (not (leak-p (failure (window (list (text "x" :key "s" :drag +secret+
                                                          :a11y '(:secret t))
                                            (stack nil :key "t" :on-drop :dropped))
                                      :key "w")
                              '("w" "t") :drop :value '(("w" "s") :inside))))
        "what is dragged from a secret node")))

;;; ---- The mark comes and goes ----

(defun marked-program ()
  "The model is true when the field and the badge are secret."
  (make-program
   :model nil
   :update (lambda (model message) (if (consp message) model message))
   :view (lambda (model)
           (window (list (text-input "p" :label "P" :value +secret+ :on-change '(:p)
                                         :key "p" :a11y (and model '(:secret t)))
                         (badge +secret+ :key "b" :a11y (and model '(:secret t))))
                   :key "w"))))

(deftest a-text-that-becomes-secret
  (with-agent-run (ui (marked-program))
    (let ((view (make-headless-view ui :principal "Ada")))
      (ui-set-node-fact ui :display '("w" "b") :shown +secret+)
      (ui-act '("w" "p") :change :value +secret+ :run ui)
      ;; a refusal that is remembered with the value of that time
      (ui-deliver ui (headless-view-id view)
                  (list (list :id 77 :handle (ui-handle ui '("w" "p")) :event :change
                              :payload '("x") :queued t :saw "other")))
      (ok (leak-p (ui-explain ui (headless-view-id view) 77)) "public still")
      (send-step ui t)
      (ok (not (leak-p (agent-roads ui '("w" "p")))) "also what was kept from before")
      (ok (not (leak-p (ui-explain ui (headless-view-id view) 77))))
      (ok (not (leak-p (ui-node-facts ui))))
      (send-step ui nil)
      (ok (equal +secret+ (getf (ui-tree :run ui :root '("w" "b")) :name))
          "public again: the program says so"))))

(deftest a-fact-about-a-secret-node
  (with-agent-run (ui (secret-run-view (badge +secret+ :key "b" :a11y '(:secret t))))
    (ui-set-node-fact ui :display '("w" "b") :shown +secret+)
    (ui-set-node-fact ui :display '("w" "b") :width 80)
    (ok (not (leak-p (list (ui-facts ui) (ui-node-facts ui)
                           (ui-query ui '(:node-fact ?v ?p :shown ?x))))))
    (ok (equal '((:node-fact :display "w/b" :width 80))
               (remove :shown (ui-node-facts ui) :key #'fourth)))))

;;; ---- Views: 0.12.0's rule holds below a secret container ----

(deftest a-view-gets-no-value-below-a-secret-container
  (with-agent-run (ui (make-program
                       :model ""
                       :update (lambda (model message)
                                 (declare (ignore model))
                                 (if (consp message) (second message) message))
                       :view (lambda (model)
                               (window (form (text-input "p" :label "P" :value model
                                                             :on-change '(:p) :key "p")
                                             :key "f" :a11y '(:secret t))
                                       :key "w"))))
    (let ((early (make-local-transport)))
      (ui-attach-view ui :id "early" :transport early)
      (send-step ui +secret+)
      (ui-act '("w" "f" "p") :change :value (format nil "~A more" +secret+) :run ui)
      (ok (not (leak-p (local-transport-take early))))
      (ok (not (leak-p (multiple-value-list (ui-resync ui nil :view "early"))))))))

;;; ---- 0.13.1: what a review of 0.13.0 found ----

(defun stepped-program (view &optional (update (lambda (model message)
                                                 (if (consp message) model message))))
  "The model is the last message sent; VIEW makes the children of the window."
  (make-program :model nil :update update
                :view (lambda (model) (window (funcall view model) :key "w"))))

(deftest a-view-that-comes-back-to-a-secret
  (flet ((resync (view &rest steps)
           (with-agent-run (ui (stepped-program view))
             (let ((id (headless-view-id (make-headless-view ui)))
                   (commit (ui-run-commit ui)))
               (dolist (step steps)
                 (send-step ui step))
               (multiple-value-list (ui-resync ui commit :view id)))))
         (field (value mark)
           (text-input "f" :label "F" :value value :key (run-key "f") :a11y mark)))
    (let ((marked (lambda (step)
                    (and (not (eq step :gone))
                         (field (and step +secret+) (and (eq step :marked) '(:secret t)))))))
      (ok (leak-p (resync marked :set)) "public")
      (ok (not (leak-p (resync marked :set :marked))) "marked since")
      (ok (not (leak-p (resync marked :set :marked :gone))) "marked, and gone"))
    (ok (not (leak-p (resync (lambda (step)
                               (let ((field (field (and step +secret+) nil)))
                                 (list (stack (and (not (eq step :moved)) field) :key "open")
                                       (stack (and (eq step :moved) field) :key "vault"
                                                                           :a11y '(:secret t)))))
                             :set :moved)))
        "moved into a secret container")))

(deftest a-view-owned-secret-stays-one
  ;; the display's record is kept by key path; the node there may be another
  (with-agent-run (ui (stepped-program
                       (lambda (step)
                         (case step
                           (:note (textarea "note" :label "Note" :initial-value "" :key "f"))
                           (t (text-input "pin" :label "PIN" :initial-value "" :key "f"
                                                :a11y '(:secret t)))))))
    (ui-fire ui '("w" "f") :change +secret+)
    (ui-step ui)
    (send-step ui :note)
    (ok (not (leak-p (ui-tree :run ui))))
    (ok (equal '(:value :redacted) (ui-node-state '("w" "f") :run ui)))
    (ui-fire ui '("w" "f") :change "a note")
    (ui-step ui)
    (ok (equal '(:value "a note") (ui-node-state '("w" "f") :run ui)))))

(deftest an-act-on-a-node-that-moved-to-a-secret-place
  (let ((field (text-input "f" :label "F" :value +secret+ :on-change '(:f)
                               :key (run-key "f"))))
    (flet ((view (step)
             (list (if (eq step :moved)
                       (text "gone" :key "open")
                       (form field :key "open" :on-submit '(:submit)))
                   (stack (and (eq step :moved) field) :key "vault" :a11y '(:secret t)))))
      (with-agent-run (ui (stepped-program #'view))
        (ui-act (ui-run-key-path "f" :run ui) :change :value +secret+ :run ui)
        (ui-act '("w" "open") :submit :run ui)
        (ok (leak-p (ui-act-log :run ui)) "public still")
        (send-step ui :moved)
        (ok (= 2 (length (ui-act-log :run ui))))
        (ok (not (leak-p (ui-act-log :run ui))))))))

(defclass forgetful-node (vault-node)
  ((below :initarg :below :initform nil :reader node-children)))
(defmethod node-props ((node forgetful-node))
  (list (cons :balance (vault-node-held node)) (cons :enabled t) (cons :visible t)))

(deftest the-mark-of-a-class-that-does-not-tell-it
  (with-agent-run (ui (secret-run-view (make-instance 'forgetful-node
                                                      :key "n" :held +secret+
                                                      :a11y '(:secret t)
                                                      :below (list (text +secret+ :key "t")))))
    (ok (not (leak-p (agent-roads ui '("w" "n")))))
    (ok (not (leak-p (agent-roads ui '("w" "n" "t")))))))

(defclass coded-node (ui-node) ())
(defmethod node-props ((node coded-node))
  (list (cons :mode :hunter2) (cons :level 4711) (cons :gap (list 104 117 110))
        (cons :kind :hunter2) (cons :checked :hunter2) (cons :enabled t) (cons :visible t)
        (cons :a11y (node-a11y node))))

(deftest an-open-prop-tells-only-what-it-is-for
  (with-agent-run (ui (secret-run-view
                       (make-instance 'coded-node
                                      :key "n"
                                      :a11y '(:secret t :what :hunter2 :pin 4711))))
    (let ((props (ui-node-props '("w" "n") :run ui)))
      (ok (not (leak-p props)))
      (ok (not (search "4711" (prin1-to-string props))))
      (ok (eq :redacted (getf props :gap))))))

(deftest a-view-error-beside-a-secret
  (flet ((report (mark)
           (with-agent-run (ui (stepped-program
                                (lambda (step)
                                  (when (stringp step)
                                    (error "cannot show ~S" step))
                                  (badge "x" :key "b" :a11y mark))))
             (handler-case (progn (send-step ui +secret+) "")
               (ui-view-error (condition) (princ-to-string condition))))))
    (ok (leak-p (report nil)) "no secret on the screen: the program's text")
    (ok (not (leak-p (report '(:secret t)))))
    (ok (search "SIMPLE-ERROR" (report '(:secret t))) "the cause by its type")))

(deftest what-an-agent-saw-of-an-open-prop
  (with-agent-run (ui (secret-run-view
                       (details "D" (text "x" :key "x") :open t :on-toggle :c :key "d"
                                                        :a11y '(:secret t))
                       (checkbox "c" :label "C" :checked t :on-change :c :key "c"
                                     :a11y '(:secret t))))
    (ok (ui-act '("w" "d") :toggle :value nil :saw t :run ui) "it read :OPEN T")
    (ok (signals (ui-act '("w" "d") :toggle :value t :saw nil :run ui) 'ui-stale-change))
    (testing "a switch is hidden (#77), so no guess about it is confirmed"
      (ok (signals (ui-act '("w" "c") :change :value nil :saw t :run ui) 'ui-stale-change))
      (ok (signals (ui-act '("w" "c") :change :value nil :saw nil :run ui) 'ui-stale-change))
      (ok (ui-act '("w" "c") :change :value nil :run ui)))))
