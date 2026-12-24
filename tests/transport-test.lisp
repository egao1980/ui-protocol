(in-package #:ui-protocol/tests)

;;; transport-test (slice UV, .team-solve/task.md; brief: "UV contract",
;;; "Transports"). A view attached with :TRANSPORT is pushed its frames: the
;;; run calls TRANSPORT-FRAME and TRANSPORT-LINK on the UI thread. The other
;;; way a transport hops to the UI thread with UI-CALL and calls UI-DELIVER.
;;; LOCAL-TRANSPORT is the in-process one. Helpers: view-class-test,
;;; quit-frame-test.

(defclass tape-transport (ui-transport)
  ((tape :initform nil :accessor tape)
   (fail :initform nil :accessor tape-fail))
  (:documentation "Records every call, newest first. FAIL true: TRANSPORT-FRAME
signals TEST-FAILURE."))

(defmethod transport-frame ((transport tape-transport) run view kind ops commit)
  (when (tape-fail transport)
    (error 'test-failure))
  (push (list :frame view kind ops commit) (tape transport))
  (push (list :thread (and (eq (bt:current-thread) (ui-run-ui-thread run)) t))
        (tape transport)))

(defmethod transport-link ((transport tape-transport) run view link)
  (declare (ignore run))
  (push (list :link view link) (tape transport)))

(defun tape-items (transport &key clear)
  "The calls recorded, oldest first, without the thread notes."
  (prog1 (remove :thread (reverse (tape transport)) :key #'first)
    (when clear
      (setf (tape transport) nil))))

(deftest transport-is-pushed-its-frames
  (with-desk (run '())
    (let* ((tape (make-instance 'tape-transport))
           (id (ui-attach-view run :transport tape))
           (title (ui-handle run '("main" "title"))))
      (ok (eq tape (ui-view-transport run id)))
      (ok (null (ui-view-transport run (ui-attach-view run))) "a view without one")
      (ok (null (ui-view-transport run "ghost")))
      (ok (equal '((:thread t)) (remove :thread (tape tape) :key #'first :test (complement #'eq)))
          "called on the UI thread")
      (ok (equal `((:link ,id :connected) (:frame ,id :tree ,(ui-ops run) 1))
                 (tape-items tape :clear t))
          "attach: the link, then the whole tree")
      (set-step run :title "A")
      (ok (equal `((:frame ,id :ops ((:set ,title :string "A")) 2)) (tape-items tape :clear t))
          "one frame per commit")
      (send-step run :noop)
      (ok (null (tape-items tape)) "no commit, no frame")
      (ui-view-away run id)
      (set-step run :title "B")
      (ok (equal `((:link ,id :away)) (tape-items tape :clear t))
          "an away view is pushed nothing")
      (ok (eq :connected (ui-view-back run id :commit 2)))
      (ok (equal `((:link ,id :connected) (:frame ,id :ops ((:set ,title :string "B")) 3))
                 (tape-items tape :clear t))
          "back: the link, then what the view misses from the commit it says it has")
      (ui-view-away run id)
      (ui-view-back run id)
      (ok (equal `((:link ,id :away) (:link ,id :connected) (:frame ,id :ops nil 3))
                 (tape-items tape :clear t))
          "no commit named: the run counts from the last frame it handed over")
      (ui-detach-view run id)
      (ok (equal `((:link ,id :detached)) (tape-items tape :clear t)))
      (set-step run :title "C")
      (ok (null (tape-items tape)) "a view given up on is pushed nothing"))))

(deftest transport-view-of-a-subtree-and-a-class
  (with-studio (run '())
    (let* ((tape (make-instance 'tape-transport))
           (panel (ui-attach-view run :transport tape :root '("main" "name")))
           (name (desk-handle run "name")))
      (tape-items tape :clear t)
      (let* ((mini (ui-attach-view run :transport tape :class :compact))
             (items (tape-items tape :clear t))
             (mini-name (created-handle run (fourth (second items)) "name")))
        (ok (equal `(:link ,mini :connected) (first items)))
        (ok (equal (list :frame mini :tree) (subseq (second items) 0 3)))
        (set-step run :name "Ada")
        (ok (equal `((:frame ,panel :ops ((:set ,name :value "Ada")) 2)
                     (:frame ,mini :ops ((:set ,mini-name :value "Ada")) 2))
                   (tape-items tape :clear t))
            "each view its own ops, in attach order")))))

(deftest transport-hears-of-a-timeout
  (with-desk (run '() :away-timeout 5)
    (let* ((tape (make-instance 'tape-transport))
           (id (ui-attach-view run :transport tape)))
      (ui-view-away run id)
      (tape-items tape :clear t)
      (ui-advance run 6)
      (ok (equal `((:link ,id :detached)) (tape-items tape))))))

(deftest transport-hears-of-the-end
  (let* ((run (quitting-desk-run '()))
         (tape (make-instance 'tape-transport))
         (here (ui-attach-view run :transport tape))
         (gone (ui-attach-view run :transport tape))
         (main (ui-handle run '("main"))))
    (ui-view-away run gone)
    (tape-items tape :clear t)
    (send-step run :bye)
    (ok (equal `((:frame ,here :end ((:remove 0 ,main) (:destroy ,main)) 1)
                 (:link ,here :detached)
                 (:link ,gone :detached))
               (tape-items tape))
        "the :END frame of each connected view, then every view is given up")))

(deftest transport-error-and-its-restarts
  (with-desk (run '())
    (let* ((tape (make-instance 'tape-transport))
           (id (ui-attach-view run :transport tape))
           (seen nil))
      (setf (tape-fail tape) t)
      (handler-bind ((ui-transport-error
                       (lambda (c)
                         (setf seen (list (typep c 'ui-error)
                                          (eq run (ui-error-run c))
                                          (eq tape (ui-error-transport c))
                                          (ui-error-view c)
                                          (ui-error-operation c)
                                          (typep (ui-error-cause c) 'test-failure)
                                          (and (find-restart 'detach-view c) t)))
                         (continue c))))
        (set-step run :title "A"))
      (ok (equal (list t t t id 'transport-frame t t) seen))
      (ok (eql 2 (ui-run-commit run)) "the commit stands")
      (ok (eq :connected (ui-view-link run id)) "CONTINUE skips that call")
      (handler-bind ((ui-transport-error (lambda (c) (invoke-restart (find-restart 'detach-view c)))))
        (set-step run :title "B"))
      (ok (eq :detached (ui-view-link run id)) "DETACH-VIEW gives the view up")
      (ok (signals (setf *uv-sink* (ui-attach-view run :transport :pipe)) 'type-error)))))

;;; ---- The in-process transport ----

(deftest local-transport-queues-what-the-run-pushes
  (with-desk (run '())
    (let* ((transport (make-local-transport))
           (id (ui-attach-view run :transport transport)))
      (ok (typep transport 'local-transport))
      (ok (typep transport 'ui-transport))
      (ok (equal `(:link ,id :connected) (local-transport-take transport)))
      (ok (equal (list :frame id :tree (ui-ops run) 1) (local-transport-take transport)))
      (ok (null (local-transport-take transport)) "nothing waits: NIL at once")
      (ui-view-away run id)
      (ok (equal `(:link ,id :away) (local-transport-take transport))))))

;;; A view on another thread: it waits for a frame, then sends an event by
;;; hopping to the UI thread.
(deftest local-transport-serves-a-view-on-another-thread
  (with-desk (run '())
    (let* ((transport (make-local-transport))
           (id (ui-attach-view run :transport transport))
           (name (desk-handle run "name"))
           (title (ui-handle run '("main" "title")))
           (seen (make-instance 'collector)))
      (local-transport-take transport)
      (local-transport-take transport)
      (let ((thread (bt:make-thread
                     (lambda ()
                       (collector-add seen (local-transport-take transport :timeout 10))
                       (collector-add seen
                                      (ui-call (lambda ()
                                                 (ui-deliver run id
                                                             (list (ev 1 name :change
                                                                       :payload '("Ada")))))
                                               :run run :wait t))))))
        (set-step run :title "A")
        (ok (step-until run (lambda () (= 2 (length (collector-items seen))))))
        (bt:join-thread thread))
      (ok (equal (list :frame id :ops `((:set ,title :string "A")) 2)
                 (first (collector-items seen)))
          "the frame, taken on the other thread")
      (ok (equal (list (applied 1)) (second (collector-items seen)))
          "the results of UI-DELIVER, back on the other thread")
      (ui-step run)
      (ok (equal "Ada" (desk-name run))))))

;;; ---- The offline rules of a view's tree, as data ----

(deftest offline-rules-of-a-view
  (with-desk (run '() :offline-rules '((:block :event :click :key-path ("main" "save"))))
    (let ((whole (ui-attach-view run))
          (panel (ui-attach-view run :root '("main" "save")))
          (main (ui-handle run '("main")))
          (save (desk-handle run "save"))
          (name (desk-handle run "name")))
      (ok (equal `((,main :resize :drop) (,save :click :block) (,name :change :queue))
                 (ui-view-offline-rules run whole))
          "each handler of the view's tree, in tree order, with its rule")
      (ok (equal `((,save :click :block)) (ui-view-offline-rules run panel)))
      (ok (signals (setf *uv-sink* (ui-view-offline-rules run "ghost")) 'ui-unknown-view)))))
