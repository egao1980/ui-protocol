(in-package #:ui-protocol/tests)

;;; reconcile-test: golden op lists, determinism, echo suppression.
;;; Brief: "The reconciler" (ops, rules 1-7), proposed decisions "Reconciler is
;;; a pure function", "Controlled inputs, echo suppressed"; src/reconcile.lisp
;;; header (the exact algorithm).

(defun tree-a (&key (hi "Hi") (label "A") (on-a :a) (title "T") (with-stack t))
  (window (append (list (text hi :key "t"))
                  (when with-stack
                    (list (stack (list (button label :key "a" :on-click on-a) "plain") :key "s"))))
          :key "w" :title title))

(defun mount-a ()
  "Mirror after mounting TREE-A."
  (nth-value 1 (reconcile nil (tree-a))))

(defparameter +mount-a-ops+
  `((:create 1 window ,(props 'window :title "T"))
    (:create 2 text ,(props 'text :string "Hi"))
    (:insert 1 2 0)
    (:create 3 stack ,(props 'stack))
    (:create 4 button ,(props 'button :label "A" :on-click :a))
    (:insert 3 4 0)
    (:create 5 text ,(props 'text :string "plain"))
    (:insert 3 5 1)
    (:insert 1 3 1)
    (:insert 0 1 0))
  "Rule 2: built bottom-up, each subtree complete before it is inserted.")

;;; Rule 2 and the op table: first mount.
(deftest first-mount
  (ok (equal +mount-a-ops+ (reconcile nil (tree-a))))
  (ok (null (reconcile nil nil)) "no roots, no ops"))

;;; Rule 1: one prop change -> one set; several -> in prop order, parent first.
(deftest prop-changes
  (let ((m (mount-a)))
    (ok (equal '((:set 2 :string "Ho")) (reconcile m (tree-a :hi "Ho"))))
    (ok (equal '((:set 4 :label "B") (:set 4 :on-click :b)) (reconcile m (tree-a :label "B" :on-a :b))))
    (ok (equal '((:set 1 :title "U") (:set 2 :string "Ho")) (reconcile m (tree-a :title "U" :hi "Ho"))))))

;;; Brief proposed decision "Handlers are data": a handler change is a set.
(deftest handler-change-is-set
  (ok (equal '((:set 4 :on-click (:pressed 1))) (reconcile (mount-a) (tree-a :on-a '(:pressed 1))))))

;;; Rule 7: an equal view gives no ops (fresh but equal objects).
(deftest equal-view-no-ops
  (let ((m (mount-a)))
    (ok (null (reconcile m (tree-a))))
    (multiple-value-bind (ops m2) (reconcile m (tree-a :hi "Ho"))
      (declare (ignore ops))
      (ok (null (reconcile m2 (tree-a :hi "Ho")))))))

(defun keyed (keys)
  (window (list (stack (mapcar (lambda (k) (button k :key k)) keys) :key "s")) :key "w"))

;;; Rule 4: a keyed move is remove + insert, never a re-create.
(deftest keyed-reorder
  (let ((m (nth-value 1 (reconcile nil (keyed '("a" "b" "c"))))))
    (ok (equal '((:remove 2 5) (:insert 2 5 0)) (reconcile m (keyed '("c" "a" "b")))))
    (ok (equal '((:remove 2 4) (:insert 2 4 0) (:remove 2 5) (:insert 2 5 1))
               (reconcile m (keyed '("b" "c" "a"))))
        "the greedy left-to-right placement of the header")
    (ok (equal `((:remove 2 4) (:destroy 4) (:remove 2 5) (:insert 2 5 0)
                 (:create 6 button ,(props 'button :label "d")) (:insert 2 6 1))
               (reconcile m (keyed '("c" "d" "a"))))
        "removals first, then each new child in order")))

;;; Rule 1: same key, another class -> replace (remove, destroy, create).
(deftest class-change-replaces
  (flet ((tree (as-text)
           (window (list (if as-text (text "x" :key "x") (button "x" :key "x"))
                         (text "after" :key "after"))
                   :key "w")))
    (let ((m (nth-value 1 (reconcile nil (tree nil)))))
      (ok (equal `((:remove 1 2) (:destroy 2) (:create 4 text ,(props 'text :string "x")) (:insert 1 4 0))
                 (reconcile m (tree t)))))))

;;; Rule 3: a removed subtree is one remove and one destroy; handles never reused.
(deftest removal-and-fresh-handles
  (multiple-value-bind (ops m) (reconcile (mount-a) (tree-a :with-stack nil))
    (ok (equal '((:remove 1 3) (:destroy 3)) ops) "the stack's children get no ops")
    (ok (equal `((:create 6 stack ,(props 'stack))
                 (:create 7 button ,(props 'button :label "A" :on-click :a))
                 (:insert 6 7 0)
                 (:create 8 text ,(props 'text :string "plain"))
                 (:insert 6 8 1)
                 (:insert 1 6 1))
               (reconcile m (tree-a)))
        "re-adding the stack allocates fresh handles 6, 7, 8")))

;;; Brief proposed decision "Reconciler is a pure function".
(deftest reconcile-is-pure
  (let ((m (mount-a)))
    (let ((first (reconcile m (tree-a :hi "Ho" :with-stack nil))))
      (ok (equal first (reconcile m (tree-a :hi "Ho" :with-stack nil)))
          "the same mirror and tree give the same ops again")
      (ok (equal '((:set 2 :string "Ho")) (reconcile m (tree-a :hi "Ho")))
          "the mirror was not modified"))))

;;; Rule 5: determinism over 100 seeded random trees; the ops rebuild the tree.

(defun make-rng (seed)
  "A portable LCG: (funcall rng n) -> an integer in [0, n)."
  (let ((state (mod (+ (* seed 7919) 12345) 2147483648)))
    (lambda (n)
      (setf state (mod (+ (* state 1103515245) 12345) 2147483648))
      (mod (floor state 65536) n))))

(defun pick (rng list) (nth (funcall rng (length list)) list))

(defun random-children (rng depth)
  (let ((pool (list "a" "b" "c" "d" "e" "f"))
        (children '()))
    (dotimes (i (funcall rng 5) (nreverse children))
      (let ((key (when (and pool (zerop (funcall rng 2)))
                   (let ((k (pick rng pool))) (setf pool (remove k pool :test #'equal)) k))))
        (push (if (and (plusp depth) (zerop (funcall rng 3)))
                  (stack (random-children rng (1- depth)) :key key
                                                         :direction (pick rng '(:vertical :horizontal)))
                  (ecase (funcall rng 4)
                    (0 (text (pick rng '("x" "y" "z")) :key key))
                    (1 (button (pick rng '("Go" "Stop")) :key key :on-click (pick rng '(:go :stop (:n 1)))))
                    (2 (text-input "f" :key key :value (pick rng '(nil "" "v")) :enabled (pick rng '(t nil))))
                    (3 (pick rng '("bare" "string")))))
              children)))))

(defun random-tree (seed)
  (let ((rng (make-rng seed)))
    (window (random-children rng 3) :key "w" :title (pick rng '("A" "B")))))

(deftest random-trees-deterministic
  (let ((failures '()))
    (loop for seed from 1 to 100
          do (let ((t1 (random-tree seed))
                   (t2 (random-tree (+ seed 1000))))
               (multiple-value-bind (ops1 m1) (reconcile nil t1)
                 (multiple-value-bind (ops2 m2) (reconcile m1 t2)
                   (let ((table (apply-ops (make-op-table) ops1)))
                     (unless (equal (roots-shape t1) (op-tree table))
                       (push (list seed :mount) failures))
                     (apply-ops table ops2)
                     (unless (equal (roots-shape t2) (op-tree table))
                       (push (list seed :update) failures)))
                   (unless (equal ops1 (reconcile nil (random-tree seed)))
                     (push (list seed :mount-determinism) failures))
                   (unless (equal ops2 (reconcile m1 (random-tree (+ seed 1000))))
                     (push (list seed :update-determinism) failures))
                   (when (intersection (created-handles ops1) (created-handles ops2))
                     (push (list seed :handle-reused) failures))
                   (when (reconcile m2 (random-tree (+ seed 1000)))
                     (push (list seed :equal-view) failures))))))
    (ok (null failures) (format nil "random trees: failures ~S" (reverse failures)))))

;;; Rule 6 (echo suppression), through a headless run.
(defun echo-program (transform)
  (make-program :model ""
                :update (lambda (m msg)
                          (values (if (and (consp msg) (eq (first msg) :q))
                                      (funcall transform (second msg))
                                      m)
                                  nil))
                :view (lambda (m)
                        (window (list (text-input "q" :key "q" :value m :on-change :q)) :key "w"))))

(deftest echo-suppression
  (let ((run (make-headless-ui (echo-program #'identity))))
    (ui-ops run :clear t)
    (fire-step run '("w" "q") :change "abc")
    (ok (null (ui-ops run)) "the model takes the reported value: no set")
    (ok (equal "abc" (snap-prop run '("w" "q") :value))))
  (let ((run (make-headless-ui (echo-program (constantly "")))))
    (ui-ops run :clear t)
    (fire-step run '("w" "q") :change "abc")
    (ok (equal '((:set 2 :value "")) (ui-ops run)) "the model refuses it: the value is set back")
    (ok (equal "" (snap-prop run '("w" "q") :value))))
  (let ((run (make-headless-ui (echo-program #'string-upcase))))
    (ui-ops run :clear t)
    (fire-step run '("w" "q") :change "abc")
    (ok (equal '((:set 2 :value "ABC")) (ui-ops run)) "the model changes it: one set")))

(deftest echo-suppression-checkbox-and-toggle
  (let ((run (make-headless-ui
              (make-program :model nil
                            :update (lambda (m msg)
                                      (values (if (consp msg) (second msg) m) nil))
                            :view (lambda (m)
                                    (window (list (checkbox "c" :key "c" :checked m :on-change :c)
                                                  (details "D" nil :key "d" :open m :on-toggle :d))
                                            :key "w"))))))
    (ui-ops run :clear t)
    (fire-step run '("w" "c") :change t)
    (ok (equal '((:set 3 :open t)) (ui-ops run :clear t))
        "the checkbox echo is suppressed; the details (not toggled) get a set")
    (fire-step run '("w" "d") :toggle nil)
    (ok (equal '((:set 2 :checked nil)) (ui-ops run)))))
