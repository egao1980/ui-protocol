(in-package #:ui-protocol/tests)

;;; view-link-test (slice UD, .team-solve/task.md "Views and links"; brief:
;;; "UD contract"): the views of a run, their ids, classes and link states,
;;; the transitions, the VIEW-EVENT subscription, the backend notice, and that
;;; a run nobody attached a view to is the 0.3.0 run.
;;; The desk and the helpers below serve the other UD suites too.

;;; ---- The desk: one program for the UD suites ----
;;; The model is a plist. (:set key value) sets KEY and is not logged. Every
;;; other message is appended to :LOG, and *UI-EVENT-VIEW* as it was bound
;;; while UI-UPDATE handled it to :FROM; (:name v) also sets :NAME.

(defun desk-update (model message)
  (let ((m (copy-list model)))
    (cond ((and (consp message) (eq (first message) :set))
           (setf (getf m (second message)) (third message)))
          (t
           (when (and (consp message) (eq (first message) :name))
             (setf (getf m :name) (second message)))
           (setf (getf m :log) (append (getf m :log) (list message))
                 (getf m :from) (append (getf m :from) (list *ui-event-view*)))))
    m))

(defun desk-view (model)
  (window (remove nil
                  (list (text (getf model :title "Desk") :key "title")
                        (unless (getf model :no-save)
                          (button (getf model :save-label "Save") :key "save"
                                  :on-click (getf model :on-save :save)
                                  :enabled (not (getf model :save-off))))
                        (text-input "name" :key "name" :value (getf model :name "")
                                           :on-change :name)
                        (when (getf model :ask)
                          (alert "Sure?" :key "ask" :buttons '(("Yes" . :yes))
                                         :on-close :ask-closed))
                        (when (getf model :pick)
                          (file-chooser :key "pick" :on-choose :picked
                                        :on-cancel '(:pick-cancelled 1)))
                        (when (getf model :note)
                          (alert "Note" :key "note" :buttons '(("OK" . :ok))))))
          :key "main" :on-resize :resized))

(defun desk (&optional model)
  "The desk program starting with MODEL (a plist). :WATCH true subscribes to
(view-event :view)."
  (make-program :model model :update #'desk-update :view #'desk-view
                :subscriptions (lambda (model)
                                 (and (getf model :watch) (list (view-event :view))))))

(defun desk-run (model &rest keys)
  "A headless run of the desk with MODEL; KEYS are MAKE-HEADLESS-UI's."
  (apply #'make-headless-ui (desk model) keys))

(defmacro with-desk ((var model &rest keys) &body body)
  "BODY with VAR bound to a DESK-RUN that is always stopped."
  `(let ((,var (desk-run ,model ,@keys)))
     (unwind-protect (progn ,@body)
       (ui-stop ,var))))

(defun desk-log (run) (getf (ui-model run) :log))
(defun desk-from (run) (getf (ui-model run) :from))

(defun set-step (run key value)
  "One batch that sets KEY of the desk's model to VALUE."
  (send-step run (list :set key value)))

(defun off-thread-wrong-p (thunk)
  "True when THUNK, called on another thread, signals UI-WRONG-THREAD."
  (multiple-value-bind (result status)
      (call-with-deadline
       (lambda () (handler-case (progn (funcall thunk) :no-error)
                    (ui-wrong-thread () :signalled))))
    (and (eq :ok status) (eq :signalled result))))

;;; ---- A run without views ----

(deftest run-without-views
  (with-desk (run '())
    (ok (null (ui-views run)) "a run started the 0.3.0 way has no view")
    (ok (eq :detached (ui-view-link run 1)) "an id the run does not have is :detached")
    (ok (null (ui-run-away-timeout run)) "away is for ever by default")
    (ok (null *ui-event-view*) "no view outside a view's message")
    (fire-step run '("main" "save") :click)
    (ok (equal '(:save) (desk-log run)))
    (ok (equal '(nil) (desk-from run)) "an event of the backend itself names no view")))

;;; A backend written for 0.3.0 has no BACKEND-VIEW-LINK method: the default
;;; method does nothing, and the run goes on as before.
(deftest views-on-a-backend-that-knows-none
  (let* ((backend (make-instance 'engine-backend))
         (run (ui-run-start (make-ui-run (counter-window-program) backend))))
    (unwind-protect
         (progn
           (ok (null (ui-views run)))
           (let ((view (ui-attach-view run)))
             (ok (eql 1 view))
             (ok (eq :away (ui-view-away run view)))
             (ok (eq :connected (ui-view-back run view)))
             (ok (eq :detached (ui-detach-view run view))))
           (ui-send :inc run)
           (ok (= 1 (ui-run-step run)))
           (ok (= 1 (ui-model run))))
      (ui-stop run))))

;;; ---- Ids and classes ----

(deftest view-ids-and-classes
  (with-desk (run '())
    (ok (eql 1 (ui-attach-view run)) "the default id: the smallest positive integer not used yet")
    (ok (eql 2 (ui-attach-view run :class :compact)))
    (ok (equal "phone" (ui-attach-view run :id "phone" :class :compact)) "an id of the view's own")
    (ok (equal '((:id 1 :class :full :link :connected)
                 (:id 2 :class :compact :link :connected)
                 (:id "phone" :class :compact :link :connected))
               (ui-views run))
        "UI-VIEWS: one plist per view, in attach order; the default class is :full")
    (ok (eq :connected (ui-view-link run "phone")))
    (ui-detach-view run 2)
    (ok (eql 3 (ui-attach-view run)) "an id is never used again in a run")
    (ok (equal '(1 "phone" 3) (mapcar (lambda (view) (getf view :id)) (ui-views run))))))

;;; ---- Link states ----

(deftest view-link-transitions
  (with-desk (run '())
    (let ((view (ui-attach-view run)))
      (ok (eq :connected (ui-view-link run view)))
      (ok (eq :away (ui-view-away run view)) "the new link state")
      (ok (eq :away (ui-view-link run view)))
      (ok (equal '((:id 1 :class :full :link :away)) (ui-views run)))
      (ok (null (ui-view-away run view)) "already away: NIL, nothing changes")
      (ok (eq :connected (ui-view-back run view)))
      (ok (null (ui-view-back run view)) "already connected: NIL")
      (ok (eq :connected (ui-view-link run view)))
      (ui-view-away run view)
      (ok (eq :detached (ui-detach-view run view)) "an away view can be closed")
      (ok (eq :detached (ui-view-link run view)))
      (ok (null (ui-views run)) "a view the run gave up on is forgotten"))))

(deftest attach-of-a-live-id-is-back
  (with-desk (run '(:watch t))
    (ui-attach-view run :id "tab" :class :compact)
    (ui-view-away run "tab")
    (ok (equal "tab" (ui-attach-view run :id "tab")) "a view that attaches again under its id")
    (ok (equal '((:id "tab" :class :compact :link :connected)) (ui-views run))
        "is the same view, back; it keeps its class")
    (ok (equal "tab" (ui-attach-view run :id "tab")) "connected already: nothing changes")
    (ui-step run)
    (ok (equal '((:view :attach "tab" :compact) (:view :away "tab" :compact)
                 (:view :back "tab" :compact))
               (desk-log run))
        "reported as :back, once")))

(deftest unknown-view
  (with-desk (run '())
    (let ((view (ui-attach-view run)))
      (ui-detach-view run view)
      (dolist (operation (list #'ui-view-away #'ui-view-back #'ui-detach-view))
        (let ((c (handler-case (progn (funcall operation run view) nil)
                   (ui-unknown-view (c) c))))
          (ok (typep c 'ui-unknown-view) "a view the run gave up on is unknown")
          (ok (typep c 'ui-error))
          (ok (and c (eql view (ui-error-view c))) "it carries the view id")
          (ok (and c (eq run (ui-error-run c))) "and the run"))))
    (ok (signals (ui-view-away run "never") 'ui-unknown-view))
    (ok (null (ui-views run)))))

;;; ---- VIEW-EVENT ----

(deftest view-event-shape
  (ok (equal '(:view-event :view) (view-event :view)))
  (ok (equal '(:view-event (:link 1)) (view-event '(:link 1)))))

(deftest view-events-are-messages
  (with-desk (run '(:watch t))
    (let ((view (ui-attach-view run :class :compact)))
      (ok (null (desk-log run)) "queued like any message: nothing before the batch")
      (ok (= 1 (ui-step run)))
      (ui-view-away run view)
      (ui-view-away run view)
      (ui-step run)
      (ui-view-back run view)
      (ui-step run)
      (ui-detach-view run view)
      (ui-step run)
      (ok (equal `((:view :attach ,view :compact) (:view :away ,view :compact)
                   (:view :back ,view :compact) (:view :detach ,view :compact))
                 (desk-log run))
          "kind, view id and class are appended; a transition that changes nothing is silent")
      (ok (equal '(nil nil nil nil) (desk-from run))
          "a link report is the run's message, not an event of the view"))))

(deftest view-events-need-the-subscription
  (with-desk (run '())
    (let ((view (ui-attach-view run)))
      (ui-view-away run view)
      (ok (zerop (ui-step run)) "not subscribed: no message")
      (set-step run :watch t)
      (ui-view-back run view)
      (ui-step run)
      (ok (equal `((:view :back ,view :full)) (desk-log run))
          "subscribed later: the transitions from then on"))))

(deftest view-event-appends-to-a-list-message
  (let ((run (make-headless-ui
              (make-program :subscriptions (lambda (model)
                                             (declare (ignore model))
                                             (list (view-event '(:link "x"))))))))
    (unwind-protect
         (progn
           (ui-attach-view run :id "a")
           (ui-step run)
           (ok (equal '((:link "x" :attach "a" :full)) (ui-model run))))
      (ui-stop run))))

;;; ---- The backend notice ----

(defclass link-recording-backend (headless-backend)
  ((links :initform nil :accessor recorded-links))
  (:documentation "Records (view link ui-thread-p) of every BACKEND-VIEW-LINK call."))

(defmethod backend-view-link ((backend link-recording-backend) run view link)
  (push (list view link (eq (bt:current-thread) (ui-run-ui-thread run)))
        (recorded-links backend)))

(deftest backend-hears-of-every-transition
  (let* ((backend (make-instance 'link-recording-backend))
         (run (make-headless-ui (desk) :backend backend)))
    (unwind-protect
         (let ((view (ui-attach-view run)))
           (ui-view-away run view)
           (ui-view-away run view)
           (ui-view-back run view)
           (ui-detach-view run view)
           (ok (equal `((,view :connected t) (,view :away t) (,view :connected t)
                        (,view :detached t))
                      (reverse (recorded-links backend)))
               "BACKEND-VIEW-LINK: once per transition, on the UI thread, with the new link"))
      (ui-stop run))))

;;; ---- Threads ----

(deftest view-functions-are-ui-thread-operations
  (with-desk (run '())
    (let ((view (ui-attach-view run)))
      (loop for (name thunk)
              in (list (list 'ui-attach-view (lambda () (ui-attach-view run)))
                       (list 'ui-view-away (lambda () (ui-view-away run view)))
                       (list 'ui-view-back (lambda () (ui-view-back run view)))
                       (list 'ui-detach-view (lambda () (ui-detach-view run view)))
                       (list 'ui-view-link (lambda () (ui-view-link run view)))
                       (list 'ui-views (lambda () (ui-views run)))
                       (list 'ui-deliver (lambda () (ui-deliver run view '())))
                       (list 'ui-resync (lambda () (ui-resync run 0))))
            do (ok (off-thread-wrong-p thunk)
                   (format nil "~A off the UI thread: UI-WRONG-THREAD" name)))
      (ok (equal '((:id 1 :class :full :link :connected)) (ui-views run))
          "and nothing changed"))))
