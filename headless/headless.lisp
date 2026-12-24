(in-package #:stack-ui-headless)

;;; ui-protocol/headless (brief: "Testing / U0: headless").
;;;
;;; GIVEN: the HEADLESS-BACKEND class, its initargs and readers. Implemented: its
;;; backend methods and every function.
;;;
;;; HEADLESS-BACKEND is a UI-BACKEND that applies ops to a Lisp tree of its
;;; own ("native state") and logs them, on the caller's thread, with a
;;; virtual clock that starts at 0. No display, same results on every OS.
;;; Initargs:
;;;   :refuse        class names BACKEND-SUPPORTS-P answers NIL for (all others T)
;;;   :fail-ops      op keywords among :create :set :insert :remove :destroy
;;;                  whose BACKEND-* method signals a SIMPLE-ERROR (and applies
;;;                  and logs nothing)
;;;   :capabilities  the BACKEND-CAPABILITIES plist; default
;;;                  (:tray t :multiple-windows t :native-alert t) (no :raw-html)
;;; Readers: HEADLESS-CLIPBOARD (setf-able; what BACKEND-CLIPBOARD-READ returns
;;; and BACKEND-CLIPBOARD-WRITE stores), HEADLESS-FOCUS (the handle of the last
;;; BACKEND-FOCUS, or NIL), HEADLESS-SUBSCRIPTIONS (the subscriptions currently
;;; subscribed through BACKEND-SUBSCRIBE, in subscription order),
;;; HEADLESS-STOP-COUNT (BACKEND-STOP calls).
;;; BACKEND-SCHEDULE runs on the virtual clock; BACKEND-CALL queues the thunk
;;; for the next batch; BACKEND-UI-THREAD-P is true on the run's UI thread;
;;; BACKEND-REQUIRES-MAIN-THREAD-P is NIL. BACKEND-RUN-LOOP (under RUN-UI)
;;; processes batches until the run ends, and between batches waits (without
;;; spinning) for UI-CALL / UI-SEND from other threads; the clock never moves
;;; by itself.
;;;
;;; Agent access: BACKEND-PERFORM puts the reported value into the native
;;; state as UI-FIRE does, then calls the next method (:FOCUS is recorded as
;;; HEADLESS-FOCUS through BACKEND-FOCUS). BACKEND-WAIT moves the virtual
;;; clock: nothing passes while something is queued; else the next scheduled
;;; thunk due within SECONDS runs with the clock at its due time; else the
;;; clock advances by SECONDS. No :CAPTURE capability.
;;;
;;; (make-headless-ui program &key backend name agent-access) -> a UI-RUN
;;;   whose UI thread is the calling thread. NAME and AGENT-ACCESS as for
;;;   STACK-UI:MAKE-UI-RUN. BACKEND defaults to a fresh HEADLESS-BACKEND. Runs
;;;   BACKEND-START, UI-INIT and its command, and the first mount (view,
;;;   reconcile, ops, commit, post-commit commands, subscriptions). It does
;;;   not process the queue: messages queued so far wait for UI-STEP.
;;; (ui-step run) -> the number of messages processed. One batch (run.lisp);
;;;   0 when the queue held no message: then no view and no ops.
;;; (ui-fire run key-path event &rest payload) -> what UI-DISPATCH returns.
;;;   KEY-PATH NIL is the app (handle 0); a path with no mounted node signals
;;;   UI-ERROR. Like a native control, the native state takes the reported
;;;   value first (:change -> :value, checkbox :checked; :toggle -> :open;
;;;   :select -> :active), then UI-DISPATCH runs. With no PAYLOAD, :submit
;;;   computes it: on a FORM the field plist of its input descendants in tree
;;;   order, (intern (string-upcase name) :keyword) -> the current :value
;;;   ("" for NIL); a checkbox only when checked, with its :value; on a
;;;   TEXT-INPUT or TEXTAREA its current :value. "Current" is the native state.
;;;   Does not process the queue (UI-STEP does).
;;; (ui-ops run &key clear) -> a fresh list of the ops applied since the run
;;;   started or the last :CLEAR T (which empties the log after reading),
;;;   in the reconciler's format.
;;; (ui-snapshot run) -> the native state: a list of root snapshots
;;;   (class key props children), KEY the effective key, PROPS the props as
;;;   applied (echoed values included), CHILDREN snapshots in order.
;;; (ui-advance run seconds): moves the clock forward by SECONDS. Each
;;;   scheduled thunk due by then runs in due-time order (ties: scheduling
;;;   order) with the clock set to its due time, and a UI-STEP follows each
;;;   one; the clock ends at the old time + SECONDS.
;;; (ui-quit-p run) -> true once the run has quit (:quit, UI-STOP, the last
;;;   window closed).
;;; UI-STEP, UI-FIRE, UI-ADVANCE and UI-SNAPSHOT are UI-thread operations:
;;; called from another thread they signal STACK-UI:UI-WRONG-THREAD.

(defclass headless-backend (stack-ui:ui-backend)
  ((refuse :initarg :refuse :initform nil)
   (fail-ops :initarg :fail-ops :initform nil)
   (capabilities :initarg :capabilities
                 :initform (list :tray t :multiple-windows t :native-alert t))
   (clipboard :initarg :clipboard :initform nil :accessor headless-clipboard)
   (focus :initform nil :accessor headless-focus)
   (subscriptions :initform nil :accessor headless-subscriptions)
   (stop-count :initform 0 :accessor headless-stop-count)
   ;; implementation slots
   (run :initform nil :accessor %backend-run)
   (native :initform (%fresh-native) :accessor %native)
   (log :initform nil :accessor %log)
   (clock :initform 0 :accessor %clock)
   (timers :initform nil :accessor %timers)
   (seq :initform 0 :accessor %seq))
  (:documentation "A backend that records ops on a Lisp tree, with a virtual clock.
NATIVE: handle -> (class props children-handles), 0 the app. TIMERS: (due seq
token thunk) entries."))

(defun %fresh-native ()
  (let ((table (make-hash-table)))
    (setf (gethash 0 table) (list :app nil '()))
    table))

;;; ---- ops ----

(defun %refuse-op (backend op)
  (when (member op (slot-value backend 'fail-ops))
    (error "headless: the ~(~A~) op is configured to fail" op)))

(defun %log-op (backend &rest op)
  (push (copy-tree op) (%log backend)))

(defmethod stack-ui:backend-create ((b headless-backend) handle node props)
  (%refuse-op b :create)
  (let ((class (class-name (class-of node))))
    (setf (gethash handle (%native b)) (list class (copy-alist props) '()))
    (%log-op b :create handle class props)))

(defmethod stack-ui:backend-set ((b headless-backend) handle prop value node)
  (declare (ignore node))
  (%refuse-op b :set)
  (let* ((entry (gethash handle (%native b)))
         (cell (assoc prop (second entry))))
    (if cell
        (setf (cdr cell) value)
        (setf (second entry) (append (second entry) (list (cons prop value)))))
    (%log-op b :set handle prop value)))

(defmethod stack-ui:backend-insert ((b headless-backend) parent handle index)
  (%refuse-op b :insert)
  (let ((entry (gethash parent (%native b))))
    (setf (third entry) (append (subseq (third entry) 0 (min index (length (third entry))))
                                (list handle)
                                (nthcdr index (third entry))))
    (%log-op b :insert parent handle index)))

(defmethod stack-ui:backend-remove ((b headless-backend) parent handle)
  (%refuse-op b :remove)
  (let ((entry (gethash parent (%native b))))
    (setf (third entry) (remove handle (third entry)))
    (%log-op b :remove parent handle)))

(defmethod stack-ui:backend-destroy ((b headless-backend) handle)
  (%refuse-op b :destroy)
  (let ((native (%native b)))
    (labels ((forget (h)
               (let ((entry (gethash h native)))
                 (when entry
                   (remhash h native)
                   (mapc #'forget (third entry))))))
      (forget handle))
    (%log-op b :destroy handle)))

(defmethod stack-ui:backend-commit ((b headless-backend))
  nil)

;;; ---- lifecycle, threads, capabilities ----

(defmethod stack-ui:backend-start ((b headless-backend) run)
  (setf (%backend-run b) run))

(defmethod stack-ui:backend-run-loop ((b headless-backend) run)
  ;; Batches until the run ends; between them, wait on the run's queue for
  ;; UI-CALL / UI-SEND from other threads (no spinning).
  (loop while (stack-ui:ui-run-live-p run)
        do (stack-ui:ui-run-step run 'stack-ui:backend-run-loop)
           (stack-ui:ui-run-wait run)))

(defmethod stack-ui:backend-quit ((b headless-backend))
  nil)

(defmethod stack-ui:backend-stop ((b headless-backend))
  (incf (headless-stop-count b)))

(defmethod stack-ui:backend-call ((b headless-backend) thunk)
  (stack-ui:ui-run-enqueue-call (%backend-run b) thunk)
  nil)

(defmethod stack-ui:backend-ui-thread-p ((b headless-backend))
  (let ((run (%backend-run b)))
    (and run (eq (bt:current-thread) (stack-ui:ui-run-ui-thread run)))))

(defmethod stack-ui:backend-requires-main-thread-p ((b headless-backend))
  nil)

(defmethod stack-ui:backend-supports-p ((b headless-backend) class)
  (not (member class (slot-value b 'refuse))))

(defmethod stack-ui:backend-capabilities ((b headless-backend))
  (copy-list (slot-value b 'capabilities)))

;;; ---- services ----

(defmethod stack-ui:backend-schedule ((b headless-backend) seconds thunk)
  (let ((token (incf (%seq b))))
    (push (list (+ (%clock b) seconds) token token thunk) (%timers b))
    token))

(defmethod stack-ui:backend-cancel-scheduled ((b headless-backend) token)
  (setf (%timers b) (remove token (%timers b) :key #'third))
  nil)

(defmethod stack-ui:backend-subscribe ((b headless-backend) subscription)
  (setf (headless-subscriptions b) (append (headless-subscriptions b) (list subscription))))

(defmethod stack-ui:backend-unsubscribe ((b headless-backend) subscription)
  (setf (headless-subscriptions b) (remove subscription (headless-subscriptions b) :test #'equal)))

(defmethod stack-ui:backend-clipboard-read ((b headless-backend))
  (headless-clipboard b))

(defmethod stack-ui:backend-clipboard-write ((b headless-backend) text)
  (setf (headless-clipboard b) text))

(defmethod stack-ui:backend-focus ((b headless-backend) handle)
  (setf (headless-focus b) handle))

(defmethod stack-ui:backend-clock ((b headless-backend))
  (%clock b))

;;; ---- the test driver ----

(defun %backend-of (run)
  (let ((b (stack-ui:ui-run-backend run)))
    (unless (typep b 'headless-backend)
      (error 'stack-ui:ui-error :message (format nil "~S is not a headless run" run)))
    b))

(defun make-headless-ui (program &key backend name (agent-access :read))
  (let ((run (stack-ui:make-ui-run program (or backend (make-instance 'headless-backend))
                                   :name name :agent-access agent-access)))
    (stack-ui:ui-run-start run)
    run))

(defun ui-step (run)
  (stack-ui:ui-run-step run 'ui-step))

(defun %input-class-p (class)
  (and (find-class class nil) (subtypep class 'canvas:input-component)))

(defun %checkbox-class-p (class)
  (and (find-class class nil) (subtypep class 'canvas:checkbox)))

(defun %prop (entry prop)
  (cdr (assoc prop (second entry))))

(defun %form-fields (native handle)
  "The field plist of the input descendants of HANDLE, in tree order."
  (let ((fields '()))
    (labels ((walk (h)
               (dolist (child (third (gethash h native)))
                 (let* ((entry (gethash child native))
                        (class (first entry)))
                   (when (and entry (%input-class-p class))
                     (let ((key (intern (string-upcase (%prop entry :name)) :keyword)))
                       (if (%checkbox-class-p class)
                           (when (%prop entry :checked)
                             (push key fields)
                             (push (or (%prop entry :value) "") fields))
                           (progn (push key fields)
                                  (push (or (%prop entry :value) "") fields)))))
                   (when entry (walk child))))))
      (walk handle))
    (nreverse fields)))

(defun %take-value (b handle event payload)
  "Like a native control: HANDLE's native state takes the value EVENT reports
(:change -> :value, checkbox :checked; :toggle -> :open; :select -> :active)."
  (let ((entry (gethash handle (%native b))))
    (when (and entry payload)
      (let* ((prop (case event
                     (:change (if (%checkbox-class-p (first entry)) :checked :value))
                     (:toggle :open)
                     (:select :active)))
             (cell (and prop (assoc prop (second entry)))))
        (when cell (setf (cdr cell) (first payload)))))))

(defun ui-fire (run key-path event &rest payload)
  (stack-ui:check-ui-thread run 'ui-fire)
  (let* ((b (%backend-of run))
         (handle (if key-path
                     (or (stack-ui:ui-handle run key-path)
                         (error 'stack-ui:ui-error
                                :message (format nil "no node is mounted at ~S" key-path)))
                     0)))
    (unless (eql handle 0)
      (let* ((native (%native b))
             (entry (gethash handle native))
             (class (first entry)))
        ;; like a native control: the native state takes the value first
        (%take-value b handle event payload)
        (when (and entry (null payload) (eq event :submit))
          (cond ((and (find-class class nil) (subtypep class 'canvas:form))
                 (setf payload (list (%form-fields native handle))))
                ((and (find-class class nil)
                      (or (subtypep class 'canvas:text-input) (subtypep class 'canvas:textarea)))
                 (setf payload (list (or (%prop entry :value) ""))))))))
    (apply #'stack-ui:ui-dispatch run handle event payload)))

(defun ui-ops (run &key clear)
  (let* ((b (%backend-of run))
         (ops (reverse (copy-tree (%log b)))))
    (when clear (setf (%log b) nil))
    ops))

(defun ui-snapshot (run)
  (stack-ui:check-ui-thread run 'ui-snapshot)
  (let* ((b (%backend-of run))
         (native (%native b)))
    (labels ((snap (h)
               (let ((entry (gethash h native)))
                 (list (first entry) (stack-ui:ui-handle-key run h)
                       (copy-alist (second entry))
                       (mapcar #'snap (third entry))))))
      (mapcar #'snap (third (gethash 0 native))))))

(defun %next-timer (b target)
  "The earliest timer due by TARGET (ties: scheduling order), removed, or NIL."
  (let ((best nil))
    (dolist (timer (%timers b))
      (when (and (<= (first timer) target)
                 (or (null best)
                     (< (first timer) (first best))
                     (and (= (first timer) (first best)) (< (second timer) (second best)))))
        (setf best timer)))
    (when best
      (setf (%timers b) (remove best (%timers b) :test #'eq)))
    best))

(defun ui-advance (run seconds)
  (stack-ui:check-ui-thread run 'ui-advance)
  (check-type seconds (real 0))
  (let* ((b (%backend-of run))
         (target (+ (%clock b) seconds)))
    (loop for timer = (%next-timer b target)
          while timer
          do (setf (%clock b) (first timer))
             (funcall (fourth timer))
             (stack-ui:ui-run-step run 'ui-advance))
    (setf (%clock b) target)
    nil))

;;; ---- agent access (ui-protocol src/agent.lisp) ----

(defmethod stack-ui:backend-perform ((b headless-backend) handle action payload)
  ;; An agent action drives the same path as the matching UI-FIRE: the native
  ;; state takes the value, then the default method dispatches (:FOCUS: it
  ;; calls BACKEND-FOCUS, which records HEADLESS-FOCUS).
  (%take-value b handle action payload)
  (call-next-method))

(defmethod stack-ui:backend-wait ((b headless-backend) run seconds)
  ;; Virtual time: nothing passes while something is queued; else the next
  ;; timer due within SECONDS runs (clock at its due time); else the clock
  ;; moves by SECONDS.
  (cond ((stack-ui:ui-run-wait run 0) t)
        (t (let ((timer (%next-timer b (+ (%clock b) seconds))))
             (cond (timer
                    (setf (%clock b) (first timer))
                    (funcall (fourth timer))
                    t)
                   (t (incf (%clock b) seconds)
                      nil))))))

(defun ui-quit-p (run)
  (eq (stack-ui:ui-run-state run) :done))
