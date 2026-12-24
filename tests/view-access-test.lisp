(in-package #:ui-protocol/tests)

;;; view-access-test (slice UV, .team-solve/task.md; brief: "UV contract",
;;; "Access per view"). Attaching is the action "read" on the view's root;
;;; each event of a view is its own action on its node. The policy is the
;;; run's :VIEW-ACCESS: a level of AGENT-ACCESS-POLICY or a policy-protocol
;;; policy. The default is :ACT (0.5.0: a view may do everything). Helpers:
;;; view-class-test, outbox-test.

(defun view-policy ()
  (stack-policy:make-policy
   :name "uv-test"
   :rules '((permit :id "anyone-reads" :action "read")
            (forbid :id "save-is-private" :action "read" :resource "main/save")
            (forbid :id "no-kiosks" :action "read" :when (view-class :kiosk))
            (permit :id "typing" :action "change")
            (permit :id "ada-clicks" :action "click" :when (principal "Ada")))))

(defun attach-denial (thunk)
  "Call THUNK -> the UI-VIEW-DENIED it signals, or NIL."
  (handler-case (progn (funcall thunk) nil)
    (ui-view-denied (c) c)))

(deftest view-access-default-is-act
  (with-desk (run '())
    (ok (eq :act (ui-run-view-access run)))
    (ok (eq :read (ui-run-agent-access run)) "agents keep their own level")
    (let ((view (make-headless-view run)))
      (ok (equal '(:id 1 :status :applied) (headless-view-fire view '("main" "save") :click)))))
  (ok (signals (setf *uv-sink* (make-headless-ui (desk) :view-access :write)) 'type-error)))

(deftest view-access-none-refuses-the-attach
  (with-desk (run '() :view-access :none)
    (let ((c (attach-denial (lambda () (ui-attach-view run :id "tab")))))
      (ok (typep c 'ui-view-denied))
      (ok (typep c 'ui-error))
      (ok (eq run (ui-error-run c)))
      (ok (equal "tab" (ui-error-view c)))
      (ok (eq :forbid (stack-policy:decision-effect (ui-error-decision c)))))
    (ok (null (ui-views run)))
    (ok (eq :detached (ui-view-link run "tab")))))

(deftest read-only-view
  (with-desk (run '() :view-access :read)
    (let* ((view (make-headless-view run))
           (id (headless-view-id view)))
      (ok (equal (ui-snapshot run) (headless-view-snapshot view)) "a view may read")
      (ok (equal '(:id 1 :status :refused :reason :denied)
                 (headless-view-fire view '("main" "save") :click)))
      (ok (zerop (ui-step run)) "a refused event queues nothing")
      (ok (search "denied" (getf (ui-explain run id 1) :text)))
      (ok (equal (list (refused 50 :gone)) (ui-deliver run id (list (ev 50 999 :click))))
          ":gone comes first: there is no node to ask the policy about")
      (fire-step run '("main" "save") :click)
      (ok (equal '(:save) (desk-log run))
          "the display is not a view: its events are not asked"))))

(deftest view-access-policy
  (with-desk (run '() :view-access (view-policy))
    (let ((c (attach-denial (lambda () (ui-attach-view run :root '("main" "save"))))))
      (ok (typep c 'ui-view-denied) "the resource of an attach is its root")
      (ok (and c (search "save-is-private"
                         (stack-policy:policy-explain (ui-error-decision c))))))
    (ok (typep (attach-denial (lambda () (ui-attach-view run :class :kiosk))) 'ui-view-denied)
        "the context names the view class")
    (let ((ada (make-headless-view run :principal "Ada"))
          (bo (make-headless-view run :principal "Bo")))
      (ok (equal '(:id 1 :status :applied)
                 (headless-view-fire bo '("main" "name") :change "Bo")))
      (ok (equal '(:id 2 :status :refused :reason :denied)
                 (headless-view-fire bo '("main" "save") :click))
          "no rule permits Bo's click")
      (ok (equal '(:id 1 :status :applied) (headless-view-fire ada '("main" "save") :click))
          "the context names the principal"))))

(deftest view-denied-use-value
  (with-desk (run '() :view-access (view-policy))
    (let ((id (handler-bind ((ui-view-denied (lambda (c) (use-value '("main" "name") c))))
                (ui-attach-view run :root '("main" "save")))))
      (ok (equal '("main" "name") (ui-view-root run id)) "USE-VALUE: another root")
      (ok (eq :connected (ui-view-link run id))))))
