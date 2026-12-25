(in-package #:ui-protocol/tests)

;;; Slice UN (0.8.0), contract tests: the extension tail. Brief: "UN contract",
;;; "The extension tail". An extension prop is in NODE-PROPS only when it is not
;;; its default, after the common tail, in a fixed order.

(defun un-table (&rest keys)
  (apply #'table '((1 "a") (2 "b")) (list (canvas:column "N" #'first)) keys))

(deftest un-tail-absent-at-default
  (ok (null (un-ext (button "Go"))))
  (ok (null (un-ext (button "Go" :tooltip nil :context-menu nil :busy nil :drag nil
                                 :on-drop nil)))
      "the defaults, written out")
  (ok (null (un-ext (dialog nil :dismiss :request))))
  (ok (null (un-ext (popover nil :dismiss :any))))
  (ok (null (un-ext (menu-item "Copy" :kind :normal))))
  (ok (null (un-ext (un-table :selection-mode :none :selected nil))))
  (ok (null (un-ext (text-input "n" :read-only nil :description nil))))
  (ok (null (un-ext (heading "T"))) "a new class has the tail too")
  (ok (equal (node-props (button "Go" :tooltip nil)) (props 'button :label "Go"))))

(deftest un-tail-order
  (ok (equal (un-ext (text-input "n" :label "N" :on-drop :dropped :drag '(:card 1) :busy t
                                     :context-menu "m" :tooltip "Tip"
                                     :initial-value "x" :description "Help" :read-only t))
             '((:read-only . t) (:description . "Help") (:initial-value . "x")
               (:tooltip . "Tip") (:context-menu . "m") (:busy . t) (:drag :card 1)
               (:on-drop . :dropped))))
  (ok (equal (un-ext (dialog nil :tooltip "Tip" :dismiss :none))
             '((:dismiss . :none) (:tooltip . "Tip"))))
  (ok (equal (un-ext (popover nil :busy t :dismiss :request))
             '((:dismiss . :request) (:busy . t))))
  (ok (equal (un-ext (menu-item "Bold" :busy t :kind :check))
             '((:kind . :check) (:busy . t))))
  (ok (equal (un-ext (un-table :tooltip "Tip" :on-select :picked :selected '(1)
                               :selection-mode :multiple))
             '((:selection-mode . :multiple) (:selected 1) (:on-select . :picked)
               (:tooltip . "Tip"))))
  (ok (equal (un-ext (menu "Edit" nil :tooltip "Tip" :on-open :opened))
             '((:on-open . :opened) (:tooltip . "Tip"))))
  (ok (equal (un-ext (details "More" nil :busy t :initial-open t))
             '((:initial-open . t) (:busy . t))))
  (ok (equal (un-ext (heading "T" :busy t :tooltip "Tip"))
             '((:tooltip . "Tip") (:busy . t))))
  (ok (equal (un-ext (slider "v" :label "V" :busy t :read-only t))
             '((:read-only . t) (:busy . t))))
  (ok (equal (un-ext (listbox nil :label "L" :drag "list" :tooltip "Tip"))
             '((:tooltip . "Tip") (:drag . "list")))))

(deftest un-tail-window-and-tray
  (ok (equal (node-props (window nil :key "w" :on-drop :files))
             (props 'window :on-drop :files))
      "a window keeps its 0.1.0 :on-drop, an ordinary prop")
  (ok (equal (un-ext (window nil :key "w" :on-drop :files :tooltip "Tip" :busy t))
             '((:tooltip . "Tip") (:busy . t))))
  (ok (equal (node-props (tray :tooltip "Gallery"))
             (props 'tray :tooltip "Gallery"))
      "a tray keeps its 0.1.0 :tooltip, an ordinary prop")
  (ok (equal (un-ext (tray :tooltip "Gallery" :busy t)) '((:busy . t)))))

(defun un-button-tree (&rest keys)
  (window (list (apply #'button "Go" :key "b" keys)) :key "w"))

(deftest un-tail-set-when-a-prop-appears
  (ok (equal (un-ops (un-button-tree) (un-button-tree :tooltip "Run it"))
             '((:set 2 :tooltip "Run it"))))
  (ok (equal (un-ops (un-button-tree) (un-button-tree :busy t :tooltip "Run it"))
             '((:set 2 :tooltip "Run it") (:set 2 :busy t)))
      "in the order of the tail")
  (ok (equal (un-ops (un-button-tree :tooltip "Run it") (un-button-tree :tooltip "Run"))
             '((:set 2 :tooltip "Run"))))
  (ok (null (un-ops (un-button-tree :tooltip "Run it") (un-button-tree :tooltip "Run it"))))
  (ok (equal (un-ops (un-button-tree) (un-button-tree :drag '(:card 1) :on-drop :dropped))
             '((:set 2 :drag (:card 1)) (:set 2 :on-drop :dropped))))
  (ok (equal (un-ops (un-button-tree) (un-button-tree :enabled nil :busy t))
             '((:set 2 :enabled nil) (:set 2 :busy t)))
      "after the node's ordinary props"))

(deftest un-tail-set-when-a-prop-goes
  (ok (equal (un-ops (un-button-tree :tooltip "Run it") (un-button-tree))
             '((:set 2 :tooltip nil))))
  (ok (equal (un-ops (un-button-tree :busy t :tooltip "Run it") (un-button-tree))
             '((:set 2 :tooltip nil) (:set 2 :busy nil)))
      "each a :set with the default, in the order of the tail")
  (flet ((dialog-tree (&rest keys)
           (window (list (apply #'dialog nil :title "Sure?" :key "d" keys)) :key "w"))
         (item-tree (&rest keys)
           (window (list (menu-bar (list (menu "Edit" (list (apply #'menu-item "Bold"
                                                                   :key "i" keys))
                                               :key "m"))
                                   :key "mb"))
                   :key "w"))
         (table-tree (&rest keys)
           (window (list (apply #'un-table :key "t" keys)) :key "w")))
    (ok (equal (un-ops (dialog-tree :dismiss :none) (dialog-tree))
               '((:set 2 :dismiss :request))))
    (ok (equal (un-ops (dialog-tree) (dialog-tree :dismiss :any))
               '((:set 2 :dismiss :any))))
    (ok (equal (un-ops (item-tree :kind :radio) (item-tree))
               '((:set 4 :kind :normal))))
    (ok (equal (un-ops (table-tree :selection-mode :single) (table-tree))
               '((:set 2 :selection-mode :none))))
    (ok (equal (un-ops (table-tree) (table-tree :selection-mode :single :selected '(0)))
               '((:set 2 :selection-mode :single) (:set 2 :selected (0)))))))

(deftest un-tail-reaches-the-backend
  (with-agent-run (ui (make-program
                       :model nil
                       :update (lambda (model message) (declare (ignore model)) message)
                       :view (lambda (model)
                               (un-win (list (if model
                                                 (button "Go" :key "b" :tooltip "Run it" :busy t)
                                                 (button "Go" :key "b"))
                                             (heading "T" :tooltip "Top" :key "h"))))))
    (ok (equal "Top" (snap-prop ui '("w" "h") :tooltip)) "a :create carries the tail")
    (send-step ui t)
    (ok (equal "Run it" (snap-prop ui '("w" "b") :tooltip)))
    (ok (eq t (snap-prop ui '("w" "b") :busy)))
    (send-step ui nil)
    (ok (null (snap-prop ui '("w" "b") :tooltip)))
    (ok (null (snap-prop ui '("w" "b") :busy)))))

(deftest un-tooltip
  (ok (equal "Section" (node-name (separator :tooltip "Section")))
      "the last fallback of the name")
  (ok (equal "Go" (node-name (button "Go" :tooltip "Run it"))))
  (ok (equal "Start" (node-name (button "Go" :tooltip "Run it" :a11y '(:label "Start")))))
  (ok (null (node-name (separator))))
  (with-agent-run (ui (un-fixed (lambda () (list (separator :tooltip "Section" :key "s")))))
    (ok (equal "Section" (getf (un-node ui "w" "s") :name)))
    (ok (equal (ui-find :run ui :name "Section") '(("w" "s"))))))

(deftest un-busy
  (with-agent-run (ui (make-program
                       :model t
                       :update (lambda (model message) (declare (ignore model)) (eq message :busy))
                       :view (lambda (model)
                               (un-win (list (button "Save" :on-click :idle :busy model
                                                            :key "b"))))))
    (let ((h (ui-handle ui '("w" "b"))))
      (ok (has-fact-p ui (list :busy h)) "the standing fact")
      (ok (equal (ui-facts ui :busy) (list (list :busy h))))
      (ok (eq t (getf (un-node ui "w" "b") :busy)))
      (ok (un-flag-p "busy" ui "w" "b"))
      (ok (equal '(:click) (un-actions (un-node ui "w" "b"))) "a busy node keeps its actions")
      (ui-act '("w" "b") :click :run ui)
      (ok (not (has-fact-p ui (list :busy h))) "the fact goes with the prop")
      (ok (null (getf (un-node ui "w" "b") :busy)))
      (ok (not (un-flag-p "busy" ui "w" "b")))
      (send-step ui :busy)
      (ok (has-fact-p ui (list :busy h))))))

(deftest un-busy-refused-by-a-program-rule
  (let ((run (make-headless-ui
              (un-fixed (lambda ()
                          (list (button "Save" :on-click :save :busy t :key "b")
                                (button "Other" :on-click :other :key "o"))))
              :event-rules (append (ui-event-rules)
                                   (list '(stack-logic:rule (:refused ?e 30 :busy)
                                           :- (:event ?e ?v ?h ?n ?c) (:busy ?h)))))))
    (unwind-protect
         (let ((view (ui-attach-view run :id :phone)))
           (declare (ignorable view))
           (ok (plist-same-p (first (ui-deliver run :phone
                                                (list (uev 1 (ui-handle run '("w" "b")) :click))))
                             '(:id 1 :status :refused :reason :busy)))
           (ok (plist-same-p (first (ui-deliver run :phone
                                                (list (uev 2 (ui-handle run '("w" "o")) :click))))
                             '(:id 2 :status :applied))))
      (ui-stop run))))

(deftest un-tail-checks
  (ok (eq :tooltip (construction-reason (lambda () (button "Go" :tooltip 5)))))
  (ok (eq :tooltip (construction-reason (lambda () (heading "T" :tooltip :tip)))))
  (ok (eq :context-menu (construction-reason (lambda () (button "Go" :context-menu #'car)))))
  (ok (eq :drag (construction-reason (lambda () (button "Go" :drag #'car)))))
  (ok (eq :handler (construction-reason (lambda () (button "Go" :on-drop #'car)))))
  (ok (eq :handler (construction-reason (lambda () (heading "T" :on-drop #'car)))))
  (ok (eq :dismiss (construction-reason (lambda () (dialog nil :dismiss :sometimes)))))
  (ok (eq :dismiss (construction-reason (lambda () (popover nil :dismiss t)))))
  (ok (eq :kind (construction-reason (lambda () (menu-item "Bold" :kind :toggle)))))
  (ok (eq :selection-mode (construction-reason (lambda () (un-table :selection-mode :many)))))
  (ok (eq :selected (construction-reason (lambda () (un-table :selection-mode :single
                                                                 :selected 1)))))
  (ok (eq :handler (construction-reason (lambda () (menu "Edit" nil :on-open #'car)))))
  (ok (eq :no-error (construction-reason
                     (lambda () (button "Go" :tooltip "Tip" :context-menu "m" :busy t
                                             :drag '(:card 1) :on-drop '(:dropped 1)))))))
