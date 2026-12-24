(in-package #:ui-protocol/tests)

;;; agent-policy-test (slice UA, .team-solve/task.md "Access rules", "The log",
;;; "Origin"): who may read and act is a policy-protocol policy; every agent
;;; action is logged; UI-UPDATE can tell an agent's message from a user's.

(defun policy-view ()
  (window (list (button "Go" :key "go" :on-click :go)
                (button "Vault" :key "vault" :on-click :vault)
                (text-input "q" :key "q" :label "Q" :on-change :q)
                (text-input "pw" :key "pw" :label "Password" :on-change :pw :a11y '(:secret t))
                (details "More" nil :key "more" :on-toggle :more)
                (menu-bar (list (menu "File"
                                      (list (menu-item "Open" :key "open" :on-click :open))
                                      :key "file"))
                          :key "bar"))
          :key "w" :title "W" :on-close :bye))

(defun decision-effect-of (condition)
  (stack-policy:decision-effect (ui-error-decision condition)))

(defun decision-text-of (condition)
  (stack-policy:policy-explain (ui-error-decision condition)))

;;; ---- The three levels ----

(deftest access-none
  (let ((ui (static-run #'policy-view :none)))
    (ok (eq :none (ui-run-agent-access ui)))
    (ok (equal '(:denied :read nil) (refusal-facts (refusal (lambda () (ui-tree :run ui)))))
        "a read without a root: action :read, key path NIL")
    (ok (equal '(:denied :read ("w" "go"))
               (refusal-facts (refusal (lambda () (ui-tree :run ui :root '("w" "go"))))))
        "a rooted read: the root")
    (ok (equal '(:denied :read nil)
               (refusal-facts (refusal (lambda () (ui-find :run ui :role :button))))))
    (let ((c (refusal (lambda () (ui-act '("w" "go") :click :run ui)))))
      (ok (equal '(:denied :click ("w" "go")) (refusal-facts c)))
      (ok (and c (eq ui (ui-error-run c))))
      (ok (typep (ui-error-decision c) 'stack-policy:decision))
      (ok (eq :forbid (decision-effect-of c))))
    (ok (equal '(:missing :click ("w" "nope"))
               (refusal-facts (refusal (lambda () (ui-act '("w" "nope") :click :run ui)))))
        "step 1 (actionable?) comes before the access check")
    (ok (null (ui-model ui)))))

(deftest access-read-is-the-default
  (let ((ui (make-headless-ui (fixed-view (lambda (model)
                                            (declare (ignore model))
                                            (policy-view))))))
    (ok (eq :read (ui-run-agent-access ui)) "no :agent-access: :read")
    (ok (equal "W" (getf (first (ui-tree :run ui :depth 0)) :name)) "reads work")
    (ok (equal '(("w" "go") ("w" "vault")) (ui-find :run ui :role :button)))
    (let ((c (refusal (lambda () (ui-act '("w" "go") :click :run ui)))))
      (ok (equal '(:denied :click ("w" "go")) (refusal-facts c)) "acting is refused")
      (ok (null (ui-error-payload c)))
      (ok (eq :forbid (decision-effect-of c))))
    (let ((c (refusal (lambda () (ui-act '("w" "q") :change :value "x" :run ui)))))
      (ok (equal '(:denied :change ("w" "q")) (refusal-facts c)))
      (ok (equal '("x") (ui-error-payload c)) "the payload is a list"))
    (ok (null (ui-model ui)) "nothing reached the program")
    (ok (zerop (ui-step ui)) "nothing is queued"))
  (ok (eq :read (ui-run-agent-access (static-run #'policy-view :read)))))

(deftest access-act
  (let ((ui (static-run #'policy-view :act)))
    (ok (eq :act (ui-run-agent-access ui)))
    (ok (equal '(("w" "go") ("w" "vault")) (ui-find :run ui :role :button)))
    (ok (equal '(:ops 0 :changed nil :closed nil) (ui-act '("w" "go") :click :run ui)))
    (ok (equal '(:go) (ui-model ui)))))

;;; AGENT-ACCESS-POLICY: the levels are policies. EXPECTED: (action effect) pairs.
(deftest-parametrize access-level-policies
    ((level expected) :ids ("none" "read" "act")
     (:none '(("read" :forbid) ("click" :forbid) ("change" :forbid)))
     (:read '(("read" :permit) ("click" :forbid) ("change" :forbid) ("focus" :forbid)))
     (:act '(("read" :permit) ("click" :permit) ("change" :permit) ("close" :permit))))
  (let ((policy (agent-access-policy level)))
    (ok (typep policy '(or stack-policy:policy stack-policy:layered-policy)))
    (loop for (action effect) in expected
          do (ok (eq effect
                     (stack-policy:decision-effect
                      (stack-policy:evaluate-policy
                       policy
                       (stack-policy:make-policy-request
                        :action action :resources '("main/inc")
                        :context '((run "counter-1") (role :button))))))
                 (format nil "~S on a node: ~S" action effect))
             (ok (eq effect
                     (stack-policy:decision-effect
                      (stack-policy:evaluate-policy
                       policy
                       (stack-policy:make-policy-request
                        :action action :context '((run "counter-1"))))))
                 (format nil "~S with no resource: ~S" action effect)))))

(deftest bad-agent-access
  (flet ((program () (fixed-view (lambda (model) (declare (ignore model)) (policy-view)))))
    (ok (signals (make-headless-ui (program) :agent-access :write) 'type-error))
    (ok (signals (make-headless-ui (program) :agent-access "act") 'type-error))
    (ok (signals (make-ui-run (program) (make-instance 'headless-backend) :agent-access 42)
                 'type-error))))

;;; ---- A policy object: per action, per resource, per role ----

(defun button-policy ()
  (stack-policy:make-policy
   :name "ua-test"
   :rules '((permit :id "read-all" :action "read")
            (forbid :id "vault-is-closed" :action "click" :resource "w/vault")
            (ask :id "ask-before-buttons" :action "click" :when (role :button))
            (permit :id "typing" :action "change"))))

(deftest policy-object-rules
  (let* ((policy (button-policy))
         (ui (static-run #'policy-view policy)))
    (ok (eq policy (ui-run-agent-access ui)) "the policy is used as it is")
    (ok (equal '(("w" "go") ("w" "vault")) (ui-find :run ui :role :button)) "permit: read")
    (ui-act '("w" "q") :change :value "x" :run ui)
    (ok (equal '((:q "x")) (ui-model ui)) "permit: per action")
    (let ((c (refusal (lambda () (ui-act '("w" "vault") :click :run ui)))))
      (ok (equal '(:denied :click ("w" "vault")) (refusal-facts c)) "forbid: per resource string")
      (ok (eq :forbid (decision-effect-of c)))
      (ok (search "vault-is-closed" (decision-text-of c)) "POLICY-EXPLAIN names the rule"))
    (let ((c (refusal (lambda () (ui-act '("w" "bar" "file" "open") :click :run ui)))))
      (ok (equal '(:denied :click ("w" "bar" "file" "open")) (refusal-facts c))
          "no rule for a :menuitem click: no decision refuses")
      (ok (eq :no-decision (decision-effect-of c))))
    (let ((c (refusal (lambda () (ui-act '("w" "more") :toggle :value t :run ui)))))
      (ok (equal '(:denied :toggle ("w" "more")) (refusal-facts c)))
      (ok (eq :no-decision (decision-effect-of c))))
    (ok (equal '((:q "x")) (ui-model ui)) "nothing refused reached the program")))

(deftest policy-ask-needs-approval
  (let ((ui (static-run #'policy-view (button-policy)))
        (asked '())
        (result :unset))
    ;; nobody handles it: refused
    (let ((c (refusal (lambda () (ui-act '("w" "go") :click :run ui)))))
      (ok (equal '(:denied :click ("w" "go")) (refusal-facts c))
          "unhandled: nobody was there to say yes")
      (ok (eq :ask (decision-effect-of c))))
    ;; a handler that takes no restart: refused
    (let ((c (refusal (lambda ()
                        (handler-bind ((ui-action-needs-approval
                                         (lambda (c) (push c asked))))
                          (ui-act '("w" "go") :click :run ui))))))
      (ok (= 1 (length asked)) "the handler saw the question")
      (ok (equal '(:denied :click ("w" "go")) (refusal-facts c))))
    (ok (null (ui-model ui)))
    ;; APPROVE
    (setf asked '())
    (setf result (handler-bind ((ui-action-needs-approval
                                  (lambda (c)
                                    (push c asked)
                                    (invoke-restart 'approve))))
                   (ui-act '("w" "go") :click :run ui)))
    (ok (= 1 (length asked)))
    (ok (equal '(:ops 0 :changed nil :closed nil) result) "APPROVE: the action is performed")
    (ok (equal '(:go) (ui-model ui)))
    (let ((c (first asked)))
      (ok (typep c 'condition))
      (ok (not (typep c 'error)) "not an error: it is signalled with SIGNAL")
      (ok (and c (eq ui (ui-error-run c))))
      (ok (equal '("w" "go") (ui-error-key-path c)))
      (ok (eq :click (ui-error-action c)))
      (ok (null (ui-error-payload c)))
      (ok (eq :ask (decision-effect-of c)))
      (ok (search "ask-before-buttons" (decision-text-of c))))
    ;; DENY
    (setf asked '())
    (let ((c (refusal (lambda ()
                        (handler-bind ((ui-action-needs-approval
                                         (lambda (c)
                                           (push c asked)
                                           (invoke-restart 'deny))))
                          (ui-act '("w" "go") :click :run ui))))))
      (ok (= 1 (length asked)))
      (ok (equal '(:denied :click ("w" "go")) (refusal-facts c)) "DENY: refused"))
    (ok (equal '(:go) (ui-model ui)) "and not performed")))

;;; The context carries (run "<name>"), and (role <role>) for rooted reads;
;;; the resource of a rooted read is its path string.
(deftest policy-read-context
  (let* ((frozen (unique-run-name "frozen"))
         (free (unique-run-name "free"))
         (policy (stack-policy:make-policy
                  :name "ua-run"
                  :rules (list '(permit :id "read-all" :action "read")
                               `(forbid :id "frozen-run" :action "read" :when (run ,frozen))))))
    (flet ((program () (fixed-view (lambda (model) (declare (ignore model)) (policy-view)))))
      (with-agent-run (a (program) :access policy :name frozen)
        (with-agent-run (b (program) :access policy :name free)
          (let ((c (refusal (lambda () (ui-tree :run a)))))
            (ok (equal '(:denied :read nil) (refusal-facts c)) "a rule on (run \"<name>\")")
            (ok (search "frozen-run" (decision-text-of c))))
          (ok (equal "W" (getf (first (ui-tree :run b :depth 0)) :name))
              "the same policy, another run")))))
  (let* ((policy (stack-policy:make-policy
                  :name "ua-read"
                  :rules '((permit :id "read-all" :action "read")
                           (forbid :id "vault-unreadable" :action "read" :resource "w/vault")
                           (forbid :id "no-menus" :action "read" :when (role :menubar)))))
         (ui (static-run #'policy-view policy)))
    (let ((c (refusal (lambda () (ui-tree :run ui :root '("w" "vault"))))))
      (ok (equal '(:denied :read ("w" "vault")) (refusal-facts c)) "the resource of a rooted read")
      (ok (search "vault-unreadable" (decision-text-of c))))
    (ok (equal "Go" (getf (ui-tree :run ui :root '("w" "go")) :name)))
    (ok (equal '(:denied :read ("w" "bar"))
               (refusal-facts (refusal (lambda () (ui-tree :run ui :root '("w" "bar"))))))
        "the role of the root is in the context")))

;;; ---- The log ----

(deftest log-performed-actions
  (let* ((ui (static-run #'policy-view :act))
         (name (ui-run-name ui))
         (records (agent-log-lines
                   (captured-log
                    (lambda ()
                      (ui-act '("w" "go") :click :run ui)
                      (let ((*ui-agent* "claude"))
                        (ui-act '("w" "q") :change :value "x" :run ui))
                      (refusal (lambda () (ui-act '("w" "nope") :click :run ui))))))))
    (ok (stringp name))
    (ok (= 2 (length records)) "one line per performed action; none for a missing node")
    (let ((click (first records))
          (change (second records)))
      (ok (eq :info (first click)))
      (ok (equal "ui-act" (second click)))
      (ok (plist-same-p (list :run name :key-path '("w" "go") :action :click :caller "agent")
                        (third click))
          (format nil "fields ~S" (third click)))
      (ok (eq :info (first change)))
      (ok (equal "ui-act" (second change)))
      (ok (plist-same-p (list :run name :key-path '("w" "q") :action :change :caller "claude"
                              :payload '("x"))
                        (third change))
          (format nil "fields ~S: *ui-agent* is the caller, the payload is logged"
                  (third change))))))

(deftest log-refused-actions
  (let* ((ui (static-run #'policy-view :read))
         (name (ui-run-name ui))
         (records (agent-log-lines
                   (captured-log
                    (lambda ()
                      (refusal (lambda () (ui-act '("w" "go") :click :run ui)))
                      (refusal (lambda () (ui-act '("w" "q") :change :value "x" :run ui))))))))
    (ok (= 2 (length records)))
    (let ((click (first records))
          (change (second records)))
      (ok (eq :warn (first click)))
      (ok (equal "ui-act refused" (second click)))
      (ok (plist-same-p (list :run name :key-path '("w" "go") :action :click :caller "agent"
                              :reason :denied)
                        (third click))
          (format nil "fields ~S" (third click)))
      (ok (eq :warn (first change)))
      (ok (plist-same-p (list :run name :key-path '("w" "q") :action :change :caller "agent"
                              :payload '("x") :reason :denied)
                        (third change))
          (format nil "fields ~S" (third change))))))

(deftest log-redacts-secret-payloads
  (let* ((ui (static-run #'policy-view :act))
         (records (agent-log-lines
                   (captured-log
                    (lambda () (ui-act '("w" "pw") :change :value "hunter2" :run ui))))))
    (ok (= 1 (length records)))
    (ok (equal '(:redacted) (getf (third (first records)) :payload)))
    (ok (not (search "hunter2" (prin1-to-string records))))
    (ok (equal '((:pw "hunter2")) (ui-model ui)) "the program gets the value"))
  (let* ((ui (static-run #'policy-view :read))
         (condition nil)
         (records (agent-log-lines
                   (captured-log
                    (lambda ()
                      (setf condition
                            (refusal (lambda ()
                                       (ui-act '("w" "pw") :change :value "hunter2" :run ui)))))))))
    (ok (equal '(:denied :change ("w" "pw")) (refusal-facts condition)))
    (ok (equal '(:redacted) (ui-error-payload condition)) "the condition's payload too")
    (ok (= 1 (length records)))
    (ok (eq :warn (first (first records))))
    (ok (equal '(:redacted) (getf (third (first records)) :payload)))
    (ok (not (search "hunter2" (prin1-to-string records))))))

;;; ---- Origin ----

(deftest event-origin
  (ok (eq :user *ui-event-origin*) ":user globally")
  (ok (equal "agent" *ui-agent*) "the default caller")
  (let ((ui (agent-mount
             (make-program :update (lambda (model message)
                                     (values (append model
                                                     (list (list message *ui-event-origin*
                                                                 *ui-agent*)))
                                             nil))
                           :view (lambda (model) (declare (ignore model)) (policy-view)))
             :access :act)))
    (let ((*ui-agent* "claude"))
      (ui-act '("w" "go") :click :run ui))
    (fire-step ui '("w" "vault") :click)
    (send-step ui :ping)
    ;; one batch, two messages: a user's, then an agent's
    (ui-fire ui '("w" "vault") :click)
    (ui-act '("w" "go") :click :run ui)
    (let ((model (ui-model ui)))
      (ok (= 5 (length model)))
      (ok (equal '(:go :agent "claude") (first model)) "the agent's message, with its caller")
      (ok (equal '(:vault :user) (butlast (second model))) "a native event")
      (ok (equal '(:ping :user) (butlast (third model))) "UI-SEND")
      (ok (equal '(:vault :user) (butlast (fourth model))) "queued before the action")
      (ok (equal '(:go :agent "agent") (fifth model))))
    (ok (eq :user *ui-event-origin*) "and :user again outside")))

;;; ---- UI-PATH-STRING ----

(deftest path-strings
  (ok (equal "main/form/name" (ui-path-string '("main" "form" "name"))))
  (ok (equal "main" (ui-path-string '("main"))))
  (ok (equal "main/items/2/remove" (ui-path-string '("main" "items" 2 "remove"))))
  (ok (equal "w/(BUTTON 2)" (ui-path-string '("w" (button 2))))
      "a positional key prints as in UI-TREE-TEXT")
  (ok (equal "w/(CANVAS-PROTOCOL:STACK 7)/(CANVAS-PROTOCOL:TEXT-INPUT 0)"
             (ui-path-string '("w" (canvas-protocol:stack 7) (canvas-protocol:text-input 0))))))
