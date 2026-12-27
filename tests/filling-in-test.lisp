(in-package #:ui-protocol/tests)

;;; filling-in-test (0.28.0, ui-protocol#129): an agent does not close, or send, what a
;;; person is typing in; it is refused with :filling-in and can ask. Brief: "A form a person
;;; is filling in".

(defun note-view (model)
  (destructuring-bind (&key open (title "") done (pin "") error (search "") upcase only-secret (form t)
                       &allow-other-keys)
      model
    (flet ((fields ()
             (if only-secret
                 (list (text-input "pin" :label "PIN" :key "pin" :value pin :on-change '(:pin)
                                         :a11y '(:secret t)))
                 (list (text-input "title" :label "Title" :key "title" :on-change '(:title) :error error
                                           :on-submit '(:sent) :value (if upcase (string-upcase title) title))
                       (textarea "body" :label "Body" :key "body" :initial-value "")
                       (checkbox "done" :label "Done" :key "done" :checked done :on-change '(:done))
                       (submit-button "Save" :key "save" :on-click '(:save-clicked))))))
      (window
       (list (text-input "q" :label "Search" :key "q" :value search :on-change '(:search))
             (checkbox "wrap" :label "Wrap" :key "wrap" :initial-checked nil)
             (button "Other" :key "other" :on-click '(:other))
             (button "Close" :key "outside" :on-click '(:close-note))
             (when open
               (dialog (list (if form (form (fields) :key "f" :on-submit '(:save)) (stack (fields) :key "f"))
                             (button "Cancel" :key "cancel" :on-click '(:close-note))
                             (button "Discard" :key (run-key "discard") :on-click '(:discard)))
                       :key (run-key "note") :title "Note" :on-close '(:close-note))))
       :key "w" :on-close '(:close-window)))))

(defun note-update (model message)
  "The model is a plist; :LOG has the messages, newest first."
  (let ((model (list* :log (cons message (getf model :log)) model)))
    (case (first message)
      ((:title :done :pin :search) (list* (first message) (second message) model))
      ((:close-note :discard) (list* :open nil model))
      (:save (if (getf model :strict) (list* :error "Too short" model) model))
      (:put (append (rest message) model))
      (t model))))

(defparameter +note+ '("w" (:run-key "note")))
(defparameter +note-form+ (append +note+ '("f")))

(defun note-path (key) (append +note-form+ (list key)))
(defun note-open-p (run) (getf (ui-model run) :open))

(defmacro with-note ((run &rest options) &body body)
  "BODY with RUN showing the note dialog. OPTIONS: MAKE-HEADLESS-UI's, and :MODEL, a plist."
  (let ((model (getf options :model)))
    `(call-with-note (lambda (,run) ,@body) (list :open t ,@model)
                     ,@(loop for (key value) on options by #'cddr
                             unless (eq key :model) collect key and collect value))))

(defun call-with-note (function model &rest options)
  (let ((run (apply #'make-headless-ui (make-program :model model :view #'note-view :update #'note-update)
                    :backend (make-instance 'headless-backend :capabilities '(:text-selection t))
                    (append options '(:agent-access :act)))))
    (unwind-protect (funcall function run)
      (when (ui-run-live-p run) (ui-stop run) (ui-step run)))))

(defun policy-for (action effect)
  "All is permitted, but ACTION has EFFECT, a policy symbol."
  (stack-policy:make-policy
   :name "one action"
   :rules `((permit :id "all") (,effect :id "one" :action ,action))))

(defun types (run key value)
  "The person at the display reports VALUE for the field KEY of the note."
  (fire-step run (note-path key) :change value))

(defun reason-of (run path action &optional value)
  "Why RUN refuses the agent's ACTION at PATH, or NIL when it was performed."
  (let ((condition (refusal (lambda () (apply #'ui-act path action :run run (and value (list :value value)))))))
    (and condition (ui-error-reason condition))))

(defun approving (restart thunk)
  "Call THUNK, answering each question with RESTART -> (values result questions): what it
returns or the condition it signals, and the questions, as conditions, in order."
  (let ((questions '()))
    (let ((result (handler-case
                      (handler-bind ((ui-action-needs-approval
                                       (lambda (c)
                                         (push c questions)
                                         (invoke-restart (find-restart restart c)))))
                        (funcall thunk))
                    (ui-not-actionable (c) c))))
      (values result (nreverse questions)))))

;;; ---- Closing ----

(deftest-parametrize an-agent-does-not-close-what-a-person-types-in
    ((key value)
     ("title" "Buy milk")
     ("body" "Two litres")
     ("done" t))
    (with-note (run)
    (types run key value)
    (let ((commit (ui-run-commit run)))
      (ok (eq :filling-in (reason-of run +note+ :close)))
      (ok (note-open-p run) "the form is there")
      (ok (eql commit (ui-run-commit run)) "and nothing was committed")
      (ok (equal value (or (getf (ui-node-state (note-path key) :run run) :value)
                           (getf (ui-node-props (note-path key) :run run)
                                 (if (equal key "done") :checked :value))))
          "what was typed is still there"))
    (ok (eq :filling-in (reason-of run '("w") :close)) "nor the window round it")
    (ok (eq :filling-in (reason-of run (append +note+ '("cancel")) :click)) "nor by Cancel")
    (ok (eq :filling-in (reason-of run '("w" "outside") :click)) "nor by a button elsewhere that does the same")
    (ok (null (reason-of run '("w" "other") :click)) "another button works")
    (ok (note-open-p run))))

(deftest an-agent-does-not-send-what-a-person-types
  (with-note (run)
    (types run "title" "Buy")
    (ok (eq :filling-in (reason-of run +note-form+ :submit)))
    (ok (eq :filling-in (reason-of run (note-path "title") :submit)) "the field's own submit")
    (ok (eq :filling-in (reason-of run (note-path "save") :click)) "the submit button")
    (ok (null (intersection '(:save :sent :save-clicked) (mapcar #'first (getf (ui-model run) :log)))))
    (ok (null (reason-of run (note-path "title") :focus)) "it may still help")))

(deftest an-agent-closes-what-no-person-typed-in
  (testing "a form nobody touched"
    (with-note (run)
      (ok (null (reason-of run +note+ :close)))
      (ok (not (note-open-p run)))))
  (testing "one it filled in itself"
    (with-note (run)
      (ui-act (note-path "title") :change :value "Agent" :run run)
      (ui-act (note-path "body") :change :value "Agent" :run run)
      (ok (null (reason-of run +note-form+ :submit)))
      (ok (null (reason-of run +note+ :close)))))
  (testing "one a person only looked at"
    (with-note (run)
      (fire-step run '("w" "other") :click)
      (ui-fire run (note-path "title") :select-text 0 0)
      (ok (null (reason-of run +note+ :close))))))

(deftest a-person-and-the-program-close-any-form
  (testing "the person who typed"
    (with-note (run)
      (types run "title" "x")
      (fire-step run +note+ :close)
      (ok (not (note-open-p run)))))
  (testing "another person"
    (with-note (run)
      (let ((view (make-headless-view run :principal "Ada")))
        (types run "title" "x")
        (ok (eq :applied (getf (headless-view-fire view +note+ :close) :status)))
        (ui-step run)
        (ok (not (note-open-p run))))))
  (testing "the program"
    (with-note (run)
      (types run "title" "x")
      (send-step run '(:close-note))
      (ok (not (note-open-p run))))))

(deftest an-agent-that-is-a-view-is-refused-too
  (with-note (run)
    (let ((agent (make-headless-view run :id :bot :principal '(:agent "Bot"))))
      (types run "title" "Buy milk")
      (let ((result (headless-view-fire agent +note+ :close)))
        (ok (equal '(:refused :filling-in) (list (getf result :status) (getf result :reason))))
        (let ((explanation (ui-explain run :bot (getf result :id))))
          (ok (equal "filling-in: a person is filling in w/@note" (getf explanation :text)))
          (ok (not (search "milk" (prin1-to-string explanation))))))
      (ui-step run)
      (ok (note-open-p run)))))

;;; ---- What counts ----

(deftest a-field-outside-a-form
  (with-note (run)
    (fire-step run '("w" "wrap") :change t)
    (ok (null (reason-of run '("w") :close)) "a switch of a window is no text"))
  (with-note (run)
    (fire-step run '("w" "q") :change "abc")
    (ok (eq :filling-in (reason-of run '("w") :close)))
    (ok (null (reason-of run +note+ :close)) "the dialog beside it is free"))
  (with-note (run :model (:form nil))
    (types run "title" "x")
    (ok (eq :filling-in (reason-of run +note+ :close)) "text counts anywhere")
    (types run "title" "")
    (types run "done" t)
    (ok (null (reason-of run +note+ :close)) "a checkbox counts in a form only")))

(deftest text-that-is-gone-does-not-count
  (testing "the person took it back"
    (with-note (run)
      (dolist (key '("title" "body"))
        (types run key "ab")
        (types run key ""))
      (types run "done" t)
      (types run "done" nil)
      (ok (null (reason-of run +note+ :close)))))
  (testing "the program put something else there"
    (with-note (run)
      (types run "title" "ab")
      (send-step run '(:put :title "Another note"))
      (ok (null (reason-of run +note+ :close)))))
  (testing "the program's own spelling of it is still the person's"
    (with-note (run :model (:upcase t))
      (types run "title" "ab")
      (ok (equal "AB" (snap-prop run (note-path "title") :value)))
      (ok (eq :filling-in (reason-of run +note+ :close)))))
  (testing "an agent's change replaced it, an insert did not"
    (with-note (run)
      (types run "title" "ab")
      (ui-act (note-path "title") :insert-text :value "-" :run run)
      (ok (eq :filling-in (reason-of run +note+ :close)))
      (ui-act (note-path "title") :change :value "Agent" :run run)
      (ok (null (reason-of run +note+ :close)))))
  (testing "the form went and came again"
    (with-note (run)
      (types run "title" "ab")
      (send-step run '(:close-note))
      (send-step run '(:put :open t :title ""))
      (ok (null (reason-of run +note+ :close))))))

(deftest text-that-was-sent
  (with-note (run)
    (types run "title" "ab")
    (types run "body" "cd")
    (fire-step run +note-form+ :submit)
    (ok (null (reason-of run +note+ :close)) "the program has it"))
  (with-note (run :model (:strict t))
    (types run "title" "ab")
    (fire-step run +note-form+ :submit)
    (ok (eq :filling-in (reason-of run +note+ :close)) "the program sent it back with an error")
    (send-step run '(:put :error nil))
    (ok (null (reason-of run +note+ :close))))
  (with-note (run)
    (types run "title" "ab")
    (fire-step run +note-form+ :submit)
    (types run "title" "abc")
    (ok (eq :filling-in (reason-of run +note+ :close)) "typed after it was sent")))

;;; ---- Views and time ----

(deftest a-view-that-is-away-counts-for-a-time
  (with-note (run)
    (let ((view (make-headless-view run :id :phone :principal "Ada")))
      (headless-view-fire view (note-path "title") :change "ab")
      (ui-step run)
      (ok (eq :filling-in (reason-of run +note+ :close)))
      (headless-view-drop view)
      (ui-step run)
      (ui-advance run 600)
      (ok (eq :filling-in (reason-of run +note+ :close)))
      (ui-advance run 1)
      (testing "a return starts it again"
        (headless-view-return view)
        (ui-step run)
        (ok (eq :filling-in (reason-of run +note+ :close)))
        (headless-view-drop view)
        (ui-advance run 601))
      (ok (null (reason-of run +note+ :close)))))
  (testing "a view that was closed does not"
    (with-note (run)
      (let ((view (make-headless-view run :id :phone)))
        (headless-view-fire view (note-path "body") :change "ab")
        (ui-step run)
        (ok (eq :filling-in (reason-of run +note+ :close)) "a value the view owns")
        (headless-view-close view)
        (ui-step run)
        (ok (null (reason-of run +note+ :close))))))
  (testing "the limit is the program's"
    (with-note (run :event-rules (ui-event-rules :filling-away 5))
      (let ((view (make-headless-view run :id :phone)))
        (headless-view-fire view (note-path "title") :change "ab")
        (ui-step run)
        (headless-view-drop view)
        (ui-advance run 6)
        (ok (null (reason-of run +note+ :close))))))
  (ok (signals (ui-event-rules :filling-away -1) 'type-error)))

;;; ---- The question ----

(deftest an-agent-can-ask
  (with-note (run)
    (types run "title" "Buy milk")
    (let ((commit (ui-run-commit run))
          (ops (length (ui-ops run))))
      (testing "no"
        (multiple-value-bind (result questions)
            (approving 'deny (lambda () (ui-act +note+ :close :run run)))
          (ok (eq :filling-in (ui-error-reason result)))
          (ok (equal '(:filling-in) (mapcar #'ui-error-reason questions)))
          (let ((text (princ-to-string (first questions))))
            (ok (search "a person is filling in w/@note" text) "the person who is asked reads why")
            (ok (not (search "milk" text)) "and not what")
            (ok (equal "filling-in: a person is filling in w/@note" (ui-error-text (first questions))))
            (ok (equal "filling-in: a person is filling in w/@note" (ui-error-text result))))))
      (testing "the question is no part of the window"
        (ok (eql commit (ui-run-commit run)))
        (ok (eql ops (length (ui-ops run))) "no op: nothing covers the field, no focus moves")
        (ok (note-open-p run))))
    (testing "yes"
      (multiple-value-bind (result questions)
          (approving 'approve (lambda () (ui-act +note+ :close :run run)))
        (ok (getf result :closed))
        (ok (= 1 (length questions)))
        (ok (not (note-open-p run)))))))

(deftest a-key-of-the-person-is-no-answer
  ;; Enter in the field while the question is open submits the field, as always
  (with-note (run)
    (types run "title" "ab")
    (let ((result (handler-case
                      (handler-bind ((ui-action-needs-approval
                                       (lambda (c)
                                         (declare (ignore c))
                                         (ui-fire run (note-path "title") :submit "ab")
                                         (ui-step run))))
                        (ui-act +note+ :close :run run))
                    (ui-not-actionable (c) c))))
      (ok (typep result 'ui-not-actionable))
      (ok (eq :filling-in (ui-error-reason result)))
      (ok (note-open-p run))
      (ok (equal '(:sent "ab") (first (getf (ui-model run) :log)))))))

(deftest one-question-when-the-policy-asks-too
  (with-note (run :agent-access (policy-for "close" 'ask))
    (types run "title" "ab")
    (multiple-value-bind (result questions)
        (approving 'approve (lambda () (ui-act +note+ :close :run run)))
      (ok (getf result :closed))
      (ok (equal '(:filling-in) (mapcar #'ui-error-reason questions)))))
  (with-note (run :agent-access (policy-for "close" 'ask))
    (multiple-value-bind (result questions)
        (approving 'approve (lambda () (ui-act +note+ :close :run run)))
      (ok (getf result :closed))
      (ok (equal '(nil) (mapcar #'ui-error-reason questions)) "nobody typed: the policy's question"))))

(deftest the-log-of-a-refusal
  (with-note (run)
    (types run "title" "Buy milk")
    (let ((lines (agent-log-lines (captured-log (lambda () (reason-of run +note+ :close))))))
      (ok (= 1 (length lines)))
      (ok (search "FILLING-IN" (prin1-to-string lines)))
      (ok (not (search "milk" (prin1-to-string lines)))))))

;;; ---- Secrets ----

(deftest a-secret-field-is-not-told
  (flet ((outcome (&rest values)
           (with-note (run :model (:only-secret t))
             (dolist (value values) (types run "pin" value))
             (let* ((condition (refusal (lambda () (ui-act +note+ :close :run run)))))
               (list (princ-to-string condition) (ui-error-reason condition) (ui-error-text condition))))))
    (let ((typed (outcome "1234")))
      (ok (eq :filling-in (second typed)))
      (ok (not (search "pin" (string-downcase (prin1-to-string typed)))) "not which field")
      (ok (equal typed (outcome "1")) "nor how much")
      (ok (equal typed (outcome "1234" "")) "nor whether it was emptied again")))
  (with-note (run :model (:only-secret t))
    (let ((agent (make-headless-view run :id :bot :principal '(:agent "Bot"))))
      (types run "pin" "1234")
      (let* ((pin (ui-handle run (note-path "pin")))
             (result (headless-view-fire agent +note+ :close))
             (because (getf (ui-explain run :bot (getf result :id)) :because)))
        (ok (eq :filling-in (getf result :reason)))
        (ok because)
        (ok (notany (lambda (fact) (member pin (rest fact))) because) "no fact names the field")))))

;;; ---- The rule is the program's ----

(deftest a-program-names-another-way-to-close
  (with-note (run)
    (types run "title" "ab")
    (ok (null (reason-of run (append +note+ '((:run-key "discard"))) :click))
        "a button that closes by another message is not known"))
  (with-note (run :event-rules (append (ui-event-rules)
                                       '((stack-logic:rule (:closes ?e ?d)
                                          :- (:event ?e ?v ?b :click ?c)
                                          (:run-key ?b "discard") (:run-key ?d "note")))))
    (ok (null (reason-of run '("w" "other") :click)))
    (types run "title" "ab")
    (ok (eq :filling-in (reason-of run (append +note+ '((:run-key "discard"))) :click)))
    (ok (note-open-p run))))

(deftest a-program-lets-an-agent-close
  (with-note (run :event-rules (append (ui-event-rules)
                                       '((stack-logic:rule (:excused ?e) :- (:event ?e ?v ?h :close ?c)))))
    (types run "title" "ab")
    (ok (null (reason-of run +note+ :close)))))

;;; ---- What is kept ----

(deftest a-value-the-view-owns-is-kept-when-the-form-goes
  (with-note (run)
    (types run "body" "Two litres")
    (approving 'approve (lambda () (ui-act +note+ :close :run run)))
    (ok (not (note-open-p run)))
    (send-step run '(:put :open t))
    (ok (equal "Two litres" (getf (ui-node-state (note-path "body") :run run) :value)))))
