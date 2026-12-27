(in-package #:ui-protocol/tests)

;;; command-secret-test (slice UC, "A secret argument"): the value goes from the field
;;; to the program's update and nowhere else, and is never taken from a line or from an
;;; agent. The model is read only while the program has not got the value: afterwards it
;;; is in UCT-SEEN, where the program put it.

(defun uct-secret-p (object) (uct-has +uct-secret+ object))

(defmacro with-uct-witness ((run told) &body body)
  "BODY, then what a watcher of RUN and the log (from the level :debug) were told in it
is pushed on TOLD."
  (let ((watched (gensym)) (token (gensym)) (log (gensym)))
    `(let* ((,watched (make-instance 'collector))
            (,token (ui-watch (lambda (plist) (collector-add ,watched plist)) :run ,run))
            (,log (captured-debug-log (lambda () ,@body))))
       (wait-until (lambda () (collector-items ,watched)) :timeout 2)
       (ui-unwatch ,token)
       (push (list ,log (collector-items ,watched)) ,told))))

(deftest secret-argument-field
  (with-uct (run)
    (uct-person-sends run '(uct-login))
    (ok (eq 'text-input (uct-field-class run "password")))
    (ok (eq t (getf (uct-prop run (uct-field "password") :a11y) :secret)))
    (ok (equal "Password" (getf (uct-prop run (uct-field "password") :a11y) :label)))
    (ok (not (getf (uct-prop run (uct-field "user") :a11y) :secret))))
  (with-uct (run)
    (uct-person-sends run '(uct-unlock))
    (ok (eq 'text-input (uct-field-class run "pin")) "whatever its type")
    (uct-fill run "pin" "4711")
    (uct-submit run)
    (ok (equal '((uct-unlock :pin 4711)) (uct-ran run)))))

(deftest secret-typed-and-run
  (with-uct (run)
    (let ((told '()))
      (uct-person-sends run '(uct-login))
      (with-uct-witness (run told)
        (uct-fill run "user" "ann" "password" +uct-secret+)
        (ok (not (uct-secret-p (uct-readable run))) "typed")
        (uct-submit run))
      (ok (equal `((uct-login :user "ann" :password ,+uct-secret+)) (uct-ran run))
          "the program gets it")
      (ok (not (uct-secret-p (uct-readable run))) "sent")
      (ok (not (uct-secret-p told)) "the log and the watcher"))))

