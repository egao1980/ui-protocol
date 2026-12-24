(in-package #:ui-protocol/tests)

;;; agent-tree-test (slice UA, .team-solve/task.md): NODE-ROLE / NODE-NAME /
;;; NODE-ACTIONS, the agent tree (UI-TREE), its outline (UI-TREE-TEXT) and
;;; UI-FIND. Goldens are exact plists: the key order is part of the contract.

(defun gallery-run (name &optional (access :read))
  (agent-mount (stack-ui-gallery:gallery-program name) :access access))

(defun static-run (view &optional (access :read))
  "A run whose view is (funcall VIEW), whatever the model; it records its messages."
  (agent-mount (fixed-view (lambda (model) (declare (ignore model)) (funcall view)))
               :access access))

(defun one-series ()
  (list (canvas:make-series "s" '((0 . 1)))))

(defun text-lines (&rest lines)
  "LINES, each ended by a newline."
  (format nil "~{~A~%~}" lines))

;;; ---- Roles, names, actions (task.md "Roles, names, actions") ----
;;; One row per family; a case is (node role name actions), the node as written.

(deftest-parametrize node-facts
    ((cases) :ids ("windows" "buttons-and-menus" "inputs" "data" "layout" "off" "plain-canvas")
     ((list (list (window nil :key "w" :title "Main" :on-close :bye :on-resize :r
                              :on-focus :f :on-drop :d)
                  :window "Main" '(:close))
            (list (window nil :key "w") :window nil nil)
            (list (dialog nil :title "About" :on-close :c) :dialog "About" '(:close))
            (list (dialog nil) :dialog nil nil)
            (list (file-chooser :title "Open" :on-choose :ch :on-cancel :ca)
                  :dialog "Open" '(:choose :cancel))
            (list (alert "Really?" :title "Quit" :buttons '(("Yes" . :y) ("No")) :on-close :n)
                  :alert "Quit" '(:dismiss :close))
            (list (alert "Saved") :alert "Saved" nil)
            (list (alert "Saved" :buttons '(("OK"))) :alert "Saved" nil)
            (list (tray :tooltip "Gallery" :on-click :tray) :button "Gallery" '(:click))
            (list (tray) :button nil nil)))
     ((list (list (button "Save" :on-click :save) :button "Save" '(:click :focus))
            (list (button "Save") :button "Save" '(:focus))
            (list (button "" :on-click :x) :button nil '(:click :focus))
            (list (button "" :a11y '(:label "Close")) :button "Close" '(:focus))
            (list (button "Save" :a11y '(:label "Store")) :button "Store" '(:focus))
            (list (button "Save" :a11y '(:label "")) :button "Save" '(:focus))
            (list (submit-button "Send" :on-click :send) :button "Send" '(:click :focus))
            (list (menu-bar nil) :menubar nil nil)
            (list (menu "File" nil) :menu "File" nil)
            (list (menu-item "Open" :on-click :open) :menuitem "Open" '(:click))
            (list (menu-item "Open") :menuitem "Open" nil)
            (list (menu-separator) :separator nil nil)))
     ((list (list (text-input "q" :label "Query" :on-change :q :on-submit :go)
                  :textbox "Query" '(:change :submit :focus))
            (list (text-input "q") :textbox nil '(:focus))
            (list (textarea "body" :label "Body" :on-submit :sent)
                  :textbox "Body" '(:submit :focus))
            (list (date-input "d" :label "Due" :on-change :d) :textbox "Due" '(:change :focus))
            (list (number-input "n" :label "Age" :on-change :n)
                  :spinbutton "Age" '(:change :focus))
            (list (checkbox "c" :label "News" :on-change :c) :checkbox "News" '(:change :focus))
            (list (select-input "s" '("a" "b") :label "Pick" :on-change :s)
                  :combobox "Pick" '(:change :focus))))
     ((list (list (tabs '(("a" . "A")) :on-select :tab) :tablist nil '(:select))
            (list (table nil (list (canvas:column "Name" :name)) :caption "People"
                         :on-sort :s :on-page :p :on-activate :a)
                  :table "People" '(:sort :page :activate))
            (list (table nil (list (canvas:column "Name" :name))) :table nil nil)
            (list (form nil :on-submit :save) :form nil '(:submit))
            (list (kv-list '(("a" . "1"))) :list nil nil)
            (list (badge "New") :status "New" nil)
            (list (code-block "(+ 1 2)") :code nil nil)
            (list (text "Hello") :text "Hello" nil)
            (list (text "") :text nil nil)
            (list (chart :line :title "Sales" :series (one-series)) :image "Sales" nil)
            (list (drawing-view) :image nil nil)
            (list (drawing-view :a11y '(:label "Plot")) :image "Plot" nil)))
     ((list (list (stack nil) :group nil nil)
            (list (grid nil) :group nil nil)
            (list (card nil :title "Profile") :group "Profile" nil)
            (list (details "More" nil :on-toggle :more) :group "More" '(:toggle))
            (list (details "More" nil) :group "More" nil)
            (list (fieldset nil :legend "Address") :group "Address" nil)))
     ((list (list (button "Save" :on-click :save :enabled nil) :button "Save" nil)
            (list (button "Save" :on-click :save :visible nil) :button "Save" nil)
            (list (button "Save" :on-click :save :a11y '(:hidden t)) :button "Save" nil)
            (list (text-input "q" :label "Query" :on-change :q :enabled nil) :textbox "Query" nil)
            (list (window nil :key "w" :on-close :bye :visible nil) :window nil nil)))
     ((list (list (canvas:stack nil) :group nil nil)
            (list (canvas:card nil :title "Profile") :group "Profile" nil)
            (list (canvas:details "More" nil) :group "More" nil)
            (list (canvas:fieldset nil :legend "Address") :group "Address" nil)
            (list (canvas:text-input "q" :label "Query") :textbox "Query" '(:focus))
            (list (canvas:number-input "n" :label "Age") :spinbutton "Age" '(:focus))
            (list (canvas:checkbox "c" :label "News") :checkbox "News" '(:focus))
            (list (canvas:select-input "s" '("a") :label "Pick") :combobox "Pick" '(:focus))
            (list (canvas:submit-button "Send") :button "Send" '(:focus))
            (list (canvas:badge "New") :status "New" nil)
            (list (canvas:code-block "x") :code nil nil)
            (list (canvas:kv-list '(("a" . "1"))) :list nil nil)
            (list (canvas:table nil (list (canvas:column "Name" :name)) :caption "People")
                  :table "People" nil)
            (list (canvas:tabs '(("a" . "A")) :id "t") :tablist nil nil)
            (list (canvas:form nil) :form nil nil)
            (list (canvas:make-chart :line :title "Sales" :series (one-series)) :image "Sales" nil)
            (list (canvas:el :div nil "x") :group nil nil))))
  (loop for (node role name actions) in cases
        for what = (format nil "~S ~S" (type-of node) (and (typep node 'ui-node) (node-a11y node)))
        do (ok (eq role (node-role node)) (format nil "role ~S: ~A" role what))
           (ok (equal name (node-name node)) (format nil "name ~S: ~A" name what))
           (ok (equal actions (node-actions node)) (format nil "actions ~S: ~A" actions what))))

(deftest node-actions-is-fresh
  (let ((node (button "Save" :on-click :save)))
    (ok (equal '(:click :focus) (node-actions node)))
    (ok (not (eq (node-actions node) (node-actions node))) "a fresh list each time")))

;;; task.md ":a11y additions": :secret and :merge are booleans.
(deftest a11y-secret-and-merge-keys
  (ok (equal '(:secret t :merge nil)
             (node-a11y (text-input "pw" :label "Password" :a11y '(:secret t :merge nil)))))
  (ok (equal '(:merge t) (node-a11y (stack nil :a11y '(:merge t)))))
  (ok (signals (text-input "pw" :a11y '(:secret "yes")) 'ui-tree-error))
  (ok (signals (stack nil :a11y '(:merge 1)) 'ui-tree-error))
  (ok (eq :a11y (handler-case (stack nil :a11y '(:merged t))
                  (ui-tree-error (c) (ui-error-reason c))))
      "other keys are still refused"))

;;; ---- UI-TREE goldens (task.md "The agent tree") ----

(deftest tree-of-counter
  (let ((ui (gallery-run :counter)))
    (ok (equal '((:role :window :name "Counter" :class window :path ("main") :actions (:close)
                  :children ((:role :text :name "Count: 0" :class text :path ("main" "count")
                              :actions nil)
                             (:role :button :name "+" :class button :path ("main" "inc")
                              :actions (:click :focus))
                             (:role :button :name "-" :class button :path ("main" "dec")
                              :enabled nil :actions nil))))
               (ui-tree :run ui)))
    ;; UA returned one value and reserved the second (UA decision 18); slice UD
    ;; fills it with the commit number (tests/resync-test.lisp).
    (ok (= 2 (length (multiple-value-list (ui-tree :run ui)))) "the tree and its commit")
    (ok (not (eq (ui-tree :run ui) (ui-tree :run ui))) "a fresh list")
    (fire-step ui '("main" "inc") :click)
    (ok (equal '(:role :button :name "-" :class button :path ("main" "dec") :actions (:click :focus))
               (ui-tree :run ui :root '("main" "dec")))
        "the mirror's current :enabled counts")))

(deftest tree-of-form
  (let ((ui (gallery-run :form)))
    (ok (equal '((:role :window :name "Form" :class window :path ("main") :actions (:close)
                  :children
                  ((:role :form :class form :path ("main" "profile") :actions (:submit)
                    :children
                    ((:role :textbox :name "Name" :class text-input
                      :path ("main" "profile" "name") :value "" :actions (:change :focus))
                     (:role :spinbutton :name "Age" :class number-input
                      :path ("main" "profile" "age") :actions (:change :focus))
                     (:role :checkbox :name "Newsletter" :class checkbox
                      :path ("main" "profile" "news") :actions (:change :focus))
                     (:role :combobox :name "Colour" :class select-input
                      :path ("main" "profile" "color") :value "red"
                      :options ("red" "green" "blue") :actions (:change :focus))
                     (:role :button :name "Save" :class submit-button
                      :path ("main" "profile" "save") :actions (:focus))))
                   (:role :text :name "Not saved" :class text :path ("main" "status")
                    :actions nil))))
               (ui-tree :run ui)))))

(deftest tree-of-windows
  (let ((ui (gallery-run :windows)))
    (fire-step ui '("main" "bar" "file" "about") :click)
    (fire-step ui '("tray" "tray-menu" "quit") :click)
    (fire-step ui '("main" "bar" "file" "open") :click)
    (ok (equal
         '((:role :window :name "Windows" :class window :path ("main") :actions (:close)
            :children
            ((:role :menubar :class menu-bar :path ("main" "bar") :actions nil
              :children
              ((:role :menu :name "File" :class menu :path ("main" "bar" "file") :actions nil
                :children
                ((:role :menuitem :name "Open..." :class menu-item
                  :path ("main" "bar" "file" "open") :actions (:click))
                 (:role :separator :class menu-separator :path ("main" "bar" "file" "sep")
                  :actions nil)
                 (:role :menuitem :name "About" :class menu-item
                  :path ("main" "bar" "file" "about") :actions (:click))))))
             (:role :text :name "size=NIL focus=NIL files=0 answer=NIL" :class text
              :path ("main" "status") :actions nil)
             (:role :dialog :name "About" :class dialog :path ("main" "about-dialog")
              :actions (:close)
              :children
              ((:role :text :name "Dialog body" :class text
                :path ("main" "about-dialog" "body") :actions nil)
               (:role :button :name "Close" :class button
                :path ("main" "about-dialog" "close") :actions (:click :focus))))
             (:role :alert :name "Quit" :class alert :path ("main" "confirm")
              :options ("Yes" "No") :text "Really quit?" :actions (:dismiss :close))
             (:role :dialog :name "Open" :class file-chooser :path ("main" "chooser")
              :mode :open :multiple t :actions (:choose :cancel))))
           (:role :button :name "Gallery" :class tray :path ("tray") :actions (:click)
            :children
            ((:role :menu :name "Tray" :class menu :path ("tray" "tray-menu") :actions nil
              :children
              ((:role :menuitem :name "Quit" :class menu-item
                :path ("tray" "tray-menu" "quit") :actions (:click)))))))
         (ui-tree :run ui)))))

(deftest tree-of-browser
  (let ((ui (gallery-run :browser)))
    (ok (equal
         '((:role :window :name "Browser" :class window :path ("main") :actions (:close)
            :children
            ((:role :tablist :class tabs :path ("main" "tabs") :active "people"
              :options (("people" . "People") ("about" . "About")) :actions (:select)
              :children
              ((:role :table :name "People" :class table :path ("main" "tabs" "people")
                :columns ((:header "Name" :name "name" :sortable t :align nil)
                          (:header "Age" :name "age" :sortable t :align nil))
                :rows ((0 "Ada" "36") (1 "Bob" "25")) :page 1 :page-count 2
                :actions (:sort :page :activate))))
             (:role :group :name "More" :class details :path ("main" "more") :actions (:toggle)
              :children
              ((:role :text :name "Hidden text" :class text :path ("main" "more" "hidden")
                :actions nil)))
             (:role :text :name "Picked: nobody" :class text :path ("main" "picked")
              :actions nil))))
         (ui-tree :run ui)))
    (fire-step ui '("main" "tabs" "people") :sort "-age")
    (ok (equal '(:role :table :name "People" :class table :path ("main" "tabs" "people")
                 :columns ((:header "Name" :name "name" :sortable t :align nil)
                           (:header "Age" :name "age" :sortable t :align nil))
                 :rows ((2 "Cy" "41") (0 "Ada" "36")) :sort "-age" :page 1 :page-count 2
                 :actions (:sort :page :activate))
               (ui-tree :run ui :root '("main" "tabs" "people")))
        "the table's state after a sort")
    (fire-step ui '("main" "tabs") :select "about")
    (ok (equal '(:role :tablist :class tabs :path ("main" "tabs") :active "about"
                 :options (("people" . "People") ("about" . "About")) :actions (:select)
                 :children
                 ((:role :code :class code-block :path ("main" "tabs" "about-text")
                   :text "ui-protocol gallery" :actions nil)))
               (ui-tree :run ui :root '("main" "tabs")))
        "the other tab's content")))

;;; State keys per class, ui and plain canvas nodes alike; one node per check.
(deftest tree-state-keys
  (let* ((problem (handler-case (canvas:coerce-param "x" :integer :field "age")
                    (canvas:canvas-coercion-error (e) e)))
         (ui (static-run
              (lambda ()
                (window (list (text-input "u" :key "u" :label "User" :value "ada" :required t
                                              :error problem :on-change :u)
                              (kv-list '(("a" . "1")) :key "kv")
                              (code-block "(+ 1 2)" :key "code")
                              (details "More" (list (text "x" :key "x")) :key "more" :open t)
                              (checkbox "c" :key "c" :label "News" :checked t)
                              (badge "New" :key "b")
                              (menu-bar (list (menu "View"
                                                    (list (menu-item "Wrap" :key "wrap" :checked t
                                                                            :on-click :wrap))
                                                    :key "view"))
                                        :key "bar")
                              (canvas:stack (list (canvas:text-input "q" :label "Query" :value "x")))
                              (table nil (list (canvas:column "Name" :name)) :caption "People"
                                                                             :on-sort :s :key "t")
                              (textarea "body" :key "body" :label "Body" :value "hi"
                                               :on-submit :sent)
                              (date-input "d" :key "d" :label "Due" :value "2026-12-24")
                              (alert "Saved" :key "al" :buttons '(("OK")))
                              (chart :line :key "ch" :title "Sales" :series (one-series)))
                        :key "w" :title "W" :on-close :bye)))))
    (loop for expected
            in `((:role :textbox :name "User" :class text-input :path ("w" "u") :value "ada"
                  :required t :error ,(canvas:coercion-error-text problem)
                  :actions (:change :focus))
                 (:role :list :class kv-list :path ("w" "kv") :pairs (("a" . "1")) :actions nil)
                 (:role :code :class code-block :path ("w" "code") :text "(+ 1 2)" :actions nil)
                 (:role :group :name "More" :class details :path ("w" "more") :open t
                  :actions nil
                  :children ((:role :text :name "x" :class text :path ("w" "more" "x")
                              :actions nil)))
                 (:role :checkbox :name "News" :class checkbox :path ("w" "c") :checked t
                  :actions (:focus))
                 (:role :status :name "New" :class badge :path ("w" "b") :actions nil)
                 (:role :menubar :class menu-bar :path ("w" "bar") :actions nil
                  :children
                  ((:role :menu :name "View" :class menu :path ("w" "bar" "view") :actions nil
                    :children
                    ((:role :menuitem :name "Wrap" :class menu-item
                      :path ("w" "bar" "view" "wrap") :checked t :actions (:click))))))
                 (:role :group :class canvas-protocol:stack :path ("w" (canvas-protocol:stack 7))
                  :actions nil
                  :children
                  ((:role :textbox :name "Query" :class canvas-protocol:text-input
                    :path ("w" (canvas-protocol:stack 7) (canvas-protocol:text-input 0))
                    :value "x" :actions (:focus))))
                 (:role :table :name "People" :class table :path ("w" "t")
                  :columns ((:header "Name" :name nil :sortable nil :align nil))
                  :actions (:sort))
                 (:role :textbox :name "Body" :class textarea :path ("w" "body") :value "hi"
                  :actions (:submit :focus))
                 (:role :textbox :name "Due" :class date-input :path ("w" "d")
                  :value "2026-12-24" :actions (:focus))
                 (:role :alert :name "Saved" :class alert :path ("w" "al") :options ("OK")
                  :actions nil)
                 (:role :image :name "Sales" :class chart :path ("w" "ch") :actions nil))
          for path = (getf expected :path)
          do (ok (equal expected (ui-tree :run ui :root path)) (format nil "~S" path)))))

;;; "state, from the mirror's current props (echoed values included)": an
;;; event's value shows at once, before the batch that handles it.
(deftest tree-state-follows-echoes
  (flet ((state (ui path key)
           (getf (ui-tree :run ui :root path :depth 0) key)))
    (let ((ui (gallery-run :form)))
      (ui-fire ui '("main" "profile" "name") :change "Ada")
      (ok (equal "Ada" (state ui '("main" "profile" "name") :value)) ":change -> :value")
      (ui-fire ui '("main" "profile" "news") :change t)
      (ok (eq t (state ui '("main" "profile" "news") :checked)) "checkbox :change -> :checked")
      (ui-fire ui '("main" "profile" "color") :change "blue")
      (ok (equal "blue" (state ui '("main" "profile" "color") :value)))
      (ui-step ui)
      (ok (equal "Ada" (state ui '("main" "profile" "name") :value)) "and after the batch")
      (ok (eq t (state ui '("main" "profile" "news") :checked))))
    (let ((ui (gallery-run :browser)))
      (ok (null (state ui '("main" "more") :open)))
      (ui-fire ui '("main" "more") :toggle t)
      (ok (eq t (state ui '("main" "more") :open)) ":toggle -> :open")
      (ui-fire ui '("main" "tabs") :select "about")
      (ok (equal "about" (state ui '("main" "tabs") :active)) ":select -> :active"))))

(deftest tree-redacts-secrets
  (let ((ui (static-run
             (lambda ()
               (window (list (text-input "pw" :key "pw" :label "Password" :value "hunter2"
                                              :on-change :pw :a11y '(:secret t))
                             (text-input "pin" :key "pin" :label "PIN" :a11y '(:secret t))
                             (text-input "user" :key "user" :label "User" :value "ada"))
                       :key "w" :title "Login")))))
    (ok (equal '(:role :textbox :name "Password" :class text-input :path ("w" "pw")
                 :value :redacted :actions (:change :focus))
               (ui-tree :run ui :root '("w" "pw"))))
    (ok (equal '(:role :textbox :name "PIN" :class text-input :path ("w" "pin") :actions (:focus))
               (ui-tree :run ui :root '("w" "pin")))
        "no value: nothing to redact")
    (ok (equal "ada" (getf (ui-tree :run ui :root '("w" "user")) :value)))
    (ok (not (search "hunter2" (prin1-to-string (ui-tree :run ui)))))
    (ui-fire ui '("w" "pw") :change "s3cret")
    (ok (eq :redacted (getf (ui-tree :run ui :root '("w" "pw")) :value)) "an echoed secret too")
    (ok (equal (text-lines "textbox \"Password\" [w pw] = <redacted>")
               (ui-tree-text (ui-tree :run ui :root '("w" "pw")))))))

;;; "A node whose :a11y has :hidden is absent ... Paths of other nodes do not change."
(deftest tree-hidden-nodes
  (let ((ui (static-run
             (lambda ()
               (window (list (text "Shown" :key "a")
                             (stack (list (button "In" :key "in" :on-click :in))
                                    :key "panel" :a11y '(:hidden t))
                             (button "After" :on-click :after))
                       :key "w" :title "W" :on-close :bye)))))
    (ok (equal '((:role :window :name "W" :class window :path ("w") :actions (:close)
                  :children ((:role :text :name "Shown" :class text :path ("w" "a") :actions nil)
                             (:role :button :name "After" :class button :path ("w" (button 2))
                              :actions (:click :focus)))))
               (ui-tree :run ui)))
    (ok (equal '((:role :window :name "W" :class window :path ("w") :actions (:close)
                  :child-count 2))
               (ui-tree :run ui :depth 0))
        "hidden children are not counted")
    (ok (equal '(("w") ("w" "a") ("w" (button 2))) (ui-find :run ui)))))

;;; "A node whose :a11y has :merge is a leaf"; its name, when it has none, is
;;; its descendants' names.
(deftest tree-merged-nodes
  (let ((ui (static-run
             (lambda ()
               (window (list (stack (list (text "Ada" :key "n")
                                          (stack (list (text "36" :key "a")) :key "inner")
                                          (button "Edit" :key "edit" :on-click :edit))
                                    :key "row" :a11y '(:merge t))
                             (card (list (text "Body" :key "b")) :key "card" :title "Card"
                                                                 :a11y '(:merge t))
                             (stack (list (stack nil :key "empty")) :key "bare" :a11y '(:merge t)))
                       :key "w" :title "W" :on-close :bye)))))
    (ok (equal '((:role :group :name "Ada 36 Edit" :class stack :path ("w" "row") :actions nil)
                 (:role :group :name "Card" :class card :path ("w" "card") :actions nil)
                 (:role :group :class stack :path ("w" "bare") :actions nil))
               (getf (first (ui-tree :run ui)) :children)))
    (ok (equal '(:role :group :name "Ada 36 Edit" :class stack :path ("w" "row") :actions nil)
               (ui-tree :run ui :root '("w" "row") :depth 0))
        "no :child-count either")
    (ok (equal '(("w") ("w" "row") ("w" "card") ("w" "bare")) (ui-find :run ui)))))

;;; "A :visible nil node stays in the tree, with its children"; actions are NIL
;;; under a disabled or invisible ancestor.
(deftest tree-invisible-and-disabled-ancestors
  (let ((ui (static-run
             (lambda ()
               (window (list (stack (list (button "Go" :key "go" :on-click :go)
                                          (stack (list (text-input "q" :key "q" :label "Q"
                                                                       :on-change :q))
                                                 :key "inner"))
                                    :key "panel" :visible nil)
                             (fieldset (list (button "Save" :key "save" :on-click :save))
                                       :key "fs" :legend "Set" :enabled nil)
                             (button "Free" :key "free" :on-click :free))
                       :key "w" :title "W" :on-close :bye)))))
    (ok (equal
         '((:role :group :class stack :path ("w" "panel") :visible nil :actions nil
            :children
            ((:role :button :name "Go" :class button :path ("w" "panel" "go") :actions nil)
             (:role :group :class stack :path ("w" "panel" "inner") :actions nil
              :children
              ((:role :textbox :name "Q" :class text-input :path ("w" "panel" "inner" "q")
                :actions nil)))))
           (:role :group :name "Set" :class fieldset :path ("w" "fs") :enabled nil :actions nil
            :children
            ((:role :button :name "Save" :class button :path ("w" "fs" "save") :actions nil)))
           (:role :button :name "Free" :class button :path ("w" "free")
            :actions (:click :focus)))
         (getf (first (ui-tree :run ui)) :children)))))

;;; ROOT and DEPTH.
(deftest tree-root-and-depth
  (let ((ui (gallery-run :form))
        (form-cut '(:role :form :class form :path ("main" "profile") :actions (:submit)
                    :child-count 5))
        (status '(:role :text :name "Not saved" :class text :path ("main" "status") :actions nil)))
    (ok (equal '((:role :window :name "Form" :class window :path ("main") :actions (:close)
                  :child-count 2))
               (ui-tree :run ui :depth 0)))
    (ok (equal `((:role :window :name "Form" :class window :path ("main") :actions (:close)
                  :children (,form-cut ,status)))
               (ui-tree :run ui :depth 1)))
    (ok (equal form-cut (ui-tree :run ui :root '("main" "profile") :depth 0)))
    (ok (equal status (ui-tree :run ui :root '("main" "status") :depth 0))
        "a leaf has no :child-count")
    (ok (equal '(:role :combobox :name "Colour" :class select-input
                 :path ("main" "profile" "color") :value "red" :options ("red" "green" "blue")
                 :actions (:change :focus))
               (ui-tree :run ui :root '("main" "profile" "color"))))
    (ok (equal (first (getf (first (ui-tree :run ui)) :children))
               (ui-tree :run ui :root '("main" "profile")))
        "with ROOT: that node's plist, whole")
    (ok (equal (ui-tree :run ui) (ui-tree :run ui :depth 2)))))

;;; "a window with no :on-close that is the only window root also has :close".
(deftest tree-sole-window-close
  (flet ((root-actions (view)
           (mapcar (lambda (node) (getf node :actions))
                   (ui-tree :run (static-run view) :depth 0))))
    (ok (equal '((:close)) (root-actions (lambda () (window nil :key "a" :title "A")))))
    (ok (equal '((:close) nil)
               (root-actions (lambda () (list (window nil :key "a" :title "A")
                                              (tray :key "t" :tooltip "T")))))
        "a tray is not a window")
    (ok (equal '(nil nil)
               (root-actions (lambda () (list (window nil :key "a" :title "A")
                                              (window nil :key "b" :title "B")))))
        "two windows: closing one does not quit")
    (ok (equal '((:close) nil)
               (root-actions (lambda () (list (window nil :key "a" :title "A" :on-close :bye)
                                              (window nil :key "b" :title "B")))))
        "a handler is a handler")))

(deftest tree-default-run
  (let ((ui (gallery-run :counter)))
    (ok (equal (ui-tree :run ui) (let ((*ui* ui)) (ui-tree))) "*ui* is the default run")
    (ok (equal (ui-find :run ui :role :button) (let ((*ui* ui)) (ui-find :role :button))))))

;;; ---- UI-TREE-TEXT ----

;;; Every part of a line, from hand-written agent nodes: the function takes data.
(deftest tree-text-format
  (ok (equal (text-lines "window \"W\" [w]"
                         "  textbox \"Password\" [w pw] = <redacted> (required, invalid)"
                         "  checkbox \"News\" [w news] (checked)"
                         "  group \"More\" [w more] (open, hidden, 2 children not shown)"
                         "  button \"Go\" [w (BUTTON 4)] (disabled)"
                         "  tablist [w tabs] = \"a\""
                         "    code [w tabs code] = \"(+ 1 2)\""
                         "  group [w 7]"
                         "  textbox \"All\" [w all] = \"x\" (required, invalid, disabled, hidden)")
             (ui-tree-text
              '((:role :window :name "W" :class window :path ("w") :actions (:close)
                 :children
                 ((:role :textbox :name "Password" :class text-input :path ("w" "pw")
                   :value :redacted :required t :error "Too short" :actions (:change :focus))
                  (:role :checkbox :name "News" :class checkbox :path ("w" "news") :checked t
                   :actions (:change :focus))
                  (:role :group :name "More" :class details :path ("w" "more") :open t
                   :visible nil :actions nil :child-count 2)
                  (:role :button :name "Go" :class button :path ("w" (button 4)) :enabled nil
                   :actions nil)
                  (:role :tablist :class tabs :path ("w" "tabs") :active "a"
                   :options (("a" . "A")) :actions (:select)
                   :children
                   ((:role :code :class code-block :path ("w" "tabs" "code") :text "(+ 1 2)"
                     :actions nil)))
                  (:role :group :class stack :path ("w" 7) :actions nil)
                  (:role :textbox :name "All" :class text-input :path ("w" "all") :value "x"
                   :required t :error "Bad" :enabled nil :visible nil :actions nil)))))))
  (ok (equal (text-lines "button \"Go\" [w go]")
             (ui-tree-text '(:role :button :name "Go" :class button :path ("w" "go")
                             :actions (:click :focus))))
      "one agent node")
  (ok (equal (text-lines "window \"A\" [a]" "button \"T\" [t]")
             (ui-tree-text '((:role :window :name "A" :class window :path ("a") :actions nil)
                             (:role :button :name "T" :class tray :path ("t") :actions nil))))
      "a list of roots"))

(deftest tree-text-of-a-run
  (let ((ui (gallery-run :counter)))
    (ok (equal (text-lines "window \"Counter\" [main]"
                           "  text \"Count: 0\" [main count]"
                           "  button \"+\" [main inc]"
                           "  button \"-\" [main dec] (disabled)")
               (ui-tree-text (ui-tree :run ui))))
    (ok (equal (text-lines "window \"Counter\" [main] (3 children not shown)")
               (ui-tree-text (ui-tree :run ui :depth 0)))))
  (let ((ui (gallery-run :form)))
    (fire-step ui '("main" "profile" "news") :change t)
    (ok (equal (text-lines "form [main profile]"
                           "  textbox \"Name\" [main profile name] = \"\""
                           "  spinbutton \"Age\" [main profile age]"
                           "  checkbox \"Newsletter\" [main profile news] (checked)"
                           "  combobox \"Colour\" [main profile color] = \"red\""
                           "  button \"Save\" [main profile save]")
               (ui-tree-text (ui-tree :run ui :root '("main" "profile")))))))

;;; ---- UI-FIND ----

(deftest-parametrize find-in-form
    ((criteria expected)
     :ids ("none" "role" "name" "name-is-exact" "contains" "contains-nothing-unnamed"
           "canvas-class" "ui-class" "within" "all-criteria")
     ('()
      '(("main") ("main" "profile") ("main" "profile" "name") ("main" "profile" "age")
        ("main" "profile" "news") ("main" "profile" "color") ("main" "profile" "save")
        ("main" "status")))
     ('(:role :textbox) '(("main" "profile" "name")))
     ('(:name "Name") '(("main" "profile" "name")))
     ('(:name "name") '())
     ('(:name (:contains "A"))
      '(("main" "profile" "name") ("main" "profile" "age") ("main" "profile" "save")
        ("main" "status")))
     ('(:name (:contains ""))
      '(("main") ("main" "profile" "name") ("main" "profile" "age") ("main" "profile" "news")
        ("main" "profile" "color") ("main" "profile" "save") ("main" "status")))
     ('(:class canvas-protocol:text-input) '(("main" "profile" "name")))
     ('(:class ui-node)
      '(("main") ("main" "profile") ("main" "profile" "name") ("main" "profile" "age")
        ("main" "profile" "news") ("main" "profile" "color") ("main" "profile" "save")
        ("main" "status")))
     ('(:within ("main" "profile") :role :button) '(("main" "profile" "save")))
     ('(:role :combobox :name (:contains "col") :class select-input :within ("main"))
      '(("main" "profile" "color"))))
  (let ((ui (gallery-run :form)))
    (ok (equal expected (apply #'ui-find :run ui criteria)))))

(deftest find-details
  (let ((ui (gallery-run :form)))
    (ok (equal '(("main" "profile") ("main" "profile" "name") ("main" "profile" "age")
                 ("main" "profile" "news") ("main" "profile" "color") ("main" "profile" "save"))
               (ui-find :run ui :within '("main" "profile")))
        "WITHIN: that node and its descendants")
    (ok (not (eq (ui-find :run ui) (ui-find :run ui))) "a fresh list")
    (fire-step ui '("main" "profile" "name") :change "Ada")
    (fire-step ui '("main" "profile") :submit)
    (ok (equal '(("main" "status")) (ui-find :run ui :name '(:contains "saved ada")))
        "names are read from the mounted tree"))
  (let ((ui (static-run
             (lambda ()
               (window (list (canvas:text-input "plain" :label "Plain")
                             (text-input "ui" :key "ui" :label "Ui"))
                       :key "w" :title "W")))))
    (ok (equal '(("w" (canvas-protocol:text-input 0)) ("w" "ui"))
               (ui-find :run ui :class 'canvas-protocol:text-input))
        "a canvas class name finds the plain component and the ui subclass")
    (ok (equal '(("w" "ui")) (ui-find :run ui :class 'text-input)))))
