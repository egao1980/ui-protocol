(in-package #:ui-protocol/tests)

;;; Shared helpers for the U0 contract. Brief: cl-stack docs/capabilities/ui.md.

;;; ---- Props: the fixed order per class, with constructor defaults ----
;;; (brief "Nodes and keys": "(node-props node) returns an alist in a fixed
;;; order per class"; the order is the header of src/nodes.lisp)

(defparameter +common-props+ '((:enabled . t) (:visible . t) (:a11y)))

(defparameter +props+
  '((text (:string))
    (button (:label) (:on-click))
    (stack (:gap . :m) (:direction . :vertical))
    (grid (:columns . 2) (:gap . :m))
    (card (:title) (:footer))
    (details (:summary) (:open) (:on-toggle))
    (fieldset (:legend))
    (tabs (:tabs) (:active) (:on-select))
    (code-block (:text) (:language))
    (kv-list (:pairs))
    (badge (:text) (:status . :neutral))
    (table (:columns) (:rows) (:sort) (:page) (:page-size) (:page-count) (:caption)
     (:empty . "No rows") (:on-sort) (:on-page) (:on-activate))
    (form (:on-submit))
    (text-input (:name) (:label) (:value) (:placeholder) (:required) (:error)
     (:on-change) (:on-submit))
    (textarea (:name) (:label) (:value) (:rows) (:placeholder) (:required) (:error)
     (:on-change) (:on-submit))
    (number-input (:name) (:label) (:value) (:min) (:max) (:step) (:required) (:error)
     (:on-change))
    (date-input (:name) (:label) (:value) (:min) (:max) (:required) (:error) (:on-change))
    (checkbox (:name) (:label) (:checked) (:value . "on") (:error) (:on-change))
    (select-input (:name) (:options) (:label) (:value) (:required) (:error) (:on-change))
    (submit-button (:label) (:name) (:value) (:on-click))
    (window (:title) (:width) (:height) (:min-width) (:min-height) (:resizable . t)
     (:on-close) (:on-resize) (:on-focus) (:on-drop))
    (menu-bar)
    (menu (:label))
    (menu-item (:label) (:shortcut) (:checked) (:on-click))
    (menu-separator)
    (dialog (:title) (:modal . t) (:on-close))
    (alert (:text) (:title) (:kind . :info) (:buttons) (:on-close))
    (file-chooser (:mode . :open) (:title) (:filters) (:multiple) (:directory) (:on-choose)
     (:on-cancel))
    (tray (:icon) (:tooltip) (:on-click))
    (drawing-view))
  "Class (a STACK-UI symbol) -> its props before the common tail, with the defaults.")

(defun props (class &rest overrides)
  "The literal props alist of CLASS (a STACK-UI class name) with OVERRIDES (a plist)."
  (let ((entry (assoc class +props+)))
    (unless entry (error "no props table for ~S" class))
    (let ((alist (mapcar (lambda (cell) (cons (car cell) (cdr cell)))
                         (append (rest entry) +common-props+))))
      (loop for (key value) on overrides by #'cddr
            for cell = (assoc key alist)
            do (if cell
                   (setf (cdr cell) value)
                   (error "~S has no prop ~S" class key)))
      alist)))

;;; ---- A configurable program ----

(defclass test-program ()
  ((model :initarg :model :initform nil)
   (command :initarg :command :initform nil)
   (update :initarg :update :initform nil)
   (view :initarg :view :initform nil)
   (subscriptions :initarg :subscriptions :initform nil)
   (views :initform 0 :accessor views))
  (:documentation "UPDATE (model message) -> (values model command); default: append the
message to the model (a list). VIEW (model) -> a tree. SUBSCRIPTIONS (model) -> a list."))

(defun make-program (&key model command update view subscriptions)
  (make-instance 'test-program :model model :command command :update update :view view
                               :subscriptions subscriptions))

(defmethod ui-init ((p test-program))
  (values (slot-value p 'model) (slot-value p 'command)))

(defmethod ui-update ((p test-program) model message)
  (let ((update (slot-value p 'update)))
    (if update
        (funcall update model message)
        (values (append model (list message)) nil))))

(defmethod ui-view ((p test-program) model)
  (incf (views p))
  (let ((view (slot-value p 'view)))
    (if view
        (funcall view model)
        (window (list (text (format nil "~S" (length model)) :key "count")) :key "w"))))

(defmethod ui-subscriptions ((p test-program) model)
  (let ((subscriptions (slot-value p 'subscriptions)))
    (and subscriptions (funcall subscriptions model))))

(defun fixed-view (tree-fn)
  "A program whose view is (funcall TREE-FN model) and which records its messages."
  (make-program :view tree-fn))

;;; ---- Driving a headless run ----

(defun mount (program &rest backend-initargs)
  "A headless run of PROGRAM on a fresh HEADLESS-BACKEND made with BACKEND-INITARGS."
  (make-headless-ui program :backend (apply #'make-instance 'headless-backend backend-initargs)))

(defun backend-of (run)
  (ui-run-backend run))

(defun fire-step (run key-path event &rest payload)
  "UI-FIRE then UI-STEP; returns what UI-FIRE returned."
  (prog1 (apply #'ui-fire run key-path event payload)
    (ui-step run)))

(defun send-step (run &rest messages)
  (dolist (m messages) (ui-send m run))
  (ui-step run))

(defun step-until (run predicate &key (timeout 10))
  "Run batches on this (the UI) thread until PREDICATE is true; NIL after TIMEOUT seconds."
  (let ((deadline (+ (get-internal-real-time) (* timeout internal-time-units-per-second))))
    (loop
      (ui-step run)
      (when (funcall predicate) (return t))
      (when (> (get-internal-real-time) deadline) (return nil))
      (sleep 0.005))))

(defun call-with-deadline (thunk &key (timeout 20))
  "Call THUNK on a fresh thread. -> (values result status): status :ok, :error (result
the condition) or :timeout (the thread is destroyed)."
  (let* ((lock (bt:make-lock))
         (done nil) (result nil) (status nil)
         (thread (bt:make-thread
                  (lambda ()
                    (multiple-value-bind (r s)
                        (handler-case (values (funcall thunk) :ok)
                          (error (c) (values c :error)))
                      (bt:with-lock-held (lock)
                        (setf result r status s done t))))
                  :name "ui-protocol test"))
         (deadline (+ (get-internal-real-time) (* timeout internal-time-units-per-second))))
    (loop
      (when (bt:with-lock-held (lock) done)
        (return (values result status)))
      (when (> (get-internal-real-time) deadline)
        (ignore-errors (bt:destroy-thread thread))
        (return (values nil :timeout)))
      (sleep 0.01))))

;;; ---- Snapshots: (class key props children) ----

(defun snap-class (s) (first s))
(defun snap-key (s) (second s))
(defun snap-props (s) (third s))
(defun snap-children (s) (fourth s))

(defun find-snapshot (roots key-path)
  "The snapshot at KEY-PATH among ROOTS, or NIL."
  (let ((nodes roots) (found nil))
    (dolist (key key-path found)
      (setf found (find key nodes :key #'snap-key :test #'equal))
      (unless found (return nil))
      (setf nodes (snap-children found)))))

(defun snap (run &rest key-path)
  (find-snapshot (ui-snapshot run) key-path))

(defun snap-prop (run key-path prop)
  (cdr (assoc prop (snap-props (find-snapshot (ui-snapshot run) key-path)))))

(defun child-keys (run &rest key-path)
  (mapcar #'snap-key (snap-children (find-snapshot (ui-snapshot run) key-path))))

;;; ---- An op interpreter (reconcile-test) ----
;;; Applies an op list to a table handle -> (class props child-handles) and
;;; returns the tree under the app (handle 0) as (class props children).

(defun make-op-table ()
  (let ((table (make-hash-table)))
    (setf (gethash 0 table) (list :app nil '()))
    table))

(defun apply-ops (table ops)
  (dolist (op ops table)
    (ecase (first op)
      (:create (destructuring-bind (h class props) (rest op)
                 (assert (not (gethash h table)) () "handle ~S created twice" h)
                 (setf (gethash h table) (list class (copy-alist props) '()))))
      (:set (destructuring-bind (h prop value) (rest op)
              (let ((cell (assoc prop (second (gethash h table)))))
                (assert cell () "set of unknown prop ~S on ~S" prop h)
                (setf (cdr cell) value))))
      (:insert (destructuring-bind (parent h index) (rest op)
                 (let ((entry (gethash parent table)))
                   (assert entry () "insert into unknown parent ~S" parent)
                   (assert (<= index (length (third entry))) () "insert ~S at ~S past the end" h index)
                   (setf (third entry)
                         (append (subseq (third entry) 0 index) (list h)
                                 (nthcdr index (third entry)))))))
      (:remove (destructuring-bind (parent h) (rest op)
                 (let ((entry (gethash parent table)))
                   (assert (member h (third entry)) () "remove of ~S not under ~S" h parent)
                   (setf (third entry) (remove h (third entry))))))
      (:destroy (destructuring-bind (h) (rest op)
                  (remhash h table))))))

(defun op-tree (table &optional (handle 0))
  (destructuring-bind (class props children) (gethash handle table)
    (list class props (mapcar (lambda (h) (op-tree table h)) children))))

(defun tree-shape (node)
  "NODE (a tree as the program wrote it) -> (class props children), the shape OP-TREE gives."
  (list (class-name (class-of node)) (node-props node)
        (mapcar #'tree-shape (node-children node))))

(defun roots-shape (roots)
  (list :app nil (mapcar #'tree-shape (if (listp roots) roots (list roots)))))

(defun created-handles (ops)
  (loop for op in ops when (eq (first op) :create) collect (second op)))

;;; ---- Misc ----

(define-condition test-failure (error) ((tag :initarg :tag :initform nil :reader tag)))

(defvar *zero* 0d0 "A zero the compiler cannot fold.")

;;; ---- Slice UA: agent access (.team-solve/task.md) ----

(defvar *agent-run-counter* 0)

(defun unique-run-name (prefix)
  "A run name no other test uses."
  (format nil "ua-~A-~D" prefix (incf *agent-run-counter*)))

(defun agent-mount (program &key (access :act) backend name)
  "A headless run of PROGRAM with :AGENT-ACCESS ACCESS (default :act)."
  (apply #'make-headless-ui program
         :backend (or backend (make-instance 'headless-backend))
         :agent-access access
         (when name (list :name name))))

(defun call-with-agent-run (function program &rest keys &key access backend name)
  "AGENT-MOUNT, FUNCTION on the run, and UI-STOP on every exit path."
  (declare (ignore access backend name))
  (let ((run (apply #'agent-mount program keys)))
    (unwind-protect (funcall function run)
      (ui-stop run))))

(defmacro with-agent-run ((var program &rest keys) &body body)
  "BODY with VAR bound to a headless run (AGENT-MOUNT's KEYS) that is always stopped."
  `(call-with-agent-run (lambda (,var) (declare (ignorable ,var)) ,@body) ,program ,@keys))

(defun wait-until (predicate &key (timeout 5))
  "Poll PREDICATE every 10 ms -> its true value, or NIL after TIMEOUT seconds (real time)."
  (let ((deadline (+ (get-internal-real-time) (* timeout internal-time-units-per-second))))
    (loop
      (let ((value (funcall predicate)))
        (when value (return value)))
      (when (> (get-internal-real-time) deadline) (return nil))
      (sleep 0.01))))

(defclass collector ()
  ((lock :initform (bt:make-lock "collector"))
   (items :initform nil))
  (:documentation "A thread-safe list: watchers run off the UI thread."))

(defun collector-add (collector item)
  (bt:with-lock-held ((slot-value collector 'lock))
    (push item (slot-value collector 'items)))
  item)

(defun collector-items (collector)
  "The items added so far, oldest first (a fresh list)."
  (bt:with-lock-held ((slot-value collector 'lock))
    (reverse (slot-value collector 'items))))

(defun plist-same-p (a b)
  "True when the plists A and B hold the same keys with EQUAL values, in any order."
  (and (= (length a) (length b))
       (loop for (key value) on a by #'cddr
             always (equal value (getf b key '%missing)))))

(defun refusal (thunk)
  "Call THUNK -> the UI-NOT-ACTIONABLE it signals; (values NIL result) when it returns."
  (handler-case (values nil (funcall thunk))
    (ui-not-actionable (c) c)))

(defun refusal-facts (condition)
  "(reason action key-path) of a UI-NOT-ACTIONABLE; NIL for NIL."
  (and condition
       (list (ui-error-reason condition) (ui-error-action condition)
             (ui-error-key-path condition))))

;;; The log: a log-protocol backend that keeps what it is given.

(defclass capture-log-backend (stack-log:log-backend)
  ((records :initform nil :accessor capture-log-records)))

(defmethod stack-log:backend-log ((backend capture-log-backend) level logger-name message
                                  &key fields layout format)
  (declare (ignore logger-name layout format))
  (push (list level message (copy-list fields)) (capture-log-records backend)))

(defun captured-log (thunk)
  "Call THUNK with log-protocol bound to a capture backend (synchronous, level :info, no
filters, no context) -> the records (level message fields), oldest first."
  (let ((backend (make-instance 'capture-log-backend)))
    (let ((stack-log:*log-backend* backend)
          (stack-log:*log-async* nil)
          (stack-log:*log-level* :info)
          (stack-log:*log-filters* nil)
          (stack-log:*log-context* nil))
      (funcall thunk))
    (reverse (capture-log-records backend))))

(defun agent-log-lines (records)
  "The records of the agent log: message \"ui-act\" or \"ui-act refused\"."
  (remove-if-not (lambda (record)
                   (member (second record) '("ui-act" "ui-act refused") :test #'equal))
                 records))

;;; A run on its own UI thread (RUN-UI), for the off-UI-thread tests.

(defun call-with-threaded-run (view function &key name (agent-access :read) update)
  "RUN-UI, on a new thread, of a TEST-PROGRAM with VIEW (and UPDATE) on a headless
backend, made with NAME and AGENT-ACCESS. Once the run is live FUNCTION is called on this
thread with the run. The run is stopped and its thread ended on every exit path; an
error RUN-UI signalled is signalled again here."
  (let* ((captured nil)
         (failure nil)
         (program (make-program :update update
                                :view (lambda (model)
                                        (setf captured *ui*)
                                        (funcall view model))))
         (thread (bt:make-thread
                  (lambda ()
                    (handler-case
                        (run-ui program :backend (make-instance 'headless-backend)
                                        :name name :agent-access agent-access)
                      (error (c) (setf failure c))))
                  :name "ui-protocol agent test run")))
    (unwind-protect
         (progn
           (wait-until (lambda () (or failure (and captured (ui-run-live-p captured)))))
           (when failure (error failure))
           (unless (and captured (ui-run-live-p captured))
             (error "the run on the other thread did not start"))
           (funcall function captured))
      (when (and captured (ui-run-live-p captured))
        (ignore-errors (ui-stop captured)))
      (unless (wait-until (lambda () (not (bt:thread-alive-p thread))))
        (ignore-errors (bt:destroy-thread thread))))))
