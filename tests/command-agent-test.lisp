(in-package #:ui-protocol/tests)

;;; command-agent-test (slice UC, "Agents"): UI-COMMANDS and UI-RUN-COMMAND.

(defun uct-commands-of (run)
  (let ((*ui-agent* "bot")) (stack-ui-commands:ui-commands :run run)))
(defun uct-command-names (run) (mapcar (lambda (plist) (getf plist :name)) (uct-commands-of run)))
(defun uct-listing (run name)
  (find name (uct-commands-of run) :key (lambda (plist) (getf plist :name)) :test #'equal))
(defun uct-argument (listing name)
  (find name (getf listing :arguments) :key (lambda (plist) (getf plist :name)) :test #'equal))

;;; ---- UI-COMMANDS ----

(deftest ui-commands-of-an-agent
  (with-uct (run)
    (ok (equal '(:name "uct-rename" :label "Rename the note" :documentation "Rename a note"
                 :groups ("uct") :effect :write :availability :permit
                 :arguments ((:name "note" :type "integer" :required t
                              :description "The note to rename")
                             (:name "title" :type "string" :required t)))
               (uct-listing run "uct-rename")))
    (ok (eq :ask (getf (uct-listing run "uct-purge") :availability)))
    (ok (eq :destructive (getf (uct-listing run "uct-purge") :effect)))
    (ok (eq :ask (getf (uct-listing run "uct-careful") :availability)) "asked for an agent")
    (ok (null (getf (uct-listing run "uct-plain") :arguments)))
    (ok (not (intersection '("uct-archive" "uct-robot" "uct-outside") (uct-command-names run)
                           :test #'equal))
        "forbidden for the agent, for the person, and outside the groups")
    (uct-send run '(:mode "read-only"))
    (ok (null (uct-listing run "uct-rename")))))

(deftest ui-commands-arguments
  (with-uct (run)
    (let ((unit (uct-argument (uct-listing run "uct-size") "unit"))
          (password (uct-argument (uct-listing run "uct-login") "password")))
      (ok (not (getf unit :required)))
      (ok (equal "cm" (getf unit :default)))
      (ok (eq t (getf password :secret)))
      (ok (eq t (getf password :required)))
      (ok (not (getf (uct-argument (uct-listing run "uct-login") "user") :secret))))))

(deftest ui-commands-and-access
  (with-uct (run nil :agent-access :read)
    (ok (null (uct-commands-of run)) "it may run nothing"))
  (with-uct (run nil :agent-access :none)
    (ok (eq :denied (ui-error-reason (refusal (lambda () (uct-commands-of run)))))))
  (with-uct (run nil :agent-access (uct-access '(permit :id "uct-one" :action "command"
                                                 :resource "uct-plain")
                                               '(ask :id "uct-two" :action "command"
                                                 :resource "uct-note")))
    (ok (equal '("uct-plain" "uct-note") (uct-command-names run)))
    (ok (eq :permit (getf (uct-listing run "uct-plain") :availability)))
    (ok (eq :ask (getf (uct-listing run "uct-note") :availability)))))

(deftest agents-need-a-command-program
  (with-agent-run (run (make-program))
    (ok (signals (uct-commands-of run) 'ui-error))
    (ok (signals (uct-run-command run '(uct-plain)) 'ui-error))))

;;; ---- UI-RUN-COMMAND ----

(deftest ui-run-command-runs
  (with-uct (run (uct-program :body (lambda (model)
                                      (list (text (princ-to-string (length (uct-seen model)))
                                                  :key "count")))))
    (let ((before (ui-run-commit run)))
      (multiple-value-bind (result commit) (uct-run-command run "uct-rename 42 \"Draft\"")
        (ok (equal '(:status :ran) result))
        (ok (eql commit (ui-run-commit run)))
        (ok (< before commit) "the commit in which it ran"))
      (ok (equal '(((uct-rename :note 42 :title "Draft") (:agent "bot") :agent "bot"))
                 (uct-got run))))
    (ok (equal '(:status :ran)
               (values (uct-run-command run '(uct-rename :title "b" :note "7")))))
    (ok (equal '(uct-rename :note 7 :title "b") (second (uct-ran run))))
    (stack-ui-commands:ui-run-command '(uct-plain) :run (ui-run-name run))
    (ok (equal '(:agent "agent") (second (third (uct-got run))))
        "a run by its name, and the default of *UI-AGENT*")))

(deftest ui-run-command-asks
  (with-uct (run)
    (ok (equal '(:status :asked) (values (uct-run-command run "uct-purge"))))
    (ok (eq :alert (uct-shown run)))
    (ok (null (uct-ran run)))
    (ok (equal '(:status :asked) (values (uct-run-command run '(uct-tag :tag "a") :wait 30)))
        "on the UI thread nothing is waited for")
    (uct-act run (uct-alert run) :dismiss :value "Run")
    (ok (null (uct-ran run)) "it cannot say yes itself")
    (uct-answer run "Run")
    (ok (equal '(((uct-purge) (:agent "bot") :agent "bot")) (uct-got run)))))

(deftest-parametrize ui-run-command-refuses
    ((invocation reason command)
     :ids ("unknown" "unknown-list" "outside" "unreadable" "empty" "misfit" "unknown-argument"
           "for-people" "for-nobody" "incomplete" "the-program")
     ("uct-mandrake 1" :unknown-command nil)
     ('(uct-mandrake) :unknown-command nil)
     ('(uct-outside) :unknown-command nil)
     ("uct-note (mandrake" :unreadable nil)
     ("" :unreadable nil)
     ('(uct-rename :note "mandrake") :invalid "uct-rename")
     ('(uct-plain :mandrake 1) :invalid "uct-plain")
     ('(uct-archive :note 1) :unavailable "uct-archive")
     ('(uct-robot) :unavailable "uct-robot")
     ('(uct-rename :note 1) :incomplete "uct-rename")
     ('(uct-fussy) :refused "uct-fussy"))
  (with-uct (run)
    (multiple-value-bind (got text name report)
        (uct-refused (lambda () (uct-run-command run invocation)))
      (ok (eq reason got))
      (ok (equal command name))
      (ok (plusp (length text)))
      (ok (not (uct-has "mandrake" (list text report))) "no value and no word of the line"))
    (ok (null (uct-ran run)))
    (ok (null (uct-shown run)))))

(deftest ui-run-command-unknown-and-outside-are-one-answer
  (with-uct (run)
    (ok (equal (multiple-value-list (uct-refused (lambda () (uct-run-command run '(uct-nothing)))))
               (multiple-value-list (uct-refused (lambda () (uct-run-command run '(uct-outside)))))))))

(deftest ui-run-command-names-what-is-missing
  (with-uct (run)
    (ok (search "title" (nth-value 1 (uct-refused (lambda ()
                                                    (uct-run-command run '(uct-rename :note 1)))))))))

(deftest ui-run-command-busy
  (with-uct (run)
    (dotimes (i 8) (uct-run-command run (list 'uct-tag :tag (princ-to-string i))))
    (ok (eq :busy (uct-refused (lambda () (uct-run-command run '(uct-tag :tag "8"))))))))

(deftest-parametrize ui-run-command-line-is-data
    ((id line) :rows +uct-hostile-lines+)
  (let* ((name (uct-fresh-name)) (line (format nil line name)))
    (setf *uct-evaluated* nil)
    (with-uct (run)
      (multiple-value-bind (reason text command report)
          (uct-refused (lambda () (uct-run-command run line)))
        (declare (ignore command))
        (ok (member reason '(:unreadable :invalid)) id)
        (ok (not (uct-has name (list text report)))))
      (ok (null (uct-ran run))))
    (ok (null *uct-evaluated*))
    (ok (not (uct-interned-p name)))))

(deftest ui-run-command-long-and-deep-lines
  (with-uct (run)
    (dolist (line (list (uct-deep-line)
                        (format nil "uct-note \"~A\"" (make-string 4096 :initial-element #\x))))
      (multiple-value-bind (reason text command report)
          (uct-refused (lambda () (uct-run-command run line)))
        (declare (ignore command))
        (ok (eq :unreadable reason))
        (ok (< (+ (length text) (length report)) 1000) "a bounded refusal")))))

;;; ---- The access policy ----

(deftest ui-run-command-and-the-access-policy
  (with-uct (run nil :agent-access :read)
    (multiple-value-bind (reason text command)
        (uct-refused (lambda () (uct-run-command run '(uct-plain))))
      (declare (ignore text))
      (ok (eq :not-allowed reason))
      (ok (equal "uct-plain" command))))
  (with-uct (run nil :agent-access (uct-access '(ask :id "uct-ask" :action "command"
                                                 :when (effect "write"))
                                               '(ask :id "uct-ask-too" :action "command"
                                                 :resource "uct-purge")))
    (flet ((answering (restart invocation)
             (let ((asked 0))
               (values (uct-refused
                        (lambda ()
                          (handler-bind ((ui-action-needs-approval
                                           (lambda (c)
                                             (declare (ignore c))
                                             (incf asked)
                                             (when restart (invoke-restart restart)))))
                            (uct-run-command run invocation))))
                       asked))))
      (ok (eq :not-allowed (answering nil '(uct-plain))) "nobody was there to say yes")
      (ok (eq :not-allowed (answering 'deny '(uct-plain))))
      (ok (null (uct-ran run)))
      (multiple-value-bind (refused asked) (answering 'approve '(uct-plain))
        (ok (null refused))
        (ok (= 1 asked) "asked once, in the calling thread"))
      (ok (equal '((uct-plain)) (uct-ran run)))
      (ok (null (uct-shown run)) "the person in the window is not asked for it")
      (answering 'approve '(uct-purge))
      (ok (eq :alert (uct-shown run)) "the command's own question is the person's")
      (ok (= 1 (length (uct-ran run))))
      (uct-answer run "Run")
      (ok (equal '(uct-purge) (second (uct-ran run))) "the approval holds for this call"))))

;;; ---- From another thread ----

(defun call-with-uct-thread (function)
  "FUNCTION on a run that has a UI thread of its own."
  (let ((run (start-headless-ui (uct-program) :agent-access :act)))
    (unwind-protect (funcall function run)
      (when (ui-run-live-p run) (ui-stop run)))))

(defun uct-on (run function)
  "FUNCTION on RUN's UI thread, and its values."
  (ui-call function :run run :wait t))

(defun uct-person-does (run shown path event &rest payload)
  "Wait for the surface SHOWN, then the person's event. PATH may be UCT-ALERT: the question
that is shown by then."
  (wait-until (lambda () (uct-on run (lambda () (eq shown (uct-shown run))))))
  (uct-on run (lambda ()
                (apply #'ui-fire run (if (eq path 'uct-alert) (uct-alert run) path)
                       event payload))))

(defun uct-waiting (run invocation wait)
  "UI-RUN-COMMAND with WAIT on a thread of its own -> a function that waits for its
result: (values plist status)."
  (let* ((result nil)
         (status nil)
         (thread (bt:make-thread
                  (lambda ()
                    (multiple-value-setq (result status)
                      (call-with-deadline
                       (lambda () (values (uct-run-command run invocation :wait wait)))
                       :timeout 15)))
                  :name "ui-protocol uct agent")))
    (lambda ()
      (bt:join-thread thread)
      (values result status))))

(deftest ui-run-command-from-another-thread
  (call-with-uct-thread
   (lambda (run)
     (ok (equal '((:status :ran) :ok)
                (multiple-value-list
                 (call-with-deadline
                  (lambda () (values (uct-run-command run '(uct-note :text "a"))))
                  :timeout 15))))
     (ok (equal '((uct-note :text "a")) (uct-on run (lambda () (uct-ran run)))))
     (ok (uct-listing run "uct-rename"))
     (ok (eq :unavailable
             (uct-refused (lambda () (uct-run-command run '(uct-archive :note 1)))))))))

(deftest-parametrize ui-run-command-waits-for-the-person
    ((invocation shown path event payload expected)
     :ids ("yes" "no" "close" "cancel")
     ('(uct-purge) :alert 'uct-alert :button '("Run") '(:status :ran))
     ('(uct-purge) :alert 'uct-alert :button '("Do not run") '(:status :denied))
     ('(uct-purge) :alert 'uct-alert :close '() '(:status :denied))
     ('(uct-login :user "ann") :form (uct-field "cancel") :click '() '(:status :denied)))
  (call-with-uct-thread
   (lambda (run)
     (let ((result (uct-waiting run invocation 10)))
       (apply #'uct-person-does run shown path event payload)
       (ok (equal (list expected :ok) (multiple-value-list (funcall result))))))))

(deftest ui-run-command-waits-through-form-and-approval
  (call-with-uct-thread
   (lambda (run)
     (let ((result (uct-waiting run '(uct-wipe) 10)))
       (uct-person-does run :form (uct-field "token") :change +uct-secret+)
       (uct-person-does run :form +uct-form+ :submit)
       (uct-person-does run :alert 'uct-alert :button "Run")
       (ok (equal '((:status :ran) :ok) (multiple-value-list (funcall result))))))))

(deftest ui-run-command-wait-that-is-over
  (call-with-uct-thread
   (lambda (run)
     (ok (equal '((:status :asked) :ok)
                (multiple-value-list (funcall (uct-waiting run '(uct-purge) 0.2)))))
     (ok (eq :alert (uct-on run (lambda () (uct-shown run)))) "the question stays")
     (uct-person-does run :alert 'uct-alert :button "Run")
     (ok (wait-until (lambda ()
                       (equal '((uct-purge)) (uct-on run (lambda () (uct-ran run))))))))))

;;; ---- The log ----

(deftest ui-run-command-is-one-log-line
  (with-uct (run nil :name "uct-logged")
    (flet ((lines (invocation)
             (captured-debug-log
              (lambda () (uct-refused (lambda () (uct-run-command run invocation)))))))
      (let ((ran (lines '(uct-note :text "mandrake")))
            (refused (lines '(uct-archive :note 77123))))
        (loop for (records name) in (list (list ran "uct-note") (list refused "uct-archive"))
              do (let ((about (remove-if-not (lambda (record) (uct-has name record)) records)))
                   (ok (= 1 (length about)) name)
                   (ok (uct-has "bot" about))
                   (ok (uct-has "uct-logged" about))))
        (ok (uct-has "unavailable" refused) "the outcome")
        (ok (not (uct-has "mandrake" ran)))
        (ok (not (uct-has "77123" refused)))))))
