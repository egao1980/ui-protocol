(in-package #:ui-protocol/commands)

;;; The program and its state (brief: "UC contract, the ui half", "The program").
;;;
;;; - The state is a value in the program's model: the open palette, the open form and
;;;   the questions that wait. NIL when nothing is open. Nothing in it is changed; a
;;;   new state is a new value, so an update that is only tried has no effect.
;;; - A form and a question are both a PENDING: an invocation and who asked for it.
;;; - What waits for a command that was removed is dropped when the state is read.
;;; - A form or a question is named by a number no other one in the image has: an
;;;   answer to one that is gone is an answer to nothing.
;;; - A secret argument stands in the state inside a SEALED, which prints as #<sealed>.

(defclass command-program ()
  ((palette-chord :initarg :palette-chord :initform "Ctrl+k" :reader palette-chord)
   (surfaces-at :initarg :surfaces-at :initform nil :reader surfaces-at)
   (command-shortcuts :initarg :command-shortcuts :initform nil :reader command-shortcuts-p)
   (answers :initform (make-answers) :reader program-answers)
   (mounted-form :initform nil :accessor mounted-form))
  (:documentation "Mixin of a program with declared commands. :PALETTE-CHORD opens the palette (NIL: no
chord). :SURFACES-AT, the key path of the node that holds COMMAND-SURFACES: a palette or
a form that opens gets the focus. :COMMAND-SHORTCUTS true: a subscription for the
shortcut of every command of the context's groups.

MOUNTED-FORM is true while the last view had a form: its fields keep what was typed by
key path, so another form must not take its place in the same commit."))

(defgeneric model-command-state (model)
  (:documentation "The state of the commands in MODEL, as MODEL-WITH-COMMAND-STATE put it there, or NIL.
A program defines it on its model class."))

(defgeneric model-with-command-state (model state)
  (:documentation "A model that has STATE and is otherwise as MODEL, which is not changed. A program
defines it on its model class."))

(defstruct (sealed (:constructor seal (value)) (:copier nil) (:predicate sealed-p))
  "A secret argument that waits in the state."
  (value nil :read-only t))

(defmethod print-object ((sealed sealed) stream)
  (print-unreadable-object (sealed stream)
    (write-string "sealed" stream)))

(defstruct (caller (:copier nil))
  "Who asked for an invocation. KIND: \"person\", \"agent\" or \"program\", the fact of the
policies. PRINCIPAL, ORIGIN and AGENT: what the program's update sees. GRANTED: an :ask
of the run's access policy was approved for this call. REQUEST: the call of
UI-RUN-COMMAND that wants to know what becomes of it, or NIL."
  (kind "person" :read-only t)
  (principal nil :read-only t)
  (origin nil :read-only t)
  (agent nil :read-only t)
  (granted nil :read-only t)
  (request nil :read-only t))

(defstruct (palette (:constructor make-palette (&optional (line "") error)) (:copier nil))
  (line "" :type string :read-only t)
  (error nil :read-only t))

(defstruct (pending (:copier nil))
  "An open form (ERRORS: an alist from an argument's name to a text) or a question (TEXT:
what the alert says)."
  (id nil :read-only t)
  (invocation nil :read-only t)
  (caller nil :read-only t)
  (errors nil :read-only t)
  (text nil :read-only t))

(defstruct (state (:constructor make-state (palette form questions)) (:copier nil))
  (palette nil :read-only t)
  (form nil :read-only t)
  (questions nil :type list :read-only t))

(defvar *id-lock* (bt:make-lock "ui-protocol/commands ids"))
(defvar *last-id* 0)

(defun new-id ()
  "A number no other form or question has."
  (bt:with-lock-held (*id-lock*)
    (incf *last-id*)))

(defun declared-command (name)
  "The command whose symbol is NAME, or NIL."
  (and (symbolp name) name
       (let ((command (command-protocol:find-command name :errorp nil)))
         (and command (eq name (command-protocol:command-name command)) command))))

(defun pending-command (pending)
  (declared-command (first (pending-invocation pending))))

(defun read-state (model)
  "The state of MODEL, a STATE also when nothing is open, without what waits for a command
that is gone."
  (let ((state (model-command-state model)))
    (if state
        (let ((form (state-form state)))
          (make-state (state-palette state)
                      (and form (pending-command form) form)
                      (remove-if-not #'pending-command (state-questions state))))
        (make-state nil nil nil))))

(defun change-state (state &key (palette (state-palette state)) (form (state-form state))
                                (questions (state-questions state)))
  "A state as STATE but for the parts that are given."
  (make-state palette form questions))

(defun with-state (model state)
  "A model as MODEL with STATE; MODEL itself when it has that state."
  (let ((old (model-command-state model))
        (empty (not (or (state-palette state) (state-form state) (state-questions state)))))
    (cond (empty (if old (model-with-command-state model nil) model))
          ((and old
                (eq (state-palette old) (state-palette state))
                (eq (state-form old) (state-form state))
                (equal (state-questions old) (state-questions state)))
           model)
          (t (model-with-command-state model state)))))

(defun listed-commands (model)
  "The commands of the groups of MODEL, in their order, each once; every command when it
names no group. A group that is not declared has none."
  (let ((groups (command-protocol:context-groups model)))
    (if groups
        (remove-duplicates
         (loop for group in groups
               append (handler-case (command-protocol:group-commands group)
                        (command-protocol:unknown-command-group () '())))
         :from-end t)
        (command-protocol:all-commands))))

(defun focus-on (program &rest keys)
  "The command that puts the focus on the node at KEYS of a surface, or NIL."
  (and (surfaces-at program)
       (ui-protocol:focus (append (surfaces-at program) keys))))
