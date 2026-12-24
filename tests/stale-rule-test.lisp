(in-package #:ui-protocol/tests)

;;; stale-rule-test (slice UR, .team-solve/task.md; brief: "UR contract"): the
;;; stale rule of an event (:last-wins, :if-unchanged, :rebase), its defaults
;;; and declarations, the rules as data, the update that refuses, UI-EXPLAIN,
;;; and the headless view's outbox under the rules.
;;; The shelf, UEV, HAS-FACT-P and FACTS-ABOUT are in fact-base-test.

(defun change-name (run view id value &rest keys)
  "VIEW sends a :change of the desk's name field -> the one result."
  (first (ui-deliver run view (list (apply #'uev id (desk-handle run "name") :change
                                           :payload (list value) keys)))))

(defun desk-name (run) (getf (ui-model run) :name))

;;; A program's own wording for a reason of its own rules.
(defmethod ui-refusal-text ((reason (eql :late)) because run)
  (declare (ignore because run))
  "late: the desk takes no changes now")

;;; ---- The default stale rules ----

;;; A connected view's event: the last writer wins (X1, X2).
(deftest connected-view-is-last-wins
  (with-desk (run '())
    (let ((a (ui-attach-view run :principal "Ada"))
          (b (ui-attach-view run :principal "Bo"))
          (name (desk-handle run "name")))
      (ok (equal (applied 1) (change-name run a 1 "Ada" :commit 1)))
      (ui-step run)
      (ok (equal (applied 1) (change-name run b 1 "Bo" :commit 1))
          "made against the commit before Ada's change, and applied all the same")
      (ui-step run)
      (ok (equal "Bo" (desk-name run)))
      (ok (equal `((:changed ,name :value 2 "Bo")) (facts-about run :changed name))))))

;;; An event that waited in an outbox says so (:queued t) and is applied only
;;; if the value it changes was not changed by someone else since its commit.
(deftest queued-event-is-if-unchanged
  (with-desk (run '())
    (let ((a (ui-attach-view run :principal "Ada"))
          (b (ui-attach-view run :principal "Bo")))
      (change-name run b 1 "Bo")
      (ui-step run)
      (ok (equal (refused 1 :stale) (change-name run a 1 "Adele" :commit 1 :queued t))
          "Bo changed the value Ada's event was made against")
      (ok (zerop (ui-step run)) "a refused event queues nothing")
      (ok (equal "Bo" (desk-name run)))
      (ok (equal (applied 2) (change-name run b 2 "Bob" :commit 1 :queued t))
          "the last change is Bo's own: his queued event is not stale")
      (ui-step run)
      (ok (equal "Bob" (desk-name run)))
      (ok (equal (list (applied 2))
                 (ui-deliver run a (list (uev 2 (desk-handle run "save") :click
                                              :commit 1 :queued t))))
          "an event that reports no value has nothing to be unchanged")
      (ok (equal (refused 1 :stale) (change-name run a 1 "Adele" :commit 1 :queued t))
          "at most once: the result remembered"))))

(deftest queued-event-against-a-change-of-the-program
  (with-desk (run '())
    (let ((a (ui-attach-view run :principal "Ada"))
          (name (desk-handle run "name")))
      (set-step run :name "Zed")
      (ok (has-fact-p run `(:changed ,name :value 2 "program")) "a :set op is a change")
      (ok (equal (refused 1 :stale) (change-name run a 1 "Ada" :commit 1 :queued t)))
      (ok (equal (applied 2) (change-name run a 2 "Ada" :commit 2 :queued t))
          "made against the commit that set it: seen")
      (ok (equal (applied 3) (change-name run a 3 "Ada L" :queued t))
          "no :commit: the current one; and the last change is her own")
      (ok (= 2 (ui-step run)))
      (ok (equal "Ada L" (desk-name run))))))

;;; :saw VALUE says what the sender saw. It is compared with the current
;;; value and decides alone: commits can err, a reported value makes no commit.
(deftest saw-is-exact
  (with-desk (run '())
    (let ((a (ui-attach-view run :principal "Ada"))
          (b (ui-attach-view run :principal "Bo")))
      (change-name run b 1 "Bo")
      (ui-step run)
      (ok (= 1 (ui-run-commit run)) "Bo's value made no commit")
      (ok (equal (applied 1)
                 (change-name run a 1 "Ada" :commit 1 :saw "Bo" :queued t))
          "by its commit it would be stale; she saw Bo's value")
      (ui-step run)
      (set-step run :title "Desk 2")
      (ok (equal (refused 2 :stale)
                 (change-name run b 2 "Bob" :commit 2 :saw "Bo" :queued t))
          "by its commit it would pass; the value is Ada's now")
      (ok (equal (applied 3) (change-name run b 3 "Bob" :commit 2 :saw "nope"))
          "a connected view is :last-wins, whatever it saw")
      (ui-step run)
      (ok (equal "Bob" (desk-name run))))))

;;; ---- Declared stale rules ----

(deftest stale-rules-are-declared
  (with-desk (run '())
    (ok (null (ui-run-stale-rules run)) "none by default"))
  (let ((rules '((:last-wins :class text-input)
                 (:if-unchanged :key-path ("main" "name")))))
    (with-desk (run '() :stale-rules rules)
      (let ((a (ui-attach-view run :principal "Ada"))
            (b (ui-attach-view run :principal "Bo")))
        (ok (equal rules (ui-run-stale-rules run)))
        (change-name run b 1 "Bo")
        (ui-step run)
        (ok (equal (refused 1 :stale) (change-name run a 1 "Ada" :commit 1))
            "both match: the strictest wins, also for a connected view"))))
  (with-desk (run '() :stale-rules '((:last-wins :event :change)))
    (let ((a (ui-attach-view run :principal "Ada"))
          (b (ui-attach-view run :principal "Bo")))
      (change-name run b 1 "Bo")
      (ui-step run)
      (ok (equal (applied 1) (change-name run a 1 "Ada" :commit 1 :queued t))
          "a declaration replaces the default")))
  (ok (signals (desk-run '() :stale-rules '((:sometimes))) 'type-error))
  (ok (signals (desk-run '() :stale-rules '(:last-wins)) 'type-error)))

;;; A program excuses an event with a rule of its own: (:excused ID).
(deftest stale-rules-are-data
  (let ((rules (append (ui-event-rules)
                       '((rule (:excused ?e) :- (:author ?e "Ed"))))))
    (with-desk (run '() :event-rules rules)
      (let ((a (ui-attach-view run :principal "Ada"))
            (b (ui-attach-view run :principal "Bo"))
            (ed (ui-attach-view run :principal "Ed")))
        (change-name run b 1 "Bo")
        (ui-step run)
        (ok (equal (refused 1 :stale) (change-name run a 1 "Ada" :commit 1 :queued t)))
        (ok (equal (applied 1) (change-name run ed 1 "Ed" :commit 1 :queued t))
            "an editor's change is never stale: the program's rule")))))

;;; ---- :rebase: the update decides ----

(deftest rebase-asks-the-update
  (with-shelf (run '() :stale-rules '((:rebase :key-path ("main" "take"))))
    (let ((a (ui-attach-view run :principal "Ada"))
          (b (ui-attach-view run :principal "Bo"))
          (take (desk-handle run "take")))
      (ok (equal (list (applied 1))
                 (ui-deliver run a (list (uev 1 take :change :commit 1 :payload '("3"))))))
      (ok (equal '(t) *shelf-trace*) "the update was tried: *UI-SPECULATING*")
      (ok (= 5 (shelf-stock run)) "and what it returned was dropped")
      (ok (= 1 (ui-step run)))
      (ok (= 2 (shelf-stock run)))
      (ok (null (first *shelf-trace*)) "the batch runs it for real")
      (ok (equal (list (refused 1 :invalid))
                 (ui-deliver run b (list (uev 1 take :change :commit 1 :payload '("4")))))
          "the update refused the message: its reason")
      (ok (zerop (ui-step run)))
      (ok (= 2 (shelf-stock run)))
      (ok (equal '((:person "Ada")) (shelf-who run)) "a trial leaves the model alone")
      (ok (equal (list (applied 2) (refused 3 :invalid) (applied 4))
                 (ui-deliver run b (list (uev 2 take :change :payload '("1"))
                                         (uev 3 take :change :payload '("2"))
                                         (uev 4 take :change :payload '("1")))))
          "each event meets the model the ones before it leave")
      (ok (= 2 (ui-step run)))
      (ok (zerop (shelf-stock run)))
      (multiple-value-bind (why proof) (ui-explain run b 3)
        (ok (equal "invalid: the update refused the message" (getf why :text)))
        (ok (member '(:rejected 3 :invalid) (getf why :because) :test #'equal))
        (ok (equal '(:refused 3 50 :invalid) (stack-logic:proof-fact proof)))))))

(deftest update-refuses-in-a-batch
  (with-shelf (run '())
    (fire-step run '("main" "take") :change "9")
    (ok (= 5 (shelf-stock run)) "the message is dropped and the model stays")
    (ok (null (shelf-who run)))
    (ok (null (first *shelf-trace*)) "no trial: the event had no :rebase rule")
    (send-step run '(:set :stock 9))
    (ok (= 9 (shelf-stock run)) "the run goes on"))
  (ok (signals (ui-refuse) 'ui-error) "UI-REFUSE outside an update")
  (ok (null *ui-speculating*)))

;;; ---- UI-EXPLAIN ----

(deftest explain-a-stale-value
  (with-desk (run '())
    (let ((a (ui-attach-view run :principal "Ada"))
          (b (ui-attach-view run :principal "Bo"))
          (name (desk-handle run "name"))
          (text "stale: \"Bo\" changed :value of main/name since commit 1, which the event was made against"))
      (change-name run b 1 "Bo")
      (ui-step run)
      (change-name run a 1 "Adele" :commit 1 :queued t)
      (multiple-value-bind (why proof) (ui-explain run a 1)
        (ok (equal '(:id 1 :status :refused :reason :stale) (subseq why 0 6))
            "the result, then what explains it")
        (ok (equal text (getf why :text)))
        (ok (member `(:changed ,name :value 2 "Bo") (getf why :because) :test #'equal)
            "the facts the refusal rests on")
        (ok (member `(:event 1 ,a ,name :change 1) (getf why :because) :test #'equal))
        (ok (equal "Bo" (getf why :current)) "the value now")
        (ok (equal '(:refused 1 25 :stale) (stack-logic:proof-fact proof))
            "second value: logic-protocol's proof"))
      (change-name run b 2 "Bob")
      (ok (equal '((:id 2 :status :applied :text "applied") nil)
                 (multiple-value-list (ui-explain run b 2))))
      (ok (null (ui-explain run a 99)) "an id the view never sent")
      (ok (null (ui-explain run 77 1)) "a view the run does not have")
      (ui-step run)
      (set-step run :title "Desk 2")
      (ok (equal text (getf (ui-explain run a 1) :text))
          "made when the event was judged, kept with its result")
      (ok (off-thread-wrong-p (lambda () (ui-explain run a 1)))))))

(deftest explain-what-the-sender-saw
  (with-desk (run '())
    (let ((a (ui-attach-view run :principal "Ada")))
      (set-step run :name "Zed")
      (ok (equal (refused 1 :stale) (change-name run a 1 "Ada" :saw "" :queued t)))
      (let ((why (ui-explain run a 1)))
        (ok (equal "stale: :value of main/name is no longer the value the sender saw"
                   (getf why :text)))
        (ok (equal "Zed" (getf why :current)))))))

;;; A case: the desk's model keys to set (each a commit), the event's handle
;;; key (NIL: a handle that was never mounted), the commit it names, the
;;; reason, the rank and the text.
(deftest-parametrize explain-default-reasons
    ((changes key commit reason rank text)
     :ids ("gone" "handler-set" "before-the-kept-commits" "commit-not-reached"
           "disabled" "no-handler")
     ('() nil 1 :gone 10 "gone: node 999 is not mounted")
     ('((:on-save :store)) "save" 1 :stale 20
      "stale: the :click handler of main/save was set in commit 2; the event was made against commit 1")
     ('((:title "2") (:title "3") (:title "4")) "save" 1 :stale 20
      "stale: the event was made against commit 1; the run keeps commits after 2")
     ('() "save" 9 :stale 20
      "stale: the event names commit 9; the run is at commit 1")
     ('((:save-off t)) "save" 2 :disabled 30 "disabled: main/save is disabled")
     ('((:on-save nil)) "save" 2 :no-handler 40
      "no-handler: main/save has no :click handler"))
  (with-desk (run '() :commit-history 2)
    (let ((view (ui-attach-view run))
          (handle (if key (desk-handle run key) 999)))
      (loop for (k v) in changes do (set-step run k v))
      (ok (equal (list (refused 1 reason))
                 (ui-deliver run view (list (uev 1 handle :click :commit commit)))))
      (multiple-value-bind (why proof) (ui-explain run view 1)
        (ok (equal text (getf why :text)))
        (ok (equal (list :refused 1 rank reason) (stack-logic:proof-fact proof)))
        (ok (null (member :current why)) "no value: the event reports none")))))

(deftest explain-a-reason-of-the-program
  (let ((rules (append (ui-event-rules)
                       '((rule (:refused ?e 5 :frozen) :- (:event ?e ?v ?h :click ?c))
                         (rule (:refused ?e 15 :late) :- (:event ?e ?v ?h :change ?c))))))
    (with-desk (run '() :event-rules rules)
      (let ((view (ui-attach-view run))
            (save (desk-handle run "save")))
        (ok (typep #'ui-refusal-text 'generic-function))
        (ui-deliver run view (list (uev 1 save :click)))
        (let ((why (ui-explain run view 1)))
          (ok (eq :frozen (getf why :reason)))
          (ok (eql 0 (search "frozen: " (getf why :text)))
              "the default method: the reason, then the facts")
          (ok (member `(:event 1 ,view ,save :click 1) (getf why :because) :test #'equal)))
        (change-name run view 2 "x")
        (ok (equal "late: the desk takes no changes now" (getf (ui-explain run view 2) :text))
            "a method of the program for its own reason")))))

;;; ---- The headless view ----

(deftest headless-outbox-is-if-unchanged
  (with-desk (run '())
    (let ((ada (make-headless-view run :principal "Ada"))
          (bo (make-headless-view run :principal "Bo")))
      (ok (equal '(:person "Ada") (ui-view-principal run (headless-view-id ada))))
      (headless-view-drop bo)
      (ok (equal '(:id 1 :status :queued) (headless-view-fire bo '("main" "name") :change "Bo")))
      (ok (equal '(:id 1 :status :applied)
                 (headless-view-fire ada '("main" "name") :change "Ada")))
      (ui-step run)
      (ok (equal (list (refused 1 :stale)) (headless-view-return bo))
          "the outbox is sent as :queued: Ada changed the name meanwhile")
      (ok (zerop (ui-step run)))
      (ok (equal "Ada" (desk-name run)))
      (ok (equal "Bo" (view-prop bo "name" :value)) "the view keeps the value it lost with")
      (ok (search "\"Ada\" changed :value of main/name"
                  (getf (ui-explain run (headless-view-id bo) 1) :text)))
      (ok (equal '(:id 2 :status :applied)
                 (headless-view-fire bo '("main" "name") :change "Bo"))
          "back and connected: last wins")
      (ui-step run)
      (ok (equal "Bo" (desk-name run))))))
