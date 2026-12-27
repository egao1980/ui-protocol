(in-package #:ui-protocol/tests)

;;; tree-test: nodes, keys, props, validation.
;;; Brief: "The tree" (Nodes and keys, Canvas components, New nodes),
;;; proposed decisions "Message slots", "Handlers are data", "Two leaves
;;; canvas lacks"; src/nodes.lisp header.

(defun col (header key &rest args)
  (apply #'canvas:column header key args))

;;; Brief "Canvas components": each ui constructor yields its canvas class.
(deftest constructors-are-canvas-classes
  (let ((cases (list (list (stack nil) 'canvas:stack)
                     (list (grid nil) 'canvas:grid)
                     (list (card nil :title "T") 'canvas:card)
                     (list (details "S" nil) 'canvas:details)
                     (list (fieldset nil :legend "L") 'canvas:fieldset)
                     (list (tabs '("a" "b")) 'canvas:tabs)
                     (list (code-block "x") 'canvas:code-block)
                     (list (kv-list '(("k" . "v"))) 'canvas:kv-list)
                     (list (badge "ok" :status :ok) 'canvas:badge)
                     (list (table '((:a 1)) (list (col "A" :a))) 'canvas:table)
                     (list (form nil) 'canvas:form)
                     (list (text-input "n") 'canvas:text-input)
                     (list (textarea "n") 'canvas:textarea)
                     (list (number-input "n") 'canvas:number-input)
                     (list (date-input "n") 'canvas:date-input)
                     (list (checkbox "n") 'canvas:checkbox)
                     (list (select-input "n" '("a")) 'canvas:select-input)
                     (list (submit-button "Go") 'canvas:submit-button)
                     (list (chart :line :series (list (canvas:make-series "s" '((0 . 1) (1 . 2)))))
                           'canvas:chart))))
    (dolist (c cases)
      (destructuring-bind (node canvas-class) c
        (ok (typep node canvas-class) (format nil "~S is a ~S" (type-of node) canvas-class))
        (ok (typep node 'ui-node) (format nil "~S is a UI-NODE" (type-of node)))
        (ok (eq (find-symbol (symbol-name canvas-class) '#:stack-ui) (type-of node))
            (format nil "the class is STACK-UI:~A" (symbol-name canvas-class)))))))

(deftest new-nodes-are-ui-nodes
  (dolist (node (list (button "B") (text "t") (window nil) (menu-bar nil) (menu "M" nil)
                      (menu-item "I") (menu-separator) (dialog nil) (alert "A")
                      (file-chooser) (tray) (drawing-view)))
    (ok (typep node 'ui-node) (format nil "~S is a UI-NODE" (type-of node)))))

;;; Brief "Nodes and keys": common slots and their defaults.
(deftest common-slots
  (let ((b (button "B")))
    (ok (null (node-key b)))
    (ok (eq t (node-enabled-p b)))
    (ok (eq t (node-visible-p b)))
    (ok (null (node-a11y b))))
  (let ((b (button "B" :key "k" :enabled nil :visible nil :a11y '(:label "Bee"))))
    (ok (equal "k" (node-key b)))
    (ok (null (node-enabled-p b)))
    (ok (null (node-visible-p b)))
    (ok (equal '(:label "Bee") (node-a11y b)))))

;;; Brief "Nodes and keys": a string in a children list is a TEXT node.
(deftest bare-strings-are-text
  (let ((children (node-children (stack (list "hello" nil (list (button "B") "x"))))))
    (ok (= 3 (length children)) "NIL dropped, nested lists flattened")
    (ok (typep (first children) 'text))
    (ok (equal "hello" (text-string (first children))))
    (ok (typep (second children) 'button))
    (ok (equal "x" (text-string (third children)))))
  (ok (null (node-children (button "B"))) "a leaf has no children")
  (ok (equal '("c") (mapcar #'text-string (node-children (tabs '("a") :content "c"))))
      "tabs: the content is the child"))

;;; Brief "Nodes and keys": plain canvas components are accepted as nodes.
(deftest plain-canvas-components
  (let* ((tree (window (list (canvas:card (list "in") :title "C" :id "c")
                             (canvas:text-input "q" :label "Q"))
                       :key "w"))
         (ops (reconcile nil tree)))
    (ok (equal (list :create 2 'canvas:card (props 'card :title "C")) (second ops))
        "a plain canvas card: its own class, the ui props with no handlers")
    (ok (find-if (lambda (op) (and (eq (first op) :create) (eq (third op) 'canvas:text-input)
                                   (equal (fourth op) (props 'text-input :name "q" :label "Q"))))
                 ops))))

;;; Brief "Nodes and keys": label-like slots are strings or NIL.
(deftest label-like-slots-refuse-nodes
  (let ((node (badge "x")))
    (ok (signals (card nil :title node) 'ui-tree-error))
    (ok (signals (card nil :footer node) 'ui-tree-error))
    (ok (signals (details node nil) 'ui-tree-error))
    (ok (signals (fieldset nil :legend node) 'ui-tree-error))
    (ok (signals (text-input "n" :label node) 'ui-tree-error))
    (ok (signals (button node) 'ui-tree-error))
    (ok (signals (window nil :title node) 'ui-tree-error))
    (ok (signals (text node) 'ui-tree-error))
    (ok (signals (table '() (list (col node :a))) 'ui-tree-error) "column headers too")
    (ok (eq :label (handler-case (card nil :title node)
                     (ui-tree-error (c) (ui-error-reason c)))))
    (ok (typep (card nil :title "T" :footer nil) 'card))))

;;; Brief proposed decision "Handlers are data".
(deftest handlers-are-data
  (ok (signals (button "B" :on-click (lambda () :x)) 'ui-tree-error) "a function")
  (ok (signals (button "B" :on-click #'car) 'ui-tree-error))
  (ok (signals (button "B" :on-click (list :x #'car)) 'ui-tree-error) "a function inside a list")
  (ok (signals (button "B" :on-click (make-hash-table)) 'ui-tree-error) "unreadable data")
  (ok (signals (text-input "n" :on-change (make-instance 'test-program)) 'ui-tree-error))
  (ok (signals (alert "A" :buttons (list (cons "OK" #'car))) 'ui-tree-error) "alert button handlers")
  (ok (eq :handler (handler-case (button "B" :on-click #'car)
                     (ui-tree-error (c) (ui-error-reason c)))))
  (dolist (h (list :save 'save 42 1.5 "s" #\c '(:set-name "Bob") '(:a (1 2) "x" #\y)))
    (ok (equal h (node-handler (button "B" :on-click h) :click))
        (format nil "~S is a handler" h))))

;;; Brief "Nodes and keys": key fallback (key, id, class and position).
(deftest key-fallback
  (let ((run (make-headless-ui
              (fixed-view (lambda (m)
                            (declare (ignore m))
                            (list (window (list (button "k" :key "k")
                                                (text-input "f" :id "the-id")
                                                (button "z")
                                                "str"
                                                (text-input "g" :id "other" :key '(:k 1))))
                                  (tray :key "t")))))))
    (ok (equal (list '(window 0) "t") (mapcar #'snap-key (ui-snapshot run)))
        "an unkeyed root: (class position)")
    (ok (equal (list "k" "the-id" '(button 2) '(text 3) '(:k 1))
               (child-keys run '(window 0)))
        ":key, else the component id, else (class position); :key wins over :id")
    (ok (integerp (ui-handle run '((window 0) (button 2)))))))

;;; Brief "Nodes and keys": duplicate keys, restart USE-POSITIONS.
(deftest duplicate-keys
  (let ((tree (window (list (button "a" :key "k") (button "b" :key "k")) :key "w")))
    (ok (signals (reconcile nil tree) 'ui-duplicate-key))
    (let ((info (handler-case (reconcile nil tree)
                  (ui-duplicate-key (c) (list (ui-error-key-path c) (ui-error-key c))))))
      (ok (equal '(("w") "k") info) "KEY-PATH is the parent's, KEY the duplicate"))
    (let ((ops (handler-bind ((ui-duplicate-key
                                (lambda (c) (declare (ignore c)) (invoke-restart 'use-positions))))
                 (reconcile nil tree))))
      (ok (= 3 (count :create ops :key #'first)) "USE-POSITIONS mounts both buttons")))
  (ok (signals (reconcile nil (list (window nil :key "w") (window nil :key "w"))) 'ui-duplicate-key)
      "roots too"))

;;; Brief "New nodes": window, menu, dialog, alert, file-chooser, tray validation.
(deftest window-level-validation
  (flet ((reason (thunk)
           (handler-case (progn (funcall thunk) :no-error)
             (ui-tree-error (c) (ui-error-reason c)))))
    (ok (eq :size (reason (lambda () (window nil :width 0)))))
    (ok (eq :size (reason (lambda () (window nil :min-height -5)))))
    (ok (eq :size (reason (lambda () (window nil :height 1.5)))))
    (ok (eq :menu (reason (lambda () (menu-bar (list (button "x")))))))
    (ok (eq :menu (reason (lambda () (menu "M" (list (text "x")))))))
    (ok (eq :menu (reason (lambda () (tray :menu (button "x"))))))
    (ok (eq :kind (reason (lambda () (alert "A" :kind :shout)))))
    (ok (eq :buttons (reason (lambda () (alert "A" :buttons '("OK"))))))
    (ok (eq :mode (reason (lambda () (file-chooser :mode :both)))))
    (ok (eq :filters (reason (lambda () (file-chooser :filters '(("Lisp" . "*.lisp")))))))
    (ok (eq :label (reason (lambda () (alert nil)))) "alert text is required")
    (ok (eq :no-error (reason (lambda () (menu "M" (list (menu-item "a") (menu-separator)
                                                       (menu "Sub" (list (menu-item "b")))))))))
    (ok (eq :no-error (reason (lambda () (file-chooser :mode :save :filters '(("Lisp" "*.lisp"))))))))
  (ok (equal "Ctrl+s" (menu-item-shortcut (menu-item "Save" :shortcut "ctrl+S")))
      "a shortcut is stored as canvas's canonical chord")
  (ok (signals (menu-item "Bad" :shortcut "Ctrl+") 'canvas:canvas-error))
  (ok (equal "/tmp/" (file-chooser-directory (file-chooser :directory #p"/tmp/")))))

;;; Brief "New nodes": roots and window-level placement (checked by RECONCILE).
(deftest placement
  (flet ((reason (tree)
           (handler-case (progn (reconcile nil tree) :no-error)
             (ui-tree-error (c) (ui-error-reason c)))))
    (ok (eq :placement (reason (stack nil))) "a root must be a window or a tray")
    (ok (eq :placement (reason (window (list (window nil))))) "no window inside a window")
    (ok (eq :placement (reason (window (list (stack (list (menu-bar nil))))))) "menu-bar under a window")
    (ok (eq :placement (reason (window (list (stack (list (dialog nil))))))))
    (ok (eq :placement (reason (window (list (card (list (alert "A"))))))))
    (ok (eq :placement (reason (window (list (stack (list (file-chooser))))))))
    (ok (eq :placement (reason (window (list (menu-item "x"))))))
    (ok (eq :node (reason (window (list 42)))) "a number is not a node")
    (ok (eq :node (reason (window (list (canvas:live-region (canvas:canvas-link 'list) "e")))))
        "live-region is not in the ui vocabulary")
    (ok (eq :no-error (reason (list (window (list (menu-bar (list (menu "F" nil)))
                                                  (dialog nil) (alert "A") (file-chooser)))
                                    (tray :menu (menu "T" (list (menu-item "q"))))))))
    (ok (eq :no-error (reason nil)) "no roots")))

;;; Brief "Nodes and keys": NODE-PROPS order per class.
(deftest node-props-order
  (ok (equal (props 'text :string "hi") (node-props (text "hi"))))
  (ok (equal (props 'button :label "OK" :on-click :ok) (node-props (button "OK" :on-click :ok))))
  (ok (equal (props 'stack :direction :horizontal :a11y '(:label "Row"))
             (node-props (stack nil :direction :horizontal :a11y '(:label "Row")))))
  (ok (equal (props 'grid :columns 3) (node-props (grid nil :columns 3))))
  (ok (equal (props 'card :title "T" :footer "F") (node-props (card (list "x") :title "T" :footer "F"))))
  (ok (equal (props 'details :summary "S" :open t :on-toggle :tg)
             (node-props (details "S" nil :open t :on-toggle :tg))))
  (ok (equal (props 'fieldset :legend "L") (node-props (fieldset nil :legend "L"))))
  (ok (equal (props 'tabs :tabs '("a" ("b" . "Bee")) :active "b" :on-select :sel)
             (node-props (tabs '("a" ("b" . "Bee")) :active "b" :on-select :sel))))
  (ok (equal (props 'code-block :text "(+ 1 2)" :language "lisp")
             (node-props (code-block "(+ 1 2)" :language "lisp"))))
  (ok (equal (props 'kv-list :pairs '(("k" . "v"))) (node-props (kv-list '(("k" . "v"))))))
  (ok (equal (props 'badge :text "up" :status :ok) (node-props (badge "up" :status :ok))))
  (ok (equal (props 'form :on-submit :save) (node-props (form nil :on-submit :save))))
  (ok (equal (props 'text-input :name "n" :label "Name" :value "Bob" :placeholder "who"
                                :required t :on-change :c :on-submit :s :enabled nil)
             (node-props (text-input "n" :label "Name" :value "Bob" :placeholder "who" :required t
                                         :on-change :c :on-submit :s :enabled nil))))
  (ok (equal (props 'textarea :name "n" :rows 4) (node-props (textarea "n" :rows 4))))
  (ok (equal (props 'number-input :name "n" :min 0 :max 10 :step 2 :on-change :c)
             (node-props (number-input "n" :min 0 :max 10 :step 2 :on-change :c))))
  (ok (equal (props 'date-input :name "d" :value "2026-11-28")
             (node-props (date-input "d" :value "2026-11-28"))))
  (ok (equal (props 'checkbox :name "c" :label "C" :checked t)
             (node-props (checkbox "c" :label "C" :checked t))))
  (ok (equal (props 'select-input :name "s" :options '("a" ("b" . "Bee")) :value "a")
             (node-props (select-input "s" '("a" ("b" . "Bee")) :value "a"))))
  (ok (equal (props 'submit-button :label "Go" :name "act" :value "go")
             (node-props (submit-button "Go" :name "act" :value "go"))))
  (ok (equal (props 'window :title "W" :width 800 :height 600 :resizable nil :on-close :c)
             (node-props (window nil :title "W" :width 800 :height 600 :resizable nil :on-close :c))))
  (ok (equal (props 'menu-bar) (node-props (menu-bar nil))))
  (ok (equal (props 'menu :label "File") (node-props (menu "File" nil))))
  (ok (equal (props 'menu-item :label "Save" :shortcut "Ctrl+s" :checked t :on-click :save)
             (node-props (menu-item "Save" :shortcut "Ctrl+s" :checked t :on-click :save))))
  (ok (equal (props 'menu-separator) (node-props (menu-separator))))
  (ok (equal (props 'dialog :title "D" :modal nil) (node-props (dialog nil :title "D" :modal nil))))
  (ok (equal (props 'alert :text "Sure?" :kind :question :buttons '(("Yes" . :y)))
             (node-props (alert "Sure?" :kind :question :buttons '(("Yes" . :y))))))
  (ok (equal (props 'file-chooser :mode :save :title "Save" :filters '(("Text" "*.txt"))
                                  :on-choose :ch)
             (node-props (file-chooser :mode :save :title "Save" :filters '(("Text" "*.txt"))
                                       :on-choose :ch))))
  (ok (equal (props 'tray :icon "icon" :tooltip "Tip") (node-props (tray :icon "icon" :tooltip "Tip"))))
  (ok (equal (props 'drawing-view) (node-props (drawing-view)))))

;;; src/nodes.lisp header "Noted values": table props are data.
(deftest table-props
  (let ((tbl (table '((:n "b" :v 2) (:n "a" :v 1) (:n "c" :v 3))
                    (list (col "N" :n :name "n" :sortable t) (col "V" :v :align :end))
                    :sort "n" :page 2 :page-size 2 :caption "Letters" :on-activate :row)))
    (ok (equal (props 'table
                      :columns '((:header "N" :name "n" :sortable t :align nil)
                                 (:header "V" :name nil :sortable nil :align :end))
                      :rows '((2 "c" "3"))
                      :sort "n" :page 2 :page-size 2 :page-count 2 :caption "Letters"
                      :on-activate :row)
               (node-props tbl))
        "sorted, paged rows as (index . cells); page and page count"))
  (let ((tbl (table '((:n "b") (:n "a")) (list (col "N" :n)) :sort "nope")))
    (ok (equal '((0 "b") (1 "a")) (cdr (assoc :rows (node-props tbl))))
        "an unknown sort keeps the input order")
    (ok (null (cdr (assoc :page (node-props tbl)))) "no page size: no page")
    (ok (null (cdr (assoc :page-count (node-props tbl)))))))

;;; ui-protocol#102: a :SORT that is no string sorted nothing without a word.
(deftest table-sort-is-a-string
  (flet ((sorted-by (sort)
           (table '((:n "b") (:n "a")) (list (col "N" :n :name "n" :sortable t)) :sort sort)))
    (dolist (sort '(:n n #\n 1 ("n") ("n" :descending) t))
      (let ((condition (handler-case (progn (sorted-by sort) nil)
                         (ui-tree-error (c) c))))
        (ok condition (format nil "~S is refused" sort))
        (ok (and condition (eq :sort (ui-error-reason condition))))
        (ok (and condition (equal sort (ui-error-node condition))))))
    (ok (equal '((1 "a") (0 "b")) (cdr (assoc :rows (node-props (sorted-by "n"))))))
    (ok (equal '((0 "b") (1 "a")) (cdr (assoc :rows (node-props (sorted-by "-n"))))))
    (dolist (sort '(nil "" "-" "nope"))
      (ok (equal '((0 "b") (1 "a")) (cdr (assoc :rows (node-props (sorted-by sort)))))
          (format nil "~S sorts nothing, as before" sort)))))

;;; Brief "Canvas components": canvas's checks run and signal canvas's conditions.
(deftest canvas-checks-apply
  (ok (signals (stack nil :gap :huge) 'canvas:canvas-error))
  (ok (signals (grid nil :columns 9) 'canvas:canvas-error))
  (ok (signals (text-input "bad name") 'canvas:canvas-error))
  (ok (signals (tabs '("a" "b") :active "c") 'canvas:canvas-error))
  (ok (typep (tabs '("a" "b")) 'tabs) "ui tabs need no :id")
  (ok (signals (chart :pie :series nil) 'canvas:invalid-chart)))

;;; Brief "Accessibility fields": the :a11y plist is checked.
(deftest a11y-plist-validation
  (ok (signals (button "B" :a11y '(:role :button)) 'ui-tree-error) "roles come from the class")
  (ok (signals (button "B" :a11y '(:live :loud)) 'ui-tree-error))
  (ok (signals (button "B" :a11y '(:label)) 'ui-tree-error) "a plist")
  (ok (typep (text "t" :a11y '(:label "L" :description "D" :live :polite :hidden nil)) 'text)))

;;; src/nodes.lisp header "Handlers": NODE-HANDLER maps events to handler slots.
(deftest node-handler-events
  (ok (eq :c (node-handler (button "B" :on-click :c) :click)))
  (ok (eq :ch (node-handler (text-input "n" :on-change :ch :on-submit :s) :change)))
  (ok (eq :s (node-handler (text-input "n" :on-change :ch :on-submit :s) :submit)))
  (ok (eq :r (node-handler (window nil :on-resize :r) :resize)))
  (ok (eq :t (node-handler (details "S" nil :on-toggle :t) :toggle)))
  (ok (eq :p (node-handler (table nil nil :on-page :p) :page)))
  (ok (eq :x (node-handler (file-chooser :on-cancel :x) :cancel)))
  (ok (null (node-handler (button "B" :on-click :c) :change)) "no such slot: NIL")
  (ok (null (node-handler (text "t") :click)))
  (ok (null (node-handler (canvas:submit-button "Go") :click)) "plain canvas: no handlers"))
