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

;;; Slice UL (0.6.0): MAKE-HEADLESS-UI passes :RESTORATION, :VIEW-RULES and
;;; :CHOOSE-RULES to MAKE-UI-RUN. (ui-fire run path :range offset count) is a
;;; view's range request. (headless-view-note view key-path state) reports
;;; one restoration entry for the view; (headless-view-restoration view) is
;;; the record the run last handed to the view's id; MAKE-HEADLESS-VIEW with
;;; the :ID of a live view is a reload.
;;; Applying ops costs time linear in the ops of a commit (the backend's tree
;;; and a view's): a child list is changed in place, never copied. An insert
;;; at the end or the front is constant; a run of inserts at rising indices
;;; and a run of removals in sibling order are one walk (%INSERT-CHILD,
;;; %REMOVE-CHILD); an insert or a removal that is neither walks the
;;; siblings in front of it once. The order every reader sees is the same.

;;; Slice UD (0.4.0): MAKE-HEADLESS-UI also takes :COMMIT-HISTORY,
;;; :AWAY-TIMEOUT, :OFFLINE-RULES and :EVENT-RULES, as STACK-UI:MAKE-UI-RUN
;;; does. UI-ADVANCE moves the clock past an away timeout (the detach runs as
;;; any scheduled thunk, and a UI-STEP follows it).
;;;
;;; Scripted views. A HEADLESS-VIEW is a view of a headless run played by the
;;; test: it keeps its own tree from the frames it is sent, an outbox, and
;;; the results it got. It uses only what ui-protocol exports, on the UI
;;; thread and the virtual clock.
;;; (make-headless-view run &key id class) -> view. Attaches
;;;   (UI-ATTACH-VIEW) and takes the whole tree as its first frame.
;;; (headless-view-id view) (headless-view-class view)
;;; (headless-view-link view) -> the link as the view knows it; :DETACHED
;;;   after a timeout too (BACKEND-VIEW-LINK tells it).
;;; (headless-view-commit view) -> the commit the view has.
;;; (headless-view-snapshot view) -> the view's own tree, in UI-SNAPSHOT's
;;;   shape. A node keeps the key it had when the view was told of it.
;;; (headless-view-frames view &key clear) -> the frames received, in order,
;;;   (kind ops commit) each: :tree on attach; while connected one :ops frame
;;;   per commit of the run (taken in BACKEND-COMMIT through UI-RESYNC; a
;;;   run that keeps no commits answers :tree there); one frame on each
;;;   return, also when it has no ops. An away view is sent nothing.
;;; (headless-view-fire view key-path event &rest payload): an event on a node
;;;   of the view's own tree (no such node, or a closed view: UI-ERROR). Its
;;;   tree takes the reported value, as UI-FIRE's native state does (not for
;;;   a blocked event). Connected: delivered at once (UI-DELIVER) with the
;;;   next id and the view's commit; returns the run's result. Away: the
;;;   run's offline rule (UI-OFFLINE-RULE, asked with the class and key path
;;;   of the view's own node) decides: :queue puts the event in the outbox
;;;   and returns (:id N :status :queued); :drop returns (:status :dropped);
;;;   :block returns (:status :blocked); the last two take no id. It never
;;;   runs the batch, and it computes no :submit payload.
;;; (headless-view-outbox view) -> the queued events, in order.
;;; (headless-view-drop view): the link drops (UI-VIEW-AWAY).
;;; (headless-view-return view) -> the results of the outbox. The link is
;;;   back (UI-VIEW-BACK); the view says which commit it has and takes the
;;;   frame (UI-RESYNC); then it sends its outbox in order and empties it. A
;;;   view the run gave up on meanwhile stays :DETACHED, takes no frame, and
;;;   its outbox comes back refused, :detached.
;;; (headless-view-resend view id) -> the result: sends the event with that
;;;   id again, as it was sent (an id it never sent: UI-ERROR).
;;; (headless-view-results view &key clear) -> the results of the events sent,
;;;   in order, once each (a resend adds none).
;;; (headless-view-close view): closed on purpose (UI-DETACH-VIEW).

