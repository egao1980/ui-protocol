(in-package #:ui-protocol/tests)

;;; subtree-view-test (slice UV, .team-solve/task.md; brief: "UV contract",
;;; "Subtree views"). A view attached with :ROOT, a key path, is shown the
;;; node mounted there as its one root, under the run's handles. Helpers:
;;; view-class-test.

(defun run-node (run key-path)
  "The snapshot of the node at KEY-PATH in the display's tree, or NIL."
  (find-snapshot (ui-snapshot run) key-path))

(deftest subtree-view-shows-one-node
  (with-desk (run '(:name "Ada"))
    (let* ((panel (make-headless-view run :root '("main" "name")))
           (whole (make-headless-view run))
           (name (desk-handle run "name"))
           (frame (first (headless-view-frames panel))))
      (ok (equal '("main" "name") (ui-view-root run (headless-view-id panel))))
      (ok (equal '("main" "name") (headless-view-root panel)))
      (ok (null (ui-view-root run (headless-view-id whole))) "no root: every root of the run")
      (ok (null (headless-view-root whole)))
      (ok (null (ui-view-root run "ghost")) "NIL for a view the run does not have")
      (ok (equal '((:id 1 :class :full :link :connected) (:id 2 :class :full :link :connected))
                 (ui-views run))
          "UI-VIEWS keeps its 0.4.0 plists")
      (ok (equal (list (run-node run '("main" "name"))) (headless-view-snapshot panel))
          "the node at the root is the view's one root")
      (ok (eq :tree (first frame)))
      (ok (= 2 (length (second frame))))
      (ok (equal (list :create name 'text-input) (subseq (first (second frame)) 0 3))
          "the run's handle")
      (ok (equal `(:insert 0 ,name 0) (second (second frame)))
          "inserted under the application")
      (clear-frames panel whole)
      (set-step run :name "Bo")
      (ok (equal `((:ops ((:set ,name :value "Bo")) 2)) (headless-view-frames panel :clear t))
          "an op inside the subtree")
      (set-step run :title "T")
      (ok (equal '((:ops nil 3)) (headless-view-frames panel :clear t))
          "an op outside it: a frame with no op")
      (ok (equal (list (run-node run '("main" "name"))) (headless-view-snapshot panel)))
      (ok (equal (ui-snapshot run) (headless-view-snapshot whole))))))

(deftest subtree-root-comes-and-goes
  (with-desk (run '(:no-save t))
    (let ((view (make-headless-view run :root '("main" "save"))))
      (ok (equal '((:tree nil 1)) (headless-view-frames view :clear t))
          "nothing is mounted at the root: an empty tree, no error")
      (ok (null (headless-view-snapshot view)))
      (set-step run :no-save nil)
      (let ((save (desk-handle run "save"))
            (frames (headless-view-frames view :clear t)))
        (ok (= 1 (length frames)))
        (ok (equal (list :create save 'button) (subseq (first (second (first frames))) 0 3)))
        (ok (equal `(:insert 0 ,save 0) (first (last (second (first frames)))))
            "mounted: its creates, then the insert under the application")
        (ok (equal (list (run-node run '("main" "save"))) (headless-view-snapshot view)))
        (set-step run :no-save t)
        (ok (equal `((:ops ((:remove 0 ,save) (:destroy ,save)) 3))
                   (headless-view-frames view :clear t))
            "removed: the view's root goes")
        (ok (null (headless-view-snapshot view)))
        (ok (eq :connected (headless-view-link view)) "the view stays, and waits")))))

(deftest subtree-view-resyncs
  (with-desk (run '() :commit-history 1)
    (let* ((view (make-headless-view run :root '("main" "name")))
           (id (headless-view-id view))
           (name (desk-handle run "name")))
      (headless-view-drop view)
      (set-step run :name "Bo")
      (ok (equal (list :ops `((:set ,name :value "Bo")) 2)
                 (multiple-value-list (ui-resync run 1 :view id))))
      (set-step run :title "T")
      (set-step run :title "U")
      (headless-view-frames view :clear t)
      (headless-view-return view)
      (let ((frame (first (headless-view-frames view))))
        (ok (eq :tree (first frame)) "beyond the kept commits: the whole subtree")
        (ok (eql 4 (third frame)))
        (ok (equal `(:insert 0 ,name 0) (first (last (second frame))))))
      (ok (equal (list (run-node run '("main" "name"))) (headless-view-snapshot view))))))

;;; A key path of HEADLESS-VIEW-FIRE is one of the view's own tree: from its
;;; root's key.
(deftest subtree-view-events
  (with-desk (run '())
    (let* ((view (make-headless-view run :root '("main" "name")))
           (id (headless-view-id view)))
      (ok (equal '(:id 1 :status :applied) (headless-view-fire view '("name") :change "Ada")))
      (ui-step run)
      (ok (equal "Ada" (desk-name run)))
      (ok (equal (list id) (desk-from run)))
      (ok (equal (list (refused 7 :gone))
                 (ui-deliver run id (list (ev 7 (desk-handle run "save") :click))))
          "a node outside the subtree is not in the view's tree")
      (ok (search "is not in the tree of view" (getf (ui-explain run id 7) :text)))
      (ok (zerop (ui-step run))))))

(deftest subtree-root-is-a-key-path
  (with-desk (run '())
    (ok (signals (setf *uv-sink* (ui-attach-view run :root "main")) 'type-error))
    (ok (signals (setf *uv-sink* (ui-attach-view run :root '("main" . "name"))) 'type-error))
    (ok (null (ui-views run)) "nothing was attached")))

;;; UD: a request is cancelled when a detach leaves no view. UV: when it
;;; leaves no view that shows the request.
(deftest request-shown-by-no-view-left-is-cancelled
  (with-desk (run '(:ask t))
    (let ((whole (make-headless-view run))
          (panel (make-headless-view run :root '("main" "name"))))
      (headless-view-close whole)
      (ui-step run)
      (ok (equal '((:ask-closed :cancelled :detached)) (desk-log run))
          "the view that is left does not show the alert: nobody can answer")
      (ok (eq :connected (headless-view-link panel))))))
