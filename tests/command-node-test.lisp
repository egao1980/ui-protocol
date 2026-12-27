(in-package #:ui-protocol/tests)

;;; command-node-test (slice UC, "Nodes"): what COMMAND-BUTTON and COMMAND-ITEM take
;;; from a declaration and its availability, and when an answer is asked again.

(defun uct-button (model command &rest keys)
  (let ((program (uct-program)))
    (stack-ui-commands:with-command-view (program model)
      (apply #'stack-ui-commands:command-button command keys))))
(defun uct-item (model command &rest keys)
  (let ((program (uct-program)))
    (stack-ui-commands:with-command-view (program model)
      (apply #'stack-ui-commands:command-item command keys))))
(defun uct-reading () (make-uct-model :mode "read-only"))

(deftest command-button-from-the-declaration
  (let ((node (uct-button (make-uct-model) 'uct-rename :arguments '(:note 42))))
    (ok (typep node 'button))
    (ok (equal "uct-rename" (node-key node)))
    (ok (equal "Rename the note" (button-label node)))
    (ok (equal "Rename a note" (uct-node-prop node :tooltip)))
    (ok (node-enabled-p node))
    (ok (node-visible-p node))
    (ok (equal '(uct-rename :note 42) (node-handler node :click)))
    (ok (equal '(uct-plain) (node-handler (uct-button (make-uct-model) 'uct-plain) :click))
        "no arguments")))

(deftest command-item-from-the-declaration
  (let ((node (uct-item (make-uct-model) 'uct-rename :arguments '(:note 42))))
    (ok (typep node 'menu-item))
    (ok (equal "uct-rename" (node-key node)))
    (ok (equal "Rename the note" (menu-item-label node)))
    (ok (equal "F2" (menu-item-shortcut node)))
    (ok (equal "Rename a note" (uct-node-prop node :tooltip)))
    (ok (node-enabled-p node))
    (ok (equal '(uct-rename :note 42) (node-handler node :click)))
    (ok (null (menu-item-shortcut (uct-item (make-uct-model) 'uct-purge))) "none declared")))

(deftest command-node-keys-of-the-caller
  (let ((button (uct-button (make-uct-model) 'uct-rename
                            :key "other" :label "Go" :busy t :a11y '(:label "Go on")))
        (item (uct-item (make-uct-model) 'uct-rename :key "other" :label "Go" :shortcut "F7")))
    (ok (equal "other" (node-key button)))
    (ok (equal "Go" (button-label button)))
    (ok (eq t (uct-node-prop button :busy)) "other keys go to the constructor")
    (ok (equal "Go on" (getf (node-a11y button) :label)))
    (ok (equal "other" (node-key item)))
    (ok (equal "Go" (menu-item-label item)))
    (ok (equal "F7" (menu-item-shortcut item))))
  (ok (not (node-enabled-p (uct-button (make-uct-model) 'uct-rename :enabled nil)))
      "the program may disable an available one")
  (ok (not (node-enabled-p (uct-button (uct-reading) 'uct-rename :enabled t)))
      "and cannot enable a forbidden one")
  (ok (not (node-visible-p (uct-button (uct-reading) 'uct-rename :unavailable :hide :visible t)))
      "or show a hidden one"))

(deftest command-node-designators
  (dolist (designator (list 'uct-rename "uct-rename" (stack-command:find-command 'uct-rename)))
    (ok (equal '(uct-rename)
               (node-handler (uct-button (make-uct-model) designator) :click)))
    (ok (equal "uct-rename" (node-key (uct-item (make-uct-model) designator)))))
  (ok (signals (uct-button (make-uct-model) "uct-no-such-command") 'stack-command:unknown-command))
  (ok (signals (uct-item (make-uct-model) 'uct-no-such-command) 'stack-command:unknown-command)))

(deftest command-node-outside-a-view
  (ok (signals (stack-ui-commands:command-button 'uct-plain) 'ui-error))
  (ok (signals (stack-ui-commands:command-item 'uct-plain) 'ui-error)))

(deftest command-node-of-a-forbidden-command
  (let ((button (uct-button (uct-reading) 'uct-rename))
        (item (uct-item (uct-reading) 'uct-rename))
        (silent (uct-button (uct-reading) 'uct-silenced)))
    (ok (not (node-enabled-p button)))
    (ok (node-visible-p button))
    (ok (equal "The list is read-only" (uct-node-prop button :tooltip)) "the rule's reason")
    (ok (not (node-enabled-p item)))
    (ok (equal "The list is read-only" (uct-node-prop item :tooltip)))
    (ok (not (node-enabled-p silent)))
    (ok (search "uct-silent-rule" (uct-node-prop silent :tooltip))
        "a rule with no feedback: the text of EXPLAIN-AVAILABILITY"))
  (ok (not (node-visible-p (uct-button (uct-reading) 'uct-rename :unavailable :hide))))
  (ok (not (node-visible-p (uct-item (uct-reading) 'uct-rename :unavailable :hide))))
  (ok (node-visible-p (uct-button (make-uct-model) 'uct-rename :unavailable :hide))
      "an available one is shown")
  (ok (not (node-enabled-p (uct-button (uct-reading) 'uct-rename :unavailable :disable)))))

(deftest command-node-of-a-command-that-asks
  (let ((node (uct-button (make-uct-model) 'uct-purge)))
    (ok (node-enabled-p node))
    (ok (equal "Delete every note" (uct-node-prop node :tooltip)))))

(deftest command-node-is-the-person-s
  (ok (node-enabled-p (uct-button (make-uct-model) 'uct-archive :arguments '(:note 1)))
      "forbidden for agents only")
  (ok (not (node-enabled-p (uct-button (make-uct-model) 'uct-robot))) "for agents only"))

(deftest command-node-arguments-are-facts
  (let ((thirteen (uct-button (make-uct-model) 'uct-open :arguments '(:note 13))))
    (ok (not (node-enabled-p thirteen)))
    (ok (equal "Not the thirteenth" (uct-node-prop thirteen :tooltip))))
  (ok (node-enabled-p (uct-button (make-uct-model) 'uct-open :arguments '(:note 12)))))

(deftest command-nodes-in-a-run
  (with-uct (run (uct-program
                  :body (lambda (model)
                          (declare (ignore model))
                          (list (menu-bar
                                 (list (menu "Note"
                                             (list (stack-ui-commands:command-item
                                                    'uct-plain :key "plain"))
                                             :key "note"))
                                 :key "bar")
                                (stack-ui-commands:command-button
                                 'uct-rename :arguments '(:note 42 :title "Draft"))))))
    (uct-fire run '("main" "uct-rename") :click)
    (uct-fire run '("main" "bar" "note" "plain") :click)
    (ok (equal '((uct-rename :note 42 :title "Draft") (uct-plain)) (uct-ran run)))
    (uct-send run '(:mode "read-only"))
    (ok (null (uct-prop run '("main" "uct-rename") :enabled)) "it follows the model")
    (ok (equal "The list is read-only" (uct-prop run '("main" "uct-rename") :tooltip)))
    (uct-send run '(:mode "edit"))
    (ok (eq t (uct-prop run '("main" "uct-rename") :enabled)))
    (ok (equal "Rename a note" (uct-prop run '("main" "uct-rename") :tooltip)))))

;;; ---- An answer is kept ----

(defun uct-buttons (&rest arguments)
  "A body: one button of uct-rename for each of ARGUMENTS."
  (lambda (model)
    (declare (ignore model))
    (loop for (key . plist) in arguments
          collect (stack-ui-commands:command-button 'uct-rename :key key :arguments plist))))

(defmacro uct-questions ((program) &body body)
  "How many questions BODY made."
  `(let ((before (stack-ui-commands:availability-questions ,program)))
     ,@body
     (- (stack-ui-commands:availability-questions ,program) before)))

(deftest an-answer-is-kept-over-commits
  (let ((program (uct-program :body (uct-buttons '("a")))))
    (with-uct (run program)
      (ok (= 0 (uct-questions (program) (dotimes (i 5) (uct-send run (list :other i)))))
          "no fact changed")
      (ok (= 0 (uct-questions (program) (uct-send run '(:size 7))))
          "a fact the rule does not read")
      (ok (= 0 (uct-questions (program) (uct-send run '(:mode "edit")))) "the same fact again")
      (ok (= 1 (uct-questions (program) (uct-send run '(:mode "read-only")))))
      (ok (null (uct-prop run '("main" "a") :enabled)))
      (ok (= 0 (uct-questions (program) (uct-send run '(:size 8))))))))

(deftest an-answer-is-kept-per-command-and-arguments
  (flet ((asked (&rest buttons)
           (let ((program (uct-program :body (apply #'uct-buttons buttons))))
             (with-uct (run program)
               (uct-questions (program) (uct-send run '(:mode "read-only")))))))
    (ok (= 1 (asked '("a" :note 1) '("b" :note 1) '("c" :note 1))) "three nodes, one question")
    (ok (= 2 (asked '("a" :note 1) '("b" :note 2))) "two sets of arguments")))

(deftest an-answer-is-asked-again-for-a-replaced-policy
  (let ((program (uct-program :body (uct-buttons '("a")))))
    (with-uct (run program)
      (with-uct-policy (uct-can-edit (forbid :id "uct-closed" :feedback "Closed"))
        (ok (= 1 (uct-questions (program) (uct-send run '(:other)))) "at the next commit")
        (ok (null (uct-prop run '("main" "a") :enabled)))
        (ok (equal "Closed" (uct-prop run '("main" "a") :tooltip)))
        (ok (= 0 (uct-questions (program) (uct-send run '(:other)))))))))

(deftest an-answer-is-asked-again-for-a-replaced-declaration
  (with-uct-command (uct-changing :groups '(uct) :label "Before")
    (let ((program (uct-program
                    :body (lambda (model)
                            (declare (ignore model))
                            (list (stack-ui-commands:command-button 'uct-changing :key "a"))))))
      (with-uct (run program)
        (ok (eq t (uct-prop run '("main" "a") :enabled)))
        (stack-command:ensure-command 'uct-changing :groups '(uct) :label "After"
                                                    :enabled-when '(policy uct-agents-only))
        (ok (= 1 (uct-questions (program) (uct-send run '(:other)))))
        (ok (equal "After" (uct-prop run '("main" "a") :label)))
        (ok (null (uct-prop run '("main" "a") :enabled)))))))
