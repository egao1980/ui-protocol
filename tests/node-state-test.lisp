(in-package #:ui-protocol/tests)

;;; Slice UN (0.8.0), contract tests: node state. Brief: "UN contract", "Node
;;; state (O7, O9, O10)" and "Across a re-parent and a restoration". A prop
;;; given as :initial-P is view-owned: its value lives in the view's
;;; restoration record, under the node's key path, with the prop as the key.

(defun un-panel (&rest keys)
  "A details \"Side\" whose :open is view-owned, starting open."
  (apply #'details "Side" (list (text "x" :key "x"))
         (append keys (list :initial-open t :key "d"))))

(defun un-panel-program (&rest keys)
  (un-fixed (lambda () (list (apply #'un-panel keys)))))

(defun un-entry (run view path)
  "The state plist VIEW's restoration record of RUN holds for PATH."
  (cdr (assoc path (ui-restoration run view) :test #'equal)))

;;; ---- :initial-P ----

(deftest un-initial-props
  (ok (equal (node-props (details "Side" nil :initial-open t))
             (append (props 'details :summary "Side") '((:initial-open . t))))
      "the tree carries only :initial-P; P keeps its default")
  (ok (equal (un-ext (details "Side" nil :initial-open nil)) '((:initial-open)))
      "given, also as NIL: view-owned, starting closed")
  (loop for (node initial prop)
          in (list (list (text-input "n" :label "N" :initial-value "x") :initial-value :value)
                   (list (checkbox "c" :label "C" :initial-checked t) :initial-checked :checked)
                   (list (slider "s" :label "S" :initial-value 3) :initial-value :value)
                   (list (switch "w" :label "W" :initial-checked t) :initial-checked :checked)
                   (list (radio-group "r" '(("a" . "A")) :legend "R" :initial-value "a")
                         :initial-value :value)
                   (list (split (list (text "a") (text "b")) :initial-position 30)
                         :initial-position :position)
                   (list (listbox nil :label "L" :initial-selected '("a"))
                         :initial-selected :selected)
                   (list (un-table :selection-mode :single :initial-selected '(0))
                         :initial-selected :selected)
                   (list (tree-item "lib" nil :total nil :initial-expanded t)
                         :initial-expanded :expanded)
                   (list (combobox "f" nil :label "F" :initial-value "a") :initial-value :value))
        do (ok (assoc initial (un-ext node)) (format nil "~(~A~) of ~(~A~)" initial (type-of node)))
           (ok (null (cdr (assoc prop (node-props node))))
               (format nil "~(~A~) of ~(~A~) keeps its default" prop (type-of node)))
           (ok (equal (list prop) (node-owned-props node))
               (format nil "node-owned-props of ~(~A~)" (type-of node))))
  (ok (null (node-owned-props (details "Side" nil :open t))) "a controlled prop")
  (ok (null (node-owned-props (heading "T")))))

(deftest un-initial-check
  (ok (eq :initial (construction-reason (lambda () (details "S" nil :open t :initial-open t)))))
  (ok (eq :initial (construction-reason
                    (lambda () (text-input "n" :value "a" :initial-value "b")))))
  (ok (eq :initial (construction-reason
                    (lambda () (checkbox "c" :checked t :initial-checked nil)))))
  (ok (eq :initial (construction-reason
                    (lambda () (listbox nil :selected '("a") :initial-selected '("b"))))))
  (ok (eq :initial (construction-reason
                    (lambda () (slider "s" :value 1 :initial-value 2)))))
  (ok (eq :initial (construction-reason
                    (lambda () (tree-item "t" nil :total nil :expanded t :initial-expanded t)))))
  (ok (eq :no-error (construction-reason (lambda () (details "S" nil :initial-open t))))))

;;; ---- what the run and an agent see ----

(deftest un-owned-fact-and-agent-tree
  (with-agent-run (ui (un-panel-program))
    (let ((h (ui-handle ui '("w" "d")))
          (node (un-node ui "w" "d")))
      (ok (has-fact-p ui (list :owned h :open)) "the standing fact")
      (ok (equal (ui-facts ui :owned) (list (list :owned h :open))))
      (ok (eq t (getf node :open)) "the state key shows the display's value: the initial")
      (ok (equal '(:open) (getf node :owned)))
      (ok (< (position :open node) (position :owned node) (position :actions node))
          ":owned comes after the state")
      (ok (equal '(:toggle) (un-actions node))
          "the action of a view-owned prop is offered without a handler")
      (ok (un-flag-p "view-owned" ui "w" "d"))
      (ok (un-flag-p "open" ui "w" "d"))
      (ok (eq t (snap-prop ui '("w" "d") :open)) "the view shows the initial value")
      (ok (null (ui-restoration ui :display)) "nothing is recorded until an event reports"))))

(deftest un-node-state
  (with-agent-run (ui (un-fixed (lambda ()
                                  (list (un-panel)
                                        (details "Plain" nil :open t :key "plain")
                                        (text-input "n" :label "N" :initial-value "x"
                                                        :key "n")))))
    (ok (equal '(:open t) (ui-node-state '("w" "d") :run ui)) "the initial, with no record")
    (ok (equal '(:value "x") (ui-node-state '("w" "n") :run ui)))
    (ok (null (ui-node-state '("w" "plain") :run ui)) "NIL for a node with none")
    (ok (eq :missing (un-reason (lambda () (ui-node-state '("w" "nope") :run ui))))
        "the reasons of a rooted ui-tree")
    (ui-report-restoration ui :display '((("w" "d") :open nil)))
    (ok (equal '(:open nil) (ui-node-state '("w" "d") :run ui))
        "the record's value: a view may report it")
    (ok (equal '(:open nil) (ui-node-state '("w" "d") :run ui :view :display)))
    (ok (null (getf (un-node ui "w" "d") :open)) "and the agent tree shows it")))

;;; ---- events on a view-owned prop ----

(deftest un-owned-event-from-the-display
  (with-agent-run (ui (un-panel-program :on-toggle :side))
    (ui-ops ui :clear t)
    (ok (equal '(:side nil) (ui-fire ui '("w" "d") :toggle nil))
        "with a handler the message is delivered as usual")
    (ok (equal '(:open nil) (un-entry ui :display '("w" "d")))
        "the run writes the display's record")
    (ok (null (snap-prop ui '("w" "d") :open)) "the native state follows")
    (ui-step ui)
    (ok (equal (ui-model ui) '((:side nil))))
    (ok (null (ui-ops ui)) "no echo to undo: the tree has no value to set back")
    (ok (null (snap-prop ui '("w" "d") :open)))
    (ok (equal '(:open nil) (ui-node-state '("w" "d") :run ui)))
    (ok (not (un-flag-p "open" ui "w" "d")))))

(deftest un-owned-event-without-a-handler
  (with-agent-run (ui (un-panel-program))
    (ok (null (ui-fire ui '("w" "d") :toggle nil)) "nothing is sent")
    (ok (equal '(:open nil) (un-entry ui :display '("w" "d"))) "and the state still changes")
    (ui-step ui)
    (ok (null (ui-model ui)))))

(deftest un-owned-event-from-an-agent
  (with-agent-run (ui (un-panel-program))
    (ok (equal '(:ops 0 :changed nil :closed nil)
               (ui-act '("w" "d") :toggle :value nil :run ui)))
    (ok (equal '(:open nil) (un-entry ui :display '("w" "d"))) "the display's record")
    (ok (null (snap-prop ui '("w" "d") :open)) "through backend-perform: the native state")
    (ok (null (getf (un-node ui "w" "d") :open)))
    (ok (null (ui-model ui)))
    (ui-act '("w" "d") :toggle :value t :run ui :commit (ui-run-commit ui) :saw :whatever)
    (ok (equal '(:open t) (un-entry ui :display '("w" "d")))
        "no target prop: no stale rule refuses it by value")))

(deftest un-owned-event-from-a-view
  (un-with-run (run (un-panel-program :on-toggle :side)
                    :stale-rules '((:if-unchanged :event :toggle)))
    (ui-attach-view run :id :phone)
    (ok (equal '(:applied nil)
               (un-deliver run :phone 1 '("w" "d") :toggle '(nil) :saw :whatever))
        "no target prop")
    (ok (equal '(:open nil) (un-entry run :phone '("w" "d"))) "the view's own record")
    (ok (null (un-entry run :display '("w" "d"))) "owed to nobody else")
    (ok (equal '(:open nil) (ui-node-state '("w" "d") :run run :view :phone)))
    (ok (equal '(:open t) (ui-node-state '("w" "d") :run run)) "the display still has the initial")
    (ui-step run)
    (ok (equal (ui-model run) '((:side nil)))))
  (un-with-run (run (un-panel-program))
    (ui-attach-view run :id :phone)
    (ok (equal '(:applied nil) (un-deliver run :phone 1 '("w" "d") :toggle '(nil)))
        "without a handler: applied, nothing sent")
    (ok (equal '(:open nil) (un-entry run :phone '("w" "d"))))
    (ui-step run)
    (ok (null (ui-model run)))))

(deftest un-owned-write-keeps-the-other-keys
  (with-agent-run (ui (un-panel-program))
    (ui-report-restoration ui :display '((("w" "d") :scroll (0 40))
                                         (("w" "d" "x") :caret 3)))
    (ui-act '("w" "d") :toggle :value nil :run ui)
    (ok (plist-same-p '(:scroll (0 40) :open nil) (un-entry ui :display '("w" "d")))
        "the run keeps the entry's other keys")
    (ok (equal '(:caret 3) (un-entry ui :display '("w" "d" "x"))) "and the other entries")
    (ok (equal '(:open nil) (ui-node-state '("w" "d") :run ui))
        "only the view-owned props: :scroll is the view's alone")))

(deftest un-owned-other-props
  (with-agent-run (ui (un-fixed
                       (lambda ()
                         (list (text-input "n" :label "N" :initial-value "x" :key "n")
                               (switch "w" :label "W" :initial-checked nil :on-change :sw
                                           :key "sw")
                               (split (list (text "a" :key "a") (text "b" :key "b"))
                                      :initial-position 30 :key "sp")
                               (listbox (un-options "a" "b") :label "L"
                                                             :initial-selected '("a") :key "lb")
                               (tree (list (tree-item "lib" nil :total nil :initial-expanded nil
                                                                :key "lib"))
                                     :label "T" :key "tr")))))
    (ok (equal '(:change) (un-actions (un-node ui "w" "n"))))
    (ok (equal '(:change) (un-actions (un-node ui "w" "sp"))))
    (ok (equal '(:select) (un-actions (un-node ui "w" "lb"))))
    (ok (equal '(:toggle) (un-actions (un-node ui "w" "tr" "lib"))))
    (ok (equal "x" (getf (un-node ui "w" "n") :value)))
    (ok (eql 30 (getf (un-node ui "w" "sp") :position)))
    (ok (equal '("a") (getf (un-node ui "w" "lb") :selected)))
    (ui-act '("w" "n") :change :value "typed" :run ui)
    (ui-act '("w" "sw") :change :value t :run ui)
    (ui-act '("w" "sp") :change :value 60 :run ui)
    (ui-act '("w" "lb") :select :value '("b") :run ui)
    (ui-act '("w" "tr" "lib") :toggle :value t :run ui)
    (ok (equal '(:value "typed") (ui-node-state '("w" "n") :run ui)))
    (ok (equal '(:checked t) (ui-node-state '("w" "sw") :run ui)))
    (ok (equal '(:position 60) (ui-node-state '("w" "sp") :run ui)))
    (ok (equal '(:selected ("b")) (ui-node-state '("w" "lb") :run ui)))
    (ok (equal '(:expanded t) (ui-node-state '("w" "tr" "lib") :run ui)))
    (ok (equal "typed" (getf (un-node ui "w" "n") :value)))
    (ok (equal "typed" (snap-prop ui '("w" "n") :value)))
    (ok (equal (ui-model ui) '((:sw t))) "only the node with a handler sent a message")
    (ok (= 5 (length (ui-facts ui :owned))))))

(deftest un-initial-set-later
  (with-agent-run (ui (make-program
                       :model t
                       :update (lambda (model message) (declare (ignore model)) message)
                       :view (lambda (model)
                               (un-win (list (details "Side" nil :initial-open model
                                                                 :key "d"))))))
    (ok (eq t (snap-prop ui '("w" "d") :open)))
    (send-step ui nil)
    (ok (null (snap-prop ui '("w" "d") :initial-open)) "the :set arrives")
    (ok (eq t (snap-prop ui '("w" "d") :open))
        "and changes nothing a view already shows")))

;;; ---- across a re-parent and a restoration ----

(deftest un-owned-across-a-re-parent
  (with-agent-run (ui (make-program
                       :model :left
                       :update (lambda (model message) (declare (ignore model)) message)
                       :view (lambda (model)
                               (let ((panel (details "Side" (list (text "x" :key "x"))
                                                     :initial-open t :busy t
                                                     :key (run-key "panel"))))
                                 (un-win (list (stack (and (eq model :left) (list panel))
                                                      :key "left")
                                               (stack (and (eq model :right) (list panel))
                                                      :key "right")))))))
    (let* ((before (first (ui-find :run ui :name "Side")))
           (h (ui-handle ui before)))
      (ok (equal "left" (second before)))
      (ui-report-restoration ui :display (list (cons before '(:scroll (0 40)))))
      (ui-act before :toggle :value nil :run ui)
      (send-step ui :right)
      (let ((after (first (ui-find :run ui :name "Side"))))
        (ok (equal "right" (second after)))
        (ok (eql h (ui-handle ui after)) "moved by run key: the same handle")
        (ok (has-fact-p ui (list :owned h :open)) "its facts stay")
        (ok (has-fact-p ui (list :busy h)))
        (ok (equal '(:open nil) (ui-node-state after :run ui))
            "ui-node-state answers under the new path with the same values")
        (ok (plist-same-p '(:scroll (0 40) :open nil) (un-entry ui :display after))
            "UL moved the record's entry")
        (ok (null (un-entry ui :display before)))
        (ok (null (snap-prop ui after :open)) "the native state stays")))))

(deftest un-owned-from-a-restoration
  (un-with-run (run (un-panel-program)
                    :restoration '((:display . ((("w" "d") :open nil)))))
    (ok (equal '(:open nil) (ui-node-state '("w" "d") :run run))
        "the record's value where it has one")
    (ok (null (getf (un-node run "w" "d") :open)))
    (ok (not (un-flag-p "open" run "w" "d"))))
  (un-with-run (run (un-fixed (lambda ()
                                (list (un-panel)
                                      (details "Other" nil :initial-open t :key "o"))))
                    :restoration '((:display . ((("w" "d") :open nil)))))
    (ok (equal '(:open t) (ui-node-state '("w" "o") :run run)) "the initial elsewhere")))

(deftest un-owned-across-a-hand-off
  (un-with-run (run (un-panel-program))
    (ui-attach-view run :id :phone)
    (ui-attach-view run :id :tablet)
    (un-deliver run :phone 1 '("w" "d") :toggle '(nil))
    (ok (equal '(:open t) (ui-node-state '("w" "d") :run run :view :tablet)))
    (ui-hand-off run :phone :tablet)
    (ok (equal '(:open nil) (ui-node-state '("w" "d") :run run :view :tablet))
        "the record goes with the hand-off")))

(deftest un-owned-node-built-again
  (with-agent-run (ui (make-program
                       :model t
                       :update (lambda (model message) (declare (ignore model)) message)
                       :view (lambda (model)
                               (un-win (and model (list (un-panel)))))))
    (ui-act '("w" "d") :toggle :value nil :run ui)
    (send-step ui nil)
    (ok (null (ui-handle ui '("w" "d"))) "removed")
    (ok (equal '(:open nil) (un-entry ui :display '("w" "d"))) "a record outlives nodes")
    (send-step ui t)
    (ok (equal '(:open nil) (ui-node-state '("w" "d") :run ui))
        "built again under the same path: the record's value again")
    (ok (null (getf (un-node ui "w" "d") :open)))))
