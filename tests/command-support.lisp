(in-package #:ui-protocol/tests)

;;; command-support (slice UC, brief: "UC contract, the ui half"): the declared
;;; commands, the policies and the program of the seven command-*-test suites.
;;;
;;; Declared commands are one set per image, so every name here begins with UCT-,
;;; and all but UCT-OUTSIDE are in the group UCT, which is what the model's
;;; CONTEXT-GROUPS gives. A case that declares, replaces or removes something puts
;;; it back (WITH-UCT-POLICY, WITH-UCT-COMMAND).

;;; ---- Policies ----

(stack-policy:defpolicy uct-can-edit ()
  (forbid :id "uct-read-only" :when (mode "read-only") :feedback "The list is read-only")
  (permit :id "uct-editing"))

;; asks when it may be done
(stack-policy:defpolicy uct-can-erase ()
  (forbid :id "uct-no-erasing" :when (mode "read-only") :feedback "The list is read-only")
  (ask :id "uct-erasing"))

;; a rule with no feedback
(stack-policy:defpolicy uct-silent ()
  (forbid :id "uct-silent-rule" :when (mode "read-only"))
  (permit :id "uct-silent-else"))

(stack-policy:defpolicy uct-people-only ()
  (forbid :id "uct-no-agents" :when (caller "agent") :feedback "Not for agents")
  (permit :id "uct-people"))

(stack-policy:defpolicy uct-no-programs ()
  (forbid :id "uct-no-timer" :when (caller "program") :feedback "Not for the program")
  (permit :id "uct-others"))

;; permits the agent what it forbids everyone else
(stack-policy:defpolicy uct-agents-only ()
  (permit :id "uct-agents" :when (caller "agent"))
  (forbid :id "uct-nobody-else" :when (not (caller "agent")) :feedback "Only for agents"))

(stack-policy:defpolicy uct-ask-for-agents ()
  (ask :id "uct-agent-asks" :when (caller "agent"))
  (permit :id "uct-person-runs"))

(stack-policy:defpolicy uct-not-thirteen ()
  (forbid :id "uct-thirteen" :when (argument "note" 13) :feedback "Not the thirteenth")
  (permit :id "uct-any-other"))

;; its proof, which is the reason when there is no feedback, names the argument
(stack-policy:defpolicy uct-no-swordfish ()
  (forbid :id "uct-swordfish" :when (argument "password" "swordfish-9731"))
  (permit :id "uct-other-words"))

;;; ---- Commands ----

(stack-schema:defenum uct-colour :red :green :blue)

(defvar *uct-function-calls* 0 "How often a declaration's :FUNCTION was called.")
(defun uct-function (context &key &allow-other-keys)
  (declare (ignore context))
  (incf *uct-function-calls*))

(stack-command:define-command-group uct () (:label "UCT"))

(stack-command:define-command uct-rename
    ((note integer :description "The note to rename")
     (title string :min-length 1))
  (:documentation "Rename a note")
  (:label "Rename the note")
  (:groups uct) (:shortcut "F2")
  (:enabled-when (policy uct-can-edit))
  (:function uct-function))

(stack-command:define-command uct-plain ()
  (:documentation "Run it plainly") (:groups uct) (:shortcut "Ctrl+Shift+p")
  (:function uct-function))

;; destructive and no policy: ask
(stack-command:define-command uct-purge ()
  (:documentation "Delete every note") (:groups uct) (:effect :destructive))
(stack-command:define-command uct-tag ((tag string))
  (:groups uct) (:effect :destructive))
(stack-command:define-command uct-erase ((note integer))
  (:groups uct) (:effect :destructive) (:enabled-when (policy uct-can-erase)))

(stack-command:define-command uct-silenced ()
  (:groups uct) (:enabled-when (policy uct-silent)))
(stack-command:define-command uct-archive ((note integer))
  (:groups uct) (:enabled-when (policy uct-people-only)))
(stack-command:define-command uct-sync ()
  (:groups uct) (:enabled-when (policy uct-no-programs)))
(stack-command:define-command uct-robot ()
  (:groups uct) (:enabled-when (policy uct-agents-only)))
(stack-command:define-command uct-careful ()
  (:groups uct) (:enabled-when (policy uct-ask-for-agents)))
(stack-command:define-command uct-open ((note integer))
  (:groups uct) (:enabled-when (policy uct-not-thirteen)))

(stack-command:define-command uct-size ((n integer) (unit string :default "cm"))
  (:groups uct))
(stack-command:define-command uct-note ((text string))
  (:groups uct))

(stack-command:define-command uct-login
    ((user string)
     (password string :annotations (:ui (:secret t)) :description "Your password"))
  (:documentation "Sign in") (:groups uct))
(stack-command:define-command uct-wipe
    ((token string :annotations (:ui (:secret t))))
  (:groups uct) (:effect :destructive))
(stack-command:define-command uct-unlock
    ((pin (integer 0 9999) :annotations (:ui (:secret t))))
  (:groups uct))
(stack-command:define-command uct-vault
    ((password string :annotations (:ui (:secret t))))
  (:groups uct) (:enabled-when (policy uct-no-swordfish)))
(stack-command:define-command uct-preset
    ((key string :default "default-key-551" :annotations (:ui (:secret t))))
  (:groups uct))

(stack-command:define-command uct-fill
    ((due-date string :description "When it is due")
     (flag boolean :default t)
     (plain-flag boolean :optional t)
     (kind (member "small" "large"))
     (word (member :soft :hard) :optional t)
     (count (member 1 2 3) :optional t)
     (colour uct-colour :optional t)
     (level (integer 1 9))
     (weight integer :minimum 10 :maximum 20 :optional t)
     (ratio number :optional t)
     (remark string :default "none yet"))
  (:label "Fill it in") (:groups uct))

;; the program's own update refuses it
(stack-command:define-command uct-fussy () (:groups uct))

(stack-command:define-command uct-outside ())

(defmacro with-uct-policy ((name &rest rules) &body body)
  "BODY with the policy NAME replaced by one of RULES; the old one is put back."
  (let ((old (gensym "OLD")))
    `(let ((,old (stack-policy:find-policy ',name)))
       (unwind-protect (progn (stack-policy:defpolicy ,name () ,@rules)
                              ,@body)
         (setf (stack-policy:find-policy ',name) ,old)))))

(defmacro with-uct-command ((name &rest options) &body body)
  "BODY with the command NAME, which no other case uses, declared by
ENSURE-COMMAND's OPTIONS; it is removed after."
  `(unwind-protect (progn (stack-command:ensure-command ',name ,@options)
                          ,@body)
     (stack-command:remove-command ',name)))

;;; ---- The program ----

(defstruct (uct-model (:conc-name uct-))
  "MODE and SIZE are facts. SEEN: (message principal origin agent) of every message
the program's own UI-UPDATE got, newest first. REPLAY: the message of the button
\"replay\", with which a case sends any message as a person, a view or an agent."
  (mode "edit") (size 0) commands seen replay)

(defmethod stack-command:context-facts ((model uct-model))
  ;; fresh lists: an answer that is kept is kept by value
  (list (list 'mode (copy-seq (uct-mode model))) (list 'size (uct-size model))))
(defmethod stack-command:context-groups ((model uct-model)) (list 'uct))
(defmethod stack-ui-commands:model-command-state ((model uct-model)) (uct-commands model))
(defmethod stack-ui-commands:model-with-command-state ((model uct-model) state)
  (let ((new (copy-uct-model model)))
    (setf (uct-commands new) state)
    new))

(defclass uct-program (stack-ui-commands:command-program)
  ((body :initarg :body :initform nil)
   (model :initarg :model :initform nil))
  (:documentation "BODY: a function of the model -> the nodes of the window \"main\",
before the button \"replay\" and the command surfaces."))

(defmethod ui-init ((program uct-program))
  (or (slot-value program 'model) (make-uct-model)))

(defmethod ui-view ((program uct-program) model)
  (let ((body (slot-value program 'body)))
    (window (append (and body (funcall body model))
                    (and (uct-replay model)
                         (list (button "Replay" :key "replay" :on-click (uct-replay model))))
                    (stack-ui-commands:command-surfaces model))
            :key "main" :title "UCT")))

(defmethod ui-update ((program uct-program) model message)
  (let ((new (copy-uct-model model)))
    (case (first message)
      (:mode (setf (uct-mode new) (second message)))
      (:size (setf (uct-size new) (second message)))
      (:replay (setf (uct-replay new) (second message)))
      (uct-fussy (ui-refuse :uct-full))
      (t (push (list message *ui-event-principal* *ui-event-origin* *ui-agent*)
               (uct-seen new))))
    new))

;; the program's own subscription, beside those of the mixin
(defmethod ui-subscriptions ((program uct-program) model)
  (declare (ignore model))
  (list (shortcut "Ctrl+j" '(:own-shortcut))))

(defun uct-program (&rest initargs)
  (apply #'make-instance 'uct-program initargs))

(defun call-with-uct (function program options)
  (let ((run (apply #'make-headless-ui program
                    (append options (list :agent-access :act)))))
    (unwind-protect (funcall function run)
      (when (ui-run-live-p run) (ui-stop run)))))

(defmacro with-uct ((run &optional program &rest options) &body body)
  "BODY with RUN, a headless run of PROGRAM (default: UCT-PROGRAM with nothing in its
window) that is stopped at the end. OPTIONS: MAKE-HEADLESS-UI's; :AGENT-ACCESS :ACT."
  `(call-with-uct (lambda (,run) ,@body) ,(or program '(uct-program)) (list ,@options)))

;;; ---- Reading a run ----

(defun uct-got (run)
  "What the program's update got, oldest first: (message principal origin agent)."
  (reverse (uct-seen (ui-model run))))
(defun uct-ran (run) "The messages of UCT-GOT." (mapcar #'first (uct-got run)))
(defun uct-state (run) (stack-ui-commands:model-command-state (ui-model run)))

(defun uct-alert (run)
  "The key path of the question that is shown; when none is, one that no node has."
  (list "main" (or (stack-ui-commands:command-approval-key (ui-model run)) "no-question")))
(defparameter +uct-dialog+ '("main" "command-form"))
(defparameter +uct-form+ '("main" "command-form" "form"))
(defparameter +uct-palette+ '("main" "command-palette"))
(defparameter +uct-line+ '("main" "command-palette" "line"))
(defparameter +uct-rows+ '("main" "command-palette" "commands"))

(defun uct-field (name) "The key path of the form's field NAME." (append +uct-form+ (list name)))
(defun uct-shown (run)
  "Which surface is mounted: :alert, :form, :palette, or NIL."
  (cond ((apply #'snap run (uct-alert run)) :alert)
        ((apply #'snap run +uct-dialog+) :form)
        ((apply #'snap run +uct-palette+) :palette)))
(defun uct-prop (run path prop) (snap-prop run path prop))
(defun uct-node-prop (node prop)
  "PROP of NODE, a node as the program wrote it."
  (cdr (assoc prop (node-props node))))
(defun uct-row-keys (run) (apply #'child-keys run +uct-rows+))
(defun uct-line-error (run) (uct-prop run +uct-line+ :error))
(defun uct-alert-text (run) (uct-prop run (uct-alert run) :text))

(defun uct-has (needle object)
  "Is NEEDLE in OBJECT, a string or anything printed? Case ignored."
  (and (search needle (if (stringp object) object
                          (let ((*print-circle* t) (*print-length* nil) (*print-level* nil))
                            (prin1-to-string object)))
               :test #'char-equal)
       t))

;;; ---- Driving a run ----

(defun uct-fire (run path event &rest payload)
  "As a person at the display, then one batch."
  (apply #'fire-step run path event payload))
(defun uct-send (run &rest messages) "As the program." (apply #'send-step run messages))
(defun uct-person-sends (run message)
  "MESSAGE from the button \"replay\", clicked by the person."
  (uct-send run (list :replay message))
  (uct-fire run '("main" "replay") :click))
(defun uct-act (run path action &rest keys)
  "UI-ACT as the agent \"bot\"."
  (let ((*ui-agent* "bot"))
    (apply #'ui-act path action :run run keys)))
(defun uct-agent-sends (run message)
  "MESSAGE from the button \"replay\", clicked by the agent \"bot\"."
  (uct-send run (list :replay message))
  (uct-act run '("main" "replay") :click))
(defun uct-run-command (run invocation &rest keys)
  "UI-RUN-COMMAND as the agent \"bot\"."
  (let ((*ui-agent* "bot"))
    (apply #'stack-ui-commands:ui-run-command invocation :run run keys)))
(defun uct-type (run line)
  "The person types LINE into the open palette."
  (uct-fire run +uct-line+ :change line))
(defun uct-enter (run line)
  "The person types LINE and presses Enter."
  (uct-type run line)
  (uct-fire run +uct-line+ :submit))
(defun uct-open-palette (run) (uct-fire run nil :shortcut "Ctrl+k"))
(defun uct-answer (run label) (uct-fire run (uct-alert run) :button label))
(defun uct-answer-message (run label)
  "The message of the button LABEL of the alert that is shown."
  (cdr (assoc label (alert-buttons (first (stack-ui-commands:command-surfaces (ui-model run))))
              :test #'equal)))
(defun uct-fill (run &rest names-and-values)
  "The person fills in the fields of the form."
  (loop for (name value) on names-and-values by #'cddr
        do (uct-fire run (uct-field name) :change value)))
(defun uct-submit (run) (uct-fire run +uct-form+ :submit))
(defun uct-option (run name text)
  "The value of the option of the select field NAME that shows TEXT, case ignored."
  (let ((option (find-if (lambda (option) (uct-has text (if (consp option) (second option) option)))
                         (uct-prop run (uct-field name) :options))))
    (if (consp option) (first option) option)))

(defun uct-verdict (run message &optional (principal "Ada"))
  "MESSAGE from a view of PRINCIPAL on a run with the stale rule :REBASE, which tries
it at once -> (values reason explanation view); reason NIL: it was applied. Then one
batch."
  (uct-send run (list :replay message))
  (let* ((view (make-headless-view run :principal principal))
         (result (headless-view-fire view '("main" "replay") :click)))
    (ui-step run)
    (values (getf result :reason)
            (ui-explain run (headless-view-id view) (getf result :id))
            view)))

(defun uct-refused (thunk)
  "Call THUNK -> the reason, the text and the command of the UI-COMMAND-REFUSED it
signals, and its report; NIL when it returns."
  (handler-case (progn (funcall thunk) nil)
    (stack-ui-commands:ui-command-refused (c)
      (values (stack-ui-commands:ui-command-refused-reason c)
              (stack-ui-commands:ui-command-refused-text c)
              (stack-ui-commands:ui-command-refused-command c)
              (princ-to-string c)))))

;;; ---- Symbols and evaluation (hostile lines) ----

(defvar *uct-evaluated* nil "What a line that is evaluated would set.")

(defun uct-fresh-name ()
  "A name no symbol has."
  (loop for name = (format nil "UCTZ~36R" (random (expt 36 12)))
        unless (find-all-symbols name) return name))
(defun uct-interned-p (name)
  (or (find-all-symbols (string-upcase name)) (find-all-symbols (string-downcase name))))

(defparameter +uct-hostile-lines+
  '(("read-eval" "uct-note #.(setf ui-protocol/tests::*uct-evaluated* '~A)")
    ("read-eval-first" "#.(setf ui-protocol/tests::*uct-evaluated* '~A)")
    ("structure" "uct-note #S(~A :a 1)")
    ("pathname" "uct-note #P\"~A\"")
    ("function" "uct-note #'~A")
    ("array" "uct-note #2A((~A))")
    ("feature" "uct-note #+~A 1 2")
    ("qualified" "uct-note ui-protocol/tests::~A")
    ("qualified-1" "uct-note cl-user:~A")
    ("no-package" "uct-note ~A::x")
    ("uninterned" "uct-note #:~A")
    ("unbalanced" "uct-note (~A (")
    ("closing" "uct-note ~A)))")
    ("open-string" "uct-note \"~A")
    ("circular" "uct-note #1=(~A . #1#)")
    ("keyword" "uct-note :~A 1")
    ("keyword-twice" "uct-note :text \"a\" :~A 1")
    ("dotted" "uct-note (. ~A)"))
  "(id line): ~A is a name no symbol has. None is an invocation of uct-note.")

(defun uct-deep-line () (concatenate 'string "uct-note " (make-string 4000 :initial-element #\()))

;;; ---- Where a secret could be ----

(defparameter +uct-secret+ "swordfish-9731")

(defun uct-readable (run)
  "What an agent, a log reader or a debugger can print of RUN, but the program's model:
the tree and its outline of all roots, the props of the form's nodes, the act log, the
facts, the changes, the results of every view and the state of the commands."
  (list (ui-tree :run run)
        (ui-tree-text (ui-tree :run run) :data t)
        (loop for path in (ui-find :run run) collect (ui-node-props path :run run))
        (ui-act-log :run run)
        (ui-facts run)
        (multiple-value-list (ui-changes-since 0 :run run))
        (uct-state run)
        (format nil "~A" (uct-state run))))
