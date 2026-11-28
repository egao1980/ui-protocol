(in-package #:ui-protocol/tests)

;;; program-test: init / update / view, commands.
;;; Brief: "The model" (Program, Messages, Commands), "Proposed sealed contract"
;;; row program-test; src/commands.lisp header.

(defun counter-view (model)
  (window (list (text (format nil "~D" model) :key "n")) :key "w"))

(defun counter-update (model message)
  (values (case message (:inc (1+ model)) (t model)) nil))

;;; Brief "Program": init -> update -> one view per batch.
(deftest init-update-view-cycle
  (let* ((program (make-program :model 0 :update #'counter-update :view #'counter-view))
         (run (make-headless-ui program)))
    (ok (= 1 (views program)) "the first mount is one view")
    (ok (equal "0" (snap-prop run '("w" "n") :string)))
    (ui-send :inc run)
    (ui-send :inc run)
    (ui-send :inc run)
    (ok (= 3 (ui-step run)) "UI-STEP returns the number of messages processed")
    (ok (= 2 (views program)) "three queued messages are one batch: one view")
    (ok (equal "3" (snap-prop run '("w" "n") :string)))
    (ok (= 3 (ui-model run)))
    (ok (= 0 (ui-step run)) "an empty queue processes nothing")
    (ok (= 2 (views program)) "and runs no view")))

;;; Brief "Program" table: the defaults of UI-INIT, UI-UPDATE, UI-SUBSCRIPTIONS.
(defclass bare-program () ((views :initform 0 :accessor views)))
(defmethod ui-view ((p bare-program) model)
  (incf (views p))
  (window (list (text (format nil "~S" model) :key "m")) :key "w"))

(deftest program-defaults
  (let* ((program (make-instance 'bare-program))
         (run (make-headless-ui program)))
    (ok (null (ui-model run)) "default UI-INIT: (values nil nil)")
    (ok (equal "NIL" (snap-prop run '("w" "m") :string)))
    (ui-send :anything run)
    (ok (= 1 (ui-step run)))
    (ok (null (ui-model run)) "default UI-UPDATE keeps the model")
    (ok (null (ui-subscriptions program nil)) "default UI-SUBSCRIPTIONS is NIL")
    (ok (equal '(nil nil) (multiple-value-list (ui-init program))))
    (ok (equal '(:m nil) (multiple-value-list (ui-update program :m :msg))))))

;;; Brief "Commands": :quit closes every window and ends the run.
(deftest quit-command
  (let* ((program (make-program :model 0
                                :update (lambda (m msg)
                                          (case msg
                                            (:bye (values m :quit))
                                            (:inc (values (1+ m) nil))
                                            (t (values m nil))))
                                :view #'counter-view))
         (run (make-headless-ui program)))
    (ui-ops run :clear t)
    (ui-send :inc run)
    (ui-send :bye run)
    (ui-send :inc run)
    (ui-step run)
    (ok (ui-quit-p run))
    (ok (= 1 (ui-model run)) "messages after :quit are not processed")
    (ok (null (ui-snapshot run)) "every window is closed")
    (ok (equal '((:remove 0 1) (:destroy 1)) (ui-ops run))
        "quit removes and destroys the roots, nothing else (no view after :quit)")))

;;; Brief "Commands": RUN-UI returns the final model.
(deftest run-ui-returns-model
  (multiple-value-bind (result status)
      (call-with-deadline
       (lambda ()
         (run-ui (make-program :model 5 :command (batch nil :quit nil)
                               :view #'counter-view)
                 :backend (make-instance 'headless-backend))))
    (ok (eq :ok status) (format nil "run-ui finished (~S ~A)" status result))
    (ok (eql 5 result))))

;;; Brief "Commands": (batch &rest commands), NILs dropped, run in order.
(deftest batch-command
  (ok (equal '(:batch :quit) (batch nil :quit nil)))
  (ok (equal '(:batch) (batch)))
  (let* ((program (make-program
                   :model '()
                   :update (lambda (m msg)
                             (if (eq msg :go)
                                 ;; a literal batch with NILs: run in order
                                 (values m (list :batch nil (clipboard-write "a") nil
                                                 (clipboard-read :got)))
                                 (values (append m (list msg)) nil)))
                   :view (lambda (m) (declare (ignore m)) (window nil :key "w"))))
         (run (make-headless-ui program)))
    (ui-send :go run)
    (ui-step run)
    (ok (equal "a" (headless-clipboard (backend-of run))))
    (ok (equal '((:got "a")) (ui-model run))
        "the clipboard read of the same batch sees the write; its message is in the batch")))

;;; Brief "Commands" (task): off the UI thread, result and error messages.
(define-condition task-failed (error) ())

(deftest task-command
  (let* ((ui-thread (bt:current-thread))
         (program (make-program
                   :model '()
                   :update (lambda (m msg)
                             (case msg
                               (:work (values m (task (lambda () (list :on (bt:current-thread)))
                                                      :message :done)))
                               (:plain (values m (task (lambda () :finished))))
                               (:nothing (values m (task (lambda () nil) :message :never)))
                               (:fail (values m (task (lambda () (error 'task-failed))
                                                      :error-message :failed)))
                               (t (values (append m (list msg)) nil))))
                   :view (lambda (m) (declare (ignore m)) (window nil :key "w"))))
         (run (make-headless-ui program)))
    (ui-send :work run)
    (ok (step-until run (lambda () (ui-model run))) "the task's message arrives")
    (let ((message (first (ui-model run))))
      (ok (and (consp message) (eq :done (first message)))
          "a result is appended to :MESSAGE")
      (ok (and (consp message) (not (eq ui-thread (second (second message)))))
          "the task ran off the UI thread"))
    (ui-send :plain run)
    (ok (step-until run (lambda () (= 2 (length (ui-model run))))))
    (ok (eq :finished (second (ui-model run))) "without :MESSAGE the result is the message")
    (ui-send :nothing run)
    (ui-send :fail run)
    (ok (step-until run (lambda () (= 3 (length (ui-model run))))))
    (let ((failure (third (ui-model run))))
      (ok (and (consp failure) (eq :failed (first failure))
               (typep (second failure) 'task-failed))
          "a condition is appended to :ERROR-MESSAGE (a NIL result sends nothing)"))))

(deftest task-error-resignalled
  (let* ((program (make-program
                   :model '()
                   :update (lambda (m msg)
                             (if (eq msg :fail)
                                 (values m (task (lambda () (error 'task-failed))))
                                 (values m nil)))
                   :view (lambda (m) (declare (ignore m)) (window nil :key "w"))))
         (run (make-headless-ui program))
         (caught nil))
    (ui-send :fail run)
    (handler-case (step-until run (lambda () nil) :timeout 5)
      (task-failed (c) (setf caught c)))
    (ok (typep caught 'task-failed)
        "without :ERROR-MESSAGE the condition is signalled again on the UI thread")))

;;; Brief "Commands" (effect): after the reconcile and commit, backend bound.
(defvar *effect-seen* nil)

(deftest effect-command
  (setf *effect-seen* nil)
  (let* ((program (make-program
                   :model nil
                   :update (lambda (m msg)
                             (case msg
                               (:show (values :shown
                                              (effect (lambda ()
                                                        (setf *effect-seen*
                                                              (list :backend *ui-backend*
                                                                    :run *ui*
                                                                    :text (snap-prop *ui* '("w" "t")
                                                                                     :string)))
                                                        :effect-done))))
                               (t (values (list m msg) nil))))
                   :view (lambda (m)
                           (window (list (text (format nil "~(~A~)" m) :key "t")) :key "w"))))
         (run (make-headless-ui program)))
    (ui-send :show run)
    (ui-step run)
    (ok (eq (backend-of run) (getf *effect-seen* :backend)) "*UI-BACKEND* is bound")
    (ok (eq run (getf *effect-seen* :run)) "*UI* is bound")
    (ok (equal "shown" (getf *effect-seen* :text)) "the effect runs after the commit")
    (ok (eq :shown (ui-model run)) "its message waits for the next batch")
    (ui-step run)
    (ok (equal '(:shown :effect-done) (ui-model run)) "a non-NIL result is sent as a message")))

;;; Brief "Commands" (focus): after the commit, by key path.
(deftest focus-command
  (let* ((program (make-program
                   :model nil
                   :update (lambda (m msg)
                             (if (eq msg :focus)
                                 (values t (focus '("w" "b")))
                                 (values m nil)))
                   :view (lambda (m)
                           (window (append (list (text "x" :key "t"))
                                           (when m (list (button "B" :key "b" :on-click :b))))
                                   :key "w"))))
         (run (make-headless-ui program)))
    (ui-send :focus run)
    (ui-step run)
    (ok (integerp (ui-handle run '("w" "b"))))
    (ok (eql (ui-handle run '("w" "b")) (headless-focus (backend-of run)))
        "BACKEND-FOCUS gets the handle of the node mounted in the same batch")))

;;; Brief "Commands" (clipboard-write, clipboard-read) on the headless clipboard.
(deftest clipboard-commands
  (let* ((program (make-program
                   :model '()
                   :update (lambda (m msg)
                             (case msg
                               (:write (values m (clipboard-write "hello")))
                               (:read (values m (clipboard-read '(:pasted 1))))
                               (t (values (append m (list msg)) nil))))
                   :view (lambda (m) (declare (ignore m)) (window nil :key "w"))))
         (run (make-headless-ui program)))
    (setf (headless-clipboard (backend-of run)) "from the os")
    (ui-send :read run)
    (ui-step run)
    (ok (equal '((:pasted 1 "from the os")) (ui-model run)) "the text is appended to the handler")
    (ui-send :write run)
    (ui-step run)
    (ok (equal "hello" (headless-clipboard (backend-of run))))))

;;; Brief "Proposed sealed contract": an unknown command is a TYPE-ERROR.
(deftest unknown-command
  (dolist (bad '((:frobnicate 1) 42 "quit"))
    (let* ((program (make-program
                     :model nil
                     :update (lambda (m msg) (declare (ignore msg)) (values m bad))
                     :view (lambda (m) (declare (ignore m)) (window nil :key "w"))))
           (run (make-headless-ui program)))
      (ui-send :go run)
      (ok (signals (ui-step run) 'type-error) (format nil "~S is a TYPE-ERROR" bad)))))

;;; Brief "Commands": the list shapes are literal (tui-protocol compatible).
(deftest command-shapes
  (let ((f (lambda () nil)))
    (ok (equal '(:tick 1 :message :tick) (tick 1)))
    (ok (equal '(:tick 2 :message :beep) (tick 2 :message :beep)))
    (ok (equal '(:tick 0.5 :message (:t 1)) (tick 0.5 :message '(:t 1))))
    (ok (signals (tick -1) 'type-error))
    (ok (equal (list :task f) (task f)) "(task f) is tui-protocol's (:task f)")
    (ok (equal (list :task f :message :m) (task f :message :m)))
    (ok (equal (list :task f :message :m :error-message :e) (task f :message :m :error-message :e)))
    (ok (equal (list :task f :error-message :e) (task f :error-message :e)))
    (ok (signals (task :not-a-function) 'type-error))
    (ok (equal (list :effect f) (effect f)))
    (ok (equal '(:focus ("a" "b")) (focus '("a" "b"))))
    (ok (equal '(:clipboard-write "t") (clipboard-write "t")))
    (ok (equal '(:clipboard-read :h) (clipboard-read :h)))
    (ok (equal '(:batch (:clipboard-write "t") :quit) (batch (clipboard-write "t") nil :quit)))))

;;; Brief "Run" API: UI-STOP ends the run like :quit.
(deftest ui-stop-ends-run
  (let ((run (make-headless-ui (make-program :model 0 :view #'counter-view))))
    (ng (ui-quit-p run))
    (ui-stop run)
    (ui-step run)
    (ok (ui-quit-p run))
    (ok (null (ui-snapshot run)))))
