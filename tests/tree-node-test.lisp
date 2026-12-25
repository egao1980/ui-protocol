(in-package #:ui-protocol/tests)

;;; Slice UN (0.8.0), contract tests: tree and tree-item. Brief: "UN contract",
;;; "Collections with rows (O3)" and decision 4: a tree is a collection of
;;; tree-items, each a collection of its children.

(defun un-files (open &key (total (and open 2)))
  "A window with a tree: the lazy item \"lib\" (OPEN: expanded, with its two
children) and the leaf \"README\"."
  (window (list (tree (list (tree-item "lib"
                                       (and open (list (tree-item "a.lisp" nil :key "a")
                                                       (tree-item "b.lisp" nil :key "b")))
                                       :total total :expanded open
                                       :on-toggle '(:toggled "lib") :on-range '(:kids "lib")
                                       :key "lib")
                            (tree-item "README" nil :key "readme"))
                      :label "Files" :on-select :picked :on-activate :open :key "tr"))
          :key "w" :title "W"))

(defun un-files-program (open &rest keys)
  (fixed-view (lambda (model) (declare (ignore model)) (apply #'un-files open keys))))

(deftest un-tree-item-props
  (ok (equal (node-props (tree-item "a.txt" nil))
             (list* '(:label . "a.txt") '(:gap . :m) '(:direction . :vertical) '(:total . 0)
                    '(:offset . 0) '(:indices) '(:on-range) '(:expanded) '(:on-toggle)
                    (un-tail)))
      "a leaf: :total defaults to the children given")
  (ok (eql 2 (cdr (assoc :total (node-props
                                 (tree-item "src" (list (tree-item "a" nil :key "a")
                                                        (tree-item "b" nil :key "b")))))))
      "a branch")
  (ok (equal (node-props (tree-item "lib" nil :total nil :on-range :kids :on-toggle :toggled
                                              :expanded t))
             (list* '(:label . "lib") '(:gap . :m) '(:direction . :vertical) '(:total)
                    '(:offset . 0) '(:indices) '(:on-range . :kids) '(:expanded . t)
                    '(:on-toggle . :toggled) (un-tail)))
      ":total nil: the number is not known (lazy children)")
  (ok (eql 50 (cdr (assoc :total (node-props
                                  (tree-item "big" (list (tree-item "a" nil :key "a"))
                                             :total 50))))))
  (ok (typep (tree-item "a" nil) 'collection))
  (ok (typep (tree nil) 'collection)))

(deftest un-tree-props
  (ok (equal (node-props (tree (list (tree-item "a" nil :key "a")) :label "Files"
                                                                     :on-activate :open))
             (list* '(:gap . :m) '(:direction . :vertical) '(:total) '(:offset . 0) '(:indices)
                    '(:on-range) '(:label . "Files") '(:selection-mode . :single) '(:selected)
                    '(:on-select) '(:on-activate . :open) (un-tail))))
  (ok (eq :row (construction-reason (lambda () (tree (list (option "a" :key "a"))))))
      "the roots are tree-items")
  (ok (eq :row (construction-reason (lambda () (tree-item "src" (list (text "a" :key "a"))))))
      "and so are an item's children")
  (ok (eq :handler (construction-reason (lambda () (tree-item "a" nil :on-toggle #'car)))))
  (ok (eq :selection-mode (construction-reason (lambda () (tree nil :selection-mode t))))))

(deftest un-tree-roles-and-state
  (with-agent-run (ui (un-files-program t))
    (let ((tree (un-node ui "w" "tr"))
          (lib (un-node ui "w" "tr" "lib"))
          (a (un-node ui "w" "tr" "lib" "a"))
          (readme (un-node ui "w" "tr" "readme")))
      (ok (eq :tree (getf tree :role)))
      (ok (equal "Files" (getf tree :name)))
      (ok (equal '(:select :activate) (un-actions tree)))
      (ok (eq :treeitem (getf lib :role)))
      (ok (equal "lib" (getf lib :name)))
      (ok (eql 1 (getf lib :level)) ":level, from 1")
      (ok (eql 2 (getf a :level)))
      (ok (eql 1 (getf readme :level)))
      (ok (eq t (getf lib :expanded)))
      (ok (eq :absent (getf a :expanded :absent)) "a leaf has no :expanded")
      (ok (eq :absent (getf readme :expanded :absent)))
      (ok (eql 0 (getf lib :index)) "an item is a row of its parent")
      (ok (eql 0 (getf a :index)))
      (ok (eql 2 (getf lib :total)))
      (ok (equal '(:toggle :range) (un-actions lib)))
      (ok (null (un-actions a)))))
  (with-agent-run (ui (un-files-program nil))
    (let ((lib (un-node ui "w" "tr" "lib")))
      (ok (null (getf lib :expanded :absent)) "it can have children: :expanded nil")
      (ok (eq :absent (getf lib :total :absent)) "not known"))
    (ok (equal (ui-find :run ui :role :treeitem) '(("w" "tr" "lib") ("w" "tr" "readme"))))))

(deftest un-tree-text
  (with-agent-run (ui (un-files-program t))
    (ok (equal (ui-tree-text (ui-tree :run ui))
               (format nil "window \"W\" [w]~@
                            ~2Ttree \"Files\" [w tr] rows 0-1~@
                            ~4Ttreeitem \"lib\" [w tr lib] rows 0-1 of 2 #0 (expanded)~@
                            ~6Ttreeitem \"a.lisp\" [w tr lib a] #0~@
                            ~6Ttreeitem \"b.lisp\" [w tr lib b] #1~@
                            ~4Ttreeitem \"README\" [w tr readme] #1~%"))))
  (with-agent-run (ui (un-files-program nil))
    (ok (equal (ui-tree-text (ui-tree :run ui))
               (format nil "window \"W\" [w]~@
                            ~2Ttree \"Files\" [w tr] rows 0-1~@
                            ~4Ttreeitem \"lib\" [w tr lib] no rows #0 (collapsed)~@
                            ~4Ttreeitem \"README\" [w tr readme] #1~%")))))

(deftest un-tree-expansion-ops
  (ok (equal (un-ops (un-files nil) (un-files t))
             '((:set 3 :total 2) (:set 3 :expanded t) (:create 5 tree-item) (:insert 3 5 0)
               (:create 6 tree-item) (:insert 3 6 1)))
      "the golden ops of an expansion")
  (ok (equal (un-ops (un-files t) (un-files nil))
             '((:set 3 :total nil) (:set 3 :expanded nil) (:remove 3 4) (:destroy 4)
               (:remove 3 5) (:destroy 5))))
  (ok (equal (un-ops (un-files nil) (un-files nil :total 2))
             '((:set 3 :total 2)))))

(deftest un-tree-toggle-then-range
  (with-agent-run (ui (make-program
                       :model nil
                       :update (lambda (model message)
                                 (append model (list message)))
                       :view (lambda (model)
                               ;; expanded once the rows were asked for
                               (un-files (and (find :kids model :key #'first) t)))))
    (ok (equal '(:toggle :range) (un-actions (un-node ui "w" "tr" "lib"))))
    (ui-act '("w" "tr" "lib") :toggle :value t :run ui)
    (ok (equal (ui-model ui) '((:toggled "lib" t))) ":on-toggle (expanded-p)")
    (ok (null (child-keys ui "w" "tr" "lib")) "the program decides what is mounted")
    (ui-act '("w" "tr" "lib") :range :value '(0 20) :run ui)
    (ok (equal (ui-model ui) '((:toggled "lib" t) (:kids "lib" 0 20))) "then :range 0 N")
    (ok (equal '("a" "b") (child-keys ui "w" "tr" "lib")))
    (ok (eq t (getf (un-node ui "w" "tr" "lib") :expanded)))))

(deftest un-tree-expanded-is-reported
  (with-agent-run (ui (un-files-program nil))
    (ok (equal '(:toggled "lib" t) (ui-fire ui '("w" "tr" "lib") :toggle t)))
    (ok (eq t (getf (un-node ui "w" "tr" "lib") :expanded)) "the echo")
    (ok (eq t (snap-prop ui '("w" "tr" "lib") :expanded)) "the native state")
    (ok (un-flag-p "expanded" ui "w" "tr" "lib"))
    (ui-step ui)
    (ok (null (snap-prop ui '("w" "tr" "lib") :expanded)) "controlled: set back")
    (ok (un-flag-p "collapsed" ui "w" "tr" "lib"))))

(deftest un-tree-rows-are-collection-rows
  (with-agent-run (ui (un-files-program t :total 50))
    (let ((tr (ui-handle ui '("w" "tr")))
          (lib (ui-handle ui '("w" "tr" "lib")))
          (a (ui-handle ui '("w" "tr" "lib" "a"))))
      (ok (has-fact-p ui (list :row tr lib 0)) "UL's (:row C R I), for an item of the tree")
      (ok (has-fact-p ui (list :row lib a 0)) "and for an item of an item")
      (ok (has-fact-p ui (list :total lib 50)) "UL's (:total H N)")
      (ok (has-fact-p ui (list :total a 0))))
    (ok (equal '(("w" "tr" "lib" "b") 50)
               (multiple-value-list (ui-row '("w" "tr" "lib") 1 :run ui))))
    (ok (null (ui-row '("w" "tr" "lib") 30 :run ui)))
    (ok (eq :outside-window
            (un-reason (lambda () (ui-act '("w" "tr" "lib" "zz") :toggle :value t :run ui))))
        ":outside-window through an item")
    (ui-act '("w" "tr" "lib") :range :value '(30 10) :run ui)
    (ok (equal (ui-model ui) '((:kids "lib" 30 10))))
    (ok (equal "treeitem \"lib\" [w tr lib] rows 0-1 of 50 #0 (expanded, 2 children not shown)"
               (un-line ui "w" "tr" "lib"))
        "collection's rows note holds")))

(deftest un-tree-activate
  (with-agent-run (ui (un-files-program t))
    (ui-act '("w" "tr") :activate :value '("lib" "a") :run ui)
    (fire-step ui '("w" "tr") :activate '("readme"))
    (ok (equal (ui-model ui) '((:open ("lib" "a")) (:open ("readme"))))
        "the item's key path from the tree")))

(deftest un-tree-row-keys
  (ok (signals (reconcile nil (un-win (list (tree (list (tree-item "a" nil)
                                                        (tree-item "b" nil))
                                                  :key "tr"))))
               'ui-tree-error)
      "UL's row-key rule: an item needs a key"))
