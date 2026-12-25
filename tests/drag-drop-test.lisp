(in-package #:ui-protocol/tests)

;;; Slice UN (0.8.0), contract tests: drag and drop. Brief: "UN contract",
;;; "Drag and drop (O16)". A node with :drag PAYLOAD can be dragged; a node with
;;; :on-drop takes drops; the event :drop has the payload: payload position key.

(defun un-board-children ()
  (list (button "Card 1" :drag '(:card 1) :key "c1")
        (button "Card 2" :drag '(:card 2) :key "c2")
        (button "Card 3" :drag '(:card 3) :on-drop '(:onto 3) :key "c3")
        (button "Plain" :key "plain")
        (stack (list (text "x" :key "x") (text "y" :key "y")) :on-drop :dropped :key "bin")))

(defun un-board-program ()
  (un-fixed #'un-board-children))

(defun un-drop-event (run id path payload &optional source-path)
  "A view's :drop event on the node at PATH, with :source when SOURCE-PATH."
  (append (list :id id :commit (ui-run-commit run) :handle (ui-handle run path)
                :event :drop :payload payload)
          (and source-path (list :source (ui-handle run source-path)))))

(defun un-drop-status (run view event)
  (let ((result (first (ui-deliver run view (list event)))))
    (list (getf result :status) (getf result :reason))))

(deftest un-drag-fact
  (with-agent-run (ui (make-program
                       :model t
                       :update (lambda (model message) (declare (ignore model)) message)
                       :view (lambda (model)
                               (un-win (list (button "Card" :drag (and model '(:card 1))
                                                            :key "c")
                                             (button "Plain" :key "plain"))))))
    (let ((h (ui-handle ui '("w" "c"))))
      (ok (equal (ui-facts ui :drag) (list (list :drag h))) "the standing fact (:drag H)")
      (ok (equal '(:card 1) (snap-prop ui '("w" "c") :drag)) "a prop the backend gets")
      (send-step ui nil)
      (ok (null (ui-facts ui :drag)) "it goes with the prop")
      (send-step ui t)
      (ok (has-fact-p ui (list :drag h))))))

(deftest un-drop-event-payload
  (ok (eq :dropped (node-handler (stack nil :on-drop :dropped) :drop)))
  (ok (null (node-handler (stack nil) :drop)))
  (with-agent-run (ui (un-board-program))
    (ok (equal '(:dropped (:card 1) :after "x")
               (ui-fire ui '("w" "bin") :drop '(:card 1) :after "x"))
        "payload, position, the key of the child the position refers to")
    (ok (equal '(:dropped "text" :on nil) (ui-fire ui '("w" "bin") :drop "text" :on nil))
        "NIL: a drop on the node itself")
    (ok (equal '(:onto 3 (:card 1) :before nil)
               (ui-fire ui '("w" "c3") :drop '(:card 1) :before nil)))
    (ok (null (ui-fire ui '("w" "plain") :drop '(:card 1) :on nil)) "no handler")
    (ui-step ui)
    (ok (equal (ui-model ui) '((:dropped (:card 1) :after "x") (:dropped "text" :on nil)
                               (:onto 3 (:card 1) :before nil))))))

(deftest un-drop-action
  (with-agent-run (ui (un-board-program))
    (ok (equal '(:drop) (un-actions (un-node ui "w" "bin"))))
    (ok (equal '(:drop) (un-actions (un-node ui "w" "c3"))))
    (ok (null (un-actions (un-node ui "w" "c1"))) "a source alone has no action")
    (ui-act '("w" "bin") :drop :value '(("w" "c1") :before "y") :run ui)
    (ui-act '("w" "bin") :drop :value '(("w" "c2") :on) :run ui)
    (ui-act '("w" "c3") :drop :value '(("w" "c2") :after) :run ui)
    (ok (equal (ui-model ui) '((:dropped (:card 1) :before "y") (:dropped (:card 2) :on nil)
                               (:onto 3 (:card 2) :after nil)))
        "the run reads the payload from the source's :drag")))

(deftest un-drop-action-on-a-window
  (with-agent-run (ui (fixed-view (lambda (model)
                                    (declare (ignore model))
                                    (window (list (button "Card" :drag "c" :key "c"))
                                            :key "w" :title "W" :on-drop :files))))
    (ok (not (member :drop (getf (un-node ui "w") :actions)))
        "a window's :on-drop stays the platform's file drop: no agent action")
    (ok (equal '(:files "a.txt") (ui-fire ui '("w") :drop "a.txt")) "as in 0.1.0")))

(deftest un-drop-not-draggable
  (with-agent-run (ui (un-board-program))
    (ok (eq :not-draggable
            (un-reason (lambda ()
                         (ui-act '("w" "bin") :drop :value '(("w" "plain") :on) :run ui))))
        "a source with no :drag")
    (ok (eq :not-draggable
            (un-reason (lambda ()
                         (ui-act '("w" "bin") :drop :value '(("w" "nope") :on) :run ui))))
        "a source that is not mounted")
    (ok (eq :no-handler
            (un-reason (lambda ()
                         (ui-act '("w" "plain") :drop :value '(("w" "c1") :on) :run ui))))
        "a target with no :on-drop")
    (ok (eq :missing
            (un-reason (lambda ()
                         (ui-act '("w" "nope") :drop :value '(("w" "c1") :on) :run ui)))))
    (ok (null (ui-model ui)))))

(deftest un-drop-on-itself
  (un-with-run (run (un-board-program))
    (ui-attach-view run :id :phone)
    (ok (eq :drop (un-reason (lambda ()
                               (ui-act '("w" "c3") :drop :value '(("w" "c3") :on) :run run))))
        "the default rule, for an agent")
    (ok (equal '(:refused :drop)
               (un-drop-status run :phone
                               (un-drop-event run 1 '("w" "c3") '((:card 3) :on nil)
                                              '("w" "c3"))))
        "and for a view whose event carries :source")
    (ok (equal '(:applied nil)
               (un-drop-status run :phone
                               (un-drop-event run 2 '("w" "c3") '((:card 1) :on nil)
                                              '("w" "c1")))))
    (ok (equal '(:applied nil)
               (un-drop-status run :phone
                               (un-drop-event run 3 '("w" "c3") '((:card 3) :on nil))))
        "a source that is not known: nothing is assumed")
    (ui-step run)
    (ok (equal (ui-model run) '((:onto 3 (:card 1) :on nil) (:onto 3 (:card 3) :on nil))))))

(deftest un-drop-program-rule
  ;; what may be dropped where: this program takes no drop :on a node
  (un-with-run (run (un-board-program)
                    :event-rules (append (ui-event-rules)
                                         (list '(stack-logic:rule (:refused ?e 45 :drop)
                                                 :- (:drop ?e ?source :on)))))
    (ui-attach-view run :id :phone)
    (ok (eq :drop (un-reason (lambda ()
                               (ui-act '("w" "bin") :drop :value '(("w" "c1") :on) :run run))))
        "(:drop ID SOURCE-H POSITION) is assumed")
    (ok (equal '(:refused :drop)
               (un-drop-status run :phone
                               (un-drop-event run 1 '("w" "bin") '((:card 1) :on nil)
                                              '("w" "c1")))))
    (ui-act '("w" "bin") :drop :value '(("w" "c1") :after "x") :run run)
    (ok (equal '(:applied nil)
               (un-drop-status run :phone
                               (un-drop-event run 2 '("w" "bin") '((:card 2) :before "y")
                                              '("w" "c2")))))
    (ui-step run)
    (ok (equal (ui-model run) '((:dropped (:card 1) :after "x")
                                (:dropped (:card 2) :before "y"))))))

(deftest un-drop-offline-default
  (with-agent-run (ui (un-board-program))
    (ok (eq :queue (ui-offline-rule ui 'stack '("w" "bin") :drop)))
    (ok (eq :queue (ui-offline-rule ui 'button '("w" "c3") :drop)))))
