(in-package #:ui-protocol/tests)

;;; display-first-test (0.28.0, ui-protocol#118): inside BACKEND-PERFORM a backend reports what
;;; a person typed and the program has not heard of, as the person's. Brief: "What the display
;;; knew first".

(defclass late-backend (headless-backend)
  ((unsaid :initform nil :accessor unsaid :documentation "Text a person typed, not reported yet.")
   (elsewhere :initform nil :accessor elsewhere :documentation "The key path of the field it is in, or NIL.")
   (answers :initform '() :accessor answers))
  (:documentation "A display that learns of a letter only when an agent's insert reaches it."))

(defmethod backend-perform ((backend late-backend) handle action payload)
  (if (and (eq action :insert-text) (unsaid backend))
      (let ((shown (shiftf (unsaid backend) nil))
            (field (if (elsewhere backend) (ui-handle *ui* (elsewhere backend)) handle)))
        (push (ui-dispatch-display *ui* field :change shown) (answers backend))
        (ui-dispatch *ui* handle :change (concatenate 'string shown (first payload))))
      (call-next-method)))

(defun origin-update (model message)
  "FIELD-UPDATE that also notes who sent each message, newest first in :BY."
  (field-update (list* :by (cons (list *ui-event-origin* *ui-event-principal*) (getf model :by)) model)
                message))

(defun late-view (model)
  "FIELD-VIEW's window with a node that shows the value too, so a change of it is a commit."
  (destructuring-bind (&key (value "ab") read-only-number &allow-other-keys) model
    (window (list (text-input "x" :label "X" :key "x" :value value :on-change '(:typed))
                  (textarea "n" :label "N" :key "n" :initial-value "")
                  (text-input "q" :label "Q" :key "q" :value "quiet")
                  (number-input "i" :label "I" :key "i" :value 12 :on-change '(:number)
                                    :read-only read-only-number)
                  (text-input "copy" :label "Copy" :key "copy" :value value :read-only t))
            :key "w" :on-close '(:close))))

(defun shows-value (run)
  (list (getf (ui-node-props '("w" "x") :run run) :value)))

(defmacro with-late ((run backend &key model) &body body)
  `(let ((,backend (make-instance 'late-backend :capabilities '(:text-selection t))))
     (with-agent-run (,run (make-program :model ,model :view #'late-view :update #'origin-update)
                      :access :act :backend ,backend)
       ,@body)))

(deftest a-letter-the-program-has-not-heard-of-is-the-person-s
  (with-late (run backend)
    (setf (unsaid backend) "abP")
    (let ((before (ui-run-commit run))
          (result (act run :insert-text "-")))
      (ok (plusp (getf result :ops)))
      (ok (equal '((:typed "abP") (:typed "abP-")) (messages run)) "two changes, the person's first")
      (ok (equal `((:user (:person "user")) (:agent (:agent ,*ui-agent*)))
                 (reverse (getf (ui-model run) :by))))
      (ok (equal '(t) (answers backend)))
      (ok (eql (1+ before) (ui-run-commit run)) "one commit")
      (let ((by (remove-duplicates (loop for change in (ui-changes-since before :run run)
                                         append (getf change :by))
                                   :test #'equal)))
        (ok (member '(:person "user") by :test #'equal))
        (ok (member `(:agent ,*ui-agent*) by :test #'equal))))
    (testing "and the person counts as filling in"
      (ok (eq :filling-in (reason-of run '("w") :close))))))

(deftest the-display-is-refused-what-it-is-refused-anywhere
  ;; the text it reports first is of a field that takes none; the insert goes with it
  (loop for (key options reason) in '(("q" () :no-handler) ("i" (:read-only-number t) :read-only))
        do (with-late (run backend :model options)
             (setf (unsaid backend) "abP"
                   (elsewhere backend) (list "w" key))
             (let ((condition (refusal (lambda () (act run :insert-text "-")))))
               (ok (eq reason (and condition (ui-error-reason condition))))
               (ok (equal '(nil) (answers backend)))
               (ok (null (messages run)) "neither text reached the program")
               (ok (equal "ab" (first (shows-value run)))))
             (testing "the next action is a new one"
               (act run :insert-text "-")
               (ok (= 1 (length (messages run))))))))

(deftest outside-an-action-it-is-a-native-event
  (with-late (run backend)
    (ok (eq t (ui-dispatch-display run (ui-handle run '("w" "x")) :change "abc")))
    (ui-step run)
    (ok (equal '((:typed "abc")) (messages run)))
    (ok (equal '((:user (:person "user"))) (getf (ui-model run) :by)))
    (ok (eq t (ui-dispatch-display run (ui-handle run '("w" "n")) :change "three")) "a value the view owns")
    (ok (null (ui-dispatch-display run (ui-handle run '("w" "q")) :change "z")) "no handler")
    (ok (null (ui-dispatch-display run 9999 :change "z")) "no such node")))
