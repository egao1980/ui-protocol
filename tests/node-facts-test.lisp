(in-package #:ui-protocol/tests)

;;; node-facts-test (0.10.0, ui-protocol#47 point 4): facts about a node,
;;; (:node-fact VIEW PATH NAME VALUE), what a choose does with them, and when
;;; they go.

(defparameter +side+ '("w" "side"))

(defun side-view (model)
  "MODEL: :side (the key of the side pane, or NIL), :class (its class), :n."
  (destructuring-bind (&key (side "side") (class :stack) (n 0)) model
    (window (list (text (princ-to-string n) :key "n")
                  (and side
                       (ecase class
                         (:stack (stack (list (text "in" :key "in")) :key side))
                         (:card (card (list (text "in" :key "in")) :key side))))
                  (choose (list (alternative (text "wide" :key "label") :name :wide
                                             :when '((:node-fact ?view "w/side" :width ?w)
                                                     (>= ?w 600)))
                                (alternative (text "narrow" :key "label") :name :narrow))
                          :key "layout"))
            :key "w")))

(defun side-program ()
  (make-program :update (lambda (model message)
                          (declare (ignore model))
                          message)
                :view #'side-view))

(defun side-label (run)
  (getf (first (ui-choices :run run)) :chosen))

(defmacro with-side ((run &rest options) &body body)
  `(let ((,run (make-headless-ui (side-program) :agent-access :act ,@options)))
     (unwind-protect (progn ,@body)
       (ui-stop ,run))))

(deftest node-fact-changes-the-choice
  (with-side (ui)
    (let ((commit (ui-run-commit ui)))
      (ok (eq :narrow (side-label ui)))
      (ok (eql 700 (ui-set-node-fact ui :display +side+ :width 700)))
      (ok (equal '((:node-fact :display "w/side" :width 700)) (ui-node-facts ui)))
      (ok (equal (ui-node-facts ui) (ui-facts ui :node-fact)))
      (ok (eq :wide (side-label ui)))
      (ok (= (1+ commit) (ui-run-commit ui)))
      (let ((choice (first (ui-choices :run ui))))
        (ok (equal '((:node-fact :width)) (getf choice :depends)))
        (ok (equal '((:node-fact :display "w/side" :width 700)) (getf choice :because))))
      (testing "one value per view, node and name"
        (ui-set-node-fact ui :display +side+ :width 500)
        (ok (equal '((:node-fact :display "w/side" :width 500)) (ui-node-facts ui)))
        (ok (eq :narrow (side-label ui))))
      (testing "NIL retracts"
        (ui-set-node-fact ui :display +side+ :width 700)
        (ok (null (ui-set-node-fact ui :display +side+ :width nil)))
        (ok (null (ui-node-facts ui)))
        (ok (eq :narrow (side-label ui)))))))

(deftest unchanged-node-fact-costs-nothing
  (with-side (ui)
    (ui-set-node-fact ui :display +side+ :width 700)
    (let ((commit (ui-run-commit ui)))
      (ui-ops ui :clear t)
      (ok (eql 700 (ui-set-node-fact ui :display +side+ :width 700)))
      (ok (= commit (ui-run-commit ui)))
      (testing "another value that keeps the choice, and a fact no rule reads"
        (ui-set-node-fact ui :display +side+ :width 800)
        (ui-set-node-fact ui :display +side+ :height 10)
        (ok (= commit (ui-run-commit ui)))
        (ok (null (ui-ops ui)))))))

(deftest node-fact-checks
  (with-side (ui)
    (ok (signals (ui-set-node-fact ui :display +side+ :width '(1 2)) 'type-error))
    (ok (signals (ui-set-node-fact ui :display +side+ '(1) 1) 'type-error))
    (ok (signals (ui-set-node-fact ui :display "w/side" :width 1) 'type-error)
        "the subject is a key path")
    (ok (signals (ui-set-node-fact ui "nobody" +side+ :width 1) 'ui-unknown-view))
    (ok (equal '(:missing :node-fact ("w" "nope"))
               (refusal-facts (refusal (lambda ()
                                         (ui-set-node-fact ui :display '("w" "nope")
                                                           :width 1)))))
        "no fact about a node that is not there")
    (ok (null (ui-set-node-fact ui :display '("w" "nope") :width nil))
        "nothing to take back")
    (ok (null (ui-node-facts ui)))
    (ok (off-thread-wrong-p (lambda () (ui-set-node-fact ui :display +side+ :width 1))))
    (ok (off-thread-wrong-p (lambda () (ui-node-facts ui))))
    (let ((name (copy-seq "unit")) (value (copy-seq "px")))
      (ui-set-node-fact ui :display +side+ name value)
      (setf (char name 0) #\X (char value 0) #\X)
      (ok (equal '((:node-fact :display "w/side" "unit" "px")) (ui-node-facts ui))
          "the caller's strings are the caller's")
      (ui-set-node-fact ui :display +side+ "unit" "em")
      (ok (equal '((:node-fact :display "w/side" "unit" "em")) (ui-node-facts ui))))))

;;; ui-protocol#68: the backend asks which chooses read a node's facts, whatever agents may do.
(deftest a-backend-reads-the-choices-of-a-run-closed-to-agents
  (with-side (ui)
    (ok (ui-choices :run ui) "there is a choose")
    (ok (equal (ui-choices :run ui) (ui-run-choices ui)) "what an agent reads")
    (ok (off-thread-wrong-p (lambda () (ui-run-choices ui)))))
  (let ((ui (make-headless-ui (side-program) :agent-access :none)))
    (unwind-protect
         (progn
           (ok (signals (ui-choices :run ui) 'ui-not-actionable) "an agent may not")
           (ok (equal '((:node-fact :width)) (getf (first (ui-run-choices ui)) :depends))))
      (ui-stop ui))))

(deftest node-facts-go-with-the-node
  (dolist (case '((:removed (:side nil))
                  (:rekeyed (:side "other"))
                  (:another-class (:class :card))))
    (destructuring-bind (what model) case
      (testing (string-downcase what)
        (with-side (ui)
          (ui-set-node-fact ui :display +side+ :width 700)
          (ui-set-node-fact ui :display '("w" "side" "in") :width 7)
          (ui-set-node-fact ui :display '("w" "n") :width 1)
          (ok (eq :wide (side-label ui)))
          (send-step ui model)
          (ok (equal '((:node-fact :display "w/n" :width 1)) (ui-node-facts ui))
              "the node's and those below it, and no other")
          (ok (eq :narrow (side-label ui)) "the chooses that read it decide again")
          (send-step ui nil)
          (ok (eq :narrow (side-label ui)) "a node that comes back starts without facts")
          (ok (equal '((:node-fact :display "w/n" :width 1)) (ui-node-facts ui))))))))

(deftest node-facts-stay-with-a-node-that-stays
  (with-side (ui)
    (ui-set-node-fact ui :display +side+ :width 700)
    (send-step ui '(:n 1))
    (ok (equal '((:node-fact :display "w/side" :width 700)) (ui-node-facts ui)))
    (ok (eq :wide (side-label ui)))))

(deftest node-facts-of-a-moved-node
  (with-agent-run (ui (pane-program))
    (ui-set-node-fact ui :display +left-editor+ :width 70)
    (send-step ui :swap)
    (ok (ui-handle ui +right-editor+) "it is the same node, elsewhere")
    (ok (null (ui-node-facts ui)) "a fact names a key path: it is reported again there")
    (ui-set-node-fact ui :display +right-editor+ :width 80)
    (ok (equal (list (list :node-fact :display (ui-path-string +right-editor+) :width 80))
               (ui-node-facts ui)))
    (ui-quit-facts-check ui)))

(deftest node-facts-below-a-moved-node
  (with-agent-run (ui (make-program
                       :model :left
                       :update (lambda (model message) (declare (ignore model)) message)
                       :view (lambda (side)
                               (let ((pane (list (stack (list (text "x" :key "x"))
                                                        :key (run-key :pane)))))
                                 (window (list (stack (and (eq side :left) pane) :key "left")
                                               (stack (and (eq side :right) pane) :key "right"))
                                         :key "w")))))
    (let ((x (list "w" "left" (run-key :pane) "x")))
      (ui-set-node-fact ui :display x :width 5)
      (send-step ui :right)
      (ok (null (ui-handle ui x)))
      (ok (null (ui-node-facts ui)) "its key path is another one too"))))

;;; A choose that reads a fact about a node of its own alternative: the choice
;;; takes the node away, the fact goes with it, and that is all.
(deftest node-fact-of-its-own-alternative-settles
  (with-agent-run (ui (fixed-view
                       (lambda (model)
                         (declare (ignore model))
                         (window (list (choose
                                        (list (alternative (badge "wide" :key "b") :name :wide
                                                                                   :when '(:node-fact ?view "w/x" :width ?w))
                                              (alternative (text "narrow" :key "x") :name :narrow))
                                        :key "x"))
                                 :key "w"))))
    (let ((path (ui-find :run ui :class 'text))
          (commit (ui-run-commit ui)))
      (ok (equal '(("w" "x")) path))
      (ui-set-node-fact ui :display (first path) :width 9)
      (ok (null (ui-node-facts ui)))
      (ok (eq :narrow (side-label ui)))
      (ok (= (+ 2 commit) (ui-run-commit ui)) "there and back, once"))))

;;; ui-protocol#73: a backend that reports a width in each commit.
(defclass reporting-backend (headless-backend)
  ((run :accessor reporting-run)
   (width :initarg :width :accessor reporting-width)
   (commits :initform 0 :accessor reporting-commits)))

(defmethod backend-start :after ((b reporting-backend) run)
  (setf (reporting-run b) run))

(defmethod backend-commit :after ((b reporting-backend))
  (incf (reporting-commits b))
  (let ((run (reporting-run b)))
    (ui-call (lambda ()
               (when (ui-handle run +side+)
                 (ui-set-node-fact run :display +side+ :width (reporting-width b))))
             :run run)))

(deftest node-fact-reported-in-a-commit
  (let ((backend (make-instance 'reporting-backend :width 700)))
    (with-agent-run (ui (make-program
                         :model nil
                         :update (lambda (model message) (declare (ignore model)) message)
                         :view (lambda (shown)
                                 (if shown (side-view '(:n 0)) (window '() :key "w"))))
                        :backend backend)
      (testing "a choose that this commit mounts"
        (send-step ui t)
        (ui-step ui)
        (ok (equal '((:node-fact :display "w/side" :width 700)) (ui-node-facts ui)))
        (ok (eq :wide (side-label ui)) "decided again, with no message"))
      (testing "and then nothing more"
        (let ((commits (reporting-commits backend)))
          (ok (zerop (ui-step ui)))
          (ok (= commits (reporting-commits backend)))))
      (testing "the commit that follows a report may report too"
        (setf (reporting-width backend) 500)
        (ui-set-node-fact ui :display +side+ :width 400)
        (ok (eq :narrow (side-label ui)))
        (ui-step ui)
        (ok (equal '((:node-fact :display "w/side" :width 500)) (ui-node-facts ui)))
        (ok (eq :narrow (side-label ui)))))))

(defun ui-quit-facts-check (run)
  "A run that quits keeps no fact about a node."
  (ui-fire run '("w") :close)
  (ui-step run)
  (ok (ui-quit-p run))
  (ok (null (ui-node-facts run))))

(deftest node-facts-of-two-views
  (with-side (ui)
    (let ((a (make-headless-view ui :id "a" :principal '(:person "ada")))
          (b (make-headless-view ui :id "b")))
      (ui-set-node-fact ui "a" +side+ :width 300)
      (ui-set-node-fact ui "b" +side+ :width 900)
      (ui-set-node-fact ui :display +side+ :width 700)
      (ui-set-node-fact ui "a" '("w" "n") :width 3)
      (ok (= 4 (length (ui-node-facts ui))))
      (ok (same-facts-p '((:node-fact "a" "w/side" :width 300) (:node-fact "a" "w/n" :width 3))
                        (ui-node-facts ui "a")))
      (ok (equal '((:node-fact "a" "w/side" :width 300)) (ui-node-facts ui "a" +side+)))
      (ok (= 3 (length (ui-node-facts ui nil +side+))))
      (headless-view-drop a)
      (ok (= 2 (length (ui-node-facts ui "a"))) "away is not gone")
      (headless-view-close b)
      (ok (null (ui-node-facts ui "b")))
      (ok (= 3 (length (ui-node-facts ui)))))))

(deftest node-facts-leave-with-a-view
  (let* ((any '(stack-logic:rule (:wide :display) :- (:node-fact ?v "w/count" :width ?w)
                (>= ?w 600)))
         (ui (make-headless-ui (layout-program) :view-rules (list any))))
    (unwind-protect
         (let ((view (make-headless-view ui :id "v" :principal '(:person "ada"))))
           (ui-set-node-fact ui "v" '("w" "count") :width 900)
           (ok (equal "wide" (layout-label ui)) "a rule may read any view's facts")
           (headless-view-close view)
           (ok (null (ui-node-facts ui)))
           (ok (equal "narrow" (layout-label ui)) "the chooses that read them decide again"))
      (ui-stop ui))))

(deftest node-facts-of-a-class-view
  (with-studio (run '(:name "Ada"))
    (let ((view (make-headless-view run :class :compact :id "c")))
      (ui-set-node-fact run "c" '("mini" "go") :width 40)
      (ui-set-node-fact run "c" '("mini" "count") :width 20)
      (ok (eq :missing (props-reason (lambda ()
                                       (ui-set-node-fact run :display '("mini" "go") :width 1))))
          "the display is not shown that node")
      (ok (eq :missing (props-reason (lambda () (ui-set-node-fact run "c" '("main") :width 1)))))
      (progn (set-step run :no-go t)
        (ok (equal '((:node-fact "c" "mini/count" :width 20)) (ui-node-facts run))
            "a commit of the class mirror alone"))
      (headless-view-close view)
      (ok (null (ui-node-facts run))))))

(deftest node-facts-of-a-subtree-view
  (with-side (ui)
    (make-headless-view ui :id "s" :root +side+)
    (ok (eql 7 (ui-set-node-fact ui "s" '("w" "side" "in") :width 7)))
    (ok (eq :missing (props-reason (lambda ()
                                     (ui-set-node-fact ui "s" '("w" "n") :width 7))))
        "a node the view is not shown")))
