(in-package #:ui-protocol/tests)

;;; conditions-test: the taxonomy and every restart.
;;; Brief: "Conditions and restarts"; src/conditions.lisp and src/backend.lisp
;;; headers. Restarts are invoked by name without the condition (a restart
;;; established around a re-signalled wrapper may be associated with it).

(define-condition boom (error) ())

(deftest condition-taxonomy
  (ok (subtypep 'ui-error 'error))
  (dolist (c '(ui-tree-error ui-unsupported-node ui-update-error ui-view-error ui-backend-error
               ui-wrong-thread ui-no-backend))
    (ok (subtypep c 'ui-error) (format nil "~S is a UI-ERROR" c)))
  (ok (subtypep 'ui-duplicate-key 'ui-tree-error))
  (ok (subtypep 'ui-not-main-thread 'ui-wrong-thread)))

;;; ---- ui-update-error: retry-message (after a redefinition), skip-message ----

(defclass fragile-program () ())

(defun break-fragile ()
  (eval '(defmethod ui-update ((p fragile-program) model message)
          (if (eq message :boom)
              (error 'boom)
              (values (append model (list message)) nil)))))

(defmethod ui-init ((p fragile-program)) (values '() nil))
(defmethod ui-view ((p fragile-program) model)
  (window (list (text (format nil "~D" (length model)) :key "n")) :key "w"))

(deftest update-error-retry-message
  (break-fragile)
  (let ((run (make-headless-ui (make-instance 'fragile-program)))
        (seen nil))
    (ui-send :a run)
    (ui-send :boom run)
    (ui-send :b run)
    (handler-bind ((ui-update-error
                     (lambda (c)
                       (setf seen (list (ui-error-ui-message c) (type-of (ui-error-cause c))
                                        (eq (type-of (ui-error-program c)) 'fragile-program)))
                       ;; the live fix: redefine the method, then retry
                       (eval '(defmethod ui-update ((p fragile-program) model message)
                               (values (append model (list (if (eq message :boom) :fixed message)))
                                       nil)))
                       (invoke-restart 'retry-message))))
      (ui-step run))
    (ok (equal '(:boom boom t) seen) "the condition carries the message, the cause and the program")
    (ok (equal '(:a :fixed :b) (ui-model run)) "the message ran again against the new method")
    (ok (equal "3" (snap-prop run '("w" "n") :string)))))

(deftest update-error-skip-message
  (break-fragile)
  (let ((run (make-headless-ui (make-instance 'fragile-program))))
    (ui-send :a run)
    (ui-send :boom run)
    (ui-send :b run)
    (handler-bind ((ui-update-error (lambda (c) (declare (ignore c)) (invoke-restart 'skip-message))))
      (ui-step run))
    (ok (equal '(:a :b) (ui-model run)) "the model is kept and the batch goes on")
    (ok (equal "2" (snap-prop run '("w" "n") :string))))
  (let ((run (make-headless-ui (make-instance 'fragile-program))))
    (ui-send :boom run)
    (ok (signals (ui-step run) 'ui-update-error) "unhandled, it reaches the caller")))

;;; ---- ui-view-error: use-previous-view, retry-view ----

(defvar *view-broken* nil)

(defun view-program ()
  (make-program :model 0
                :update (lambda (m msg) (declare (ignore msg)) (values (1+ m) nil))
                :view (lambda (m)
                        (when *view-broken* (error 'boom))
                        (window (list (text (format nil "~D" m) :key "n")) :key "w"))))

(deftest view-error-use-previous-view
  (setf *view-broken* nil)
  (let ((run (make-headless-ui (view-program)))
        (seen nil))
    (ui-ops run :clear t)
    (setf *view-broken* t)
    (ui-send :x run)
    (unwind-protect
         (handler-bind ((ui-view-error (lambda (c)
                                         (setf seen (list (ui-error-model c) (type-of (ui-error-cause c))))
                                         (invoke-restart 'use-previous-view))))
           (ui-step run))
      (setf *view-broken* nil))
    (ok (equal '(1 boom) seen) "the condition carries the model and the cause")
    (ok (null (ui-ops run)) "the previous tree stays: no ops")
    (ok (equal "0" (snap-prop run '("w" "n") :string)))
    (ok (= 1 (ui-model run)) "the update itself stands")
    (send-step run :y)
    (ok (equal "2" (snap-prop run '("w" "n") :string)) "the next batch renders again")))

(deftest view-error-retry-view
  (setf *view-broken* nil)
  (let ((run (make-headless-ui (view-program))))
    (setf *view-broken* t)
    (ui-send :x run)
    (unwind-protect
         (handler-bind ((ui-view-error (lambda (c) (declare (ignore c))
                                         (setf *view-broken* nil)
                                         (invoke-restart 'retry-view))))
           (ui-step run))
      (setf *view-broken* nil))
    (ok (equal "1" (snap-prop run '("w" "n") :string)))))

;;; ---- ui-unsupported-node: use-placeholder, skip-node ----

(defun badge-program ()
  (fixed-view (lambda (m) (declare (ignore m))
                (window (list (badge "up" :key "b" :status :ok :a11y '(:label "Status"))
                              (text "after" :key "t"))
                        :key "w"))))

(deftest unsupported-node-placeholder
  (let ((seen nil))
    (let ((run (handler-bind ((ui-unsupported-node
                                (lambda (c)
                                  (setf seen (list (type-of (ui-error-node c))
                                                   (typep (ui-error-backend c) 'headless-backend)))
                                  (invoke-restart 'use-placeholder))))
                 (mount (badge-program) :refuse '(badge)))))
      (ok (equal '(badge t) seen))
      (ok (equal '("b" "t") (child-keys run "w")) "the placeholder keeps the key")
      (ok (eq 'text (snap-class (snap run "w" "b"))))
      (ok (equal "badge: Status" (snap-prop run '("w" "b") :string))
          "a TEXT with the class name and the a11y label"))))

(deftest unsupported-node-skip
  (let ((run (handler-bind ((ui-unsupported-node
                              (lambda (c) (declare (ignore c)) (invoke-restart 'skip-node))))
               (mount (badge-program) :refuse '(badge)))))
    (ok (equal '("t") (child-keys run "w")) "the node is left out"))
  (ok (signals (mount (badge-program) :refuse '(badge)) 'ui-unsupported-node)))

(deftest raw-html-needs-capability
  (let ((program (fixed-view (lambda (m) (declare (ignore m))
                               (window (list (canvas:el :p nil "raw")) :key "w")))))
    (ok (signals (mount program) 'ui-unsupported-node) "no :raw-html capability")
    (ok (typep (mount program :capabilities '(:raw-html t)) 'ui-run) "with it, a raw node mounts")))

;;; ---- ui-backend-error: continue, abort-run ----

(deftest backend-error-continue
  (let* ((program (make-program :model "a"
                                :update (lambda (m msg) (declare (ignore m)) (values msg nil))
                                :view (lambda (m) (window (list (text m :key "t")) :key "w"))))
         (run (mount program :fail-ops '(:set)))
         (seen nil))
    (ui-send "b" run)
    (handler-bind ((ui-backend-error (lambda (c)
                                       (setf seen (ui-error-operation c))
                                       (invoke-restart 'continue))))
      (ui-step run))
    (ok (eq 'backend-set seen) "OPERATION names the GF")
    (ok (equal "a" (snap-prop run '("w" "t") :string)) "CONTINUE skips the failed op")
    (ok (equal "b" (ui-model run)))))

;;; ---- ui-backend-warning: a backend in trouble that goes on (ui-protocol#103) ----

(define-condition telling-error (error)
  ((text :initarg :text :reader telling-error-text))
  (:report (lambda (c s) (write-string (telling-error-text c) s))))

(defun trouble-run ()
  (mount (make-program :model 0
                       :update (lambda (model message)
                                 (declare (ignore message))
                                 (1+ model))
                       :view (lambda (model)
                               (window (text (princ-to-string model) :key "t") :key "w")))))

(defun warned (thunk)
  "Call THUNK with every warning kept and muffled -> the warnings, oldest first."
  (let ((warnings '()))
    (handler-bind ((warning (lambda (c)
                              (push c warnings)
                              (muffle-warning c))))
      (funcall thunk))
    (nreverse warnings)))

(deftest backend-warning-reaches-the-program
  (let* ((run (trouble-run))
         (cause (make-condition 'telling-error :text "typed hunter2"))
         (told '())
         (at-once (warned (lambda ()
                            (setf told (ui-backend-warn run 'backend-commit :cause cause
                                                                            :message "no accessibility tree"))))))
    (ok told "true: it will be told")
    (ok (null at-once) "not inside the backend's own work")
    (ui-ops run :clear t)
    (let* ((warnings (warned (lambda () (ok (eql 0 (ui-step run)) "no message"))))
           (warning (first warnings)))
      (ok (eql 1 (length warnings)))
      (ok (typep warning 'ui-backend-warning))
      (ok (not (typep warning 'error)) "a program that handles errors goes on")
      (ok (eq (backend-of run) (ui-error-backend warning)))
      (ok (eq 'backend-commit (ui-error-operation warning)))
      (ok (eq cause (ui-error-cause warning)))
      (ok (equal "no accessibility tree" (ui-error-message warning)))
      (let ((text (princ-to-string warning)))
        (ok (search "no accessibility tree" text))
        (ok (search "BACKEND-COMMIT" text))
        (ok (search "TELLING-ERROR" text) "the type of the cause")
        (ok (not (search "hunter2" text)) "never its text"))
      (ok (not (search "hunter2" (prin1-to-string warning)))))
    (ok (null (ui-ops run)) "no commit for it")
    (ok (ui-run-live-p run))
    (ok (null (warned (lambda () (ui-step run)))) "told once")
    (ui-stop run)))

(deftest backend-warning-from-another-thread
  (let ((run (trouble-run)))
    (ok (eq :ok (nth-value 1 (call-with-deadline
                              (lambda () (ui-backend-warn run 'backend-perform))))))
    (let ((warnings (warned (lambda () (step-until run (constantly t))))))
      (ok (eql 1 (length warnings)))
      (ok (null (ui-error-cause (first warnings))))
      (ok (search "BACKEND-PERFORM" (princ-to-string (first warnings)))))
    (ui-stop run)))

(deftest backend-warning-and-what-a-handler-does
  (testing "a handler may end the run"
    (let ((run (trouble-run)))
      (ui-backend-warn run 'backend-commit)
      (handler-bind ((ui-backend-warning (lambda (c)
                                           (declare (ignore c))
                                           (invoke-restart 'abort-run))))
        (ui-step run))
      (ok (eq :aborted (ui-run-state run)))
      (ok (null (ui-backend-warn run 'backend-commit)) "NIL: nobody is left to tell")))
  (testing "unhandled it is a line on the error output, also when that is closed"
    (let ((run (trouble-run))
          (stream (make-string-output-stream)))
      (ui-backend-warn run 'backend-commit :message "part lost")
      (let ((*error-output* stream))
        (ui-step run))
      (ok (search "part lost" (get-output-stream-string stream)))
      (close stream)
      (ui-backend-warn run 'backend-commit)
      (ui-send :go run)
      (let ((*error-output* stream))
        (ok (eql 1 (ui-step run)) "the batch goes on"))
      (ok (eql 1 (ui-model run)))
      (ui-stop run)))
  (testing "the arguments"
    (let ((run (trouble-run)))
      (ok (signals (ui-backend-warn run 'backend-commit :message :lost) 'type-error))
      (ok (signals (ui-backend-warn run "typed text") 'type-error) "an operation is a symbol")
      (ui-stop run))))

;;; ---- backend-stop on every exit path; abort-run; ui-no-backend ----

(deftest backend-stop-every-exit
  (let ((backend (make-instance 'headless-backend)))
    (multiple-value-bind (result status)
        (call-with-deadline (lambda () (run-ui (make-program :model 1 :command :quit
                                                             :view (lambda (m) (declare (ignore m))
                                                                     (window nil :key "w")))
                                               :backend backend)))
      (ok (and (eq status :ok) (eql 1 result)) "a normal quit returns the model")
      (ok (= 1 (headless-stop-count backend)) "BACKEND-STOP ran once")))
  (let ((backend (make-instance 'headless-backend)))
    (multiple-value-bind (result status)
        (call-with-deadline (lambda () (run-ui (make-program :view (lambda (m) (declare (ignore m))
                                                                     (error 'boom)))
                                               :backend backend)))
      (ok (and (eq status :error) (typep result 'ui-view-error)) "an unhandled error escapes")
      (ok (= 1 (headless-stop-count backend)) "BACKEND-STOP ran on the way out")))
  (let ((backend (make-instance 'headless-backend :fail-ops '(:create))))
    (multiple-value-bind (result status)
        (call-with-deadline (lambda ()
                              (handler-bind ((ui-backend-error
                                               (lambda (c) (declare (ignore c))
                                                 (invoke-restart 'abort-run))))
                                (run-ui (make-program :model 7
                                                      :view (lambda (m) (declare (ignore m))
                                                              (window nil :key "w")))
                                        :backend backend))))
      (ok (and (eq status :ok) (null result)) "ABORT-RUN: RUN-UI returns NIL")
      (ok (= 1 (headless-stop-count backend)) "BACKEND-STOP ran after ABORT-RUN"))))

(deftest no-backend
  (multiple-value-bind (result status)
      (call-with-deadline (lambda ()
                            (let ((*ui-backend* nil))
                              (handler-case (run-ui (make-program :model 1 :command :quit))
                                (ui-no-backend () :signalled)))))
    (ok (and (eq status :ok) (eq :signalled result)) "no backend: UI-NO-BACKEND"))
  (multiple-value-bind (result status)
      (call-with-deadline (lambda ()
                            (let ((*ui-backend* nil))
                              (handler-bind ((ui-no-backend
                                               (lambda (c) (declare (ignore c))
                                                 (use-value (make-instance 'headless-backend)))))
                                (run-ui (make-program :model 3 :command :quit
                                                      :view (lambda (m) (declare (ignore m))
                                                              (window nil :key "w"))))))))
    (ok (and (eq status :ok) (eql 3 result)) "USE-VALUE supplies a backend"))
  (multiple-value-bind (result status)
      (call-with-deadline (lambda ()
                            (let ((*ui-backend* (make-instance 'headless-backend)))
                              (run-ui (make-program :model 4 :command :quit
                                                    :view (lambda (m) (declare (ignore m))
                                                            (window nil :key "w")))))))
    (ok (and (eq status :ok) (eql 4 result)) "*UI-BACKEND* is the default")))
