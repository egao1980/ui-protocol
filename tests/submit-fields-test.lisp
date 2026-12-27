(in-package #:ui-protocol/tests)

;;; submit-fields-test (0.24.0, ui-protocol#53): the field rule of a form's :submit is
;;; one exported function, and a payload that names no fields of the form is refused, not
;;; applied with every value lost. (WITH-FORM and SUBMITTED: read-only-test.)

(defun every-kind-of-field (model)
  (declare (ignore model))
  (list (text-input "name" :key "name" :value "Grace" :on-change :typed)
        (stack (list (number-input "Age" :key "age" :value 36)) :key "inner")
        (text-input "Case" :key "case" :value nil)
        (checkbox "on" :key "on" :value "yes" :checked t)
        (checkbox "off" :key "off" :checked nil)
        (switch "lit" :key "lit" :checked t)
        (switch "dark" :key "dark" :checked nil)
        (submit-button "Send" :key "send")))

(defparameter +every-field+
  '(:name "Grace" :age 36 :case "" :on "yes" :lit "on"))

(deftest the-field-rule-of-a-form
  (let ((form (form (every-kind-of-field nil) :key "f")))
    (ok (equal +every-field+ (ui-form-fields form)) "a form as the program wrote it")
    (ok (equal '() (ui-form-fields (form '() :key "f")))))
  (testing "another representation of the tree, by its three readers"
    (with-form (run #'every-kind-of-field)
      (ok (equal +every-field+
                 (ui-form-fields (snap run "w" "f")
                                 :class #'snap-class
                                 :prop (lambda (node prop)
                                         (cdr (assoc prop (snap-props node))))
                                 :children #'snap-children)))))
  (testing "an agent, the display and a view submit by it"
    (with-form (run #'every-kind-of-field)
      (ui-act '("w" "f") :submit :run run)
      (fire-step run '("w" "f") :submit)
      (ok (eq :applied (first (submitted run (list +every-field+)))))
      (ui-step run)
      (ok (equal (loop repeat 3 collect (list :save +every-field+))
                 (messages run))))))

(deftest what-the-view-owns-is-in-an-agent-s-submit
  (with-form (run (lambda (model)
                    (declare (ignore model))
                    (list (text-input "own" :key "own" :initial-value "first")
                          (checkbox "tick" :key "tick" :initial-checked t))))
    (ui-act '("w" "f") :submit :run run)
    (ui-act '("w" "f" "own") :change :value "typed" :run run)
    (ui-act '("w" "f" "tick") :change :value nil :run run)
    (ui-act '("w" "f") :submit :run run)
    (ok (equal '((:save (:own "first" :tick "on")) (:save (:own "typed")))
               (messages run)))))

(defun two-fields (model)
  (list (text-input "name" :key "name" :value (getf model :name) :on-change :typed)
        (if (getf model :other)
            (text-input "other" :key "other" :value "")
            (combobox "city" nil :label "City" :key "city"))))

(deftest-parametrize a-submit-that-names-no-fields
    ((payload text)
     :ids ("strings" "one-string" "another-case" "unknown" "half-unknown" "odd" "no-list" "two" "dotted")
     ('(("name" "hunter2" "city" "hunter3")) "submit: 2 of the names in the payload for w/f are not keywords")
     ('((:city "" "name" "hunter2")) "submit: 1 of the names in the payload for w/f is not a keyword")
     ('((:|name| "hunter2")) "submit: 1 of the names in the payload for w/f is no field of the form")
     ('((:hunter2 "x" :other "y")) "submit: 2 of the names in the payload for w/f are no fields of the form")
     ('((:name "hunter2" :other "y")) "submit: 1 of the names in the payload for w/f is no field of the form")
     ('((:name "hunter2" :city)) "submit: the payload for w/f is no plist of field names and values")
     ('("name=hunter2") "submit: the payload for w/f is no plist of field names and values")
     ('((:name "hunter2") (:city "")) "submit: the payload for w/f is no plist of field names and values")
     ('((:name . "hunter2")) "submit: the payload for w/f is no plist of field names and values"))
  (with-form (run #'two-fields)
    (testing "from a view: a refusal it can explain"
      (ok (equal (list :submit text :none) (submitted run payload))))
    (testing "from the display: the program is warned"
      (let ((warnings '()))
        (handler-bind ((ui-backend-warning (lambda (warning)
                                             (push warning warnings)
                                             (muffle-warning warning))))
          (apply #'fire-step run '("w" "f") :submit payload))
        (ok (= 1 (length warnings)))
        (ok (search (subseq text (length "submit: ")) (princ-to-string (first warnings))))
        (ok (not (search "hunter" (format nil "~A ~:*~S" (first warnings)))))))
    (ok (null (messages run)) "the program saw neither")))

(deftest a-submit-that-names-the-fields
  (with-form (run #'two-fields)
    (dolist (payload '(((:name "Ada" :city "Paris")) ((:name "Ada")) ((:city "Paris")) (()) ()))
      (ok (eq :applied (first (submitted run payload))) (format nil "~S" payload)))))

(deftest a-field-that-has-gone-since
  ;; the person could not know: the submit is taken, as before
  (with-form (run #'two-fields :other t)
    (let ((before (ui-run-commit run)))
      (send-step run '(:put :other nil))
      (ok (eq :applied (first (submitted run '((:name "Ada" :other "x")) :commit before))))
      (ok (eq :submit (first (submitted run '(("name" "Ada" "other" "x")) :commit before))))
      (ok (eq :submit (first (submitted run '((:name "Ada" :other "x")))))))))

(deftest a-form-with-no-field-the-protocol-knows
  ;; its fields may be nodes of another system: the names are keywords, and that is all
  ;; that can be said (events-test, HANDLER-PAYLOAD-RULES, has the display's)
  (with-form (run (constantly '()))
    (ok (eq :applied (first (submitted run '((:name "Ada"))))))
    (ok (eq :submit (first (submitted run '(("name" "Ada"))))))))

(deftest a-refused-submit-makes-no-symbol
  (with-form (run #'two-fields)
    (let ((name (format nil "FIELD-~36R" (random (expt 36 12)))))
      (ok (eq :submit (first (submitted run (list (list name "x"))))))
      (ok (null (find-symbol name :keyword))))))

(deftest the-names-of-a-secret-form
  (with-form (run (lambda (model)
                    (declare (ignore model))
                    (list (stack (list (text-input "hunter2" :key "x" :value ""))
                                 :key "s" :a11y '(:secret t)))))
    (let ((told (submitted run '((:hunter3 "x")))))
      (ok (eq :submit (first told)))
      (ok (not (search "hunter" (format nil "~(~S~)" told)))))))
