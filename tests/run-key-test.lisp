(in-package #:ui-protocol/tests)

;;; run-key-test: re-parenting by run key (slice UL; brief: "UL contract",
;;; "Run keys"). A node keyed (run-key NAME) keeps its handle when the next
;;; tree holds it under another parent: one :remove, one :insert, then its own
;;; diff. No :destroy, no :create.

(defvar *ul-sink* nil
  "Where a SIGNALS form of the UL suites puts its value, so that SBCL keeps the
call.")

(defun op-heads (ops)
  "OPS with each :create cut to (:create handle class)."
  (mapcar (lambda (op) (if (eq (first op) :create) (subseq op 0 3) op)) ops))

(defun editor (&optional (value "draft"))
  (text-input "body" :key (run-key "editor") :value value :on-change :typed))

(defun panes (left right &rest more)
  "A window \"w\" of the stacks \"left\" and \"right\" with those children, then MORE."
  (window (list* (stack left :key "left") (stack right :key "right") more) :key "w"))

(defun mirror-of (tree)
  (nth-value 1 (reconcile nil tree)))

;;; handles of (panes (list (editor)) nil): window 1, left 2, editor 3, right 4

(deftest run-key-forms
  (ok (equal '(:run-key "editor") (run-key "editor")))
  (ok (run-key-p (run-key 7)))
  (ok (not (run-key-p "editor")))
  (ok (not (run-key-p '(:run-key))))
  (ok (not (run-key-p '(:run-key "a" "b"))))
  (ok (equal "editor" (run-key-name (run-key "editor"))))
  (ok (null (run-key-name "editor")))
  (testing "the name goes into a fact: a list is no name"
    (ok (eq :run-key
            (handler-case (progn (setf *ul-sink* (run-key '("a" "b"))) :no-error)
              (ui-tree-error (c) (ui-error-reason c)))))))

(deftest run-key-path-strings
  (ok (equal "w/right/@editor" (ui-path-string (list "w" "right" (run-key "editor")))))
  (ok (equal "w/@7" (ui-path-string (list "w" (run-key 7))))))

(deftest first-mount-is-plain
  (ok (equal '((:create 1 window) (:create 2 stack) (:create 3 text-input) (:insert 2 3 0)
               (:insert 1 2 0) (:create 4 stack) (:insert 1 4 1) (:insert 0 1 0))
             (op-heads (reconcile nil (panes (list (editor)) nil))))))

(deftest move-to-a-later-parent
  (let ((old (mirror-of (panes (list (editor)) nil))))
    (ok (equal (list '(:remove 2 3)
                     (list :create 5 'text (props 'text :string "x"))
                     '(:insert 4 5 0)
                     '(:insert 4 3 1))
               (reconcile old (panes nil (list (text "x" :key "x") (editor)))))
        "out of the old parent where its place is diffed, in at its new index")))

(deftest move-to-an-earlier-parent
  (let ((old (mirror-of (panes nil (list (editor))))))
    ;; window 1, left 2, right 3, editor 4
    (ok (equal '((:remove 3 4) (:insert 2 4 0))
               (reconcile old (panes (list (editor)) nil)))
        "taken out when the new parent asks for it; the old parent has nothing left to do")))

(deftest move-then-its-own-diff
  (let ((old (mirror-of (panes (list (editor)) nil))))
    (ok (equal '((:remove 2 3) (:insert 4 3 0) (:set 3 :value "new"))
               (reconcile old (panes nil (list (editor "new"))))))))

(deftest move-out-of-a-removed-parent
  (let ((old (mirror-of (panes (list (editor)) nil))))
    (ok (equal '((:remove 2 3) (:remove 1 2) (:destroy 2) (:insert 4 3 0))
               (reconcile old (window (list (stack (list (editor)) :key "right")) :key "w")))
        "rescued before its old parent is destroyed")))

(deftest move-into-a-new-parent
  (let ((old (mirror-of (panes (list (editor)) nil))))
    (ok (equal '((:remove 2 3) (:create 5 card) (:insert 5 3 0) (:insert 1 5 2))
               (op-heads (reconcile old (panes nil nil (card (list (editor)) :key "card"))))))))

(deftest move-among-siblings-is-the-old-move
  (let ((old (mirror-of (panes (list (editor) (text "x" :key "x")) nil))))
    ;; window 1, left 2, editor 3, x 4
    (ok (equal '((:remove 2 4) (:insert 2 4 0))
               (reconcile old (panes (list (text "x" :key "x") (editor)) nil)))
        "the 0.5.0 ops: a run key under the same parent is a key")))

(deftest same-run-key-other-class-is-replaced
  (let ((old (mirror-of (panes (list (editor)) nil))))
    (ok (equal '((:remove 2 3) (:destroy 3) (:create 5 textarea) (:insert 4 5 0))
               (op-heads (reconcile old (panes nil (list (textarea "body" :key (run-key "editor"))))))))))

(deftest run-key-leaves-with-the-tree
  (let ((old (mirror-of (panes (list (editor)) nil))))
    (ok (equal '((:remove 2 3) (:destroy 3))
               (reconcile old (panes nil nil))))))

(deftest duplicate-run-key
  (let ((old (mirror-of (panes (list (editor)) nil)))
        (twice (panes (list (editor)) (list (editor)))))
    (testing "two nodes of one tree with one run key"
      (let ((c (handler-case (progn (setf *ul-sink* (reconcile old twice)) nil)
                 (ui-duplicate-key (c) c))))
        (ok (typep c 'ui-duplicate-key))
        (ok (eq :duplicate-run-key (ui-error-reason c)))
        (ok (equal '(:run-key "editor") (ui-error-key c)))
        (ok (equal '("w" "right") (ui-error-key-path c)) "the parent of the second one")))
    (testing "USE-PLAIN-KEYS: run keys are plain keys for this reconcile"
      (ok (equal '((:create 5 text-input) (:insert 4 5 0))
                 (op-heads (handler-bind ((ui-duplicate-key
                                            (lambda (c)
                                              (declare (ignore c))
                                              (invoke-restart 'use-plain-keys))))
                             (reconcile old twice))))))
    (testing "two siblings with one run key: the 0.5.0 condition"
      (ok (eq :duplicate-key
              (handler-case (progn (setf *ul-sink* (reconcile nil (panes (list (editor) (editor)) nil)))
                                   :no-error)
                (ui-duplicate-key (c) (ui-error-reason c))))))))

;;; ---- in a run ----

(defun pane-view (model)
  (destructuring-bind (side value) model
    (window (list (button "Swap" :key "swap" :on-click :swap)
                  (stack (and (eq side :left) (list (editor value))) :key "left")
                  (stack (and (eq side :right) (list (editor value))) :key "right"))
            :key "w")))

(defun pane-update (model message)
  (destructuring-bind (side value) model
    (cond ((eq message :swap) (list (if (eq side :left) :right :left) value))
          ((and (consp message) (eq (first message) :typed)) (list side (second message)))
          (t model))))

(defun pane-program ()
  (make-program :model (list :left "draft") :update #'pane-update :view #'pane-view))

(defparameter +left-editor+ '("w" "left" (:run-key "editor")))
(defparameter +right-editor+ '("w" "right" (:run-key "editor")))

(deftest moved-node-keeps-its-handle
  (with-agent-run (ui (pane-program))
    (let ((handle (ui-handle ui +left-editor+)))
      (ok (integerp handle))
      (fire-step ui +left-editor+ :change "typed")
      (send-step ui :swap)
      (ok (null (ui-handle ui +left-editor+)))
      (ok (eql handle (ui-handle ui +right-editor+)) "the same native node, under the other parent")
      (ok (equal "typed" (snap-prop ui +right-editor+ :value)))
      (ok (equal (list (list :remove (ui-handle ui '("w" "left")) handle)
                       (list :insert (ui-handle ui '("w" "right")) handle 0))
                 (last (ui-ops ui) 2))
          "the commit is the move")
      (ok (notany (lambda (op) (eq (first op) :destroy)) (ui-ops ui)) "nothing was destroyed")
      (fire-step ui +right-editor+ :change "again")
      (ok (equal '(:right "again") (ui-model ui)) "its events arrive as before"))))

(deftest moved-node-keeps-its-facts
  (with-agent-run (ui (pane-program))
    (let ((handle (ui-handle ui +left-editor+)))
      (fire-step ui +left-editor+ :change "typed")
      (let ((changed (facts-about ui :changed handle)))
        (ok (= 1 (length changed)) "the value the display reported is a change")
        (send-step ui :swap)
        (ok (equal changed (facts-about ui :changed handle)) "the last change of its props")
        (ok (has-fact-p ui (list :mounted handle)))
        (ok (has-fact-p ui (list :handler handle :change)))))))

(deftest queued-event-follows-a-moved-node
  (with-agent-run (ui (pane-program))
    (let ((handle (ui-handle ui +left-editor+))
          (view (ui-attach-view ui :id "v"))
          (commit (ui-run-commit ui)))
      (send-step ui :swap)
      (ok (equal '((:id 1 :status :applied))
                 (ui-deliver ui view (list (uev 1 handle :change :commit commit :payload '("late")))))
          "an event made before the move: the handle and its handler are the same")
      (ui-step ui)
      (ok (equal '(:right "late") (ui-model ui))))))

(deftest run-key-fact-and-path
  (with-agent-run (ui (pane-program))
    (let ((handle (ui-handle ui +left-editor+)))
      (ok (equal (list (list :run-key handle "editor")) (ui-facts ui :run-key)))
      (ok (equal +left-editor+ (ui-run-key-path "editor" :run ui)))
      (send-step ui :swap)
      (ok (equal +right-editor+ (ui-run-key-path "editor" :run ui)))
      (ok (equal (list (list :run-key handle "editor")) (ui-facts ui :run-key)) "a move changes no fact")
      (ok (null (ui-run-key-path "nobody" :run ui))))))

(deftest run-key-in-the-agent-tree
  (with-agent-run (ui (pane-program))
    (let ((node (ui-tree :run ui :root +left-editor+)))
      (ok (equal "editor" (getf node :run-key)))
      (ok (eql (+ 2 (position :path node)) (position :run-key node)) "right after :path")
      (ok (search "[w left @editor]" (ui-tree-text node))))
    (ok (not (member :run-key (ui-tree :run ui :root '("w" "swap")))) "no key for a plain node")))

(deftest move-in-the-act-report
  (with-agent-run (ui (pane-program))
    (ok (plist-same-p (list :ops 2 :changed (list +right-editor+) :closed (list +left-editor+))
                      (ui-act '("w" "swap") :click :run ui))
        "the new path under :changed, the old one under :closed")))

(deftest move-in-changes-since
  (with-agent-run (ui (pane-program))
    (let ((before (ui-run-commit ui)))
      (send-step ui :swap)
      (ok (equal (list (list :commit (1+ before) :change :moved :path +right-editor+ :from +left-editor+
                             :by '((:program "program")) :views nil))
                 (ui-changes-since before :run ui))))))

(deftest sibling-move-is-not-reported
  (let ((flip (make-program :model nil
                            :update (lambda (model message) (declare (ignore message)) (not model))
                            :view (lambda (model)
                                    (let ((a (editor)) (b (text "x" :key "x")))
                                      (window (if model (list b a) (list a b)) :key "w"))))))
    (with-agent-run (ui flip)
      (let ((before (ui-run-commit ui)))
        (send-step ui :flip)
        (ok (= (1+ before) (ui-run-commit ui)) "a commit")
        (ok (null (ui-changes-since before :run ui)) "with nothing to report, as in 0.5.0")))))
