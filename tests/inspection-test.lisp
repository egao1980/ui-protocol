(in-package #:ui-protocol/tests)

;;; inspection-test (slice UT, cl-stack#1141; brief: "UT contract"): an
;;; inspection of a run, the snapshot, and that inspecting changes nothing in
;;; the target. This file also holds the helpers of the six UT suites
;;; (stop-test, debugger-window-test, restart-window-test, debugger-seam-test,
;;; tool-gallery-test).
;;;
;;; ui-protocol/debugger (STACK-UI-DEBUGGER) uses only what ui-protocol exports;
;;; so do these tests.

(defvar *ut-sink* nil
  "Where a call under SIGNALS puts its value, so the call cannot be dropped.")

(define-condition ut-boom (error) ()
  (:report "boom"))

;;; ---- The bench: a target that can break in its update and in its view ----

(defvar *bench-broken* t
  "True: the bench's update signals UT-BOOM on the message :BOOM.")

(defvar *bench-view-broken* nil
  "True: the bench's view signals UT-BOOM.")

(defclass bench ()
  ((messages :initform nil :accessor bench-messages)
   (views :initform 0 :accessor bench-views))
  (:documentation "Model (:count N :name STRING). MESSAGES: every message the update
was called with, newest first. VIEWS: how often the view was called."))

(defmethod print-object ((p bench) stream)
  "Without the address: reports print the bench, and a collection moves it (#66)."
  (print-unreadable-object (p stream :type t)))

(defmethod ui-init ((p bench))
  (values (list :count 0 :name "") nil))

(defun bench-fail ()
  "Signal UT-BOOM. A function, so that RESTART-CASE does not tie its restarts to
the condition (CLHS 9.1.4.2.4) and they apply to the run's UI-UPDATE-ERROR too."
  (error 'ut-boom))

(defmethod ui-update ((p bench) model message)
  (push message (bench-messages p))
  (flet ((with-count (n) (list :count n :name (getf model :name))))
    (values (case (if (consp message) (first message) message)
              (:add (with-count (1+ (getf model :count))))
              (:boom (if *bench-broken*
                         (error 'ut-boom)
                         (with-count (+ 100 (getf model :count)))))
              ;; a restart of the update's own, with one argument
              (:ask (restart-case (bench-fail)
                      (use-value (count)
                        :report "Use a count."
                        (with-count count))))
              (:name (list :count (getf model :count) :name (second message)))
              (t model))
            nil)))

(defmethod ui-view ((p bench) model)
  (incf (bench-views p))
  (when *bench-view-broken*
    (error 'ut-boom))
  (window (list (text (format nil "~D" (getf model :count)) :key "count")
                (text-input "name" :key "name" :label "Name" :value (getf model :name)
                                   :on-change :name)
                (button "Add" :key "add" :on-click :add)
                (button "Break" :key "break" :on-click :boom))
          :key "main" :title "Bench"))

(defun bench-run (&rest keys &key (access :read) &allow-other-keys)
  "A headless run of a fresh bench with :AGENT-ACCESS ACCESS (default :read: what a
run has when nobody says otherwise); the other KEYS are MAKE-HEADLESS-UI's."
  (let ((keys (copy-list keys)))
    (remf keys :access)
    (apply #'make-headless-ui (make-instance 'bench)
           :name (unique-run-name "bench") :agent-access access keys)))

(defmacro with-bench ((var &rest keys) &body body)
  "BODY with VAR bound to a BENCH-RUN that is always stopped."
  `(let ((,var (bench-run ,@keys)))
     (unwind-protect (progn ,@body)
       (when (ui-run-live-p ,var)
         (ui-stop ,var)))))

(defun bench-count (run)
  "The count the bench shows."
  (snap-prop run '("main" "count") :string))

(defun ut-print (datum)
  "DATUM as the debugger prints a datum: PRIN1 under standard syntax, the package
KEYWORD."
  (with-standard-io-syntax
    (let ((*package* (find-package :keyword)))
      (prin1-to-string datum))))

(defun plist-keys (plist)
  (loop for key in plist by #'cddr collect key))

(defparameter +snapshot-keys+
  '(:run :state :commit :since :stopped :tree :handles :facts :changes :complete
    :views :view-class :mirrors :view-facts :choices :results :acts :stops)
  "The keys of a snapshot of a live target, in order.")

;;; ---- Attaching ----

(deftest inspection-of-a-run
  (with-bench (run)
    (let ((inspection (ui-inspect run)))
      (ok (typep inspection 'ui-inspection))
      (ok (eq run (ui-inspection-run inspection)))
      (ok (ui-inspection-live-p inspection))
      (ok (null (ui-inspection-windows inspection)) "no tool window yet")
      (ok (null (ui-inspection-stops inspection)))
      (ok (null (ui-inspection-pending inspection)))
      (ok (eq run (ui-inspection-run (ui-inspect (ui-run-name run))))
          "the target may be named"))))

;;; Attaching is one read on the target's :AGENT-ACCESS, as UI-TREE asks it.
(deftest attach-is-denied-without-read-access
  (with-bench (run :access :none)
    (let ((condition (refusal (lambda () (setf *ut-sink* (ui-inspect run))))))
      (ok (equal '(:denied :read nil) (refusal-facts condition))
          "UI-NOT-ACTIONABLE, the action :READ, the reason :DENIED")
      (ok (and condition (ui-error-decision condition)) "the decision says why"))))

;;; ---- The snapshot ----

(deftest snapshot-is-the-public-reads
  (with-bench (run)
    (send-step run :add)
    (let* ((inspection (ui-inspect run))
           (snapshot (ui-inspection-snapshot inspection)))
      (ok (equal +snapshot-keys+ (plist-keys snapshot)) "the keys, in order")
      (ok (equal (ui-run-name run) (getf snapshot :run)))
      (ok (eq :running (getf snapshot :state)))
      (ok (= 2 (ui-run-commit run) (getf snapshot :commit)))
      (ok (eql 0 (getf snapshot :since)))
      (ok (null (getf snapshot :stopped)))
      (ok (equal (ui-tree :run run) (getf snapshot :tree)) "the agent tree")
      (ok (equal (loop for path in '(("main") ("main" "count") ("main" "name")
                                     ("main" "add") ("main" "break"))
                       collect (cons path (ui-handle run path)))
                 (getf snapshot :handles))
          "a handle for every node of the tree, in tree order")
      (ok (equal (ui-facts run) (getf snapshot :facts)))
      (multiple-value-bind (changes current complete) (ui-changes-since 0 :run run)
        (declare (ignore current))
        (ok (equal changes (getf snapshot :changes)))
        (ok (eq complete (getf snapshot :complete))))
      (ok (null (getf snapshot :views)))
      (ok (eq :full (getf snapshot :view-class)))
      (ok (equal '(:full) (getf snapshot :mirrors)))
      (ok (null (getf snapshot :view-facts)))
      (ok (null (getf snapshot :choices)))
      (ok (null (getf snapshot :results)))
      (ok (null (getf snapshot :acts)))
      (ok (null (getf snapshot :stops)))
      (let ((later (ui-inspection-snapshot inspection :since 1)))
        (ok (eql 1 (getf later :since)))
        (ok (equal (ui-changes-since 1 :run run) (getf later :changes))
            ":SINCE is the commit the changes are counted from")))))

(deftest snapshot-shows-views-and-results
  (with-bench (run)
    (let* ((view (make-headless-view run :id "tab" :class :compact :principal "Ada"))
           (applied (headless-view-fire view '("main" "name") :change "Bo"))
           (refused (first (ui-deliver run "tab" '((:id 9 :handle 999 :event :click)))))
           (snapshot (ui-inspection-snapshot (ui-inspect run))))
      (ok (eq :applied (getf applied :status)))
      (ok (eq :gone (getf refused :reason)))
      (ok (equal '((:id "tab" :class :compact :link :connected
                    :principal (:person "Ada") :root nil :transport nil))
                 (getf snapshot :views))
          "UI-VIEWS' plist, then the principal, the root and the transport")
      (ok (equal (list (cons "tab" (list (values (ui-explain run "tab" (getf applied :id)))
                                         (values (ui-explain run "tab" 9)))))
                 (getf snapshot :results))
          "UI-EXPLAIN's plist for each event the run remembers, in order"))))

(defun ut-layout-program ()
  "A program with one CHOOSE that reads a view fact."
  (make-program
   :view (lambda (model)
           (declare (ignore model))
           (window (list (choose (list (alternative (text "wide" :key "x")
                                                    :when '(:wide ?view) :name :wide)
                                       (alternative (text "narrow" :key "x") :name :narrow))
                                 :key "layout"))
                   :key "w" :title "Layout"))))

(defparameter +wide-rules+
  '((rule (:wide ?v) :- (:view-fact ?v :width ?w) (>= ?w 600))))

(defun ut-layout-run (&rest keys)
  (apply #'make-headless-ui (ut-layout-program)
         :name (unique-run-name "layout") :view-rules +wide-rules+ keys))

(deftest snapshot-shows-choices-and-view-facts
  (let ((run (ut-layout-run)))
    (unwind-protect
         (progn
           (ui-set-view-fact run :display :width 800)
           (let ((snapshot (ui-inspection-snapshot (ui-inspect run))))
             (ok (equal (ui-choices :run run) (getf snapshot :choices)))
             (ok (eq :wide (getf (first (getf snapshot :choices)) :chosen)))
             (ok (equal (ui-view-facts run) (getf snapshot :view-facts)))
             (ok (equal '((:view-fact :display :width 800)) (getf snapshot :view-facts)))))
      (ui-stop run))))

(deftest snapshot-of-an-ended-target
  (with-bench (run)
    (let ((inspection (ui-inspect run))
          (name (ui-run-name run)))
      (ui-stop run)
      (ok (equal (list :run name :state :done :commit (ui-run-commit run) :since 0 :stops nil)
                 (ui-inspection-snapshot inspection))
          "the name, the state, the commit, the argument and the stops only"))))

;;; ---- Inspecting does not change what it inspects ----

(deftest inspecting-changes-nothing-in-the-target
  (with-bench (run)
    (let* ((program (ui-run-program run))
           (view (make-headless-view run))
           (commit (ui-run-commit run))
           (facts (ui-facts run))
           (views (ui-views run))
           (model (ui-model run))
           (messages (length (bench-messages program)))
           (view-calls (bench-views program)))
      (ui-ops run :clear t)
      (headless-view-frames view :clear t)
      ;; attach, read, open a tool window, use every panel, follow, close
      (let* ((inspection (ui-inspect run))
             (window (agent-mount (make-debugger inspection :follow 1))))
        (unwind-protect
             (progn
               (ui-inspection-snapshot inspection)
               (ui-inspection-snapshot inspection :since 1)
               (ui-act '("debugger" "bar" "refresh") :click :run window)
               (dolist (panel '("facts" "changes" "views" "choices" "log" "stops" "tree"))
                 (ui-act '("debugger" "panels") :select :value panel :run window))
               (ui-advance window 5)
               (ui-inspection-close inspection))
          (ui-stop window)))
      ;; anything an inspection queued on the target runs now
      (ui-step run)
      (ok (= commit (ui-run-commit run)) "no commit")
      (ok (null (ui-ops run)) "no op")
      (ok (null (headless-view-frames view)) "no frame to a view")
      (ok (equal facts (ui-facts run)) "no fact")
      (ok (equal views (ui-views run)) "no view")
      (ok (eq model (ui-model run)) "the model is the same object")
      (ok (= messages (length (bench-messages program))) "no message to the program")
      (ok (= view-calls (bench-views program)) "no call of the view"))))

;;; ---- Closing ----

(deftest closed-inspection-stops-nothing
  (with-bench (run)
    (let ((inspection (ui-inspect run :on-stop (lambda (inspection stop)
                                                 (ui-choose-restart inspection (getf stop :id) 1)))))
      (ok (ui-inspection-live-p inspection))
      (ui-inspection-close inspection)
      (ok (not (ui-inspection-live-p inspection)))
      (ui-inspection-close inspection)
      (ok (not (ui-inspection-live-p inspection)) "a second close does nothing")
      (ok (signals (with-ui-debugger (inspection)
                     (send-step run :boom))
                   'ui-update-error)
          "the condition passes a closed inspection untouched")
      (ok (null (ui-inspection-stops inspection))))))
