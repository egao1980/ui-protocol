(in-package #:ui-protocol/tests)

;;; restoration-test: restoration records and the hand-off (slice UL; brief:
;;; "UL contract", "Restoration"). What a view holds apart from the model
;;; (scroll offset, caret, open panel) is kept by the run per view, as data:
;;; an alist of (key-path . state). The run keeps it; it does not interpret it.

(defclass restoring-backend (headless-backend)
  ((calls :initform nil :accessor backend-calls))
  (:documentation "Records BACKEND-VIEW-LINK and BACKEND-VIEW-RESTORATION, newest first."))

(defmethod backend-view-link ((b restoring-backend) run view link)
  (declare (ignore run))
  (push (list :link view link) (backend-calls b))
  (call-next-method))

(defmethod backend-view-restoration ((b restoring-backend) run view record)
  (declare (ignore run))
  (push (list :restoration view record) (backend-calls b))
  (call-next-method))

(defun calls-since (backend)
  "The recorded calls, oldest first; the record starts again."
  (prog1 (reverse (backend-calls backend))
    (setf (backend-calls backend) nil)))

(defun restoring-run (&rest options)
  "-> (values run backend): PANE-PROGRAM on a RESTORING-BACKEND."
  (let ((backend (make-instance 'restoring-backend)))
    (values (apply #'make-headless-ui (pane-program) :backend backend options)
            backend)))

(defparameter +list-path+ '("w" "list"))
(defparameter +name-path+ '("w" "name"))
(defparameter +side-path+ '("w" "side"))

(deftest report-and-read
  (let ((ui (mount (pane-program))))
    (ok (null (ui-restoration ui :display)) "nothing before the first report")
    (ok (equal '((("w" "list") :scroll 120))
               (ui-report-restoration ui :display (list (list* +list-path+ '(:scroll 120)))))
        "a report returns the record")
    (ui-report-restoration ui :display (list (list* +name-path+ '(:caret 3))))
    (ok (equal '((("w" "list") :scroll 120) (("w" "name") :caret 3))
               (ui-restoration ui :display))
        "entries in the order they were first reported")
    (ui-report-restoration ui :display (list (list* +list-path+ '(:selection 2))))
    (ok (equal '((("w" "list") :selection 2) (("w" "name") :caret 3))
               (ui-restoration ui :display))
        "an entry replaces the one of its key path, whole, in its place")
    (ui-report-restoration ui :display (list (list +name-path+)))
    (ok (equal '((("w" "list") :selection 2)) (ui-restoration ui :display))
        "an empty state removes the entry")
    (ui-report-restoration ui :display (list (list* +side-path+ '(:open t))) :replace t)
    (ok (equal '((("w" "side") :open t)) (ui-restoration ui :display))
        ":replace: the report is the record")
    (testing "the record is the run's: a read gives a fresh copy"
      (let ((copy (ui-restoration ui :display)))
        (setf (cdr (first copy)) (list :open nil))
        (ok (equal '((("w" "side") :open t)) (ui-restoration ui :display)))))))

(deftest report-is-no-message
  (let* ((p (pane-program))
         (ui (mount p))
         (views (views p))
         (commit (ui-run-commit ui)))
    (ui-report-restoration ui :display (list (list* +list-path+ '(:scroll 120))))
    (ok (= 0 (ui-step ui)) "no message is queued")
    (ok (= views (views p)) "UI-VIEW is not called")
    (ok (= commit (ui-run-commit ui)) "no commit")))

(deftest-parametrize report-checks-its-entries
    ((entries) :ids ("not a list" "an entry that is no pair" "no key path" "odd state"
                     "a state key that is no keyword" "a state value that is not data")
     (:scroll)
     ('(:scroll))
     ('((nil :scroll 1)))
     ('((("w") :scroll)))
     ('((("w") "scroll" 1)))
     ((list (list '("w") :scroll #'car))))
  (let ((ui (mount (pane-program))))
    (ok (signals (setf *ul-sink* (ui-report-restoration ui :display entries)) 'type-error))
    (ok (null (ui-restoration ui :display)) "nothing was kept")))

(deftest unknown-views
  (let ((ui (mount (pane-program))))
    (ok (signals (setf *ul-sink* (ui-report-restoration ui "nobody" nil)) 'ui-unknown-view)
        "a report names :display or a view of the run")
    (ok (null (ui-restoration ui "nobody")) "a read of a view never seen: no record")
    (ok (null (ui-forget-restoration ui "nobody")))))

(deftest forget
  (let ((ui (mount (pane-program))))
    (ui-report-restoration ui :display (list (list* +list-path+ '(:scroll 120))))
    (ok (eq t (ui-forget-restoration ui :display)))
    (ok (null (ui-restoration ui :display)))
    (ok (null (ui-forget-restoration ui :display)) "NIL when there was none")))

(deftest view-record-outlives-the-view
  (let* ((ui (mount (pane-program)))
         (phone (make-headless-view ui :id "phone")))
    (headless-view-note phone +list-path+ '(:scroll 40))
    (headless-view-note phone +name-path+ '(:caret 2))
    (ok (equal '((("w" "list") :scroll 40) (("w" "name") :caret 2)) (ui-restoration ui "phone")))
    (ok (null (ui-restoration ui :display)) "a record per view")
    (headless-view-close phone)
    (ok (equal '((("w" "list") :scroll 40) (("w" "name") :caret 2)) (ui-restoration ui "phone"))
        "kept after the view is given up, for a hand-off")
    (ok (signals (setf *ul-sink* (ui-report-restoration ui "phone" nil)) 'ui-unknown-view)
        "but a view that is gone reports nothing more")
    (ok (eq t (ui-forget-restoration ui "phone")))
    (ok (null (ui-restoration ui "phone")))))

(deftest hand-off-merges
  (multiple-value-bind (ui backend) (restoring-run)
    (let ((phone (make-headless-view ui :id "phone"))
          (desk (make-headless-view ui :id "desk")))
      (headless-view-note phone +list-path+ '(:scroll 40))
      (headless-view-note phone +name-path+ '(:caret 2))
      (headless-view-note desk +list-path+ '(:scroll 0))
      (headless-view-note desk +side-path+ '(:open t))
      (calls-since backend)
      (let ((merged '((("w" "list") :scroll 40) (("w" "side") :open t) (("w" "name") :caret 2))))
        (ok (equal merged (ui-hand-off ui "phone" "desk"))
            "FROM's entry wins per key path; TO's order, then FROM's new ones")
        (ok (equal merged (ui-restoration ui "desk")))
        (ok (equal (list (list :restoration "desk" merged)) (calls-since backend))
            "the backend is handed TO's record, once")
        (ok (equal merged (headless-view-restoration desk)) "the headless view holds what it was handed"))
      (ok (equal '((("w" "list") :scroll 40) (("w" "name") :caret 2)) (ui-restoration ui "phone"))
          "FROM keeps its record"))))

(deftest hand-off-edges
  (multiple-value-bind (ui backend) (restoring-run)
    (let ((phone (make-headless-view ui :id "phone")))
      (make-headless-view ui :id "desk")
      (calls-since backend)
      (testing "FROM has no record: nothing happens"
        (ok (null (ui-hand-off ui "phone" "desk")))
        (ok (null (ui-restoration ui "desk")))
        (ok (null (calls-since backend))))
      (headless-view-note phone +list-path+ '(:scroll 40))
      (headless-view-close phone)
      (calls-since backend)
      (testing "from a view that is gone, to the display"
        (ok (equal '((("w" "list") :scroll 40)) (ui-hand-off ui "phone" :display)))
        (ok (equal '((("w" "list") :scroll 40)) (ui-restoration ui :display)))
        (ok (equal '((:restoration :display ((("w" "list") :scroll 40)))) (calls-since backend))))
      (testing "TO is a view of the run"
        (ok (signals (setf *ul-sink* (ui-hand-off ui :display "phone")) 'ui-unknown-view))
        (ok (signals (setf *ul-sink* (ui-hand-off ui :display "nobody")) 'ui-unknown-view))))))

(deftest hand-off-command
  (ok (equal '(:hand-off "phone" "desk") (hand-off "phone" "desk")))
  (let* ((ui (mount (make-program
                     :model 0
                     :update (lambda (model message)
                               (declare (ignore message))
                               (values (1+ model) (hand-off "phone" "desk")))
                     :view (lambda (model) (window (list (text (format nil "~D" model) :key "n")) :key "w")))))
         (phone (make-headless-view ui :id "phone")))
    (make-headless-view ui :id "desk")
    (headless-view-note phone +list-path+ '(:scroll 40))
    (send-step ui :move)
    (ok (equal '((("w" "list") :scroll 40)) (ui-restoration ui "desk"))
        "the update's command hands the record over")))

(deftest restoration-option
  (let ((display '((("w" "list") :scroll 7)))
        (tab '((("w" "name") :caret 2))))
    (multiple-value-bind (ui backend)
        (restoring-run :restoration (list (cons :display display) (cons "tab-1" tab)))
      (ok (equal display (ui-restoration ui :display)))
      (ok (equal tab (ui-restoration ui "tab-1")) "a record for a view that has not attached yet")
      (ok (equal (list (list :restoration :display display)) (calls-since backend))
          "the display is handed its record once, after the first mount")
      (testing "a view attaches: its link, then its record"
        (let ((view (make-headless-view ui :id "tab-1")))
          (ok (equal (list '(:link "tab-1" :connected) (list :restoration "tab-1" tab))
                     (calls-since backend)))
          (ok (equal tab (headless-view-restoration view)))))
      (testing "a view without a record is handed none"
        (let ((view (make-headless-view ui :id "tab-2")))
          (ok (equal '((:link "tab-2" :connected)) (calls-since backend)))
          (ok (null (headless-view-restoration view))))))))

(deftest restoration-option-is-checked
  (ok (signals (setf *ul-sink* (make-ui-run (pane-program) (make-instance 'headless-backend)
                                            :restoration '((:display . :scroll))))
               'type-error)))

(deftest reload-and-return-hand-the-record
  (multiple-value-bind (ui backend) (restoring-run)
    (let ((tab (make-headless-view ui :id "tab-1"))
          (record '((("w" "list") :scroll 40))))
      (headless-view-note tab +list-path+ '(:scroll 40))
      (calls-since backend)
      (testing "a reload: the live id attaches again"
        (let ((again (make-headless-view ui :id "tab-1")))
          (ok (equal (list (list :restoration "tab-1" record)) (calls-since backend)))
          (ok (equal record (headless-view-restoration again)))))
      (testing "away and back"
        (headless-view-drop tab)
        (ok (equal '((:link "tab-1" :away)) (calls-since backend)) "nothing is handed to a view that is away")
        (headless-view-return tab)
        (ok (equal (list '(:link "tab-1" :connected) (list :restoration "tab-1" record))
                   (calls-since backend)))))))

(deftest record-follows-a-moved-node
  (let ((ui (mount (pane-program))))
    (ui-report-restoration ui :display
                           (list (list* +left-editor+ '(:caret 3))
                                 (list* (append +left-editor+ '("inner")) '(:scroll 1))
                                 (list* '("w" "left") '(:scroll 9))))
    (send-step ui :swap)
    (ok (equal (list (list* +right-editor+ '(:caret 3))
                     (list* (append +right-editor+ '("inner")) '(:scroll 1))
                     (list* '("w" "left") '(:scroll 9)))
               (ui-restoration ui :display))
        "entries at and under the old path of a re-parented node get its new path")))
