(in-package #:ui-protocol/tests)

;;; Slice UN (0.8.0), contract tests: anchored nodes. Brief: "UN contract",
;;; "Anchored (O4, O5)": popover, :dismiss, :context-menu, a menu's :on-open,
;;; the :menu action, radio and check menu items.

(deftest un-popover-props
  (let ((kids (list (text "hi" :key "t"))))
    (ok (equal (node-props (popover kids :anchor "b" :on-close :closed))
               (list* '(:anchor . "b") '(:on-close . :closed) (un-tail))))
    (ok (equal (node-props (popover kids))
               (list* '(:anchor) '(:on-close) (un-tail))))
    (ok (equal (un-ext (popover kids :dismiss :none)) '((:dismiss . :none))))
    (ok (equal (mapcar #'node-key (node-children (popover kids))) '("t")))
    (ok (eq :handler (construction-reason (lambda () (popover nil :on-close #'car)))))))

(defun un-anchored-children ()
  (list (button "B" :on-click :b :key "b")
        (stack (list (button "Inner" :key "i")
                     (popover (list (text "deep" :key "t")) :anchor "i" :on-close :deep
                                                              :key "deep"))
               :key "st")
        (popover (list (text "hi" :key "t")) :anchor "b" :on-close :closed :key "pop")
        (popover (list (text "stuck" :key "t")) :anchor "nobody" :on-close :stuck
                                                 :dismiss :none :key "none")
        (popover (list (text "bare" :key "t")) :key "bare")))

(deftest un-popover-in-the-tree
  (with-agent-run (ui (un-fixed #'un-anchored-children))
    (let ((node (ui-tree :run ui :root '("w" "pop"))))
      (ok (eq :dialog (getf node :role)))
      (ok (eq 'popover (getf node :class)))
      (ok (equal "b" (getf node :anchor)))
      (ok (eq :absent (getf node :modal :absent)) "not modal")
      (ok (equal '(:close) (un-actions node)))
      (ok (equal '(("w" "pop" "t")) (mapcar (lambda (c) (getf c :path)) (getf node :children)))))
    (ok (eq 'popover (getf (un-node ui "w" "st" "deep") :class))
        "a popover goes anywhere a container goes")
    (ok (equal "nobody" (getf (un-node ui "w" "none") :anchor))
        "an anchor that names no sibling is no error")
    (ok (eq :absent (getf (un-node ui "w" "bare") :anchor :absent)))
    (ok (equal "b" (snap-prop ui '("w" "pop") :anchor)) "a prop the backend records")
    (ok (equal (ui-find :run ui :class 'popover)
               '(("w" "st" "deep") ("w" "pop") ("w" "none") ("w" "bare"))))))

(deftest un-dismiss-and-the-close-action
  (with-agent-run (ui (un-fixed
                       (lambda ()
                         (append (un-anchored-children)
                                 (list (dialog (list (text "d" :key "t")) :title "Locked"
                                               :on-close :locked :dismiss :none :key "d0")
                                       (dialog (list (text "d" :key "t")) :title "Ask"
                                               :on-close :asked :key "d1")
                                       (dialog (list (text "d" :key "t")) :title "Any"
                                               :on-close :any :dismiss :any :key "d2"))))))
    (ok (equal '(:close) (un-actions (un-node ui "w" "pop"))))
    (ok (null (un-actions (un-node ui "w" "none")))
        ":dismiss :none: the action :close is not offered")
    (ok (null (un-actions (un-node ui "w" "bare"))) "no handler, no action")
    (ok (null (un-actions (un-node ui "w" "d0"))))
    (ok (equal '(:close) (un-actions (un-node ui "w" "d1"))))
    (ok (equal '(:close) (un-actions (un-node ui "w" "d2"))))
    (ok (eq :no-handler (un-reason (lambda () (ui-act '("w" "none") :close :run ui)))))
    (ok (eq :no-handler (un-reason (lambda () (ui-act '("w" "d0") :close :run ui)))))
    (ui-act '("w" "pop") :close :run ui)
    (ui-act '("w" "d2") :close :run ui)
    (fire-step ui '("w" "st" "deep") :close)
    (ok (equal (ui-model ui) '(:closed :any :deep))
        "every dismissal is a request: the program removes the node")
    (ok (ui-handle ui '("w" "pop")) "still mounted")
    (ok (eq :none (snap-prop ui '("w" "d0") :dismiss)))))

;;; ---- context menus ----

(defun un-menu-children (&key (on-open :opened))
  (list (button "Row 1" :on-click :one :context-menu "ctx" :key "r1")
        (button "Row 2" :context-menu "ctx" :key "r2")
        (button "Lost" :context-menu "nope" :key "lost")
        (button "Plain" :key "plain")
        (menu "Row" (list (menu-item "Copy" :on-click :copy :key "copy")
                          (menu-item "Delete" :on-click :delete :key "del"))
              :on-open on-open :key "ctx")))

(deftest un-context-menu-mounts
  (with-agent-run (ui (un-fixed #'un-menu-children))
    (ok (eq 'menu (getf (un-node ui "w" "ctx") :class))
        "a menu may be a direct child of a window")
    (ok (eq :menu (getf (un-node ui "w" "ctx") :role)))
    (ok (equal "ctx" (snap-prop ui '("w" "r1") :context-menu)))
    (ok (equal '(:click) (un-actions (un-node ui "w" "ctx" "copy"))))
    (ok (equal (un-ext (button "Row" :context-menu "ctx")) '((:context-menu . "ctx"))))
    (ok (equal (un-ext (button "Row" :context-menu 'row-menu)) '((:context-menu . row-menu)))
        "any key")))

(deftest un-menu-action
  (with-agent-run (ui (un-fixed #'un-menu-children))
    (ok (equal '(:click :menu) (un-actions (un-node ui "w" "r1")))
        ":menu, in the fixed order")
    (ok (equal '(:menu) (un-actions (un-node ui "w" "r2"))) "one menu serves many nodes")
    (ok (null (un-actions (un-node ui "w" "lost"))) "no such menu: no action")
    (ok (null (un-actions (un-node ui "w" "plain"))))
    (ok (eq :no-handler (un-reason (lambda () (ui-act '("w" "lost") :menu :run ui)))))
    (ok (eq :no-handler (un-reason (lambda () (ui-act '("w" "plain") :menu :run ui)))))
    (ui-act '("w" "r2") :menu :run ui)
    (ok (equal (ui-model ui) '((:opened ("w" "r2"))))
        "the menu's :on-open, with the key path of the node")
    (ui-act '("w" "ctx" "copy") :click :run ui)
    (ok (equal (ui-model ui) '((:opened ("w" "r2")) :copy))
        "the agent then clicks the menu's items; their payload stays empty")))

(deftest un-menu-action-without-on-open
  (with-agent-run (ui (un-fixed (lambda () (un-menu-children :on-open nil))))
    (ok (equal '(:menu) (un-actions (un-node ui "w" "r2"))))
    (ui-act '("w" "r2") :menu :run ui)
    (ok (null (ui-model ui)) "nothing to send: the action returns")))

(deftest un-menu-open-event
  (with-agent-run (ui (un-fixed #'un-menu-children))
    (fire-step ui '("w" "ctx") :open '("w" "r1"))
    (ok (equal (ui-model ui) '((:opened ("w" "r1")))))
    (ok (eq :opened (node-handler (menu "Row" nil :on-open :opened) :open)))
    (ok (null (node-handler (menu "Row" nil) :open)))))

(deftest un-context-menu-lint
  (ok (equal (a11y-violations (un-win (un-menu-children)))
             '((:kind :context-menu :key-path ("w" "lost"))))
      "a :context-menu that names no menu of the window")
  (ok (null (a11y-violations
             (un-win (list (button "Row" :context-menu "ctx" :key "r")
                           (stack (list (button "Deep" :context-menu "ctx" :key "d")) :key "s")
                           (menu "Row" (list (menu-item "Copy" :key "copy")) :key "ctx")))))
      "a node anywhere under the window may name the window's menu"))

;;; ---- radio and check items ----

(deftest un-menu-item-kinds
  (ok (equal (un-ext (menu-item "Left" :kind :radio)) '((:kind . :radio))))
  (ok (equal (un-ext (menu-item "Bold" :kind :check :checked t)) '((:kind . :check))))
  (ok (equal (node-props (menu-item "Bold" :checked t))
             (props 'menu-item :label "Bold" :checked t)))
  (ok (eq :menuitemradio (node-role (menu-item "Left" :kind :radio))))
  (ok (eq :menuitemcheckbox (node-role (menu-item "Bold" :kind :check))))
  (ok (eq :menuitem (node-role (menu-item "Bold" :checked t)))
      "an item of kind :normal keeps :menuitem, checked or not")
  (ok (eq :menuitem (node-role (menu-item "Bold"))))
  (with-agent-run (ui (un-fixed
                       (lambda ()
                         (list (menu-bar
                                (list (menu "Align"
                                            (list (menu-item "Left" :kind :radio :checked t
                                                                    :on-click :left :key "l")
                                                  (menu-item "Right" :kind :radio
                                                                     :on-click :right :key "r")
                                                  (menu-separator :key "sep")
                                                  (menu-item "Wrap" :kind :check
                                                                    :on-click :wrap :key "w"))
                                            :key "m"))
                                :key "mb")))))
    (let ((left (un-node ui "w" "mb" "m" "l"))
          (right (un-node ui "w" "mb" "m" "r")))
      (ok (eq :menuitemradio (getf left :role)))
      (ok (eq t (getf left :checked)) ":checked marks the chosen one")
      (ok (null (getf right :checked)))
      (ok (un-flag-p "checked" ui "w" "mb" "m" "l")))
    (ok (eq :menuitemcheckbox (getf (un-node ui "w" "mb" "m" "w") :role)))
    (ok (equal (ui-find :run ui :role :menuitemradio)
               '(("w" "mb" "m" "l") ("w" "mb" "m" "r"))))
    (ok (eq :radio (snap-prop ui '("w" "mb" "m" "r") :kind)))
    (ui-act '("w" "mb" "m" "r") :click :run ui)
    (ok (equal (ui-model ui) '(:right)))))
