(in-package #:ui-protocol/tests)

;;; agent-watch-test (slice UA, .team-solve/task.md "Waiting and watching",
;;; "Runs: names, access, registry", "Screenshots"): UI-WATCH, UI-WAIT-FOR on
;;; the virtual clock, the run registry, UI-CAPTURE.

(defun probe-program ()
  (fixed-view (lambda (model) (declare (ignore model)) (window nil :key "w" :title "Probe"))))

;;; ---- UI-WATCH ----

(deftest watch-commits
  (let* ((ui (gallery-run :counter :act))
         (ui-thread (bt:current-thread))
         (seen (make-instance 'collector))
         (token (ui-watch (lambda (commit)
                            (collector-add seen (list commit (bt:current-thread))))
                          :run ui))
         (result (ui-act '("main" "inc") :click :run ui)))  ; an agent's commit
    (ok token "a token")
    (fire-step ui '("main" "inc") :click)                   ; a user's commit
    (send-step ui :noop)                                    ; a batch with no ops
    (fire-step ui '("main" "dec") :click)
    (ok (wait-until (lambda () (= 3 (length (collector-items seen)))))
        "one call per commit that has ops")
    (let ((items (collector-items seen)))
      (ok (equal '((:ops 2 :changed (("main" "count") ("main" "dec")) :closed nil)
                   (:ops 1 :changed (("main" "count")) :closed nil)
                   (:ops 1 :changed (("main" "count")) :closed nil))
                 (mapcar #'first items))
          "in commit order; the batch without ops is not reported")
      (ok (equal result (first (first items))) "the plist UI-ACT returns")
      (ok (loop for item in items never (eq ui-thread (second item)))
          "never on the UI thread"))
    ;; UI-UNWATCH
    (ok (ui-unwatch token) "true: the watch was active")
    (ok (null (ui-unwatch token)) "NIL: it is not any more")
    (let* ((other (make-instance 'collector))
           (other-token (ui-watch (lambda (commit) (collector-add other commit)) :run ui)))
      (fire-step ui '("main" "inc") :click)
      (ok (wait-until (lambda () (= 1 (length (collector-items other)))))
          "another watch gets the next commit")
      (sleep 0.05)
      (ok (= 3 (length (collector-items seen))) "the unwatched function is not called again")
      (ok (ui-unwatch other-token)))))

(deftest watch-error-removes-the-watch
  (let* ((ui (gallery-run :counter))
         (calls (make-instance 'collector))
         (good (make-instance 'collector))
         (bad-token (ui-watch (lambda (commit)
                                (collector-add calls commit)
                                (error "a failing watcher (agent-watch-test, on purpose)"))
                              :run ui))
         (good-token (ui-watch (lambda (commit) (collector-add good commit)) :run ui)))
    (fire-step ui '("main" "inc") :click)
    (fire-step ui '("main" "inc") :click)
    (ok (wait-until (lambda () (= 2 (length (collector-items good))))) "the other watch goes on")
    (ok (wait-until (lambda () (collector-items calls))) "the failing watch was called")
    (sleep 0.05)
    (ok (= 1 (length (collector-items calls))) "once: its error removed it")
    (ok (null (ui-unwatch bad-token)) "it is not active any more")
    (ok (ui-unwatch good-token))))

(deftest watch-and-wait-need-read-access
  (let ((ui (gallery-run :counter :none)))
    (ok (equal '(:denied :read nil)
               (refusal-facts (refusal (lambda () (ui-watch (lambda (commit) commit) :run ui))))))
    (ok (equal '(:denied :read nil)
               (refusal-facts
                (refusal (lambda () (ui-wait-for '(:name "Count: 0") :run ui :timeout 1))))))
    (ok (zerop (backend-clock (backend-of ui))) "refused at once")))

;;; ---- UI-WAIT-FOR ----

(deftest wait-for-matches-at-once
  (let* ((ui (gallery-run :counter))
         (backend (backend-of ui)))
    (ok (equal '(("main" "count")) (ui-wait-for '(:name "Count: 0") :run ui)))
    (ok (equal '(("main" "inc") ("main" "dec"))
               (ui-wait-for '(:role :button :within ("main")) :run ui :timeout 1))
        "SPEC is a plist of UI-FIND criteria")
    (ok (zerop (backend-clock backend)) "no time passed")
    (ui-send :inc ui)
    (ok (equal '(("main" "count")) (ui-wait-for '(:name "Count: 1") :run ui :timeout 1))
        "what is queued is handled first")
    (ok (zerop (backend-clock backend)))))

;;; The gallery clock ticks every second: the wait moves the virtual clock.
(deftest wait-for-on-the-virtual-clock
  (let* ((ui (gallery-run :clock))
         (backend (backend-of ui)))
    (ok (equal '(("main" "ticks"))
               (ui-wait-for '(:name "3" :within ("main" "ticks")) :run ui :timeout 10)))
    (ok (= 3 (backend-clock backend)) "the clock stands at the third tick")
    (ok (eql 3 (getf (ui-model ui) :ticks)))))

(deftest wait-timeout
  (let* ((ui (gallery-run :counter))
         (backend (backend-of ui))
         (c (handler-case (progn (ui-wait-for '(:name "never") :run ui :timeout 3) nil)
              (ui-wait-timeout (c) c))))
    (ok (typep c 'ui-wait-timeout))
    (ok (typep c 'ui-error))
    (ok (equal '(:name "never") (ui-error-spec c)))
    (ok (= 3 (ui-error-seconds c)))
    (ok (= 3 (backend-clock backend)) "the clock moved by exactly the timeout")
    (ok (signals (ui-wait-for '(:name "never") :run ui) 'ui-wait-timeout))
    (ok (= 13 (backend-clock backend)) "the default timeout is 10 seconds"))
  (let* ((ui (gallery-run :clock))
         (backend (backend-of ui)))
    (ok (signals (ui-wait-for '(:name "never") :run ui :timeout 2.5) 'ui-wait-timeout))
    (ok (= 2.5 (backend-clock backend)))
    (ok (equal "2" (snap-prop ui '("main" "ticks") :string))
        "the ticks due meanwhile were delivered")))

;;; ---- The registry ----

(defun run-entry (name)
  "The (UI-RUNS) entry of the run named NAME, or NIL."
  (find name (ui-runs) :key (lambda (entry) (getf entry :name)) :test #'equal))

(deftest runs-entries
  (let ((name (unique-run-name "entry"))
        (acting (unique-run-name "entry"))
        (ruled (unique-run-name "entry"))
        (tray-only (unique-run-name "entry")))
    (with-agent-run (ui (stack-ui-gallery:gallery-program :counter) :access :read :name name)
      (ok (equal (list :name name :title "Counter" :backend 'headless-backend :state :running
                       :access :read)
                 (run-entry name)))
      (ok (not (eq (ui-runs) (ui-runs))) "a fresh list")
      (ok (eq ui (find-ui-run name)))
      (ok (equal name (ui-run-name ui)))
      (with-agent-run (other (stack-ui-gallery:gallery-program :form) :access :act :name acting)
        (ok (equal (list :name acting :title "Form" :backend 'headless-backend :state :running
                         :access :act)
                   (run-entry acting)))
        (ok (eq other (find-ui-run acting)))
        (let ((names (mapcar (lambda (entry) (getf entry :name)) (ui-runs))))
          (ok (< (position name names :test #'equal) (position acting names :test #'equal))
              "in start order"))))
    (with-agent-run (ui (probe-program) :access (stack-policy:make-policy
                                                 :name "ua-entry"
                                                 :rules '((permit :id "read-all" :action "read")))
                                        :name ruled)
      (ok (equal (list :name ruled :title "Probe" :backend 'headless-backend :state :running
                       :access :policy)
                 (run-entry ruled))
          "a policy object reads :policy"))
    (with-agent-run (ui (fixed-view (lambda (model)
                                      (declare (ignore model))
                                      (tray :key "t" :tooltip "T")))
                        :access :read :name tray-only)
      (ok (equal (list :name tray-only :title nil :backend 'headless-backend :state :running
                       :access :read)
                 (run-entry tray-only))
          "no window root: no title"))))

(deftest stopped-run-is-unregistered
  (let* ((name (unique-run-name "stopped"))
         (ui (agent-mount (probe-program) :access :read :name name)))
    (unwind-protect
         (progn
           (ok (eq ui (find-ui-run name)))
           (ui-stop ui)
           (ok (null (find-ui-run name)) "FIND-UI-RUN: live runs only")
           (ok (null (run-entry name)))
           (with-agent-run (again (probe-program) :access :read :name name)
             (ok (eq again (find-ui-run name)) "the name is free again")))
      (ui-stop ui))))

(deftest run-is-registered-when-it-starts
  (let* ((name (unique-run-name "new"))
         (run (make-ui-run (probe-program) (make-instance 'headless-backend)
                           :name name :agent-access :act)))
    (ok (equal name (ui-run-name run)))
    (ok (eq :act (ui-run-agent-access run)))
    (ok (null (find-ui-run name)) "not before UI-RUN-START")
    (unwind-protect
         (progn
           (ui-run-start run)
           (ok (eq run (find-ui-run name)))
           (ok (equal "Probe" (getf (run-entry name) :title))))
      (ui-stop run))))

(defclass ua-name-probe (test-program) ()
  (:documentation "A program class of this test's own, so that its default run names are."))

(deftest run-default-names
  (flet ((start ()
           (make-headless-ui
            (make-instance 'ua-name-probe
                           :view (lambda (model)
                                   (declare (ignore model))
                                   (window nil :key "w" :title "Probe"))))))
    (let ((a (start)) (b nil) (c nil))
      (unwind-protect
           (progn
             (ok (equal "ua-name-probe-1" (ui-run-name a)) "the class name downcased, -, 1")
             (setf b (start))
             (ok (equal "ua-name-probe-2" (ui-run-name b)))
             (ui-stop a)
             (setf c (start))
             (ok (equal "ua-name-probe-1" (ui-run-name c)) "the smallest free N"))
        (dolist (run (list a b c))
          (when run (ui-stop run)))))))

(deftest run-duplicate-name
  (let ((name (unique-run-name "dup"))
        (other-name (unique-run-name "dup")))
    (with-agent-run (ui (probe-program) :access :read :name name)
      (ok (signals (make-headless-ui (probe-program) :name name) 'ui-error)
          "a live run has that name")
      (let ((second nil))
        (unwind-protect
             (progn
               (setf second (handler-bind ((ui-error
                                             (lambda (c)
                                               (declare (ignore c))
                                               (invoke-restart 'use-value other-name))))
                              (make-headless-ui (probe-program) :name name)))
               (ok (equal other-name (ui-run-name second)) "USE-VALUE: another name")
               (ok (eq second (find-ui-run other-name)))
               (ok (eq ui (find-ui-run name))))
          (when second (ui-stop second)))))))

(deftest run-designators
  (let ((name (unique-run-name "named")))
    (with-agent-run (ui (stack-ui-gallery:gallery-program :counter) :access :act :name name)
      (ok (equal (ui-tree :run ui) (ui-tree :run name)) "a run or its name")
      (ok (equal '(("main" "inc") ("main" "dec")) (ui-find :run name :role :button)))
      (ok (equal '(:ops 2 :changed (("main" "count") ("main" "dec")) :closed nil)
                 (ui-act '("main" "inc") :click :run name)))
      (ok (equal '(("main" "count")) (ui-wait-for '(:name "Count: 1") :run name :timeout 1)))
      (ok (signals (ui-tree :run "ua-no-such-run") 'ui-error) "no live run of that name")
      (ok (signals (ui-act '("main" "inc") :click :run "ua-no-such-run") 'ui-error)))))

;;; ---- UI-CAPTURE ----

(defclass capturing-backend (headless-backend) ()
  (:documentation "A headless backend that can capture (made with :capabilities (:capture t ...))."))

(defmethod backend-capture ((backend capturing-backend) handle)
  (list :image handle))

(defun capturing-backend ()
  (make-instance 'capturing-backend
                 :capabilities (list :capture t :tray t :multiple-windows t :native-alert t)))

(deftest capture
  (let ((ui (gallery-run :counter)))
    (ok (equal '(:unsupported :capture ("main"))
               (refusal-facts (refusal (lambda () (ui-capture '("main") :run ui)))))
        "the headless backend has no :capture"))
  (let ((ui (agent-mount (stack-ui-gallery:gallery-program :counter)
                         :access :read :backend (capturing-backend))))
    (ok (equal (list :image (ui-handle ui '("main" "inc")))
               (ui-capture '("main" "inc") :run ui))
        "what BACKEND-CAPTURE returns")
    (ok (equal '(:missing :capture ("main" "nope"))
               (refusal-facts (refusal (lambda () (ui-capture '("main" "nope") :run ui)))))))
  (let ((ui (agent-mount (stack-ui-gallery:gallery-program :counter)
                         :access :none :backend (capturing-backend))))
    (ok (equal '(:denied :read ("main" "inc"))
               (refusal-facts (refusal (lambda () (ui-capture '("main" "inc") :run ui)))))
        "it needs read access")))
