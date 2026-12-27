(in-package ui-protocol/tests)

;;; read-only-test (0.17.1, ui-protocol#91): an agent does not change the value of a
;;; read-only field, as a person cannot. The classes that take :READ-ONLY are found in
;;; the vocabulary, so a class added later has to get its row below.

(defparameter *read-only-table*
  '((text-input ("n") "zz" (:change :drop :submit :focus) (:drop :submit :focus))
    (textarea ("n") "zz" (:change :drop :submit :focus) (:drop :submit :focus))
    (number-input ("n") 7 (:change :drop :focus) (:drop :focus))
    (date-input ("n") "2026-12-26" (:change :drop :focus) (:drop :focus))
    (checkbox ("n") t (:change :drop :focus) (:drop :focus))
    (select-input ("n" (("a" . "A") ("b" . "B"))) "b" (:change :drop :focus) (:drop :focus))
    (slider ("n") 7 (:change :drop) (:drop))
    (switch ("n") t (:change :drop) (:drop))
    (radio-group ("n" (("a" . "A") ("b" . "B"))) "b" (:change :drop) (:drop))
    (combobox ("n" nil) "b" (:change :range :search :drop) (:range :drop)))
  "(class required-arguments value actions read-only-actions) of each class that takes
:READ-ONLY, the node having every handler its constructor takes.")

(defun call-outcome (class arguments)
  "What the constructor of CLASS makes of ARGUMENTS: :ARGUMENTS when it does not take them,
else :TAKEN, whatever it thinks of the values."
  (handler-case (progn (apply class arguments) :taken)
    (program-error () :arguments)
    (error () :taken)))

(defun takes-key-p (class key)
  "-> (values taken-p known-p). KNOWN-P: the number of required arguments was found."
  (dolist (required '(() ("x") ("x" nil) ("x" nil nil) ("x" nil nil nil))
                    (values nil nil))
    (when (eq :taken (call-outcome class required))
      (return (values (eq :taken (call-outcome class (append required (list key nil))))
                      t)))))

(defun vocabulary-classes ()
  "The exported classes of nodes that have a constructor."
  (let ((classes '()))
    (do-external-symbols (name '#:ui-protocol classes)
      (when (and (fboundp name) (find-class name nil) (subtypep name 'ui-node))
        (push name classes)))))

(defun handler-key (event)
  (intern (format nil "ON-~A" event) :keyword))

(defun value-events (class)
  "The events of CLASS that report a new value of a prop, from the protocol's own table."
  (loop for (event) in (ui-reported-props class)
        when (takes-key-p class (handler-key event))
          collect event))

(defun every-handler (class)
  (loop for event in '(:click :change :submit :toggle :select :sort :page :activate :choose
                       :cancel :drop :range :search)
        for key = (handler-key event)
        when (takes-key-p class key)
          append (list key (list event))))

(defun field-of (class required &rest keys)
  (apply class (append required (list :key "x") keys)))

(defun same-actions-p (expected actions)
  (null (set-exclusive-or expected actions)))

(deftest the-classes-that-take-read-only
  (dolist (class (vocabulary-classes))
    (ok (nth-value 1 (takes-key-p class :key)) (format nil "~(~A~) can be asked" class)))
  (ok (null (set-exclusive-or (mapcar #'first *read-only-table*)
                              (remove-if-not (lambda (class) (takes-key-p class :read-only))
                                             (vocabulary-classes))))
      "each class that takes :read-only has its row, and no other has"))

(deftest-parametrize a-read-only-field-as-written
    ((class required value actions read-only-actions) :rows *read-only-table*)
  (declare (ignore value))
  (let ((handlers (every-handler class)))
    (ok (same-actions-p actions (node-actions (apply #'field-of class required handlers))))
    (ok (same-actions-p read-only-actions
                        (node-actions (apply #'field-of class required :read-only t handlers))))
    (ok (same-actions-p (value-events class) (set-difference actions read-only-actions))
        "what goes is what reports a value"))
  (loop for (event nil initial) in (ui-reported-props class)
        when (and initial (takes-key-p class initial))
          do (ok (member event (node-actions (field-of class required initial nil)))
                 "a value the view owns needs no handler")
             (ok (not (member event (node-actions (field-of class required initial nil
                                                            :read-only t)))))))

(defun read-only-view (class required)
  (lambda (model)
    (destructuring-bind (&key read-only (value nil value-p) &allow-other-keys) model
      (window (list (apply #'field-of class required :read-only read-only
                           (append (and value-p
                                        (list (second (assoc :change (ui-reported-props class)))
                                              value))
                                   (every-handler class))))
              :key "w"))))

(deftest-parametrize a-field-that-became-read-only
    ((class required value actions read-only-actions) :rows *read-only-table*)
  (declare (ignore actions read-only-actions))
  (with-agent-run (run (make-program :model '() :view (read-only-view class required)
                                     :update #'field-update)
                       :access :act)
    (let ((read (field-node run))
          (prop (second (assoc :change (ui-reported-props class)))))
      (ok (subsetp (value-events class) (getf read :actions)) "as the agent read it")
      (send-step run '(:put :read-only t))
      (ok (null (intersection (value-events class) (getf (field-node run) :actions))))
      (let ((before (length (messages run)))
            (props (ui-node-props '("w" "x") :run run)))
        (dolist (event (value-events class))
          (ok (equal (list :no-handler event '("w" "x"))
                     (refusal-facts (refusal (lambda () (act run event value)))))
              (format nil "~(~A~) is refused" event)))
        (ok (= before (length (messages run))) "the program heard nothing")
        (ok (equal props (ui-node-props '("w" "x") :run run)) "and nothing changed"))
      (send-step run (list :put :value value))
      (ok (equal value (getf (ui-node-props '("w" "x") :run run) prop))
          "the program changes it as it likes")
      (send-step run '(:put :read-only nil))
      (act run :change value)
      (ok (equal (list :change value) (first (last (messages run)))) "editable again"))))

(deftest a-value-the-view-owns-in-a-read-only-field
  (with-agent-run (run (make-program
                        :model '()
                        :view (lambda (model)
                                (declare (ignore model))
                                (window (list (textarea "n" :key "x" :initial-value "mine"
                                                            :read-only t))
                                        :key "w")))
                       :access :act)
    (ok (eq :no-handler (first (refusal-facts (refusal (lambda () (act run :change "zz")))))))
    (ok (equal "mine" (getf (field-node run) :value)))))

(deftest read-only-between-the-read-and-the-act
  (testing "the agent says what it read"
    (dolist (base '(:commit :saw))
      (with-field (run)
        (let ((commit (ui-run-commit run)))
          (send-step run '(:put :read-only t))
          (ok (eq :no-handler
                  (first (refusal-facts
                          (refusal (lambda ()
                                     (act run :change "zz" "x"
                                          base (if (eq base :saw) "ab" commit)))))))
              "no stale rule lets it through")))))
  (testing "while a person is asked to approve it"
    (with-field (run :access (change-policy 'ask))
      (handler-bind ((ui-action-needs-approval
                       (lambda (c)
                         (declare (ignore c))
                         (send-step run '(:put :read-only t))
                         (invoke-restart 'approve))))
        (ok (eq :no-handler (first (refusal-facts
                                    (refusal (lambda () (act run :change "zz"))))))))
      (ok (equal '((:put :read-only t)) (messages run))))))

(deftest what-a-read-only-field-still-takes
  (with-field (run :model '(:read-only t))
    (act run :focus)
    (act run :select-text '(0 2))
    (ok (equal '(0 2) (third (shows run))) "to copy")
    (let ((commit (ui-run-commit run)))
      (send-step run '(:put :value "other"))
      (dolist (base (list (list :commit commit) (list :saw "ab")))
        (ok (typep (refusal (lambda () (apply #'act run :select-text '(0 1) "x" base)))
                   'ui-stale-change)
            "places in a text that is gone are stale, as before")))))

;;; A view's event is not an agent's action. A person can have typed before the mark
;;; reached the screen: that is the one change by a person that is kept (#92).
(deftest a-letter-on-its-way-when-the-field-became-read-only
  (with-field (run)
    (let ((view (make-headless-view run :id :v))
          (commit (ui-run-commit run)))
      (declare (ignore view))
      (send-step run '(:put :read-only t))
      (ok (eq :applied
              (getf (first (ui-deliver run :v
                                       (list (list :id 1 :commit commit :event :change
                                                   :handle (ui-handle run '("w" "x"))
                                                   :payload '("abc")))))
                    :status)))
      (ui-step run)
      (ok (equal "abc" (getf (ui-model run) :value))))))

;;; 0.18.0 (#92): the program changes a read-only field, a person does not.

(defun change-of (class value)
  "What a new VALUE of a node of CLASS is as its prop."
  (list (second (assoc :change (ui-reported-props class))) value))

(deftest-parametrize the-program-changes-a-read-only-field-in-every-view
    ((class required value actions read-only-actions) :rows *read-only-table*)
  (declare (ignore actions read-only-actions))
  (with-agent-run (run (make-program :model '(:read-only t) :view (read-only-view class required)
                                     :update #'field-update)
                       :access :act)
    (let ((ada (make-headless-view run :principal "Ada"))
          (bo (make-headless-view run :principal "Bo"))
          (prop (first (change-of class value)))
          (handle (ui-handle run '("w" "x"))))
      (ui-ops run :clear t)
      (dolist (view (list ada bo)) (headless-view-frames view :clear t))
      (send-step run (list :put :value value))
      (ok (equal (list (list :set handle prop value)) (ui-ops run)) "the display gets it")
      (dolist (view (list ada bo))
        (ok (equal (list (list :set handle prop value))
                   (second (first (headless-view-frames view))))
            "each view gets it"))
      (ok (equal (ui-snapshot run) (headless-view-snapshot ada)))
      (ok (equal (ui-snapshot run) (headless-view-snapshot bo))))))

(defun refusal-of (run view result)
  "(reason text current) of the RESULT an event of VIEW got."
  (let ((told (ui-explain run (headless-view-id view) (getf result :id))))
    (list (getf result :reason) (getf told :text) (getf told :current :none))))

(deftest-parametrize a-person-does-not-change-a-read-only-field
    ((class required value actions read-only-actions) :rows *read-only-table*)
  (declare (ignore actions read-only-actions))
  (dolist (marked '(:from-the-start :later))
    (with-agent-run (run (make-program :model (and (eq marked :from-the-start) '(:read-only t))
                                       :view (read-only-view class required)
                                       :update #'field-update)
                         :access :act)
      (let ((view (make-headless-view run :id :v)))
        (when (eq marked :later)
          (send-step run '(:put :read-only t)))
        (let ((before (messages run))
              (props (ui-node-props '("w" "x") :run run)))
          (dolist (event (value-events class))
            (let ((told (refusal-of run view (headless-view-fire view '("w" "x") event value))))
              (ok (eq :read-only (first told)) (format nil "~(~A~) of a view" event))
              (ok (equal "read-only: w/x is read-only: the program changes it, a person does not"
                         (second told)))
              (ok (equal (getf props (second (assoc event (ui-reported-props class)))) (third told))
                  "what to put back"))
            (ok (null (fire-step run '("w" "x") event value))
                (format nil "~(~A~) of the display" event)))
          (ui-step run)
          (ok (equal before (messages run)) "the program heard nothing")
          (ok (equal props (ui-node-props '("w" "x") :run run)) "and nothing changed"))
        (send-step run '(:put :read-only nil))
        (ok (eq :applied (getf (headless-view-fire view '("w" "x") :change value) :status))
            "editable again")))))

(defun typed-at (run id commit)
  "What the view :V gets for a letter typed at COMMIT."
  (let ((result (first (ui-deliver run :v (list (list :id id :commit commit :event :change
                                                      :handle (ui-handle run '("w" "x"))
                                                      :payload '("abc")))))))
    (or (getf result :reason) (getf result :status))))

(deftest the-commit-of-the-mark-decides
  (with-field (run)
    (make-headless-view run :id :v)
    (let ((editable (ui-run-commit run)))
      (send-step run '(:put :read-only t))
      (let ((marked (ui-run-commit run)))
        (send-step run '(:put :value "from the program"))
        (ok (eq :read-only (typed-at run 1 marked)) "at the commit of the mark")
        (ok (eq :read-only (typed-at run 2 (ui-run-commit run))) "after it")
        (ok (eq :read-only (typed-at run 3 nil)) "with no commit named")
        (ok (eq :applied (typed-at run 4 editable)) "before it")
        (send-step run '(:put :read-only nil))
        (let ((between (ui-run-commit run)))
          (send-step run '(:put :read-only t))
          (ok (eq :applied (typed-at run 5 between)) "between two marks"))))))

(deftest a-display-behind-the-run
  (with-field (run)
    (let ((handle (ui-handle run '("w" "x")))
          (editable (ui-run-commit run)))
      (send-step run '(:put :read-only t))
      (ok (null (ui-dispatch run handle :change "now")))
      (ok (null (let ((*ui-display-commit* (ui-run-commit run)))
                  (ui-dispatch run handle :change "now"))))
      (ok (let ((*ui-display-commit* editable))
            (ui-dispatch run handle :change "late")))
      (ui-step run)
      (ok (equal "late" (getf (ui-model run) :value))))))

(deftest a-value-a-view-owns-in-a-read-only-field-is-told-back
  (flet ((told (secret)
           (with-agent-run (run (make-program
                                 :model '()
                                 :view (lambda (model)
                                         (declare (ignore model))
                                         (window (list (textarea "n" :key "x" :initial-value "mine"
                                                                     :read-only t
                                                                     :a11y (list :secret secret)))
                                                 :key "w")))
                                :access :act)
             (let ((view (make-headless-view run :id :v)))
               (destructuring-bind (reason text current)
                   (refusal-of run view (headless-view-fire view '("w" "x") :change "zz"))
                 (declare (ignore text))
                 (list reason current))))))
    (ok (equal '(:read-only "mine") (told nil)))
    (ok (equal '(:read-only :redacted) (told t)) "a secret is not")))

(deftest a-program-can-take-the-rule-out
  (let ((run (make-headless-ui
              (make-program :model '(:read-only t) :view #'field-view :update #'field-update)
              :event-rules (remove-if (lambda (rule) (equal '(45 :read-only) (cddr (second rule))))
                                      (ui-event-rules)))))
    (unwind-protect
         (let ((view (make-headless-view run :id :v)))
           (ok (eq :applied (getf (headless-view-fire view '("w" "x") :change "zz") :status))))
      (ui-stop run))))

;;; 0.19.0 (#96): what a view's :submit says of a read-only field.

(defun form-view (model)
  "A form of the fields (getf MODEL :fields), nodes the program makes from MODEL."
  (window (list (form (funcall (getf model :fields) model) :key "f" :on-submit :save)) :key "w"))

(defun owner-and-note (model)
  (list (text-input "owner" :key "owner" :value (getf model :owner "Ada") :on-change :typed
                            :read-only (getf model :read-only))
        (text-input "note" :key "note" :value (getf model :note))))

(defmacro with-form ((run fields &rest model) &body body)
  "BODY with RUN showing a form of FIELDS (a function of the model) to the view :V."
  `(with-agent-run (,run (make-program :model (list :fields ,fields ,@model)
                                       :view #'form-view :update #'field-update)
                    :access :act)
     (make-headless-view ,run :id :v)
     ,@body))

(defvar *submit-count* 0)

(defun submitted (run payload &key commit (path '("w" "f")))
  "(status-or-reason text current) for a :submit of the view :V."
  (let* ((id (incf *submit-count*))
         (result (first (ui-deliver run :v (list (list :id id :commit commit :event :submit
                                                       :handle (ui-handle run path)
                                                       :payload payload)))))
         (told (ui-explain run :v id)))
    (list (or (getf result :reason) (getf result :status))
          (getf told :text) (getf told :current :none))))

(deftest a-form-does-not-carry-a-changed-read-only-field
  (with-form (run #'owner-and-note :read-only t)
    (let ((before (messages run)))
      (dolist (payload '(((:owner "Eve" :note "x"))
                         ((:note "x"))
                         ((:owner "" :note "x"))
                         ((:owner "Ada" :note "x" :owner "Eve"))
                         ((:owner "Eve" :note "x" :owner "Ada"))
                         (("owner" "Eve"))
                         ((:owner "Ada") (:owner "Eve"))
                         ("owner=Eve")
                         ((:owner))))
        (if (equal payload '((:note "x")))
            (ok (eq :applied (first (submitted run payload))) "left out: nothing is changed")
            (ok (equal '(:read-only
                         "read-only: w/f/owner is read-only: the program changes it, a person does not"
                         (:owner "Ada"))
                       (submitted run payload))
                (format nil "~S" payload))))
      (ui-step run)
      (ok (= 1 (- (length (messages run)) (length before))) "the program heard the one"))
    (ok (eq :applied (first (submitted run '((:owner "Ada" :note "typed"))))))
    (ui-step run)
    (ok (equal '(:save (:owner "Ada" :note "typed")) (first (last (messages run)))))))

(deftest the-commit-of-the-mark-decides-for-a-form-too
  (with-form (run #'owner-and-note)
    (let ((editable (ui-run-commit run)))
      (send-step run '(:put :read-only t))
      (let ((marked (ui-run-commit run)))
        (ok (eq :applied (first (submitted run '((:owner "Bob" :note "")) :commit editable)))
            "typed and sent before the mark")
        (ok (eq :read-only (first (submitted run '((:owner "Bob" :note "")) :commit marked))))
        (ok (eq :read-only (first (submitted run '((:owner "Bob" :note ""))))))))))

(deftest a-value-reported-before-the-mark-stays-valid
  (with-form (run #'owner-and-note)
    (ok (eq :applied (getf (first (ui-deliver run :v (list (list :id :typed :event :change
                                                                 :handle (ui-handle run '("w" "f" "owner"))
                                                                 :payload '("Bob")))))
                           :status)))
    (send-step run '(:put :read-only t) '(:put :owner "Bob"))
    (ok (eq :applied (first (submitted run '((:owner "Bob" :note ""))))))))

(deftest a-value-the-program-has-just-changed
  (with-form (run #'owner-and-note :read-only t)
    (let ((shown (ui-run-commit run)))
      (send-step run '(:put :owner "Grace"))
      (ok (eq :applied (first (submitted run '((:owner "Ada" :note "")) :commit shown)))
          "the page showed the program's older value")
      (ok (eq :read-only (first (submitted run '((:owner "Eve" :note "")) :commit shown))))
      (ok (equal '(:read-only (:owner "Grace"))
                 (let ((told (submitted run '((:owner "Ada" :note "")))))
                   (list (first told) (third told))))
          "it shows the new one now"))))

(deftest-parametrize the-kinds-of-field-in-a-form
    ((class required value actions read-only-actions) :rows *read-only-table*)
  (declare (ignore actions read-only-actions))
  (let ((switched (member class '(checkbox switch))))
    (with-form (run (lambda (model)
                      (list (apply (symbol-function class)
                                   (append required
                                           (list :key "x" :read-only (getf model :read-only t)
                                                 (if switched :checked :value) value))))))
      (ok (eq :applied (first (submitted run (list (list :n (if switched "on" value)))))))
      (when (numberp value)
        (ok (eq :applied (first (submitted run (list (list :n (princ-to-string value))))))
            "a page of strings"))
      (ok (equal (list :read-only (list :n value))
                 (let ((told (submitted run (list (if switched '() '(:n "other"))))))
                   (list (first told) (third told))))))))

(deftest a-switched-off-field-is-not-switched-on
  (with-form (run (lambda (model)
                    (declare (ignore model))
                    (list (checkbox "day" :key "mon" :value "mon" :read-only t)
                          (checkbox "day" :key "tue" :value "tue" :read-only t :checked t)
                          (checkbox "day" :key "wed" :value "wed")
                          (switch "off" :key "off" :read-only t :checked t :enabled nil))))
    (flet ((outcome (&rest fields) (first (submitted run (list fields)))))
      (ok (eq :applied (outcome :day "tue")))
      (ok (eq :applied (outcome :day "tue" :day "wed")) "one name, several fields")
      (ok (eq :applied (outcome :day "tue" :off "on")))
      (ok (eq :read-only (outcome :day "mon" :day "tue")))
      (ok (eq :read-only (outcome :day "wed"))))))

(deftest a-read-only-field-s-own-submit
  (with-form (run (lambda (model)
                    (declare (ignore model))
                    (list (text-input "owner" :key "owner" :value "Ada" :on-submit :entered
                                              :read-only t))))
    (let ((path '("w" "f" "owner")))
      (ok (eq :applied (first (submitted run '("Ada") :path path))))
      (ok (equal '(:read-only "Ada") (let ((told (submitted run '("Eve") :path path)))
                                       (list (first told) (third told))))))))

(deftest a-secret-read-only-field-in-a-form
  (dolist (inside '(nil t))
    (with-form (run (lambda (model)
                      (declare (ignore model))
                      (let ((field (text-input "pin" :key "pin" :value "4711" :read-only t
                                                     :a11y (list :secret (not inside)))))
                        (list (if inside
                                  (stack (list field) :key "s" :a11y '(:secret t))
                                  field)))))
      (ok (eq :applied (first (submitted run '((:pin ""))))) "what a view that was not told it has")
      (let ((right (submitted run '((:pin "4711"))))
            (wrong (submitted run '((:pin "0000")))))
        (ok (eq :read-only (first wrong)))
        (ok (equal right wrong) "a right guess is not told")
        (ok (equal (list (if inside :redacted :pin) :redacted) (third right)))
        (ok (not (search "4711" (prin1-to-string (ui-view-results run :v)))))))))

(deftest a-value-the-view-owns-in-a-form
  (with-form (run (lambda (model)
                    (list (text-input "owner" :key "owner" :initial-value "Ada"
                                              :read-only (getf model :read-only)))))
    (let ((path '("w" "f" "owner")))
      (ui-deliver run :v (list (list :id :typed :event :change :handle (ui-handle run path)
                                     :payload '("Bob"))))
      (send-step run '(:put :read-only t))
      (ok (eq :applied (first (submitted run '((:owner "Bob"))))) "typed before the mark")
      (ui-report-restoration run :v (list (list path :value "Eve")))
      (ok (equal '(:read-only (:owner "Bob")) (let ((told (submitted run '((:owner "Eve")))))
                                                (list (first told) (third told))))
          "a restoration report does not change it either"))))

(deftest an-agent-and-the-display-submit-what-is-there
  (with-form (run #'owner-and-note :read-only t)
    (let ((commit (ui-run-commit run)))
      (ui-act '("w" "f") :submit :run run :commit commit)
      (fire-step run '("w" "f") :submit)
      (ok (equal '((:save (:owner "Ada" :note "")) (:save (:owner "Ada" :note "")))
                 (last (messages run) 2))))))
