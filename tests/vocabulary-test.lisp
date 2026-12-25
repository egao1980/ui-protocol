(in-package #:ui-protocol/tests)

;;; Slice UN (0.8.0), contract tests: the wider vocabulary. Brief: cl-stack
;;; docs/capabilities/ui.md, "UN contract"; the readings: .team-solve/task.md.
;;; Exports only. The helpers named un-... serve every UN suite.

;;; ---- helpers ----

(defun un-win (children &rest keys)
  "A window with the key \"w\" and the title \"W\"."
  (apply #'window children :key "w" :title "W" keys))

(defun un-fixed (thunk)
  "A program whose view is UN-WIN of the children THUNK returns; its model is
the list of the messages it got, oldest first."
  (fixed-view (lambda (model) (declare (ignore model)) (un-win (funcall thunk)))))

(defun un-node (run &rest path)
  "The agent node at PATH, without its children."
  (ui-tree :run run :root path :depth 0))

(defun un-line (run &rest path)
  "The text line of the agent node at PATH."
  (string-right-trim '(#\Newline) (ui-tree-text (apply #'un-node run path))))

(defun un-flags (line)
  "The flags of a text LINE: the strings between its last parentheses."
  (let ((open (position #\( line :from-end t))
        (close (position #\) line :from-end t)))
    (when (and open close (< open close) (= close (1- (length line))))
      (loop with flags = (subseq line (1+ open) close)
            for start = 0 then (+ end 2)
            for end = (search ", " flags :start2 start)
            collect (subseq flags start end)
            while end))))

(defun un-flag-p (flag run &rest path)
  (and (member flag (un-flags (apply #'un-line run path)) :test #'string=) t))

(defun un-actions (agent-node)
  "The actions of AGENT-NODE but :focus (which controls take it: not pinned)."
  (remove :focus (getf agent-node :actions)))

(defun un-ext (node)
  "The extension props of NODE: what follows the common tail."
  (rest (member :a11y (node-props node) :key #'car)))

(defun un-ops (old new)
  "The ops that take the tree OLD to the tree NEW."
  (op-heads (reconcile (mirror-of old) new)))

(defun un-reason (thunk)
  "The reason of the UI-NOT-ACTIONABLE THUNK signals, or NIL."
  (first (refusal-facts (refusal thunk))))

(defun un-rejected-p (thunk)
  "Does THUNK signal a UI-TREE-ERROR or a canvas error (a constructor check)?"
  (handler-case (progn (funcall thunk) nil)
    (ui-tree-error () t)
    (canvas:canvas-error () t)))

(defun un-tail (&rest extension)
  "The common tail at its defaults, then the alist EXTENSION."
  (append (list (cons :enabled t) (cons :visible t) (list :a11y)) extension))

;;; ---- props, in order ----

(deftest un-leaf-props
  (ok (equal (node-props (heading "Title"))
             (list* '(:text . "Title") '(:level . 2) (un-tail))))
  (ok (equal (node-props (heading "Title" :level 4))
             (list* '(:text . "Title") '(:level . 4) (un-tail))))
  (ok (equal (node-props (separator))
             (list* '(:orientation . :horizontal) (un-tail))))
  (ok (equal (node-props (progress :value 1 :max 4 :label "Load"))
             (list* '(:value . 1) '(:max . 4) '(:label . "Load") (un-tail))))
  (ok (equal (node-props (progress))
             (list* '(:value) '(:max . 1) '(:label) (un-tail)))
      "no value: indeterminate")
  (ok (equal (node-props (image "logo.png" :alt "Logo" :width 32 :height 16))
             (list* '(:source . "logo.png") '(:alt . "Logo") '(:width . 32) '(:height . 16)
                    (un-tail))))
  (ok (equal (node-props (icon "save" :label "Save"))
             (list* '(:name . "save") '(:label . "Save") (un-tail))))
  (ok (equal (node-props (link "Docs" :href "https://example.org/docs" :on-click :docs))
             (list* '(:label . "Docs") '(:href . "https://example.org/docs")
                    '(:on-click . :docs) (un-tail))))
  (ok (equal (node-props (link "Docs"))
             (list* '(:label . "Docs") '(:href) '(:on-click) (un-tail)))
      "a link needs no href"))

(deftest un-container-props
  (let ((kids (list (text "a" :key "a") (text "b" :key "b"))))
    (ok (equal (node-props (item-list kids))
               (list* '(:ordered) (un-tail))))
    (ok (equal (node-props (item-list kids :ordered t))
               (list* '(:ordered . t) (un-tail))))
    (ok (equal (node-props (toolbar kids :label "Edit"))
               (list* '(:label . "Edit") '(:orientation . :horizontal) (un-tail))))
    (ok (equal (node-props (status-bar kids)) (un-tail)))
    (ok (equal (node-props (scroll kids :label "Log"))
               (list* '(:direction . :vertical) '(:label . "Log") (un-tail))))
    (ok (equal (node-props (split kids :position 30 :on-change :moved))
               (list* '(:direction . :horizontal) '(:position . 30) '(:on-change . :moved)
                      (un-tail))))
    (ok (equal (mapcar #'node-key (node-children (item-list kids))) '("a" "b"))
        "the items of an item-list are its children")
    (ok (equal (mapcar #'node-key (node-children (split kids))) '("a" "b")))))

(deftest un-input-props
  (ok (equal (node-props (slider "vol" :label "Volume" :value 3 :min 0 :max 10 :step 1
                                       :on-change :vol))
             (list* '(:name . "vol") '(:label . "Volume") '(:value . 3) '(:min . 0) '(:max . 10)
                    '(:step . 1) '(:required) '(:error) '(:on-change . :vol) (un-tail))))
  (ok (equal (node-props (switch "dark" :label "Dark" :checked t :on-change :dark))
             (list* '(:name . "dark") '(:label . "Dark") '(:checked . t) '(:value . "on")
                    '(:error) '(:on-change . :dark) (un-tail)))
      "a switch has the props of a checkbox")
  (ok (equal (node-props (radio-group "size" '(("s" . "Small") ("l" . "Large"))
                                      :legend "Size" :value "s" :on-change :size))
             (list* '(:name . "size") '(:options ("s" . "Small") ("l" . "Large"))
                    '(:legend . "Size") '(:value . "s") '(:required) '(:error)
                    '(:on-change . :size) (un-tail)))))

(deftest un-constructor-checks
  (ok (un-rejected-p (lambda () (heading "T" :level 7))))
  (ok (un-rejected-p (lambda () (progress :value 3 :max 2))))
  (ok (un-rejected-p (lambda () (link "Docs" :href "javascript:alert(1)")))
      "the canvas rules for a target string")
  (ok (un-rejected-p (lambda () (split (list (text "a"))))) "a split has two panes")
  (ok (un-rejected-p (lambda () (split (list (text "a") (text "b")) :position 0)))
      "a position is 1 to 99")
  (ok (un-rejected-p (lambda () (split (list (text "a") (text "b")) :position 100))))
  (ok (un-rejected-p (lambda () (slider "v" :min 5 :max 1))))
  (ok (eq :handler (construction-reason (lambda () (link "Docs" :on-click #'car)))))
  (ok (eq :handler (construction-reason (lambda () (slider "v" :on-change #'car)))))
  (ok (eq :handler (construction-reason
                    (lambda () (split (list (text "a") (text "b")) :on-change #'car)))))
  (ok (eq :no-error (construction-reason (lambda () (link "Docs" :href "/docs")))))
  (ok (eq :no-error (construction-reason (lambda () (image "logo.png"))))
      "an image with no alt is built: the lint reports it"))

;;; ---- agent access ----

(defun un-vocabulary-children ()
  (list (heading "Title" :level 1 :key "h")
        (separator :key "sep")
        (progress :value 1 :max 4 :label "Load" :key "p")
        (progress :label "Wait" :key "p2")
        (image "logo.png" :alt "Logo" :key "img")
        (icon "save" :label "Save" :key "ico")
        (icon "dot" :key "deco")
        (link "Docs" :href "https://example.org/docs" :on-click :docs :key "l")
        (link "Plain" :href "/plain" :key "l2")
        (item-list (list (text "one" :key "1")) :key "il")
        (toolbar (list (button "Cut" :on-click :cut :key "cut")) :label "Edit" :key "tb")
        (status-bar (list (text "Ready" :key "r")) :key "sb")
        (scroll (list (text "line" :key "t")) :label "Log" :key "sc")
        (split (list (text "left" :key "a") (text "right" :key "b"))
               :position 30 :on-change :moved :key "sp")
        (slider "vol" :label "Volume" :value 3 :min 0 :max 10 :step 1 :on-change :vol :key "s")
        (switch "dark" :label "Dark" :on-change :dark :key "sw")
        (radio-group "size" '(("s" . "Small") ("l" . "Large"))
                     :legend "Size" :value "s" :on-change :size :key "rg")))

(deftest un-roles-and-names
  (with-agent-run (ui (un-fixed #'un-vocabulary-children))
    (loop for (key role name) in '(("h" :heading "Title") ("sep" :separator nil)
                                   ("p" :progressbar "Load") ("img" :image "Logo")
                                   ("ico" :image "Save") ("l" :link "Docs") ("il" :list nil)
                                   ("tb" :toolbar "Edit") ("sb" :status nil)
                                   ("sc" :group "Log") ("sp" :group nil)
                                   ("s" :slider "Volume") ("sw" :switch "Dark")
                                   ("rg" :radiogroup "Size"))
          for node = (un-node ui "w" key)
          do (ok (eq role (getf node :role)) (format nil "role of ~A" key))
             (ok (equal name (getf node :name)) (format nil "name of ~A" key)))
    (ok (equal (ui-find :run ui :role :slider) '(("w" "s"))))
    (ok (equal (ui-find :run ui :class 'link) '(("w" "l") ("w" "l2"))))
    (ok (equal (ui-find :run ui :role :image) '(("w" "img") ("w" "ico")))
        "an icon with no label is hidden from agents")
    (ok (eq :hidden (un-reason (lambda () (ui-tree :run ui :root '("w" "deco"))))))))

(deftest un-agent-state
  (with-agent-run (ui (un-fixed #'un-vocabulary-children))
    (flet ((state (key &rest keys)
             (let ((node (un-node ui "w" key)))
               (loop for k in keys collect (getf node k :absent)))))
      (ok (equal (state "h" :level) '(1)))
      (ok (equal (state "p" :value :max) '(1 4)))
      (ok (equal (state "p2" :value :max) '(:absent 1)) "no :value: indeterminate")
      (ok (equal (state "l" :href) '("https://example.org/docs")))
      (ok (equal (state "sp" :position) '(30)))
      (ok (equal (state "s" :value :min :max :step) '(3 0 10 1)))
      (ok (equal (state "sw" :checked) '(:absent)) "off, as an unchecked checkbox")
      (ok (equal (state "rg" :value :options) '("s" (("s" . "Small") ("l" . "Large"))))))))

(deftest un-agent-actions
  (with-agent-run (ui (un-fixed #'un-vocabulary-children))
    (loop for (key actions) in '(("h" nil) ("sep" nil) ("p" nil) ("img" nil) ("ico" nil)
                                 ("l" (:click)) ("l2" nil) ("il" nil) ("tb" nil) ("sb" nil)
                                 ("sc" nil) ("sp" (:change)) ("s" (:change))
                                 ("sw" (:change)) ("rg" (:change)))
          do (ok (equal actions (un-actions (un-node ui "w" key)))
                 (format nil "actions of ~A" key)))))

(deftest un-leaf-text
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (heading "Title" :level 1 :key "h")
                                        (progress :value 1 :max 4 :label "Load" :key "p")
                                        (link "Docs" :href "/docs" :on-click :docs :key "l")
                                        (slider "vol" :label "Volume" :value 3 :on-change :vol
                                                      :key "s")
                                        (switch "dark" :label "Dark" :key "sw")
                                        (toolbar (list (button "Cut" :key "cut"))
                                                 :label "Edit" :key "tb")))))
    (ok (equal (ui-tree-text (ui-tree :run ui))
               (format nil "window \"W\" [w]~@
                            ~2Theading \"Title\" [w h]~@
                            ~2Tprogressbar \"Load\" [w p] = 1~@
                            ~2Tlink \"Docs\" [w l]~@
                            ~2Tslider \"Volume\" [w s] = 3~@
                            ~2Tswitch \"Dark\" [w sw]~@
                            ~2Ttoolbar \"Edit\" [w tb]~@
                            ~4Tbutton \"Cut\" [w tb cut]~%")))))

;;; ---- events ----

(deftest un-fire-and-message
  (with-agent-run (ui (un-fixed #'un-vocabulary-children))
    (ui-fire ui '("w" "l") :click)
    (ui-fire ui '("w" "s") :change 7)
    (ui-fire ui '("w" "sw") :change t)
    (ui-fire ui '("w" "rg") :change "l")
    (ui-fire ui '("w" "sp") :change 55)
    ;; before the batch: what the control took, and the echo
    (ok (eql 7 (snap-prop ui '("w" "s") :value)) "the native state follows")
    (ok (eq t (snap-prop ui '("w" "sw") :checked)))
    (ok (equal "l" (snap-prop ui '("w" "rg") :value)))
    (ok (eql 55 (snap-prop ui '("w" "sp") :position)))
    (ok (eql 7 (getf (un-node ui "w" "s") :value)) "a reported prop: the echo")
    (ok (eq t (getf (un-node ui "w" "sw") :checked)))
    (ok (equal "l" (getf (un-node ui "w" "rg") :value)))
    (ok (eql 55 (getf (un-node ui "w" "sp") :position)))
    (ui-step ui)
    (ok (equal (ui-model ui) '(:docs (:vol 7) (:dark t) (:size "l") (:moved 55))))
    (ok (eql 3 (snap-prop ui '("w" "s") :value))
        "controlled: the view said 3 again, so the control is set back")
    (ok (null (ui-fire ui '("w" "l2") :click)) "no handler: nothing is sent")))

(deftest un-act-on-new-controls
  (with-agent-run (ui (un-fixed #'un-vocabulary-children))
    (ui-act '("w" "l") :click :run ui)
    (ui-act '("w" "s") :change :value 9 :run ui)
    (ui-act '("w" "sw") :change :value t :run ui)
    (ui-act '("w" "rg") :change :value "l" :run ui)
    (ui-act '("w" "sp") :change :value 40 :run ui)
    (ok (equal (ui-model ui) '(:docs (:vol 9) (:dark t) (:size "l") (:moved 40))))
    (ok (eq :no-handler (un-reason (lambda () (ui-act '("w" "l2") :click :run ui)))))
    (ok (eq :no-handler (un-reason (lambda () (ui-act '("w" "h") :click :run ui)))))))

(deftest un-headless-supports-the-vocabulary
  (let ((backend (make-instance 'headless-backend)))
    (dolist (class '(heading separator progress image icon link item-list toolbar status-bar
                     scroll split slider switch radio-group popover option listbox tree
                     tree-item combobox))
      (ok (backend-supports-p backend class) (format nil "~(~A~)" class))
      (ok (find-class class nil) (format nil "the class ~(~A~)" class)))))

;;; ---- accessibility ----

(deftest un-lint
  (ok (equal (a11y-violations (un-win (list (image "logo.png" :key "i"))))
             '((:kind :unnamed-image :key-path ("w" "i")))))
  (ok (null (a11y-violations (un-win (list (image "logo.png" :alt "Logo" :key "i"))))))
  (ok (null (a11y-violations
             (un-win (list (image "logo.png" :a11y '(:label "Logo") :key "i"))))))
  (ok (null (a11y-violations (un-win (list (icon "dot" :key "i")))))
      "an icon with no label is decoration")
  (ok (equal (a11y-violations (un-win (list (slider "v" :key "s"))))
             '((:kind :unnamed :key-path ("w" "s"))))
      "a new input needs a name, as the inputs of 0.1.0 do")
  (ok (null (a11y-violations (un-win (un-vocabulary-children))))))

;;; ---- field states (O7) ----

(deftest un-checkbox-mixed
  (ok (equal (node-props (checkbox "all" :label "All" :checked :mixed))
             (props 'checkbox :name "all" :label "All" :checked :mixed)))
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (checkbox "all" :label "All" :checked :mixed
                                                        :on-change :all :key "c")))))
    (ok (eq :mixed (getf (un-node ui "w" "c") :checked)))
    (ok (equal (un-flags (un-line ui "w" "c")) '("mixed")) "mixed, in place of checked")
    (ui-fire ui '("w" "c") :change t)
    (ok (equal (un-flags (un-line ui "w" "c")) '("checked")) "the echo of the click")
    (ui-step ui)
    (ok (equal (ui-model ui) '((:all t))) "the payload stays a boolean")))

(deftest un-error-as-a-string
  (ok (equal (node-props (text-input "n" :label "Name" :error "Too short"))
             (props 'text-input :name "n" :label "Name" :error "Too short")))
  (ok (equal "Out of range"
             (cdr (assoc :error (node-props (slider "v" :label "V" :error "Out of range"))))))
  (ok (equal "Pick one"
             (cdr (assoc :error (node-props (radio-group "r" '(("a" . "A")) :legend "R"
                                                                 :error "Pick one"))))))
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (text-input "n" :label "Name" :error "Too short"
                                                        :key "n")
                                        (switch "d" :label "Dark" :error "Not allowed"
                                                    :key "sw")))))
    (ok (equal "Too short" (getf (un-node ui "w" "n") :error)))
    (ok (un-flag-p "invalid" ui "w" "n") "a node is invalid when it has an error")
    (ok (equal "Not allowed" (getf (un-node ui "w" "sw") :error)))
    (ok (un-flag-p "invalid" ui "w" "sw"))))

(deftest un-read-only-and-description
  (ok (equal (node-props (text-input "n" :label "Name" :read-only t :description "As on the card"))
             (append (props 'text-input :name "n" :label "Name")
                     '((:read-only . t) (:description . "As on the card"))))
      "extension props of an input of 0.1.0, in this order")
  (ok (equal (un-ext (slider "v" :label "V" :description "0 to 10" :read-only t))
             '((:read-only . t) (:description . "0 to 10")))
      "and of a new input")
  (ok (equal (un-ext (checkbox "c" :label "C" :description "Help"))
             '((:description . "Help"))))
  (ok (null (un-ext (text-input "n" :label "Name"))))
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (text-input "n" :label "Name" :read-only t
                                                        :description "As on the card"
                                                        :on-change :name :key "n")))))
    (let ((node (un-node ui "w" "n")))
      (ok (eq t (getf node :read-only)))
      (ok (equal "As on the card" (getf node :description))))
    (ok (un-flag-p "read-only" ui "w" "n"))))

;;; ---- 0.7.0 is unchanged ----

(deftest un-old-trees-unchanged
  (ok (equal (node-props (button "Go" :on-click :go))
             '((:label . "Go") (:on-click . :go) (:enabled . t) (:visible . t) (:a11y))))
  (ok (equal (node-props (details "More" nil :open t))
             '((:summary . "More") (:open . t) (:on-toggle) (:enabled . t) (:visible . t)
               (:a11y))))
  (ok (equal (node-props (menu-item "Copy" :on-click :copy))
             (props 'menu-item :label "Copy" :on-click :copy)))
  (ok (equal (node-props (dialog nil :title "Sure?"))
             (props 'dialog :title "Sure?")))
  (ok (equal (op-heads (reconcile nil (window (list (button "Go" :key "b")) :key "w")))
             '((:create 1 window) (:create 2 button) (:insert 1 2 0) (:insert 0 1 0))))
  (ok (equal (un-ops (window (list (button "Go" :key "b")) :key "w")
                     (window (list (button "Stop" :key "b" :enabled nil)) :key "w"))
             '((:set 2 :label "Stop") (:set 2 :enabled nil))))
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (button "Go" :on-click :go :key "b")
                                        (checkbox "c" :label "Check" :checked t :key "c")
                                        (details "More" (list (text "x" :key "x"))
                                                 :open t :on-toggle :more :key "d")))))
    (ok (equal (ui-tree-text (ui-tree :run ui))
               (format nil "window \"W\" [w]~@
                            ~2Tbutton \"Go\" [w b]~@
                            ~2Tcheckbox \"Check\" [w c] (checked)~@
                            ~2Tgroup \"More\" [w d] (open)~@
                            ~4Ttext \"x\" [w d x]~%")))
    (ok (equal (un-node ui "w" "b")
               '(:role :button :name "Go" :class button :path ("w" "b") :actions (:click :focus))))
    (dolist (relation '(:selection-mode :owned :busy :drag))
      (ok (null (ui-facts ui relation)) (format nil "no ~(~A~) fact" relation)))))
