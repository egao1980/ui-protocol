(in-package #:ui-protocol)

;;; The run (brief: "Threading and the loop", "The reconciler" / Events).
;;;
;;; GIVEN: the UI-RUN class and its readers, the variables. Implemented: every
;;; function.
;;;
;;; A run holds the program, the model, the backend, the reconciler's mirror,
;;; a thread-safe queue, the active subscriptions and the UI thread.
;;;
;;; (run-ui program &key backend on-main-thread) -> the final model.
;;;   BACKEND defaults to *UI-BACKEND*; none: UI-NO-BACKEND with USE-VALUE
;;;   (a backend). The calling thread is the UI thread, except off thread 0
;;;   (UI-MAIN-THREAD-P false) when ON-MAIN-THREAD is true or the backend's
;;;   BACKEND-REQUIRES-MAIN-THREAD-P is: ON-MAIN-THREAD true submits the run
;;;   to thread 0 (src/threads.lisp) and returns its model; otherwise
;;;   UI-NOT-MAIN-THREAD (OPERATION RUN-UI, EXPECTED thread 0) is signalled
;;;   with the restart RUN-ON-MAIN-THREAD, which does the same.
;;;   Steps: BACKEND-START; UI-INIT and its command; the first mount (view,
;;;   reconcile, ops, BACKEND-COMMIT, post-commit commands, subscriptions);
;;;   BACKEND-RUN-LOOP until :quit, UI-STOP or ABORT-RUN. BACKEND-STOP runs on
;;;   every exit path (UNWIND-PROTECT), exactly once. Returns the model, or
;;;   NIL after ABORT-RUN.
;;; A batch (one step): run the queued UI-CALL thunks and messages in queue
;;; order; each message goes through UI-UPDATE (errors: UI-UPDATE-ERROR) and
;;; its command runs; if at least one message was processed: one UI-VIEW
;;; (errors: UI-VIEW-ERROR), RECONCILE, the ops, BACKEND-COMMIT, the
;;; post-commit commands (:effect, :focus), UI-SUBSCRIPTIONS and the diff.
;;; *UI* is bound to the run during all of it.
;;;
;;; (ui-send message &optional (run *ui*)) any thread: queue MESSAGE. Messages
;;;   sent from one thread are processed in the order sent.
;;; (ui-call function &key (run *ui*) wait) any thread: run FUNCTION on the
;;;   UI thread through BACKEND-CALL. On the UI thread itself it runs at once
;;;   and returns FUNCTION's values. Elsewhere, WAIT NIL returns NIL at once;
;;;   WAIT true blocks until FUNCTION ran, returns its values, and signals
;;;   again (ERROR C) in the calling thread a condition C that FUNCTION
;;;   signalled (the UI thread goes on).
;;; (ui-stop &optional (run *ui*)) any thread: end the run as :quit does.
;;; (ui-model &optional (run *ui*)) any thread: the current model, read
;;;   through UI-CALL with :WAIT T.
;;; (ui-handle run key-path) UI thread: the handle mounted at KEY-PATH, or NIL.
;;;
;;; (ui-dispatch run handle event &rest payload) -> the message queued, or NIL
;;; when the event is dropped. UI thread only (else UI-WRONG-THREAD,
;;; OPERATION UI-DISPATCH). Called by backends (and the headless UI-FIRE).
;;; - HANDLE 0 is the app: app events and shortcuts (commands.lisp).
;;; - Dropped: HANDLE not mounted (stale), the node's handler for EVENT is NIL,
;;;   or the node is disabled (its :ENABLED prop is NIL).
;;; - Message: (append (ensure-list handler) payload) when PAYLOAD is non-empty,
;;;   else HANDLER as it is. Payloads per event (what the backend passes):
;;;     :click none; :change the new value (a string; checkbox: a boolean);
;;;     :submit form: a field plist (keyword -> string, CANVAS:COERCE-FORM's
;;;       params), text-input / textarea: the string; :toggle open-p;
;;;     :select the tab key; :sort the sort string ("name" / "-name");
;;;     :page the page number; :activate the row INDEX of the :ROWS prop;
;;;     :choose a list of pathnames; :cancel none; :close none;
;;;     :resize width height; :focus focused-p; :drop a list of pathnames.
;;; - ALERT: (ui-dispatch run h :button label) queues the handler paired with
;;;   LABEL in its :BUTTONS, as it is (NIL or no such label: dropped).
;;; - Echo: before the message is queued, the reported value is recorded in
;;;   the mirror as the node's current prop value: :change -> :value
;;;   (checkbox: :checked), :toggle -> :open, :select -> :active.
;;; - :close on a WINDOW without :ON-CLOSE, when it is the only WINDOW root:
;;;   the run quits (as :quit) and UI-DISPATCH returns :QUIT.

(defvar *ui* nil
  "The current run: bound on the UI thread while a run works.")

(defclass ui-run ()
  ((program :initarg :program :reader ui-run-program)
   (backend :initarg :backend :reader ui-run-backend)
   (model :initarg :model :initform nil :accessor %run-model)
   (mirror :initform nil :accessor %run-mirror)
   (tree :initform nil :accessor %run-tree)
   (queue :initform nil :accessor %run-queue)
   (lock :initarg :lock :accessor %run-lock)
   (subscriptions :initform nil :accessor %run-subscriptions)
   (ui-thread :initarg :ui-thread :initform nil :accessor %run-ui-thread)
   (state :initform :new :accessor %run-state)
   ;; implementation slots
   (cv :initarg :cv :accessor %run-cv)
   (queue-tail :initform nil :accessor %run-queue-tail)
   (post :initform nil :accessor %run-post)
   (dirty :initform nil :accessor %run-dirty)
   (waiters :initform nil :accessor %run-waiters))
  (:documentation "One run of a program on a backend. Slots other than PROGRAM and
BACKEND are the implementation's to use or replace.
STATE: :new, :running, :done (quit) or :aborted. QUEUE: a FIFO of (:message m)
and (:call thunk), touched only under LOCK. Everything else is touched only on
the UI thread."))

(defun %make-run (program backend)
  (make-instance 'ui-run :program program :backend backend
                         :lock (bt:make-lock "ui-protocol run")
                         :cv (bt:make-condition-variable :name "ui-protocol run")
                         :ui-thread (bt:current-thread)))

(defun %run-live-p (run)
  (eq (%run-state run) :running))

(defun %ensure-list (x)
  (if (listp x) x (list x)))

(defun %ui-thread-p (run)
  (eq (bt:current-thread) (%run-ui-thread run)))

(defun %check-run (run operation)
  (unless (typep run 'ui-run)
    (error 'ui-error :message (format nil "~S needs a run (bind *UI* or pass one), not ~S"
                                      operation run))))

(defun %check-ui-thread (run operation)
  (%check-run run operation)
  (unless (%ui-thread-p run)
    (error 'ui-wrong-thread :operation operation :thread (bt:current-thread)
                            :expected (%run-ui-thread run))))

;;; ---- The queue ----

(defun %enqueue (run item)
  "Any thread: append ITEM to RUN's queue, wake a waiting loop, then BACKEND-WAKE
(outside the lock)."
  (bt:with-lock-held ((%run-lock run))
    (let ((cell (list item)))
      (if (%run-queue run)
          (setf (cdr (%run-queue-tail run)) cell)
          (setf (%run-queue run) cell))
      (setf (%run-queue-tail run) cell))
    (bt:condition-notify (%run-cv run)))
  (backend-wake (ui-run-backend run) run))

(defun %dequeue (run)
  (bt:with-lock-held ((%run-lock run))
    (let ((item (pop (%run-queue run))))
      (unless (%run-queue run) (setf (%run-queue-tail run) nil))
      item)))

(defun %run-wait (run)
  "UI thread, between batches: block until something is queued or the run ended."
  (bt:with-lock-held ((%run-lock run))
    (loop while (and (null (%run-queue run)) (%run-live-p run))
          do (bt:condition-wait (%run-cv run) (%run-lock run)))))

;;; ---- UI-CALL boxes ----

(defstruct (%box (:constructor %make-box ()))
  (lock (bt:make-lock "ui-call box"))
  (cv (bt:make-condition-variable :name "ui-call box"))
  (done nil) (values nil) (condition nil))

(defun %box-finish (box values condition)
  (bt:with-lock-held ((%box-lock box))
    (unless (%box-done box)
      (setf (%box-values box) values (%box-condition box) condition (%box-done box) t)
      (bt:condition-notify (%box-cv box)))))

(defun %box-wait (box)
  (bt:with-lock-held ((%box-lock box))
    (loop until (%box-done box)
          do (bt:condition-wait (%box-cv box) (%box-lock box))))
  (if (%box-condition box)
      (error (%box-condition box))
      (values-list (%box-values box))))

(defun %run-end (run state)
  "End RUN (STATE :done or :aborted): wake the loop and fail every UI-CALL still waiting."
  (let ((waiters (bt:with-lock-held ((%run-lock run))
                   (setf (%run-state run) state)
                   (bt:condition-notify (%run-cv run))
                   (prog1 (%run-waiters run) (setf (%run-waiters run) nil)))))
    (dolist (box waiters)
      (%box-finish box nil (make-condition 'ui-error
                                           :message "the run ended before the UI-CALL ran")))))

;;; ---- Backend calls ----

(defun %backend-op (run gf &rest args)
  "Call the backend GF on RUN's backend -> (values result T). An error is
signalled as UI-BACKEND-ERROR with the restart CONTINUE (skip it: (values NIL
NIL)); ABORT-RUN is the step's."
  (let ((backend (ui-run-backend run)))
    (restart-case
        (handler-bind ((error (lambda (c)
                                (unless (typep c 'ui-error)
                                  (error 'ui-backend-error :backend backend :operation gf
                                                           :cause c)))))
          (values (apply gf backend args) t))
      (continue ()
        :report "Skip this backend operation."
        (values nil nil)))))

(defun %apply-ops (run ops mirror)
  (let ((skipped '()))
    (flet ((skip-p (&rest handles)
             (cl:some (lambda (h) (member h skipped)) handles))
           (node (h) (let ((e (%mirror-node mirror h))) (and e (mnode-node e)))))
      (dolist (op ops)
        (destructuring-bind (kind &rest args) op
          (ecase kind
            (:create
             (destructuring-bind (h class props) args
               (declare (ignore class))
               ;; a create that was skipped: its later ops are skipped too
               (unless (nth-value 1 (%backend-op run 'backend-create h (node h) props))
                 (push h skipped))))
            (:set (destructuring-bind (h prop value) args
                    (unless (skip-p h)
                      (%backend-op run 'backend-set h prop value (node h)))))
            (:insert (destructuring-bind (parent h index) args
                       (unless (skip-p parent h)
                         (%backend-op run 'backend-insert parent h index))))
            (:remove (destructuring-bind (parent h) args
                       (unless (skip-p parent h)
                         (%backend-op run 'backend-remove parent h))))
            (:destroy (destructuring-bind (h) args
                        (unless (skip-p h)
                          (%backend-op run 'backend-destroy h))))))))))

;;; ---- Program calls ----

(defun %call-update (run message)
  (let ((program (ui-run-program run)))
    (handler-bind ((error (lambda (c)
                            (unless (typep c 'ui-update-error)
                              (error 'ui-update-error :program program :ui-message message
                                                      :cause c)))))
      (ui-update program (%run-model run) message))))

(defun %process-message (run message)
  (multiple-value-bind (model command)
      (loop (restart-case (return (%call-update run message))
              (retry-message ()
                :report "Call UI-UPDATE again with the same model and message."
                nil)
              (skip-message ()
                :report "Keep the model and go on with the next message."
                (return (values (%run-model run) nil)))))
    (setf (%run-model run) model)
    ;; outside the wrapper: a bad command is a TYPE-ERROR
    (%execute run command)))

(defun %call-view (run)
  (let ((program (ui-run-program run))
        (model (%run-model run)))
    (handler-bind ((error (lambda (c)
                            (unless (typep c 'ui-view-error)
                              (error 'ui-view-error :program program :model model :cause c)))))
      (ui-view program model))))

;;; ---- Unsupported nodes ----

(defun %ui-class-for (node)
  "The STACK-UI class a plain canvas node stands for (NIL for a ui node)."
  (unless (typep node 'ui-node)
    (let ((symbol (find-symbol (symbol-name (%node-class node)) '#:ui-protocol)))
      (and symbol (not (eq symbol (%node-class node))) (find-class symbol nil) symbol))))

(defun %placeholder (node)
  (let ((label (and (typep node 'ui-node) (getf (node-a11y node) :label))))
    (text (format nil "~(~A~)~@[: ~A~]" (symbol-name (%node-class node)) label))))

(defun %support-filter (run)
  (let* ((backend (ui-run-backend run))
         (raw-html (getf (%backend-op run 'backend-capabilities) :raw-html)))
    (lambda (node)
      (if (if (%raw-node-p node)
              raw-html
              (and (backend-supports-p backend (%node-class node))
                   (let ((ui-class (%ui-class-for node)))
                     (or (null ui-class) (backend-supports-p backend ui-class)))))
          node
          (restart-case (error 'ui-unsupported-node :backend backend :node node)
            (use-placeholder ()
              :report "Show a TEXT with the node's class name instead."
              (%placeholder node))
            (skip-node ()
              :report "Leave the node and its subtree out."
              nil))))))

;;; ---- Commands ----

(defun %bad-command (command)
  (error 'type-error :datum command
                     :expected-type '(or null (eql :quit)
                                      (cons (member :tick :batch :task :effect :focus
                                                    :clipboard-write :clipboard-read)))))

(defun %execute (run command)
  "Run COMMAND on the UI thread (src/commands.lisp header)."
  (cond ((null command))
        ((eq command :quit) (%quit run))
        ((not (and (consp command) (%proper-list-p command))) (%bad-command command))
        (t
         (let ((args (rest command)))
           (case (first command)
             (:batch (dolist (c args)
                       (unless (%run-live-p run) (return))
                       (%execute run c)))
             (:tick (destructuring-bind (seconds &key (message :tick)) args
                      (check-type seconds (real 0))
                      (let ((backend (ui-run-backend run)))
                        (%backend-op run 'backend-schedule seconds
                                     (lambda ()
                                       (ui-send (append (%ensure-list message)
                                                        (list (backend-clock backend)))
                                                run))))))
             (:task (destructuring-bind (function &key message error-message) args
                      (check-type function function)
                      (%start-task run function message error-message)))
             (:effect (destructuring-bind (function) args
                        (setf (%run-post run) (append (%run-post run) (list (list :effect function))))))
             (:focus (destructuring-bind (key-path) args
                       (setf (%run-post run) (append (%run-post run) (list (list :focus key-path))))))
             (:clipboard-write (destructuring-bind (text) args
                                 (%backend-op run 'backend-clipboard-write text)))
             (:clipboard-read (destructuring-bind (handler) args
                                (let ((text (%backend-op run 'backend-clipboard-read)))
                                  (ui-send (append (%ensure-list handler) (list text)) run))))
             (t (%bad-command command)))))))

(defun %deliver-task (run result condition message error-message)
  "UI thread: the result or condition of a :TASK."
  (cond (condition
         (if error-message
             (ui-send (append (%ensure-list error-message) (list condition)) run)
             (error condition)))
        ((null result))
        (message (ui-send (append (%ensure-list message) (list result)) run))
        (t (ui-send result run))))

(defun %start-task (run function message error-message)
  (flet ((work ()
           ;; capture and transfer: the condition is handed to the UI thread
           (multiple-value-bind (result condition)
               (handler-case (values (funcall function) nil)
                 (error (c) (values nil c)))
             (ui-call (lambda () (%deliver-task run result condition message error-message))
                      :run run))))
    (let ((eb event-protocol:*event-backend*)
          (el event-protocol:*event-loop*))
      (if (and eb el)
          (event-protocol:submit eb el #'work)
          (bt:make-thread #'work :name "ui-protocol task")))))

;;; ---- Post-commit commands and subscriptions ----

(defun %run-posts (run)
  (let ((posts (%run-post run)))
    (setf (%run-post run) nil)
    (dolist (post posts)
      (ecase (first post)
        (:effect (let ((result (funcall (second post))))
                   (when result (ui-send result run))))
        (:focus (let ((handle (ui-handle run (second post))))
                  (when handle (%backend-op run 'backend-focus handle))))))))

(defun %check-subscription (subscription)
  (unless (and (consp subscription) (%proper-list-p subscription)
               (member (first subscription) '(:every :app-event :shortcut)))
    (error 'type-error :datum subscription
                       :expected-type '(cons (member :every :app-event :shortcut))))
  subscription)

(defun %start-subscription (run subscription)
  "-> the subscription's state: for EVERY a cell (token stopped-p)."
  (if (eq (first subscription) :every)
      (destructuring-bind (seconds message) (rest subscription)
        (let ((cell (list nil nil))
              (backend (ui-run-backend run)))
          (labels ((arm ()
                     (setf (first cell) (%backend-op run 'backend-schedule seconds #'fire)))
                   (fire ()
                     (unless (second cell)
                       (arm)
                       (ui-send (append (%ensure-list message) (list (backend-clock backend)))
                                run))))
            (arm)
            cell)))
      (progn (%backend-op run 'backend-subscribe subscription)
             nil)))

(defun %stop-subscription (run subscription state)
  (if (eq (first subscription) :every)
      (progn (setf (second state) t)
             (when (first state)
               (%backend-op run 'backend-cancel-scheduled (first state))))
      (%backend-op run 'backend-unsubscribe subscription)))

(defun %update-subscriptions (run)
  (let* ((wanted (remove-duplicates
                  (mapcar #'%check-subscription
                          (ui-subscriptions (ui-run-program run) (%run-model run)))
                  :test #'equal :from-end t))
         (active (%run-subscriptions run)))
    (dolist (entry active)
      (unless (member (car entry) wanted :test #'equal)
        (%stop-subscription run (car entry) (cdr entry))))
    (setf (%run-subscriptions run)
          (loop for s in wanted
                for entry = (assoc s active :test #'equal)
                collect (or entry (cons s (%start-subscription run s)))))))

(defun %stop-subscriptions (run)
  (let ((active (%run-subscriptions run)))
    (setf (%run-subscriptions run) nil)
    (dolist (entry active)
      (%stop-subscription run (car entry) (cdr entry)))))

;;; ---- Render, quit, step, start ----

(defun %render (run)
  "One view, reconcile, the ops, commit, post-commit commands, subscriptions."
  (let ((tree (loop (restart-case (return (%call-view run))
                      (retry-view ()
                        :report "Call UI-VIEW again."
                        nil)
                      (use-previous-view ()
                        :report "Keep the previous tree (no ops for this batch)."
                        (return '%previous))))))
    (unless (eq tree '%previous)
      (multiple-value-bind (ops mirror)
          (%reconcile (%run-mirror run) tree (%support-filter run))
        (setf (%run-mirror run) mirror
              (%run-tree run) tree)
        (%apply-ops run ops mirror)
        (%backend-op run 'backend-commit)))
    (setf (%run-dirty run) nil)
    (%run-posts run)
    (%update-subscriptions run)))

(defun %quit (run)
  "End RUN as :QUIT does: remove and destroy the roots, commit, BACKEND-QUIT."
  (when (%run-live-p run)
    (let ((mirror (%run-mirror run)))
      (when mirror
        (dolist (root (mirror-roots mirror))
          (%backend-op run 'backend-remove 0 (mnode-handle root))
          (%backend-op run 'backend-destroy (mnode-handle root)))
        (setf (%run-mirror run) (%empty-mirror (mirror-next mirror))))
      (%backend-op run 'backend-commit)
      (%stop-subscriptions run)
      (setf (%run-post run) nil)
      (%run-end run :done)
      (%backend-op run 'backend-quit))))

(defun %abort (run)
  "End RUN as ABORT-RUN does: mark it :aborted, then BACKEND-QUIT (once, if it was
running) so a toolkit loop exits."
  (let ((live (%run-live-p run)))
    (%run-end run :aborted)
    (when live
      (%backend-op run 'backend-quit))))

(defmacro %with-run ((run) &body body)
  "BODY with *UI* and *UI-BACKEND* bound and the ABORT-RUN restart."
  (let ((r (gensym "RUN")))
    `(let* ((,r ,run)
            (*ui* ,r)
            (*ui-backend* (ui-run-backend ,r)))
       (restart-case (progn ,@body)
         (abort-run ()
           :report "End the run."
           (%abort ,r))))))

(defun %run-start (run)
  "BACKEND-START, UI-INIT and its command, the first mount."
  (%with-run (run)
    (backend-start (ui-run-backend run) run)
    (setf (%run-state run) :running)
    (multiple-value-bind (model command) (ui-init (ui-run-program run))
      (setf (%run-model run) model)
      (%execute run command))
    (when (%run-live-p run)
      (%render run)))
  run)

(defun %run-step (run &optional (operation 'ui-step))
  "One batch on the UI thread -> the number of messages processed."
  (%check-ui-thread run operation)
  (let ((count 0))
    (%with-run (run)
      (loop
        (unless (%run-live-p run) (return))
        (let ((item (%dequeue run)))
          (unless item (return))
          (ecase (first item)
            (:call (funcall (second item)))
            (:message (incf count)
             (setf (%run-dirty run) t)
             (%process-message run (second item))))))
      (when (and (%run-dirty run) (%run-live-p run))
        (%render run)))
    count))

;;; ---- The run API ----

(defun %run-ui (program backend)
  "The run itself, on the calling thread (the UI thread)."
  (let ((run (%make-run program backend)))
    (unwind-protect
        (progn
          (%run-start run)
          (when (%run-live-p run)
            (backend-run-loop backend run))
          (if (eq (%run-state run) :aborted) nil (%run-model run)))
      (backend-stop backend))))

(defun run-ui (program &key backend on-main-thread)
  (let ((backend (or backend *ui-backend*
                     (restart-case (error 'ui-no-backend)
                       (use-value (other)
                         :report "Use another backend."
                         :interactive (lambda ()
                                        (format *query-io* "Backend (evaluated): ")
                                        (force-output *query-io*)
                                        (list (eval (read *query-io*))))
                         other)))))
    (flet ((here () (%run-ui program backend))
           (on-main () (%call-on-main-thread (lambda () (%run-ui program backend)))))
      (cond ((ui-main-thread-p) (here))
            (on-main-thread (on-main))
            ((backend-requires-main-thread-p backend)
             (restart-case (error 'ui-not-main-thread :operation 'run-ui
                                                      :thread (bt:current-thread)
                                                      :expected (%main-thread))
               (run-on-main-thread ()
                 :report "Hand the run to thread 0 (trivial-main-thread) and wait for its model."
                 (on-main))))
            (t (here))))))

(defun ui-send (message &optional (run *ui*))
  (%check-run run 'ui-send)
  (%enqueue run (list :message message))
  nil)

(defun ui-call (function &key (run *ui*) wait)
  (%check-run run 'ui-call)
  (cond ((%ui-thread-p run) (funcall function))
        ((not wait)
         (when (%run-live-p run)
           (backend-call (ui-run-backend run) function))
         nil)
        (t
         (let ((box (%make-box)))
           (unless (bt:with-lock-held ((%run-lock run))
                     (when (%run-live-p run)
                       (push box (%run-waiters run))
                       t))
             (error 'ui-error :message "UI-CALL :WAIT T after the run ended"))
           (backend-call (ui-run-backend run)
                         (lambda ()
                           (bt:with-lock-held ((%run-lock run))
                             (setf (%run-waiters run) (remove box (%run-waiters run))))
                           ;; capture and transfer: the caller signals it again
                           (multiple-value-bind (values condition)
                               (handler-case (values (multiple-value-list (funcall function)) nil)
                                 (error (c) (values nil c)))
                             (%box-finish box values condition))))
           (%box-wait box)))))

(defun ui-stop (&optional (run *ui*))
  (%check-run run 'ui-stop)
  (ui-call (lambda () (%quit run)) :run run)
  nil)

(defun ui-model (&optional (run *ui*))
  (%check-run run 'ui-model)
  (if (or (%ui-thread-p run) (%run-live-p run))
      (ui-call (lambda () (%run-model run)) :run run :wait t)
      (%run-model run)))

(defun ui-handle (run key-path)
  (%check-ui-thread run 'ui-handle)
  (let ((e (%mirror-lookup (%run-mirror run) key-path)))
    (and e (mnode-handle e))))

(defun %only-window-root-p (mirror mnode)
  (let ((windows (remove-if-not (lambda (r) (typep (mnode-node r) 'window))
                                (mirror-roots mirror))))
    (and (= 1 (length windows)) (eq (first windows) mnode))))

(defun %echo-prop (node event)
  (case event
    (:change (if (typep node 'canvas:checkbox) :checked :value))
    (:toggle :open)
    (:select :active)))

(defun %dispatch-app (run event payload)
  (let ((sent nil))
    (dolist (entry (%run-subscriptions run) sent)
      (destructuring-bind (kind &rest args) (car entry)
        (cond ((and (eq event :shortcut) (eq kind :shortcut)
                    (equal (first args) (first payload)))
               (setf sent (second args))
               (ui-send sent run))
              ((and (eq kind :app-event) (not (eq event :shortcut)) (eq (first args) event))
               (setf sent (append (%ensure-list (second args)) payload))
               (ui-send sent run)))))))

(defun ui-dispatch (run handle event &rest payload)
  (%check-ui-thread run 'ui-dispatch)
  (if (eql handle 0)
      (%dispatch-app run event payload)
      (let* ((mirror (%run-mirror run))
             (e (%mirror-node mirror handle)))
        (when e
          (let ((node (mnode-node e)))
            (cond ((null (%current-prop mirror e :enabled)) nil)
                  ((and (eq event :button) (typep node 'alert))
                   (let ((handler (cdr (assoc (first payload) (alert-buttons node) :test #'equal))))
                     (when handler
                       (ui-send handler run)
                       handler)))
                  ((and (eq event :close) (typep node 'window)
                        (null (node-handler node :close))
                        (%only-window-root-p mirror e))
                   (%quit run)
                   :quit)
                  (t
                   (let ((handler (node-handler node event)))
                     (when handler
                       (let ((prop (%echo-prop node event)))
                         (when (and prop payload)
                           (setf (%run-mirror run)
                                 (%mirror-echo mirror handle prop (first payload)))))
                       (let ((message (if payload (append (%ensure-list handler) payload) handler)))
                         (ui-send message run)
                         message))))))))))
