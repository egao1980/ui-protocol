(in-package #:ui-protocol/tests)

;;; fact-base-test (slice UR, .team-solve/task.md; brief: "UR contract"): the
;;; run's standing fact base, principals, who changed what, UI-CHANGES-SINCE,
;;; and the UD review follow-ups UR settles (ui-protocol#18).
;;; The shelf and the helpers below serve the other UR suites too. The desk and
;;; EV / APPLIED / REFUSED / DESK-HANDLE come from the UD suites.

;;; ---- The shelf: a program whose update can refuse ----
;;; The model is a plist. (:take "N") takes N from :STOCK (5 at the start) and
;;; refuses, with UI-REFUSE, when there is not that much. (:note S) sets :NOTE,
;;; (:set key value) sets KEY. Every message the model accepted adds
;;; *UI-EVENT-PRINCIPAL*, as it was bound while UI-UPDATE handled it, to :WHO.
;;; *SHELF-TRACE* gets *UI-SPECULATING* of every call of the update, newest
;;; first: the one thing the update does outside its model.

(defvar *shelf-trace* '())

(defun shelf-update (model message)
  (push *ui-speculating* *shelf-trace*)
  (let ((m (copy-list model)))
    (when (consp message)
      (case (first message)
        (:set (setf (getf m (second message)) (third message)))
        (:note (setf (getf m :note) (second message)))
        (:take (let ((n (parse-integer (second message)))
                     (stock (getf m :stock 5)))
                 (when (> n stock)
                   (ui-refuse :invalid))
                 (setf (getf m :stock) (- stock n)
                       (getf m :take) (second message))))))
    (setf (getf m :who) (append (getf m :who) (list *ui-event-principal*)))
    m))

(defun shelf-view (model)
  (window (list (text (format nil "Stock: ~D" (getf model :stock 5)) :key "stock")
                (text-input "take" :key "take" :value (getf model :take "")
                                   :on-change :take)
                (text-input "note" :key "note" :value (getf model :note "")
                                   :on-change :note)
                (button "Restock" :key "restock" :on-click '(:set :stock 5)))
          :key "main"))

(defun shelf-run (model &rest keys)
  "A headless run of the shelf with MODEL; KEYS are MAKE-HEADLESS-UI's."
  (setf *shelf-trace* '())
  (apply #'make-headless-ui
         (make-program :model model :update #'shelf-update :view #'shelf-view)
         keys))

(defmacro with-shelf ((var model &rest keys) &body body)
  "BODY with VAR bound to a SHELF-RUN that is always stopped."
  `(let ((,var (shelf-run ,model ,@keys)))
     (unwind-protect (progn ,@body)
       (ui-stop ,var))))

(defun shelf-stock (run) (getf (ui-model run) :stock 5))
(defun shelf-who (run) (getf (ui-model run) :who))

(defun uev (id handle name &rest keys &key commit payload queued saw)
  "An event as a view sends it, with the UR keys :QUEUED and :SAW."
  (declare (ignore commit payload queued saw))
  (list* :id id :handle handle :event name keys))

(defun has-fact-p (run fact)
  "Is FACT among the facts RUN gives for its relation?"
  (and (member fact (ui-facts run (first fact)) :test #'equal) t))

(defun facts-about (run relation handle)
  "RUN's facts of RELATION whose first argument is HANDLE."
  (remove handle (ui-facts run relation) :key #'second :test-not #'eql))

;;; A logic backend without aggregates (ui-protocol#18, 4).
(defclass plain-logic-backend (logic-backend-datalog:datalog-backend) ())

(defmethod stack-logic:backend-features ((backend plain-logic-backend))
  '(:stratified-negation :incremental))

;;; ---- The fact base ----

(deftest fact-base-follows-the-tree
  (with-desk (run '())
    (let ((save (desk-handle run "save"))
          (name (desk-handle run "name")))
      (ok (equal '((:commit 1)) (ui-facts run :commit)) "the facts of one relation")
      (ok (equal '((:kept 0)) (ui-facts run :kept)))
      (ok (has-fact-p run `(:mounted ,save)))
      (ok (has-fact-p run `(:enabled ,save)))
      (ok (equal `((:handler ,save :click)) (facts-about run :handler save)))
      (ok (equal `((:handler ,name :change)) (facts-about run :handler name)))
      (ok (equal `((:handler-set ,save :click 1)) (facts-about run :handler-set save)))
      (ok (equal (ui-facts run) (stack-logic:sort-facts (ui-facts run)))
          "every fact, in logic-protocol's order")
      (ok (not (eq (ui-facts run) (ui-facts run))) "a fresh list")
      (set-step run :save-off t)
      (ok (equal '((:commit 2)) (ui-facts run :commit)) "the base follows each commit")
      (ok (not (has-fact-p run `(:enabled ,save))))
      (ok (has-fact-p run `(:mounted ,save)))
      (set-step run :no-save t)
      (ok (not (has-fact-p run `(:mounted ,save))) "a removed node leaves the base")
      (ok (null (facts-about run :handler save)))
      (ok (null (facts-about run :changed save)))
      (set-step run :save-off nil)
      (ok (equal '((:commit 3)) (ui-facts run :commit)) "a batch without ops is not a commit")
      (set-step run :no-save nil)
      (let ((again (desk-handle run "save")))
        (ok (/= save again) "mounted again under a new handle")
        (ok (has-fact-p run `(:mounted ,again)))
        (ok (has-fact-p run `(:enabled ,again)))
        (ok (equal `((:handler ,again :click)) (facts-about run :handler again)))
        (ok (equal `((:handler-set ,again :click 4)) (facts-about run :handler-set again)))))))

;;; (:changed HANDLE PROP N AUTHOR): the last change of a prop, one fact per
;;; author of that commit. An older change of the same prop is not kept.
(deftest fact-base-keeps-the-last-change
  (with-desk (run '() :commit-history 2)
    (let ((save (desk-handle run "save")))
      (ok (null (ui-facts run :changed)) "a first mount changes nothing")
      (set-step run :save-label "A")
      (ok (equal `((:changed ,save :label 2 "program")) (ui-facts run :changed))
          "the program's own message: the principal \"program\"")
      (set-step run :save-label "B")
      (set-step run :save-label "C")
      (ok (equal `((:changed ,save :label 4 "program")) (ui-facts run :changed)))
      (ok (equal '((:kept 2)) (ui-facts run :kept)))
      (ok (null (facts-about run :handler-set save))
          "UD's handler facts stay as they were: they leave with their commit"))))

(deftest fact-base-query
  (with-desk (run '())
    (let ((save (desk-handle run "save")))
      (ok (equal '(((?n . :click))) (ui-query run `(:handler ,save ?n)))
          "logic-protocol answers on the base and the run's event rules")
      (ok (null (ui-query run '(:refused ?e ?rank ?reason))) "no event: nothing refused")
      (ok (equal '(((?reason . :gone)))
                 (ui-query run '(:refused 1 10 ?reason)
                           :assume '((:event 1 9 999 :click 1))))
          ":assume adds facts for this one read")
      (ok (null (ui-query run '(:refused ?e ?rank ?reason))) "and leaves the base alone"))))

(deftest fact-base-is-read-on-the-ui-thread
  (with-desk (run '())
    (ok (off-thread-wrong-p (lambda () (ui-facts run))))
    (ok (off-thread-wrong-p (lambda () (ui-query run '(:commit ?n)))))))

;;; ---- Principals ----

(deftest view-principals
  (with-desk (run '())
    (let ((a (ui-attach-view run :principal "Ada"))
          (b (ui-attach-view run :principal '(:agent "scribe")))
          (c (ui-attach-view run)))
      (ok (equal '(:person "Ada") (ui-view-principal run a)) "a string names a person")
      (ok (equal '(:agent "scribe") (ui-view-principal run b)))
      (ok (equal '(:person "view-3") (ui-view-principal run c)) "the default: the view itself")
      (ok (null (ui-view-principal run 99)) "a view the run does not have")
      (ok (has-fact-p run '(:principal "Ada" :person)))
      (ok (has-fact-p run '(:principal "scribe" :agent)))
      (ok (has-fact-p run '(:principal "view-3" :person)))
      (ok (has-fact-p run '(:principal "program" :program)))
      (ok (equal (list (list :id a :class :full :link :connected)
                       (list :id b :class :full :link :connected)
                       (list :id c :class :full :link :connected))
                 (ui-views run))
          "UI-VIEWS keeps its 0.4.0 plists")
      (ui-detach-view run a)
      (ok (null (ui-view-principal run a)))
      (ok (has-fact-p run '(:principal "Ada" :person))
          "a principal outlives its view: its changes are still attributed"))
    (ok (signals (ui-attach-view run :principal 7) 'type-error))
    (ok (signals (ui-attach-view run :principal '(:robot "x")) 'type-error)
        "the kinds are :person and :agent")))

(deftest event-principal-in-update
  (with-shelf (run '() :agent-access :act)
    (let ((a (ui-attach-view run :principal "Ada"))
          (note (desk-handle run "note")))
      (ok (null *ui-event-principal*) "NIL outside UI-UPDATE")
      (ui-deliver run a (list (uev 1 note :change :payload '("a"))))
      (ui-step run)
      (fire-step run '("main" "note") :change "b")
      (ui-act '("main" "note") :change :value "c" :run run)
      (let ((*ui-agent* "scribe"))
        (ui-act '("main" "note") :change :value "d" :run run))
      (send-step run '(:note "e"))
      (ok (equal '((:person "Ada") (:person "user") (:agent "agent") (:agent "scribe")
                   (:program "program"))
                 (shelf-who run))
          "a view's principal; the backend's own display; the agent; the program itself")
      (ok (null *ui-event-principal*))
      (ok (has-fact-p run '(:principal "scribe" :agent)) "an agent that acted is a principal")
      (ok (has-fact-p run '(:principal "user" :person))))))

;;; ---- Who changed what ----

(deftest changes-are-attributed
  (with-shelf (run '())
    (let ((a (ui-attach-view run :principal "Ada"))
          (take (desk-handle run "take"))
          (stock (desk-handle run "stock")))
      (ok (equal (list (applied 1))
                 (ui-deliver run a (list (uev 1 take :change :payload '("3"))))))
      (ok (has-fact-p run `(:changed ,take :value 2 "Ada"))
          "a reported value is a change of the commit being made")
      (ok (= 1 (ui-run-commit run)))
      (ui-step run)
      (ok (= 2 (ui-run-commit run)))
      (ok (has-fact-p run `(:changed ,stock :string 2 "Ada"))
          "the ops of a commit belong to the principals of its batch")
      (fire-step run '("main" "restock") :click)
      (ok (equal `((:changed ,stock :string 3 "user")) (facts-about run :changed stock))
          "the last change replaces the one before")
      (send-step run '(:set :stock 9))
      (ok (equal `((:changed ,stock :string 4 "program")) (facts-about run :changed stock))))))

(deftest changes-of-a-batch-with-several-principals
  (with-shelf (run '())
    (let ((a (ui-attach-view run :principal "Ada"))
          (b (ui-attach-view run :principal "Bo"))
          (take (desk-handle run "take"))
          (stock (desk-handle run "stock")))
      (ui-deliver run a (list (uev 1 take :change :payload '("1"))))
      (ui-deliver run b (list (uev 1 take :change :payload '("2"))))
      (ok (equal `((:changed ,take :value 2 "Bo")) (facts-about run :changed take))
          "reported values: the last one")
      (ok (= 2 (ui-step run)))
      (ok (equal `((:changed ,stock :string 2 "Ada") (:changed ,stock :string 2 "Bo"))
                 (facts-about run :changed stock))
          "one reconcile for both messages: the op is both principals'"))))

;;; ---- UI-CHANGES-SINCE ----

(defun change (commit kind path &key prop (by '((:program "program"))) views)
  "One entry of UI-CHANGES-SINCE."
  (append (list :commit commit :change kind :path path)
          (and prop (list :prop prop))
          (list :by by :views views)))

(deftest changes-since
  (with-shelf (run '())
    (let ((a (ui-attach-view run :principal "Ada")))
      (ok (equal '(nil 1 t) (multiple-value-list (ui-changes-since 1 :run run)))
          "(values changes current complete-p)")
      (send-step run '(:set :stock 7))
      (ok (equal (list (list (change 2 :set '("main" "stock") :prop :string)) 2 t)
                 (multiple-value-list (ui-changes-since 1 :run run))))
      (ui-deliver run a (list (uev 1 (desk-handle run "take") :change :payload '("3"))))
      (ok (equal (list (change 3 :echo '("main" "take") :prop :value
                                 :by '((:person "Ada")) :views (list a)))
                 (ui-changes-since 2 :run run))
          "a reported value shows at once, under the number of the commit being made")
      (ui-step run)
      (ok (equal (list (list (change 2 :set '("main" "stock") :prop :string)
                             (change 3 :echo '("main" "take") :prop :value
                                     :by '((:person "Ada")) :views (list a))
                             (change 3 :set '("main" "stock") :prop :string
                                     :by '((:person "Ada")) :views (list a)))
                       3 t)
                 (multiple-value-list (ui-changes-since 1 :run run)))
          "in commit order; in a commit the reported values, then its ops")
      (ok (equal '(nil 3 t) (multiple-value-list (ui-changes-since 3 :run run)))))))

(deftest changes-since-names-created-and-removed-subtrees
  (with-desk (run '())
    (set-step run :no-save t)
    (set-step run :ask t)
    (ok (equal (list (change 2 :removed '("main" "save"))
                     (change 3 :created '("main" "ask")))
               (ui-changes-since 1 :run run))
        "a removed node keeps the key path it had")
    (ok (equal (list (change 3 :created '("main" "ask"))) (ui-changes-since 2 :run run)))))

(deftest changes-since-beyond-the-kept-commits
  (with-desk (run '() :commit-history 1)
    (set-step run :title "Desk 2")
    (set-step run :title "Desk 3")
    (ok (equal '(nil 3 nil) (multiple-value-list (ui-changes-since 1 :run run)))
        "the run cannot tell: read the tree again")
    (ok (equal (list (list (change 3 :set '("main" "title") :prop :string)) 3 t)
               (multiple-value-list (ui-changes-since 2 :run run))))))

(deftest changes-since-is-a-read
  (with-desk (run '() :agent-access :none)
    (ok (signals (ui-changes-since 1 :run run) 'ui-not-actionable)
        "it needs read access, as UI-TREE does"))
  (with-desk (run '() :name "changes-since-by-name")
    (ok (equal '(nil 1 t)
               (multiple-value-list (ui-changes-since 1 :run "changes-since-by-name")))
        "a run designator, as for UI-TREE; :read is the default access")))

;;; ---- ui-protocol#18: the UD review follow-ups ----

;;; 1. An id is never used again in a run (UD decision 2), an explicit one
;;; included: the results of the old view are gone, so a view that came back
;;; under its old id could be applied twice.
(deftest given-up-view-id-is-not-attached-again
  (with-desk (run '())
    (let ((a (ui-attach-view run :id "a")))
      (ui-detach-view run a)
      (ok (signals (ui-attach-view run :id "a") 'ui-unknown-view))
      (ok (null (ui-views run)))
      (let ((id (handler-bind ((ui-unknown-view (lambda (c) (use-value "b" c))))
                  (ui-attach-view run :id "a"))))
        (ok (equal "b" id) "USE-VALUE: another id")
        (ok (eq :connected (ui-view-link run "b")))
        (ok (eq :detached (ui-view-link run "a")))))))

;;; 4. The event rules need aggregates: said when the run is made, by name.
(deftest run-needs-a-backend-with-aggregates
  (let ((stack-logic:*logic-backend* (make-instance 'plain-logic-backend)))
    (ok (signals (desk-run '()) 'ui-error))
    (let ((text (handler-case (progn (desk-run '()) "")
                  (ui-error (c) (string-downcase (princ-to-string c))))))
      (ok (search ":aggregates" text) "the condition names the feature"))))

;;; 5. As built in 0.4.0, now written down: a send brings an away view back,
;;; an empty one too.
(deftest empty-deliver-brings-an-away-view-back
  (with-desk (run '())
    (let ((view (ui-attach-view run)))
      (ui-view-away run view)
      (ok (null (ui-deliver run view '())))
      (ok (eq :connected (ui-view-link run view))))))
