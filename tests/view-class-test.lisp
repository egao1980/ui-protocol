(in-package #:ui-protocol/tests)

;;; view-class-test (slice UV, .team-solve/task.md; brief: "UV contract",
;;; "Mirrors and view classes"). A mirror per view class in use, one handle
;;; sequence and one commit number per run, a frame for every view at every
;;; commit, events and facts of a class's nodes. This file also has the
;;; helpers of the seven UV suites. The desk (view-link-test) is the program
;;; that has no view class of its own.

(defvar *uv-sink* nil
  "Where a call under SIGNALS puts its value, so the call cannot be dropped.")

;;; ---- The studio: the desk, with a view of its own for the class :compact ----

(defclass studio (test-program) ()
  (:documentation "The desk's update and view, plus a tree for :compact."))

(defmethod ui-view-classes ((program studio))
  '(:compact))

(defun studio-compact-view (model)
  (window (remove nil
                  (list (text-input "name" :key "name" :value (getf model :name "")
                                           :on-change :name)
                        (text (princ-to-string (getf model :count 0)) :key "count")
                        (unless (getf model :no-go)
                          (button "Go" :key "go" :on-click :go))))
          :key "mini"))

(defmethod ui-view-as ((program studio) model (class (eql :compact)))
  (studio-compact-view model))

(defun studio (&optional model)
  (make-instance 'studio :model model :update #'desk-update :view #'desk-view))

(defun studio-run (model &rest keys)
  "A headless run of the studio with MODEL; KEYS are MAKE-HEADLESS-UI's."
  (apply #'make-headless-ui (studio model) keys))

(defmacro with-studio ((var model &rest keys) &body body)
  "BODY with VAR bound to a STUDIO-RUN that is always stopped."
  `(let ((,var (studio-run ,model ,@keys)))
     (unwind-protect (progn ,@body)
       (ui-stop ,var))))

(defun view-value (view key-path prop)
  "PROP of the node at KEY-PATH in VIEW's own tree."
  (cdr (assoc prop (snap-props (find-snapshot (headless-view-snapshot view) key-path)))))

(defun created-handle (run ops key)
  "The handle among those OPS create whose node is keyed KEY."
  (find key (created-handles ops) :key (lambda (handle) (ui-handle-key run handle))
                                  :test #'equal))

(defun clear-frames (&rest views)
  (dolist (view views)
    (headless-view-frames view :clear t)))

;;; ---- The program's side ----

(deftest view-classes-of-a-program
  (ok (null (ui-view-classes (desk))) "none of its own by default")
  (ok (equal '(:compact) (ui-view-classes (studio))))
  (let ((model '(:title "T")))
    (ok (equal (tree-shape (desk-view model))
               (tree-shape (ui-view-as (desk model) model :compact)))
        "the default UI-VIEW-AS is UI-VIEW, whatever the class")
    (ok (equal (tree-shape (studio-compact-view model))
               (tree-shape (ui-view-as (studio model) model :compact))))))

(deftest run-has-a-view-class
  (with-desk (run '())
    (ok (eq :full (ui-run-view-class run)) "the default")
    (ok (equal '(:full) (ui-run-mirrors run))))
  (let ((run (studio-run '() :view-class :compact)))
    (unwind-protect
         (progn
           (ok (eq :compact (ui-run-view-class run)))
           (ok (equal '(:compact) (ui-run-mirrors run)))
           (ok (equal '("mini") (mapcar #'snap-key (ui-snapshot run)))
               "the display shows the tree of the run's class"))
      (ui-stop run)))
  (ok (signals (setf *uv-sink* (make-headless-ui (desk) :view-class "full")) 'type-error)))

;;; ---- Mirrors ----

;;; UD's rule stands for a class the program does not list: the class is a
;;; label, and the view is shown the run's own mirror.
(deftest unlisted-class-shares-the-mirror-of-the-run
  (with-studio (run '())
    (let ((view (make-headless-view run :class :monitor)))
      (ok (equal '(:full) (ui-run-mirrors run)))
      (ok (equal (list (list :tree (ui-ops run) 1)) (headless-view-frames view)))
      (ok (equal (ui-snapshot run) (headless-view-snapshot view))))))

(deftest listed-class-gets-a-mirror
  (with-studio (run '(:name "Ada"))
    (let* ((primary (created-handles (ui-ops run)))
           (view (make-headless-view run :class :compact))
           (frame (first (headless-view-frames view))))
      (ok (equal '(:full :compact) (ui-run-mirrors run)) "the run's class first")
      (ok (eql 1 (ui-run-commit run)) "a new mirror is no commit")
      (ok (eq :tree (first frame)))
      (ok (eql 1 (third frame)))
      (ok (and (created-handles (second frame))
               (null (intersection primary (created-handles (second frame)))))
          "handles are the run's: one sequence for every mirror")
      (ok (equal '("mini") (mapcar #'snap-key (headless-view-snapshot view))))
      (ok (equal "Ada" (view-value view '("mini" "name") :value)))
      (ok (equal '("main") (mapcar #'snap-key (ui-snapshot run)))
          "the display keeps the run's class")
      (ok (equal primary (created-handles (ui-ops run))) "and is given no op")
      (ok (equal "mini" (ui-handle-key run (created-handle run (second frame) "mini")))
          "UI-HANDLE-KEY answers for a handle of any mirror"))))

(deftest views-of-one-class-share-its-mirror
  (with-studio (run '())
    (let* ((one (make-headless-view run :class :compact))
           (two (make-headless-view run :class :compact)))
      (ok (equal (headless-view-frames one) (headless-view-frames two))
          "the same tree, under the same handles")
      (headless-view-close one)
      (ok (equal '(:full :compact) (ui-run-mirrors run)) "a view of the class is left")
      (headless-view-close two)
      (ok (equal '(:full) (ui-run-mirrors run))
          "the last view of the class is given up on: its mirror goes")
      (ok (eql 1 (ui-run-commit run)) "and that is no commit"))))

;;; ---- Commits and frames ----

;;; One number per run. A batch is a commit when any mirror has ops, and every
;;; connected view is owed a frame for it: its own ops, or none.
(deftest one-commit-number-for-every-mirror
  (with-studio (run '())
    (let* ((full (make-headless-view run))
           (mini (make-headless-view run :class :compact))
           (mini-name (created-handle run (second (first (headless-view-frames mini))) "name")))
      (clear-frames full mini)
      (ui-ops run :clear t)
      (set-step run :name "Ada")
      (ok (eql 2 (ui-run-commit run)) "both trees show the name: one commit")
      (ok (equal (list (list :ops (ui-ops run) 2)) (headless-view-frames full))
          "the class of the run: the display's ops")
      (ok (equal `((:ops ((:set ,mini-name :value "Ada")) 2)) (headless-view-frames mini))
          "the other class: the ops of its own mirror")
      (clear-frames full mini)
      (ui-ops run :clear t)
      (set-step run :count 5)
      (ok (eql 3 (ui-run-commit run)) "only the compact tree shows the count: a commit all the same")
      (ok (null (ui-ops run)) "no op for the display")
      (ok (equal '((:ops nil 3)) (headless-view-frames full))
          "a frame with no op: the view is on commit 3")
      (ok (eql 3 (headless-view-commit full)))
      (ok (equal "5" (view-value mini '("mini" "count") :string)))
      (clear-frames full mini)
      (set-step run :title "T")
      (ok (eql 4 (ui-run-commit run)))
      (ok (equal '((:ops nil 4)) (headless-view-frames mini)) "and the other way round")
      (send-step run :noop)
      (ok (= 1 (length (headless-view-frames mini))) "no commit, no frame"))))

(deftest resync-of-a-view
  (with-studio (run '())
    (let* ((mini (ui-attach-view run :class :compact))
           (tree (multiple-value-list (ui-resync run nil :view mini)))
           (name (created-handle run (second tree) "name")))
      (ok (eq :tree (first tree)))
      (ok (eql 1 (third tree)))
      (set-step run :name "Ada")
      (set-step run :title "T")
      (ok (equal (list :ops `((:set ,name :value "Ada")) 3)
                 (multiple-value-list (ui-resync run 1 :view mini)))
          "the ops of the view's own mirror since the commit it has")
      (ok (equal (list :ops `((:set ,(desk-handle run "name") :value "Ada")
                              (:set ,(ui-handle run '("main" "title")) :string "T"))
                       3)
                 (multiple-value-list (ui-resync run 1)))
          "without a view: the mirror of the run, as in 0.5.0")
      (ok (signals (setf *uv-sink* (ui-resync run 1 :view "ghost")) 'ui-unknown-view)))))

;;; ---- Events and facts ----

(deftest events-of-a-class-view
  (with-studio (run '())
    (let ((full (make-headless-view run))
          (mini (make-headless-view run :class :compact :principal "Bo")))
      (ok (equal '(:id 1 :status :applied) (headless-view-fire mini '("mini" "go") :click)))
      (ui-step run)
      (ok (equal '(:go) (desk-log run)))
      (ok (equal (list (headless-view-id mini)) (desk-from run)) "*UI-EVENT-VIEW*")
      (ok (equal (list (refused 99 :gone))
                 (ui-deliver run (headless-view-id mini)
                             (list (ev 99 (desk-handle run "save") :click))))
          "a node of another mirror is not in the view's tree")
      (ok (equal '(:id 2 :status :applied)
                 (headless-view-fire mini '("mini" "name") :change "Bo")))
      (ui-step run)
      (ok (equal "Bo" (view-value full '("main" "name") :value))
          "another class learns a value through the model")
      (ok (equal "Bo" (snap-prop run '("main" "name") :value))))))

(deftest facts-of-every-mirror
  (with-studio (run '())
    (let* ((mini (make-headless-view run :class :compact))
           (go-handle (created-handle run (second (first (headless-view-frames mini))) "go")))
      (ok (integerp go-handle))
      (ok (has-fact-p run `(:mounted ,go-handle)))
      (ok (has-fact-p run `(:handler ,go-handle :click)))
      (ok (has-fact-p run `(:mirror ,go-handle :compact)))
      (ok (not (has-fact-p run `(:mirror ,(desk-handle run "save") :full)))
          "a node of the run's own mirror has no :mirror fact")
      (set-step run :no-go t)
      (ok (not (has-fact-p run `(:mounted ,go-handle))) "the base follows every mirror")
      (set-step run :no-go nil)
      (headless-view-close mini)
      (ok (null (ui-facts run :mirror)) "the mirror went, and its facts with it"))))
