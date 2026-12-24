(in-package #:ui-protocol/tests)

;;; uv-review-test: what the review of slice UV found and no sealed suite
;;; covered (.team-solve/review.md; brief: "UV contract", "Subtree views").
;;;   F1  a node that leaves a view's subtree while a node below it stays
;;;       inside: the view keeps the one that stays. Live, in a resync, and
;;;       the other way round.
;;;   Beside it: a node that is in the subtree and moves into a node that
;;;       arrives in the same commit is not created a second time.
;;; Each view is held to two things: the snapshot of the headless view, and an
;;; interpreter that takes no op the view's tree cannot take (STRICT-APPLY).

;;; ---- The shelves: containers of run-keyed items that hold items ----

(defun shelf-item (item)
  "ITEM: (name . items) -> a stack with the run key NAME: a text, its items."
  (stack (cons (text (first item) :key "t") (mapcar #'shelf-item (rest item)))
         :key (run-key (first item))))

(defun shelves-view (model)
  "MODEL: (:a ITEMS :inner ITEMS :box BOOLEAN :title STRING). The window \"w\"
holds the stacks \"a\" and \"p\", \"p\" the stack \"inner\". :BOX: the items of \"a\"
are in a plain stack \"box\" of its own."
  (destructuring-bind (&key a inner box (title "shelves")) model
    (let ((items (mapcar #'shelf-item a)))
      (window (list (stack (if box (list (stack items :key "box")) items) :key "a")
                    (stack (list (text title :key "title")
                                 (stack (mapcar #'shelf-item inner) :key "inner"))
                           :key "p"))
              :key "w"))))

(defun shelves-program (model)
  "A message is the next model."
  (make-program :model model
                :update (lambda (model message) (declare (ignore model)) message)
                :view #'shelves-view))

(defun strict-apply (table ops)
  "APPLY-OPS, where a :destroy takes what is still below the node with it, as a
view's does, and must name a node that is there and under no parent."
  (labels ((forget (h)
             (let ((entry (gethash h table)))
               (remhash h table)
               (mapc #'forget (third entry)))))
    (dolist (op ops table)
      (cond ((eq :destroy (first op))
             (let ((h (second op)))
               (assert (gethash h table) () "destroy of the unknown ~S" h)
               (loop for entry being the hash-values of table
                     do (assert (not (member h (third entry))) ()
                                "destroy of ~S under a parent" h))
               (forget h)))
            (t (apply-ops table (list op)))))))

(defun shown-keys (snapshot)
  "SNAPSHOT -> (key child...), so that a case reads."
  (cons (snap-key snapshot) (mapcar #'shown-keys (snap-children snapshot))))

(defun tree-of-snapshot (snapshot)
  "SNAPSHOT without its keys: what OP-TREE gives."
  (list (snap-class snapshot) (snap-props snapshot)
        (mapcar #'tree-of-snapshot (snap-children snapshot))))

(defun shows-its-node-p (run view)
  "Is VIEW's own tree the run's node at its root?"
  (equal (list (run-node run (headless-view-root view))) (headless-view-snapshot view)))

;;; ---- F1 ----

(defparameter +group-in-a+ '(:a (("g1" ("g2")))))
(defparameter +group-left+ '(:a (("g2")) :inner (("g1"))))

(deftest child-stays-when-its-parent-leaves-the-subtree
  (with-agent-run (ui (shelves-program +group-in-a+))
    (let* ((view (make-headless-view ui :root '("w" "a")))
           (a (ui-handle ui '("w" "a")))
           (g1 (ui-run-key-path "g1" :run ui))
           (g2 (ui-run-key-path "g2" :run ui))
           (h1 (ui-handle ui g1))
           (h2 (ui-handle ui g2)))
      (clear-frames view)
      (send-step ui +group-left+)
      (ok (equal '("a" ((:run-key "g2") ("t")))
                 (shown-keys (first (headless-view-snapshot view)))))
      (ok (shows-its-node-p ui view))
      (ok (equal `((:ops ((:remove ,a ,h1) (:remove ,h1 ,h2) (:insert ,a ,h2 0) (:destroy ,h1)) 2))
                 (headless-view-frames view))
          "the node that left is destroyed after its child was taken out"))))

(deftest parent-comes-back-and-its-child-leaves
  (with-agent-run (ui (shelves-program +group-in-a+))
    (let ((view (make-headless-view ui :root '("w" "a")))
          (inner (make-headless-view ui :root '("w" "p" "inner"))))
      (dolist (model (list +group-left+
                           '(:a (("g1")) :inner (("g2")))
                           +group-in-a+
                           '(:inner (("g2" ("g1"))))))
        (send-step ui model)
        (ok (shows-its-node-p ui view))
        (ok (shows-its-node-p ui inner))))))

(deftest child-stays-in-a-resync
  (with-agent-run (ui (shelves-program +group-in-a+))
    (let ((view (make-headless-view ui :root '("w" "a"))))
      (headless-view-drop view)
      (send-step ui +group-left+)
      (send-step ui (list* :title "later" +group-left+))
      (clear-frames view)
      (headless-view-return view)
      (let ((frame (first (headless-view-frames view))))
        (ok (eq :ops (first frame)) "the run kept the commits: ops, not the tree")
        (ok (eql 3 (third frame))))
      (ok (equal '("a" ((:run-key "g2") ("t")))
                 (shown-keys (first (headless-view-snapshot view)))))
      (ok (shows-its-node-p ui view)))))

;;; ---- A node inside moves into one that arrives ----

(deftest child-moves-into-an-arrival
  (with-agent-run (ui (shelves-program +group-left+))
    (let* ((view (make-headless-view ui :root '("w" "a")))
           (table (strict-apply (make-op-table)
                                (second (first (headless-view-frames view)))))
           (h2 (ui-handle ui (ui-run-key-path "g2" :run ui))))
      (clear-frames view)
      (send-step ui +group-in-a+)
      (let ((ops (second (first (headless-view-frames view)))))
        (ok (notany (lambda (op) (and (eq :create (first op)) (eql h2 (second op)))) ops)
            "the view has the node: no second create")
        (ok (notany (lambda (op) (eq :destroy (first op))) ops))
        (strict-apply table ops))
      (ok (equal (mapcar #'tree-of-snapshot (headless-view-snapshot view))
                 (third (op-tree table))))
      (ok (shows-its-node-p ui view)))))

;;; ---- Random placements, fixed seeds ----

(defun make-dice (seed)
  "A function of N -> an integer below N; the same sequence in every Lisp."
  (let ((state seed))
    (lambda (n)
      (setf state (mod (+ (* state 1103515245) 12345) (expt 2 31)))
      (mod (ash state -12) n))))

(defun random-shelves (dice)
  "A model: each of six items is in \"a\", in \"inner\", nowhere, or in one of the
three groups among them that was placed before it."
  (let ((names (list "g1" "g2" "g3" "i1" "i2" "i3"))
        (places (list :a :inner))
        (held (make-hash-table :test 'equal)))
    (loop while names
          do (let ((name (nth (funcall dice (length names)) names))
                   (place (funcall dice (1+ (length places)))))
               (setf names (remove name names :test #'equal))
               (when (< place (length places))
                 (push name (gethash (nth place places) held))
                 (when (char= #\g (char name 0))
                   (setf places (append places (list name)))))))
    (labels ((items (place)
               (loop for name in (gethash place held)
                     collect (cons name (items name)))))
      (list :a (items :a) :inner (items :inner)
            :box (zerop (funcall dice 3))
            :title (format nil "~D" (funcall dice 3))))))

(defun wrong-batches (seed batches)
  "Run BATCHES random models from SEED with three subtree views that stay and
three that drop and return -> (batch root what) for each view that is wrong."
  (let ((dice (make-dice seed))
        (roots '(("w" "a") ("w" "p") ("w" "p" "inner")))
        (wrong '()))
    (with-agent-run (ui (shelves-program (random-shelves dice)))
      (let* ((live (loop for root in roots collect (make-headless-view ui :root root)))
             (tables (loop for view in live
                           collect (strict-apply (make-op-table)
                                                 (second (first (headless-view-frames view))))))
             (away (loop for root in roots collect (make-headless-view ui :root root))))
        (apply #'clear-frames live)
        (dotimes (batch batches)
          (send-step ui (random-shelves dice))
          (loop for view in live
                for table in tables
                do (unless (shows-its-node-p ui view)
                     (push (list batch (headless-view-root view) :snapshot) wrong))
                   (handler-case
                       (progn
                         (dolist (frame (headless-view-frames view :clear t))
                           (strict-apply table (second frame)))
                         (unless (equal (mapcar #'tree-of-snapshot (headless-view-snapshot view))
                                        (third (op-tree table)))
                           (push (list batch (headless-view-root view) :table) wrong)))
                     (error (condition)
                       (push (list batch (headless-view-root view) (princ-to-string condition))
                             wrong))))
          (dolist (view away)
            (if (eq :connected (headless-view-link view))
                (when (zerop (funcall dice 2)) (headless-view-drop view))
                (when (zerop (funcall dice 3)) (headless-view-return view)))
            (when (and (eq :connected (headless-view-link view))
                       (not (shows-its-node-p ui view)))
              (push (list batch (headless-view-root view) :returned) wrong))))))
    (nreverse wrong)))

(deftest-parametrize subtree-views-follow-random-moves
    ((seed) :ids ("seed-1" "seed-2" "seed-3" "seed-4")
     (1) (2) (3) (4))
  (ok (null (wrong-batches seed 30))))
