(in-package #:ui-protocol/tests)

;;; Node classes of a program's own, made with MAKE-INSTANCE (0.26.0,
;;; ui-protocol#113): the extension props arrive as from a constructor.

(defclass nc-tile (stack) ())
(defclass nc-drop-tile (stack) () (:default-initargs :on-drop '(:put)))
(defclass nc-field (text-input) ())
(defclass nc-check (checkbox) ())
(defclass nc-combo (combobox) ())
(defclass nc-dialog (dialog) ())
(defclass nc-popover (popover) ())
(defclass nc-item (menu-item) ())
(defclass nc-menu (menu) ())
(defclass nc-table (table) ())
(defclass nc-list (listbox) ())
(defclass nc-tray (tray) ())
(defclass nc-window (window) ())
(defclass nc-alert (alert) ())

(defun nc-prop (node prop)
  (cdr (assoc prop (node-props node))))

(defun nc-same-p (class constructor-node &rest initargs)
  "Does an instance of CLASS made of INITARGS have the props of CONSTRUCTOR-NODE?"
  (equal (node-props (apply #'make-instance class initargs)) (node-props constructor-node)))

(deftest node-class-props-of-every-node
  (ok (nc-same-p 'nc-tile
                 (stack '() :key "t" :on-drop '(:put) :drag '(:card 1) :tooltip "Tip" :busy t
                            :context-menu "m" :a11y '(:secret t) :enabled nil)
                 :key "t" :on-drop '(:put) :drag '(:card 1) :tooltip "Tip" :busy t
                 :context-menu "m" :a11y '(:secret t) :enabled nil :children '()))
  (ok (nc-same-p 'nc-tile (stack '()) :children '() :on-drop nil :busy nil) "no tail at the defaults")
  (ok (nc-same-p 'nc-drop-tile (stack '() :on-drop '(:put)) :children '()) "default initargs")
  (ok (nc-same-p 'nc-drop-tile (stack '() :on-drop '(:other)) :children '() :on-drop '(:other))
      "an argument wins over a default one")
  (ok (null (un-ext (make-instance 'nc-drop-tile :children '() :on-drop nil))))
  (ok (nc-same-p 'stack (stack '() :on-drop '(:put)) :children '() :on-drop '(:put))
      "a class of ui-protocol too"))

(deftest node-class-props-of-some-nodes
  (ok (nc-same-p 'nc-field (text-input "n" :read-only t :description "Help" :value "v")
                 :name "n" :read-only t :description "Help" :value "v"))
  (ok (nc-same-p 'nc-check (checkbox "n" :read-only t :checked t)
                 :name "n" :read-only t :checked t :value "on"))
  (ok (nc-same-p 'nc-dialog (dialog '() :dismiss :none) :dismiss :none))
  (ok (null (un-ext (make-instance 'nc-dialog :dismiss :request))))
  (ok (nc-same-p 'nc-popover (popover '() :dismiss :none) :dismiss :none))
  (ok (null (un-ext (make-instance 'nc-popover :dismiss :any))))
  (ok (nc-same-p 'nc-item (menu-item "Bold" :kind :check :checked t)
                 :label "Bold" :kind :check :checked t))
  (ok (nc-same-p 'nc-menu (menu "File" '() :on-open '(:fill)) :label "File" :on-open '(:fill)))
  (ok (equal '((:selection-mode . :single) (:selected 1) (:on-select . :sel))
             (un-ext (make-instance 'nc-table :rows '() :columns '() :selection-mode :single
                                              :selected '(1) :on-select :sel)))))

(deftest node-class-common-props-stay-where-they-are
  (ok (equal '((:busy . t))
             (un-ext (make-instance 'nc-list :children '() :selection-mode :multiple
                                             :selected '("a") :on-select :sel :busy t)))
      "a listbox's selection is no extension prop")
  (ok (null (un-ext (make-instance 'nc-tray :tooltip "Tip"))))
  (ok (equal "Tip" (nc-prop (make-instance 'nc-tray :tooltip "Tip") :tooltip)))
  (ok (null (un-ext (make-instance 'nc-window :title "W" :width 10 :on-drop '(:put)))))
  (ok (null (un-ext (make-instance 'nc-alert :text "T" :kind :error))))
  (ok (equal '((:read-only . t) (:description . "d"))
             (un-ext (make-instance 'nc-combo :children '() :name "n" :read-only t :description "d")))))

(deftest node-class-of-a-bad-value
  (flet ((reason (&rest arguments)
           (handler-case (progn (apply #'make-instance arguments) nil)
             (ui-tree-error (c) (ui-error-reason c)))))
    (ok (eq :handler (reason 'nc-tile :on-drop #'car)))
    (ok (eq :tooltip (reason 'nc-tile :tooltip 3)))
    (ok (eq :dismiss (reason 'nc-dialog :dismiss :never)))
    (ok (eq :a11y (reason 'nc-tile :a11y '(:secrt t))) "a misspelt secrecy is no silence")))

(deftest node-class-of-a-secret-field
  (ok (equal '(:secret t) (nc-prop (make-instance 'nc-field :name "n" :value "hunter2" :secret t) :a11y))
      "canvas's :secret is the node's secrecy")
  (ok (equal '(:secret t :label "PIN")
             (nc-prop (make-instance 'nc-field :name "n" :secret t :a11y '(:label "PIN")) :a11y))))

(deftest node-class-takes-a-drop
  (ok (equal '(:put) (node-handler (make-instance 'nc-tile :on-drop '(:put) :children '()) :drop))))
