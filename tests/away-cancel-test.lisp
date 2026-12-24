(in-package #:ui-protocol/tests)

;;; away-cancel-test (slice UD, .team-solve/task.md "Giving up on a view";
;;; brief: "UD contract"): away is for ever unless the run has :AWAY-TIMEOUT;
;;; the timeout runs on the backend's clock; a view given up on is reported
;;; as :detach, and when no view is left the pending requests (an ALERT with
;;; :ON-CLOSE, a FILE-CHOOSER with :ON-CANCEL) get the cancel form of their
;;; message.

(defparameter +asking+ '(:watch t :ask t :pick t :note t)
  "A desk that reports its views and shows an alert with :ON-CLOSE, a file
chooser with :ON-CANCEL and an alert without :ON-CLOSE.")

(defparameter +cancels+ '((:ask-closed :cancelled :detached)
                          (:pick-cancelled 1 :cancelled :detached))
  "The cancel forms of +ASKING+, in tree order.")

(deftest away-is-for-ever-by-default
  (with-desk (run +asking+)
    (let ((view (make-headless-view run)))
      (headless-view-drop view)
      (ui-advance run 1000000)
      (ui-step run)
      (ok (eq :away (ui-view-link run (headless-view-id view))))
      (ok (eq :away (headless-view-link view)))
      (ok (equal '((:view :attach 1 :full) (:view :away 1 :full)) (desk-log run))
          "no :detach, no cancel"))))

(deftest away-timeout-gives-the-view-up
  (with-desk (run +asking+ :away-timeout 30)
    (ok (eql 30 (ui-run-away-timeout run)))
    (let ((view (make-headless-view run)))
      (headless-view-drop view)
      (ui-advance run 29)
      (ok (eq :away (ui-view-link run 1)) "not yet")
      (ui-advance run 1)
      (ok (eq :detached (ui-view-link run 1)) "the away period passed on the backend's clock")
      (ok (eq :detached (headless-view-link view)) "the view's side follows")
      (ok (null (ui-views run)))
      (ok (equal (list* '(:view :attach 1 :full) '(:view :away 1 :full) '(:view :detach 1 :full)
                        +cancels+)
                 (desk-log run))
          ":detach, then the cancel form of each pending request, in tree order")
      (progn (ui-advance run 100) (ui-step run))
      (ok (= 5 (length (desk-log run))) "once"))))

(deftest back-before-the-timeout-keeps-the-view
  (with-desk (run +asking+ :away-timeout 30)
    (let ((view (make-headless-view run)))
      (headless-view-drop view)
      (ui-advance run 20)
      (headless-view-return view)
      (ui-advance run 20)
      (ok (eq :connected (ui-view-link run 1)) "back in time: the timeout is off")
      (headless-view-drop view)
      (ui-advance run 29)
      (ok (eq :away (ui-view-link run 1)) "away again: the period starts again")
      (ui-advance run 1)
      (ok (eq :detached (ui-view-link run 1)))
      (ok (equal +cancels+ (last (desk-log run) 2))))))

(deftest closing-the-last-view-cancels
  (with-desk (run +asking+)
    (let ((view (make-headless-view run)))
      (ok (eq :detached (headless-view-close view)))
      (ok (eq :detached (headless-view-link view)))
      (ok (eq :detached (ui-view-link run 1)))
      (ui-step run)
      (ok (equal (list* '(:view :attach 1 :full) '(:view :detach 1 :full) +cancels+)
                 (desk-log run))
          "a view closed on purpose is given up on at once")
      (ok (equal '(nil nil nil nil) (desk-from run)))
      ;; the alert is still shown: the next time no view is left, it is cancelled again
      (headless-view-close (make-headless-view run))
      (ui-step run)
      (ok (equal (list* '(:view :attach 2 :full) '(:view :detach 2 :full) +cancels+)
                 (nthcdr 4 (desk-log run)))))))

(deftest requests-wait-while-a-view-is-left
  (with-desk (run '(:ask t))
    (let ((a (make-headless-view run))
          (b (make-headless-view run)))
      (headless-view-close a)
      (ui-step run)
      (ok (null (desk-log run)) "another view can still answer")
      (headless-view-drop b)
      (ui-step run)
      (ok (null (desk-log run)) "an away view keeps its place: nothing is cancelled yet")
      (headless-view-close b)
      (ui-step run)
      (ok (equal '((:ask-closed :cancelled :detached)) (desk-log run))
          "the last view is given up on: the model does not wait for ever"))))

(deftest run-without-views-cancels-nothing
  (with-desk (run '(:ask t) :away-timeout 5)
    (ui-advance run 100)
    (ok (null (desk-log run)) "a run nobody attached to waits as in 0.3.0")
    (fire-step run '("main" "ask") :close)
    (ok (equal '(:ask-closed) (desk-log run)))))

(deftest outbox-of-a-view-given-up-on
  (with-desk (run '() :away-timeout 10)
    (let ((view (make-headless-view run)))
      (headless-view-drop view)
      (headless-view-fire view '("main" "save") :click)
      (ui-advance run 10)
      (ok (equal (list (refused 1 :detached)) (headless-view-return view))
          "too late: every queued event is refused, :detached")
      (ok (eq :detached (headless-view-link view)) "and the view stays given up on")
      (ok (null (ui-views run)))
      (ok (zerop (ui-step run)))
      (ok (null (desk-log run))))))
