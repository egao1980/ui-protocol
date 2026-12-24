(in-package #:ui-protocol/tests)

;;; quit-frame-test (slice UV, .team-solve/task.md; brief: "UV contract", "The
;;; end of a run"). UD left open what a view is told when its run ends (UD
;;; decision 28). UV: one last frame of kind :END with the ops that empty the
;;; view's tree, then every view is given up. Helpers: view-class-test.

(defun desk-or-quit (model message)
  "The desk's update; the message :BYE quits."
  (if (eq message :bye)
      (values model :quit)
      (desk-update model message)))

(defun quitting-desk-run (model &rest keys)
  "A headless run of the desk whose update is DESK-OR-QUIT."
  (apply #'make-headless-ui
         (make-program :model model :update #'desk-or-quit :view #'desk-view
                       :subscriptions (lambda (model)
                                        (and (getf model :watch) (list (view-event :view)))))
         keys))

(deftest quit-is-the-last-frame
  (let* ((run (quitting-desk-run '()))
         (whole (make-headless-view run))
         (panel (make-headless-view run :root '("main" "name")))
         (away (make-headless-view run))
         (main (ui-handle run '("main")))
         (name (desk-handle run "name")))
    (headless-view-drop away)
    (clear-frames whole panel away)
    (send-step run :bye)
    (ok (ui-quit-p run))
    (ok (eql 1 (ui-run-commit run)) "the quit has no number of its own")
    (ok (equal `((:end ((:remove 0 ,main) (:destroy ,main)) 1)) (headless-view-frames whole))
        "an :END frame: the ops that empty the view's tree, and the run's last commit")
    (ok (equal `((:end ((:remove 0 ,name) (:destroy ,name)) 1)) (headless-view-frames panel))
        "a subtree view: its own root")
    (ok (null (headless-view-frames away)) "an away view is sent nothing")
    (ok (null (headless-view-snapshot whole)))
    (ok (null (headless-view-snapshot panel)))
    (ok (equal '(:detached :detached :detached)
               (mapcar #'headless-view-link (list whole panel away)))
        "the run is over: every view is given up, the away one too")
    (ok (null (ui-views run)))
    (ok (eq :detached (ui-view-link run (headless-view-id whole))))
    (ok (equal '(:end nil 1)
               (multiple-value-list (ui-resync run 1 :view (headless-view-id whole))))
        "a run that has ended answers :END, with no op")
    (ok (equal '(:end nil 1) (multiple-value-list (ui-resync run nil))) "without a view too")
    (ok (equal (list (refused 1 :detached))
               (ui-deliver run (headless-view-id whole) (list (ev 1 name :click)))))))

(deftest quit-of-every-mirror
  (let* ((run (apply #'make-headless-ui
                     (make-instance 'studio :model '() :update #'desk-or-quit :view #'desk-view)
                     '()))
         (mini (make-headless-view run :class :compact))
         (root (created-handle run (second (first (headless-view-frames mini))) "mini")))
    (clear-frames mini)
    (send-step run :bye)
    (ok (equal `((:end ((:remove 0 ,root) (:destroy ,root)) 1)) (headless-view-frames mini))
        "the roots of the view's own mirror")
    (ok (eq :detached (headless-view-link mini)))))

(deftest stop-ends-the-views-too
  (let* ((run (desk-run '()))
         (view (make-headless-view run))
         (main (ui-handle run '("main"))))
    (clear-frames view)
    (ui-stop run)
    (ok (equal `((:end ((:remove 0 ,main) (:destroy ,main)) 1)) (headless-view-frames view)))
    (ok (eq :detached (headless-view-link view)))))

;;; The run's own messages do not follow a quit: no :detach report, no cancel
;;; form. Nothing handles a message after the quit.
(deftest quit-reports-no-detach
  (let* ((run (quitting-desk-run '(:watch t :ask t)))
         (view (make-headless-view run)))
    (ui-step run)
    (ok (equal `((:view :attach ,(headless-view-id view) :full)) (desk-log run)))
    (send-step run :bye)
    (ok (eq :detached (ui-view-link run (headless-view-id view))) "given up")
    (ok (equal `((:view :attach ,(headless-view-id view) :full)) (desk-log run))
        "no :detach message and no cancel form")))
