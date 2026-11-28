(in-package #:ui-protocol)

;;; Conditions and restarts (brief: "Conditions and restarts").
;;;
;;; GIVEN by the contract: the classes, slots, readers and reports below.
;;; The restart names are exported symbols of this package; CONTINUE and
;;; USE-VALUE are CLHS's.
;;;
;;; | Condition            | Slots (readers)                                   | Restarts (established where)          |
;;; |----------------------|---------------------------------------------------|---------------------------------------|
;;; | ui-error             | message (ui-error-message): a description string  | --                                    |
;;; | ui-tree-error        | node, reason (ui-error-node, ui-error-reason)     | -- (constructors, RECONCILE)          |
;;; | ui-duplicate-key     | key-path (of the parent), key                      | USE-POSITIONS (in RECONCILE)          |
;;; | ui-unsupported-node  | backend, node                                     | USE-PLACEHOLDER, SKIP-NODE (the run,   |
;;; |                      |                                                   |   before the ops reach the backend)   |
;;; | ui-update-error      | program, ui-message (the program's message),      | RETRY-MESSAGE, SKIP-MESSAGE           |
;;; |                      |   cause (ui-error-program, -ui-message, -cause)   |                                       |
;;; | ui-view-error        | program, model, cause                             | RETRY-VIEW, USE-PREVIOUS-VIEW         |
;;; | ui-backend-error     | backend, operation, cause                         | CONTINUE (skip the op), ABORT-RUN     |
;;; | ui-wrong-thread      | operation, thread, expected                       | --                                    |
;;; | ui-not-main-thread   | (ui-wrong-thread's)                               | RUN-ON-MAIN-THREAD                    |
;;; | ui-no-backend        | --                                                | USE-VALUE (a backend)                 |
;;;
;;; A UI-UPDATE-ERROR or UI-VIEW-ERROR wraps the program's condition (CAUSE);
;;; it is signalled with ERROR on the UI thread with the restarts around it:
;;; RETRY-MESSAGE calls UI-UPDATE again with the same model and message (after
;;; the method was redefined), SKIP-MESSAGE keeps the model and goes on with
;;; the next message; RETRY-VIEW calls UI-VIEW again, USE-PREVIOUS-VIEW keeps
;;; the previous tree (no ops for this batch). ABORT-RUN ends the run:
;;; RUN-UI returns NIL, BACKEND-STOP still runs.

(define-condition ui-error (error)
  ((message :initarg :message :initform nil :reader ui-error-message))
  (:report (lambda (c s)
             (format s "ui-protocol: ~A" (or (ui-error-message c) (type-of c))))))

(define-condition ui-tree-error (ui-error)
  ((node :initarg :node :initform nil :reader ui-error-node)
   (reason :initarg :reason :initform nil :reader ui-error-reason))
  (:report (lambda (c s)
             (format s "ui-protocol: invalid tree: ~A~@[ (~S)~]"
                     (or (ui-error-message c) (ui-error-reason c)) (ui-error-node c)))))

(define-condition ui-duplicate-key (ui-tree-error)
  ((key-path :initarg :key-path :initform nil :reader ui-error-key-path)
   (key :initarg :key :initform nil :reader ui-error-key))
  (:report (lambda (c s)
             (format s "ui-protocol: duplicate key ~S among the children of ~S"
                     (ui-error-key c) (ui-error-key-path c)))))

(define-condition ui-unsupported-node (ui-error)
  ((backend :initarg :backend :initform nil :reader ui-error-backend)
   (node :initarg :node :initform nil :reader ui-error-node))
  (:report (lambda (c s)
             (format s "ui-protocol: the backend ~S does not support ~S"
                     (ui-error-backend c) (ui-error-node c)))))

(define-condition ui-update-error (ui-error)
  ((program :initarg :program :initform nil :reader ui-error-program)
   (ui-message :initarg :ui-message :initform nil :reader ui-error-ui-message)
   (cause :initarg :cause :initform nil :reader ui-error-cause))
  (:report (lambda (c s)
             (format s "ui-protocol: UI-UPDATE of ~S on the message ~S failed: ~A"
                     (ui-error-program c) (ui-error-ui-message c) (ui-error-cause c)))))

(define-condition ui-view-error (ui-error)
  ((program :initarg :program :initform nil :reader ui-error-program)
   (model :initarg :model :initform nil :reader ui-error-model)
   (cause :initarg :cause :initform nil :reader ui-error-cause))
  (:report (lambda (c s)
             (format s "ui-protocol: UI-VIEW of ~S failed: ~A"
                     (ui-error-program c) (ui-error-cause c)))))

(define-condition ui-backend-error (ui-error)
  ((backend :initarg :backend :initform nil :reader ui-error-backend)
   (operation :initarg :operation :initform nil :reader ui-error-operation)
   (cause :initarg :cause :initform nil :reader ui-error-cause))
  (:report (lambda (c s)
             (format s "ui-protocol: backend ~S failed in ~S: ~A"
                     (ui-error-backend c) (ui-error-operation c) (ui-error-cause c)))))

(define-condition ui-wrong-thread (ui-error)
  ((operation :initarg :operation :initform nil :reader ui-error-operation)
   (thread :initarg :thread :initform nil :reader ui-error-thread)
   (expected :initarg :expected :initform nil :reader ui-error-expected))
  (:report (lambda (c s)
             (format s "ui-protocol: ~S called on ~S, not on the UI thread ~S"
                     (ui-error-operation c) (ui-error-thread c) (ui-error-expected c)))))

(define-condition ui-not-main-thread (ui-wrong-thread)
  ()
  (:report (lambda (c s)
             (format s "ui-protocol: ~S needs the main thread ~S, not ~S"
                     (ui-error-operation c) (ui-error-expected c) (ui-error-thread c)))))

(define-condition ui-no-backend (ui-error)
  ()
  (:report (lambda (c s)
             (declare (ignore c))
             (format s "ui-protocol: no backend (pass :backend or bind *UI-BACKEND*)"))))

;;; Contract stubs. UI-NOT-IMPLEMENTED is internal and deliberately not a
;;; UI-ERROR (nor a TYPE-ERROR), so no sealed test passes on a stub by
;;; accident. Every stub calls %TODO; an implementation leaves none behind.

(define-condition ui-not-implemented (error)
  ((name :initarg :name :reader ui-not-implemented-name))
  (:report (lambda (c s)
             (format s "ui-protocol U0: ~S is not implemented yet" (ui-not-implemented-name c)))))

(defun %todo (name)
  (error 'ui-not-implemented :name name))

(defun %lambda-list-variables (lambda-list)
  "The variables an ordinary lambda list binds (for IGNORE declarations)."
  (loop for item in lambda-list
        unless (member item lambda-list-keywords)
          append (cond ((symbolp item) (list item))
                       ((consp (first item))
                        (cons (second (first item)) (and (third item) (list (third item)))))
                       (t (cons (first item) (and (third item) (list (third item))))))))

(defmacro %defstub (name lambda-list &optional documentation)
  "A contract stub: NAME takes LAMBDA-LIST and signals UI-NOT-IMPLEMENTED."
  `(defun ,name ,lambda-list
     ,@(when documentation (list documentation))
     (declare (ignore ,@(%lambda-list-variables lambda-list)))
     (%todo ',name)))
