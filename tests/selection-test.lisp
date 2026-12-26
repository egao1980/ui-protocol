(in-package #:ui-protocol/tests)

;;; Slice UN (0.8.0), contract tests: the selection model. Brief: "UN
;;; contract", "The selection model (O8)" and "Collections with rows (O3)".
;;; One model for listbox, tree and table; which selection is accepted is a
;;; rule set, judged for views, agents and the display alike.

(defun un-options (&rest keys)
  (loop for key in keys collect (option (string-upcase key) :key key)))

(defun un-listbox (&rest keys &key (selected '("a")) (on-select :picked) &allow-other-keys)
  (apply #'listbox (un-options "a" "b" "c" "d")
         :label "Pick" :selected selected :on-select on-select :on-activate :act :key "lb"
         (loop for (k v) on keys by #'cddr
               unless (member k '(:selected :on-select)) append (list k v))))

(defun un-list-program (&rest keys)
  (un-fixed (lambda () (list (apply #'un-listbox keys)))))

(defmacro un-with-run ((var program &rest options) &body body)
  "BODY with VAR a headless run of PROGRAM made with OPTIONS, always stopped."
  `(let ((,var (make-headless-ui ,program :agent-access :act ,@options)))
     (unwind-protect (progn ,@body)
       (ui-stop ,var))))

(defun un-deliver (run view id path event payload &rest keys)
  "One event of VIEW on the node at PATH -> (status reason)."
  (let ((result (first (ui-deliver run view
                                   (list (apply #'uev id (ui-handle run path) event
                                                :payload payload keys))))))
    (list (getf result :status) (getf result :reason))))

(defparameter +un-locked-rule+
  '(stack-logic:rule (:refused ?e 45 :selection) :- (:selects-key ?e "locked")))

;;; ---- the nodes ----

(deftest un-listbox-props
  (ok (equal (node-props (option "A" :description "The first"))
             (list* '(:label . "A") '(:description . "The first") (un-tail))))
  (ok (equal (node-props (listbox (un-options "a" "b") :label "Pick" :selected '("a")
                                                        :on-select :picked :on-activate :act))
             (list* '(:gap . :m) '(:direction . :vertical) '(:total) '(:offset . 0) '(:indices)
                    '(:on-range) '(:label . "Pick") '(:selection-mode . :single)
                    '(:selected "a") '(:on-select . :picked) '(:on-activate . :act) (un-tail)))
      "collection's props, then the model's; the default mode is :single")
  (ok (typep (listbox nil) 'collection))
  (ok (equal (mapcar #'node-key (node-children (listbox (un-options "a" "b")))) '("a" "b"))))

(deftest un-listbox-checks
  (ok (eq :row (construction-reason (lambda () (listbox (list (text "a" :key "a")))))))
  (ok (eq :selection-mode (construction-reason (lambda () (listbox nil :selection-mode :many)))))
  (ok (eq :selected (construction-reason (lambda () (listbox nil :selected "a")))))
  (ok (eq :handler (construction-reason (lambda () (listbox nil :on-select #'car)))))
  (ok (eq :handler (construction-reason (lambda () (listbox nil :on-activate #'car)))))
  (ok (eq :no-error (construction-reason
                     (lambda () (listbox (un-options "a") :total 100 :selected '("zz")))))
      "a selection names identities, not mounted rows"))

(deftest un-listbox-agent-tree
  (with-agent-run (ui (un-list-program))
    (let ((node (un-node ui "w" "lb")))
      (ok (eq :listbox (getf node :role)))
      (ok (equal "Pick" (getf node :name)))
      (ok (eq :single (getf node :selection-mode)))
      (ok (equal '("a") (getf node :selected)))
      (ok (equal '(:select :activate) (un-actions node))))
    (let ((row (un-node ui "w" "lb" "a")))
      (ok (eq :option (getf row :role)))
      (ok (equal "A" (getf row :name)))
      (ok (eql 0 (getf row :index)))
      (ok (eq t (getf row :selected)) "a materialised row that is selected"))
    (ok (eq :absent (getf (un-node ui "w" "lb" "b") :selected :absent)))
    (ok (equal (un-line ui "w" "lb" "a") "option \"A\" [w lb a] #0 (selected)"))
    (ok (equal (un-line ui "w" "lb" "b") "option \"B\" [w lb b] #1"))
    (ok (equal (ui-find :run ui :role :option :name "C") '(("w" "lb" "c"))))))

;;; ---- facts and rules ----

(deftest un-selection-mode-facts
  (with-agent-run (ui (un-fixed
                       (lambda ()
                         (list (un-listbox)
                               (listbox (un-options "x") :label "Off" :selection-mode :none
                                                         :key "off")
                               (un-table :selection-mode :multiple :key "t")
                               (tree (list (tree-item "src" nil :key "src")) :label "Files"
                                                                             :key "tr")
                               (button "B" :key "b")))))
    (flet ((mode (key) (list :selection-mode (ui-handle ui (list "w" key))
                             (ecase (char key 0) (#\l :single) (#\o :none) (#\t (if (string= key "t")
                                                                                    :multiple
                                                                                    :single))))))
      (dolist (key '("lb" "off" "t" "tr"))
        (ok (has-fact-p ui (mode key)) (format nil "the fact of ~A" key)))
      (ok (= 4 (length (ui-facts ui :selection-mode)))))))

(deftest un-selection-rules
  (let ((rules (ui-selection-rules)))
    (ok (= 2 (length rules)))
    (ok (not (eq rules (ui-selection-rules))) "a fresh list")
    (ok (cl:every (lambda (rule) (eq (first rule) 'stack-logic:rule)) rules))
    (ok (cl:every (lambda (rule)
                    (let ((head (second rule)))
                      (and (eq (first head) :refused) (eql 45 (third head))
                           (eq :selection (fourth head)))))
                  rules)
        "rank 45, reason :selection"))
  (flet ((count-reason (reason)
           (count-if (lambda (rule)
                       (let ((head (second rule)))
                         (and (consp head) (eq (first head) :refused) (eql 45 (third head))
                              (eq reason (fourth head)))))
                     (ui-event-rules))))
    (ok (= 2 (count-reason :selection)) "part of what (ui-event-rules) returns")
    (ok (= 1 (count-reason :drop)))))

;;; ---- the default rules, three ways in ----

(deftest un-selection-from-a-view
  (un-with-run (run (un-list-program))
    (ui-attach-view run :id :phone)
    (ok (equal '(:refused :selection)
               (un-deliver run :phone 1 '("w" "lb") :select '(("b" "c"))))
        ":single takes one key")
    (ok (equal '(:applied nil) (un-deliver run :phone 2 '("w" "lb") :select '(("b")))))
    (ok (equal '(:applied nil) (un-deliver run :phone 3 '("w" "lb") :select '(nil)))
        "none selected is a selection")
    (ui-step run)
    (ok (equal (ui-model run) '((:picked ("b")) (:picked nil)))
        "the whole new list, as one argument"))
  (un-with-run (run (un-list-program :selection-mode :none))
    (ui-attach-view run :id :phone)
    (ok (equal '(:refused :selection)
               (un-deliver run :phone 1 '("w" "lb") :select '(("b")))))
    (ok (equal '(:refused :selection)
               (un-deliver run :phone 2 '("w" "lb") :select '(nil)))))
  (un-with-run (run (un-list-program :selection-mode :multiple))
    (ui-attach-view run :id :phone)
    (ok (equal '(:applied nil)
               (un-deliver run :phone 1 '("w" "lb") :select '(("d" "b")))))
    (ui-step run)
    (ok (equal (ui-model run) '((:picked ("d" "b")))) "the order is the view's")))

(deftest un-selection-from-an-agent
  (with-agent-run (ui (un-list-program))
    (ok (eq :selection (un-reason (lambda ()
                                    (ui-act '("w" "lb") :select :value '("b" "c") :run ui))))
        "without :commit")
    (ok (eq :selection (un-reason (lambda ()
                                    (ui-act '("w" "lb") :select :value '("b" "c") :run ui
                                            :commit (ui-run-commit ui)))))
        "with :commit")
    (ok (null (ui-model ui)) "nothing was sent")
    (ui-act '("w" "lb") :select :value '("b") :run ui)
    (ui-act '("w" "lb") :select :value '() :run ui)
    (ok (equal (ui-model ui) '((:picked ("b")) (:picked nil)))))
  (with-agent-run (ui (un-list-program :selection-mode :none))
    (ok (eq :selection (un-reason (lambda ()
                                    (ui-act '("w" "lb") :select :value '("b") :run ui))))))
  (with-agent-run (ui (un-list-program :on-select nil))
    (ok (eq :no-handler (un-reason (lambda ()
                                     (ui-act '("w" "lb") :select :value '("b" "c") :run ui))))
        "no handler comes first")))

(deftest un-selection-from-the-display
  (with-agent-run (ui (un-list-program))
    (ok (null (ui-fire ui '("w" "lb") :select '("b" "c")))
        "dropped, as the backend's other undeliverable events are")
    (ui-step ui)
    (ok (null (ui-model ui)))
    (ok (ui-fire ui '("w" "lb") :select '("b")))
    (ui-step ui)
    (ok (equal (ui-model ui) '((:picked ("b")))))))

(deftest un-selection-program-rule
  (un-with-run (run (un-fixed (lambda ()
                                (list (listbox (un-options "a" "locked" "c")
                                               :label "Pick" :selection-mode :multiple
                                               :on-select :picked :key "lb"))))
                    :event-rules (append (ui-event-rules) (list +un-locked-rule+)))
    (ui-attach-view run :id :phone)
    (ok (equal '(:refused :selection)
               (un-deliver run :phone 1 '("w" "lb") :select '(("a" "locked"))))
        "(:selects-key ID KEY) is assumed for each key")
    (ok (eq :selection (un-reason (lambda ()
                                    (ui-act '("w" "lb") :select :value '("locked") :run run)))))
    (ok (null (ui-fire run '("w" "lb") :select '("locked" "c"))))
    (ok (equal '(:applied nil)
               (un-deliver run :phone 2 '("w" "lb") :select '(("a" "c")))))
    (ui-step run)
    (ok (equal (ui-model run) '((:picked ("a" "c")))))))

;;; ---- a reported prop ----

(deftest un-selection-echo
  (with-agent-run (ui (un-list-program))
    (ui-fire ui '("w" "lb") :select '("b"))
    ;; before the batch: the echo and the native state
    (ok (equal '("b") (getf (un-node ui "w" "lb") :selected)))
    (ok (equal '("b") (snap-prop ui '("w" "lb") :selected)))
    (ok (eq t (getf (un-node ui "w" "lb" "b") :selected)))
    (ok (eq :absent (getf (un-node ui "w" "lb" "a") :selected :absent)))
    (ui-step ui)
    (ok (equal '("a") (snap-prop ui '("w" "lb") :selected))
        "controlled: the view said (\"a\") again"))
  (with-agent-run (ui (make-program
                       :model '("a")
                       :update (lambda (model message) (declare (ignore model)) (second message))
                       :view (lambda (model) (un-win (list (un-listbox :selected model))))))
    (ui-act '("w" "lb") :select :value '("c") :run ui)
    (ok (equal '("c") (getf (un-node ui "w" "lb") :selected)))
    (ok (equal '("c") (snap-prop ui '("w" "lb") :selected)))
    (ok (un-flag-p "selected" ui "w" "lb" "c"))
    (ok (not (un-flag-p "selected" ui "w" "lb" "a")))))

(deftest un-selection-of-a-row-that-is-not-mounted
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (listbox (un-options "a" "b")
                                                 :label "Pick" :total 100 :selected '("zz")
                                                 :on-select :picked :on-range :more
                                                 :key "lb")))))
    (ok (equal '("zz") (getf (un-node ui "w" "lb") :selected)))
    (ok (eql 100 (getf (un-node ui "w" "lb") :total)) "collection's state holds")
    (ui-act '("w" "lb") :select :value '("q9") :run ui)
    (ok (equal (ui-model ui) '((:picked ("q9")))) "a selection does not need the row")
    (progn
      (ok (null (ui-row '("w" "lb") 50 :run ui)) "UL's ui-row: the row is not mounted")
      (ok (eq :outside-window
              (un-reason (lambda () (ui-act '("w" "lb" "zz") :click :run ui))))
          "UL's :outside-window, unchanged"))
    (ui-act '("w" "lb") :range :value '(50 10) :run ui)
    (ok (equal (ui-model ui) '((:picked ("q9")) (:more 50 10))))))

(deftest un-selection-if-unchanged
  (with-agent-run (ui (un-list-program))
    (let ((commit (ui-run-commit ui)))
      (ok (signals (ui-act '("w" "lb") :select :value '("b") :run ui :commit commit
                                                     :saw '("x"))
                   'ui-stale-change)
          "an agent's event is :if-unchanged: the list it saw is not the list")
      (ok (null (ui-model ui)))
      (ui-act '("w" "lb") :select :value '("b") :run ui :commit commit :saw '("a"))
      (ok (equal (ui-model ui) '((:picked ("b")))))))
  (un-with-run (run (un-list-program) :stale-rules '((:if-unchanged :event :select)))
    (ui-attach-view run :id :phone)
    (ok (equal '(:refused :stale)
               (un-deliver run :phone 1 '("w" "lb") :select '(("b")) :saw '("x")))
        ":selected is a target prop: UR's stale rules apply")
    (ok (equal '(:applied nil)
               (un-deliver run :phone 2 '("w" "lb") :select '(("b")) :saw '("a"))))))

;;; ---- activation stays apart ----

(deftest un-listbox-activate
  (with-agent-run (ui (un-list-program))
    (ui-act '("w" "lb") :activate :value "c" :run ui)
    (fire-step ui '("w" "lb") :activate "d")
    (ok (equal (ui-model ui) '((:act "c") (:act "d"))) "the row's key")
    (ok (equal '("a") (getf (un-node ui "w" "lb") :selected)) "focus and activation are not selection")))

;;; ---- table and tree ----

(deftest un-table-selection
  (ok (equal (node-props (un-table)) (node-props (un-table :selection-mode :none)))
      "a table of 0.7.0")
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (un-table :selection-mode :multiple :selected '(0)
                                                  :on-select :rows :key "t")
                                        (un-table :selection-mode :single :on-select :row
                                                  :key "t1")))))
    (let ((node (un-node ui "w" "t")))
      (ok (eq :multiple (getf node :selection-mode)))
      (ok (equal '(0) (getf node :selected)) "row indices, as :on-activate has")
      (ok (equal '(:select) (un-actions node))))
    (ui-act '("w" "t") :select :value '(0 1) :run ui)
    (ok (equal (ui-model ui) '((:rows (0 1)))))
    (ok (eq :selection (un-reason (lambda ()
                                    (ui-act '("w" "t1") :select :value '(0 1) :run ui)))))
    (ui-act '("w" "t1") :select :value '(1) :run ui)
    (ok (equal (ui-model ui) '((:rows (0 1)) (:row (1)))))))

;;; ui-protocol#58: a table's :selected is absent at its default, and is kept all the same.
(deftest un-table-keeps-a-first-selection
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (un-table :selection-mode :multiple :on-select :rows
                                                  :key "t")
                                        (un-table :selection-mode :multiple
                                                  :initial-selected '(1) :key "own")))))
    (let ((view (make-headless-view ui :id "v")))
      (flet ((native (key)
               (snap-prop ui (list "w" key) :selected))
             (shown (key)
               (cdr (assoc :selected
                           (snap-props (find-snapshot (headless-view-snapshot view)
                                                      (list "w" key)))))))
        (testing "the first selection comes from the tree"
          (ok (equal '(1) (native "own")))
          (ok (equal '(1) (shown "own")))
          (ok (null (native "t"))))
        (testing "what the user selects is there for the next toggle"
          (ui-fire ui '("w" "t") :select '(1))
          (ok (equal '(1) (native "t")))
          (ui-fire ui '("w" "own") :select '(0 1))
          (ok (equal '(0 1) (native "own"))))
        (testing "in a view's tree"
          (headless-view-fire view '("w" "t") :select '(0))
          (ok (equal '(0) (shown "t"))))
        (testing "after the batch: the program gives none again, the view keeps its own"
          (ui-step ui)
          (ok (null (native "t")))
          (ok (null (shown "t")))
          (ok (equal '(0 1) (native "own"))))))))

(deftest un-tree-selection
  (with-agent-run (ui (un-fixed
                       (lambda ()
                         (list (tree (list (tree-item "src"
                                                      (list (tree-item "a.lisp" nil :key "a")
                                                            (tree-item "b.lisp" nil :key "b"))
                                                      :expanded t :key "src")
                                           (tree-item "README" nil :key "readme"))
                                     :label "Files" :selected '(("src" "a"))
                                     :on-select :picked :key "tr")))))
    (ok (equal '(("src" "a")) (getf (un-node ui "w" "tr") :selected))
        "an item's key path from the tree")
    (ok (eq :single (getf (un-node ui "w" "tr") :selection-mode)) "the default mode")
    (ok (eq t (getf (un-node ui "w" "tr" "src" "a") :selected)))
    (ok (eq :absent (getf (un-node ui "w" "tr" "src" "b") :selected :absent)))
    (ok (eq :absent (getf (un-node ui "w" "tr" "src") :selected :absent)))
    (ok (un-flag-p "selected" ui "w" "tr" "src" "a"))
    (ok (eq :selection (un-reason (lambda ()
                                    (ui-act '("w" "tr") :select
                                            :value '(("src" "a") ("readme")) :run ui)))))
    (ui-act '("w" "tr") :select :value '(("readme")) :run ui)
    (ok (equal (ui-model ui) '((:picked (("readme"))))))))

;;; ---- tabs: the :single case in its 0.1.0 spelling ----

(deftest un-tabs-untouched
  (flet ((some-tabs (&rest keys)
           (apply #'tabs '(("one" . "One") ("two" . "Two")) :active "one" :key "tabs" keys)))
    (ok (equal (node-props (some-tabs :on-select :tab))
               (props 'tabs :tabs '(("one" . "One") ("two" . "Two")) :active "one"
                            :on-select :tab)))
    (with-agent-run (ui (un-fixed (lambda () (list (some-tabs :on-select :tab)))))
      (ok (null (ui-facts ui :selection-mode)) "tabs has no such fact")
      (ok (eq :absent (getf (un-node ui "w" "tabs") :selection-mode :absent)))
      (ui-act '("w" "tabs") :select :value "two" :run ui)
      (ok (equal (ui-model ui) '((:tab "two"))) "the tab's key, not a list"))))
