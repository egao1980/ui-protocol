(in-package #:ui-protocol/tests)

;;; command-form-test (slice UC, "The form for missing arguments"): the fields, what
;;; is sent, the errors that stay at their field, and the caller of a sent form.

(defun uct-open-form (run &optional (message '(uct-fill))) (uct-person-sends run message))
(defun uct-field-class (run name) (snap-class (apply #'snap run (uct-field name))))
(defun uct-field-prop (run name prop) (uct-prop run (uct-field name) prop))
(defun uct-form-errors (run)
  "The names of the fields that show an :ERROR."
  (loop for name in (apply #'child-keys run +uct-form+)
        when (uct-field-prop run name :error) collect name))
(defun uct-fill-enough (run)
  "Every required field of uct-fill."
  (uct-fill run "due-date" "May" "level" 3)
  (uct-fill run "kind" (uct-option run "kind" "large")))

(deftest form-of-the-missing-arguments
  (with-uct (run)
    (uct-open-form run '(uct-fill :due-date "May" :level 3))
    (ok (eq :form (uct-shown run)))
    (ok (equal "Fill it in" (uct-prop run +uct-dialog+ :title)) "the label of the command")
    (ok (eq t (uct-prop run +uct-dialog+ :modal)))
    (ok (equal '("flag" "plain-flag" "kind" "word" "count" "colour" "weight" "ratio" "remark"
                 "run" "cancel")
               (apply #'child-keys run +uct-form+))
        "one field for each argument not supplied, in order, then the two buttons")
    (ok (eq 'submit-button (uct-field-class run "run")))
    (ok (eq 'button (uct-field-class run "cancel")))
    (ok (null (uct-ran run)))))

(deftest-parametrize form-field-of-a-type
    ((name class required label)
     :ids ("string" "boolean" "strings" "keywords" "numbers" "enum" "range" "integer"
           "number" "default")
     ("due-date" 'text-input t "Due date")
     ("flag" 'checkbox nil "Flag")
     ("kind" 'select-input t "Kind")
     ("word" 'select-input nil "Word")
     ("count" 'select-input nil "Count")
     ("colour" 'select-input nil "Colour")
     ("level" 'number-input t "Level")
     ("weight" 'number-input nil "Weight")
     ("ratio" 'number-input nil "Ratio")
     ("remark" 'text-input nil "Remark"))
  (with-uct (run)
    (uct-open-form run)
    (ok (eq class (uct-field-class run name)))
    (ok (equal label (uct-field-prop run name :label)))
    (ok (eq required (and (uct-field-prop run name :required) t)))
    (ok (null (uct-field-prop run name :error)))))

(deftest form-field-details
  (with-uct (run)
    (uct-open-form run)
    (ok (equal "When it is due" (uct-field-prop run "due-date" :description)))
    (ok (eql 1 (uct-field-prop run "level" :min)))
    (ok (eql 9 (uct-field-prop run "level" :max)))
    (ok (eql 10 (uct-field-prop run "weight" :min)))
    (ok (eql 20 (uct-field-prop run "weight" :max)))
    (ok (= 2 (length (uct-field-prop run "kind" :options))))
    (ok (= 3 (length (uct-field-prop run "count" :options))))
    (ok (= 3 (length (uct-field-prop run "colour" :options))))
    (ok (equal "none yet" (uct-field-prop run "remark" :value)) "a default is there")
    (ok (uct-field-prop run "flag" :checked) "also a true one")
    (ok (not (uct-field-prop run "plain-flag" :checked)))))

(deftest form-sends-what-fits
  (with-uct (run)
    (uct-open-form run)
    (uct-fill-enough run)
    (uct-fill run "level" "4" "weight" 12 "plain-flag" t)
    (uct-fill run "word" (uct-option run "word" "hard")
                  "count" (uct-option run "count" "2")
                  "colour" (uct-option run "colour" "green"))
    (uct-submit run)
    (ok (equal '((uct-fill :due-date "May" :flag t :plain-flag t :kind "large" :word :hard
                           :count 2 :colour :green :level 4 :weight 12 :remark "none yet"))
               (uct-ran run))
        "in declaration order; ratio was left empty")
    (ok (null (uct-shown run)))))

(deftest form-not-checked-and-empty
  (with-uct (run)
    (uct-open-form run)
    (uct-fill-enough run)
    (uct-fill run "flag" nil "remark" "")
    (uct-submit run)
    (let ((arguments (rest (first (uct-ran run)))))
      (ok (null (getf arguments :flag :absent)) "not checked is NIL, whatever the default")
      (ok (eq :absent (getf arguments :remark :absent)) "an emptied field is not supplied")
      (ok (eq :absent (getf arguments :word :absent))))))

(deftest form-keeps-what-was-supplied
  (with-uct (run)
    (uct-open-form run '(uct-rename :title "Draft"))
    (uct-fill run "note" 42)
    (uct-submit run)
    (ok (equal '((uct-rename :note 42 :title "Draft")) (uct-ran run)))))

(deftest form-error-stays-at-its-field
  (with-uct (run)
    (uct-open-form run)
    (uct-fill-enough run)
    (uct-fill run "level" 77 "due-date" "mandrake")
    (uct-submit run)
    (ok (eq :form (uct-shown run)) "the form stays")
    (ok (null (uct-ran run)))
    (ok (equal '("level") (uct-form-errors run)))
    (ok (stringp (uct-field-prop run "level" :error)))
    (ok (equal "mandrake" (uct-field-prop run "due-date" :value)) "what was typed stays")
    (ok (eql 77 (uct-field-prop run "level" :value)))
    (uct-fill run "level" 7)
    (uct-submit run)
    (ok (equal "mandrake" (getf (rest (first (uct-ran run))) :due-date)))
    (ok (eql 7 (getf (rest (first (uct-ran run))) :level)))))

(deftest form-required-field-left-empty
  (with-uct (run)
    (uct-open-form run)
    (uct-submit run)
    (ok (equal '("due-date" "kind" "level") (uct-form-errors run)))
    (ok (null (uct-ran run)))
    (uct-fill-enough run)
    (uct-submit run)
    (ok (= 1 (length (uct-ran run))))))

(deftest form-no-commit-per-letter
  (with-uct (run)
    (uct-open-form run)
    (let ((commit (ui-run-commit run)))
      (uct-fill run "due-date" "M" "due-date" "Ma" "due-date" "May" "level" 3)
      (ok (eq :form (uct-shown run)))
      (ok (= commit (ui-run-commit run))))))

(deftest form-cancel
  (with-uct (run)
    (uct-open-form run)
    (uct-fire run (uct-field "cancel") :click)
    (ok (null (uct-shown run)))
    (uct-open-form run)
    (uct-fire run +uct-dialog+ :close)
    (ok (null (uct-shown run)))
    (ok (null (uct-ran run)))
    (ok (null (stack-ui-commands:command-surfaces (ui-model run))))))

(deftest form-then-approval
  (with-uct (run)
    (uct-open-form run '(uct-tag))
    (uct-fill run "tag" "red")
    (uct-submit run)
    (ok (eq :alert (uct-shown run)))
    (ok (null (uct-ran run)))
    (uct-answer run "Run")
    (ok (equal '((uct-tag :tag "red")) (uct-ran run)))
    (ok (null (uct-shown run)))))

(deftest form-is-judged-again
  (with-uct (run)
    (uct-open-form run '(uct-rename :title "Draft"))
    (uct-fill run "note" 42)
    (uct-send run '(:mode "read-only"))
    (uct-submit run)
    (ok (null (uct-ran run)))))

(deftest form-an-agent-sends
  (with-uct (run)
    (uct-open-form run '(uct-archive))
    (uct-act run (uct-field "note") :change :value 5)
    (uct-act run +uct-form+ :submit)
    (ok (null (uct-ran run)) "forbidden for agents, whoever opened the form"))
  (with-uct (run)
    (uct-open-form run '(uct-note))
    (uct-act run (uct-field "text") :change :value "hello")
    (uct-act run +uct-form+ :submit)
    (ok (equal '(((uct-note :text "hello") (:agent "bot") :agent "bot")) (uct-got run))
        "the agent is the caller"))
  (with-uct (run)
    (uct-open-form run '(uct-tag))
    (uct-act run (uct-field "tag") :change :value "red")
    (uct-act run +uct-form+ :submit)
    (ok (search "The agent \"bot\"" (uct-alert-text run)) "and the one the alert names"))
  (with-uct (run nil :agent-access (uct-access '(forbid :id "uct-none" :action "command")))
    (uct-open-form run '(uct-note))
    (uct-act run (uct-field "text") :change :value "hello")
    (uct-act run +uct-form+ :submit)
    (ok (null (uct-ran run)) "the access policy is asked too")))

(deftest form-is-not-for-an-agent-s-request
  (with-uct (run)
    (uct-agent-sends run '(uct-rename :note 1))
    (ok (null (uct-shown run)))
    (ok (null (uct-ran run)))))

(deftest form-of-the-program-s-request
  (with-uct (run)
    (uct-send run '(uct-rename :note 1))
    (ok (eq :form (uct-shown run)))))

(deftest form-and-palette-take-the-focus
  (with-uct (run (uct-program :surfaces-at '("main")))
    (flet ((focused-p (path)
             (let ((focus (headless-focus (backend-of run))))
               (and focus (eql focus (ui-handle run path))))))
      (uct-open-form run '(uct-rename :note 1))
      (ok (focused-p (uct-field "title")) "the first field")
      (uct-fire run (uct-field "cancel") :click)
      (uct-open-palette run)
      (ok (focused-p +uct-line+)))))