(deftest-parametrize secret-that-waits-for-approval
    ((label)
     :ids ("approved" "denied")
     ("Run")
     ("Do not run"))
  (with-uct (run)
    (let ((told '()))
      (uct-person-sends run '(uct-wipe))
      (with-uct-witness (run told)
        (uct-fill run "token" +uct-secret+)
        (uct-submit run))
      (ok (eq :alert (uct-shown run)))
      (ok (search "<hidden>" (uct-alert-text run)))
      (ok (not (uct-secret-p (uct-alert-text run))))
      (ok (not (uct-secret-p (uct-readable run))))
      (ok (not (uct-secret-p (ui-snapshot run))) "nor on the display")
      (ok (not (uct-secret-p (ui-model run))) "the model, printed")
      (ok (search "#<sealed>" (prin1-to-string (uct-state run))))
      (with-uct-witness (run told) (uct-answer run label))
      (ok (equal (if (equal label "Run") `((uct-wipe :token ,+uct-secret+)) '())
                 (uct-ran run)))
      (ok (not (uct-secret-p (uct-readable run))))
      (ok (not (uct-secret-p told))))))

(deftest secret-in-a-message-with-arguments
  ;; a program may send one itself: the alert and the state do not tell it
  (with-uct (run)
    (uct-send run `(uct-wipe :token ,+uct-secret+))
    (ok (eq :alert (uct-shown run)))
    (ok (not (uct-secret-p (uct-alert-text run))))
    (ok (not (uct-secret-p (ui-model run))))
    (ok (not (uct-secret-p (uct-readable run))))))

(deftest secret-that-does-not-fit
  (flet ((message (typed)
           (with-uct (run)
             (uct-person-sends run '(uct-unlock))
             (uct-fill run "pin" typed)
             (uct-submit run)
             (ok (eq :form (uct-shown run)))
             (ok (null (uct-ran run)))
             (ok (not (uct-has typed (uct-readable run))))
             (uct-prop run (uct-field "pin") :error))))
    (let ((one (message "99123")) (two (message "mandrake")))
      (ok (stringp one))
      (ok (equal one two) "a fixed text"))))

(defun uct-declare-login (&rest options)
  (apply #'stack-command:ensure-command 'uct-login
         :arguments '((user string)
                      (password string :annotations (:ui (:secret t))
                                       :description "Your password"))
         :documentation "Sign in" :groups '(uct) options))

(deftest secret-in-a-refused-form
  (with-uct (run nil :stale-rules +uct-rebase+)
    (uct-person-sends run '(uct-login))
    (let ((view (make-headless-view run :principal "Ada"))
          (told '()))
      (unwind-protect
           (progn
             (uct-declare-login :enabled-when '(policy uct-agents-only))
             (with-uct-witness (run told)
               (headless-view-fire view (uct-field "user") :change "ann")
               (headless-view-fire view (uct-field "password") :change +uct-secret+)
               (let ((result (headless-view-fire view +uct-form+ :submit
                                                 (list :user "ann" :password +uct-secret+))))
                 (ok (eq :unavailable (getf result :reason)))
                 (ok (not (uct-secret-p (multiple-value-list
                                         (ui-explain run (headless-view-id view)
                                                     (getf result :id))))))
                 (ok (not (uct-secret-p (ui-view-results run (headless-view-id view))))))
               (ui-step run)
               (uct-send run '(:other))))
        (uct-declare-login))
      (ok (equal '((:other)) (uct-ran run)))
      (ok (not (uct-secret-p (uct-readable run))))
      (ok (not (uct-secret-p told))))))

(deftest secret-not-in-a-tooltip
  ;; the proof of a rule about the argument would name its value
  (with-uct (run (uct-program
                  :body (lambda (model)
                          (declare (ignore model))
                          (list (stack-ui-commands:command-button
                                 'uct-vault :key "vault"
                                 :arguments (list :password +uct-secret+))))))
    (ok (snap run "main" "vault"))
    (ok (not (uct-secret-p (uct-prop run '("main" "vault") :tooltip))))
    (ok (not (uct-secret-p (ui-tree :run run))))))

(deftest-parametrize secret-in-the-line-is-cut
    ((before separator)
     :ids ("space" "tab" "capitals" "leading" "string" "keyword")
     ("uct-login" " ")
     ("uct-login" (string #\Tab))
     ("UCT-Login" " ")
     ("  uct-login" " ")
     ("uct-login" " ann \"")
     ("uct-login" " :password "))
  (with-uct (run)
    (uct-open-palette run)
    (let ((view (make-headless-view run))
          (told '())
          (since (ui-run-commit run)))
      (ui-ops run :clear t)
      (with-uct-witness (run told)
        (uct-type run (concatenate 'string before separator +uct-secret+)))
      (ok (not (uct-secret-p (uct-prop run +uct-line+ :value))) "the display")
      (ok (string-equal "uct-login" (string-trim '(#\Space #\Tab) (uct-prop run +uct-line+ :value)))
          "the name stays")
      (ok (stringp (uct-line-error run)))
      (ok (not (uct-secret-p (ui-ops run))) "no commit has it")
      (ok (not (uct-secret-p (headless-view-frames view))) "nor a view's frame")
      (ok (not (uct-secret-p (multiple-value-list (ui-changes-since since :run run)))))
      (ok (not (uct-secret-p (uct-readable run))))
      (ok (not (uct-secret-p (ui-model run))))
      (ok (not (uct-secret-p told))))
    (uct-fire run +uct-line+ :submit)
    (ok (eq :form (uct-shown run)) "Enter opens the form")))

(deftest secret-in-the-line-at-enter
  ;; Enter with a text no :change reported
  (with-uct (run)
    (uct-open-palette run)
    (uct-fire run +uct-line+ :submit (format nil "uct-login ann ~A" +uct-secret+))
    (ok (null (uct-ran run)))
    (ok (not (uct-secret-p (uct-readable run))))
    (ok (not (uct-secret-p (ui-model run))))))

(deftest-parametrize secret-is-not-an-agent-s-to-give
    ((invocation)
     :ids ("line" "line-keyword" "list" "misfit")
     ((format nil "uct-login ann ~S" +uct-secret+))
     ((format nil "uct-login :password ~S" +uct-secret+))
     ((list 'uct-login :user "ann" :password +uct-secret+))
     ((list 'uct-unlock :pin +uct-secret+)))
  (with-uct (run)
    (let ((told '()) reason text command report)
      (with-uct-witness (run told)
        (multiple-value-setq (reason text command report)
          (uct-refused (lambda () (uct-run-command run invocation))))
        (uct-send run '(:other)))
      (ok (eq :secret-argument reason))
      (ok (member command '("uct-login" "uct-unlock") :test #'equal))
      (ok (not (uct-secret-p (list text report))))
      (ok (not (uct-secret-p told)))
      (ok (not (uct-secret-p (uct-readable run))))
      (ok (equal '((:other)) (uct-ran run))))))

(deftest secret-an-agent-asks-for
  (with-uct (run)
    (ok (equal '(:status :form) (values (uct-run-command run "uct-login ann"))))
    (ok (eq :form (uct-shown run)))
    (ok (equal '("password" "run" "cancel") (apply #'child-keys run +uct-form+)))
    (uct-fill run "password" +uct-secret+)
    (ok (not (uct-secret-p (uct-readable run))))
    (uct-submit run)
    (ok (equal `(((uct-login :user "ann" :password ,+uct-secret+) (:agent "bot") :agent "bot"))
               (uct-got run))
        "the person sent it, and the caller is the agent that asked")
    (ok (not (uct-secret-p (uct-readable run)))))
  (with-uct (run)
    (uct-run-command run '(uct-wipe))
    (uct-fill run "token" +uct-secret+)
    (uct-submit run)
    (ok (search "The agent \"bot\"" (uct-alert-text run)))
    (ok (search "<hidden>" (uct-alert-text run)))
    (ok (not (uct-secret-p (uct-readable run))))))

(deftest secret-form-is-not-an-agent-s-to-send
  (with-uct (run)
    (uct-person-sends run '(uct-login :user "ann"))
    (uct-fill run "password" +uct-secret+)
    (ok (eq :filling-in (ui-error-reason (refusal (lambda () (uct-act run +uct-form+ :submit))))) "refused: a person is filling it in")
    (ok (null (uct-ran run)) "what the person typed is the person's to send")
    (ok (eq :form (uct-shown run)))
    (ok (not (uct-secret-p (uct-readable run))))
    (uct-submit run)
    (ok (= 1 (length (uct-ran run))))))

(deftest secret-default-is-not-told
  (with-uct (run)
    (ok (not (uct-has "default-key-551"
                      (let ((*ui-agent* "bot")) (stack-ui-commands:ui-commands :run run)))))
    (uct-open-palette run)
    (uct-type run "uct-preset")
    (ok (not (uct-has "default-key-551" (uct-readable run))))))
