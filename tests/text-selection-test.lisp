(in-package #:ui-protocol/tests)

;;; text-selection-test (0.17.0, ui-protocol#83): an agent reads the caret and the
;;; selection of a text field, sets them, and puts text in at the caret. The headless
;;; backend is the one that reports them, when its capabilities say so; UI-FIRE with
;;; the same two words is the person at the display.

(defparameter *clef* (string (code-char #x1D11E))
  "One character outside the BMP: two UTF-16 units, four UTF-8 bytes.")

(defun field-view (model)
  (destructuring-bind (&key (value "ab") secret read-only (enabled t) upcase &allow-other-keys) model
    (window (list (text-input "x" :label "X" :key "x" :on-change '(:typed)
                                  :value (if upcase (string-upcase value) value)
                                  :read-only read-only :enabled enabled
                                  :a11y (and secret '(:secret t)))
                  (textarea "n" :label "N" :key "n" :initial-value (format nil "one~%two"))
                  (text-input "q" :label "Q" :key "q" :value "quiet")
                  (number-input "i" :label "I" :key "i" :value 12 :on-change '(:number))
                  (button "B" :key "b" :on-click '(:clicked)))
            :key "w")))

(defun field-update (model message)
  "The model is a plist; :LOG has the messages, newest first."
  (let ((model (list* :log (cons message (getf model :log)) model)))
    (case (first message)
      (:typed (list* :value (second message) model))
      (:put (append (rest message) model))
      (t model))))

(defmacro with-field ((run &key model (capabilities ''(:text-selection t)) (access :act)) &body body)
  `(with-agent-run (,run (make-program :model ,model :view #'field-view :update #'field-update)
                         :access ,access
                         :backend (make-instance 'headless-backend :capabilities ,capabilities))
     ,@body))

(defun field-node (run &optional (key "x"))
  (ui-tree :run run :root (list "w" key)))

(defun shows (run &optional (key "x"))
  "-> (value caret selection) as an agent reads them."
  (let ((node (field-node run key)))
    (list (getf node :value) (getf node :caret :none) (getf node :selection :none))))

(defun messages (run)
  (reverse (getf (ui-model run) :log)))

(defun act (run action &optional value (key "x") &rest options)
  (apply #'ui-act (list "w" key) action :value value :run run options))

;;; ---- Reading ----

(deftest an-agent-reads-the-caret
  (with-field (run)
    (fire-step run '("w" "x") :select-text 1 1)
    (ok (equal '("ab" 1 :none) (shows run)))
    (fire-step run '("w" "x") :select-text 2 0)
    (ok (equal '("ab" 0 (2 0)) (shows run)) "the anchor first, then the caret")
    (let ((node (field-node run)))
      (ok (equal '(:change :focus :select-text :insert-text) (getf node :actions))))
    (ok (search "= \"ab\" (selection 2-0)" (ui-tree-text (field-node run))))
    (fire-step run '("w" "x") :select-text 1 1)
    (ok (search "= \"ab\" (caret 1)" (ui-tree-text (field-node run))))
    (ok (equal '(:caret 1) (ui-node-state '("w" "x") :run run)))
    (testing "a view-owned value"
      (fire-step run '("w" "n") :select-text 3 4)
      (ok (equal (list :value (format nil "one~%two") :caret 4 :selection '(3 4))
                 (ui-node-state '("w" "n") :run run))))
    (testing "another view: where its caret is now, the run is not told"
      (let ((view (make-headless-view run)))
        (ok (null (ui-node-state '("w" "x") :run run :view (headless-view-id view))))))
    (testing "no text field"
      (dolist (key '("i" "b"))
        (ok (eq :none (second (shows run key))))
        (ok (null (intersection '(:select-text :insert-text)
                                (getf (field-node run key) :actions))))))))

(deftest a-backend-that-reports-no-caret
  (with-field (run :capabilities '(:tray t))
    (ok (equal '("ab" :none :none) (shows run)))
    (ok (equal '(:change :focus) (getf (field-node run) :actions)))
    (ok (null (ui-node-state '("w" "x") :run run)))
    (loop for (action value) in '((:select-text (0 1)) (:insert-text "!"))
          do (ok (equal (list :no-handler action '("w" "x"))
                        (refusal-facts (refusal (lambda () (act run action value)))))))
    (ok (null (messages run)))))

(defclass mute-backend (ui-backend) ())

(deftest the-defaults-of-the-protocol
  (ok (null (backend-text-selection (make-instance 'mute-backend) 1)) "no caret")
  (dolist (action '(:select-text :insert-text))
    (ok (signals (backend-perform (make-instance 'mute-backend) 1 action '("x")) 'ui-error)
        "never taken for done")))

;;; ---- Setting ----

(deftest an-agent-sets-the-selection
  (with-field (run)
    (ok (equal '(:ops 0 :changed nil :closed nil) (act run :select-text '(0 2))))
    (ok (equal '("ab" 2 (0 2)) (shows run)))
    (act run :select-text '(1 1))
    (ok (equal '("ab" 1 :none) (shows run)))
    (ok (null (messages run)) "no event")
    (testing "a place the text does not have"
      (let ((c (refusal (lambda () (act run :select-text '(0 3))))))
        (ok (equal '(:outside-text :select-text ("w" "x")) (refusal-facts c)))
        (ok (search "OUTSIDE-TEXT" (string-upcase (princ-to-string c)))))
      (ok (equal '("ab" 1 :none) (shows run)) "it is not moved to a place near it"))
    (testing "what is no selection"
      (dolist (value '(nil 1 (1) (0 -1) (0 1 2) "a"))
        (ok (signals (act run :select-text value) 'type-error))))))

;;; ---- Inserting ----

(deftest an-agent-inserts-at-the-caret
  (with-field (run)
    (fire-step run '("w" "x") :select-text 1 1)
    (let ((report (act run :insert-text "--")))
      (ok (equal "a--b" (snap-prop run '("w" "x") :value)))
      (ok (equal '("a--b" 3 :none) (shows run)) "the caret is behind it")
      (ok (equal '((:typed "a--b")) (messages run)) "one change")
      (ok (equal '(:ops :changed :closed) (loop for key in report by #'cddr collect key))))
    (testing "in place of the selection, whichever end the caret is at"
      (act run :select-text '(3 1))
      (act run :insert-text "+")
      (ok (equal '("a+b" 2 :none) (shows run))))
    (testing "nothing in place of it"
      (act run :select-text '(0 2))
      (act run :insert-text "")
      (ok (equal '("b" 0 :none) (shows run))))
    (ok (signals (act run :insert-text nil) 'type-error))
    (testing "a view-owned value"
      (fire-step run '("w" "n") :select-text 3 4)
      (act run :insert-text "+" "n")
      (ok (equal '("one+two" 4 :none) (shows run "n"))))))

(deftest a-letter-typed-between-the-read-and-the-act
  (with-field (run)
    (fire-step run '("w" "x") :select-text 1 1)
    (let ((read (shows run)))
      (ok (equal '("ab" 1 :none) read))
      ;; the person types; the run has not handled it yet
      (ui-fire run '("w" "x") :insert-text "P")
      (act run :insert-text "-")
      (ok (equal "aP-b" (getf (ui-model run) :value)) "no letter is lost")
      (ok (equal '((:typed "aPb") (:typed "aP-b")) (messages run)) "two edits, in order")
      (ok (equal '("aP-b" 3 :none) (shows run))))
    (testing "and handled already"
      (fire-step run '("w" "x") :insert-text "Q")
      (act run :insert-text "-")
      (ok (equal "aP-Q-b" (getf (ui-model run) :value))))))

(deftest an-agent-that-says-what-it-read
  (with-field (run)
    (fire-step run '("w" "x") :select-text 1 1)
    (let ((commit (ui-run-commit run)))
      (fire-step run '("w" "x") :insert-text "P")
      (loop for (action value) in '((:insert-text "-") (:select-text (0 2)))
            do (ok (typep (refusal (lambda () (act run action value "x" :commit commit)))
                          'ui-stale-change)
                   "stale, as a :change is")
               (ok (typep (refusal (lambda () (act run action value "x" :saw "ab")))
                          'ui-stale-change)))
      (ok (equal '("aPb" 2 :none) (shows run)) "and nothing was done")
      (handler-bind ((ui-stale-change (lambda (c) (declare (ignore c)) (invoke-restart 'force))))
        (act run :insert-text "-" "x" :saw "ab"))
      (ok (equal "aP-b" (getf (ui-model run) :value)))
      (act run :select-text '(0 1) "x" :saw "aP-b")
      (act run :insert-text "A" "x" :saw "aP-b")
      (ok (equal "AP-b" (getf (ui-model run) :value))))))

(deftest the-program-has-the-last-word
  (with-field (run :model '(:upcase t))
    (ok (equal '("AB" 2 :none) (shows run)))
    (act run :insert-text "c")
    (ok (equal '("ABC" 3 :none) (shows run)))
    (send-step run '(:put :value "z"))
    (ok (equal '("Z" 1 :none) (shows run)) "a caret is held to a shorter text")))

;;; ---- Indices ----

(deftest an-index-counts-lisp-characters
  (let ((text (concatenate 'string "a" *clef* "b")))
    (with-field (run :model (list :value text))
      (ok (eql 3 (length text)))
      (ok (equal (list text 3 :none) (shows run)) "not UTF-16 units, not bytes")
      (act run :select-text '(1 2))
      (act run :insert-text (concatenate 'string *clef* *clef*))
      (ok (equal (list (concatenate 'string "a" *clef* *clef* "b") 3 :none) (shows run)))
      (ok (equal '(:outside-text :select-text ("w" "x"))
                 (refusal-facts (refusal (lambda () (act run :select-text '(5 5))))))))))

;;; ---- Refusals ----

(deftest-parametrize a-field-that-takes-no-text
    ((model key selects reason)
     :ids '("disabled" "read-only" "no-handler")
     :rows '(((:enabled nil) "x" nil :disabled)
             ((:read-only t) "x" t :no-handler)
             (() "q" t :no-handler)))
  (with-field (run :model model)
    (ok (equal reason (first (refusal-facts
                              (refusal (lambda () (act run :insert-text "!" key)))))))
    (ok (integerp (second (shows run key))) "its caret is still told")
    (if selects
        (progn (act run :select-text '(0 1) key)
               (ok (equal '(0 1) (third (shows run key))) "a person can select there, to copy"))
        (ok (equal reason (first (refusal-facts
                                  (refusal (lambda () (act run :select-text '(0 1) key))))))))
    (ok (null (messages run)))))

(defun change-policy (effect)
  "All is permitted, but for a :change of any field, which has EFFECT, a policy symbol."
  (stack-policy:make-policy
   :name "changes"
   :rules `((permit :id "all") (,effect :id "changes" :action "change"))))

(deftest an-insert-is-a-change-to-the-access-policy
  (with-field (run :access :read)
    (ok (integerp (second (shows run))) "reading is reading")
    (dolist (act '((:select-text (0 1)) (:insert-text "!")))
      (ok (eq :denied (first (refusal-facts
                              (refusal (lambda () (act run (first act) (second act))))))))))
  (testing "a rule written for :change before there was an insert"
    (with-field (run :access (change-policy 'forbid))
      (ok (eq :denied (first (refusal-facts (refusal (lambda () (act run :insert-text "!")))))))
      (act run :select-text '(0 1))
      (ok (equal '(0 1) (third (shows run)))))
    (with-field (run :access (change-policy 'ask))
      (handler-bind ((ui-action-needs-approval
                       (lambda (c) (declare (ignore c)) (invoke-restart 'approve))))
        (act run :insert-text "!"))
      (ok (equal "ab!" (getf (ui-model run) :value))))))

;;; ---- Secrets ----

(deftest a-secret-field-tells-no-place
  (with-field (run :model '(:secret t :value "hunter2"))
    (fire-step run '("w" "x") :select-text 2 5)
    (let ((node (field-node run)))
      (ok (eq :none (getf node :caret :none)))
      (ok (eq :none (getf node :selection :none)))
      (ok (equal '(:change :focus :insert-text) (getf node :actions))))
    (ok (null (ui-node-state '("w" "x") :run run)))
    (testing "no selection is set: whether it fits would tell the length"
      (dolist (value '((0 1) (0 99)))
        (ok (equal '(:no-handler :select-text ("w" "x"))
                   (refusal-facts (refusal (lambda () (act run :select-text value))))))))
    (testing "an insert goes in and tells nothing"
      (let ((report (act run :insert-text "-")))
        (ok (equal "hu-r2" (getf (ui-model run) :value)))
        (ok (equal '(:redacted) (getf (first (last (ui-act-log :run run))) :payload)))
        (ok (equal report (act run :insert-text ""))
            "the same answer when there was nothing to replace")
        (ok (equal report (act run :change "else")) "and as for a whole value")))
    (testing "what it saw is never right"
      (let ((c (refusal (lambda () (act run :insert-text "-" "x" :saw "else")))))
        (ok (typep c 'ui-stale-change))
        (ok (equal '(:redacted) (ui-error-payload c)))
        ;; the rules judge the text as it would be; the agent gets none of it
        (ok (not (search (getf (ui-model run) :value)
                         (format nil "~A ~S ~S" c (ui-stale-change-text c)
                                 (ui-stale-change-current c)))))))
    (testing "the mark goes"
      (send-step run '(:put :secret nil))
      (ok (integerp (second (shows run)))))))
