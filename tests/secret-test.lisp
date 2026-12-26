(in-package #:ui-protocol/tests)

;;; secret-test (0.10.2, ui-protocol#56): the value of a node marked :A11Y
;;; (:SECRET T) leaves the run in two ways only: to the program (its messages,
;;; its model, UI-RESTORATION for a view-owned value) and to a display. Every
;;; other way out is searched for the text of the secret here.

(defparameter +secret+ "hunter2")

(defun secret-in-p (object)
  "Is the text of the secret in OBJECT, printed?"
  (and (search +secret+ (let ((*print-circle* t)) (prin1-to-string object))) t))

(defun secret-program (&optional update)
  "A window of secret fields: p and c hold the secret, i is view-owned, t is for
typing, and form f has the secret field s."
  (make-program
   :update (or update (lambda (model message) (cons message model)))
   :view (lambda (model)
           (declare (ignore model))
           (window (list (text-input "p" :label "P" :value +secret+ :on-change '(:p)
                                         :a11y '(:secret t) :key "p")
                         (combobox "c" nil :label "C" :value +secret+ :text +secret+ :free t
                                           :on-change '(:c) :a11y '(:secret t) :key "c")
                         (text-input "i" :label "I" :initial-value +secret+
                                         :a11y '(:secret t) :key "i")
                         (text-input "t" :label "T" :on-change '(:typed) :a11y '(:secret t)
                                         :key "t")
                         (form (list (text-input "s" :label "S" :value +secret+
                                                     :a11y '(:secret t) :key "s"))
                               :on-submit '(:login) :key "f"))
                   :key "w"))))

(defun captured-debug-log (thunk)
  "CAPTURED-LOG from the level :debug."
  (captured-log (lambda ()
                  (let ((stack-log:*log-level* :debug))
                    (funcall thunk)))))

(deftest secret-not-in-node-state
  (with-agent-run (ui (secret-program))
    (ok (equal '(:value :redacted) (ui-node-state '("w" "i") :run ui)) "the initial value")
    (ui-act '("w" "i") :change :value "hunter2-typed" :run ui)
    (ok (equal '(:value :redacted) (ui-node-state '("w" "i") :run ui)) "a value a view holds")
    (ok (not (secret-in-p (loop for key in '("p" "c" "i" "t")
                                collect (ui-node-state (list "w" key) :run ui)
                                collect (ui-node-props (list "w" key) :run ui)))))))

(deftest secret-not-in-tree
  (with-agent-run (ui (secret-program))
    (let* ((tree (ui-tree :run ui))
           (combobox (ui-tree :run ui :root '("w" "c"))))
      (ok (eq :redacted (getf combobox :value)))
      (ok (eq :redacted (getf combobox :text)) "the text of a combobox too")
      (ok (not (secret-in-p tree)))
      (ok (not (secret-in-p (ui-tree-text tree)))))))

(deftest secret-not-in-log
  (with-agent-run (ui (secret-program))
    (let ((log (captured-debug-log
                (lambda ()
                  (ui-act '("w" "t") :change :value +secret+ :run ui)
                  (ui-act '("w" "i") :change :value +secret+ :run ui)
                  (ui-act '("w" "f") :submit :run ui)))))
      (ok (= 3 (length (agent-log-lines log))))
      (ok (not (secret-in-p log)))
      (ok (not (secret-in-p (ui-act-log :run ui)))))))

(deftest secret-not-in-stale-change
  (with-agent-run (ui (secret-program))
    (let ((condition (refusal (lambda ()
                                (ui-act '("w" "p") :change :value "hunter2-new"
                                                        :saw "other" :run ui)))))
      (ok (typep condition 'ui-stale-change))
      (ok (eq :redacted (ui-stale-change-current condition)))
      (ok (not (secret-in-p (list (princ-to-string condition) (ui-error-payload condition)
                                  (ui-stale-change-text condition))))))))

(deftest secret-not-in-reports-of-the-run
  (with-agent-run (ui (secret-program))
    (let* ((view (make-headless-view ui :principal "Ada"))
           (watched (make-instance 'collector))
           (token (ui-watch (lambda (plist) (collector-add watched plist)) :run ui)))
      (unwind-protect
           (progn
             (headless-view-fire view '("w" "t") :change +secret+)
             (ui-step ui)
             (ui-act '("w" "p") :change :value +secret+ :run ui)
             (ok (not (secret-in-p (list (ui-facts ui)
                                         (multiple-value-list (ui-changes-since 0 :run ui))
                                         (ui-view-results ui (headless-view-id view))
                                         (multiple-value-list
                                          (ui-explain ui (headless-view-id view) 1))
                                         (collector-items watched))))))
        (ui-unwatch token)))))

(defun failing-update (model message)
  "Fails on what :TYPED and :LOGIN bring, with the value in the program's text."
  (if (member (first message) '(:typed :login))
      (error "cannot take ~S" (second message))
      (cons message model)))

(deftest secret-not-in-update-error
  (with-agent-run (ui (secret-program #'failing-update))
    (flet ((failure (thunk)
             (handler-case (progn (funcall thunk) nil)
               (ui-update-error (condition) condition))))
      (let ((typed (failure (lambda ()
                              (ui-act '("w" "t") :change :value +secret+ :run ui))))
            (login (failure (lambda () (ui-act '("w" "f") :submit :run ui)))))
        (ok (equal '(:typed :redacted) (ui-error-ui-message typed)))
        (ok (equal '(:login :redacted) (ui-error-ui-message login)) "a form with a secret field")
        (ok (not (secret-in-p (princ-to-string typed))))
        (ok (not (secret-in-p (princ-to-string login))))
        (ok (search "SIMPLE-ERROR" (princ-to-string typed)) "the report names the cause")
        (ok (search +secret+ (princ-to-string (ui-error-cause typed)))
            "the program's own condition is as it was")))))

(deftest secret-not-in-the-log-of-a-trial
  (with-agent-run (ui (secret-program #'failing-update))
    (let ((log (captured-debug-log
                (lambda ()
                  (handler-case (handler-bind
                                    ((ui-stale-change
                                       (lambda (c) (invoke-restart (find-restart 'rebase c)))))
                                  (ui-act '("w" "t") :change :value +secret+ :saw "x" :run ui))
                    (ui-update-error () nil))))))
      (ok (find "ui-update signalled in a trial" log :key #'second :test #'equal))
      (ok (not (secret-in-p log))))))

(deftest secret-not-in-snapshot
  (with-agent-run (ui (secret-program #'failing-update))
    (let* ((during nil)
           (inspection (ui-inspect ui :on-stop
                                   (answer-with 'skip-message
                                                (lambda (inspection stop)
                                                  (push stop during)
                                                  (push (ui-inspection-snapshot inspection)
                                                        during))))))
      (with-ui-debugger (inspection)
        (ui-act '("w" "t") :change :value +secret+ :run ui))
      (ok (= 2 (length during)) "the update error is a stop")
      (ok (not (secret-in-p during)))
      (ok (not (secret-in-p (ui-inspection-snapshot inspection)))))))

(deftest secret-reaches-the-program
  (with-agent-run (ui (secret-program))
    (ui-act '("w" "t") :change :value +secret+ :run ui)
    (ui-act '("w" "f") :submit :run ui)
    (ok (equal `((:login (:s ,+secret+)) (:typed ,+secret+)) (ui-model ui))
        "messages carry the value")
    (ui-act '("w" "i") :change :value "hunter2-typed" :run ui)
    (ok (equal '((("w" "i") :value "hunter2-typed")) (ui-restoration ui :display))
        "a view-owned value: UI-RESTORATION, on the UI thread")))

(deftest ordinary-update-error-shows-its-message
  (with-agent-run (ui (fixed-view (lambda (model)
                                    (declare (ignore model))
                                    (window (list (text-input "t" :label "T" :on-change '(:typed)
                                                                  :key "t"))
                                            :key "w")))
                      :access :act)
    (setf (slot-value (ui-run-program ui) 'update) #'failing-update)
    (ok (search "abc" (handler-case (ui-act '("w" "t") :change :value "abc" :run ui)
                        (ui-update-error (condition) (princ-to-string condition)))))))
