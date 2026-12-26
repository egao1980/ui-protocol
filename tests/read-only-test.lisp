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
;;; reached the screen, and what is typed is not thrown away by this rule.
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
