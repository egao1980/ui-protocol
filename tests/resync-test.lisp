(in-package #:ui-protocol/tests)

;;; resync-test (slice UD, .team-solve/task.md "Commits and resync"; brief:
;;; "UD contract"): commits are numbered per run, UI-TREE / UI-ACT / UI-WATCH
;;; report the number, UI-RESYNC answers a view that says which commit it has
;;; with the ops since or with the whole tree, and a headless view follows.

(defun built-tree (ops)
  "The tree OPS build from nothing, as OP-TREE gives it."
  (op-tree (apply-ops (make-op-table) ops)))

;;; ---- Commit numbers ----

(deftest commits-are-numbered
  (let ((run (make-ui-run (desk) (make-instance 'headless-backend))))
    (unwind-protect
         (progn
           (ok (eql 0 (ui-run-commit run)) "0 before the first mount")
           (ui-run-start run)
           (ok (eql 1 (ui-run-commit run)) "the first mount is commit 1")
           (set-step run :title "A")
           (ok (eql 2 (ui-run-commit run)))
           (set-step run :title "A")
           (send-step run :noop)
           (fire-step run '("main" "save") :click)
           (ok (eql 2 (ui-run-commit run)) "a batch without ops is not a commit")
           (set-step run :no-save t)
           (ok (eql 3 (ui-run-commit run)))
           (multiple-value-bind (result status) (call-with-deadline (lambda () (ui-run-commit run)))
             (ok (and (eq :ok status) (eql 3 result)) "readable from any thread")))
      (ui-stop run))))

(deftest tree-carries-the-commit
  (with-desk (run '())
    (multiple-value-bind (tree commit) (ui-tree :run run)
      (ok (equal '("main") (getf (first tree) :path)))
      (ok (eql 1 commit) "the second value: the commit the tree shows"))
    (set-step run :title "A")
    (multiple-value-bind (node commit) (ui-tree :run run :root '("main" "title"))
      (ok (equal "A" (getf node :name)))
      (ok (eql 2 commit) "with :ROOT too"))))

(deftest act-returns-the-commit
  (let ((ui (gallery-run :counter :act)))
    (unwind-protect
         (multiple-value-bind (plist commit) (ui-act '("main" "inc") :click :run ui)
           (ok (equal '(:ops 2 :changed (("main" "count") ("main" "dec")) :closed nil) plist)
               "the 0.3.0 plist, unchanged")
           (ok (eql 2 commit) "the second value: the run's commit after the action")
           (ok (eql 2 (ui-run-commit ui))))
      (ui-stop ui))))

(deftest watch-with-the-commit
  (let* ((ui (gallery-run :counter))
         (numbered (make-instance 'collector))
         (plain (make-instance 'collector))
         (token (ui-watch (lambda (commit) (collector-add numbered commit)) :run ui :commit t))
         (plain-token (ui-watch (lambda (commit) (collector-add plain commit)) :run ui)))
    (unwind-protect
         (progn
           (fire-step ui '("main" "inc") :click)
           (fire-step ui '("main" "inc") :click)
           (ok (wait-until (lambda () (and (= 2 (length (collector-items numbered)))
                                           (= 2 (length (collector-items plain)))))))
           (ok (equal '((:ops 2 :changed (("main" "count") ("main" "dec")) :closed nil :commit 2)
                        (:ops 1 :changed (("main" "count")) :closed nil :commit 3))
                      (collector-items numbered))
               ":COMMIT T: the plist ends with the commit's number")
           (ok (equal '((:ops 2 :changed (("main" "count") ("main" "dec")) :closed nil)
                        (:ops 1 :changed (("main" "count")) :closed nil))
                      (collector-items plain))
               "without it: the 0.3.0 plist")
           (ok (ui-unwatch token))
           (ok (ui-unwatch plain-token)))
      (ui-stop ui))))

;;; ---- UI-RESYNC ----

(deftest resync-with-the-ops-since
  (with-desk (run '())
    (ui-ops run :clear t)
    (set-step run :title "A")
    (let ((second (ui-ops run)))
      (set-step run :no-save t)
      (let ((both (ui-ops run)))
        (ok (equal (list :ops both 3) (multiple-value-list (ui-resync run 1)))
            "the ops of every commit since, in order, and the current commit")
        (ok (equal (list :ops (nthcdr (length second) both) 3)
                   (multiple-value-list (ui-resync run 2))))
        (ok (equal '(:ops () 3) (multiple-value-list (ui-resync run 3)))
            "a view that is current gets no ops")))))

(deftest resync-with-the-whole-tree
  (with-desk (run '() :commit-history 2)
    (let ((first-mount (ui-ops run)))
      (multiple-value-bind (kind ops commit) (ui-resync run nil)
        (ok (eq :tree kind) "a view with nothing gets the whole tree")
        (ok (equal first-mount ops) "as the ops of a first mount, with the run's handles")
        (ok (eql 1 commit))))
    (set-step run :title "A")
    (set-step run :title "B")
    (set-step run :no-save t)
    (fire-step run '("main" "name") :change "Zed")
    (ok (eql 4 (ui-run-commit run)))
    (multiple-value-bind (kind ops commit) (ui-resync run 1)
      (ok (eq :tree kind) "commit 2 is no longer kept: the whole tree")
      (ok (eql 4 commit))
      (ok (loop for op in ops always (member (first op) '(:create :insert)))
          "creates and inserts only")
      (ok (member (list :insert 0 (ui-handle run '("main")) 0) ops :test #'equal))
      (let ((name (find (desk-handle run "name") ops :key #'second)))
        (ok (eq :create (first name)))
        (ok (equal "Zed" (cdr (assoc :value (fourth name))))
            "the props are the current ones, echoed values included"))
      ;; the same tree as every op since the start builds, but for the echoed value
      (let ((tree (built-tree (subst-if '(:value . "") (lambda (x) (equal x '(:value . "Zed"))) ops))))
        (ok (equal (built-tree (ui-ops run)) tree) "the tree the run shows now")))
    (ok (eq :ops (ui-resync run 2)) "commits 3 and 4 are kept")
    (ok (eq :tree (ui-resync run 99)) "a commit this run never made")
    (ok (equal '(:ops () 4) (multiple-value-list (ui-resync run 4))))))

(deftest resync-keeps-no-commits
  (with-desk (run '() :commit-history 0)
    (set-step run :title "A")
    (ok (eq :tree (ui-resync run 1)))
    (ok (equal '(:ops () 2) (multiple-value-list (ui-resync run 2)))))
  (ok (signals (desk-run '() :commit-history -1) 'type-error))
  (ok (signals (desk-run '() :away-timeout 0) 'type-error) "a timeout is a positive real, or NIL"))

;;; ---- A headless view follows the run ----

(deftest view-follows-the-commits
  (with-desk (run '())
    (let ((view (make-headless-view run :class :compact)))
      (ok (typep view 'headless-view))
      (ok (eql 1 (headless-view-id view)))
      (ok (eq :compact (headless-view-class view)))
      (ok (equal '((:id 1 :class :compact :link :connected)) (ui-views run)) "attached")
      (ok (equal (list (list :tree (ui-ops run) 1)) (headless-view-frames view))
          "attach: one frame (kind ops commit) with the whole tree")
      (ok (eql 1 (headless-view-commit view)))
      (ok (equal (ui-snapshot run) (headless-view-snapshot view)) "the view's own tree")
      (headless-view-frames view :clear t)
      (ui-ops run :clear t)
      (set-step run :title "A")
      (ok (equal (list (list :ops (ui-ops run) 2)) (headless-view-frames view))
          "connected: one frame per commit, with its ops")
      (ok (eql 2 (headless-view-commit view)))
      (ok (equal (ui-snapshot run) (headless-view-snapshot view)))
      (send-step run :noop)
      (ok (= 1 (length (headless-view-frames view))) "no commit, no frame")
      (ok (equal "custom" (headless-view-id (make-headless-view run :id "custom")))))))

(deftest view-resyncs-on-return
  (with-desk (run '())
    (let ((view (make-headless-view run))
          (before (ui-snapshot run)))
      (headless-view-frames view :clear t)
      (headless-view-drop view)
      (ui-ops run :clear t)
      (set-step run :title "A")
      (set-step run :no-save t)
      (ok (null (headless-view-frames view)) "an away view is sent nothing")
      (ok (eql 1 (headless-view-commit view)))
      (ok (equal before (headless-view-snapshot view)) "it keeps its last tree")
      (ok (null (headless-view-return view)) "an empty outbox: no results")
      (ok (equal (list (list :ops (ui-ops run) 3)) (headless-view-frames view))
          "it said it has commit 1: the ops since")
      (ok (eql 3 (headless-view-commit view)))
      (ok (equal (ui-snapshot run) (headless-view-snapshot view)))
      (headless-view-drop view)
      (headless-view-return view)
      (ok (equal '(:ops () 3) (second (headless-view-frames view)))
          "nothing changed meanwhile: a frame without ops"))))

(deftest view-resyncs-with-the-whole-tree
  (with-desk (run '() :commit-history 1)
    (let ((view (make-headless-view run)))
      (headless-view-drop view)
      (set-step run :title "A")
      (set-step run :no-save t)
      (headless-view-frames view :clear t)
      (headless-view-return view)
      (let ((frame (first (headless-view-frames view))))
        (ok (eq :tree (first frame)) "the run no longer has the commits between")
        (ok (eql 3 (third frame))))
      (ok (eql 3 (headless-view-commit view)))
      (ok (equal (ui-snapshot run) (headless-view-snapshot view))
          "either way the view ends on the current commit"))))
