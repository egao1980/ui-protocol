(in-package #:ui-protocol/tests)

;;; choose-test: CHOOSE, view facts and revalidation (slice UL; brief: "UL
;;; contract", "Choose"). A CHOOSE holds alternatives, each with a :when
;;; over the run's fact base; the run mounts the chosen one. Facts about a
;;; view (its width, say) and the program's own facts change without a
;;; message: the run decides again only the chooses that read the fact, and
;;; commits only when a choice changed.

(defparameter +wide-rule+
  '(stack-logic:rule (:wide ?v) :- (:view-fact ?v :width ?w) (>= ?w 600)))

(defun layout-pane (label value)
  (stack (list (text label :key "label") (editor value)) :key label))

(defun layout-view (model)
  (destructuring-bind (count value) model
    (window (list (text (format nil "~D" count) :key "count")
                  (choose (list (alternative (layout-pane "wide" value)
                                             :when '(:wide ?view) :name :wide)
                                (alternative (layout-pane "editing" value)
                                             :when '(:fact :mode :edit) :name :editing)
                                (alternative (layout-pane "narrow" value) :name :narrow))
                          :key "layout"))
            :key "w")))

(defun layout-update (model message)
  (destructuring-bind (count value) model
    (cond ((eq message :edit) (values (list (1+ count) value) (set-fact :mode :edit)))
          ((eq message :done) (values (list (1+ count) value) (set-fact :mode nil)))
          ((and (consp message) (eq (first message) :typed)) (list count (second message)))
          (t (list (1+ count) value)))))

(defun layout-program (&key (view #'layout-view) subscriptions)
  (make-program :model (list 0 "draft") :update #'layout-update :view view
                :subscriptions subscriptions))

(defun layout-run (program &rest options)
  (apply #'make-headless-ui program :agent-access :act :view-rules (list +wide-rule+) options))

(defmacro with-layout ((var program &rest options) &body body)
  `(let ((,var (layout-run ,program ,@options)))
     (unwind-protect (progn ,@body)
       (ui-stop ,var))))

(defparameter +layout+ '("w" "layout"))
(defparameter +label+ '("w" "layout" "label"))

(defun layout-label (run)
  (snap-prop run +label+ :string))

(defun the-choice (run)
  "The one choose of the layout program, as UI-CHOICES gives it."
  (let ((choices (ui-choices :run run)))
    (and (null (rest choices)) (first choices))))

;;; ---- the nodes ----

(deftest choose-forms
  (let* ((wide (text "wide"))
         (c (choose (list (alternative wide :when '(:wide ?view) :name :wide)
                          (alternative (text "narrow"))
                          (alternative nil :when '((:fact :mode ?m) (not (:fact :locked t)))))
                    :key "layout")))
    (ok (typep c 'choose))
    (ok (equal '(:wide 1 2) (mapcar #'alternative-name (choose-alternatives c)))
        "a name, or the alternative's index")
    (ok (eq wide (alternative-node (first (choose-alternatives c)))))
    (ok (equal '(:wide ?view) (alternative-when (first (choose-alternatives c)))))
    (ok (null (alternative-when (second (choose-alternatives c)))) "no :when: always eligible")
    (ok (null (alternative-node (third (choose-alternatives c)))) "no node: show nothing")
    (ok (typep (first (choose-alternatives c)) 'alternative))))

(deftest-parametrize choose-checks
    ((reason thunk)
     :ids ("a choose as an alternative's node" "an element that is no alternative"
           "two alternatives of one name" "a name that is no constant"
           "a :when that is no literal" "a :when with a literal that is none"
           "a :when with a variable only a negation binds" "an aggregate in a :when")
     (:alternative (lambda () (alternative (choose (list (alternative (text "a")))))))
     (:alternative (lambda () (choose (list (text "a")))))
     (:alternative (lambda () (choose (list (alternative (text "a") :name :a)
                                            (alternative (text "b") :name :a)))))
     (:alternative (lambda () (alternative (text "a") :name '("a" "b"))))
     (:when (lambda () (alternative (text "a") :when '(42))))
     (:when (lambda () (alternative (text "a") :when '((:wide ?view) 42))))
     (:when (lambda () (alternative (text "a") :when '(not (:wide ?other)))))
     (:when (lambda () (alternative (text "a")
                                    :when '((aggregate :count ?n ?h (:mounted ?h)))))))
  (ok (eq reason (construction-reason thunk))))

(deftest reconcile-does-not-choose
  (ok (eq :choose
          (construction-reason
           (lambda ()
             (reconcile nil (window (list (choose (list (alternative (text "a"))) :key "c"))
                                    :key "w")))))
      "a choice needs a run's facts: RECONCILE alone refuses the tree"))

;;; ---- the choice ----

(deftest first-eligible-alternative
  (let ((p (layout-program)))
    (with-layout (ui p)
      (ok (equal "narrow" (layout-label ui)) "nothing holds: the alternative without :when")
      (ok (integerp (ui-handle ui +layout+)) "the chosen node is mounted under the choose's key")
      (ok (plist-same-p '(:path ("w" "layout") :view :display :chosen :narrow
                          :alternatives (:wide :editing :narrow)
                          :depends ((:fact :mode) (:view-fact :width))
                          :because nil)
                        (the-choice ui))))))

(deftest view-fact-changes-the-choice
  (let ((p (layout-program)))
    (with-layout (ui p)
      (let ((commit (ui-run-commit ui))
            (views (views p))
            (model (ui-model ui))
            (label (ui-handle ui +label+)))
        (ok (eql 800 (ui-set-view-fact ui :display :width 800)))
        (ok (equal "wide" (layout-label ui)))
        (ok (= (1+ commit) (ui-run-commit ui)) "a numbered commit")
        (ok (= views (views p)) "UI-VIEW is not called: the run kept the tree")
        (ok (equal model (ui-model ui)) "nor UI-UPDATE")
        (ok (= 0 (ui-step ui)) "no message was queued")
        (ok (equal (list (list :set label :string "wide")) (last (ui-ops ui) 1))
            "two alternatives of one class are diffed in place: the commit is what differs")
        (ok (equal (list (change (1+ commit) :set +label+ :prop :string :by '((:person "user"))))
                   (ui-changes-since commit :run ui))
            "the change is the display's")
        (ok (eq :wide (getf (the-choice ui) :chosen)))
        (ok (equal '((:view-fact :display :width 800)) (getf (the-choice ui) :because))
            "the base facts the choice stands on")))))

(deftest unchanged-choice-is-no-commit
  (let ((p (layout-program)))
    (with-layout (ui p)
      (ui-set-view-fact ui :display :width 800)
      (let ((commit (ui-run-commit ui))
            (views (views p)))
        (testing "the same value again"
          (ui-set-view-fact ui :display :width 800)
          (ok (= commit (ui-run-commit ui))))
        (testing "a fact the choose reads, and the same choice"
          (ui-set-view-fact ui :display :width 900)
          (ok (= commit (ui-run-commit ui)))
          (ok (equal "wide" (layout-label ui))))
        (testing "a fact no rule reads"
          (ui-set-view-fact ui :display :height 400)
          (ok (= commit (ui-run-commit ui))))
        (ok (= views (views p)) "UI-VIEW was not called once")
        (ok (same-facts-p '((:view-fact :display :width 900) (:view-fact :display :height 400))
                          (ui-view-facts ui)))
        (ok (same-facts-p '((:view-fact :display :width 900) (:view-fact :display :height 400))
                          (ui-view-facts ui :display)))
        (testing "NIL retracts the fact"
          (ok (null (ui-set-view-fact ui :display :width nil)))
          (ok (equal '((:view-fact :display :height 400)) (ui-view-facts ui)))
          (ok (= (1+ commit) (ui-run-commit ui)))
          (ok (equal "narrow" (layout-label ui))))))))

(deftest program-fact-by-command
  (ok (equal '(:fact :mode :edit) (set-fact :mode :edit)))
  (let ((p (layout-program)))
    (with-layout (ui p)
      (let ((commit (ui-run-commit ui)))
        (send-step ui :edit)
        (ok (equal "editing" (layout-label ui)))
        (ok (equal "1" (snap-prop ui '("w" "count") :string)))
        (ok (= (1+ commit) (ui-run-commit ui))
            "the fact of an update is part of its batch: one commit")
        (ok (equal '((:fact :mode :edit)) (ui-facts ui :fact)))
        (ok (equal '((:fact :mode :edit)) (getf (the-choice ui) :because)))
        (testing "the lowest eligible index wins"
          (ui-set-view-fact ui :display :width 800)
          (ok (eq :wide (getf (the-choice ui) :chosen))))
        (testing "NIL retracts"
          (ui-set-view-fact ui :display :width nil)
          (send-step ui :done)
          (ok (null (ui-facts ui :fact)))
          (ok (equal "narrow" (layout-label ui))))))))

(deftest run-key-survives-a-change-of-alternative
  ;; alternatives of two classes: the chosen node is replaced, the editor moves
  (let* ((view (lambda (model)
                 (destructuring-bind (count value) model
                   (declare (ignore count))
                   (window (list (choose (list (alternative (card (list (text "wide" :key "label")
                                                                        (editor value)))
                                                            :when '(:wide ?view) :name :wide)
                                               (alternative (layout-pane "narrow" value) :name :narrow))
                                         :key "layout"))
                           :key "w"))))
         (p (layout-program :view view))
         (editor-path '("w" "layout" (:run-key "editor"))))
    (with-layout (ui p)
      (let ((editor (ui-handle ui editor-path))
            (pane (ui-handle ui +layout+))
            (label (ui-handle ui +label+))
            (commit (ui-run-commit ui))
            (view-id (ui-attach-view ui :id "v")))
        (fire-step ui editor-path :change "typed")
        (ui-set-view-fact ui :display :width 800)
        (ok (eq 'card (snap-class (snap ui "w" "layout"))))
        (ok (/= pane (ui-handle ui +layout+)) "another class: the chosen node is replaced")
        (ok (eql editor (ui-handle ui editor-path)) "the editor both alternatives hold keeps its handle")
        (ok (equal "typed" (snap-prop ui editor-path :value)) "and what was typed")
        (ok (equal '((:id 1 :status :refused :reason :gone))
                   (ui-deliver ui view-id (list (uev 1 label :click :commit commit))))
            "an event against a node of the alternative that left")))))

(deftest headless-view-follows-a-choice
  (let ((p (layout-program)))
    (with-layout (ui p)
      (let ((view (make-headless-view ui :id "v")))
        (ui-set-view-fact ui :display :width 800)
        (ok (= (ui-run-commit ui) (headless-view-commit view)))
        (ok (equal "wide"
                   (cdr (assoc :string (snap-props (find-snapshot (headless-view-snapshot view)
                                                                  +label+))))))))))

(deftest no-eligible-alternative
  (let* ((view (lambda (model)
                 (declare (ignore model))
                 (window (list (choose (list (alternative (text "wide") :when '(:wide ?view)))))
                         :key "w")))
         (p (layout-program :view view))
         (path (list "w" '(choose 0))))
    (with-layout (ui p)
      (ok (null (child-keys ui "w")) "nothing is mounted")
      (ok (plist-same-p (list :path path :view :display :chosen nil :alternatives '(0)
                              :depends '((:view-fact :width)) :because nil)
                        (the-choice ui))
          "a choose without :key has the positional key (choose POSITION)")
      (let ((commit (ui-run-commit ui)))
        (ui-set-view-fact ui :display :width 800)
        (ok (equal (list '(choose 0)) (child-keys ui "w")))
        (ok (equal (list (change (1+ commit) :created path :by '((:person "user"))))
                   (ui-changes-since commit :run ui)))))))

(deftest choices-in-tree-order
  (let* ((view (lambda (model)
                 (declare (ignore model))
                 (window (list (choose (list (alternative (text "a"))) :key "first")
                               (stack (list (choose (list (alternative (text "b") :name :b))
                                                    :key "inner"))
                                      :key "s")
                               (choose (list (alternative (text "c"))) :key "last"))
                         :key "w")))
         (p (layout-program :view view)))
    (with-layout (ui p)
      (ok (equal '(("w" "first") ("w" "s" "inner") ("w" "last"))
                 (mapcar (lambda (choice) (getf choice :path)) (ui-choices :run ui))))
      (ok (equal '(0 :b 0)
                 (mapcar (lambda (choice) (getf choice :chosen)) (ui-choices :run ui))))
      (ok (equal '("first" "s" "last") (child-keys ui "w"))))))

(deftest depends-names-base-facts
  (let* ((view (lambda (model)
                 (declare (ignore model))
                 (window (list (choose (list (alternative (text "a")
                                                          :when '((:fact :mode ?m)
                                                                  (not (:fact :locked t))
                                                                  (:wide ?view)))
                                             (alternative (text "b") :when '(:fact ?name :edit))
                                             (alternative (text "c") :when '(:mounted ?h)))
                                       :key "c"))
                         :key "w")))
         (p (layout-program :view view)))
    (with-layout (ui p)
      (ok (equal '((:fact) (:mounted) (:view-fact :width))
                 (getf (the-choice ui) :depends))
          "a named fact by its name; a variable name covers the relation; rules are read through"))))

;;; ---- rules ----

(deftest view-rules-and-choose-rules
  (let ((p (layout-program)))
    (with-layout (ui p)
      (ok (equal (list +wide-rule+) (ui-run-view-rules ui)))
      (ok (= 2 (length (ui-choose-rules))))
      (ok (equal (ui-choose-rules) (ui-run-choose-rules ui)) "the default choose rules")))
  (testing "choose rules of the run's own: the last eligible alternative"
    (let ((rules '((stack-logic:rule (:outranked ?c ?i) :- (:eligible ?c ?i) (:eligible ?c ?j) (> ?j ?i))
                   (stack-logic:rule (:chosen ?c ?i) :- (:eligible ?c ?i) (not (:outranked ?c ?i)))))
          (p (layout-program)))
      (with-layout (ui p :choose-rules rules)
        (ok (equal rules (ui-run-choose-rules ui)))
        (ui-set-view-fact ui :display :width 800)
        (ok (eq :narrow (getf (the-choice ui) :chosen))))))
  (testing "choose rules see the alternatives a choose has"
    (let ((rules '((stack-logic:rule (:chosen ?c ?i) :- (:alternative ?c ?i) (:fact :pick ?i))))
          (p (layout-program)))
      (with-layout (ui p :choose-rules rules)
        (ok (null (getf (the-choice ui) :chosen)))
        (ok (null (ui-handle ui +layout+)))
        (ok (equal '((:fact :mode) (:fact :pick) (:view-fact :width))
                   (getf (the-choice ui) :depends))
            "what the choose rules read is a dependency, beside the :when literals")))))

;;; ---- views ----

(deftest view-fact-checks
  (let ((p (layout-program)))
    (with-layout (ui p)
      (ok (signals (setf *ul-sink* (ui-set-view-fact ui "nobody" :width 800)) 'ui-unknown-view))
      (ok (signals (setf *ul-sink* (ui-set-view-fact ui :display '(:w) 800)) 'type-error))
      (ok (signals (setf *ul-sink* (ui-set-view-fact ui :display :size '(800 600))) 'type-error)
          "a fact's value is a constant")
      (ok (null (ui-view-facts ui))))))

(deftest facts-of-a-view
  (let* ((any-wide '(stack-logic:rule (:wide :display) :- (:link ?v :connected) (:view-fact ?v :width ?w)
                     (>= ?w 600)))
         (p (layout-program))
         (ui (make-headless-ui p :agent-access :act :view-rules (list any-wide))))
    (unwind-protect
         (let ((view (make-headless-view ui :id "v" :principal '(:person "ada")))
               (commit (ui-run-commit ui)))
           (ok (equal '((:view "v" :full)) (ui-facts ui :view)))
           (ok (equal '((:link "v" :connected)) (ui-facts ui :link)))
           (ok (eql 700 (ui-set-view-fact ui "v" :width 700)))
           (ok (equal '((:view-fact "v" :width 700)) (ui-view-facts ui "v")))
           (ok (null (ui-view-facts ui :display)))
           (ok (equal "wide" (layout-label ui)) "a rule may read any view's facts")
           (ok (equal (list (change (1+ commit) :set +label+ :prop :string
                                                      :by '((:person "ada")) :views '("v")))
                      (ui-changes-since commit :run ui))
               "the change is the reporting view's")
           (ok (same-facts-p '((:link "v" :connected) (:view-fact "v" :width 700))
                             (getf (the-choice ui) :because)))
           (testing "the link is a fact too"
             (headless-view-drop view)
             (ok (equal '((:link "v" :away)) (ui-facts ui :link)))
             (ok (equal "narrow" (layout-label ui)))
             (ok (= (+ 2 commit) (ui-run-commit ui)))
             (headless-view-return view)
             (ok (equal "wide" (layout-label ui))))
           (testing "a view that is given up leaves no fact"
             (headless-view-close view)
             (ok (null (ui-facts ui :view)))
             (ok (null (ui-facts ui :link)))
             (ok (null (ui-view-facts ui)))
             (ok (equal "narrow" (layout-label ui)))))
      (ui-stop ui))))

(deftest view-fact-subscription
  (ok (equal '(:view-fact :width :resized) (view-fact :width :resized)))
  (let* ((seen '())
         (p (make-program :model 0
                          :update (lambda (model message) (push message seen) (1+ model))
                          :view (lambda (model)
                                  (window (list (text (format nil "~D" model) :key "n")) :key "w"))
                          :subscriptions (lambda (model)
                                           (declare (ignore model))
                                           (list (view-fact :width '(:resized "main")))))))
    (with-layout (ui p)
      (ui-set-view-fact ui :display :width 800)
      (ui-set-view-fact ui :display :height 400)
      (ok (= 1 (ui-step ui)) "a program that subscribes gets the fact as a message")
      (ok (equal '((:resized "main" :display 800)) seen))
      (ui-set-view-fact ui :display :width nil)
      (ui-step ui)
      (ok (equal '(:resized "main" :display nil) (first seen)) "and its retraction"))))
