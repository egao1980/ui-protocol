(in-package #:ui-protocol/tests)

;;; agent-act-test (slice UA, .team-solve/task.md "Acting", "Gallery"): UI-ACT
;;; drives the same path as the matching UI-FIRE, refuses what a user could not
;;; do, and returns what the commit touched.

;;; ---- Parity with UI-FIRE over the gallery ----

(defun act-value (run path action value)
  "UI-ACT with VALUE (a list: empty, or the one value)."
  (if value
      (ui-act path action :value (first value) :run run)
      (ui-act path action :run run)))

(defun run-agent-step (run step)
  "One step of a GALLERY-AGENT-SCRIPT on RUN (the UI thread). -> :done, or the reason
when UI-ACT refused the step as not actionable; the step is then skipped
(SKIP-ACTION), as UI-FIRE drops the event it stands for."
  (ecase (first step)
    (:fire (destructuring-bind (path event &rest payload) (rest step)
             (apply #'ui-fire run path event payload)
             (ui-step run)
             :done))
    (:advance (ui-advance run (second step))
     :done)
    (:act (destructuring-bind (path action &rest value) (rest step)
            (let ((reason nil))
              (handler-bind ((ui-not-actionable
                               (lambda (c)
                                 (setf reason (ui-error-reason c))
                                 (invoke-restart 'skip-action))))
                (act-value run path action value))
              (or reason :done))))))

;;; SKIPPED: the (step-index reason) pairs UI-ACT refuses. The counter's first
;;; step clicks the disabled "-" button: UI-FIRE drops it, UI-ACT refuses it.
(deftest-parametrize act-parity-with-fire
    ((name skipped) :ids ("counter" "form" "todo" "browser" "windows" "clock" "unlabelled")
     (:counter '((0 :disabled)))
     (:form '())
     (:todo '())
     (:browser '())
     (:windows '())
     (:clock '())
     (:unlabelled '()))
  (let* ((fired (make-headless-ui (stack-ui-gallery:gallery-program name)))
         (acted (agent-mount (stack-ui-gallery:gallery-program name) :access :act))
         (fire-script (stack-ui-gallery:gallery-script name))
         (act-script (stack-ui-gallery:gallery-agent-script name))
         (skips '()))
    (ok (= (length fire-script) (length act-script)) "one agent step per step")
    (ok (equal (ui-ops fired :clear t) (ui-ops acted :clear t)) "the same mount")
    (loop for fired-step in fire-script
          for acted-step in act-script
          for index from 0
          do (run-script fired (list fired-step))
             (let ((outcome (run-agent-step acted acted-step)))
               (unless (eq outcome :done)
                 (push (list index outcome) skips)))
             (ok (equal (ui-ops fired :clear t) (ui-ops acted :clear t))
                 (format nil "the same ops after step ~D ~S" index acted-step))
             (ok (equal (ui-snapshot fired) (ui-snapshot acted))
                 (format nil "the same native state after step ~D" index)))
    (ok (equal skipped (reverse skips)) "the steps UI-ACT refused")
    (ok (equal (ui-model fired) (ui-model acted)) "the same model")
    (ok (eq (and (ui-quit-p fired) t) (and (ui-quit-p acted) t)))
    (let ((failed (failed-checks acted (stack-ui-gallery:gallery-checks name))))
      (ok (null failed) (format nil "~S: failed checks ~S" name failed)))))

;;; task.md "Gallery": the exact rewrite.
(deftest gallery-agent-script-shape
  (ok (equal '((:fire ("main") :resize 800 600)
               (:fire ("main") :focus t)
               (:act ("main" "bar" "file" "about") :click)
               (:act ("main" "about-dialog" "close") :click)
               (:fire ("main") :drop ("/tmp/x.txt"))
               (:act ("main" "bar" "file" "open") :click)
               (:act ("main" "chooser") :choose ("/tmp/a.lisp" "/tmp/b.asd"))
               (:act ("tray" "tray-menu" "quit") :click)
               (:act ("main" "confirm") :dismiss "No")
               (:act ("main") :close))
             (stack-ui-gallery:gallery-agent-script :windows))
      ":button becomes :dismiss; :resize, :focus and :drop stay")
  (ok (equal '((:advance 3)
               (:fire nil :appearance :dark)
               (:fire nil :shortcut "Ctrl+s")
               (:act ("main" "toggle") :click)
               (:advance 2))
             (stack-ui-gallery:gallery-agent-script :clock))
      "app events and :advance stay")
  (ok (equal '((:act ("main" "tabs" "people") :sort "-age")
               (:act ("main" "tabs" "people") :page 2)
               (:act ("main" "tabs" "people") :activate 1)
               (:act ("main" "more") :toggle t)
               (:act ("main" "tabs") :select "about")
               (:act ("main" "tabs") :select "people"))
             (stack-ui-gallery:gallery-agent-script :browser)))
  (ok (equal '((:act ("main" "profile" "name") :change "Ada")
               (:act ("main" "profile" "age") :change "36")
               (:act ("main" "profile" "news") :change t)
               (:act ("main" "profile" "color") :change "green")
               (:act ("main" "profile") :submit))
             (stack-ui-gallery:gallery-agent-script :form)))
  (ok (null (stack-ui-gallery:gallery-agent-script :unlabelled))))

;;; ---- Not actionable (step 1) ----

(defun act-view ()
  (window (list (button "Go" :key "go" :on-click :go)
                (button "Idle" :key "idle")
                (button "Off" :key "off" :on-click :off :enabled nil)
                (fieldset (list (stack (list (button "In" :key "in" :on-click :in)) :key "box"))
                          :key "fs" :legend "Set" :enabled nil)
                (button "Ghost" :key "ghost" :on-click :ghost :a11y '(:hidden t))
                (stack (list (button "Kid" :key "kid" :on-click :kid))
                       :key "ghosts" :a11y '(:hidden t))
                (stack (list (button "Part" :key "part" :on-click :part))
                       :key "merged" :a11y '(:merge t))
                (button "Unseen" :key "unseen" :on-click :unseen :visible nil)
                (stack (list (button "Deep" :key "deep" :on-click :deep))
                       :key "panel" :visible nil)
                (button "Both" :key "both" :on-click :both :enabled nil :visible nil)
                (text-input "q" :key "q" :label "Q" :value "x" :on-change :q)
                (form (list (text-input "name" :key "name" :label "Name" :value "Ada"))
                      :key "form"))
          :key "w" :title "W" :on-close :bye))

;;; A case is (key-path action [value]). Reasons are checked in this order:
;;; :missing, :hidden, :disabled, :no-handler.
(deftest-parametrize act-not-actionable
    ((reason cases) :ids ("missing" "hidden" "disabled" "no-handler")
     (:missing '((("w" "nope") :click)
                 (("nope") :click)
                 (("w" "go" "deeper") :click)
                 (("w" "nope") :frobnicate)))
     (:hidden '((("w" "ghost") :click)
                (("w" "ghosts" "kid") :click)
                (("w" "merged" "part") :click)
                (("w" "unseen") :click)
                (("w" "panel" "deep") :click)
                (("w" "both") :click)))
     (:disabled '((("w" "off") :click)
                  (("w" "off") :focus)
                  (("w" "fs" "box" "in") :click)))
     (:no-handler '((("w" "idle") :click)
                    (("w" "go") :change "x")
                    (("w" "go") :frobnicate)
                    (("w" "q") :submit)
                    (("w" "form") :submit)
                    (("w") :dismiss "OK"))))
  (let ((ui (static-run #'act-view :act)))
    (loop for (path action . value) in cases
          for c = (refusal (lambda () (act-value ui path action value)))
          do (ok (equal (list reason action path) (refusal-facts c))
                 (format nil "~S ~S: ~S" path action (refusal-facts c)))
             (ok (typep c 'ui-error) "UI-NOT-ACTIONABLE is a UI-ERROR")
             (ok (and c (eq ui (ui-error-run c))) "it carries the run"))
    (ok (null (ui-model ui)) "nothing reached the program")
    (ok (zerop (ui-step ui)) "nothing is queued")))

(deftest act-restarts
  (let ((ui (static-run #'act-view :act))
        (seen '())
        (result :unset))
    ;; SKIP-ACTION
    (setf result (handler-bind ((ui-not-actionable
                                  (lambda (c)
                                    (push (ui-error-reason c) seen)
                                    (invoke-restart 'skip-action))))
                   (ui-act '("w" "off") :click :run ui)))
    (ok (equal '(:disabled) seen))
    (ok (null result) "SKIP-ACTION: UI-ACT returns NIL")
    (ok (null (ui-model ui)))
    ;; USE-VALUE: another key path
    (setf seen '() result :unset)
    (setf result (handler-bind ((ui-not-actionable
                                  (lambda (c)
                                    (push (ui-error-key-path c) seen)
                                    (invoke-restart 'use-value '("w" "go")))))
                   (ui-act '("w" "nope") :click :run ui)))
    (ok (equal '(("w" "nope")) seen))
    (ok (equal '(:ops 0 :changed nil :closed nil) result))
    (ok (equal '(:go) (ui-model ui)) "USE-VALUE: the action ran on the other key path")
    ;; USE-VALUE starts again at step 1: the other path is checked too
    (setf seen '() result :unset)
    (setf result (handler-bind ((ui-not-actionable
                                  (lambda (c)
                                    (push (ui-error-reason c) seen)
                                    (if (eq :missing (ui-error-reason c))
                                        (invoke-restart 'use-value '("w" "off"))
                                        (invoke-restart 'skip-action)))))
                   (ui-act '("w" "nope") :click :run ui)))
    (ok (equal '(:disabled :missing) seen) "the other key path is checked from step 1")
    (ok (null result))
    (ok (equal '(:go) (ui-model ui)))))

;;; ---- The result plist (step 6) ----

(defun card-view (model)
  "A card whose title and whose child both show the number of messages so far."
  (let ((n (length model)))
    (window (list (card (list (text (format nil "~D" n) :key "n"))
                        :key "card" :title (format nil "Card ~D" n))
                  (button "Bump" :key "bump" :on-click :bump))
            :key "w" :title "W")))

(deftest act-result-sets
  (let ((ui (gallery-run :counter :act)))
    (ok (equal '(:ops 2 :changed (("main" "count") ("main" "dec")) :closed nil)
               (ui-act '("main" "inc") :click :run ui))
        "two nodes got a :set")
    (ok (equal '(:ops 1 :changed (("main" "count")) :closed nil)
               (ui-act '("main" "inc") :click :run ui)))
    (ok (equal "Count: 2" (snap-prop ui '("main" "count") :string)))
    (ok (eql 2 (ui-model ui))))
  (let ((ui (agent-mount (fixed-view #'card-view) :access :act)))
    (ok (equal '(:ops 2 :changed (("w" "card")) :closed nil)
               (ui-act '("w" "bump") :click :run ui))
        "a parent and its child changed: the minimal set is the parent"))
  (let ((ui (static-run #'act-view :act)))
    (ok (equal '(:ops 0 :changed nil :closed nil) (ui-act '("w" "go") :click :run ui))
        "a commit with no ops")
    (ok (equal '(:go) (ui-model ui)) "the message was handled")))

(deftest act-result-inserts-moves-removals
  (let ((ui (gallery-run :todo :act)))
    (ok (equal '(:ops 0 :changed nil :closed nil)
               (ui-act '("main" "new") :change :value "a" :run ui))
        "the echo: the view carries the same value")
    (ok (equal '(:ops 7 :changed (("main" "new") ("main" "items" 1)) :closed nil)
               (ui-act '("main" "add") :click :run ui))
        "a :set and an inserted subtree (its root only), in tree order")
    (ui-act '("main" "new") :change :value "b" :run ui)
    (ok (equal '(:ops 7 :changed (("main" "new") ("main" "items" 2)) :closed nil)
               (ui-act '("main" "new") :submit :run ui))
        ":submit on a text-input sends its current value")
    (ui-act '("main" "new") :change :value "c" :run ui)
    (ui-act '("main" "add") :click :run ui)
    (ok (equal '(:ops 2 :changed nil :closed (("main" "items" 2)))
               (ui-act '("main" "items" 2 "remove") :click :run ui))
        "a removed subtree: its former key path")
    (ok (equal '(:ops 2 :changed (("main" "items" 3)) :closed nil)
               (ui-act '("main" "reverse") :click :run ui))
        "a move is a :remove and an :insert of the same node")
    (ok (equal '((3 . "c") (1 . "a")) (getf (ui-model ui) :items))))
  (let ((ui (gallery-run :browser :act)))
    (ok (equal '(:ops 4 :changed (("main" "tabs" "about-text"))
                 :closed (("main" "tabs" "people")))
               (ui-act '("main" "tabs") :select :value "about" :run ui))
        "one subtree removed, one inserted")
    (ok (equal '(:ops 0 :changed nil :closed nil)
               (ui-act '("main" "more") :toggle :value t :run ui)))
    (ok (eq t (getf (ui-model ui) :open)))
    (ui-act '("main" "tabs") :select :value "people" :run ui)
    (ok (equal '(:ops 2 :changed (("main" "tabs" "people")) :closed nil)
               (ui-act '("main" "tabs" "people") :sort :value "-age" :run ui)))
    (ok (equal '(:ops 1 :changed (("main" "picked")) :closed nil)
               (ui-act '("main" "tabs" "people") :activate :value 0 :run ui)))
    (ok (equal "Ada" (getf (ui-model ui) :picked)))))

;;; "No message queued (:focus ...)": BACKEND-FOCUS, nothing else.
(deftest act-focus
  (let* ((ui (gallery-run :counter :act))
         (backend (backend-of ui)))
    (ui-ops ui :clear t)
    (ok (null (headless-focus backend)))
    (ok (equal '(:ops 0 :changed nil :closed nil) (ui-act '("main" "inc") :focus :run ui)))
    (ok (eql (ui-handle ui '("main" "inc")) (headless-focus backend))
        "the headless backend records the focus")
    (ok (null (ui-ops ui)) "no ops")
    (ok (eql 0 (ui-model ui)) "no message")
    (ok (zerop (ui-step ui)) "nothing queued")))

;;; :submit computes its payload from the mirror's current values.
(deftest act-submit-form
  (let ((ui (gallery-run :form :act)))
    (ui-act '("main" "profile") :submit :run ui)
    (ok (equal '(:name "" :age "" :color "red") (getf (ui-model ui) :saved))
        "NIL reads \"\"; an unchecked checkbox is left out")
    (ui-act '("main" "profile" "name") :change :value "Ada" :run ui)
    (ui-act '("main" "profile" "age") :change :value "36" :run ui)
    (ui-act '("main" "profile" "news") :change :value t :run ui)
    (ui-act '("main" "profile" "color") :change :value "green" :run ui)
    (ok (equal '(:ops 1 :changed (("main" "status")) :closed nil)
               (ui-act '("main" "profile") :submit :run ui)))
    (ok (equal '(:name "Ada" :age "36" :news "on" :color "green") (getf (ui-model ui) :saved))
        "the values of the earlier :change actions, a checked checkbox with its :value")
    (ok (equal "Saved Ada, 36, on, green" (snap-prop ui '("main" "status") :string)))))

;;; Native modals are nodes: an agent answers them by key path.
(deftest act-answers-modals
  (let ((ui (gallery-run :windows :act)))
    (flet ((act (path action &rest value) (act-value ui path action value)))
      ;; the file chooser
      (ok (equal '(:ops 2 :changed (("main" "chooser")) :closed nil)
                 (act '("main" "bar" "file" "open") :click)))
      (ok (equal '(:ops 3 :changed (("main" "status")) :closed (("main" "chooser")))
                 (act '("main" "chooser") :choose '("/tmp/a.lisp")))
          ":choose")
      (ok (equal '("/tmp/a.lisp") (getf (ui-model ui) :files)))
      (act '("main" "bar" "file" "open") :click)
      (ok (equal '(:ops 2 :changed nil :closed (("main" "chooser")))
                 (act '("main" "chooser") :cancel))
          ":cancel")
      ;; the alert
      (ok (equal '(:ops 2 :changed (("main" "confirm")) :closed nil)
                 (act '("tray" "tray-menu" "quit") :click)))
      (ok (equal '(:ops 0 :changed nil :closed nil) (act '("main" "confirm") :dismiss "Maybe"))
          "no such button: the event is dropped")
      (ok (equal '(:ops 3 :changed (("main" "status")) :closed (("main" "confirm")))
                 (act '("main" "confirm") :dismiss "Yes"))
          ":dismiss by button label")
      (ok (eq :yes (getf (ui-model ui) :answer)))
      (act '("tray" "tray-menu" "quit") :click)
      (ok (equal '(:ops 3 :changed (("main" "status")) :closed (("main" "confirm")))
                 (act '("main" "confirm") :close))
          ":close on an alert")
      (ok (eq :no (getf (ui-model ui) :answer)))
      ;; the dialog
      (act '("main" "bar" "file" "about") :click)
      (ok (equal '(:ops 2 :changed nil :closed (("main" "about-dialog")))
                 (act '("main" "about-dialog") :close))
          ":close on a dialog")
      ;; a window with :on-close: a message, not the end of the run
      (ok (equal '(:ops 0 :changed nil :closed nil) (act '("main") :close)))
      (ok (ui-run-live-p ui)))))

;;; ":close that quits the run: the run is no longer live, and :closed lists
;;; the former roots."
(deftest act-close-last-window
  (let* ((ui (gallery-run :counter :act))
         (result (ui-act '("main") :close :run ui)))
    (ok (equal '(("main")) (getf result :closed)))
    (ok (null (getf result :changed)))
    (ok (not (ui-run-live-p ui)))
    (ok (ui-quit-p ui)))
  (let* ((ui (static-run (lambda () (list (window nil :key "a" :title "A")
                                          (tray :key "t" :tooltip "T")))
                         :act))
         (result (ui-act '("a") :close :run ui)))
    (ok (equal '(("a") ("t")) (getf result :closed)) "every former root")
    (ok (ui-quit-p ui))))

;;; ---- BACKEND-PERFORM is the path (step 4) ----

(defclass recording-backend (headless-backend)
  ((performed :initform nil :accessor performed))
  (:documentation "Records (handle action payload *ui*) of every BACKEND-PERFORM call."))

(defmethod backend-perform :around ((backend recording-backend) handle action payload)
  (push (list handle action payload *ui*) (performed backend))
  (call-next-method))

(defun performed-calls (backend)
  "(handle action payload) per call, oldest first."
  (mapcar (lambda (call) (subseq call 0 3)) (reverse (performed backend))))

(deftest act-goes-through-backend-perform
  (let* ((backend (make-instance 'recording-backend))
         (ui (agent-mount (stack-ui-gallery:gallery-program :form) :access :act :backend backend))
         (name (ui-handle ui '("main" "profile" "name")))
         (news (ui-handle ui '("main" "profile" "news")))
         (save (ui-handle ui '("main" "profile" "save")))
         (form (ui-handle ui '("main" "profile"))))
    (ui-act '("main" "profile" "name") :change :value "Ada" :run ui)
    (ui-act '("main" "profile" "news") :change :value t :run ui)
    (ui-act '("main" "profile" "save") :focus :run ui)
    (ui-act '("main" "profile") :submit :run ui)
    (ok (equal (list (list name :change '("Ada"))
                     (list news :change '(t))
                     (list save :focus nil)
                     (list form :submit '((:name "Ada" :age "" :news "on" :color "red"))))
               (performed-calls backend))
        "(handle action payload): (value), the computed :submit payload, NIL")
    (ok (loop for call in (performed backend) always (eq ui (fourth call)))
        "*ui* is bound to the run")
    (ok (eql save (headless-focus backend)))
    (ok (equal '(:name "Ada" :age "" :news "on" :color "red") (getf (ui-model ui) :saved))))
  (let* ((backend (make-instance 'recording-backend))
         (ui (agent-mount (stack-ui-gallery:gallery-program :windows) :access :act
                                                                      :backend backend)))
    (ui-act '("tray" "tray-menu" "quit") :click :run ui)
    (let ((quit (ui-handle ui '("tray" "tray-menu" "quit")))
          (confirm (ui-handle ui '("main" "confirm"))))
      (refusal (lambda () (ui-act '("main" "nope") :click :run ui)))
      (ui-act '("main" "confirm") :dismiss :value "No" :run ui)
      (ok (equal (list (list quit :click nil)
                       (list confirm :dismiss '("No")))
                 (performed-calls backend))
          "a refused action never reaches the backend"))))

;;; ---- Off the UI thread ----
;;; RUN-UI on its own thread; the agent calls come from another one, by run
;;; name. Conditions and restarts arrive in the calling thread.
(deftest act-from-another-thread
  (let ((name (unique-run-name "thread")))
    (call-with-threaded-run
     #'card-view
     (lambda (run)
       (multiple-value-bind (result status)
           (call-with-deadline
            (lambda ()
              (let ((*ui-agent* "remote"))
                (list (ui-tree :run name :root '("w" "card" "n"))
                      (ui-act '("w" "bump") :click :run name)
                      (ui-tree :run name :root '("w" "card" "n"))
                      (ui-find :run run :role :button)
                      (refusal-facts (refusal (lambda () (ui-act '("w" "nope") :click :run name))))
                      (handler-bind ((ui-not-actionable
                                       (lambda (c)
                                         (declare (ignore c))
                                         (invoke-restart 'skip-action))))
                        (ui-act '("w" "nope") :click :run name))
                      (ui-model run)))))
         (ok (eq :ok status) (format nil "~S ~A" status result))
         (when (eq :ok status)
           (destructuring-bind (before acted after buttons refused skipped model) result
             (ok (equal '(:role :text :name "0" :class text :path ("w" "card" "n") :actions nil)
                        before)
                 "UI-TREE by run name")
             (ok (equal '(:ops 2 :changed (("w" "card")) :closed nil) acted)
                 "UI-ACT waits for the run's loop to commit")
             (ok (equal "1" (getf after :name)) "and the tree shows it")
             (ok (equal '(("w" "bump")) buttons))
             (ok (equal '(:missing :click ("w" "nope")) refused)
                 "the condition is signalled in the calling thread")
             (ok (null skipped) "SKIP-ACTION is available there")
             (ok (equal '((:bump :agent "remote")) model)
                 "the update saw the caller's *ui-agent*")))))
     :name name
     :agent-access :act
     :update (lambda (model message)
               (values (append model (list (list message *ui-event-origin* *ui-agent*))) nil)))))