;;; 0.21.0 (ui-protocol#17): (start-headless-ui program &rest options) -> the run, on a thread
;;; of its own that waits for work until the run ends. Its clock is the real one: timers and
;;; UI-WAIT-FOR's deadline pass by themselves. A run of MAKE-HEADLESS-UI belongs to the thread
;;; that made it, its clock moves only when told to, and another thread may adopt it when
;;; that thread has ended.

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
   (seq :initform 0 :accessor %seq)
   (views :initform nil :accessor %views)
   (restorations :initform (make-hash-table :test 'equal) :reader %restorations)
   (selections :initform (make-hash-table) :reader %selections)
   (on-loop :initform nil :accessor %on-loop))
  (:documentation "A backend that records ops on a Lisp tree, with a virtual clock.
NATIVE: handle -> (class props children-handles NIL kids), 0 the app (%ENTRY).
TIMERS: (due seq token thunk) entries. VIEWS: the scripted views
(HEADLESS-VIEW) of its run that were not given up on, in the order made.
RESTORATIONS: view designator -> the restoration record the run last handed
to it (slice UL)."))

(defstruct (%kids (:constructor %make-kids ()))
  "What an entry keeps beside its child list so that an op does not walk or
copy it. COUNT: its length; TAIL: its last cons; CELL: the cons at index AT
where the last insert or remove ended (NIL: no such note)."
  (count 0 :type fixnum)
  (tail nil :type list)
  (at 0 :type fixnum)
  (cell nil :type list))

(defun %entry (class props &optional key)
  "A fresh entry of a tree table: (class props children key kids)."
  (list class props '() key (%make-kids)))

(defun %native-props (class props)
  "A fresh copy of PROPS as a view first shows a node of CLASS (slice UN): a
view-owned prop starts with the value of its :INITIAL-P. A table gives no
:SELECTED at its default: it is added then (#58)."
  (let ((props (copy-alist props)))
    (loop for (nil prop initial-key) in (stack-ui:ui-reported-props class)
          for initial = (and initial-key (assoc initial-key props))
          for cell = (and initial (assoc prop props))
          do (cond (cell (setf (cdr cell) (cdr initial)))
                   ((and initial (eq prop :selected))
                    (setf props (append props (list (cons prop (cdr initial))))))))
    props))

(defun %insert-child (entry handle index)
  "HANDLE becomes the child at INDEX of ENTRY (at the end when INDEX is the
length or more). The list is changed in place: at the end and at the front
in constant time; elsewhere by a walk from the place of the op before, when
that is in front of INDEX (a run of inserts at rising indices is one walk),
else from the head."
  (let* ((kids (fifth entry))
         (count (%kids-count kids))
         (new (list handle)))
    (cond ((>= index count)
           (if (%kids-tail kids)
               (setf (cdr (%kids-tail kids)) new)
               (setf (third entry) new))
           (setf (%kids-tail kids) new))
          ((<= index 0)
           (setf (cdr new) (third entry)
                 (third entry) new
                 (%kids-at kids) 0
                 (%kids-cell kids) new))
          (t
           (let* ((cell (%kids-cell kids))
                  (at (%kids-at kids))
                  (before (if (and cell (< at index))
                              (nthcdr (- index 1 at) cell)
                              (nthcdr (1- index) (third entry)))))
             (setf (cdr new) (cdr before)
                   (cdr before) new
                   (%kids-at kids) index
                   (%kids-cell kids) new))))
    (setf (%kids-count kids) (1+ count))
    handle))

(defun %remove-child (entry handle)
  "HANDLE is no child of ENTRY any more (nothing when it was none). In place:
the child after the place of the op before is found at once (a run of
removals in sibling order), any other by one walk that stops at it."
  (let* ((kids (fifth entry))
         (cell (%kids-cell kids)))
    (flet ((unlink (before at)
             ;; BEFORE: the cons in front of HANDLE's, at index AT; NIL: the head
             (let ((gone (if before (cdr before) (third entry))))
               (if before
                   (setf (cdr before) (cdr gone))
                   (setf (third entry) (cdr gone)))
               (when (eq gone (%kids-tail kids))
                 (setf (%kids-tail kids) before))
               (setf (%kids-cell kids) before
                     (%kids-at kids) (if before at 0))
               (decf (%kids-count kids)))))
      (if (and cell (cdr cell) (eql handle (cadr cell)))
          (unlink cell (%kids-at kids))
          (loop for before = nil then here
                for here on (third entry)
                for at of-type fixnum from -1
                when (eql handle (car here))
                  do (return (unlink before at)))))
    handle))

(defun %fresh-native ()
  (let ((table (make-hash-table)))
    (setf (gethash 0 table) (%entry :app nil))
    table))

;;; ---- ops ----

(defun %refuse-op (backend op)
  (when (member op (slot-value backend 'fail-ops))
    (error "headless: the ~(~A~) op is configured to fail" op)))

(defun %log-op (backend &rest op)
  (push (copy-tree op) (%log backend)))

(defun %check-drawing (node draw-list)
  "As a backend that draws: a DRAWING-VIEW's DRAW-LIST that is none is an error of the op."
  (when (typep node 'stack-ui:drawing-view)
    (stack-canvas:validate-draw-list draw-list)))

(defmethod stack-ui:backend-create ((b headless-backend) handle node props)
  (%refuse-op b :create)
  (%check-drawing node (cdr (assoc :draw-list props)))
  (let ((class (class-name (class-of node))))
    (setf (gethash handle (%native b)) (%entry class (%native-props class props)))
    (%log-op b :create handle class props)))

(defmethod stack-ui:backend-set ((b headless-backend) handle prop value node)
  (%refuse-op b :set)
  (when (eq prop :draw-list)
    (%check-drawing node value))
  (let* ((entry (gethash handle (%native b)))
         (cell (assoc prop (second entry))))
    (if cell
        (setf (cdr cell) value)
        (setf (second entry) (append (second entry) (list (cons prop value)))))
    (%log-op b :set handle prop value)))

(defmethod stack-ui:backend-insert ((b headless-backend) parent handle index)
  (%refuse-op b :insert)
  (%insert-child (gethash parent (%native b)) handle index)
  (%log-op b :insert parent handle index))

(defmethod stack-ui:backend-remove ((b headless-backend) parent handle)
  (%refuse-op b :remove)
  (%remove-child (gethash parent (%native b)) handle)
  (%log-op b :remove parent handle))

(defmethod stack-ui:backend-destroy ((b headless-backend) handle)
  (%refuse-op b :destroy)
  (let ((native (%native b)))
    (labels ((forget (h)
               (let ((entry (gethash h native)))
                 (when entry
                   (remhash h native)
                   (mapc #'forget (third entry))
                   (remhash h (%selections b))))))
      (forget handle))
    (%log-op b :destroy handle)))

(defmethod stack-ui:backend-commit ((b headless-backend))
  ;; The run's commit number is already the new one: each connected view
  ;; takes the commit as a frame, asking as a real view would (UI-RESYNC).
  ;; A quit has no commit number of its own, so it sends nothing.
  (let ((run (%backend-run b)))
    (dolist (view (%views b))
      (when (and (eq :connected (headless-view-link view))
                 (< (headless-view-commit view) (stack-ui:ui-run-commit run)))
        (%view-take-frame view (headless-view-commit view)))))
  nil)

;;; ---- lifecycle, threads, capabilities ----

(defmethod stack-ui:backend-start ((b headless-backend) run)
  (setf (%backend-run b) run))

(defmethod stack-ui:backend-run-loop ((b headless-backend) run)
  ;; Batches until the run ends; between them, wait on the run's queue for
  ;; UI-CALL / UI-SEND from other threads (no spinning).
  (cond ((%on-loop b)
         (funcall (%on-loop b) run)
         (%real-time-loop b run))
        (t (loop while (stack-ui:ui-run-live-p run)
                 do (stack-ui:ui-run-step run 'stack-ui:backend-run-loop)
                    (stack-ui:ui-run-wait run)))))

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

(defmethod stack-ui:backend-adoptable-p ((b headless-backend))
  t)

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

;;; Slice UT (0.9.0): MAKE-HEADLESS-UI also takes :DEBUGGER and :ACT-HISTORY, as
;;; STACK-UI:MAKE-UI-RUN does.

(defun make-headless-ui (program &rest options
                         &key backend name agent-access
                           commit-history away-timeout offline-rules event-rules
                           stale-rules restoration view-rules choose-rules
                           view-class audience-rules view-access
                           debugger act-history)
  (declare (ignore name agent-access commit-history away-timeout offline-rules event-rules
                   stale-rules restoration view-rules choose-rules
                   view-class audience-rules view-access debugger act-history))
  ;; everything but :BACKEND is MAKE-UI-RUN's, with its defaults and checks
  (let ((run (apply #'stack-ui:make-ui-run program
                    (or backend (make-instance 'headless-backend))
                    (loop for (key value) on options by #'cddr
                          unless (eq key :backend)
                            append (list key value)))))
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

(defun %table-take-value (table handle event payload)
  "Like a native control: HANDLE's entry in TABLE takes the value EVENT reports
into the prop the protocol says EVENT reports for the entry's class
(STACK-UI:UI-REPORTED-PROPS: :change -> :value, a checkbox's and a switch's
:checked, a split's :position; :toggle -> :open, a tree-item's :expanded;
:select -> :active, a listbox's, a tree's and a table's :selected; a combobox's
:search -> :text), when the entry has that prop. A table has no :SELECTED until
it is given one: its selection is taken all the same (#58). Also for a
view-owned prop. A :READ-ONLY entry takes nothing."
  (let ((entry (gethash handle table)))
    (when (and entry payload (not (cdr (assoc :read-only (second entry)))))
      (let* ((prop (second (assoc event (stack-ui:ui-reported-props (first entry)))))
             (cell (and prop (assoc prop (second entry)))))
        (cond (cell (setf (cdr cell) (first payload)))
              ((eq prop :selected)
               (setf (second entry)
                     (append (second entry) (list (cons prop (first payload)))))))))))

(defun %take-value (b handle event payload)
  "The native state of B takes the value EVENT reports; the caret is then at its end."
  (when (eq event :change)
    (remhash handle (%selections b)))
  (%table-take-value (%native b) handle event payload))

(defun %text-class-p (class)
  (and (find-class class nil)
       (or (subtypep class 'canvas:text-input) (subtypep class 'canvas:textarea))))

(defmethod stack-ui:backend-text-selection ((b headless-backend) handle)
  ;; A caret that nobody put anywhere is at the end of the text, and one in a text
  ;; that the program made shorter is held to it.
  (let ((entry (gethash handle (%native b))))
    (when (and entry
               (getf (stack-ui:backend-capabilities b) :text-selection)
               (%text-class-p (first entry)))
      (let* ((text (or (%prop entry :value) ""))
             (end (length text))
             (place (gethash handle (%selections b))))
        (values text
                (min end (or (first place) end))
                (min end (or (second place) end)))))))

(defun %edit-text (b run handle action payload)
  "What :SELECT-TEXT and :INSERT-TEXT do to the native field at HANDLE, by the person
(UI-FIRE) or an agent (BACKEND-PERFORM). An insert is dispatched as the :CHANGE it
is: what UI-DISPATCH returns; NIL for a selection, which is no event."
  (multiple-value-bind (text anchor caret) (stack-ui:backend-text-selection b handle)
    (unless text
      (error 'stack-ui:ui-error
             :message (format nil "no caret is reported at ~S: it takes a text field, and :capabilities with :text-selection t"
                              (stack-ui:ui-handle-key run handle))))
    (flet ((place (anchor caret)
             (setf (gethash handle (%selections b)) (list anchor caret))))
      (ecase action
        (:select-text
         (place (first payload) (second payload))
         nil)
        (:insert-text
         (let* ((start (min anchor caret))
                (after (+ start (length (first payload))))
                (new (concatenate 'string (subseq text 0 start) (first payload)
                                  (subseq text (max anchor caret)))))
           (%take-value b handle :change (list new))
           (place after after)
           (stack-ui:ui-dispatch run handle :change new)))))))

(defun ui-fire (run key-path event &rest payload)
  (stack-ui:check-ui-thread run 'ui-fire)
  (let* ((b (%backend-of run))
         (handle (if key-path
                     (or (stack-ui:ui-handle run key-path)
                         (error 'stack-ui:ui-error
                                :message (format nil "no node is mounted at ~S" key-path)))
                     0)))
    (when (member event '(:select-text :insert-text))
      (return-from ui-fire (%edit-text b run handle event payload)))
    (unless (eql handle 0)
      (let* ((native (%native b))
             (entry (gethash handle native))
             (class (first entry)))
        ;; like a native control: the native state takes the value first
        (%take-value b handle event payload)
        (when (and entry (null payload) (eq event :submit))
          (cond ((and (find-class class nil) (subtypep class 'canvas:form))
                 (setf payload (list (%form-fields native handle))))
                ((%text-class-p class)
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

;;; ---- a run on a thread of its own (0.21.0, ui-protocol#17) ----
;;; (start-headless-ui program &rest options) any thread -> a live UI-RUN on a new thread,
;;;   for a REPL, a demo or an agent's tool, where the calling thread does not stay. OPTIONS
;;;   are MAKE-HEADLESS-UI's. The thread runs RUN-UI: it handles each message and UI-CALL
;;;   as it comes and moves the virtual clock with real time, asleep in between until the
;;;   next timer. The first mount is done when the function returns; an error before that
;;;   is signalled here, a later one that nobody handles (:DEBUGGER) is the thread's, as
;;;   with any RUN-UI. The run ends with its program or with UI-STOP, and the thread with
;;;   it. The UI-thread operations of this file (UI-FIRE, UI-SNAPSHOT, ...) go through
;;;   UI-CALL with :WAIT T; UI-ADVANCE is not needed.

(defun %real-time-loop (b run)
  "UI thread: batches and timers until RUN ends, B's clock moving with real time."
  (let ((last (get-internal-real-time)))
    (loop while (stack-ui:ui-run-live-p run)
          do ;; the clock first: what a batch schedules counts from now
             (let ((now (get-internal-real-time)))
               (ui-advance run (float (/ (- now last) internal-time-units-per-second) 1d0))
               (setf last now))
             (stack-ui:ui-run-step run 'stack-ui:backend-run-loop)
             (when (stack-ui:ui-run-live-p run)
               (let ((due (loop for timer in (%timers b) minimize (first timer))))
                 (stack-ui:ui-run-wait run (and (%timers b) (max 0 (- due (%clock b))))))))))

(defun start-headless-ui (program &rest options &key backend &allow-other-keys)
  "Any thread. A live run of PROGRAM on a thread of its own (see above) -> the run."
  (check-type backend (or null headless-backend))
  (let* ((b (or backend (make-instance 'headless-backend)))
         (options (loop for (key value) on options by #'cddr
                        unless (eq key :backend) append (list key value)))
         (lock (bt:make-lock "start-headless-ui"))
         (waiter (bt:make-condition-variable :name "start-headless-ui"))
         (told nil) (run nil) (failure nil))
    (flet ((tell (its-run condition)
             (bt:with-lock-held (lock)
               (unless told
                 (setf told t run its-run failure condition)
                 (bt:condition-notify waiter)))))
      (setf (%on-loop b) (lambda (run) (tell run nil)))
      (let ((thread
              (bt:make-thread
               (lambda ()
                 (block host
                   (unwind-protect
                        (handler-bind ((error (lambda (c)
                                                (unless told
                                                  (tell nil c)
                                                  (return-from host nil)))))
                          (apply #'stack-ui:run-ui program :backend b options))
                     ;; it ended before its loop: the program quit at once
                     (tell (%backend-run b) nil))))
               :name "ui-protocol headless run")))
        (bt:with-lock-held (lock)
          (loop until (or told (not (bt:thread-alive-p thread)))
                do (bt:condition-wait waiter lock :timeout 1/4)))
        (cond (failure (error failure))
              (run run)
              (t (error 'stack-ui:ui-error
                        :message "the thread of the headless run ended before the run started")))))))

;;; ---- agent access (ui-protocol src/agent.lisp) ----

(defmethod stack-ui:backend-perform ((b headless-backend) handle action payload)
  ;; An agent action drives the same path as the matching UI-FIRE: the native
  ;; state takes the value, then the default method dispatches (:FOCUS: it
  ;; calls BACKEND-FOCUS, which records HEADLESS-FOCUS). What is done at the caret
  ;; has no default.
  (if (member action '(:select-text :insert-text))
      (%edit-text b stack-ui:*ui* handle action payload)
      (progn (%take-value b handle action payload)
        (call-next-method))))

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

;;; ---- scripted views (slices UD and UR; ui-protocol src/views.lisp) ----
;;;
;;; A HEADLESS-VIEW plays a view of a headless run: a process that holds a
;;; tree built from the frames it was sent, an outbox and the results it got.
;;; It talks to the run only through what ui-protocol exports (UI-ATTACH-VIEW,
;;; UI-VIEW-AWAY, UI-VIEW-BACK, UI-DETACH-VIEW, UI-RESYNC, UI-DELIVER,
;;; UI-OFFLINE-RULE, UI-RUN-COMMIT, UI-HANDLE-KEY), on the UI thread.
;;;
;;; Slice UR (0.5.0): MAKE-HEADLESS-UI also takes :STALE-RULES, and
;;; (make-headless-view run &key id class principal) the view's principal
;;; (UI-ATTACH-VIEW's). HEADLESS-VIEW-RETURN sends each event of the outbox
;;; with :QUEUED T added: it waited. The outbox as HEADLESS-VIEW-OUTBOX shows
;;; it, and a resend, are as in 0.4.0. A run made with :COMMIT-HISTORY 0
;;; keeps no commit, so a connected view gets a :tree frame for every commit.

(defclass headless-view ()
  ((run :initarg :run :reader %view-run)
   (id :initarg :id :reader headless-view-id)
   (class :initarg :class :reader headless-view-class)
   ;; slice UV: the key path of the subtree it is shown, or NIL
   (root :initarg :root :initform nil :reader headless-view-root)
   (link :initform :connected :reader headless-view-link :accessor %view-link)
   (commit :initform 0 :reader headless-view-commit :accessor %view-commit)
   (tree :initform (%fresh-native) :accessor %view-tree)
   (frames :initform nil :accessor %view-frames)
   (outbox :initform nil :accessor %view-outbox)
   (results :initform nil :accessor %view-results)
   (sent :initform (make-hash-table) :reader %view-sent)
   (next-id :initform 0 :accessor %view-next-id))
  (:documentation "A scripted view of a headless run (MAKE-HEADLESS-VIEW). TREE:
handle -> (class props children-handles key kids), 0 the app (%ENTRY), built
from the frames. FRAMES, OUTBOX, RESULTS: newest first. SENT: event id -> the
event as sent."))

(setf (documentation 'headless-view-root 'function)
      "The key path of the subtree the headless VIEW was made with (:ROOT of
MAKE-HEADLESS-VIEW), or NIL: every root of its mirror.")

(defmethod print-object ((view headless-view) stream)
  (print-unreadable-object (view stream :type t)
    (format stream "~S ~S commit ~D" (headless-view-id view) (headless-view-link view)
            (headless-view-commit view))))

(defun %view-apply (view ops)
  "Apply OPS (the reconciler's format) to VIEW's own tree."
  (let ((tree (%view-tree view))
        (run (%view-run view)))
    (labels ((forget (h)
               (let ((entry (gethash h tree)))
                 (when entry
                   (remhash h tree)
                   (mapc #'forget (third entry))))))
      (dolist (op ops)
        (destructuring-bind (kind &rest args) op
          (ecase kind
            (:create
             (destructuring-bind (h class props) args
               ;; the key travels with the node: the view keeps it for nodes
               ;; the run removes while the view is away
               (setf (gethash h tree)
                     (%entry class (%native-props class props) (stack-ui:ui-handle-key run h)))))
            (:set
             (destructuring-bind (h prop value) args
               (let* ((entry (gethash h tree))
                      (cell (assoc prop (second entry))))
                 (cond ((null entry))
                       (cell (setf (cdr cell) value))
                       (t (setf (second entry)
                                (append (second entry) (list (cons prop value)))))))))
            (:insert
             (destructuring-bind (parent h index) args
               (let ((entry (gethash parent tree)))
                 (when entry
                   (%insert-child entry h index)))))
            (:remove
             (destructuring-bind (parent h) args
               (let ((entry (gethash parent tree)))
                 (when entry
                   (%remove-child entry h)))))
            (:destroy (forget (first args)))))))))

(defun %view-take-frame (view commit)
  "VIEW says it has COMMIT (NIL: nothing) and takes what the run answers as one
frame (kind ops commit): the ops since, the whole tree, or the end. Slice UV:
it asks for its own frames, so it follows the mirror of its class and its
subtree, and is not sent the values it reported itself."
  (multiple-value-bind (kind ops current)
      (stack-ui:ui-resync (%view-run view) commit :view (headless-view-id view))
    (when (eq kind :tree)
      (setf (%view-tree view) (%fresh-native)))
    (%view-apply view ops)
    (setf (%view-commit view) current)
    (push (list kind ops current) (%view-frames view))))

(defmethod stack-ui:backend-view-link :after ((b headless-backend) run view link)
  ;; An :AFTER method, so a subclass with its own primary method still lets
  ;; the scripted views hear of their link (a timeout, for one).
  (dolist (v (%views b))
    (when (equal view (headless-view-id v))
      ;; slice UV: the run ended by a quit and gives its views up: a view
      ;; that was connected takes its last frame, (:end OPS N), first
      (when (and (eq link :detached)
                 (eq :connected (headless-view-link v))
                 (ui-quit-p run))
        (%view-take-frame v (headless-view-commit v)))
      (setf (%view-link v) link)))
  (when (eq link :detached)
    (setf (%views b) (remove view (%views b) :key #'headless-view-id :test #'equal))))

(defun make-headless-view (run &key id (class :full) principal root)
  (stack-ui:check-ui-thread run 'make-headless-view)
  (let* ((b (%backend-of run))
         (id (stack-ui:ui-attach-view run :id id :class class :principal principal
                                          :root root))
         ;; a live id that attaches again keeps the class and the root it had
         (class (getf (find id (stack-ui:ui-views run)
                            :key (lambda (plist) (getf plist :id)) :test #'equal)
                      :class))
         (view (make-instance 'headless-view :run run :id id :class class
                                             :root (stack-ui:ui-view-root run id))))
    (setf (%views b) (append (%views b) (list view)))
    (%view-take-frame view nil)
    view))

;;; Slice UL: restoration. The run hands a view's record to the backend
;;; (BACKEND-VIEW-RESTORATION); the headless backend keeps the last one per
;;; view designator, so a test reads what a view was handed.

(defmethod stack-ui:backend-view-restoration :after ((b headless-backend) run view record)
  ;; An :AFTER method, as for BACKEND-VIEW-LINK: a subclass with its own
  ;; primary method still lets the scripted views hold their record.
  (declare (ignore run))
  (setf (gethash view (%restorations b)) record))

(defun headless-view-note (view key-path state)
  "VIEW reports one restoration entry: what it holds for the node at KEY-PATH
(STATE, a plist; NIL removes the entry) -> the view's record."
  (let ((run (%view-run view)))
    (stack-ui:check-ui-thread run 'headless-view-note)
    (stack-ui:ui-report-restoration run (headless-view-id view)
                                    (list (cons key-path state)))))

(defun headless-view-restoration (view)
  "The restoration record the run last handed to VIEW's id (a fresh copy), or
NIL when it handed none."
  (copy-tree (gethash (headless-view-id view) (%restorations (%backend-of (%view-run view))))))

(defun headless-view-snapshot (view)
  (let ((tree (%view-tree view)))
    (labels ((snap (h)
               (let ((entry (gethash h tree)))
                 (list (first entry) (fourth entry) (copy-alist (second entry))
                       (mapcar #'snap (third entry))))))
      (mapcar #'snap (third (gethash 0 tree))))))

(defun headless-view-frames (view &key clear)
  (prog1 (reverse (%view-frames view))
    (when clear (setf (%view-frames view) nil))))

(defun headless-view-outbox (view)
  (reverse (%view-outbox view)))

(defun headless-view-results (view &key clear)
  (prog1 (reverse (%view-results view))
    (when clear (setf (%view-results view) nil))))

(defun %view-handle (view key-path)
  "The handle at KEY-PATH in VIEW's own tree, or NIL."
  (let ((tree (%view-tree view))
        (handle 0))
    (dolist (key key-path (and key-path handle))
      (setf handle (find key (third (gethash handle tree))
                         :key (lambda (h) (fourth (gethash h tree))) :test #'equal))
      (unless handle (return nil)))))

(defun %view-record (view events results)
  "EVENTS were sent and got RESULTS: remember both, once per id."
  (loop for event in events
        for result in results
        for id = (getf event :id)
        unless (gethash id (%view-sent view))
          do (setf (gethash id (%view-sent view)) event)
             (push result (%view-results view))))

(defun headless-view-fire (view key-path event &rest payload)
  (let ((run (%view-run view)))
    (stack-ui:check-ui-thread run 'headless-view-fire)
    (when (eq :detached (headless-view-link view))
      (error 'stack-ui:ui-error
             :message (format nil "the view ~S is closed" (headless-view-id view))))
    (let* ((tree (%view-tree view))
           (handle (or (%view-handle view key-path)
                       (error 'stack-ui:ui-error
                              :message (format nil "the view ~S has no node at ~S"
                                               (headless-view-id view) key-path))))
           (class (first (gethash handle tree))))
      (flet ((take-value ()
               ;; like a native control: the view's own tree takes the value
               (%table-take-value tree handle event payload))
             (make-event ()
               (list :id (incf (%view-next-id view)) :commit (headless-view-commit view)
                     :handle handle :event event :payload payload)))
        (if (eq :connected (headless-view-link view))
            (let* ((events (progn (take-value) (list (make-event))))
                   (results (stack-ui:ui-deliver run (headless-view-id view) events)))
              (%view-record view events results)
              (first results))
            ;; away: the view applies the run's offline rule itself
            (ecase (stack-ui:ui-offline-rule run class
                                             ;; the path from the window root
                                             (append (butlast (headless-view-root view))
                                                     key-path)
                                             event)
              (:queue (take-value)
                      (let ((queued (make-event)))
                        (push queued (%view-outbox view))
                        (list :id (getf queued :id) :status :queued)))
              (:drop (take-value)
                     (list :status :dropped))
              (:block (list :status :blocked))))))))

(defun headless-view-drop (view)
  (stack-ui:ui-view-away (%view-run view) (headless-view-id view)))

(defun headless-view-return (view)
  (let ((run (%view-run view))
        (id (headless-view-id view)))
    (stack-ui:check-ui-thread run 'headless-view-return)
    ;; a view the run gave up on meanwhile stays detached: its outbox is
    ;; still sent, and comes back refused
    (unless (eq :detached (headless-view-link view))
      (stack-ui:ui-view-back run id)
      (%view-take-frame view (headless-view-commit view)))
    ;; the events waited in the outbox, and say so: :queued t (slice UR)
    (let* ((events (loop for event in (headless-view-outbox view)
                         collect (append event (list :queued t))))
           (results (and events (stack-ui:ui-deliver run id events))))
      (setf (%view-outbox view) nil)
      (%view-record view events results)
      results)))

(defun headless-view-resend (view id)
  (let ((event (or (gethash id (%view-sent view))
                   (error 'stack-ui:ui-error
                          :message (format nil "the view ~S sent no event ~S"
                                           (headless-view-id view) id)))))
    (first (stack-ui:ui-deliver (%view-run view) (headless-view-id view) (list event)))))

(defun headless-view-close (view)
  (stack-ui:ui-detach-view (%view-run view) (headless-view-id view)))
